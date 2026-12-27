#!/usr/bin/env bash
# Music goes on across a switch.
#
# A rig's sound engine goes with the rig, its output disappears, and a browser
# pauses the page's audio by itself. daemons_sync notes which MPRIS players are
# Playing before it stops anything and sends Play to the ones it then sees
# Paused (lib/players.sh).
#
# Sandboxed: busctl, systemctl and every other program that could reach the
# session are fakes on PATH, and no session bus address is left in the
# environment.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "${TMP:?}"' EXIT
export HOME="$TMP/home"
export XDG_CONFIG_HOME="$HOME/.config"
export XDG_STATE_HOME="$HOME/.local/state"
export XDG_RUNTIME_DIR="$TMP/runtime"
export WAYLAND_DISPLAY=wayland-test
unset HYPRLAND_INSTANCE_SIGNATURE DBUS_SESSION_BUS_ADDRESS
mkdir -p "$XDG_STATE_HOME/rigger" "$XDG_CONFIG_HOME/rigger" "$XDG_RUNTIME_DIR" "$TMP/bin"

export BUS="$TMP/bus" LOG="$TMP/log" UNITS="$TMP/units" PAUSES="$TMP/pauses"
mkdir -p "$BUS" "$UNITS"

# As strict as the real one: the flags must be there, `call` honours --timeout
# for a hung player and `get-property` does not.
cat > "$TMP/bin/busctl" <<'EOF2'
#!/usr/bin/env bash
echo "busctl $*" >> "$LOG"
timeout=25 user=0 noauto=0
while [[ "${1:-}" == --* ]]; do
    case "$1" in
        --user) user=1 ;;
        --auto-start=no) noauto=1 ;;
        --timeout=*) timeout="${1#*=}" ;;
    esac
    shift
done
(( user && noauto )) || exit 1
case "${1:-}" in
    call) [[ "$*" != *NameHasOwner* ]] || { echo "b false"; exit 0; } ;;&
    list)
        for f in "${BUS:?}"/*; do [[ -e "$f" ]] && echo "${f##*/} 100 x user :1.1 - - -"; done ;;
    get-property)
        [[ "$(cat "$BUS/$2" 2>/dev/null)" == hung ]] && exec sleep 8
        exit 1 ;;
    call)
        f="$BUS/$2"
        [[ -e "$f" ]] || exit 1
        [[ "$(cat "$f")" == hung ]] && { sleep "$timeout"; exit 1; }
        case "$4.$5" in
            org.freedesktop.DBus.Properties.Get)
                [[ "$6 $7 $8" == "ss org.mpris.MediaPlayer2.Player PlaybackStatus" ]] || exit 1
                echo "v s \"$(cat "$f")\"" ;;
            org.mpris.MediaPlayer2.Player.Play)
                echo "play $2" >> "$LOG"
                echo Playing > "$f" ;;
            *) exit 1 ;;
        esac ;;
esac
exit 0
EOF2
# Stopping the old rig: whatever is listed in $PAUSES gets Paused halfway.
cat > "$TMP/bin/systemctl" <<'EOF2'
#!/usr/bin/env bash
case "$2" in
    list-units)
        for f in "${UNITS:?}"/*; do [[ -e "$f" ]] && echo "${f##*/}.scope loaded active running x"; done ;;
    stop)
        sleep 0.2
        while read -r n; do [[ -n "$n" ]] && echo Paused > "$BUS/$n"; done < "$PAUSES"
        sleep 0.3
        rm -f "${UNITS:?}"/* ;;
esac
exit 0
EOF2
STUBS="busctl systemctl systemd-run hyprctl gsettings pkill notify-send grim kitty"
for s in $STUBS; do
    [[ -f "$TMP/bin/$s" ]] || printf '#!/bin/sh\nexit 0\n' > "$TMP/bin/$s"
    chmod +x "$TMP/bin/$s"
done
export PATH="$TMP/bin:$PATH"
export RIGGER_UNIT_PREFIX="rigger-test-$$-"
for s in $STUBS; do
    [[ "$(command -v "$s")" == "$TMP/bin/$s" ]] || { echo "FAIL guard: $s not stubbed"; exit 1; }
done

# shellcheck source=/dev/null
source "$REPO/lib/rigs.sh"
# shellcheck source=/dev/null
source "$REPO/lib/players.sh"
# shellcheck source=/dev/null
source "$REPO/lib/daemons.sh"

fail=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; fail=1; }
now_ms() { local t="${EPOCHREALTIME//[.,]/}"; echo $(( 10#$t / 1000 )); }

P=org.mpris.MediaPlayer2
player() { echo "$2" > "$BUS/$1"; }
plays() { grep -cxF "play $1" "$LOG" || true; }
asks() { grep -c 'PlaybackStatus' "$LOG" || true; }
reset() { rm -f "${BUS:?}"/* "${UNITS:?}"/*; : > "$LOG"; : > "$PAUSES"; }
old_rig() { : > "$UNITS/${RIGGER_UNIT_PREFIX}old"; }

reset
player "$P.zen" Playing
player "$P.chromium.instance_1" Playing
player "$P.before" Paused
player "$P.stopped" Stopped
player "$P.playerctld" Playing
player "$P.bad\$name" Playing
player "org.example.other" Playing
got="$(players_playing | LC_ALL=C sort | tr '\n' ' ')"
[[ "$got" == "$P.chromium.instance_1 $P.zen " ]] \
    && ok "only Playing players, without playerctld and bad names" || bad "players_playing: '$got'"

# Through daemons_sync, as a switch does it. All five "pause" during the stop.
printf '%s\n' "$P.zen" "$P.before" "$P.stopped" "$P.playerctld" "$P.bad\$name" > "$PAUSES"
old_rig
: > "$XDG_STATE_HOME/rigger/autostart"
daemons_sync
for _ in $(seq 1 20); do (( $(plays "$P.zen") )) && break; sleep 0.1; done
[[ "$(plays "$P.zen")" == 1 ]] && ok "Playing then Paused gets one Play" || bad "plays: $(grep '^play' "$LOG")"
# A pause after that Play is the user's.
player "$P.zen" Paused
sleep 0.4
[[ "$(plays "$P.zen")" == 1 ]] && ok "paused again after the Play is left alone" || bad "plays: $(plays "$P.zen")"
others="$(grep '^play ' "$LOG" | grep -vxF "play $P.zen" || true)"
[[ -z "$others" ]] && ok "paused before, Stopped, playerctld and a bad name get none" || bad "plays: $others"
# The watcher ends about a second after the stop: the player that kept Playing
# is no longer asked about.
sleep 1
a="$(asks)"; sleep 0.5; b="$(asks)"
[[ "$a" == "$b" ]] && ok "the watcher ends 1 s after the stop" || bad "still asking: $a then $b"

# `rigger switch` output closes while the watcher is still running.
reset
mkdir -p "$TMP/rigs/alpha/hypr"
: > "$TMP/rigs/alpha/hypr/hyprland.lua"
printf 'alpha = %s/rigs/alpha\n' "$TMP" > "$XDG_CONFIG_HOME/rigger/rigs.conf"
player "$P.zen" Playing
old_rig
# The stand-in writes the list entry.lua would collect: without one a switch
# stops nothing.
printf '#!/bin/sh\ncase "$*" in clients*) echo "[]" ;; layers*) echo "{}" ;; *__rigger.collect*) : > "$XDG_STATE_HOME/rigger/autostart" ;; esac\n' > "$TMP/bin/hyprctl"
out="$(HYPRLAND_INSTANCE_SIGNATURE=test "$REPO/bin/rigger" switch alpha 2>&1 | cat)"
a="$(asks)"; sleep 0.4; b="$(asks)"
[[ "$(tail -n 1 <<< "$out")" == "active: alpha" ]] && ok "the switch ends on 'active: alpha'" || bad "switch: $out"
(( b > a )) && ok "its output closed while the watcher was still running" || bad "no watcher after the switch: $a then $b"
sleep 1.5

# No busctl, and a busctl that fails: an empty list, no error, under set -e.
strict() { "$BASH" -c 'set -euo pipefail; source "$1/lib/players.sh"; players_playing' _ "$REPO"; }
mkdir -p "$TMP/nobus" "$TMP/failbus"
RC=0; got="$(PATH="$TMP/nobus" strict 2>&1)" || RC=$?
[[ "$RC" == 0 && -z "$got" ]] && ok "no busctl: empty, rc 0" || bad "no busctl: rc $RC '$got'"
printf '#!/bin/sh\nexit 1\n' > "$TMP/failbus/busctl"; chmod +x "$TMP/failbus/busctl"
RC=0; got="$(PATH="$TMP/failbus:$PATH" strict 2>&1)" || RC=$?
[[ "$RC" == 0 && -z "$got" ]] && ok "a failing busctl: empty, rc 0" || bad "failing busctl: rc $RC '$got'"

# Nothing on stderr: it would end up in the switch log. The caller has a
# background job of its own, which a bare `wait` trips over.
reset
player "$P.zen" Playing
printf '%s\n' 'set -euo pipefail' 'source "$1/lib/players.sh"' 'sleep 1 >/dev/null 2>&1 &' 'players_playing >/dev/null' > "$TMP/quiet.sh"
RC=0; err="$("$BASH" "$TMP/quiet.sh" "$REPO" 2>&1)" || RC=$?
[[ "$RC" == 0 && -z "$err" ]] && ok "nothing on stderr" || bad "rc $RC: $err"

# A player that isn't playing ends nothing under set -e, whichever answers last.
reset
player "$P.zen" Paused
RC=0; err="$("$BASH" "$TMP/quiet.sh" "$REPO" 2>&1)" || RC=$?
[[ "$RC" == 0 && -z "$err" ]] && ok "no player Playing: rc 0 under set -e" || bad "rc $RC: $err"

reset
player "$P.hung1" hung
player "$P.hung2" hung
player "$P.zen" Playing
t0=$(now_ms); got="$(players_playing)"; took=$(( $(now_ms) - t0 ))
[[ "$got" == "$P.zen" ]] && (( took <= 1500 )) \
    && ok "two hung players cost ${took} ms, not one after the other" || bad "took ${took} ms, got '$got'"

# Is it still running? A container's first process may never collect an orphan:
# it has ended, and `kill -0` still finds it as a zombie.
running() { local state; state="$(ps -o stat= -p "$1" 2>/dev/null)" && [[ -n "$state" && "$state" != Z* ]]; }

# The watcher on its own: its cap, its descriptors, a player that is closed.
reset
player "$P.zen" Playing
t0=$(now_ms)
pid="$(players_watch "$P.zen"; echo "$PLAYERS_WATCH_PID")"
took=$(( $(now_ms) - t0 ))
(( took < 1000 )) && ok "starting it holds nothing up" || bad "took ${took} ms"
fds="$(readlink "/proc/$pid/fd/0" "/proc/$pid/fd/1" "/proc/$pid/fd/2" 2>/dev/null | tr '\n' ' ')"
[[ "$fds" == "/dev/null /dev/null /dev/null " ]] && ok "stdin, stdout and stderr are /dev/null" || bad "fds: '$fds'"
while running "$pid" && (( $(now_ms) - t0 < 8000 )); do sleep 0.1; done
took=$(( $(now_ms) - t0 ))
(( took >= 4500 && took < 6500 )) && ok "gone after its cap (${took} ms)" || bad "gone after ${took} ms"

reset
player "$P.zen" Playing
t0=$(now_ms)
pid="$(players_watch "$P.zen"; echo "$PLAYERS_WATCH_PID")"
sleep 0.3; rm -f "${BUS:?}/$P.zen"
while running "$pid" && (( $(now_ms) - t0 < 8000 )); do sleep 0.1; done
[[ -n "$pid" ]] && (( $(now_ms) - t0 < 2000 )) && ok "a closed player is dropped" || bad "the watcher stayed for a closed player"

exit $fail
