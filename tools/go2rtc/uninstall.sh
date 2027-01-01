#!/usr/bin/env bash
# Remove what install.sh added. ffmpeg stays: OctoPrint uses it for timelapses.
#
#   sudo bash uninstall.sh
set -euo pipefail

INSTALL_DIR=${INSTALL_DIR:-/opt/go2rtc}
UNIT=${UNIT_DIR:-/etc/systemd/system}/go2rtc.service

[ "$(id -u)" -eq 0 ] || { echo "Error: run with sudo" >&2; exit 1; }

if [ -f "$UNIT" ]; then
    systemctl disable --now go2rtc
    rm -f "$UNIT"
    systemctl daemon-reload
fi
rm -f "$INSTALL_DIR/go2rtc" "$INSTALL_DIR/go2rtc.yaml" "$INSTALL_DIR"/go2rtc.yaml.bak.*
if [ -d "$INSTALL_DIR" ]; then
    rmdir "$INSTALL_DIR" 2>/dev/null || echo "Kept $INSTALL_DIR: it holds files that install.sh did not create."
fi

echo "go2rtc removed. Clear or change the webcam URLs in OctoPrint's settings."
