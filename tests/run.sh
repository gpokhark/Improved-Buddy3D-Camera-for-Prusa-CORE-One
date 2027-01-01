#!/bin/sh
# Host tests for the SD card overlay. No camera needed: sh tests/run.sh
cd "$(dirname "$0")/.." || exit 1
ROOT=$PWD
T=$(mktemp -d) || exit 1
LISTENER=""
trap '[ -n "$LISTENER" ] && kill "$LISTENER" 2>/dev/null; rm -rf "$T"' EXIT
FAILED=0

check() { # check <name> <command...>
    _name=$1; shift
    if "$@" >/dev/null 2>&1; then echo "ok   $_name"; else echo "FAIL $_name"; FAILED=1; fi
}
has() { grep -q -- "$2" "$1"; }
lacks() { ! grep -q -- "$2" "$1"; }

for f in sdcard/*.sh sdcard/web/*.sh; do check "syntax $f" sh -n "$f"; done
# The camera's BusyBox has no rmdir; a silent failure here froze the preview
for f in sdcard/*.sh sdcard/web/*.sh; do check "no rmdir in $f" lacks "$f" '^[^#]*rmdir '; done

# ---------------------------------------------------------------- helpers ---
. sdcard/lib.sh
for v in 'plain' 'a|b' 'a&b' 'back\slash' 'sp ace "q" $x /'; do
    got=$(echo "ssid=old" | sed "s|^ssid=.*|ssid=$(sed_escape "$v")|")
    check "sed_escape $v" test "$got" = "ssid=$v"
done
LONG=$(printf '%080d' 0)
check "b64 long input is one complete line" test "$(b64 "$LONG")" = "$(printf '%s' "$LONG" | base64 | tr -d '\n')"

echo 'n=0; [ -f "$1" ] && n=$(cat "$1"); echo $((n + 1)) > "$1"; [ "$n" -ge 2 ]' > "$T/flaky.sh"
SUPERVISE_DELAY=0 supervise "$T/sv.log" sh "$T/flaky.sh" "$T/count"
wait
check "supervise restarts until a clean exit" test "$(cat "$T/count")" = 3

# ---------------------------------------------------- infrared brightness ---
SETTINGS=$T/ir.ini; IR_ENABLE=$T/ir.en; IR_DUTY=$T/ir.duty
: > "$SETTINGS"; echo 1 > "$IR_ENABLE"; echo 8000 > "$IR_DUTY"
if apply_ir_brightness; then r=1; else r=0; fi
check "unset brightness leaves the LEDs alone" test "$r$(cat "$IR_DUTY")" = 08000
echo ir_brightness=35 > "$SETTINGS"; apply_ir_brightness; check "brightness applied in night" test "$(cat "$IR_DUTY")" = 3500
echo 0 > "$IR_ENABLE"; echo 0 > "$IR_DUTY"; apply_ir_brightness; check "LEDs stay off in day" test "$(cat "$IR_DUTY")" = 0
for bad in 101 -1 x '' 1000; do
    if valid_ir_brightness "$bad"; then r=1; else r=0; fi; check "brightness refused: '$bad'" test $r = 0
done

# ------------------------------------------------------------- night mode ---
SETTINGS=$T/nm.ini
for pair in ':auto' 'ir_mode=1:auto' 'ir_mode=0:day' 'ir_mode=2:night' 'night_mode=day:day'; do
    echo "${pair%:*}" > "$SETTINGS"
    check "night mode from '${pair%:*}'" test "$(night_mode_setting)" = "${pair#*:}"
done
check "firmware codes" test "$(night_mode_code day)$(night_mode_code night)$(night_mode_code auto)" = 123

echo 'night_mode=custom' > "$SETTINGS"
CONFIG=$T/nm.cfg; LIGHT_ADC=$T/nm.adc; NIGHT_HELPER=$T/helper
# the fake helper records the call and updates the camera config like lp_app
printf '#!/bin/sh\necho "$1" >> "%s/nm.log"; case $1 in day) c=1;; night) c=2;; esac; echo ir_mode=$c > "%s"\n' "$T" "$CONFIG" > "$NIGHT_HELPER"; chmod +x "$NIGHT_HELPER"
echo ir_mode=3 > "$CONFIG"
for pair in 394:1 908:19 973:26 946:22 1023:33 0:0; do
    echo "${pair%:*}" > "$LIGHT_ADC"
    check "light level for adc ${pair%:*}" test "$(light_level)" = "${pair#*:}"
done
NA_STATE=""
echo 908 > "$LIGHT_ADC"; night_auto_step; check "custom picks day at once" test "$NA_STATE" = day
echo 1000 > "$LIGHT_ADC"; for i in 1 2 3 4; do night_auto_step; done; check "four dark readings are not enough" test "$NA_STATE" = day
night_auto_step; check "fifth dark reading gives night" test "$NA_STATE" = night
echo 960 > "$LIGHT_ADC"; for i in 1 2 3 4 5 6; do night_auto_step; done; check "between the limits keeps night" test "$NA_STATE" = night
echo ir_mode=1 > "$CONFIG"; night_auto_step; check "outside change is undone" grep -q ir_mode=2 "$CONFIG"
echo night_mode=auto > "$SETTINGS"; : > "$T/nm.log"
if night_auto_step; then r=1; else r=0; fi
check "loop is idle outside custom" test "$r$(wc -c < "$T/nm.log" | tr -d ' ')" = 00

for c in '137 700 yes' '139 301 yes' '137 200 no' '0 700 no' '1 700 no'; do
    set -- $c
    if should_restart_camera $1 $2; then r=yes; else r=no; fi
    check "restart after exit $1 at ${2}s: $3" test $r = $3
done
MEMINFO=$T/meminfo
echo 'MemAvailable:    1800 kB' > "$MEMINFO"; check "low memory detected" low_memory
echo 'MemAvailable:    4600 kB' > "$MEMINFO"
if low_memory; then r=1; else r=0; fi; check "normal memory is not low" test $r = 0

PROC=$T/proc; mkdir -p "$PROC/12" "$PROC/34"; echo wpa_supplicant > "$PROC/12/comm"; echo sh > "$PROC/34/comm"
check "process found by name" test "$(pids_named wpa_supplicant)" = 12

# ------------------------------------------------------------ web handler ---
SD=$T/sd; TMP=$T/tmp
mkdir -p "$SD/snapshots" "$SD/timelapse/s1" "$SD/logs" "$TMP"
sed "s|/tmp/|$TMP/|g" sdcard/lib.sh > "$SD/lib.sh"
: > "$T/hosts"; : > "$T/xhr.ini"
sed -e "s|^SD=/mnt/sdcard|SD=$SD|" -e "s|^HOSTS=/etc/hosts|HOSTS=$T/hosts|" \
    -e "s|^CONFIG=.*|CONFIG=$T/xhr.ini|" -e "s|/tmp/|$TMP/|g" \
    sdcard/web/handler.sh > "$T/handler.sh"
mkdir "$T/bin"
for c in mount sync reboot; do printf '#!/bin/sh\n' > "$T/bin/$c"; chmod +x "$T/bin/$c"; done

get() { printf 'GET %s HTTP/1.0\r\n\r\n' "$1" | PATH="$T/bin:$PATH" sh "$T/handler.sh" > "$T/out" 2>/dev/null; }
post() { printf 'POST %s HTTP/1.0\r\nContent-Length: %d\r\n\r\n%s' "$1" "${#2}" "$2" |
    PATH="$T/bin:$PATH" sh "$T/handler.sh" > "$T/out" 2>/dev/null; }
status() { has "$T/out" "^HTTP/1.0 $1"; }

echo "wifi_password=secret" > "$SD/buddy_settings.ini"
echo img > "$SD/snapshots/a.jpg"
get /file/snapshots/a.jpg; check "media download allowed" status 200
for u in buddy_settings.ini %62uddy_settings.ini snapshots/%2e%2e/buddy_settings.ini /buddy_settings.ini lib.sh; do
    get "/file/$u"; check "download refused: $u" status 403
done

printf '#!/bin/sh\necho "$1" >> "%s/switched"\n' "$T" > "$TMP/night_mode"; chmod +x "$TMP/night_mode"
post /save/irmode night_mode=night
check "night mode saved" has "$SD/buddy_settings.ini" '^night_mode=night$'
check "night mode switched live" has "$T/switched" '^night$'
check "live switch needs no restart" test ! -e "$TMP/buddy_settings_changed"
post /save/irmode night_mode=bogus; check "bad night mode rejected" lacks "$SD/buddy_settings.ini" 'bogus'
# custom limits
echo 908 > "$T/adc"
sed "s|^LIGHT_ADC=.*|LIGHT_ADC=$T/adc|" "$SD/lib.sh" > "$T/lib" && mv "$T/lib" "$SD/lib.sh"
post /save/nightlimits 'night_above=20&night_below=16'
check "limits saved" has "$SD/buddy_settings.ini" '^night_above=20$'
for bad in 'night_above=16&night_below=20' 'night_above=40&night_below=2' 'night_above=x&night_below=2' 'night_above=20&night_below=19'; do
    post /save/nightlimits "$bad"; check "limits refused: $bad" has "$T/out" 'error=limits'
done
check "refused limits not saved" lacks "$SD/buddy_settings.ini" '=40$'
: > "$T/switched"
post /save/irmode night_mode=custom
check "custom starts from the current light" has "$T/switched" '^day$'
get /capture; check "capture page shows the reading" has "$T/out" 'Light reading now: <b>19</b>'
check "capture page shows the limit ranges" has "$T/out" 'Min 3, max 32'

post /save/irbrightness ir_brightness=45
check "brightness saved" has "$SD/buddy_settings.ini" '^ir_brightness=45$'
post /save/irbrightness ir_brightness=500
check "bad brightness not saved" lacks "$SD/buddy_settings.ini" '=500$'
get /capture; check "capture page has the slider" has "$T/out" 'name="ir_brightness" min="0" max="100" step="5" value="45"'
check "releasing the slider sends it" has "$T/out" 'onchange="this.form.submit()"'

post /save/security 'ssh_enabled=1'; check "ssh toggle saved" has "$SD/buddy_settings.ini" '^ssh_enabled=1$'
post /save/settings 'lan_only=1&cloud_enabled=1&ota_updates_enabled=1'
check "lan only saved" has "$SD/buddy_settings.ini" '^lan_only=1$'
check "lan only blocks cloud" has "$T/hosts" 'connect.prusa3d.com'
check "lan only blocks updates" has "$T/hosts" 'connect-ota.prusa3d.com'
post /save/settings 'camera_name=x%0Atelnet_enabled%3D1'
check "newline cannot inject a setting" lacks "$SD/buddy_settings.ini" '^telnet_enabled=1'

# fresh JPEG, with a fake grabber
printf '#!/bin/sh\nhead -c 2000 /dev/zero > "$1"\n' > "$TMP/snapshot_grabber"; chmod +x "$TMP/snapshot_grabber"
get /still.jpg; check "still is fresh" has "$T/out" 'X-Snapshot: fresh'
check "still releases the lock" test ! -d "$TMP/buddy_snapshot.lock"
# preview: captured only when requested
rm -f "$TMP/buddy_snapshot.jpg"
get /snapshot.jpg; check "preview captured on request" status 200
printf '#!/bin/sh\necho x >> "%s/grabs"; head -c 2000 /dev/zero > "$1"\n' "$T" > "$TMP/snapshot_grabber"
get /snapshot.jpg; check "recent preview is reused" test ! -e "$T/grabs"
touch -t 202001010000 "$TMP/buddy_snapshot.jpg"
get /snapshot.jpg; check "old preview is retaken" test -s "$T/grabs"
mkdir "$TMP/buddy_snapshot.lock"; touch -t 202001010000 "$TMP/buddy_snapshot.lock"
get /still.jpg; check "stale lock is recovered" has "$T/out" 'X-Snapshot: fresh'
printf '#!/bin/sh\nhead -c 2000 /dev/zero > "$1"\n' > "$TMP/snapshot_grabber"

# a fake ps so the print listener looks alive (paths are rewritten as in lib.sh)
printf '#!/bin/sh\necho " 1 root %s/print_timelapse"\n' "$TMP" > "$T/bin/ps"; chmod +x "$T/bin/ps"
head -c 1500 /dev/zero > "$TMP/buddy_snapshot.jpg"
echo state=PRINTING > "$TMP/print_timelapse_status"
get /still.jpg; check "still is cached during a print" has "$T/out" 'X-Snapshot: cached'
rm "$TMP/print_timelapse_status"

printf 'web_username=u\nweb_password=%s\n' "$LONG" >> "$SD/buddy_settings.ini"
get /still.jpg; check "still needs the web password" status 401
printf 'GET /still.jpg HTTP/1.0\r\nAuthorization: Basic %s\r\n\r\n' "$(b64 "u:$LONG")" |
    PATH="$T/bin:$PATH" sh "$T/handler.sh" > "$T/out" 2>/dev/null
check "long password accepted" status 200

# --------------------------------------------------------- print listener ---
if command -v cc >/dev/null && command -v nc >/dev/null; then
    cc -o "$T/pt" \
        -DCONFIG_FILE="\"$T/pt.ini\"" -DSNAPSHOT_GRABBER="\"$TMP/snapshot_grabber\"" \
        -DSNAPSHOT_FRESH="\"$T/fresh.jpg\"" -DSNAPSHOT_PREVIEW="\"$T/preview.jpg\"" \
        -DSNAPSHOT_LOCK="\"$T/lock\"" -DSTATUS_FILE="\"$T/status\"" \
        -DSTATUS_TMP="\"$T/status.tmp\"" -DLOG_FILE="\"$T/pt.log\"" "$ROOT/src/print_timelapse.c"
    printf 'pt_port=18514\npt_output_dir=%s/frames\n' "$T" > "$T/pt.ini"
    "$T/pt" & LISTENER=$!
    sleep 1
    for m in LAYER:9 START:demo LAYER:1 LAYER:1 COMPLETE:1; do
        printf 'gcode v="M118 BUDDY_TIMELAPSE_%s"' "$m" | nc -u -w1 127.0.0.1 18514
    done
    sleep 1
    # one frame for the layer (duplicate ignored), one on completion
    check "listener saves two frames" test "$(ls "$T"/frames/*demo/frame_*.jpg | wc -l | tr -d ' ')" = 2
    check "listener ignores a layer before start" has "$T/pt.log" 'without an active print session'
else
    echo "skip print listener (needs cc and nc)"
fi

[ $FAILED -eq 0 ] && echo "All tests passed" || echo "Some tests FAILED"
exit $FAILED
