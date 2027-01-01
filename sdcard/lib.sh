# Helpers shared by lp_app.sh and web/handler.sh. Sourced, never run.
# Must stay BusyBox sh compatible.

# Escape a value for the replacement side of sed "s|...|VALUE|".
sed_escape() { printf '%s' "$1" | sed 's/[\\&|]/\\&/g'; }

# Base64 on one line. uuencode wraps long input, so join every data line.
b64() { printf '%s' "$1" | uuencode -m - | sed '1d;$d' | tr -d '\n'; }

# supervise <log file> <command...>
# Run a command in the background and restart it, with backoff, whenever it
# exits with an error. A clean exit (status 0) ends supervision.
supervise() {
    _sv_log=$1
    shift
    (
        _sv_delay=${SUPERVISE_DELAY:-2}
        while true; do
            _sv_start=$(date +%s)
            "$@"
            _sv_rc=$?
            [ "$_sv_rc" -eq 0 ] && break
            [ $(($(date +%s) - _sv_start)) -gt 60 ] && _sv_delay=${SUPERVISE_DELAY:-2}
            echo "$(date '+%Y-%m-%d %H:%M:%S') [ERROR] $1 exited with $_sv_rc, restarting in ${_sv_delay}s" >> "$_sv_log"
            sleep "$_sv_delay"
            _sv_delay=$((_sv_delay * 2))
            [ "$_sv_delay" -gt 60 ] && _sv_delay=60
        done
    ) &
}

# ------------------------------------------------------------- snapshots ---
# Pictures are taken only when something asks for one.
SNAP_IMG=/tmp/buddy_snapshot.jpg
SNAP_LOCK=/tmp/buddy_snapshot.lock
SNAP_GRABBER=/tmp/snapshot_grabber
PRINT_STATUS=/tmp/print_timelapse_status

# Seconds since a file changed; very large if it does not exist.
file_age() { echo $(($(date +%s) - $(date -r "$1" +%s 2>/dev/null || echo 0))); }

# During a print the capture channel belongs to the timelapse listener, which
# also keeps SNAP_IMG up to date.
print_busy() {
    case "$(grep '^state=' "$PRINT_STATUS" 2>/dev/null | cut -d= -f2)" in
        PRINTING|FINALIZING) ps 2>/dev/null | grep '/tmp/print_timelapse' | grep -qv grep ;;
        *) return 1 ;;
    esac
}

# ------------------------------------------------------ memory priority ---
# The RTSP stream is served by lp_app. When memory runs out, Linux kills the
# process with the highest score, so lp_app gets a low one and the rest high.
MEMINFO=/proc/meminfo
MIN_CAPTURE_KB=2500

PROC=/proc

# The camera has no pidof
pids_named() {
    for _pn in "$PROC"/[0-9]*; do
        [ "$(cat "$_pn/comm" 2>/dev/null)" = "$1" ] && echo "${_pn##*/}"
    done
}

# set_oom_score <-1000..1000> <pid|self>
set_oom_score() {
    echo "$1" 2>/dev/null > "/proc/$2/oom_score_adj"
}

low_memory() {
    _lm=$(grep '^MemAvailable:' "$MEMINFO" 2>/dev/null | tr -dc '0-9')
    [ -n "$_lm" ] && [ "$_lm" -lt "$MIN_CAPTURE_KB" ]
}

# should_restart_camera <lp_app exit code> <uptime seconds>
# Only when killed or crashed (a signal), never on a normal exit such as before
# a firmware update, and not soon after boot, which would loop.
should_restart_camera() {
    [ "$1" -gt 128 ] && [ "$2" -ge 300 ]
}

# grab_snapshot <output file> [seconds to wait for the lock]
grab_snapshot() {
    [ -x "$SNAP_GRABBER" ] || return 1
    # A capture needs memory the video stream may be using; keep the old frame
    low_memory && return 1
    _gs_wait=${2:-0}
    # A capture takes seconds, so an old lock was left by a killed process
    [ -d "$SNAP_LOCK" ] && [ "$(file_age "$SNAP_LOCK")" -gt 20 ] && rm -rf "$SNAP_LOCK"
    while ! mkdir "$SNAP_LOCK" 2>/dev/null; do
        [ "$_gs_wait" -gt 0 ] || return 1
        sleep 1
        _gs_wait=$((_gs_wait - 1))
    done
    # If memory runs out anyway, the capture is the first thing to be killed
    (set_oom_score 900 self; LD_LIBRARY_PATH=/tmp exec "$SNAP_GRABBER" "$1") >/dev/null 2>&1 &
    _gs_pid=$!
    _gs_run=0
    while [ $_gs_run -lt 10 ] && kill -0 $_gs_pid 2>/dev/null; do
        sleep 1
        _gs_run=$((_gs_run + 1))
    done
    kill -9 $_gs_pid 2>/dev/null
    wait $_gs_pid 2>/dev/null
    rm -rf "$SNAP_LOCK"
    [ -s "$1" ]
}

# refresh_snapshot <max age in seconds> [seconds to wait for the lock]
# Update SNAP_IMG if it is older than that. Failure leaves the old picture.
refresh_snapshot() {
    [ -s "$SNAP_IMG" ] && [ "$(file_age "$SNAP_IMG")" -le "$1" ] && return 0
    print_busy && return 1
    grab_snapshot "$SNAP_IMG" "${2:-0}"
}

# ----------------------------------------------------------- night mode ---
# The overlay stores night_mode=auto|day|night|custom. Firmware 3.1.7 numbers ir_mode
# 1 (day), 2 (night), 3 (auto) in xhr_config.ini.
NIGHT_HELPER=/tmp/night_mode

# The saved choice. Older settings files used ir_mode with 0 day, 1 auto, 2 night.
night_mode_setting() {
    _nm=$(grep '^night_mode=' "$SETTINGS" 2>/dev/null | tail -1 | cut -d= -f2 | tr -d '\r')
    if [ -z "$_nm" ]; then
        case "$(grep '^ir_mode=' "$SETTINGS" 2>/dev/null | tail -1 | cut -d= -f2 | tr -d '\r')" in
            0) _nm=day ;;
            2) _nm=night ;;
        esac
    fi
    case "$_nm" in day|night|custom) echo "$_nm" ;; *) echo auto ;; esac
}

night_mode_code() {
    # custom boots in day; the loop in lp_app.sh then takes over
    case "$1" in day|custom) echo 1 ;; night) echo 2 ;; *) echo 3 ;; esac
}

# The mode in use now, which the Prusa app or camera button may have changed.
night_mode_current() {
    case "$(grep '^ir_mode=' "$CONFIG" 2>/dev/null | cut -d= -f2 | tr -d '\r')" in
        1) echo day ;;
        2) echo night ;;
        3) echo auto ;;
        *) night_mode_setting ;;
    esac
}

# What the web page shows as selected.
night_mode_shown() {
    if [ "$(night_mode_setting)" = custom ]; then echo custom; else night_mode_current; fi
}

# ---------------------------------------------- custom night mode limits ---
# The stock app's limits are fixed, so "custom" holds it in day or night and
# switches from here, using the same sensor and the same darkness number.
LIGHT_ADC=/sys/bus/iio/devices/iio:device0/in_voltage1_raw

# Darkness number, about 0 to 33, higher is darker (light sensor type 1):
# v = adc * 1.8 / 1024 - 0.41, level = 10 * v / (1.8 - v)
light_level() {
    _ll_adc=$(cat "$LIGHT_ADC" 2>/dev/null)
    case "$_ll_adc" in ''|*[!0-9]*) return 1 ;; esac
    _ll_uv=$((_ll_adc * 1800000 / 1024 - 410000))
    [ "$_ll_uv" -lt 0 ] && _ll_uv=0
    echo $((10 * _ll_uv / (1800000 - _ll_uv)))
}

# night_limit night_above|night_below <default>
night_limit() {
    _nl=$(grep "^$1=" "$SETTINGS" 2>/dev/null | tail -1 | cut -d= -f2 | tr -d '\r')
    case "$_nl" in ''|*[!0-9]*) _nl=$2 ;; esac
    echo "$_nl"
}

# valid_night_limits <above> <below>: whole numbers with a gap of 2 or more,
# which stops the camera flickering between modes.
valid_night_limits() {
    case "$1$2" in *[!0-9]*) return 1 ;; esac
    [ -n "$1" ] && [ -n "$2" ] && [ ${#1} -le 2 ] && [ ${#2} -le 2 ] &&
        [ "$1" -le 32 ] && [ "$2" -ge 1 ] && [ $(($1 - $2)) -ge 2 ]
}

# The mode to start with on entering custom.
night_first_choice() {
    if [ "$(light_level || echo 0)" -gt "$(night_limit night_above 25)" ]; then echo night; else echo day; fi
}

# ------------------------------------------------- infrared brightness ---
IR_ENABLE=/sys/class/gpio/gpio55/value
IR_DUTY=/sys/class/pwm/pwmchip7/pwm0/duty_cycle
IR_PERIOD=10000

# The saved percentage, or nothing to leave the stock app's 80% alone.
ir_brightness_setting() {
    _ib=$(grep '^ir_brightness=' "$SETTINGS" 2>/dev/null | tail -1 | cut -d= -f2 | tr -d '\r')
    valid_ir_brightness "$_ib" && echo "$_ib"
}

valid_ir_brightness() {
    case "$1" in ''|*[!0-9]*) return 1 ;; esac
    [ ${#1} -le 3 ] && [ "$1" -le 100 ]
}

# Set the LEDs to the saved level while the camera has them enabled. The stock
# app resets the level each time it switches to night. Returns 1 if unset.
apply_ir_brightness() {
    _ai=$(ir_brightness_setting)
    [ -n "$_ai" ] || return 1
    [ "$(cat "$IR_ENABLE" 2>/dev/null)" = 1 ] || return 0
    _ai=$((_ai * IR_PERIOD / 100))
    [ "$(cat "$IR_DUTY" 2>/dev/null)" = "$_ai" ] || echo "$_ai" 2>/dev/null > "$IR_DUTY"
    return 0
}

# One reading. Returns 1 when custom is not selected. State is kept in NA_*.
night_auto_step() {
    if [ "$(night_mode_setting)" != custom ]; then
        NA_STATE=""
        return 1
    fi
    _na_level=$(light_level) || return 0
    if [ -z "$NA_STATE" ]; then
        NA_STATE=$(night_first_choice)
        NA_DARK=0
        NA_BRIGHT=0
    elif [ "$_na_level" -gt "$(night_limit night_above 25)" ]; then
        NA_DARK=$((NA_DARK + 1))
        NA_BRIGHT=0
        [ "$NA_DARK" -ge 5 ] && NA_STATE=night
    elif [ "$_na_level" -lt "$(night_limit night_below 23)" ]; then
        NA_BRIGHT=$((NA_BRIGHT + 1))
        NA_DARK=0
        [ "$NA_BRIGHT" -ge 5 ] && NA_STATE=day
    fi
    # Also undoes a change made by the Prusa app or the camera button
    if [ "$(night_mode_current)" != "$NA_STATE" ] && [ -x "$NIGHT_HELPER" ]; then
        "$NIGHT_HELPER" "$NA_STATE"
    fi
    return 0
}
