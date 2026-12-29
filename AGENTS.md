# AGENTS.md

This file provides guidance to AI coding agents (Claude Code, and other agents that read AGENTS.md) when working with code in this repository.

## What this is

"Work Assistant" is a macOS menu bar app (SwiftUI, `MenuBarExtra`) that reminds the user to take breaks on a timer, but skips reminders while the camera or microphone is active (e.g. mid-call) and holds off until they've been clear for a minute. No Dock icon — it runs as an accessory app (`NSApp.setActivationPolicy(.accessory)`).

## Commands

Build a release binary into `dist/`:

```bash
./build.sh
```

This runs `xcodebuild -project "Work Assistant.xcodeproj" -scheme "Work Assistant" -configuration Release`, using a scratch `DerivedData` path in `/tmp`, and outputs `dist/Work Assistant.app`.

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

Three Swift files, all in `Work Assistant/Work Assistant/`:

- **`Work_AssistantApp.swift`** — App entry point. Defines the `AppDelegate` (sets accessory activation policy, handles foreground notification presentation) and the `MenuBarExtra` scene, which is the entire UI: toggles/pickers bound directly to `BreakReminderManager`'s `@Published` properties, plus a manual "Send Test Notification" button and Quit.
- **`BreakReminderManager.swift`** — The core state machine (`@MainActor`, `ObservableObject`). Owns all user settings (enabled, interval, working-hours window, enabled weekdays, sound), persisted individually to `UserDefaults`. It also mirrors the app's macOS login-item registration via `SMAppService.mainApp` (`launchAtLogin`) — that state lives in the system, not `UserDefaults`, and is re-read on menu open in case the user changed it in System Settings. Runs a 30s repeating `Timer` (`tick()`) that decides whether a break notification is due, checking:
  - `isEnabled` and working hours (`isWithinWorkingHours` — `enabledWeekdays`, defaulting to Mon–Fri, and `startMinutesOfDay`..`endMinutesOfDay`)
  - whether the interval has elapsed since `anchorDate` (which only resets when a notification actually fires, not on every check)
  - `SystemActivityMonitor.isCameraOrMicrophoneInUse()` — if busy, defers and remembers `lastBusyObservedAt`; requires a full clear minute after busy-ness ends before sending, to avoid interrupting a call the instant it ends.
  - On launch, `anchorDate` is seeded via `mostRecentStartOccurrence` so a fresh mid-day launch counts from "now," while an app left running overnight aligns to the working window's start rather than firing an overdue notification immediately.
- **`SystemActivityMonitor.swift`** — Low-level Core Audio / CoreMediaIO calls (`kAudioDevicePropertyDeviceIsRunningSomewhere`, `kCMIODevicePropertyDeviceIsRunningSomewhere`) to detect mic/camera use at the hardware level. Deliberately does *not* capture audio/video and does not require mic/camera permission — this distinction matters if extending this file.

State flows one way: `BreakReminderManager` is the single source of truth, constructed once in `Work_AssistantApp` as a `@StateObject` and read/written directly by the menu bar controls — there's no separate view model layer.
