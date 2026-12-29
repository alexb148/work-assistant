#!/bin/bash
#
# Show or raise the app's version (semver). It's kept only in the Xcode project.
#
# Usage:  ./version.sh          show the current version
#         ./version.sh patch    1.2.3 -> 1.2.4   fixes
#         ./version.sh minor    1.2.3 -> 1.3.0   new features
#         ./version.sh major    1.2.3 -> 2.0.0   changes that break how it's used, e.g. the log format
#
set -euo pipefail
cd "$(dirname "$0")"

PROJECT="Work Assistant.xcodeproj/project.pbxproj"
VERSION="$(sed -n 's/.*MARKETING_VERSION = \(.*\);/\1/p' "$PROJECT" | sort -u)"

if [[ ! "$VERSION" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]; then
  echo "Expected one x.y.z version in the project, found: ${VERSION:-none}" >&2
  exit 1
fi
MAJOR="${BASH_REMATCH[1]}" MINOR="${BASH_REMATCH[2]}" PATCH="${BASH_REMATCH[3]}"

case "$*" in
  "") echo "$VERSION"; exit 0 ;;
  patch) NEW="$MAJOR.$MINOR.$((PATCH + 1))" ;;
  minor) NEW="$MAJOR.$((MINOR + 1)).0" ;;
  major) NEW="$((MAJOR + 1)).0.0" ;;
  *) echo "Usage: ./version.sh [patch|minor|major]" >&2; exit 1 ;;
esac

sed -i '' "s/MARKETING_VERSION = .*;/MARKETING_VERSION = $NEW;/" "$PROJECT"
echo "$VERSION -> $NEW"
