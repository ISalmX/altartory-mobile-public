#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
if ! command -v xcodebuild >/dev/null 2>&1; then
  echo 'STOP: this build requires macOS with full Xcode installed.' >&2
  exit 1
fi
mode="${1:-simulator}"
case "$mode" in
  simulator)
    xcodebuild -project AlTartoryEV.xcodeproj -scheme AlTartoryEV -configuration Debug \
      -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
      -derivedDataPath build/DerivedData CODE_SIGNING_ALLOWED=NO build
    ;;
  test)
    if [ -z "${SIMULATOR_ID:-}" ]; then
      echo 'Set SIMULATOR_ID to an available iPhone simulator UUID from xcrun simctl list devices available.' >&2
      exit 1
    fi
    xcodebuild -project AlTartoryEV.xcodeproj -scheme AlTartoryEV -configuration Debug \
      -destination "platform=iOS Simulator,id=$SIMULATOR_ID" CODE_SIGNING_ALLOWED=NO test
    ;;
  archive)
    if [ -z "${APPLE_TEAM_ID:-}" ]; then
      echo 'Set APPLE_TEAM_ID after choosing your own signing team in Xcode.' >&2
      exit 1
    fi
    xcodebuild -project AlTartoryEV.xcodeproj -scheme AlTartoryEV -configuration Release \
      -destination 'generic/platform=iOS' -archivePath build/AlTartoryEV.xcarchive \
      DEVELOPMENT_TEAM="$APPLE_TEAM_ID" -allowProvisioningUpdates archive
    ;;
  *) echo 'Usage: bash build_on_mac.sh simulator|test|archive' >&2; exit 1 ;;
esac
