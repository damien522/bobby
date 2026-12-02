#!/bin/sh
# Builds Bobby, signs it with the local "Bobby Local Signing" certificate (a stable identity, so
# macOS keeps its Accessibility, microphone… permissions across builds), installs it in
# /Applications and relaunches it.
set -e
cd "$(dirname "$0")/.."
IDENTITY="Bobby Local Signing"
APP=build/Build/Products/Release/Bobby.app

# What a new Mac needs (Xcode, Homebrew, xcodegen, cmake): installed by setup-mac.sh, which exits
# with code 2 and one instruction when the person has to act.
./scripts/setup-mac.sh
export PATH="/opt/homebrew/bin:$PATH"
./scripts/setup-signing.sh

(cd NotchBuddy && xcodegen >/dev/null)
xcodebuild -project NotchBuddy/NotchBuddy.xcodeproj -scheme NotchBuddy -configuration Release \
  -derivedDataPath build -destination 'platform=macOS' build > build.log 2>&1 \
  || { grep -E 'error:' build.log | head -20; exit 1; }
# The local voice: OmniVoice's server, built once and shipped in Resources, signed first.
./scripts/build-omnivoice.sh
mkdir -p "$APP/Contents/Resources/omnivoice"
cp build/omnivoice-bin/tts-server "$APP/Contents/Resources/omnivoice/tts-server"
codesign --force --options runtime --timestamp=none -s "$IDENTITY" "$APP/Contents/Resources/omnivoice/tts-server"
# The call's local brain: llama.cpp's server, same treatment.
./scripts/build-llama.sh
mkdir -p "$APP/Contents/Resources/llama"
cp build/llama-bin/llama-server "$APP/Contents/Resources/llama/llama-server"
codesign --force --options runtime --timestamp=none -s "$IDENTITY" "$APP/Contents/Resources/llama/llama-server"
codesign --force --deep --options runtime --timestamp=none \
  --entitlements NotchBuddy/Resources/Bobby.entitlements -s "$IDENTITY" "$APP"
codesign --verify --deep --strict "$APP"
osascript -e 'quit app "Bobby"' 2>/dev/null || true
sleep 2
ditto "$APP" /Applications/Bobby.app
open /Applications/Bobby.app
echo "Bobby installé et signé avec « $IDENTITY »."
