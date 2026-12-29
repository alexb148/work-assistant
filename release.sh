#!/bin/bash
#
# Build, sign, notarize and publish a release of Work Assistant.
#
# Usage:  ./release.sh    releases the project's current version (see ./version.sh)
#
# One-time setup required before this will work:
#   1. Store notarization credentials in the keychain:
#        xcrun notarytool store-credentials "work-assistant-notary" \
#          --apple-id "you@example.com" \
#          --team-id "5F33C6VZRX" \
#          --password "xxxx-xxxx-xxxx-xxxx"    # app-specific password
#   2. Install and authenticate the GitHub CLI:
#        brew install gh && gh auth login
#
set -euo pipefail
cd "$(dirname "$0")"

if [[ $# -gt 0 ]]; then
  echo "Usage: ./release.sh    (set the version with ./version.sh first)" >&2
  exit 1
fi
VERSION="$(./version.sh)"

if [[ -n "$(git status --porcelain)" ]]; then
  echo "There are uncommitted changes. Commit them first, so the release matches its tag." >&2
  exit 1
fi
# A tag on this same commit is fine: it means an earlier attempt is being retried.
TAGGED="$(git rev-parse -q --verify "refs/tags/v$VERSION^{commit}" || true)"
if [[ -n "$TAGGED" && "$TAGGED" != "$(git rev-parse HEAD)" ]]; then
  echo "v$VERSION is already tagged on another commit. Raise the version with ./version.sh and commit it first." >&2
  exit 1
fi

APP_NAME="Work Assistant"
SCHEME="Work Assistant"
TEAM_ID="5F33C6VZRX"
NOTARY_PROFILE="work-assistant-notary"
IDENTITY="Developer ID Application: Alex Bimpson ($TEAM_ID)"

BUILD_DIR="/tmp/work-assistant-release"
EXPORT_DIR="$BUILD_DIR/export"
ARCHIVE="$BUILD_DIR/$APP_NAME.xcarchive"
APP="$EXPORT_DIR/$APP_NAME.app"
DMG="dist/Work-Assistant-$VERSION.dmg"

rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR" dist

echo "==> Archiving $APP_NAME $VERSION (universal)"
xcodebuild -project "$APP_NAME.xcodeproj" \
  -scheme "$SCHEME" \
  -configuration Release \
  -destination 'generic/platform=macOS' \
  -archivePath "$ARCHIVE" \
  ARCHS="arm64 x86_64" \
  ONLY_ACTIVE_ARCH=NO \
  CURRENT_PROJECT_VERSION="$(date +%Y%m%d%H%M)" \
  archive

echo "==> Exporting with Developer ID signing"
cat > "$BUILD_DIR/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key>
    <string>developer-id</string>
    <key>teamID</key>
    <string>$TEAM_ID</string>
    <key>signingStyle</key>
    <string>automatic</string>
</dict>
</plist>
PLIST

xcodebuild -exportArchive \
  -archivePath "$ARCHIVE" \
  -exportPath "$EXPORT_DIR" \
  -exportOptionsPlist "$BUILD_DIR/ExportOptions.plist"

echo "==> Verifying signature"
codesign --verify --deep --strict --verbose=2 "$APP"
codesign -dv --verbose=2 "$APP" 2>&1 | grep -E "Authority=Developer ID|flags=" \
  || { echo "ERROR: app is not signed with Developer ID" >&2; exit 1; }

echo "==> Building DMG"
DMG_STAGE="$BUILD_DIR/dmg"
rm -rf "$DMG_STAGE"
mkdir -p "$DMG_STAGE"
ditto "$APP" "$DMG_STAGE/$APP_NAME.app"    # keeps the build time the app shows
ln -s /Applications "$DMG_STAGE/Applications"
rm -f "$DMG"
hdiutil create -volname "$APP_NAME" \
  -srcfolder "$DMG_STAGE" \
  -ov -format UDZO \
  "$DMG"

echo "==> Signing DMG"
codesign --force --sign "$IDENTITY" --timestamp "$DMG"

echo "==> Notarizing (this can take a few minutes)"
xcrun notarytool submit "$DMG" \
  --keychain-profile "$NOTARY_PROFILE" \
  --wait

echo "==> Stapling ticket"
xcrun stapler staple "$DMG"
xcrun stapler validate "$DMG"

echo "==> Gatekeeper check"
spctl -a -t open --context context:primary-signature -v "$DMG"

echo "==> Creating GitHub release v$VERSION"
if ! command -v gh >/dev/null 2>&1; then
  echo "gh CLI not installed - DMG is ready at $DMG, upload it manually." >&2
  exit 0
fi

git tag -a "v$VERSION" -m "Release $VERSION" 2>/dev/null || echo "Tag v$VERSION already exists, reusing."
git push origin "v$VERSION"

gh release create "v$VERSION" "$DMG" \
  --title "Work Assistant $VERSION" \
  --generate-notes

echo
echo "Done. Released v$VERSION"
echo "DMG: $DMG"
