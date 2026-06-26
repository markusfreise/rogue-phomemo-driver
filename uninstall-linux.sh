#!/usr/bin/env bash
set -euo pipefail

SERVICE="phomemo-daemon"
systemctl --user stop    "$SERVICE" 2>/dev/null || true
systemctl --user disable "$SERVICE" 2>/dev/null || true
rm -f "$HOME/.config/systemd/user/$SERVICE.service"
systemctl --user daemon-reload

sudo lpadmin -x Phomemo-M02-Pro 2>/dev/null || true
sudo rm -f /usr/lib/cups/filter/rastertopm02pro
sudo rm -f /usr/share/ppd/phomemo/Phomemo-M02-Pro.ppd
sudo systemctl restart cups

echo "Done."
