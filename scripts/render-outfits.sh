#!/bin/bash
# render-outfits.sh — compile and run the Bobby outfit planche renderer
# NOT in CI. Run manually: bash scripts/render-outfits.sh
# Output: /tmp/bobby-outfits.png

set -e
cd "$(dirname "$0")/.."

SDK=$(xcrun --sdk macosx --show-sdk-path)

echo "Compiling renderer..."
swiftc \
  -parse-as-library \
  -sdk "$SDK" \
  -target arm64-apple-macosx15.0 \
  NotchBuddy/Sources/BobbyKit/IslandScreenGeometry.swift \
  NotchBuddy/Sources/BobbyKit/IslandTypes.swift \
  NotchBuddy/Sources/BobbyKit/BobbyWardrobe.swift \
  NotchBuddy/Sources/BobbyKit/BotEngine.swift \
  NotchBuddy/Sources/BobbyKit/BobbyOutfitDrawing.swift \
  scripts/RenderOutfits.swift \
  -framework AppKit \
  -framework SwiftUI \
  -o /tmp/bobby-render-outfits \
  2>&1

echo "Running renderer..."
/tmp/bobby-render-outfits
echo "Opening..."
open /tmp/bobby-outfits.png
