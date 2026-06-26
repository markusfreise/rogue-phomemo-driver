#!/usr/bin/env bash
# Build PhomemoPrinter.pkg
# Run from the repo root: bash pkg/build.sh
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
STAGE="$ROOT/pkg/_stage"
OUT="$ROOT/pkg/PhomemoPrinter.pkg"
COMPONENT="$ROOT/pkg/_component.pkg"
INSTALL_DIR="/Library/Application Support/PhomemoPrinter"

echo "▶ Staging payload …"
rm -rf "$STAGE"
mkdir -p "$STAGE/$INSTALL_DIR"

# Copy driver files into the staging area
cp -r "$ROOT/phomemo"       "$STAGE/$INSTALL_DIR/"
cp -r "$ROOT/cups"          "$STAGE/$INSTALL_DIR/"
cp    "$ROOT/requirements.txt" "$STAGE/$INSTALL_DIR/"

echo "▶ Building component package …"
pkgbuild \
  --root      "$STAGE" \
  --identifier com.phomemo.driver \
  --version   1.0.0 \
  --scripts   "$ROOT/pkg/scripts" \
  --install-location / \
  "$COMPONENT"

echo "▶ Building product archive …"
productbuild \
  --distribution "$ROOT/pkg/distribution.xml" \
  --resources    "$ROOT/pkg/Resources" \
  --package-path "$(dirname "$COMPONENT")" \
  "$OUT"

rm -rf "$STAGE" "$COMPONENT"
echo ""
echo "✓ Built: $OUT  ($(du -sh "$OUT" | cut -f1))"
