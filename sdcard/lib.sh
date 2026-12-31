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
