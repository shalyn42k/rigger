#!/usr/bin/env bash
# rigdo reports an action that fails fast, leaves a slow one running, and shows
# whatever the action printed as plain text. Sandboxed: a fake notify-send that
# records its arguments, a fake rig whose actions are tiny scripts.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
failed=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; failed=1; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"
export XDG_CONFIG_HOME="$HOME/.config"
export XDG_STATE_HOME="$HOME/.local/state"
export XDG_RUNTIME_DIR="$TMP/runtime"
mkdir -p "$XDG_CONFIG_HOME/rigger" "$XDG_STATE_HOME/rigger" "$XDG_RUNTIME_DIR" "$TMP/fakebin"

# notify-send writes one line per call: its arguments separated by " | ".
cat > "$TMP/fakebin/notify-send" <<EOS
#!/bin/sh
printf '%s\n' "\$*" >> "$TMP/notes.log"
EOS
chmod +x "$TMP/fakebin/notify-send"
export PATH="$TMP/fakebin:$PATH"

rig="$TMP/rigs/alpha"
mkdir -p "$rig/hypr" "$rig/actions"
: > "$rig/hypr/hyprland.lua"
printf 'alpha = %s\n' "$rig" > "$XDG_CONFIG_HOME/rigger/rigs.conf"
printf 'alpha\n' > "$XDG_STATE_HOME/rigger/active"

action() { printf '#!/bin/sh\n%s\n' "$2" > "$rig/actions/$1"; chmod +x "$rig/actions/$1"; }
run() { RC=0; : > "$TMP/notes.log"; "$REPO/bin/rigdo" "$@" 2>&1; RC=$?; }
nothing_left() { [ -z "$(ls -A "$XDG_RUNTIME_DIR")" ]; }

echo "1. success"
action fine 'exit 0'
run fine
[ "$RC" -eq 0 ] && ok "exit 0" || bad "exit $RC"
[ ! -s "$TMP/notes.log" ] && ok "no notification" || bad "notified: $(cat "$TMP/notes.log")"
nothing_left && ok "no temp file left" || bad "left: $(ls "$XDG_RUNTIME_DIR")"

echo "2. fails with a message"
action broken 'echo "first" >&2; echo "No running instances" >&2; echo >&2; exit 255'
run broken
[ "$RC" -eq 255 ] && ok "exits with the action's code" || bad "exit $RC"
[ "$(wc -l < "$TMP/notes.log")" -eq 1 ] && ok "one notification" || bad "notes: $(cat "$TMP/notes.log")"
grep -q 'rigger' "$TMP/notes.log" && grep -q 'broken in alpha failed: No running instances' "$TMP/notes.log" \
    && ok "it names the action, the rig and the last line" || bad "notes: $(cat "$TMP/notes.log")"
nothing_left && ok "no temp file left" || bad "left: $(ls "$XDG_RUNTIME_DIR")"

echo "3. fails with nothing to say"
action mute 'exit 4'
run mute
grep -q 'mute in alpha failed: exit 4' "$TMP/notes.log" && ok "says exit 4" || bad "notes: $(cat "$TMP/notes.log")"

echo "4. a program is missing"
action nope 'echo "qs: not found" >&2; exit 127'
run nope
grep -q 'a program it needs is missing' "$TMP/notes.log" && grep -q 'qs: not found' "$TMP/notes.log" \
    && ok "exit 127 says a program is missing" || bad "notes: $(cat "$TMP/notes.log")"
[ "$RC" -eq 127 ] && ok "exits 127" || bad "exit $RC"

echo "5. a slow action is left running"
action slow "sleep 3; echo done > '$TMP/slow.out'"
start=$(date +%s.%N)
RIGDO_WATCH=1 run slow
took=$(awk -v a="$start" -v b="$(date +%s.%N)" 'BEGIN { printf "%.1f", b - a }')
[ "$RC" -eq 0 ] && ok "exit 0" || bad "exit $RC"
awk -v t="$took" 'BEGIN { exit !(t < 2) }' && ok "returned in ${took}s" || bad "took ${took}s"
[ ! -s "$TMP/notes.log" ] && ok "no notification" || bad "notified: $(cat "$TMP/notes.log")"
nothing_left && ok "no temp file left" || bad "left: $(ls "$XDG_RUNTIME_DIR")"
for _ in $(seq 100); do [ -f "$TMP/slow.out" ] && break; sleep 0.05; done
[ -f "$TMP/slow.out" ] && ok "the action finished after rigdo returned" || bad "the action was killed"

echo "6. a message from a rig is text, not code"
action evil "echo \"it's \\\"q\\\" \\\$(touch '$TMP/pwned') \\\`touch '$TMP/pwned'\\\`\" >&2; exit 1"
run evil
[ ! -e "$TMP/pwned" ] && ok "nothing was run" || bad "pwned was created"
grep -qF '$(touch' "$TMP/notes.log" && grep -qF '`touch' "$TMP/notes.log" && ok "shown as written" || bad "notes: $(cat "$TMP/notes.log")"

action markup "echo 'a <b>bold</b> & co' >&2; exit 1"
run markup
grep -qF 'a &lt;b&gt;bold&lt;/b&gt; &amp; co' "$TMP/notes.log" && ok "markup in the line is escaped" || bad "markup: $(cat "$TMP/notes.log")"

echo "7. stdin and arguments reach the action"
action echoer 'read -r l; echo "$l $1" > "'"$TMP"'/echo.out"'
printf 'hello\n' | "$REPO/bin/rigdo" echoer world
sleep 0.2
[ "$(cat "$TMP/echo.out" 2>/dev/null)" = "hello world" ] && ok "stdin and args pass through" || bad "got: $(cat "$TMP/echo.out" 2>/dev/null)"

echo "8. a missing action keeps its hint"
run absent
[ "$RC" -eq 0 ] && grep -q 'has no "absent" action' "$TMP/notes.log" && ok "hint unchanged" || bad "rc=$RC notes: $(cat "$TMP/notes.log")"

[ "$failed" -eq 0 ] && echo "rigdo: all ok" || { echo "rigdo: FAILED"; exit 1; }
