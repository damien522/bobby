#!/bin/sh
# Builds Bobby, signs it with the local "Bobby Local Signing" certificate (a stable identity, so
# macOS keeps its Accessibility, microphone… permissions across builds), installs it in
# /Applications and relaunches it.
set -e
cd "$(dirname "$0")/.."
IDENTITY="Bobby Local Signing"
APP=build/Build/Products/Release/Bobby.app

(cd NotchBuddy && xcodegen >/dev/null)
xcodebuild -project NotchBuddy/NotchBuddy.xcodeproj -scheme NotchBuddy -configuration Release \
  -derivedDataPath build -destination 'platform=macOS' build > build.log 2>&1 \
  || { grep -E 'error:' build.log | head -20; exit 1; }
codesign --force --deep --options runtime --timestamp=none \
  --entitlements NotchBuddy/Resources/Bobby.entitlements -s "$IDENTITY" "$APP"
codesign --verify --deep --strict "$APP"
osascript -e 'quit app "Bobby"' 2>/dev/null || true
sleep 2
ditto "$APP" /Applications/Bobby.app
open /Applications/Bobby.app
echo "Bobby installé et signé avec « $IDENTITY »."
