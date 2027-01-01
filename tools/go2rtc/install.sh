#!/usr/bin/env bash
# Install go2rtc on a Raspberry Pi (OctoPi or Raspberry Pi OS) to turn the
# Buddy3D RTSP stream into HTTP. Tests the stream before installing the service.
#
#   sudo bash install.sh <camera-ip> [width]
set -euo pipefail

INSTALL_DIR=${INSTALL_DIR:-/opt/go2rtc}
UNIT=${UNIT_DIR:-/etc/systemd/system}/go2rtc.service
URL=https://github.com/AlexxIT/go2rtc/releases/latest/download
API=http://127.0.0.1:1984

die() { echo "Error: $*" >&2; exit 1; }

CAM=${1:-}
WIDTH=${2:-1280}
[[ $CAM =~ ^[A-Za-z0-9.-]+$ ]] || die "usage: sudo bash install.sh <camera-ip> [width]"
[[ $WIDTH =~ ^[0-9]+$ ]] || die "width must be a number"
[ "$(id -u)" -eq 0 ] || die "run with sudo"
command -v systemctl >/dev/null || die "this needs systemd"

if ! command -v ffmpeg >/dev/null || ! command -v curl >/dev/null; then
    echo "Installing ffmpeg and curl..."
    apt-get update
    apt-get install -y ffmpeg curl
fi

case "$(dpkg --print-architecture)" in
    arm64) ARCH=arm64 ;;
    armhf) if [ "$(uname -m)" = armv6l ]; then ARCH=armv6; else ARCH=arm; fi ;;
    amd64) ARCH=amd64 ;;
    *) die "unsupported architecture" ;;
esac

TMP=$(mktemp -d)
PID=""
RESTART=""
cleanup() {
    if [ -n "$PID" ]; then kill "$PID" 2>/dev/null || true; wait "$PID" 2>/dev/null || true; fi
    if [ -n "$RESTART" ]; then systemctl start go2rtc || true; fi
    rm -rf "$TMP"
}
trap cleanup EXIT

echo "Downloading go2rtc ($ARCH)..."
curl -fL --retry 3 -o "$TMP/go2rtc" "$URL/go2rtc_linux_$ARCH"
chmod 755 "$TMP/go2rtc"

cat > "$TMP/go2rtc.yaml" <<YAML
api:
  listen: ":1984"
rtsp:
  listen: "127.0.0.1:8554"
webrtc:
  listen: ""
streams:
  buddy: rtsp://$CAM/live
  buddy_mjpeg: ffmpeg:buddy#video=mjpeg#width=$WIDTH
YAML

# A running copy holds port 1984. It is restarted if anything below fails.
if systemctl is-active --quiet go2rtc 2>/dev/null; then
    systemctl stop go2rtc
    RESTART=1
fi
curl -s -m 3 -o /dev/null "$API/" && die "something else is already using port 1984"

echo "Testing the stream from $CAM (up to 60 s)..."
"$TMP/go2rtc" -config "$TMP/go2rtc.yaml" > "$TMP/go2rtc.log" 2>&1 &
PID=$!
OK=""
for _ in $(seq 1 12); do
    sleep 2
    kill -0 "$PID" 2>/dev/null || break
    if curl -fs -m 3 -o "$TMP/frame.jpg" "$API/api/frame.jpeg?src=buddy_mjpeg" && [ -s "$TMP/frame.jpg" ]; then
        OK=1
        break
    fi
done
if [ -z "$OK" ]; then
    cat "$TMP/go2rtc.log" >&2
    die "no picture from the camera. Check the IP and that RTSP is on in the camera's web UI. Nothing was installed."
fi
kill "$PID"; wait "$PID" 2>/dev/null || true; PID=""
echo "Test passed."

mkdir -p "$INSTALL_DIR"
if [ -f "$INSTALL_DIR/go2rtc.yaml" ] && ! cmp -s "$TMP/go2rtc.yaml" "$INSTALL_DIR/go2rtc.yaml"; then
    BACKUP="$INSTALL_DIR/go2rtc.yaml.bak.$(date +%Y%m%d%H%M%S)"
    cp "$INSTALL_DIR/go2rtc.yaml" "$BACKUP"
    echo "Old config saved as $BACKUP"
fi
install -m 755 "$TMP/go2rtc" "$INSTALL_DIR/go2rtc"
install -m 644 "$TMP/go2rtc.yaml" "$INSTALL_DIR/go2rtc.yaml"

cat > "$UNIT" <<UNITFILE
[Unit]
Description=go2rtc (Buddy3D RTSP to HTTP)
After=network-online.target
Wants=network-online.target

[Service]
DynamicUser=yes
ExecStart=$INSTALL_DIR/go2rtc -config $INSTALL_DIR/go2rtc.yaml
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
UNITFILE

systemctl daemon-reload
systemctl enable go2rtc
systemctl restart go2rtc
RESTART=""
sleep 2
systemctl is-active --quiet go2rtc || die "the service did not start. See: journalctl -u go2rtc"

IP=$(hostname -I 2>/dev/null | awk '{print $1}') || true
IP=${IP:-<pi-ip>}
cat <<MSG

Installed. Set these in OctoPrint (Settings > Webcam & Timelapse):
  Stream URL:   http://$IP:1984/api/stream.mjpeg?src=buddy_mjpeg
  Snapshot URL: http://127.0.0.1:1984/api/frame.jpeg?src=buddy_mjpeg
Live view:      http://$IP:1984/stream.html?src=buddy
MSG
