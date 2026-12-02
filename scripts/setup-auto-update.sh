#!/bin/bash
# Turns on Bobby's nightly update: a LaunchAgent runs scripts/auto-update.sh at 4:00 (or when the
# Mac wakes, if it slept through). --remove turns it off.
set -euo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
LABEL=fr.damien.bobby.autoupdate
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
if [ "${1:-}" = --remove ]; then rm -f "$PLIST"; echo "Mise à jour automatique de Bobby coupée."; exit 0; fi
mkdir -p "$HOME/Library/LaunchAgents" "$HOME/Library/Logs/NotchBuddy"
cat > "$PLIST" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array><string>/bin/bash</string><string>$REPO/scripts/auto-update.sh</string></array>
  <key>StartCalendarInterval</key><dict><key>Hour</key><integer>4</integer><key>Minute</key><integer>0</integer></dict>
  <key>EnvironmentVariables</key><dict><key>PATH</key><string>/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin</string></dict>
  <key>StandardErrorPath</key><string>$HOME/Library/Logs/NotchBuddy/auto-update.log</string>
</dict></plist>
PL
launchctl bootstrap "gui/$(id -u)" "$PLIST"
echo "Mise à jour automatique de Bobby activée : chaque nuit à 4 h, depuis la branche main de GitHub."
echo "Journal : ~/Library/Logs/NotchBuddy/auto-update.log"
