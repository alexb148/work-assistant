#!/bin/bash
#
# Build Work Assistant into dist/.
#
# Usage:  ./build.sh              build only
#         ./build.sh --install    run the tests, build, then replace and reopen the installed app
#
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="Work Assistant"
APP="$(pwd)/dist/$APP_NAME.app"
INSTALL_DIR="${INSTALL_DIR:-/Applications}"
INSTALL_DIR="${INSTALL_DIR%/}"

INSTALL=false
case "${1:-}" in
  "") ;;
  --install) INSTALL=true ;;
  *) echo "Usage: ./build.sh [--install]" >&2; exit 1 ;;
esac

if $INSTALL; then ./test.sh; fi

xcodebuild -project "$APP_NAME.xcodeproj" \
  -scheme "$APP_NAME" \
  -configuration Release \
  -derivedDataPath /tmp/work-assistant-build \
  CONFIGURATION_BUILD_DIR="$(pwd)/dist" \
  DEPLOYMENT_POSTPROCESSING=YES \
  build

rm -rf /tmp/work-assistant-build
echo "Built: $APP"

if $INSTALL; then
  DEST="$INSTALL_DIR/$APP_NAME.app"
  # Copy first, so the old app is only removed once the new one is ready beside it.
  rm -rf "$DEST.new"
  ditto "$APP" "$DEST.new"

  # A trial install into another folder leaves the running app alone.
  if [[ "$INSTALL_DIR" == /Applications ]]; then
    pkill -x "$APP_NAME" || true
    for _ in {1..50}; do pgrep -x "$APP_NAME" >/dev/null || break; sleep 0.1; done
    if pgrep -x "$APP_NAME" >/dev/null; then
      rm -rf "$DEST.new"
      echo "$APP_NAME didn't quit, so the installed app hasn't been changed. Quit it and try again." >&2
      exit 1
    fi
  fi

  rm -rf "$DEST"
  mv "$DEST.new" "$DEST"
  echo "Installed: $DEST"
  if [[ "$INSTALL_DIR" == /Applications ]]; then open "$DEST"; fi
fi
