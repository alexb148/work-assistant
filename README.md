# Work Assistant

**A quiet little reminder to get out of your chair — that knows better than to interrupt your meeting.**

Work Assistant lives in your Mac's menu bar and nudges you to stand up, stretch and look away from the screen. If you use Slack, it can also remember your status through the day, so you can see when that lunch really ended. That's it. No subscriptions, no dashboards telling you how productive you were today.

## Why it's different

Most break reminders have one fatal flaw: they go off mid-sentence while you're presenting to twelve people.

Work Assistant checks whether your camera or microphone is in use, and stays silent while they are. When your call ends, it waits a full minute before saying anything — because nobody wants a notification the second they stop talking.

## What you get

- **Breaks on your schedule** — every 30, 45, 60 or 90 minutes
- **Working hours only** — set a start and end time, and pick the days it applies to
- **Meeting-aware** — silent while your camera or mic is live
- **Out of the way** — no Dock icon, no window, just a menu bar icon and a countdown to your next break
- **Your Slack status, remembered** — a week's log of your status changes, including active and away, one click away in the menu
- **Starts with your Mac** — one toggle, and you never think about it again

## Private by design

Work Assistant doesn't ask for camera or microphone permission, and it never could listen or watch even if it wanted to — it only asks macOS whether those devices are switched on. There is no analytics and no telemetry.

The only thing it ever connects to is Slack, and only if you give it a token. It reads your own status and whether you're active or away. It can't read your messages or post anything, and your token is kept in your Mac's Keychain. The log stays on your Mac, in `~/.work-assistant`, and older entries are cleared after a week, though your latest status is always kept.

## Install

Run `./build.sh --install` (you'll need Xcode). It builds the app, puts it in your Applications folder and opens it. Run it again any time to update.

Requires macOS 15.7 or later.

### Connect Slack (optional)

1. Go to [api.slack.com/apps](https://api.slack.com/apps) and create an app in your workspace.
2. Under **OAuth & Permissions**, add two **User Token Scopes**: `users.profile:read` and `users:read`.
3. Install it to your workspace and copy the **User OAuth Token**.
4. Click **Set Slack Token…** in the Work Assistant menu and paste it in.

---

Free. If it saves your back, tell someone about it.
