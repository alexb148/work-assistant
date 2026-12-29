#!/bin/bash
# Runs the tests. They don't launch the app or touch the real log, token or Slack account.
set -euo pipefail
cd "$(dirname "$0")"

LOG="$(mktemp -t work-assistant-tests)"
trap 'rm -f "$LOG"' EXIT

if ! xcodebuild -project "Work Assistant.xcodeproj" \
  -scheme "Work Assistant" \
  -destination "platform=macOS,arch=$(uname -m)" \
  -derivedDataPath /tmp/work-assistant-tests \
  test > "$LOG" 2>&1; then
  grep -E "error:|recorded an issue" "$LOG" | sort -u || tail -40 "$LOG"
  echo "Tests failed" >&2
  exit 1
fi
grep -E "Test run with" "$LOG" || true
echo "Tests passed"
