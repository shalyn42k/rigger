#!/usr/bin/env bash
# Every scope rigger starts carries a bounded stop time.
#
# A daemon that is slow to exit after SIGTERM used to hold a whole switch up.
# daemons_start now passes --property=TimeoutStopSec=<n> to systemd-run, so
# systemd kills what is left after n seconds. n comes from RIGGER_STOP_TIMEOUT
# (for tests) and falls back to 4 for anything that is not a positive integer.
#
# Sandboxed: systemd-run and systemctl are fakes on PATH that record their
# arguments. Real systemd is never used (see RIGGER_UNIT_PREFIX in
# lib/daemons.sh: a test once stopped the author's own shell).
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"
export XDG_CONFIG_HOME="$HOME/.config"
export XDG_STATE_HOME="$HOME/.local/state"
export WAYLAND_DISPLAY=wayland-test
mkdir -p "$XDG_STATE_HOME/rigger" "$TMP/bin"

CALLS="$TMP/calls"
cat > "$TMP/bin/systemd-run" <<EOF2
#!/usr/bin/env bash
printf '%s\n' "\$*" >> "$CALLS"
exit 0
EOF2
printf '#!/usr/bin/env bash\nexit 0\n' > "$TMP/bin/systemctl"
chmod +x "$TMP/bin/systemd-run" "$TMP/bin/systemctl"
export PATH="$TMP/bin:$PATH"

# shellcheck source=/dev/null
source "$REPO/lib/rigs.sh"
# shellcheck source=/dev/null
# A prefix no live unit carries, so even if the stubs above were ever removed
# this test could not name, and so stop, one of the session's rigger units.
export RIGGER_UNIT_PREFIX="rigger-test-$$-"
source "$REPO/lib/daemons.sh"

fail=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; fail=1; }

# Start one command with RIGGER_STOP_TIMEOUT set to $1 (or unset when "-").
# Prints the recorded systemd-run line.
run_start() {
    : > "$CALLS"
    if [[ "$1" == "-" ]]; then
        ( unset RIGGER_STOP_TIMEOUT; daemons_start "echo hi" )
    else
        ( RIGGER_STOP_TIMEOUT="$1" daemons_start "echo hi" )
    fi
    for _ in $(seq 1 50); do [[ -s "$CALLS" ]] && break; sleep 0.1; done
    cat "$CALLS"
}

unit="$(daemons_unit "echo hi")"
expect_rest="--user --scope --collect --quiet --unit=$unit"

check() {  # check <env value or -> <expected timeout> <label>
    local line
    line="$(run_start "$1")"
    [[ "$line" == "$expect_rest --property=TimeoutStopSec=$2 -- sh -c echo hi" ]] \
        && ok "$3" || bad "$3: got '$line'"
}

check -       4 "default stop bound is 4 s"
check 1       1 "RIGGER_STOP_TIMEOUT=1 gives 1"
check abc     4 "a word falls back to 4"
check 0       4 "zero falls back to 4"
check -3      4 "a negative number falls back to 4"
check "1; rm" 4 "a value with a shell fragment falls back to 4"
check ""      4 "an empty value falls back to 4"

exit $fail
