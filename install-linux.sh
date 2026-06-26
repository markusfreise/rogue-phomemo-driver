#!/usr/bin/env bash
# Phomemo M02 Pro — Linux driver installer
# Sets up: Python venv, CUPS printer, systemd BLE daemon, AirPrint via Avahi
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VENV="$SCRIPT_DIR/.venv"
PRINTER_NAME="Phomemo-M02-Pro"
SERVICE_NAME="phomemo-daemon"
SERVICE_DST="$HOME/.config/systemd/user/$SERVICE_NAME.service"

GREEN='\033[0;32m'; YELLOW='\033[1;33m'; RED='\033[0;31m'; NC='\033[0m'
info()  { echo -e "${GREEN}▶ $*${NC}"; }
warn()  { echo -e "${YELLOW}⚠ $*${NC}"; }
error() { echo -e "${RED}✖ $*${NC}"; exit 1; }

# ── 1. System packages ────────────────────────────────────────────────────────
info "Checking system packages…"
MISSING=()
command -v pdftoppm   &>/dev/null || MISSING+=(poppler-utils)
command -v cupsctl    &>/dev/null || MISSING+=(cups)
python3 -c 'import venv' 2>/dev/null || MISSING+=(python3-venv)

# Avahi for Bonjour/AirPrint
dpkg -l avahi-daemon &>/dev/null 2>&1 || MISSING+=(avahi-daemon)

if [[ ${#MISSING[@]} -gt 0 ]]; then
  info "Installing: ${MISSING[*]}"
  sudo apt-get update -qq
  sudo apt-get install -y "${MISSING[@]}"
fi

# ── 2. Bluetooth group ────────────────────────────────────────────────────────
if ! groups | grep -qw bluetooth; then
  warn "Adding $USER to the 'bluetooth' group (log out/in required after install)"
  sudo usermod -aG bluetooth "$USER"
fi

# ── 3. Python venv ────────────────────────────────────────────────────────────
info "Creating Python venv at ${VENV}..."
python3 -m venv "$VENV"
VENV_PY="$VENV/bin/python3"
"$VENV_PY" -m pip install --quiet --upgrade pip
"$VENV_PY" -m pip install --quiet -r "$SCRIPT_DIR/requirements.txt"
SITE_PKG=$("$VENV_PY" -c 'import site; print(site.getsitepackages()[0])')
echo "$SCRIPT_DIR" > "$SITE_PKG/phomemo.pth"
info "Python dependencies installed (bleak, Pillow)"

# ── 4. CUPS filter ────────────────────────────────────────────────────────────
info "Installing CUPS filter…"
FILTER_DST="/usr/lib/cups/filter/rastertopm02pro"
TMP_FILTER=$(mktemp)
{
  echo "#!$VENV_PY"
  tail -n +2 "$SCRIPT_DIR/cups/rastertopm02pro"
} > "$TMP_FILTER"
sudo install -m 755 "$TMP_FILTER" "$FILTER_DST"
rm "$TMP_FILTER"
info "Filter installed: $FILTER_DST"

# ── 5. PPD ────────────────────────────────────────────────────────────────────
info "Installing PPD…"
PPD_DIR="/usr/share/ppd/phomemo"
sudo mkdir -p "$PPD_DIR"
sudo install -m 644 "$SCRIPT_DIR/cups/phomemo-m02pro.ppd" \
  "$PPD_DIR/Phomemo-M02-Pro.ppd"
info "PPD installed: $PPD_DIR/Phomemo-M02-Pro.ppd"

# ── 6. Register CUPS printer ──────────────────────────────────────────────────
info "Registering CUPS printer '$PRINTER_NAME'…"
if lpstat -p "$PRINTER_NAME" &>/dev/null 2>&1; then
  sudo lpadmin -x "$PRINTER_NAME" || true
fi
sudo lpadmin \
  -p "$PRINTER_NAME" \
  -D "Phomemo M02 Pro 300 DPI" \
  -L "Bluetooth thermal printer" \
  -v "socket://127.0.0.1:9100" \
  -P "$PPD_DIR/Phomemo-M02-Pro.ppd" \
  -E
sudo cupsenable "$PRINTER_NAME"
sudo cupsaccept "$PRINTER_NAME"

# Enable CUPS to share printers over the network (needed for AirPrint from iPhone)
sudo cupsctl --share-printers
sudo systemctl restart cups
info "CUPS printer registered + sharing enabled"

# ── 7. Avahi / AirPrint ───────────────────────────────────────────────────────
info "Enabling Avahi (Bonjour for AirPrint)…"
sudo systemctl enable --now avahi-daemon
# CUPS advertises the printer via Avahi automatically when cupsctl --share-printers is set
info "AirPrint advertising active"

# ── 8. systemd user service ───────────────────────────────────────────────────
info "Installing systemd user service…"
mkdir -p "$(dirname "$SERVICE_DST")"
DAEMON_PY="$SCRIPT_DIR/phomemo/daemon.py"

sed \
  -e "s|__PYTHON__|$VENV_PY|g" \
  -e "s|__DAEMON__|$DAEMON_PY|g" \
  "$SCRIPT_DIR/systemd/phomemo-daemon.service" \
  > "$SERVICE_DST"

# Enable lingering so the user service runs without a login session
loginctl enable-linger "$USER"

systemctl --user daemon-reload
systemctl --user enable  "$SERVICE_NAME"
systemctl --user restart "$SERVICE_NAME"
info "systemd service active: $SERVICE_NAME"

# ── 9. Done ───────────────────────────────────────────────────────────────────
echo ""
echo -e "${GREEN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo -e "${GREEN}  Phomemo M02 Pro installed on Linux!${NC}"
echo ""
echo "  Devices on the same network can now print via AirPrint."
echo ""
echo "  Turn on your M02 Pro, then:"
echo "  1. Test BLE scan:  $SCRIPT_DIR/.venv/bin/python3 -m phomemo.cli scan"
echo "  2. Test print:     $SCRIPT_DIR/.venv/bin/python3 -m phomemo.cli print <image>"
echo "  3. iPhone:         Settings → Wi-Fi → same network → any app → Print"
echo ""
if groups | grep -qw bluetooth; then
  echo "  Bluetooth group: OK"
else
  echo -e "  ${YELLOW}⚠ Log out and back in for the bluetooth group to take effect.${NC}"
fi
echo ""
echo "  Daemon log:  journalctl --user -u phomemo-daemon -f"
echo -e "${GREEN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
