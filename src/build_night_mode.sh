#!/bin/sh
# Build the static night mode helper shipped as sdcard/bin/night_mode.
# Needs python3; Zig is installed into a temporary virtualenv.
#
# Usage: sh src/build_night_mode.sh [output-path]
set -e

SRC=$(cd "$(dirname "$0")" && pwd)
OUT=${1:-$SRC/../sdcard/bin/night_mode}
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

python3 -m venv "$WORK/zv"
"$WORK/zv/bin/pip" install -q ziglang
"$WORK/zv/bin/python" -m ziglang cc -target arm-linux-musleabihf -mcpu=cortex_a7 \
    -static -Os -s -Wall -o "$OUT" "$SRC/night_mode.c"
echo "Built $OUT"
