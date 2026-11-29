#!/bin/sh
# Builds Bobby for another Mac (docs/DISTRIBUTION.md): signed with a Developer ID, notarized by
# Apple, stapled, in a DMG. Needs an Apple Developer account (the user's purchase) and:
#   IDENTITY        "Developer ID Application: First Last (TEAMID)"
#   NOTARY_PROFILE  the name given to `xcrun notarytool store-credentials`
# SKIP_NOTARIZE=1 builds and signs the DMG without sending it to Apple (a dry run).
# Output: build/Bobby.dmg
set -e
cd "$(dirname "$0")/.."
: "${IDENTITY:?Set IDENTITY to your Developer ID Application certificate name}"
APP=build/Build/Products/Release/Bobby.app
DMG=build/Bobby.dmg

(cd NotchBuddy && xcodegen >/dev/null)
xcodebuild -project NotchBuddy/NotchBuddy.xcodeproj -scheme NotchBuddy -configuration Release \
  -derivedDataPath build -destination 'platform=macOS' build > build.log 2>&1 \
  || { grep -E 'error:' build.log | head -20; exit 1; }

# The local voice and the call's brain, signed first (inside out), with a secure timestamp.
./scripts/build-omnivoice.sh
./scripts/build-llama.sh
mkdir -p "$APP/Contents/Resources/omnivoice" "$APP/Contents/Resources/llama"
cp build/omnivoice-bin/tts-server "$APP/Contents/Resources/omnivoice/tts-server"
cp build/llama-bin/llama-server "$APP/Contents/Resources/llama/llama-server"
for bin in "$APP/Contents/Resources/omnivoice/tts-server" "$APP/Contents/Resources/llama/llama-server"; do
  codesign --force --options runtime --timestamp -s "$IDENTITY" "$bin"
done
codesign --force --deep --options runtime --timestamp \
  --entitlements NotchBuddy/Resources/Bobby.entitlements -s "$IDENTITY" "$APP"
codesign --verify --deep --strict "$APP"

# A DMG with the app and a link to Applications.
rm -rf build/dmg "$DMG"
mkdir -p build/dmg
ditto "$APP" build/dmg/Bobby.app
ln -s /Applications build/dmg/Applications
hdiutil create -volname "Bobby" -srcfolder build/dmg -ov -format UDZO "$DMG" >/dev/null
codesign --force --timestamp -s "$IDENTITY" "$DMG"

if [ "${SKIP_NOTARIZE:-0}" = "1" ]; then
  echo "DMG signé (sans notarisation) : $DMG"
  exit 0
fi
: "${NOTARY_PROFILE:?Set NOTARY_PROFILE (xcrun notarytool store-credentials)}"
xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$DMG"
spctl --assess --type open --context context:primary-signature -v "$DMG"
echo "Prêt à envoyer : $DMG"
