#!/usr/bin/env bash
# Phomemo M02 Pro — macOS driver installer
# Sets up: Python venv, CUPS printer, launchd BLE daemon, AirPrint
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VENV="$SCRIPT_DIR/.venv"
PLIST_LABEL="com.phomemo.daemon"
PLIST_DST="$HOME/Library/LaunchAgents/$PLIST_LABEL.plist"
PRINTER_NAME="Phomemo-M02-Pro"

# ── colours ────────────────────────────────────────────────────────────────────
GREEN='\033[0;32m'; YELLOW='\033[1;33m'; RED='\033[0;31m'; NC='\033[0m'
info()  { echo -e "${GREEN}▶ $*${NC}"; }
warn()  { echo -e "${YELLOW}⚠ $*${NC}"; }
error() { echo -e "${RED}✖ $*${NC}"; exit 1; }

# ── 1. Python 3 ───────────────────────────────────────────────────────────────
info "Checking Python 3…"
PYTHON=$(command -v python3 || true)
[[ -z "$PYTHON" ]] && error "Python 3 not found. Install via: brew install python"
PY_VER=$("$PYTHON" -c 'import sys; print(sys.version_info[:2])')
info "Found $PYTHON  ($PY_VER)"

# ── 2. poppler (pdftoppm) ─────────────────────────────────────────────────────
info "Checking for pdftoppm (poppler)…"
PDFTOPPM=$(command -v pdftoppm \
  || command -v /opt/homebrew/bin/pdftoppm \
  || command -v /usr/local/bin/pdftoppm \
  || true)
if [[ -z "$PDFTOPPM" ]]; then
  warn "pdftoppm not found."
  if command -v brew &>/dev/null; then
    info "Installing poppler via Homebrew…"
    brew install poppler
    PDFTOPPM=$(command -v pdftoppm)
  else
    error "Homebrew not found. Install poppler manually: https://brew.sh then: brew install poppler"
  fi
fi
info "pdftoppm: $PDFTOPPM"

# ── 3. Python venv + dependencies ─────────────────────────────────────────────
info "Creating Python venv at ${VENV}..."
"$PYTHON" -m venv "$VENV"
VENV_PY="$VENV/bin/python3"
"$VENV_PY" -m pip install --quiet --upgrade pip
"$VENV_PY" -m pip install --quiet -r "$SCRIPT_DIR/requirements.txt"
# Add project root to venv path so 'import phomemo' works
SITE_PKG=$("$VENV_PY" -c 'import site; print(site.getsitepackages()[0])')
echo "$SCRIPT_DIR" > "$SITE_PKG/phomemo.pth"
info "Python dependencies installed (bleak, Pillow)"

# ── 4. CUPS filter ────────────────────────────────────────────────────────────
info "Installing CUPS filter…"
FILTER_DST="/usr/libexec/cups/filter/rastertopm02pro"
FILTER_SRC="$SCRIPT_DIR/cups/rastertopm02pro"

# Rewrite shebang to point at the venv Python
TMP_FILTER=$(mktemp)
{
  echo "#!$VENV_PY"
  tail -n +2 "$FILTER_SRC"
} > "$TMP_FILTER"

sudo install -m 755 "$TMP_FILTER" "$FILTER_DST"
rm "$TMP_FILTER"
info "Filter installed: $FILTER_DST"

# ── 5. PPD ────────────────────────────────────────────────────────────────────
info "Installing PPD…"
PPD_DIR="/Library/Printers/PPDs/Contents/Resources"
sudo mkdir -p "$PPD_DIR"
sudo install -m 644 "$SCRIPT_DIR/cups/phomemo-m02pro.ppd" \
  "$PPD_DIR/Phomemo-M02-Pro.ppd"
info "PPD installed"

# ── 6. Register CUPS printer ──────────────────────────────────────────────────
info "Registering CUPS printer '$PRINTER_NAME'…"
# Remove stale entry if it exists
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
info "CUPS printer registered"

# ── 7. launchd agent ──────────────────────────────────────────────────────────
info "Installing launchd agent…"
DAEMON_PY="$SCRIPT_DIR/phomemo/daemon.py"

sed \
  -e "s|__PYTHON__|$VENV_PY|g" \
  -e "s|__DAEMON__|$DAEMON_PY|g" \
  "$SCRIPT_DIR/launchd/com.phomemo.daemon.plist.template" \
  > "$PLIST_DST"
chmod 644 "$PLIST_DST"

# Unload first in case it was previously loaded
launchctl unload "$PLIST_DST" 2>/dev/null || true
launchctl load -w "$PLIST_DST"
info "launchd agent loaded (starts on every login)"

# ── 8. done ───────────────────────────────────────────────────────────────────
echo ""
echo -e "${GREEN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo -e "${GREEN}  Phomemo M02 Pro installed successfully!${NC}"
echo ""
echo "  Next steps:"
echo "  1. Turn on your M02 Pro."
echo "  2. Run:  $SCRIPT_DIR/.venv/bin/python3 -m phomemo.cli scan"
echo "     (This triggers macOS Bluetooth permission — approve it.)"
echo "  3. Print from any app:  File → Print → Phomemo-M02-Pro"
echo "  4. iPhone / iPad: same printer appears as AirPrint automatically"
echo "     (Mac must be on the same Wi-Fi network and awake)"
echo ""
echo "  Daemon log:  tail -f /tmp/phomemo-daemon.log"
echo "  Test print:  $SCRIPT_DIR/.venv/bin/python3 -m phomemo.cli print <image>"
echo -e "${GREEN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
