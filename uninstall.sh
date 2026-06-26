#!/usr/bin/env bash
# Remove Phomemo M02 Pro driver
set -euo pipefail

PLIST="$HOME/Library/LaunchAgents/com.phomemo.daemon.plist"

echo "Stopping daemon…"
launchctl unload "$PLIST" 2>/dev/null || true
rm -f "$PLIST"

echo "Removing CUPS printer…"
sudo lpadmin -x Phomemo-M02-Pro 2>/dev/null || true

echo "Removing filter and PPD…"
sudo rm -f /usr/libexec/cups/filter/rastertopm02pro
sudo rm -f "/Library/Printers/PPDs/Contents/Resources/Phomemo-M02-Pro.ppd"

echo "Done. (venv and source files not removed — delete $(dirname "$0") manually if needed)"
