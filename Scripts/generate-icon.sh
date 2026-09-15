#!/bin/bash
# Generates Scripts/AppIcon.icns from generate-icon.swift. Run once, or
# again after Claude Design produces real artwork to replace this
# placeholder (at which point AppIcon.icns should come from real design
# files instead — this script is a stopgap, not a permanent pipeline).
set -euo pipefail
cd "$(dirname "$0")"

TMP_DIR=$(mktemp -d)
swift generate-icon.swift "$TMP_DIR"
iconutil -c icns "$TMP_DIR/AppIcon.iconset" -o AppIcon.icns
rm -rf "$TMP_DIR"
echo "Wrote Scripts/AppIcon.icns"
