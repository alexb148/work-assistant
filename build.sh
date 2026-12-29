#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

xcodebuild -project "Work Assistant.xcodeproj" \
  -scheme "Work Assistant" \
  -configuration Release \
  -derivedDataPath /tmp/work-assistant-build \
  CONFIGURATION_BUILD_DIR="$(pwd)/dist" \
  DEPLOYMENT_POSTPROCESSING=YES \
  build

rm -rf /tmp/work-assistant-build
echo "Built: $(pwd)/dist/Work Assistant.app"
