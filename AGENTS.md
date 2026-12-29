# AGENTS.md

This file provides guidance to AI coding agents (Claude Code, and other agents that read AGENTS.md) when working with code in this repository.

## What this is

"Work Assistant" is a macOS menu bar app (SwiftUI, `MenuBarExtra`) that does two independent things:

- **Break reminders:** reminds the user to take breaks on a timer, but skips reminders while the camera or microphone is active (e.g. mid-call). If a break came due during a call, it waits at least 60s after last seeing them in use.
- **Slack status log:** checks the user's own Slack status and active/away state once a minute, and logs each change to a CSV file. Slack keeps no readable history, so changes have to be recorded as they happen.

No Dock icon — it runs as an accessory app (`NSApp.setActivationPolicy(.accessory)`).

It started as a copy of a break reminder app called Take A Break, which is a separate project.

## Commands

Build a release binary into `dist/`:

```bash
./build.sh
```

This runs `xcodebuild -project "Work Assistant.xcodeproj" -scheme "Work Assistant" -configuration Release`, using a scratch `DerivedData` path in `/tmp`, and outputs `dist/Work Assistant.app`.

It sets `DEPLOYMENT_POSTPROCESSING=YES` so the built app doesn't get the debugging entitlement (`get-task-allow`), which would let other processes read the Slack token from its memory. Don't use `CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO` for this: it also removes the sandbox.

Cut a release (build, sign, notarize, publish to GitHub):

```bash
./release.sh 1.1.0
```

This archives a universal (arm64 + x86_64) build, exports it with the "Developer ID Application: Alex Bimpson (5F33C6VZRX)" identity, packages it as a signed DMG in `dist/`, notarizes and staples it via `notarytool`, then tags the commit and creates the GitHub release with `gh`. It requires two one-time setup steps documented in the script header: a `take-a-break-notary` keychain credential profile, and an authenticated `gh` CLI. `MARKETING_VERSION` is set from the argument, so the version lives in the release command rather than the project file.

There is no GitHub repo or `origin` remote yet, so don't run `release.sh`: it would fail at the publishing step. Use `./build.sh` instead.

There is no test target in this project and no CLI-based test runner — verification is manual (build and run the app, or open the project in Xcode and run the "Work Assistant" scheme). See "Manual checks" below.

To just build/check without producing `dist/` output, use Xcode directly or:

```bash
xcodebuild -project "Work Assistant.xcodeproj" -scheme "Work Assistant" -configuration Debug build
```

## Documentation

`README.md` is the public-facing, sales/marketing-oriented description of the app — short, benefit-led, aimed at users rather than developers. Keep it up to date whenever a change affects what a user would see or care about: new or changed features, settings and their available options, the privacy story, system requirements, or install/download instructions. Purely internal refactors don't need a README change. Keep the tone and length as they are — don't turn it into developer documentation; that's what this file is for.

## Architecture

All Swift files are in `Work Assistant/Work Assistant/`:

- **`Work_AssistantApp.swift`** — App entry point. Defines the `AppDelegate` (sets accessory activation policy, handles foreground notification presentation) and the `MenuBarExtra` scene, which is the whole panel: the countdown and Reset, toggles/pickers bound directly to `BreakReminderManager`'s `@Published` properties, the `SlackStatusSection`, a manual "Send Test Notification" button and Quit. `AppDelegate` also owns and starts `SlackStatusManager`.
- **`BreakReminderManager.swift`** — The core state machine (`@MainActor`, `ObservableObject`). Owns all user settings (enabled, interval, working-hours window, enabled weekdays, sound), persisted individually to `UserDefaults`. It also mirrors the app's macOS login-item registration via `SMAppService.mainApp` (`launchAtLogin`) — that state lives in the system, not `UserDefaults`, and is re-read on menu open in case the user changed it in System Settings. Runs a 30s repeating `Timer` (`tick()`) that decides whether a break notification is due, checking:
  - `isEnabled` and working hours (`isWithinWorkingHours` — `enabledWeekdays`, defaulting to Mon–Fri, and `startMinutesOfDay`..`endMinutesOfDay`)
  - whether the interval has elapsed since `anchorDate` (which resets only when a break notification fires or the user clicks Reset; Send Test Notification doesn't reset it)
  - `SystemActivityMonitor.isCameraOrMicrophoneInUse()` — if busy, defers and remembers `lastBusyObservedAt`; requires at least 60s since a check last found them in use before sending, to avoid interrupting a call the instant it ends. This only applies if the break came due during the call.
  - `anchorDate` starts at launch time. An app left running overnight is already overdue when the working window opens, so it notifies then. `mostRecentStartOccurrence` was meant to prevent this, but currently has no effect (Take A Break has the same bug).
- **`SystemActivityMonitor.swift`** — Low-level Core Audio / CoreMediaIO calls (`kAudioDevicePropertyDeviceIsRunningSomewhere`, `kCMIODevicePropertyDeviceIsRunningSomewhere`) to detect mic/camera use at the hardware level. Deliberately does *not* capture audio/video and does not require mic/camera permission — this distinction matters if extending this file. Only the default input device is checked for the mic; all cameras are checked.
- **`SlackStatusManager.swift`** — Polls Slack every 60s (`@MainActor`, `ObservableObject`) and publishes the current status and any problem. Owned by `AppDelegate` and started in `applicationDidFinishLaunching`, so it runs without the panel being opened. Runs all day: the "Enabled" switch and working hours only affect break reminders. Stops on sleep and checks 5 seconds after waking, once the network has had time to reconnect. Problems show in the panel until a check works again: if Slack can't be reached or the log can't be written, it just retries every minute. If Slack refuses the request, it also sends one notification, and not another until a check has worked again (a relaunch or a new token starts over). If the token can't be read from the Keychain, no timer runs, and it tries again on wake or relaunch. It holds a `beginActivity` assertion so App Nap doesn't delay the timer (the Mac can still sleep). The time of the last successful check is saved in `UserDefaults` (`slackLastCheckedAt`), so gaps are spotted after a quit or crash.
- **`SlackClient.swift`** — Makes the two requests below. A check only counts if both succeed. Separates "Slack refused" (`rejected`) from "try again later" (`unreachable`).
- **`StatusLog.swift`** — Reads, writes and purges the CSV log. See "The log" below.
- **`TokenStore.swift`** — Reads and saves the Slack token in the Keychain.
- **`SlackStatusSection.swift`** — The Slack part of the panel, the token prompt, and how a status is worded.
- **`SlackLogMenu.swift`** — The "Slack Status Logs" menu: the latest 30 rows, newest first, under day headings, then "Last checked", Check Now, Show Log in Finder and Set Slack Token…. It's an AppKit `NSMenu` because SwiftUI menu items can't right-align the times. The panel uses the `.window` style, where hover submenus aren't available, so a row in the panel opens it on click. "~" before a time means the row has a `last_checked` value.

State flows one way: `BreakReminderManager` and `SlackStatusManager` are independent, each the single source of truth for its feature, and the panel reads and writes them directly — there's no separate view model layer.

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

Writing it:

- One row per change, never a repeat of the newest row, including across restarts, sleep and outages. Failed checks write nothing.
- If a write fails, the change isn't counted as recorded and the next check tries again.
- Rows from before the last 7 full days are purged at launch and when the date changes. The newest row always stays, whatever its age, because the next check is compared with it.
- The app keeps the log in memory and replaces the whole file on each write, so edits made while it's running are lost. Debug and release builds use the same log, so don't run two copies at once.
- If the file has lines it can't read at launch, it first copies the file to `slack-status-log.unreadable.csv`, then carries on with the rest. That copy isn't purged, and a later one replaces it.

Reading it (other tools do, so don't change the format or location casually):

- UTF-8 with a header row, oldest row first. In a new log, the first row is the state at the first successful check, not a change.
- Each row is the full state from `time` until the next row. Empty `emoji` and `text` means no status is set.
- `presence` is `active` or `away`.
- `emoji` is Slack's name (e.g. `:calendar:`), not the character. `emoji` and `text` are always quoted, with quotes doubled. Line breaks in `text` become spaces.
- `last_checked` is filled in only when more than 150 seconds passed since the last successful check (asleep, quit, offline, token refused, or the log couldn't be written). The change happened somewhere between `last_checked` and `time`.
- A gap is only visible if the status changed across it. If it was the same afterwards, nothing is written, so a row doesn't prove the status held the whole time until the next one.
- Don't assume a status lasted overnight, even if the next row isn't until morning.
- Times are ISO 8601 with a UTC offset, or `Z`. Every row is rewritten in the Mac's current time zone, so compare instants, not clock times.

Name things for what they are: this is a log of Slack status, not of time worked or meetings.

## Known limits

- Times can be about a minute out, and a status set and cleared between two checks is missed.
- An automatic "away" starts about 10 minutes after the user actually stopped, because of Slack's own delay.
- Nothing is recorded while the Mac is asleep or the app isn't running, only the state found afterwards.
- One Slack account only.

## Manual checks

After changing break reminders:

1. Every control in the panel works and is remembered after a relaunch.
2. Send Test Notification shows a notification.
3. If the camera or mic is on when a break is due, nothing is sent until they've been off for a while.

After changing anything to do with Slack:

1. The panel shows the current status shortly after launch.
2. Setting, changing and clearing a status, and going away and back, each add one row within about a minute.
3. Relaunching, or sleeping and waking, with the same status adds no rows.
4. Changing status while the app is closed for a few minutes adds one row with `last_checked` filled in.
5. Turning Wi-Fi off shows "Can't reach Slack", adds no rows, and clears by itself once it's back.
6. Slack Status Logs lists rows newest first with the times lined up, in light and dark mode, and its actions work.

To test failures, purging or a bad token, quit the real app and use a throwaway copy of the project with its own bundle ID, Keychain service name (`TokenStore.swift`) and log file (`StatusLog.defaultFile`; the entitlements file must allow its folder). Otherwise it shares the real log, token and last check time. A wrong token starting `xoxp-` should show Slack's reason and send one notification, and setting a good one should recover.
