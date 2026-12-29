# Work Assistant

A macOS menu bar app that reminds you to take breaks and, if you use Slack, keeps a log of your status changes.

## Features

### Break reminders

- Reminds you every 30, 45, 60 or 90 minutes.
- Only runs during the working hours and days you choose. Working hours can't run past midnight.
- Stays silent while your camera or microphone is in use. If a break comes due during a call, it waits at least a minute after the call ends.
- Shows a countdown to your next break in the menu, or says if it's waiting for a call to end or there are no more breaks today.

### Slack status log (optional)

- Checks your status, and whether you're active or away, once a minute and records each change.
- Shows recent changes in the menu, under **Status logs**.
- Keeps about a week of history in `~/.work-assistant/slack-status-log.csv`.
- Can't record changes while your Mac is asleep or the app is closed.

The app can also open at login.

## Install

Requires macOS 15.7 or later, and Xcode to build it.

```bash
./build.sh --install
```

This builds the app, puts it in your Applications folder and opens it. Run it again to update.

Allow notifications when macOS asks. Without them, break reminders won't appear.

### Connect Slack

1. Go to [api.slack.com/apps](https://api.slack.com/apps) and create an app in your workspace.
2. Under **OAuth & Permissions**, add two **User Token Scopes**: `users.profile:read` and `users:read`.
3. Install it to your workspace and copy the **User OAuth Token**.
4. Click **Set Slack Token…** in the Work Assistant menu and paste it in.

## Privacy

- **Camera and microphone:** the app only checks whether they're in use. It never captures audio or video, so it doesn't need permission.
- **Slack:** it only connects if you add a token. It reads your own status and active/away state, and can't read messages or post anything. The token is kept in your Mac's Keychain.
- **Your data:** the log stays on your Mac. There are no analytics or telemetry.
