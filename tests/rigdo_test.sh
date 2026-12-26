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
now() { date +%s.%N; }
since() { awk -v a="$1" -v b="$(now)" 'BEGIN { printf "%.1f", b - a }'; }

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

echo "9. stderr is read as it comes, not kept"
# An action that stays for hours must not fill the runtime folder with what it
# prints: it writes into a pipe, and one line is all that is kept.
action pipe "readlink /proc/self/fd/2 > '$TMP/fd2'; exit 0"
run pipe
[[ "$(cat "$TMP/fd2")" == pipe:* ]] && ok "stderr is a pipe" || bad "stderr is $(cat "$TMP/fd2")"

action stays "i=0; while [ \$i -lt 40 ]; do echo tick >&2 || exit 1; i=\$((i+1)); sleep 0.05; done; echo alive > '$TMP/stays.out'"
RIGDO_WATCH=0.3 run stays
[ "$RC" -eq 0 ] && ok "a launcher that stays: exit 0" || bad "exit $RC"
nothing_left && ok "nothing left while it runs" || bad "left: $(ls "$XDG_RUNTIME_DIR")"
for _ in $(seq 100); do [ -f "$TMP/stays.out" ] && break; sleep 0.05; done
[ -f "$TMP/stays.out" ] && ok "it goes on writing to stderr after rigdo returned" || bad "it died"
nothing_left && ok "and nothing is written any more" || bad "left: $(ls -R "$XDG_RUNTIME_DIR")"

# Pauses longer than the reader waits for: it must still be there after each.
action pauses "for i in 1 2 3 4 5; do echo tick >&2 || exit 1; sleep 0.2; done; echo alive > '$TMP/pauses.out'"
RIGDO_WATCH=0.1 run pauses
for _ in $(seq 100); do [ -f "$TMP/pauses.out" ] && break; sleep 0.05; done
[ -f "$TMP/pauses.out" ] && ok "a program that writes now and then is not cut off" || bad "it died"

# Leaving while the action writes without a pause: the reader must not put a file
# back into a folder that is being removed.
action chatter 'end=$((SECONDS + 3)); while [ $SECONDS -lt $end ]; do echo tick; done >&2'
for _ in $(seq 40); do RIGDO_WATCH=0.05 bash "$REPO/bin/rigdo" chatter 2>> "$TMP/chatter.err" & done
wait
nothing_left && [ ! -s "$TMP/chatter.err" ] && ok "a chatty action: no folder is left, 40 of 40" \
    || bad "left: $(ls "$XDG_RUNTIME_DIR" | wc -l) folders; $(head -1 "$TMP/chatter.err")"
rm -rf "${XDG_RUNTIME_DIR:?}"/rigdo.*
# rigdo has left them running, and forty busy loops would slow what is timed next.
pkill -f "$rig/actions/chatter"
for _ in $(seq 100); do pgrep -f "$rig/actions/chatter" >/dev/null || break; sleep 0.05; done

# A grandchild that holds stderr: the pipe never ends, the line is still shown.
action held "echo 'the parent failed' >&2; sleep 5 >/dev/null & echo \$! > '$TMP/held.pid'; exit 3"
start=$(now)
run held
took=$(since "$start")
kill "$(cat "$TMP/held.pid")" 2>/dev/null
grep -q 'held in alpha failed: the parent failed' "$TMP/notes.log" && ok "a grandchild holds stderr: the line is shown" || bad "notes: $(cat "$TMP/notes.log")"
awk -v t="$took" 'BEGIN { exit !(t < 2) }' && ok "without waiting for it (${took}s)" || bad "took ${took}s"

action flood 'head -c 1000000 /dev/zero | tr "\0" x | fold -w 100 >&2; echo >&2; echo "the last one" >&2; printf "  \n" >&2; exit 1'
run flood
grep -q 'flood in alpha failed: the last one$' "$TMP/notes.log" && ok "1 MB of stderr: the last line is right" || bad "notes: $(cut -c1-300 "$TMP/notes.log")"

# The reader must keep up: a slow one holds the action, which then outlives the
# watch and is taken for a launcher that stays. Measured against a reader that
# does nothing, on the same machine.
many='head -c 60000000 /dev/zero | tr "\0" x | fold -w 100'
action torrent "$many >&2; echo >&2; echo 'the last of many' >&2; exit 1"
start=$(now); eval "$many" | gawk '{ x = $0 }'; bare=$(since "$start")
start=$(now); RIGDO_WATCH=60 run torrent; took=$(since "$start")
grep -q 'torrent in alpha failed: the last of many$' "$TMP/notes.log" && ok "60 MB of stderr: the last line is right" || bad "notes: $(cut -c1-300 "$TMP/notes.log")"
awk -v t="$took" -v b="$bare" 'BEGIN { exit !(t < 3 * b + 0.7) }' && ok "and the action is not held (${took}s, ${bare}s with no reader)" || bad "held: ${took}s, ${bare}s with no reader"

# A shell that said something once and then runs for hours: its reader sleeps.
action silent 'echo once >&2; exec sleep 3'
RIGDO_WATCH=0.1 run silent
sleep 0.3
readers=0 spent=0
for p in $(pgrep -f "^gawk -v last=$XDG_RUNTIME_DIR/"); do
    readers=$((readers + 1))
    a=$(awk '{ print $14 + $15 }' "/proc/$p/stat"); sleep 1
    b=$(awk '{ print $14 + $15 }' "/proc/$p/stat"); spent=$((spent + b - a))
done
[ "$readers" -ge 1 ] && [ "$spent" -le 5 ] && ok "a quiet action: its reader sleeps" || bad "$readers readers, $spent ticks of CPU in a second"

action open_end 'printf "no newline here" >&2; exit 1'
run open_end
grep -q 'open_end in alpha failed: no newline here$' "$TMP/notes.log" && ok "a last line with no newline" || bad "notes: $(cat "$TMP/notes.log")"

action long 'printf "%0300d\n" 0 >&2; exit 1'
run long
grep -qE 'failed: 0{200}$' "$TMP/notes.log" && ok "a long line is cut at 200" || bad "notes: $(cat "$TMP/notes.log")"

# Faster than the reader starts.
action quick 'echo quick >&2; exit 1'
missed=0
for _ in $(seq 20); do run quick; grep -q 'quick in alpha failed: quick' "$TMP/notes.log" || missed=$((missed + 1)); done
[ "$missed" -eq 0 ] && ok "an action faster than the reader: 20 of 20 lines" || bad "$missed lines missed"
nothing_left && ok "nothing left in XDG_RUNTIME_DIR" || bad "left: $(ls -R "$XDG_RUNTIME_DIR")"

echo "10. no XDG_RUNTIME_DIR: nothing in /tmp"
# /tmp is everyone's: a folder the reader still writes into after rigdo has
# removed it could be made again by someone else, with a link inside.
in_tmp() { ls -d /tmp/rigdo.* 2>/dev/null | LC_ALL=C sort; }
action where "ls -d /tmp/rigdo.* > '$TMP/in-tmp' 2>/dev/null; ls -d '$XDG_STATE_HOME'/rigger/rigdo.* > '$TMP/in-state' 2>/dev/null; echo 'no runtime dir' >&2; exit 1"
before="$(in_tmp)"
saved="$XDG_RUNTIME_DIR"; unset XDG_RUNTIME_DIR
run where
grep -q 'where in alpha failed: no runtime dir' "$TMP/notes.log" && ok "the action runs and its error is shown" || bad "notes: $(cat "$TMP/notes.log")"
[ "$(cat "$TMP/in-tmp")" = "$before" ] && ok "no folder of rigdo's in /tmp" || bad "in /tmp: $(cat "$TMP/in-tmp")"
[ -s "$TMP/in-state" ] && ok "it is in rigger's state folder" || bad "no folder in the state folder"
[ -z "$(ls -d "$XDG_STATE_HOME"/rigger/rigdo.* 2>/dev/null)" ] && ok "and gone afterwards" || bad "left: $(ls "$XDG_STATE_HOME/rigger")"

# Nowhere to make it: the action runs as it is, not watched.
# (The active rig is then found through the old "active =" line.)
export XDG_STATE_HOME="$TMP/state-file"
: > "$XDG_STATE_HOME"
printf 'active = %s\n' "$TMP/active-link" >> "$XDG_CONFIG_HOME/rigger/rigs.conf"
ln -s "$rig" "$TMP/active-link"
action alone "echo ran > '$TMP/alone.out'; exit 5"
run alone
[ "$RC" -eq 5 ] && [ -f "$TMP/alone.out" ] && ok "no folder to be had: the action still runs" || bad "exit $RC: $(cat "$TMP/notes.log")"
export XDG_STATE_HOME="$HOME/.local/state" XDG_RUNTIME_DIR="$saved"

echo "11. the user's own action for a rig, on rigger's side"
own="$XDG_CONFIG_HOME/rigger/rigs/alpha/actions"; mkdir -p "$own"
mine() { printf '#!/bin/sh\n%s\n' "$2" > "$own/$1"; chmod +x "$own/$1"; }
said="$TMP/said"
mine only "echo mine > '$said'"
run only; [ "$(cat "$said")" = mine ] && ok "the rig has none: the user's runs" || bad "only: $(cat "$TMP/notes.log")"
action both "echo rig > '$said'"; mine both "echo mine > '$said'"
run both; [ "$(cat "$said")" = mine ] && ok "both have one: the user's wins" || bad "both: $(cat "$said")"
action theirs "echo rig > '$said'"
run theirs; [ "$(cat "$said")" = rig ] && ok "the rest still come from the rig" || bad "theirs: $(cat "$said")"
rm "$said"; chmod -x "$own/both"
run both
[ "$RC" -eq 1 ] && [ ! -e "$said" ] && grep -q "chmod +x ~/.config/rigger/rigs/alpha/actions/both" "$TMP/notes.log" \
    && ok "not executable: said, and the rig's is not run instead" || bad "-x: $RC $(cat "$TMP/notes.log")"
ln -sf nowhere "$own/both"
run both; [ "$RC" -eq 1 ] && [ ! -e "$said" ] && ok "a dead link: the same" || bad "dead link: $RC"
rm -r "$own"
saved_config="$XDG_CONFIG_HOME"
export XDG_CONFIG_HOME="$TMP/other config"
mkdir -p "$XDG_CONFIG_HOME/rigger/rigs/alpha/actions"; cp "$saved_config/rigger/rigs.conf" "$XDG_CONFIG_HOME/rigger/"
own="$XDG_CONFIG_HOME/rigger/rigs/alpha/actions"; mine moved "echo mine > '$said'"
run moved; [ "$(cat "$said" 2>/dev/null)" = mine ] && ok "another XDG_CONFIG_HOME, with a space" || bad "XDG: $(cat "$TMP/notes.log")"
export XDG_CONFIG_HOME="$saved_config"

[ "$failed" -eq 0 ] && echo "rigdo: all ok" || { echo "rigdo: FAILED"; exit 1; }
