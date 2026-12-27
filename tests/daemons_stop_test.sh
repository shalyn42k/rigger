#!/usr/bin/env bash
# Every scope rigger starts carries a bounded stop time.
#
# A daemon that is slow to exit after SIGTERM used to hold a whole switch up.
# daemons_start now passes --property=TimeoutStopSec=<n> to systemd-run, so
# systemd kills what is left after n seconds. n comes from RIGGER_STOP_TIMEOUT
# (for tests) and falls back to 4 for anything that is not a positive integer.
#
# The old rig's scopes are also stopped all at once: one `systemctl stop` for
# every unit the new rig does not want, and after a second one more SIGTERM for
# those still on their way out.
#
# Sandboxed: systemd-run, systemctl and busctl are fakes on PATH that record
# their arguments. Real systemd is never used (see RIGGER_UNIT_PREFIX in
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
UNITS="$TMP/units"    # one file per unit: line 1 its state, line 2 how it stops
LOG="$TMP/log"        # what was asked of systemd, in order
BOUND=3               # the fake's TimeoutStopSec
mkdir -p "$UNITS"
cat > "$TMP/bin/systemd-run" <<EOF2
#!/usr/bin/env bash
printf '%s\n' "\$*" >> "$CALLS"
printf 'run %s\n' "\${*: -1}" >> "$LOG"
exit 0
EOF2
# As strict as the real one: a unit on its way out is listed only when
# `deactivating` is asked for, and `kill` of a unit that is gone returns 1.
# How a unit takes a stop: "quick" leaves at once; "fade" needs 4 s after one
# SIGTERM and leaves at once on the second; "deaf" ignores both until the bound.
cat > "$TMP/bin/systemctl" <<'EOF2'
#!/usr/bin/env bash
shift   # --user
verb="$1"; shift
now() { local t="${EPOCHREALTIME//[.,]/}"; echo $(( 10#$t / 1000 )); }
case "$verb" in
    list-units)
        states=active
        for a; do [[ "$a" == --state=* ]] && states="${a#--state=}"; done
        for f in "${UNITS:?}"/*; do
            [[ -e "$f" ]] || continue
            { read -r st; } < "$f"
            [[ ",$states," == *",$st,"* ]] && echo "${f##*/}.scope loaded $st running x"
        done ;;
    stop)
        echo "stop $*" >> "$LOG"
        for u; do
            f="${UNITS:?}/${u%.scope}"
            [[ -e "$f" ]] && sed -i '1s/.*/deactivating/' "$f"
        done
        t0=$(now)
        while :; do
            left=0; t=$(( $(now) - t0 ))
            for u; do
                f="${UNITS:?}/${u%.scope}"
                [[ -e "$f" ]] || continue
                how="$(sed -n 2p "$f")"
                if [[ "$how" == quick ]] \
                    || { [[ "$how" == fade ]] && { [[ -e "$f.again" ]] || (( t >= 4000 )); }; } \
                    || (( t >= BOUND_MS )); then
                    rm -f "${f:?}" "${f:?}.again"
                else
                    left=1
                fi
            done
            (( left )) || break
            sleep 0.05
        done
        echo "stop-returned" >> "$LOG"
        exit "${STOP_RC:-0}" ;;
    kill)
        echo "kill $*" >> "$LOG"
        rc=0
        for u; do
            [[ "$u" == --* ]] && continue
            f="${UNITS:?}/${u%.scope}"
            if [[ -e "$f" ]]; then : > "$f.again"; else rc=1; fi
        done
        exit "${KILL_RC:-$rc}" ;;
esac
exit 0
EOF2
printf '#!/usr/bin/env bash\necho "busctl $*" >> "%s"\n[[ "$*" != *NameHasOwner* ]] || echo "b false"\nexit 0\n' "$LOG" > "$TMP/bin/busctl"
# A Hyprland with no windows: without an answer nothing would be stopped.
printf '#!/bin/sh\ncase "$1" in clients) echo "[]" ;; layers) echo "{}" ;; esac\n' > "$TMP/bin/hyprctl"
chmod +x "$TMP/bin/systemd-run" "$TMP/bin/systemctl" "$TMP/bin/busctl" "$TMP/bin/hyprctl"
export PATH="$TMP/bin:$PATH"
export UNITS LOG BOUND_MS=$(( BOUND * 1000 ))
unset DBUS_SESSION_BUS_ADDRESS
export HYPRLAND_INSTANCE_SIGNATURE=test
for s in systemctl systemd-run busctl hyprctl; do
    [[ "$(command -v "$s")" == "$TMP/bin/$s" ]] || { echo "FAIL guard: $s not stubbed"; exit 1; }
done

# shellcheck source=/dev/null
source "$REPO/lib/rigs.sh"
# shellcheck source=/dev/null
# A prefix no live unit carries, so even if the stubs above were ever removed
# this test could not name, and so stop, one of the session's rigger units.
export RIGGER_UNIT_PREFIX="rigger-test-$$-"
# shellcheck source=/dev/null
source "$REPO/lib/players.sh"
# shellcheck source=/dev/null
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
    [[ "$line" == "$expect_rest --description=rigger born="+([0-9])": echo hi --property=TimeoutStopSec=$2 -- sh -c echo hi" ]] \
        && ok "$3" || bad "$3: got '$line'"
}

check -       4 "default stop bound is 4 s"
check 1       1 "RIGGER_STOP_TIMEOUT=1 gives 1"
check abc     4 "a word falls back to 4"
check 0       4 "zero falls back to 4"
check -3      4 "a negative number falls back to 4"
check "1; rm" 4 "a value with a shell fragment falls back to 4"
check ""      4 "an empty value falls back to 4"

# ── stopping ───────────────────────────────────────────────────────────────
AUTOSTART="$XDG_STATE_HOME/rigger/autostart"
now_ms() { local t="${EPOCHREALTIME//[.,]/}"; echo $(( 10#$t / 1000 )); }
# unit_up <command> <quick|fade|deaf>: a running unit for that command.
unit_up() { printf 'active\n%s\n' "$2" > "$UNITS/$(daemons_unit "$1")"; }
scope() { echo "$(daemons_unit "$1").scope"; }
reset() { rm -f "${UNITS:?}"/* "${CALLS:?}" "${LOG:?}" "${TMP:?}/sw"; : > "$LOG"; }
# Runs daemons_sync for the wanted commands; sets RC and TOOK (ms).
sync_to() {
    if (( $# )); then printf '%s\0' "$@" > "$AUTOSTART"; else : > "$AUTOSTART"; fi
    local t0; t0=$(now_ms)
    SW_FILE="$TMP/sw" SW_T0=0
    RC=0; daemons_sync || RC=$?
    TOOK=$(( $(now_ms) - t0 ))
    # systemd-run is backgrounded: give the fake a moment to write its line.
    sleep 0.3
}
count() { grep -c "^$1 " "$LOG" || true; }

reset
unit_up keyring quick; unit_up old-a quick; unit_up old-b quick
sync_to keyring new-shell
[[ "$(count stop)" == 1 ]] && ok "one stop call" || bad "stop calls: $(cat "$LOG")"
line="$(grep '^stop ' "$LOG" | head -1)"
[[ "$line" == *"$(scope old-a)"* && "$line" == *"$(scope old-b)"* ]] \
    && ok "it names every unit the new rig does not want" || bad "stop line: $line"
grep -qF "$(scope keyring)" <<< "$(grep -E '^(stop|kill) ' "$LOG")" \
    && bad "the shared unit was signalled" || ok "the shared unit is in neither stop nor kill"
[[ "$(count kill)" == 0 ]] && ok "no second TERM when the stop is quick" || bad "kill: $(cat "$LOG")"
[[ "$RC" == 0 ]] && ok "rc 0" || bad "rc $RC"
back="$(grep -n '^stop-returned' "$LOG" | tail -n 1 | cut -d: -f1)"
run="$(grep -n '^run new-shell' "$LOG" | cut -d: -f1)"
[[ -n "$back" && -n "$run" ]] && (( back < run )) \
    && ok "the new command starts only after the stop returned" || bad "order: $(cat "$LOG")"

reset
unit_up keyring quick; unit_up slow-fade fade; unit_up old-a quick
sync_to keyring
[[ "$(count kill)" == 1 ]] && ok "one second TERM" || bad "kill calls: $(cat "$LOG")"
grep -qxF "kill --signal=TERM $(scope slow-fade)" "$LOG" \
    && ok "only for the unit still up" || bad "kill line: $(grep '^kill' "$LOG")"
(( TOOK >= 900 && TOOK < 2500 )) && ok "a 4 s fade is gone in about 1 s (${TOOK} ms)" || bad "took ${TOOK} ms"

reset
unit_up stubborn deaf
sync_to
(( TOOK >= BOUND * 1000 && TOOK < BOUND * 1000 + 1500 )) \
    && ok "a deaf program is gone at the bound (${TOOK} ms)" || bad "took ${TOOK} ms"
[[ "$(count kill)" == 1 ]] && ok "it was asked twice, not more" || bad "kill calls: $(cat "$LOG")"

reset
unit_up old-a quick
export STOP_RC=1
sync_to
unset STOP_RC
[[ "$RC" != 0 ]] && ok "a failed stop fails the sync" || bad "rc 0 after a failed stop"
grep -q '^daemons.stop fail ' "$TMP/sw" && ok "and its stage" || bad "timing: $(cat "$TMP/sw")"

reset
unit_up keyring quick
sync_to keyring
grep -qE '^(stop|kill|busctl)' "$LOG" \
    && bad "nothing to stop, yet: $(cat "$LOG")" || ok "nothing to stop: no stop, kill or busctl call"

# bin/rigger runs with `set -euo pipefail`: a kill that fails ends nothing.
reset
unit_up stubborn deaf
printf 'new-shell\0' > "$AUTOSTART"
RC=0; KILL_RC=1 "$REPO/bin/rigger" daemons >/dev/null 2>&1 || RC=$?
sleep 0.3
[[ "$RC" == 0 && "$(count kill)" == 1 ]] && grep -q '^run new-shell' "$LOG" \
    && ok "a failing kill is not a failure, under set -e" || bad "rc $RC: $(cat "$LOG")"

exit $fail
