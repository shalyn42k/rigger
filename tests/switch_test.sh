#!/usr/bin/env bash
# `rigger switch` end to end in a sandbox: every step prints its stage line, the
# last line is always `active: <rig>` (the overlay ends its transition on it), and
# a failed health check, preflight or reload leaves the session on the rig it was on.
#
# This runs on a real laptop inside a live session, so the sandbox comes first and
# a guard checks that every program that could reach the session is a stub that
# only writes its arguments to a log. No rigger code runs before the guard passes.
# Everything is exported from INSIDE this script, never as a `HOME=x cmd` prefix.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

failed=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; failed=1; }

# ── sandbox ────────────────────────────────────────────────────────────────
REAL_HOME="$HOME"
real_snapshot() {
    { readlink "$REAL_HOME/.config/hypr/hyprland.lua" 2>/dev/null || echo "(no entry link)"
      # No ~/.config at all (a fresh CI user) is a valid state, not a failure:
      # under pipefail a failing find would end the test before its first line.
      { find "$REAL_HOME/.config" -maxdepth 1 -printf '%p -> %l\n' 2>/dev/null || true; } | LC_ALL=C sort
    }
}
BEFORE="$(real_snapshot)"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"
export XDG_CONFIG_HOME="$HOME/.config"
export XDG_STATE_HOME="$HOME/.local/state"
export XDG_RUNTIME_DIR="$TMP/runtime"
mkdir -p "$XDG_CONFIG_HOME/rigger" "$XDG_STATE_HOME/rigger" "$XDG_RUNTIME_DIR"
unset HYPRLAND_INSTANCE_SIGNATURE WAYLAND_DISPLAY DBUS_SESSION_BUS_ADDRESS

FAKEBIN="$TMP/fakebin"
mkdir -p "$FAKEBIN"
STUBS="hyprctl gsettings pkill systemctl systemd-run notify-send grim kitty busctl"
for s in $STUBS; do
    printf '#!/bin/sh\necho "%s $*" >> "%s/calls.log"\nexit 0\n' "$s" "$TMP" > "$FAKEBIN/$s"
    chmod +x "$FAKEBIN/$s"
done
# hyprctl fails on `reload` while the flag file exists. Asked to collect, it
# writes an (empty) autostart list as entry.lua would: in a session, a switch
# without one is a failed daemons stage. The no-collect flag plays that case.
# `locked -j` is answered by the shell snippet in $TMP/lock, when there is one.
printf '#!/bin/sh\necho "hyprctl $*" >> "%s/calls.log"\nif [ "$1" = locked ]; then [ ! -e "%s/lock" ] || . "%s/lock"; exit 0; fi\n[ "$1" != clients ] || echo "[]"; [ "$1" != layers ] || echo "{}"\n[ "$1" = reload ] && [ -e "%s/fail-reload" ] && exit 1\nif [ "$1" = reload ] && [ -e "%s/reload" ]; then . "%s/reload"; fi\ncase "$*" in *__rigger.collect*) [ -e "%s/no-collect" ] || if [ -e "%s/wanted" ]; then cat "%s/wanted"; fi > "$XDG_STATE_HOME/rigger/autostart" ;; esac\nexit 0\n' "$TMP" "$TMP" "$TMP" "$TMP" "$TMP" "$TMP" "$TMP" "$TMP" "$TMP" > "$FAKEBIN/hyprctl"
# No tray on the bus.
printf '#!/bin/sh\necho "busctl $*" >> "%s/calls.log"\ncase "$*" in *NameHasOwner*) echo "b false" ;; esac\n' "$TMP" > "$FAKEBIN/busctl"
export PATH="$FAKEBIN:$PATH"
export RIGGER_UNIT_PREFIX="rigger-test-$$-"

# The guard: if any of these resolves outside the fakebin, nothing below may run.
for s in $STUBS; do
    if [ "$(command -v "$s")" != "$FAKEBIN/$s" ]; then
        echo "FAIL guard: $s not stubbed"
        exit 1
    fi
done
ok "guard: every program that could reach the session is a stub"


# ── fake rigs ──────────────────────────────────────────────────────────────
mkdir -p "$TMP/rigs/alpha/hypr" "$TMP/rigs/alpha/kitty" "$TMP/rigs/alpha/foot" "$TMP/rigs/beta/hypr" "$TMP/rigs/beta/kitty"
: > "$TMP/rigs/alpha/hypr/hyprland.lua"
: > "$TMP/rigs/alpha/hypr/extra.conf"
: > "$TMP/rigs/beta/hypr/hyprland.lua"
printf 'alpha = %s/rigs/alpha\nbeta = %s/rigs/beta\n' "$TMP" "$TMP" > "$XDG_CONFIG_HOME/rigger/rigs.conf"

cfg="$XDG_CONFIG_HOME"
alpha="$TMP/rigs/alpha"; beta="$TMP/rigs/beta"
state="$XDG_STATE_HOME/rigger/active"
OUT=""; RC=0
run() { RC=0; OUT="$("$REPO/bin/rigger" switch "$1" 2>&1)" || RC=$?; }
last() { printf '%s\n' "$OUT" | tail -n 1; }
points_into() { [ -L "$1" ] && case "$(readlink "$1")" in "$2"/*) true ;; *) false ;; esac; }

# ── 1. from nothing ────────────────────────────────────────────────────────
echo "1. switch alpha from nothing"
run alpha
[ "$RC" -eq 0 ] && ok "exit 0" || bad "exit $RC: $OUT"
printf '%s\n' "$OUT" | grep -qx 'stage links ok' && ok "stage links ok" || bad "no 'stage links ok': $OUT"
printf '%s\n' "$OUT" | grep -qx 'stage health ok' && ok "stage health ok (the rig declares nothing)" || bad "no 'stage health ok': $OUT"
[ "$(last)" = "active: alpha" ] && ok "the last line is 'active: alpha'" || bad "last line: $(last)"
[ "$(head -1 "$state" 2>/dev/null)" = alpha ] && ok "state says alpha" || bad "state: $(cat "$state" 2>/dev/null)"
points_into "$cfg/kitty" "$alpha" && ok "kitty links into alpha" || bad "kitty not linked into alpha"

# ── 2. to the other rig ────────────────────────────────────────────────────
echo "2. switch beta"
run beta
[ "$RC" -eq 0 ] && ok "exit 0" || bad "exit $RC: $OUT"
[ "$(last)" = "active: beta" ] && ok "the last line is 'active: beta'" || bad "last line: $(last)"
[ ! -e "$cfg/foot" ] && [ ! -L "$cfg/foot" ] && ok "foot (alpha only) is gone" || bad "foot is still there"
[ "$(head -1 "$state")" = beta ] && ok "state says beta" || bad "state: $(cat "$state")"

# ── 3. preflight failure ───────────────────────────────────────────────────
echo "3. preflight failure"
mkdir -p "$cfg/foot" "$cfg/foot.pre-rig"
manifest_before="$(cat "$XDG_STATE_HOME/rigger/links")"
listing_before="$(find "$cfg" -mindepth 1 -printf '%P -> %l\n' | LC_ALL=C sort)"
run alpha
[ "$RC" -ne 0 ] && ok "exit non-zero" || bad "exit 0 on a clash"
printf '%s\n' "$OUT" | grep -qx 'stage preflight fail' && ok "stage preflight fail" || bad "no 'stage preflight fail': $OUT"
[ "$(last)" = "active: beta" ] && ok "the last line names the rig the session is still on" || bad "last line: $(last)"
[ "$(head -1 "$state")" = beta ] && ok "state still says beta" || bad "state: $(cat "$state")"
[ "$(cat "$XDG_STATE_HOME/rigger/links")" = "$manifest_before" ] && ok "manifest unchanged" || bad "manifest changed"
[ "$(find "$cfg" -mindepth 1 -printf '%P -> %l\n' | LC_ALL=C sort)" = "$listing_before" ] && ok "nothing on disk moved" || bad "the listing changed"
rm -rf "$cfg/foot" "$cfg/foot.pre-rig"

# ── 3b. what a rig says it needs ───────────────────────────────────────────
# Rigs for this section: sick (a fatal need), soft (a warning), bad (a malformed
# "!" line), slow (a check past its timeout), good (all there). alpha and beta
# declare nothing.
echo "3b. the health stage"
for r in sick soft bad slow good; do
    mkdir -p "$TMP/rigs/$r/hypr"
    : > "$TMP/rigs/$r/hypr/hyprland.lua"
    printf '%s = %s/rigs/%s\n' "$r" "$TMP" "$r" >> "$XDG_CONFIG_HOME/rigger/rigs.conf"
done
printf '!bin no-such-tool-for-rigger-test | install it | nothing starts\nbin no-such-other-tool\n' > "$TMP/rigs/sick/requires"
printf 'bin no-such-tool-for-rigger-test | install it | icons are boxes\n' > "$TMP/rigs/soft/requires"
printf '!bogus line here\n!bin\n' > "$TMP/rigs/bad/requires"
printf '#!/bin/sh\nsleep 10\n' > "$TMP/rigs/slow/check"; chmod +x "$TMP/rigs/slow/check"
printf 'bin sh\n' > "$TMP/rigs/good/requires"
export RIGGER_CHECK_TIMEOUT=1

run beta
manifest_before="$(cat "$XDG_STATE_HOME/rigger/links")"
active_before="$(cat "$state")"
listing_before="$(find "$cfg" -mindepth 1 -printf '%P -> %l\n' | LC_ALL=C sort)"
run sick
[ "$RC" -eq 1 ] && ok "a fatal need: exit 1" || bad "exit $RC: $OUT"
printf '%s\n' "$OUT" | grep -qx 'stage health fail' && ok "stage health fail" || bad "no 'stage health fail': $OUT"
printf '%s\n' "$OUT" | grep -qF 'need command "no-such-tool-for-rigger-test" is not on PATH — nothing starts (fix: install it)' && ok "the fatal need is printed" || bad "need line missing: $OUT"
printf '%s\n' "$OUT" | grep -qF 'need command "no-such-other-tool" is not on PATH' && ok "the warning need is printed too" || bad "second need missing: $OUT"
printf '%s\n' "$OUT" | grep -qx 'rigger: nothing was changed' && ok "says nothing was changed" || bad "no 'nothing was changed': $OUT"
printf '%s\n' "$OUT" | grep -q '^stage preflight' && bad "preflight ran after a failed health stage" || ok "preflight did not run"
[ "$(last)" = "active: beta" ] && ok "the last line names the rig the session is still on" || bad "last line: $(last)"
[ "$(cat "$state")" = "$active_before" ] && ok "state unchanged" || bad "state changed"
[ "$(cat "$XDG_STATE_HOME/rigger/links")" = "$manifest_before" ] && ok "manifest unchanged" || bad "manifest changed"
[ "$(find "$cfg" -mindepth 1 -printf '%P -> %l\n' | LC_ALL=C sort)" = "$listing_before" ] && ok "nothing on disk moved" || bad "the listing changed"

run soft
[ "$RC" -eq 0 ] && ok "warnings only: the switch completes" || bad "exit $RC: $OUT"
printf '%s\n' "$OUT" | grep -qx 'stage health warn' && ok "stage health warn" || bad "no 'stage health warn': $OUT"
printf '%s\n' "$OUT" | grep -qF 'need command "no-such-tool-for-rigger-test" is not on PATH — icons are boxes (fix: install it)' && ok "the need is printed" || bad "need line missing: $OUT"
printf '%s\n' "$OUT" | grep -qx 'stage links ok' && ok "links stage ran" || bad "no links stage: $OUT"
[ "$(last)" = "active: soft" ] && ok "the last line is 'active: soft'" || bad "last line: $(last)"

run good
printf '%s\n' "$OUT" | grep -qx 'stage health ok' && ok "a healthy rig: stage health ok" || bad "no 'stage health ok': $OUT"
[ "$(last)" = "active: good" ] && ok "the last line is 'active: good'" || bad "last line: $(last)"
run alpha
printf '%s\n' "$OUT" | grep -qx 'stage health ok' && ok "a rig that declares nothing: stage health ok" || bad "no 'stage health ok': $OUT"
printf '%s\n' "$OUT" | grep -q '^need ' && bad "need lines for a rig that declares nothing" || ok "no need lines"

run bad
[ "$RC" -eq 0 ] && ok "a malformed ! line does not block" || bad "exit $RC: $OUT"
printf '%s\n' "$OUT" | grep -qx 'stage health warn' && ok "it is a warning" || bad "no 'stage health warn': $OUT"
[ "$(last)" = "active: bad" ] && ok "the last line is 'active: bad'" || bad "last line: $(last)"

started="$(date +%s)"
run slow
took=$(( $(date +%s) - started ))
[ "$RC" -eq 0 ] && ok "a check past its timeout does not block" || bad "exit $RC: $OUT"
printf '%s\n' "$OUT" | grep -qx 'stage health warn' && ok "a timeout is a warning" || bad "no 'stage health warn': $OUT"
[ "$took" -lt 8 ] && ok "the switch did not wait for the sleep" || bad "took ${took}s"
[ "$(last)" = "active: slow" ] && ok "the last line is 'active: slow'" || bad "last line: $(last)"

run beta
RC=0; OUT="$("$REPO/bin/rigger" switch --force sick 2>&1)" || RC=$?
[ "$RC" -eq 0 ] && ok "--force before the name switches despite a fatal need" || bad "exit $RC: $OUT"
printf '%s\n' "$OUT" | grep -q '^stage health' && bad "--force printed a health stage" || ok "--force skips the stage"
[ "$(last)" = "active: sick" ] && ok "the last line is 'active: sick'" || bad "last line: $(last)"
run beta
RC=0; OUT="$("$REPO/bin/rigger" switch sick --force 2>&1)" || RC=$?
[ "$RC" -eq 0 ] && ok "--force after the name switches despite a fatal need" || bad "exit $RC: $OUT"
printf '%s\n' "$OUT" | grep -q '^stage health' && bad "--force printed a health stage" || ok "--force skips the stage"
[ "$(head -1 "$state")" = sick ] && ok "state says sick" || bad "state: $(cat "$state")"
unset RIGGER_CHECK_TIMEOUT

# ── 4. reload failure ──────────────────────────────────────────────────────
echo "4. reload failure"
: > "$TMP/fail-reload"
: > "$TMP/calls.log"
RC=0
OUT="$(HYPRLAND_INSTANCE_SIGNATURE=test "$REPO/bin/rigger" switch alpha 2>&1)" || RC=$?
rm -f "$TMP/fail-reload"
[ "$RC" -ne 0 ] && ok "exit non-zero" || bad "exit 0 although reload failed"
printf '%s\n' "$OUT" | grep -qx 'stage reload fail' && ok "stage reload fail" || bad "no 'stage reload fail': $OUT"
[ "$(last)" = "active: alpha" ] && ok "the last line is 'active: alpha' (the links step succeeded)" || bad "last line: $(last)"
[ "$(head -1 "$state")" = alpha ] && ok "state says alpha" || bad "state: $(cat "$state")"
grep -qx 'hyprctl reload' "$TMP/calls.log" && ok "hyprctl reload went to the stub" || bad "calls.log: $(cat "$TMP/calls.log")"

# ── 4b. a failing session.sh start ─────────────────────────────────────────
echo "4b. session.sh start fails"
mkdir -p "$TMP/rigs/gamma/hypr"
: > "$TMP/rigs/gamma/hypr/hyprland.lua"
printf '#!/bin/sh\n[ "$1" = start ] || exit 0\necho boom >&2\nexit 3\n' > "$TMP/rigs/gamma/session.sh"
chmod +x "$TMP/rigs/gamma/session.sh"
printf 'gamma = %s/rigs/gamma\n' "$TMP" >> "$XDG_CONFIG_HOME/rigger/rigs.conf"
RC=0
OUT="$(WAYLAND_DISPLAY=test HYPRLAND_INSTANCE_SIGNATURE=test "$REPO/bin/rigger" switch gamma 2>&1)" || RC=$?
[ "$RC" -ne 0 ] && ok "exit non-zero" || bad "exit 0 although session.sh start failed"
printf '%s\n' "$OUT" | grep -qx 'daemons: session.sh start exited 3: boom' && ok "the log says why" || bad "no daemons line: $OUT"
printf '%s\n' "$OUT" | grep -A1 -x 'daemons: session.sh start exited 3: boom' | tail -n 1 | grep -qx 'stage daemons fail' \
    && ok "stage daemons fail follows it" || bad "order: $OUT"
[ "$(last)" = "active: gamma" ] && ok "the last line is 'active: gamma'" || bad "last line: $(last)"

# A silent failure: no stderr, so the line has no reason after the code, and
# an empty grep under pipefail must not end the switch early.
printf '#!/bin/sh\n[ "$1" = start ] || exit 0\nexit 5\n' > "$TMP/rigs/gamma/session.sh"
"$REPO/bin/rigger" switch alpha >/dev/null 2>&1 || true   # leave gamma, so the next switch is a real one
OUT="$(WAYLAND_DISPLAY=test HYPRLAND_INSTANCE_SIGNATURE=test "$REPO/bin/rigger" switch gamma 2>&1)" || true
printf '%s\n' "$OUT" | grep -qx 'daemons: session.sh start exited 5' && ok "a silent failure still gets its line" || bad "silent: $OUT"
[ "$(last)" = "active: gamma" ] && ok "and the last line is still 'active: gamma'" || bad "silent last line: $(last)"

# ── 4b2. the rig that is already on ────────────────────────────────────────
# Its session.sh stop would kill the shell that daemons_sync has just left running.
echo "4b2. switch to the same rig"
for r in one two; do
    mkdir -p "$TMP/rigs/$r/hypr"
    : > "$TMP/rigs/$r/hypr/hyprland.lua"
    printf '#!/bin/sh\necho "%s $1" >> "%s/session.log"\n' "$r" "$TMP" > "$TMP/rigs/$r/session.sh"
    chmod +x "$TMP/rigs/$r/session.sh"
    printf '%s = %s/rigs/%s\n' "$r" "$TMP" "$r" >> "$XDG_CONFIG_HOME/rigger/rigs.conf"
done
wrun() { : > "$TMP/session.log"; RC=0; OUT="$(WAYLAND_DISPLAY=test HYPRLAND_INSTANCE_SIGNATURE=test "$REPO/bin/rigger" switch "$1" 2>&1)" || RC=$?; }
session() { tr '\n' ',' < "$TMP/session.log"; }
wrun one
[ "$(session)" = "one start," ] && ok "from a rig with no session.sh: start only" || bad "calls: $(session)"
wrun two
[ "$(session)" = "one stop,two start," ] && ok "another rig: the old one's stop, the new one's start" || bad "calls: $(session)"
printf '%s\n' "$OUT" | grep -q 'already on' && bad "another rig is called already on" || ok "another rig is not called already on"
wrun two
[ "$(session)" = "" ] && ok "the same rig: session.sh is not called" || bad "calls: $(session)"
[ "$RC" -eq 0 ] && ok "the same rig: exit 0" || bad "exit $RC: $OUT"
printf '%s\n' "$OUT" | grep -qx 'two is already on; refreshed' && ok "and says so" || bad "no line: $OUT"
grep -qx 'notify-send rigger: two is already on refreshed' "$TMP/calls.log" && ok "and on the screen" || bad "no notification"
[ "$(last)" = "active: two" ] && ok "the last line is 'active: two'" || bad "last line: $(last)"
printf '%s\n' "$OUT" | grep -qx 'stage reload ok' && ok "the config is read again" || bad "no reload: $OUT"

# `active` is written before the daemons stage: a switch cut off there names a
# rig that never started, and asking again has to finish the job.
mkdir -p "$XDG_STATE_HOME/rigger"
OUT="$("$REPO/bin/rigger" switch one 2>&1)"      # no WAYLAND_DISPLAY: no daemons
[ "$(head -1 "$state")" = one ] && ok "a switch with no session moves the links" || bad "state: $(cat "$state")"
wrun one
[ "$(session)" = "two stop,one start," ] && ok "asked again in a session: the switch is finished" || bad "calls: $(session)"

# A start that failed is tried again, after a stop.
printf '[ "$1" = stop ] || [ ! -e "$0.fail" ] || exit 4\n' >> "$TMP/rigs/two/session.sh"
: > "$TMP/rigs/two/session.sh.fail"; : > "$TMP/calls.log"
wrun two
[ "$RC" -ne 0 ] && ok "a failing start fails the switch" || bad "exit 0: $OUT"
grep -q '^notify-send' "$TMP/calls.log" && bad "an ordinary switch sent a notification" || ok "an ordinary switch sends no notification"
wrun two
[ "$(session)" = "two stop,two start," ] && ok "a failed start: asked again, it is started again" || bad "calls: $(session)"
grep -q "^notify-send rigger: two wasn't refreshed" "$TMP/calls.log" && ok "a refresh that failed is notified" || bad "calls: $(cat "$TMP/calls.log")"
printf '%s\n' "$OUT" | grep -q 'refreshed' && bad "a failed refresh claims success" || ok "and does not claim success"
printf '!bin no-such-tool-for-rigger-test\n' > "$TMP/rigs/two/requires"; : > "$TMP/calls.log"
wrun two
[ "$RC" -ne 0 ] && grep -q "^notify-send rigger: two wasn't refreshed" "$TMP/calls.log" && ok "a refresh refused by the check is notified too" || bad "exit $RC, calls: $(cat "$TMP/calls.log")"
rm "$TMP/rigs/two/requires" "$TMP/rigs/two/session.sh.fail"; wrun two; wrun two
[ "$(session)" = "" ] && ok "started at last: left alone from then on" || bad "calls: $(session)"

# The same name, now another folder: another rig.
cp -r "$TMP/rigs/two" "$TMP/rigs/two-b"; sed -i 's/echo "two /echo "two-b /' "$TMP/rigs/two-b/session.sh"
sed -i "s#^two = .*#two = $TMP/rigs/two-b#" "$XDG_CONFIG_HOME/rigger/rigs.conf"
wrun two
[ "$(session)" = "two stop,two-b start," ] && ok "the same name in another folder is another rig" || bad "calls: $(session)"

# The state an older rigger left: no session file, the rig is running.
# "Is running" is told by its scopes, so systemctl lists one here.
cp "$FAKEBIN/systemctl" "$TMP/systemctl.plain"
printf '#!/bin/sh\ncase "$*" in *list-units*) echo "%sabc.scope loaded active running x";; esac\nexit 0\n' "$RIGGER_UNIT_PREFIX" > "$FAKEBIN/systemctl"
rm -f "$XDG_STATE_HOME/rigger/session"
wrun two
[ "$(session)" = "" ] && ok "no session file, its programs run: left alone" || bad "calls: $(session)"
rm -f "$XDG_STATE_HOME/rigger/session"
"$REPO/bin/rigger" switch one >/dev/null 2>&1      # cut off: the daemons stage is not reached
wrun one
[ "$(session)" = "two-b stop,one start," ] && ok "no session file and a switch cut off: asked again, it is finished" || bad "calls: $(session)"
wrun two
cp "$TMP/systemctl.plain" "$FAKEBIN/systemctl"
rm -f "$XDG_STATE_HOME/rigger/session"
wrun two
[ "$(session)" = "two-b stop,two-b start," ] && ok "no session file, nothing runs: started" || bad "calls: $(session)"

# session.sh on rigger's side moves with `rigs rename`; the old rig is still stopped.
mkdir -p "$XDG_CONFIG_HOME/rigger/rigs/two"
printf '#!/bin/sh\necho "side $1" >> "%s/session.log"\n' "$TMP" > "$XDG_CONFIG_HOME/rigger/rigs/two/session.sh"
chmod +x "$XDG_CONFIG_HOME/rigger/rigs/two/session.sh"
wrun one; wrun two
"$REPO/bin/rigger" rigs rename two moved >/dev/null 2>&1 || bad "rename failed"
wrun one
[ "$(session)" = "side stop,one start," ] && ok "a renamed rig is still stopped" || bad "calls: $(session)"
"$REPO/bin/rigger" rigs rename moved two >/dev/null 2>&1; rm -r "$XDG_CONFIG_HOME/rigger/rigs/two"

# Login starts the rig and leaves the same mark a switch does.
wrun two; rm -f "$XDG_STATE_HOME/rigger/session"; : > "$TMP/session.log"
WAYLAND_DISPLAY=test "$REPO/bin/rigger" login >/dev/null 2>&1 || true
[ "$(session)" = "two-b start," ] && ok "login starts the rig" || bad "calls: $(session)"
wrun two
[ "$(session)" = "" ] && ok "and the rig counts as running after it" || bad "calls: $(session)"

rm -f "$XDG_STATE_HOME/rigger/active" "$XDG_STATE_HOME/rigger/session"
wrun two
[ "$(session)" = "two-b start," ] && ok "no rig on yet: start only" || bad "calls: $(session)"

# ── 4b3. two switches at once ──────────────────────────────────────────────
# one's session.sh is slow and leaves a daemon behind; the second switch waits for
# the first to end, and the daemon does not keep the lock.
echo "4b3. two switches at once"
wrun two
printf '#!/bin/sh\necho "one $1" >> "%s/session.log"\n[ "$1" = stop ] && exit 0\nsleep 5 >/dev/null 2>&1 &\nsleep 1\necho "one started" >> "%s/session.log"\n' "$TMP" "$TMP" > "$TMP/rigs/one/session.sh"
: > "$TMP/session.log"
WAYLAND_DISPLAY=test HYPRLAND_INSTANCE_SIGNATURE=test "$REPO/bin/rigger" switch one >/dev/null 2>&1 &
first=$!
for _ in $(seq 100); do grep -q 'one start' "$TMP/session.log" && break; sleep 0.05; done
t0="$(date +%s%N)"
RC=0; OUT="$(WAYLAND_DISPLAY=test HYPRLAND_INSTANCE_SIGNATURE=test "$REPO/bin/rigger" switch two 2>&1)" || RC=$?
took=$(( ($(date +%s%N) - t0) / 1000000 ))
wait "$first" || true
[ "$(session)" = "two-b stop,one start,one started,one stop,two-b start," ] && ok "the second waits for the first, then stops its rig" || bad "calls: $(session)"
[ "$(head -1 "$state")" = two ] && [ "$RC" -eq 0 ] && ok "the one asked for last is on" || bad "exit $RC, state: $(cat "$state")"
# A switch that is stuck does not take away the way out; nor does a login skip the queue.
flock "$XDG_STATE_HOME/rigger/switch.lock" sleep 6 & holder=$!
sleep 0.2; RIGGER_SWITCH_WAIT=1 wrun one
[ "$(last)" = "active: one" ] && ok "a lock held too long: the switch goes ahead" || bad "last line: $(last)"
: > "$TMP/session.log"; WAYLAND_DISPLAY=test RIGGER_SWITCH_WAIT=30 timeout 1 "$REPO/bin/rigger" login >/dev/null 2>&1 || true
[ "$(session)" = "" ] && ok "a login waits for a switch" || bad "calls: $(session)"
kill "$holder" 2>/dev/null; wait "$holder" 2>/dev/null || true
wrun two
[ "$took" -lt 4000 ] && ok "a daemon the first one started does not hold the lock" || bad "waited $took ms"

# ── 4c. the timing file ────────────────────────────────────────────────────
echo "4c. last-switch"
ls_file="$XDG_STATE_HOME/rigger/last-switch"
"$REPO/bin/rigger" switch alpha >/dev/null 2>&1 || true
OUT="$(WAYLAND_DISPLAY=test HYPRLAND_INSTANCE_SIGNATURE=test "$REPO/bin/rigger" switch beta 2>&1)" || true
[ -f "$ls_file" ] && ok "last-switch exists" || bad "no last-switch"
head -n 1 "$ls_file" | grep -Eq '^switch alpha -> beta [0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]{8}[+-][0-9]{4}$' \
    && ok "the header names old and new and the time" || bad "header: $(head -n 1 "$ls_file")"
stages="$(awk '$1 ~ /^(health|preflight|links|settings|animations|rules|reload|theme|daemons|hooks)$/ {printf "%s ", $1}' "$ls_file")"
[ "$stages" = "health preflight links settings animations rules reload theme daemons hooks " ] \
    && ok "one line per stage, in order" || bad "stages: $stages"
badlines="$(grep -vE '^(switch |active )' "$ls_file" | grep -vE '^[a-z.]+ (ok|warn|fail|skip) [0-9]+ [0-9]+ [0-9]+$' || true)"
[ -z "$badlines" ] && ok "every stage line has five fields with integer ms" || bad "malformed: $badlines"
for sub in daemons.stop daemons.start session.stop session.start; do
    grep -q "^$sub " "$ls_file" && ok "$sub is timed" || bad "no $sub line"
done
tail -n 1 "$ls_file" | grep -Eq '^active beta [0-9]+$' && ok "active <name> <ms> is last" || bad "last: $(tail -n 1 "$ls_file")"
printf '%s\n' "$OUT" | grep -q '^stage daemons ok$' && ! printf '%s\n' "$OUT" | grep -Eq '[0-9]{3,} ?ms|last-switch' \
    && ok "stdout carries no timings" || bad "stdout: $OUT"
"$REPO/bin/rigger" switch alpha --force >/dev/null 2>&1 || true
grep -q '^health skip ' "$ls_file" && ok "--force: health skip" || bad "no health skip"

# History: the switch before this one is last-switch.1 and names its own pair.
head -n 1 "$ls_file.1" | grep -Eq '^switch alpha -> beta ' && ok "last-switch.1 is the previous switch" || bad "history: $(head -n 1 "$ls_file.1")"
for _ in 1 2 3 4 5 6 7 8 9 10 11 12; do "$REPO/bin/rigger" switch alpha >/dev/null 2>&1 || true; "$REPO/bin/rigger" switch beta >/dev/null 2>&1 || true; done
[ -f "$ls_file.9" ] && [ ! -e "$ls_file.10" ] && ok "ten timing files are kept, no more" || bad "history length: $(ls "$ls_file"*)"

# A timing file that cannot be written: the switch must still finish. (A whole
# state folder that cannot be written stops it: see 4d.)
rm -f "$ls_file"; mkdir "$ls_file"
RC=0
OUT="$("$REPO/bin/rigger" switch beta 2>&1)" || RC=$?
[ "$RC" -eq 0 ] && ok "unwritable timing file: exit 0" || bad "exit $RC with an unwritable timing file: $OUT"
[ "$(last)" = "active: beta" ] && ok "unwritable timing file: last line is 'active: beta'" || bad "last: $(last)"
rm -rf "$ls_file"

# ── 4d. a state folder that can't be written ───────────────────────────────
# A full disk must leave the session as it was: nothing under ~/.config moves and
# the old state files stay whole. /dev/full behind a .new name is a full disk.
# links.to is left out: it is written first and may already be the wider one.
echo "4d. a full disk"
S="$XDG_STATE_HOME/rigger"
snapshot() { find "$cfg" -mindepth 1 -printf '%P -> %l\n' | LC_ALL=C sort; cat "$S/active" "$S/links" 2>/dev/null || true; }
"$REPO/bin/rigger" switch alpha >/dev/null 2>&1 || true
for full in folder links.to.new links.new active.new; do
    before="$(snapshot)"
    if [ "$full" = folder ]; then chmod 555 "$S"; else ln -s /dev/full "$S/$full"; fi
    run beta
    chmod 755 "$S"
    [ "$RC" -ne 0 ] && ok "$full: the switch fails" || bad "$full: exit 0: $OUT"
    [[ "$OUT" == *"the state folder can't be written: $S"* ]] && ok "$full: and names the folder" || bad "$full: $OUT"
    [ "$(snapshot)" = "$before" ] && ok "$full: config, active and manifest are as they were" || bad "$full: changed: $(diff <(echo "$before") <(snapshot))"
    [ "$(last)" = "active: alpha" ] && ok "$full: still on alpha" || bad "$full: $(last)"
    rm -f "$S/links.to.new" "$S/links.new" "$S/active.new"
done
run beta
[ "$RC" -eq 0 ] && [ "$(head -1 "$S/active")" = beta ] && ok "with room again the switch works" || bad "exit $RC: $OUT"

# autostart and env belong to the rig they were collected from.
printf 'old\0' > "$S/autostart"; printf 'A=1\0' > "$S/env"
"$REPO/bin/rigger" switch beta >/dev/null 2>&1 || true
[ -e "$S/autostart" ] && [ -e "$S/env" ] && ok "a refresh keeps autostart and env" || bad "gone on a refresh"
"$REPO/bin/rigger" switch alpha >/dev/null 2>&1 || true
[ ! -e "$S/autostart" ] && [ ! -e "$S/env" ] && ok "another rig: the old one's lists are gone" || bad "they stayed"

# No list in a session (the collect failed): nothing is stopped or started.
cp "$FAKEBIN/systemctl" "$TMP/systemctl.plain"
printf '#!/bin/sh\necho "systemctl $*" >> "%s/calls.log"\ncase "$*" in *list-units*) echo "%sabc.scope loaded active running x";; esac\nexit 0\n' "$TMP" "$RIGGER_UNIT_PREFIX" > "$FAKEBIN/systemctl"
wrun one
: > "$TMP/no-collect"; : > "$TMP/calls.log"; mark="$(cat "$S/session")"
wrun two
[ "$RC" -ne 0 ] && printf '%s\n' "$OUT" | grep -qx 'stage daemons fail' && ok "no autostart list: stage daemons fail" || bad "exit $RC: $OUT"
[[ "$OUT" == *"nothing stopped or started"* ]] && ok "and says why" || bad "$OUT"
grep -qE '^systemctl --user (stop|kill)|^systemd-run' "$TMP/calls.log" && bad "something was signalled: $(cat "$TMP/calls.log")" || ok "nothing stopped or started"
[ "$(session)" = "" ] && [ "$(cat "$S/session")" = "$mark" ] && ok "session.sh and the session file are left alone" || bad "calls: $(session)"
rm "$TMP/no-collect"; cp "$TMP/systemctl.plain" "$FAKEBIN/systemctl"

# A rename rewrites `active`: whole, or the old one stays.
wrun one
before="$(cat "$S/active")"
ln -s /dev/full "$S/active.rigreg-new"
"$REPO/bin/rigger" rigs rename one uno >/dev/null 2>&1 && bad "rename on a full disk: exit 0" || ok "rename on a full disk fails"
[ "$(cat "$S/active")" = "$before" ] && ok "and active is whole" || bad "active: $(cat "$S/active")"
rm -f "$S/active.rigreg-new"
"$REPO/bin/rigger" rigs rename uno one >/dev/null 2>&1 || true

# ── 4e. a locked screen ────────────────────────────────────────────────────
# The lock screen belongs to the rig that is on: stopping the rig kills it and
# leaves Hyprland locked.
echo "4e. a locked screen"
cp "$FAKEBIN/systemctl" "$TMP/systemctl.plain"
printf '#!/bin/sh\necho "systemctl $*" >> "%s/calls.log"\ncase "$*" in *list-units*) [ -e "%s/no-scopes" ] || echo "%sabc.scope loaded active running x";; esac\nexit 0\n' "$TMP" "$TMP" "$RIGGER_UNIT_PREFIX" > "$FAKEBIN/systemctl"
signalled() { grep -qE '^systemctl --user (stop|kill)|^systemd-run' "$TMP/calls.log"; }
wrun one
echo "echo '{\"locked\": true}'" > "$TMP/lock"
manifest_before="$(cat "$S/links")"; active_before="$(cat "$S/active")"
for force in "" --force; do
    : > "$TMP/calls.log"; : > "$TMP/session.log"; RC=0
    OUT="$(WAYLAND_DISPLAY=test HYPRLAND_INSTANCE_SIGNATURE=test "$REPO/bin/rigger" switch two $force 2>&1)" || RC=$?
    what="locked${force:+, $force}"
    [ "$RC" -eq 1 ] && ok "$what: exit 1" || bad "$what: exit $RC: $OUT"
    printf '%s\n' "$OUT" | grep -qx 'stage lock fail' && ok "$what: stage lock fail" || bad "$what: $OUT"
    printf '%s\n' "$OUT" | grep -qx 'rigger: the screen is locked: unlock it first' && ok "$what: says why" || bad "$what: $OUT"
    printf '%s\n' "$OUT" | grep -qE '^stage (health|preflight)' && bad "$what: went on: $OUT" || ok "$what: no later stage"
    [ "$(last)" = "active: one" ] && ok "$what: the last line is the rig still on" || bad "$what: $(last)"
    [ "$(cat "$S/active")" = "$active_before" ] && [ "$(cat "$S/links")" = "$manifest_before" ] && [ "$(session)" = "" ] \
        && ! signalled && ok "$what: nothing changed" || bad "$what: something changed: $(cat "$TMP/calls.log")"
done
: > "$TMP/calls.log"
wrun one
grep -q "^notify-send rigger: one wasn't refreshed" "$TMP/calls.log" && ok "locked: a refused refresh is notified" || bad "calls: $(cat "$TMP/calls.log")"

# Anything but a clear yes goes on as before.
for answer in "echo '{\"locked\": false}'" "echo 'unknown request'" "echo \"Couldn't connect\"; exit 4"; do
    printf '%s\n' "$answer" > "$TMP/lock"
    wrun one
    started="$(date +%s)"; wrun two
    [ "$RC" -eq 0 ] && [ "$(head -1 "$S/active")" = two ] && [ "$(( $(date +%s) - started ))" -lt 5 ] \
        && ok "hyprctl says: $answer: the switch goes on" || bad "$answer: exit $RC: $OUT"
done

# No answer is not a no: the lock screen may be there. Asked three times.
mkdir -p "$XDG_RUNTIME_DIR/hypr/test"
refused() {
    rm -f "$TMP/lock"; wrun one; printf '%s\n' "$2" > "$TMP/lock"; : > "$TMP/calls.log"
    started="$(date +%s)"; wrun two
    [ "$RC" -eq 1 ] && [ "$(head -1 "$S/active")" = one ] && ! signalled && [ "$(( $(date +%s) - started ))" -lt 7 ] \
        && [ "$(grep -c '^hyprctl locked' "$TMP/calls.log")" = "$3" ] && [[ "$OUT" == *"$4"* ]] \
        && ok "$1: nothing is switched" || bad "$1: exit $RC, asked $(grep -c '^hyprctl locked' "$TMP/calls.log"): $OUT"
}
refused "hyprctl hangs" "exec sleep 5" 3 "couldn't tell whether the screen is locked"
refused "hyprctl hangs and ignores TERM" "trap '' TERM; exec sleep 8" 3 "couldn't tell whether the screen is locked"
echo $$ > "$XDG_RUNTIME_DIR/hypr/test/hyprland.lock"
refused "hyprctl fails and Hyprland is alive" "exit 4" 3 "couldn't tell whether the screen is locked"
refused "a yes with a failure code" "echo '{\"locked\": true}'; exit 1" 1 "the screen is locked: unlock it first"
rm -f "$XDG_RUNTIME_DIR/hypr/test/hyprland.lock" "$TMP/lock"; wrun one
printf 'if [ -e "%s/asked" ]; then echo %s; else : > "%s/asked"; exec sleep 5; fi\n' "$TMP" "'{\"locked\": false}'" "$TMP" > "$TMP/lock"
rm -f "$TMP/asked"; wrun two
[ "$RC" -eq 0 ] && [ "$(head -1 "$S/active")" = two ] && ok "one missed answer is asked again" || bad "exit $RC: $OUT"
rm -f "$TMP/asked"

# Locked while the switch is on its way: asked again before anything is stopped.
rm -f "$TMP/lock"; wrun one; mark="$(cat "$S/session")"
printf 'if [ -e "%s/asked" ]; then echo %s; else : > "%s/asked"; echo %s; fi\n' \
    "$TMP" "'{\"locked\": true}'" "$TMP" "'{\"locked\": false}'" > "$TMP/lock"
rm -f "$TMP/asked"; : > "$TMP/calls.log"
wrun two
[ "$RC" -ne 0 ] && printf '%s\n' "$OUT" | grep -qx 'stage daemons fail' && ok "locked at the daemons stage: stage daemons fail" || bad "exit $RC: $OUT"
[[ "$OUT" == *"unlock and choose the rig again"* ]] && ok "and says what to do" || bad "$OUT"
! signalled && [ "$(session)" = "" ] && ok "nothing stopped or started, no session.sh" || bad "calls: $(session); $(cat "$TMP/calls.log")"
grep -q '__rigger.collect' "$TMP/calls.log" && bad "the autostart list was collected" || ok "nothing collected"
[ "$(cat "$S/session")" = "$mark" ] && ok "state/session still names the old rig" || bad "session: $(cat "$S/session")"
rm -f "$TMP/lock" "$TMP/asked"
wrun two
[ "$RC" -eq 0 ] && [ "$(session)" = "one stop,two-b start," ] && ok "unlocked, chosen again: the switch is finished" || bad "exit $RC, calls: $(session)"
# The same, later: <n> answers of "no" and then "yes".
locks_after() {
    rm -f "$TMP/lock"; wrun one; : > "$TMP/asked"; : > "$TMP/calls.log"
    printf 'echo x >> "%s/asked"; if [ "$(wc -l < "%s/asked")" -gt %s ]; then echo %s; else echo %s; fi\n' \
        "$TMP" "$TMP" "$1" "'{\"locked\": true}'" "'{\"locked\": false}'" > "$TMP/lock"
    wrun two
}
locks_after 2
[ "$RC" -ne 0 ] && ! signalled && [ "$(session)" = "" ] && ok "locked right before the old programs stop: none is stopped" || bad "exit $RC, calls: $(session); $(cat "$TMP/calls.log")"
locks_after 3
[ "$RC" -ne 0 ] && signalled && [ "$(session)" = "" ] && [ "$(cat "$S/session")" = "$mark" ] && ok "locked while they were stopping: session.sh is left alone" || bad "exit $RC, calls: $(session); $(cat "$TMP/calls.log")"
rm -f "$TMP/lock"; wrun two
# Back to one instead: its programs had been stopped by then.
wrun one
! printf '%s\n' "$OUT" | grep -qx kept && ok "back to a rig that was stopped halfway: not called kept" || bad "$OUT"
wrun two
[ "$RC" -eq 0 ] && [ "$(session)" = "one stop,two-b start," ] && ok "unlocked, chosen again: finished here too" || bad "exit $RC, calls: $(session)"
echo "echo '{\"locked\": true}'" > "$TMP/lock"; : > "$TMP/calls.log"; RC=0
WAYLAND_DISPLAY=test HYPRLAND_INSTANCE_SIGNATURE=test "$REPO/bin/rigger" daemons >/dev/null 2>&1 || RC=$?
[ "$RC" -ne 0 ] && ! signalled && ok "rigger daemons asks too" || bad "exit $RC: $(cat "$TMP/calls.log")"
: > "$TMP/calls.log"; WAYLAND_DISPLAY=test HYPRLAND_INSTANCE_SIGNATURE=test "$REPO/bin/rigger" login >/dev/null 2>&1 || true
grep -q '^hyprctl locked' "$TMP/calls.log" && bad "login asked" || ok "login does not ask"
rm -f "$TMP/lock" "$TMP/asked"

# A rig that failed to load and starts nothing: the desktop before it stays.
mkdir -p "$TMP/rigs/empty/hypr"; : > "$TMP/rigs/empty/hypr/hyprland.lua"
printf 'empty = %s/rigs/empty\n' "$TMP" >> "$XDG_CONFIG_HOME/rigger/rigs.conf"
wrun one; mark="$(cat "$S/session")"; : > "$TMP/calls.log"
printf 'echo "broken here" > "%s/last-error"\n' "$S" > "$TMP/reload"
wrun empty
! signalled && [ "$(session)" = "" ] && [ "$(cat "$S/session")" = "$mark" ] && ok "failed to load, starts nothing: the programs before it stay" || bad "calls: $(session); $(cat "$TMP/calls.log")"
[[ "$OUT" == *"left running"* && "$OUT" == *"problem: broken here"* && "$(last)" == "active: empty" ]] && ok "and it is said" || bad "$OUT"
: > "$TMP/calls.log"; WAYLAND_DISPLAY=test HYPRLAND_INSTANCE_SIGNATURE=test "$REPO/bin/rigger" daemons >/dev/null 2>&1 || true
! signalled && ok "rigger daemons leaves them too" || bad "calls: $(cat "$TMP/calls.log")"
# What hypr-local starts is in the list too, and is not the rig's.
wrun one; printf 'from-hypr-local\0' > "$TMP/wanted"; : > "$TMP/calls.log"
wrun empty
! signalled && [[ "$OUT" == *"left running"* ]] && ok "also when hypr-local starts something" || bad "$OUT; $(cat "$TMP/calls.log")"
echo 'hl.exec_cmd("its-own")' > "$TMP/rigs/empty/hypr/hyprland.lua"; wrun one; : > "$TMP/calls.log"; wrun empty
signalled && ok "a rig that starts something of its own is switched to" || bad "$OUT"
: > "$TMP/rigs/empty/hypr/hyprland.lua"; rm -f "$TMP/wanted"; wrun one; wrun empty
rm -f "$TMP/reload"; : > "$TMP/no-scopes"; wrun one; rm -f "$TMP/no-scopes"
printf '%s\n' "$OUT" | grep -qx kept && [ "$(session)" = "" ] && ok "going back: its programs never left, and the switcher is told" || bad "calls: $(session); $OUT"
: > "$TMP/calls.log"; wrun empty
printf '%s\n' "$OUT" | grep -qx bare && ok "a rig that starts nothing: the switcher is told not to wait" || bad "$OUT"
signalled && [ "$(session)" = "one stop," ] && ok "mended and chosen again: the switch is finished" || bad "calls: $(session); $(cat "$TMP/calls.log")"
wrun one; : > "$TMP/calls.log"; printf 'echo "broken here" > "%s/last-error"\n' "$S" > "$TMP/reload"
wrun two
signalled && [ "$(session)" = "one stop,two-b start," ] && ok "one with a session.sh is switched as before" || bad "calls: $(session)"
rm -f "$TMP/reload" "$S/last-error"
sed -i '/^empty = /d' "$XDG_CONFIG_HOME/rigger/rigs.conf"
cp "$TMP/systemctl.plain" "$FAKEBIN/systemctl"


# ── 4f. the notification daemon ────────────────────────────────────────────
# D-Bus starts it as a user service, outside rigger's scopes, so it stayed with
# the rig before. $TMP/owner is the unit of whoever owns the name.
echo "4f. the notification daemon"
cp "$FAKEBIN/systemctl" "$TMP/systemctl.plain"
cat > "$FAKEBIN/busctl" <<FAKE
#!/bin/sh
echo "busctl \$*" >> "$TMP/calls.log"
case "\$*" in *" list "*) exit 0 ;; *NameHasOwner*) echo "b false"; exit 0 ;; esac
[ ! -e "$TMP/bus-hangs" ] || { trap '' TERM; exec sleep 8; }
[ -e "$TMP/owner" ] || exit 1
case "\$*" in
    *"GetNameOwner s org.freedesktop.Notifications") echo 's ":1.42"' ;;
    *"status :1.42") printf 'PID=1\nUnit=user@1000.service\nUserUnit=%s\nUniqueName=:1.42\n' "\$(cat "$TMP/owner")" ;;
    *) exit 1 ;;
esac
FAKE
printf '#!/bin/sh\necho "systemctl $*" >> "%s/calls.log"\ncase "$*" in *list-units*) echo "%sabc.scope loaded active running x";; *"stop -- "*) [ ! -e "%s/stop-hangs" ] || { trap "" TERM; exec sleep 8; } ;; esac\nexit 0\n' "$TMP" "$RIGGER_UNIT_PREFIX" "$TMP" > "$FAKEBIN/systemctl"
printf 'new-shell\0' > "$TMP/wanted"
stops() { grep -E '^systemctl --user (stop|kill)' "$TMP/calls.log" | grep -v "$RIGGER_UNIT_PREFIX" || true; }
# A switch to the other rig of one and two, with <unit> owning the name.
other() { printf '%s' "$1" > "$TMP/owner"; wrun one; : > "$TMP/calls.log"; wrun two; sleep 0.3; }

for unit in mako.service swaync.service dunst.service 'dbus-:1.2-org.freedesktop.Notifications@0.service'; do
    other "$unit"
    [ "$RC" -eq 0 ] && [ "$(stops)" = "systemctl --user stop -- $unit" ] && ok "$unit goes with its rig" || bad "$unit: exit $RC: $(cat "$TMP/calls.log")"
done
order="$(grep -nE "^systemctl --user stop ${RIGGER_UNIT_PREFIX}|^systemctl --user stop -- |^systemd-run" "$TMP/calls.log" | sed -E 's/^[0-9]+:(systemd-run|systemctl --user stop (--)?).*/\1/' | tr '\n' ',')"
[ "$order" = "systemctl --user stop ,systemctl --user stop --,systemd-run," ] \
    && ok "after the old scopes stop, before the new ones start" || bad "order: $order: $(cat "$TMP/calls.log")"
asked="$(grep -E '^busctl .*(Notifications| status )' "$TMP/calls.log")"
[[ "$(head -n 1 <<< "$asked")" == *"GetNameOwner s org.freedesktop.Notifications" && "$asked" != *"status org."* ]] \
    && ok "the owner is asked for by name, its unit by the unique name: nothing is started" || bad "asked: $asked"

for unit in wayland-wm@hyprland.desktop.service app-foot-123.scope "${RIGGER_UNIT_PREFIX}abc.scope" \
        'strange name; x.service' makoX.service user@1000.service; do
    other "$unit"
    [ "$RC" -eq 0 ] && [ -z "$(stops)" ] && ok "left alone: $unit" || bad "$unit: $(stops)"
done
rm -f "$TMP/owner"; wrun one; : > "$TMP/calls.log"; wrun two
[ "$RC" -eq 0 ] && [ -z "$(stops)" ] && ! grep -q 'busctl.* status' "$TMP/calls.log" && ok "no owner: nothing more is asked or stopped" || bad "$(cat "$TMP/calls.log")"

printf 'mako.service' > "$TMP/owner"; : > "$TMP/calls.log"; wrun two
[ -z "$(stops)" ] && ! grep -q Notifications "$TMP/calls.log" && ok "the rig that is on keeps its notifications" || bad "$(cat "$TMP/calls.log")"
# session.sh start failed: the rig is on, but state/session names none.
SESSION="$(find "$TMP" -path '*rigger/session' | head -n 1)"; cp "$SESSION" "$TMP/session.kept"
printf '\n\n' > "$SESSION"; : > "$TMP/calls.log"; wrun two
[ -z "$(stops)" ] && ok "also when its session.sh had failed" || bad "$(stops)"
cp "$TMP/session.kept" "$SESSION"
: > "$TMP/calls.log"; WAYLAND_DISPLAY=test "$REPO/bin/rigger" login >/dev/null 2>&1 || true
[ -z "$(stops)" ] && ! grep -q Notifications "$TMP/calls.log" && ok "login does not ask" || bad "$(cat "$TMP/calls.log")"

for hang in bus-hangs stop-hangs; do
    : > "$TMP/$hang"
    started="$(date +%s)"; other mako.service; took=$(( $(date +%s) - started ))
    # Two switches in whole seconds: under 8 means neither sat out the hang.
    [ "$RC" -eq 0 ] && [ "$took" -lt 8 ] && ok "$hang: the switch goes on" || bad "$hang: exit $RC after ${took}s: $OUT"
    rm "$TMP/$hang"
done
rm -f "$TMP/owner" "$TMP/wanted"
cp "$TMP/systemctl.plain" "$FAKEBIN/systemctl"

# ── 4g. what the person opened from the old rig's menu ─────────────────────
# The unit abc has a panel (10) and a program with a window (50). StartTransientUnit
# is a stub: it takes the program out of the unit, unless told to refuse.
echo "4g. the person's programs"
cp "$FAKEBIN/hyprctl" "$TMP/hyprctl.plain"; cp "$FAKEBIN/busctl" "$TMP/busctl.plain"
export RIGGER_PROC="$TMP/proc" RIGGER_CGROUPS="$TMP/cg"
scope="${RIGGER_UNIT_PREFIX}abc.scope"
mkdir -p "$TMP/proc/10" "$TMP/proc/50" "$TMP/cg/$scope"; echo "btime 900" > "$TMP/proc/stat"
echo "10 (panel) S 1 1 1 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 10000 0" > "$TMP/proc/10/stat"
echo "50 (editor) S 1 1 1 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 90000 0" > "$TMP/proc/50/stat"
{ echo '#!/bin/sh'; echo "if [ \"\$1\" = clients ]; then echo \"\$*\" >> '$TMP/calls.log'; [ ! -e '$TMP/silent' ] || exit 1; printf '[{\\n    \"pid\": 50,\\n}]\\n'; exit 0; fi"
  echo "if [ \"\$1\" = layers ]; then printf '{\\n    \"pid\": 10\\n}\\n'; exit 0; fi"; echo "exec '$TMP/hyprctl.plain' \"\$@\""; } > "$FAKEBIN/hyprctl"
{ echo '#!/bin/sh'; echo "echo \"busctl \$*\" >> '$TMP/calls.log'"
  echo "case \"\$*\" in *NameHasOwner*) echo 'b false' ;; *StartTransientUnit*) [ ! -e '$TMP/refuse' ] || exit 1; sed -i '/^50\$/d' '$TMP/cg/$scope/cgroup.procs' ;; esac"; } > "$FAKEBIN/busctl"
printf '#!/bin/sh\necho "systemctl $*" >> "%s/calls.log"\ncase "$*" in *list-units*) echo "%s loaded active running x";; *" show "*) echo "Description=rigger born=10000: x"; echo "ControlGroup=/%s";; esac\nexit 0\n' "$TMP" "$scope" "$scope" > "$FAKEBIN/systemctl"
both() { printf '10\n50\n' > "$TMP/cg/$scope/cgroup.procs"; }
both; wrun one; both; : > "$TMP/calls.log"; wrun two
moved="$(grep -n StartTransientUnit "$TMP/calls.log" | head -1 | cut -d: -f1 || true)"
stopped="$(grep -n '^systemctl --user stop' "$TMP/calls.log" | head -1 | cut -d: -f1 || true)"
[ "$RC" -eq 0 ] && [ -n "$moved" ] && [ -n "$stopped" ] && [ "$moved" -lt "$stopped" ] \
    && ok "a program is moved out before the unit is stopped" || bad "exit $RC, moved '$moved', stopped '$stopped': $(cat "$TMP/calls.log")"
[ "$(cat "$TMP/cg/$scope/cgroup.procs")" = 10 ] && ok "and the panel is not" || bad "unit: $(cat "$TMP/cg/$scope/cgroup.procs")"
grep -q '^programs ok ' "$S/last-switch" && ok "its time is in last-switch" || bad "$(cat "$S/last-switch")"

wrun one; both; mark="$(cat "$S/session")"; : > "$TMP/refuse"; : > "$TMP/calls.log"
export PROGRAMS_LIMIT=200; wrun two
[ "$RC" -ne 0 ] && ! signalled && [ "$(session)" = "" ] && [ "$(cat "$S/session")" = "$mark" ] \
    && ok "it can't be moved: nothing is stopped, the switch can be finished later" || bad "exit $RC: $(cat "$TMP/calls.log")"
grep -q '^notify-send rigger: the switch to two is half done It would close editor\. Save your work' "$TMP/calls.log" \
    && ok "a notification names it and says what to do" || bad "$(grep notify "$TMP/calls.log")"
[ "$(last)" = "active: two" ] && ok "the last line is still there for the switcher" || bad "last line: $(last)"
RC=0; : > "$TMP/calls.log"
WAYLAND_DISPLAY=test HYPRLAND_INSTANCE_SIGNATURE=test "$REPO/bin/rigger" switch two --close-programs >/dev/null 2>&1 || RC=$?
[ "$RC" -eq 0 ] && signalled && ! grep -q StartTransientUnit "$TMP/calls.log" && ok "--close-programs goes on without moving anything" || bad "exit $RC"
both; RC=0; : > "$TMP/calls.log"
OUT="$(WAYLAND_DISPLAY=test HYPRLAND_INSTANCE_SIGNATURE=test "$REPO/bin/rigger" daemons 2>&1)" || RC=$?
[ "$RC" -ne 0 ] && ! signalled && [[ "$OUT" == *"were not changed"*"editor"*"run rigger daemons again"* && "$OUT" != *"half done"* ]] \
    && ok "rigger daemons: the same, and it doesn't speak of a switch" || bad "daemons: exit $RC: $OUT"
rm -f "$TMP/refuse"; unset PROGRAMS_LIMIT

# A second unit, that the next rig wants too: nobody looks into it or stops it.
common="$( . "$REPO/lib/daemons.sh"; daemons_unit "applet")"
both; wrun one; both; printf 'applet\0' > "$TMP/wanted"; cp "$FAKEBIN/systemctl" "$TMP/systemctl.one"
sed -i "s|echo \"$scope loaded active running x\"|echo \"$scope loaded active running x\"; echo \"$common.scope loaded active running x\"|" "$FAKEBIN/systemctl"
: > "$TMP/calls.log"; wrun two
[ "$RC" -eq 0 ] && grep -q StartTransientUnit "$TMP/calls.log" && grep "^systemctl --user stop" "$TMP/calls.log" | grep -q "$scope" \
    && ! grep -E "^systemctl --user.* (show|stop|kill) " "$TMP/calls.log" | grep -q "$common" \
    && ok "a unit both rigs share is neither read nor stopped" || bad "shared: exit $RC: $(cat "$TMP/calls.log")"
cp "$TMP/systemctl.one" "$FAKEBIN/systemctl"; rm -f "$TMP/wanted"

both; wrun one; both; active_before="$(cat "$S/active")"; manifest_before="$(cat "$S/links")"
: > "$TMP/silent"; echo $$ > "$XDG_RUNTIME_DIR/hypr/test/hyprland.lock"; : > "$TMP/calls.log"
for force in "" --force; do
    RC=0; OUT="$(WAYLAND_DISPLAY=test HYPRLAND_INSTANCE_SIGNATURE=test "$REPO/bin/rigger" switch two $force 2>&1)" || RC=$?
    [ "$RC" -eq 1 ] && printf '%s\n' "$OUT" | grep -qx 'stage programs fail' && [[ "$OUT" == *"Nothing was changed"*"Hyprland doesn't say which windows are open"* ]] \
        && [ "$(last)" = "active: one" ] && [ "$(cat "$S/active")" = "$active_before" ] && [ "$(cat "$S/links")" = "$manifest_before" ] && ! signalled \
        && ok "Hyprland doesn't say which windows there are${force:+, $force}: nothing begins" || bad "exit $RC: $OUT"
done
printf '%s\n' "$OUT" | grep -q '^refused: .*rigger switch two --close-programs$' && ok "the switcher gets the reason and the way out, on one line" || bad "refused: $OUT"
# The notification daemon may be the very panel that hangs.
printf '#!/bin/sh\ntrap "" TERM; exec sleep 25\n' > "$FAKEBIN/notify-send"; started="$(date +%s)"; wrun two
[ "$RC" -eq 1 ] && [ "$(last)" = "active: one" ] && [ "$(( $(date +%s) - started ))" -lt 5 ] && ok "a notification nobody takes doesn't hold the switch" || bad "after $(( $(date +%s) - started )) s: $OUT"
# The rig that is on, chosen again: usually nothing has to stop, so it isn't asked first.
started="$(date +%s)"; wrun one
printf '%s\n' "$OUT" | grep -qx 'stage links ok' && ok "the rig that is on: only the daemons stage asks" || bad "refresh: exit $RC: $OUT"
[ "$RC" -eq 1 ] && [ "$(( $(date +%s) - started ))" -lt 9 ] && ok "and its notifications don't hold it either" || bad "exit $RC after $(( $(date +%s) - started )) s"
printf '#!/bin/sh\necho "notify-send $*" >> "%s/calls.log"\n' "$TMP" > "$FAKEBIN/notify-send"
rm -f "$TMP/silent" "$XDG_RUNTIME_DIR/hypr/test/hyprland.lock"
# A shell with no name of the session in it: refused before the first step, not in
# the middle.
: > "$TMP/calls.log"; RC=0; OUT="$(WAYLAND_DISPLAY=test "$REPO/bin/rigger" switch two 2>&1)" || RC=$?
[ "$RC" -eq 1 ] && printf '%s\n' "$OUT" | grep -qx 'stage programs fail' && [ "$(cat "$S/active")" = "$active_before" ] && ! signalled \
    && ok "no session to ask: nothing begins" || bad "no session: exit $RC: $OUT"
: > "$TMP/calls.log"; both; WAYLAND_DISPLAY=test HYPRLAND_INSTANCE_SIGNATURE=test "$REPO/bin/rigger" login >/dev/null 2>&1 || true
grep -q '^clients' "$TMP/calls.log" && bad "login looked for programs" || ok "login does not look for programs"
cp "$TMP/hyprctl.plain" "$FAKEBIN/hyprctl"; cp "$TMP/busctl.plain" "$FAKEBIN/busctl"; cp "$TMP/systemctl.plain" "$FAKEBIN/systemctl"
unset RIGGER_PROC RIGGER_CGROUPS


# ── 4g. a rig that loads with an error ─────────────────────────────────────
# entry.lua writes last-error while Hyprland reloads; the switch passes it on.
echo "4g. an error at load"
cat > "$TMP/reload" <<FAKE
printf 'rig.lua:3: boom\\n\\033[31mactive: evil\\r\\tend\\n' > "$S/last-error"
FAKE
problems() { printf '%s\n' "$OUT" | grep '^problem:' || true; }
wrun one; : > "$TMP/calls.log"; wrun two
[ "$RC" -eq 0 ] && ok "exit 0" || bad "exit $RC: $OUT"
[ "$(problems)" = "problem: rig.lua:3: boom  [31mactive: evil  end" ] && ok "one problem line, no control characters" || bad "problem: $(problems | cat -v)"
[ "$(printf '%s\n' "$OUT" | tail -n 2 | head -n 1)" = "$(problems)" ] && [ "$(last)" = "active: two" ] \
    && ok "right before 'active: two'" || bad "$OUT"
: > "$TMP/calls.log"; wrun two
[ -n "$(problems)" ] && ! grep -q '^notify-send' "$TMP/calls.log" && ok "a refresh with a problem does not notify 'refreshed'" || bad "calls: $(cat "$TMP/calls.log")"
rm "$TMP/reload"
printf 'old error\n' > "$S/last-error"; : > "$TMP/calls.log"; wrun two
[ -z "$(problems)" ] && [ ! -e "$S/last-error" ] && ok "an old error is not taken for a new one" || bad "problem: $(problems)"
grep -qx 'notify-send rigger: two is already on refreshed' "$TMP/calls.log" && ok "and the refresh is notified again" || bad "calls: $(cat "$TMP/calls.log")"
printf 'old error\n' > "$S/last-error"
OUT="$("$REPO/bin/rigger" switch one 2>&1)"
[ -z "$(problems)" ] && [ -e "$S/last-error" ] && ok "no session: nothing is read or removed" || bad "$OUT"
rm -f "$S/last-error"

# ── 5. nothing escaped ─────────────────────────────────────────────────────
echo "5. stubs"
grep -q '^gsettings ' "$TMP/calls.log" && ok "gsettings (theme refresh) went to the stub" || bad "gsettings never called: $(cat "$TMP/calls.log")"
stray="$(grep -vE '^(hyprctl|gsettings|pkill|systemctl|systemd-run|notify-send|grim|kitty|busctl)( |$)' "$TMP/calls.log" || true)"
[ -z "$stray" ] && ok "calls.log holds only stub calls" || bad "unexpected lines: $stray"
[ "$(real_snapshot)" = "$BEFORE" ] && ok "the real ~/.config is unchanged" || bad "the real ~/.config changed"

[ "$failed" -eq 0 ] && echo "switch: all ok" || { echo "switch: FAILED"; exit 1; }
