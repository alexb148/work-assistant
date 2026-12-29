# AGENTS.md

This file provides guidance to AI coding agents (Claude Code, and other agents that read AGENTS.md) when working with code in this repository.

## What this is

"Work Assistant" is a macOS menu bar app (SwiftUI, `MenuBarExtra`) that reminds the user to take breaks on a timer, but skips reminders while the camera or microphone is active (e.g. mid-call) and holds off until they've been clear for a minute. It also checks the user's own Slack status and active/away state once a minute. No Dock icon — it runs as an accessory app (`NSApp.setActivationPolicy(.accessory)`).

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

There is no test target in this project and no CLI-based test runner — verification is manual (build and run the app, or open the project in Xcode and run the "Work Assistant" scheme).

To just build/check without producing `dist/` output, use Xcode directly or:

```bash
xcodebuild -project "Work Assistant.xcodeproj" -scheme "Work Assistant" -configuration Debug build
```

## Documentation

`README.md` is the public-facing, sales/marketing-oriented description of the app — short, benefit-led, aimed at users rather than developers. Keep it up to date whenever a change affects what a user would see or care about: new or changed features, settings and their available options, the privacy story, system requirements, or install/download instructions. Purely internal refactors don't need a README change. Keep the tone and length as they are — don't turn it into developer documentation; that's what this file is for.

## Architecture

All Swift files are in `Work Assistant/Work Assistant/`:

- **`Work_AssistantApp.swift`** — App entry point. Defines the `AppDelegate` (sets accessory activation policy, handles foreground notification presentation) and the `MenuBarExtra` scene, which is the whole panel: toggles/pickers bound directly to `BreakReminderManager`'s `@Published` properties, the `SlackStatusSection`, a manual "Send Test Notification" button and Quit. `AppDelegate` also owns and starts `SlackStatusManager`.
- **`BreakReminderManager.swift`** — The core state machine (`@MainActor`, `ObservableObject`). Owns all user settings (enabled, interval, working-hours window, enabled weekdays, sound), persisted individually to `UserDefaults`. It also mirrors the app's macOS login-item registration via `SMAppService.mainApp` (`launchAtLogin`) — that state lives in the system, not `UserDefaults`, and is re-read on menu open in case the user changed it in System Settings. Runs a 30s repeating `Timer` (`tick()`) that decides whether a break notification is due, checking:
  - `isEnabled` and working hours (`isWithinWorkingHours` — `enabledWeekdays`, defaulting to Mon–Fri, and `startMinutesOfDay`..`endMinutesOfDay`)
  - whether the interval has elapsed since `anchorDate` (which only resets when a notification actually fires, not on every check)
  - `SystemActivityMonitor.isCameraOrMicrophoneInUse()` — if busy, defers and remembers `lastBusyObservedAt`; requires a full clear minute after busy-ness ends before sending, to avoid interrupting a call the instant it ends.
  - On launch, `anchorDate` is seeded via `mostRecentStartOccurrence` so a fresh mid-day launch counts from "now," while an app left running overnight aligns to the working window's start rather than firing an overdue notification immediately.
- **`SystemActivityMonitor.swift`** — Low-level Core Audio / CoreMediaIO calls (`kAudioDevicePropertyDeviceIsRunningSomewhere`, `kCMIODevicePropertyDeviceIsRunningSomewhere`) to detect mic/camera use at the hardware level. Deliberately does *not* capture audio/video and does not require mic/camera permission — this distinction matters if extending this file.
- **`SlackStatusManager.swift`** — Polls Slack every 60s (`@MainActor`, `ObservableObject`) and publishes the current status and any problem. Owned by `AppDelegate` and started in `applicationDidFinishLaunching`, so it runs without the panel being opened. Runs all day: the "Enabled" switch and working hours only affect break reminders. Stops on sleep and checks straight away on wake.
- **`SlackClient.swift`** — Makes the two requests below. A check only counts if both succeed. Separates "Slack refused" (`rejected`) from "try again later" (`unreachable`).
- **`TokenStore.swift`** — Reads and saves the Slack token in the Keychain.
- **`SlackStatusSection.swift`** — The Slack part of the panel, the token prompt, and how a status is worded.

State flows one way: `BreakReminderManager` and `SlackStatusManager` are independent, each the single source of truth for its feature, and the panel reads and writes them directly — there's no separate view model layer.

## Slack

- Slack keeps two separate things: a custom status (emoji and text, `users.profile.get`, scope `users.profile:read`) and presence (`active` or `away`, `users.getPresence`, scope `users:read`). Both are needed, and both are **user** token scopes.
- The app asks Slack's servers, not the Slack desktop app, so it works with Slack closed. The user then shows as away.
- Slack marks a user away after 10 minutes without activity.
- The token (`xoxp-…`) is stored in the login Keychain as service `Work Assistant`, account `slack-user-token`. Never put it in a file, a log or the repo. Slack token rotation must stay off, as the app doesn't renew tokens.
- Debug builds save the `SLACK_TOKEN` environment variable to the Keychain at launch if it's set, which avoids the prompt during development.
- The sandbox is on. Network access comes from `ENABLE_OUTGOING_NETWORK_CONNECTIONS` in the project file.
