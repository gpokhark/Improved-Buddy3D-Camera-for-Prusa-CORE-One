#!/bin/sh
# Build the static SSH server shipped as sdcard/bin/dropbearmulti.
# Needs git, make and python3. Zig (the cross compiler) is installed into a
# temporary virtualenv, so no Docker or system-wide toolchain is needed.
#
# Usage: sh src/build_dropbear.sh [output-path]
set -e

TAG=DROPBEAR_2026.95
OUT=${1:-$(cd "$(dirname "$0")/.." && pwd)/sdcard/bin/dropbearmulti}
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

python3 -m venv "$WORK/zv"
"$WORK/zv/bin/pip" install -q ziglang

for tool in cc ar ranlib; do
    args=""
    [ $tool = cc ] && args="-target arm-linux-musleabihf -mcpu=cortex_a7"
    printf '#!/bin/sh\nexec "%s/zv/bin/python" -m ziglang %s %s "$@"\n' "$WORK" $tool "$args" > "$WORK/$tool"
    chmod +x "$WORK/$tool"
done

git clone -q --depth 1 --branch $TAG https://github.com/mkj/dropbear.git "$WORK/dropbear"
cd "$WORK/dropbear"

# Key login only, no forwarding
cat > localoptions.h <<'OPTS'
#define DROPBEAR_SVR_PASSWORD_AUTH 0
#define DROPBEAR_CLI_PASSWORD_AUTH 0
#define DROPBEAR_SVR_LOCALTCPFWD 0
#define DROPBEAR_SVR_REMOTETCPFWD 0
#define DROPBEAR_SVR_AGENTFWD 0
#define DROPBEAR_X11FWD 0
OPTS

./configure --host=arm-linux-musleabihf CC="$WORK/cc" AR="$WORK/ar" RANLIB="$WORK/ranlib" \
    --enable-static --disable-zlib --disable-syslog --disable-lastlog \
    --disable-utmp --disable-utmpx --disable-wtmp --disable-wtmpx CFLAGS=-Os LDFLAGS=-s >/dev/null
make -s PROGRAMS="dropbear dropbearkey" MULTI=1 >/dev/null 2>&1

cp dropbearmulti "$OUT"
cp LICENSE "$(dirname "$OUT")/dropbear.LICENSE"
echo "Built $OUT"
