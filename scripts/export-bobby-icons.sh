#!/bin/sh
# Exports Bobby's app icon and menu bar icon from design-src/characters/bobby-nuage.html
# into the asset catalog (headless Chrome renders the page; sips resizes).
set -e
cd "$(dirname "$0")/.."
PAGE="file://$PWD/design-src/characters/bobby-nuage.html"
CHROME="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
TMP=$(mktemp -d)
"$CHROME" --headless=new --hide-scrollbars --default-background-color=00000000 --window-size=1024,1024 --virtual-time-budget=500 --screenshot="$TMP/icon.png" "$PAGE#icon" 2>/dev/null
"$CHROME" --headless=new --hide-scrollbars --default-background-color=00000000 --window-size=1024,768 --virtual-time-budget=500 --screenshot="$TMP/mb.png" "$PAGE#mb" 2>/dev/null
A=NotchBuddy/Assets.xcassets/AppIcon.appiconset
for s in 16 32 128 256 512; do
  sips -s format png -z $s $s "$TMP/icon.png" --out "$A/icon_${s}x${s}.png" >/dev/null
  d=$((s * 2)); sips -s format png -z $d $d "$TMP/icon.png" --out "$A/icon_${s}x${s}@2x.png" >/dev/null
done
M=NotchBuddy/Assets.xcassets/MenuBarIcon.imageset
sips -z 18 24 "$TMP/mb.png" --out "$M/menubar.png" >/dev/null
sips -z 36 48 "$TMP/mb.png" --out "$M/menubar@2x.png" >/dev/null
sips -z 54 72 "$TMP/mb.png" --out "$M/menubar@3x.png" >/dev/null
rm -rf "$TMP"
echo "icônes exportées"
