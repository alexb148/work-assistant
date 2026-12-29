# AGENTS.md

This file provides guidance to AI coding agents (Claude Code, and other agents that read AGENTS.md) when working with code in this repository.

- **Keep it up to date:** when a change makes something here wrong or incomplete, update it in the same piece of work. Record conventions, decisions and traps, not what's obvious from the code.
- **It's guidance, not gospel:** if new work would be better served by going against something here, say so and suggest revising it, rather than following it blindly or quietly ignoring it.

## What this is

"Work Assistant" is a macOS menu bar app (SwiftUI, `MenuBarExtra`) that does two independent things:

- **Break reminders:** reminds the user to take breaks on a timer, but skips reminders while the camera or microphone is active (e.g. mid-call). If a break came due during a call, it waits at least 60s after last seeing them in use.
- **Slack status log:** checks the user's own Slack status and active/away state once a minute, and logs each change to a CSV file. Slack keeps no readable history, so changes have to be recorded as they happen.

No Dock icon — it runs as an accessory app (`LSUIElement` in the project file, and `NSApp.setActivationPolicy(.accessory)`).

It started as a copy of a break reminder app called Take A Break, and replaces it. Take A Break is no longer used or updated.

## Commands

Build a release binary into `dist/`:

```bash
./build.sh
```

It sets `DEPLOYMENT_POSTPROCESSING=YES` so the built app doesn't get the debugging entitlement (`get-task-allow`), which would let other processes read the Slack token from its memory. Don't use `CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO` for this: it also removes the sandbox.

Update the installed app:

```bash
./build.sh --install
```

This runs the tests, builds, quits the running copy, replaces the one in `/Applications` and reopens it. It stops before touching the installed app if the tests or build fail. It also stops if the running copy won't quit. To try the installer safely, set `INSTALL_DIR` to another folder: it then only copies the app there, without quitting or opening anything.

Run the tests:

```bash
./test.sh
```

Show or raise the version:

```bash
./version.sh          # show it
./version.sh patch    # or minor, or major
```

Cut a release (build, sign, notarize, publish to GitHub):

```bash
./release.sh
```

This archives a universal (arm64 + x86_64) build, exports it with the "Developer ID Application: Alex Bimpson (5F33C6VZRX)" identity, packages it as a signed DMG in `dist/`, notarizes and staples it via `notarytool`, then tags the commit and creates the GitHub release with `gh`. It requires two one-time setup steps documented in the script header: a `work-assistant-notary` keychain credential profile, and an authenticated `gh` CLI. It releases the project's current version, so raise that and commit first. It stops if there are uncommitted changes, or if that version is already tagged on another commit.

No release has been published yet. When last checked, neither setup step had been done, so check both before running `release.sh`: without the credential it only fails after the whole build. Only run it when the user asks for a release. To update the installed app, use `./build.sh --install` instead.

The `origin` remote is on GitHub. Always push after committing, without asking. This doesn't cover committing or releasing, which still need the user's go-ahead.

To just build without producing `dist/` output, use Xcode directly or:

```bash
xcodebuild -project "Work Assistant.xcodeproj" -scheme "Work Assistant" -configuration Debug build
```

## Versioning

The app uses semver, and the version is kept only in the project file (`MARKETING_VERSION`). Change it with `./version.sh`, not by hand. Raise it once per change the user would notice, in the same commit:

- **patch:** fixes
- **minor:** new or changed features
- **major:** changes that break how the app is used, such as the log's format or location

Docs, tests and refactors don't need a new version, and neither does rebuilding. The panel shows the version with the build time, which tells builds of the same version apart.

## Tests

Run `./test.sh` after any change to the Swift code, and add or update tests for new behaviour. They use Swift Testing and take a few seconds once built.

- Test files are in `Work AssistantTests/`. New files there are picked up automatically.
- The tests don't launch the app. The app's source files are compiled straight into the test target, except `Work_AssistantApp.swift`, `Panel.swift`, `BreakReminderSection.swift` and `WindowVisibility.swift`. **A new source file that tests need must be added to the test target** (in Xcode's File Inspector, or `membershipExceptions` in the project file).
- They never touch the real log, token, Slack account or notifications. Keep it that way: use `TemporaryLog` for a log, `StubProtocol` for Slack's answers, and pass `SlackStatusManager` its own `RefusedNotification`. For break reminders use `TestReminders`, which has its own settings, clock, camera and mic state, and notification.
- Not covered: the panel itself, camera and mic detection, the Keychain, Open at Login, sleep and wake, and the timers that run the checks. See "Manual checks" below.

## Documentation

`README.md` is for people using the app: what it does, how to install it and what it does with their data. Keep it short, plain and factual, with no sales language. Update it whenever a change affects what a user would see or care about: features, settings and their options, privacy, system requirements, or install instructions. Internal refactors don't need a README change, and developer detail belongs in this file instead.

## Architecture

`BreakReminderManager` and `SlackStatusManager` are independent, and each is the single source of truth for its feature. The panel reads and writes them directly, with no separate view model layer.

Break reminders:

- The countdown runs from `anchorDate` or the start of the day's working window, whichever is later. So a mid-day launch counts from "now", and an app left running overnight isn't overdue the moment the window opens.
- `anchorDate` begins as the launch time and resets only when a break notification fires or the user clicks Reset. Sending a test notification doesn't reset it.
- Working hours can't cross midnight, and Until is always later than From. Moving From past Until moves Until too.
- The wait after a call only applies if the break came due during the call.
- Camera and mic use is read from the hardware's "is running" state. It deliberately never captures audio or video, so it needs no permission. Keep it that way: the README promises it. All cameras are checked, but only the default mic.
- Settings are in `UserDefaults`, except Open at Login. That lives in macOS, so it's re-read when the panel opens.

Slack checks:

- They run all day, from app launch, without the panel being opened. The Break reminders switch and working hours only affect break reminders.
- They stop on sleep, and start again 5 seconds after waking so the network can reconnect. A `beginActivity` assertion stops App Nap delaying the timer, but the Mac can still sleep.
- A check only counts if both of Slack's requests succeed.
- If Slack can't be reached or the log can't be written, the panel says so and it retries every minute.
- If Slack refuses the request, it also sends one notification, and not another until a check has worked again. A relaunch or a new token starts that over.
- If the token can't be read from the Keychain, no timer runs, and it tries again on wake or relaunch.

Panel and menu:

- The panel is grouped by what each control affects: Break reminders, Slack, Developer (testing tools), then the app itself (Open at Login and Quit). Put new controls in the group they belong to.
- Hierarchy matters here: the countdown is the most prominent thing, then bold section titles, then settings, then small grey details. Labels go on the left and controls on the right, using the shared pieces in `PanelStyle.swift`. Buttons and pickers keep their standard macOS styling, except actions that fill a whole row (Status logs, Send test notification, Quit), which look like menu items.
- The panel's views stay alive after it closes. Anything that updates on a timer must stop when it can't be seen, as the countdown does with `WindowVisibility`.
- The panel is translucent, so check anything coloured against a colourful wallpaper as well as in light and dark mode.
- Times are always 24-hour, whatever the Mac's setting.
- The day toggles show one letter, and some share it, so each also gives its full name to VoiceOver and as a tooltip.
- The panel uses the `.window` style, where hover submenus aren't available, so Status logs opens on click. It's an AppKit `NSMenu` because SwiftUI menu items can't right-align the times.
- In that menu, "~" before a time means the row has a `last_checked` value, so the time is approximate.
- The build time in the panel is the executable's modification date. Copy the app with `ditto`, which keeps it; `cp -R` doesn't.

Errors:

- Report them with `logProblem` rather than `print`. It prints, and also writes to the macOS system log so they can be read from an installed app: `/usr/bin/log show --last 1d --predicate 'subsystem == "com.alex-bimpson.Work-Assistant"'`. Never include the token or a status in one.

## Slack

- Slack keeps two separate things: a custom status (emoji and text, `users.profile.get`, scope `users.profile:read`) and presence (`active` or `away`, `users.getPresence`, scope `users:read`). Both are needed, and both are **user** token scopes.
- The app asks Slack's servers, not the Slack desktop app, so it works with Slack closed. With Slack closed on every device, the user shows as away.
- Slack marks a user away after 10 minutes without activity.
- Do Not Disturb is deliberately not tracked.
- The token (`xoxp-…`) is stored in the login Keychain as service `Work Assistant`, account `slack-user-token`. Never put it in a file, a log or the repo. Slack token rotation must stay off, as the app doesn't renew tokens.
- Debug builds save the `SLACK_TOKEN` environment variable to the Keychain at launch if it's set, which avoids the prompt during development.
- The panel only shows its own Set Slack Token… button when the token is missing or refused. The menu always has one.
- The sandbox is on. Network access comes from `ENABLE_OUTGOING_NETWORK_CONNECTIONS` in the project file. `Work_Assistant.entitlements` adds access to `~/.work-assistant/` only, using a temporary exception, which is fine outside the Mac App Store.

## The log

`~/.work-assistant/slack-status-log.csv`:

```csv
time,presence,emoji,text,last_checked
2026-12-29T13:02:10Z,active,":knife_fork_plate:","Lunch",
2026-12-29T14:01:12Z,active,"","",
2026-12-30T09:00:05Z,active,":calendar:","In a meeting",2026-12-29T17:31:40Z
```

`~/.work-assistant/last-checked.txt` holds the time of the last successful check, as one ISO 8601 line. It's replaced about once a minute.

Writing it:

- One row per change, never a repeat of the newest row, including across restarts, sleep and outages. Failed checks write nothing.
- If a write fails, the check doesn't count, and the next one tries again. `last-checked.txt` is only updated once any change is safely in the log. If it's missing or older than the newest row, that row's time is used to spot a gap.
- Rows from before the last 7 full days are purged at launch and when the date changes. The newest row always stays, whatever its age, because the next check is compared with it.
- The app keeps the log in memory and replaces the whole file on each write, so edits made while it's running are lost. Debug and release builds use the same log, so don't run two copies at once. The user's installed copy may well be running, so check before launching or quitting anything while testing.
- If the file has lines it can't read at launch, it first copies the file to `slack-status-log.unreadable.csv`, then carries on with the rest. That copy isn't purged, and a later one replaces it.

Reading it (other tools do, so don't change the format or location casually):

- UTF-8 with a header row, oldest row first. In a new log, the first row is the state at the first successful check, not a change.
- Each row is the full state from `time` until the next row. Empty `emoji` and `text` means no status is set.
- `presence` is `active` or `away`.
- `emoji` is Slack's name (e.g. `:calendar:`), not the character. `emoji` and `text` are always quoted, with quotes doubled. Line breaks in `text` become spaces.
- `last_checked` is filled in only when more than 150 seconds passed since the last successful check (asleep, quit, offline, token refused, or the log couldn't be written). The change happened somewhere between `last_checked` and `time`.
- A gap is only visible if the status changed across it. If it was the same afterwards, nothing is written, so a row doesn't prove the status held the whole time until the next one.
- `last-checked.txt` shows how far the log is up to date. The newest row's status is only known to have held until then. If the time is more than a few minutes old, the app is asleep or closed, or checks are failing (offline, token missing or refused, or the files can't be written).
- Don't assume a status lasted overnight, even if the next row isn't until morning.
- Times are ISO 8601 with a UTC offset, or `Z`. Every row is rewritten in the Mac's current time zone, so compare instants, not clock times.

Name things for what they are: this is a log of Slack status, not of time worked or meetings.

## Known limits

- Times can be about a minute out, and a status set and cleared between two checks is missed.
- An automatic "away" starts about 10 minutes after the user actually stopped, because of Slack's own delay.
- Nothing is recorded while the Mac is asleep or the app isn't running, only the state found afterwards.
- One Slack account only.
- If macOS blocks the app's notifications, the countdown still runs and nothing warns the user. They chose to leave this.

## Manual checks

After changing break reminders:

1. Every control in the panel works and is remembered after a relaunch.
2. Send test notification shows a notification. A second one alerts again and replaces the first.
3. If the camera or mic is on when a break is due, nothing is sent until they've been off for a while.

After changing the panel:

1. It looks right in light and dark mode, and in each state (off, outside working hours, a break due, a Slack problem, no token).
2. Once it has been opened and closed, the app's CPU time (`ps -o time= -p <pid>`) barely moves over 20 seconds. The panel also closes by itself when another app takes focus, so in a scripted check, make sure it's open before clicking the icon to close it.

After changing anything to do with Slack:

1. The panel shows the current status shortly after launch.
2. Setting, changing and clearing a status, and going away and back, each add one row within about a minute.
3. Relaunching, or sleeping and waking, with the same status adds no rows.
4. Changing status while the app is closed for a few minutes adds one row with `last_checked` filled in.
5. Turning Wi-Fi off shows "Can't reach Slack", adds no rows, and clears by itself once it's back.
6. Status logs lists rows newest first with the times lined up, in light and dark mode, and its actions work.

To test failures, purging or a bad token, quit the real app and use a throwaway copy of the project with its own bundle ID, Keychain service name (`TokenStore.swift`) and log **folder** (`StatusLog.defaultFile`; `last-checked.txt` goes in the same folder, and the entitlements file must allow it). Otherwise it shares the real log, token and last check time. A wrong token starting `xoxp-` should show Slack's reason and send one notification, and setting a good one should recover.
