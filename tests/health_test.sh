#!/usr/bin/env bash
# rigger check, and the needs rigger doctor reports: what a rig declares in its
# `requires` and `check` files, against a machine we control.
#
# fc-list and ldd are fakes on PATH, so the test depends on neither fontconfig
# nor on which libraries this machine has. Everything runs in a sandbox HOME.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
failed=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; failed=1; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

REAL_HOME="$HOME"
export HOME="$TMP/home"
export XDG_CONFIG_HOME="$HOME/.config"
export XDG_STATE_HOME="$HOME/.local/state"
mkdir -p "$XDG_CONFIG_HOME/rigger" "$XDG_STATE_HOME/rigger" "$TMP/fakebin"

# A fake fc-list: the families in $TMP/fonts, one line each, the way
# `fc-list : family` prints them (alternative names after a comma).
cat > "$TMP/fakebin/fc-list" <<FAKE
#!/usr/bin/env bash
cat "$TMP/fonts"
FAKE
# A fake ldd: a library file containing "NEEDS:<lib>" lines is missing those.
cat > "$TMP/fakebin/ldd" <<'FAKE'
#!/usr/bin/env bash
echo "	linux-vdso.so.1 (0x0)"
sed -n 's/^NEEDS:\(.*\)$/	\1 => not found/p' "$1"
FAKE
printf '#!/bin/sh\nexit 0\n' > "$TMP/fakebin/havebin"
chmod +x "$TMP/fakebin/"*
export PATH="$TMP/fakebin:$PATH"
printf 'Material Symbols Rounded\nNoto Sans,Noto Sans Regular\n' > "$TMP/fonts"

# The check script's own timeout, shortened so the test doesn't sleep for 5 s.
export RIGGER_CHECK_TIMEOUT=1

conf() { printf '%s\n' "$@" > "$XDG_CONFIG_HOME/rigger/rigs.conf"; }
mkrig() {  # <name>
    mkdir -p "$TMP/rigs/$1/hypr" "$TMP/rigs/$1/actions"
    : > "$TMP/rigs/$1/hypr/hyprland.lua"
}
req()   { printf '%s\n' "${@:2}" > "$TMP/rigs/$1/requires"; }   # <rig> <lines...>
mkcheck() {  # <rig> <script body>
    printf '#!/usr/bin/env bash\n%s\n' "$2" > "$TMP/rigs/$1/check"
    chmod +x "$TMP/rigs/$1/check"
}
chk()  { "$REPO/bin/rigger" check "$@" 2>&1; }
code() { "$REPO/bin/rigger" check "$@" >/dev/null 2>&1; echo $?; }

mkdir -p "$TMP/libs/a/b/c/d" "$TMP/libs/ok"
printf 'NEEDS:libsndio.so.7\n' > "$TMP/libs/a/plugin.so"
printf 'NEEDS:libdeep.so.1\n' > "$TMP/libs/a/b/c/d/deep.so"   # four levels down
printf 'fine\n' > "$TMP/libs/ok/good.so"

mkrig rig
conf "rigs = $TMP/rigs"

# ── each kind missing: named, with its effect and fix, exit 1 ───────────────
req rig \
    'bin  nosuchtool        | sudo pacman -S nosuchtool | colours stay put' \
    'font Missing Font      | sudo pacman -S ttf-missing | icons show as boxes' \
    'file /no/such/file     | install the thing | no password prompts' \
    "libs $TMP/libs         | rebuild the plugin | the shell does not start"
out="$(chk rig)"
[[ "$out" == "rig: 4 missing"$'\n'* ]] \
    && ok "the summary counts four" || bad "summary: $out"
for want in 'command "nosuchtool" is not on PATH' 'colours stay put' 'fix: sudo pacman -S nosuchtool' \
            'font "Missing Font" is not installed' 'icons show as boxes' \
            'file /no/such/file does not exist' 'no password prompts' \
            "libs $TMP/libs: plugin.so needs libsndio.so.7" 'the shell does not start' 'fix: rebuild the plugin'; do
    [[ "$out" == *"$want"* ]] && ok "check says: $want" || bad "check misses \"$want\": $out"
done
[[ "$out" != *libdeep* ]] && ok "libs: a library four levels down is not looked at" || bad "libs went too deep"
[[ "$(code rig)" == 1 ]] && ok "warnings only: exit 1" || bad "warning exit: $(code rig)"

# ── the same with ! → exit 2, and the summary says what blocks ──────────────
req rig \
    '!bin nosuchtool | how | effect' \
    'font Missing Font'
out="$(chk rig)"
[[ "$out" == "rig: 2 missing, 1 of them blocks the switch"$'\n'* ]] \
    && ok "summary names how many block" || bad "fatal summary: $out"
[[ "$out" == *$'\n  ! command "nosuchtool"'* && "$out" == *$'\n    font "Missing Font"'* ]] \
    && ok "a fatal need is marked with !" || bad "marks: $out"
[[ "$(code rig)" == 2 ]] && ok "a fatal need: exit 2" || bad "fatal exit: $(code rig)"
for k in 'file /no/such/file' "libs $TMP/libs" 'font Missing Font'; do
    req rig "!$k"
    [[ "$(code rig)" == 2 ]] && ok "!${k%% *} missing: exit 2" || bad "!$k exit: $(code rig)"
done

# ── healthy, and nothing declared ───────────────────────────────────────────
req rig \
    'bin havebin' \
    'font material symbols rounded' \
    'font Noto Sans Regular' \
    "file $TMP/fonts" \
    'file ~/marker' \
    "libs $TMP/libs/ok"
: > "$HOME/marker"
[[ "$(chk rig)" == "rig: everything it asks for is here" && "$(code rig)" == 0 ]] \
    && ok "a healthy rig is clean (family match is case-insensitive, alt names count, ~/ expands)" \
    || bad "healthy: $(chk rig)"
rm -f "$TMP/rigs/rig/requires"
[[ "$(chk rig)" == "rig doesn't say what it needs, so rigger can't tell whether anything is missing"* && "$(code rig)" == 0 ]] \
    && ok "no requires, no check: declares nothing, exit 0" || bad "nothing: $(chk rig)"
req rig '# only a comment' ''
[[ "$(chk rig)" == "rig: everything it asks for is here" ]] \
    && ok "comments and blank lines are ignored" || bad "comments: $(chk rig)"

# ── a font is an exact family, not a substring ──────────────────────────────
req rig 'font Material Symbols'
[[ "$(code rig)" == 1 ]] && ok "a font name that is only part of a family is missing" || bad "font substring"

# ── malformed and unknown lines: warnings with the line number ──────────────
req rig \
    '# comment' \
    'bin havebin' \
    '' \
    'pkg something' \
    '!bin' \
    'bin a | b | c | d' \
    'file relative/path' \
    '!file /no/such/file'
out="$(chk rig)"
for want in 'requires:4: unknown kind "pkg"' 'requires:5: expected' 'requires:6: expected' \
            'requires:7: file "relative/path" must start with'; do
    [[ "$out" == *"$want"* ]] && ok "malformed: $want" || bad "malformed misses \"$want\": $out"
done
[[ "$(code rig)" == 2 ]] && ok "only the well-formed ! line blocks" || bad "malformed exit: $(code rig)"
req rig '!pkg something' '!bin'
[[ "$(code rig)" == 1 ]] && ok "a malformed ! line is a warning, never fatal" || bad "malformed ! exit: $(code rig)"

# ── bin with a / or a space is refused, not run ─────────────────────────────
req rig 'bin /bin/sh' 'bin two words' '!bin ../x'
out="$(chk rig)"
[[ "$out" == *'requires:1: bin "/bin/sh" must be a plain command name'* \
   && "$out" == *'requires:2: bin "two words"'* && "$out" == *'requires:3: bin "../x"'* ]] \
    && ok "bin values with / or whitespace are refused" || bad "bin refusal: $out"
[[ "$(code rig)" == 1 ]] && ok "a refused bin line is a warning even with !" || bad "bin refusal exit: $(code rig)"

# ── the rig's check script ──────────────────────────────────────────────────
rm -f "$TMP/rigs/rig/requires"
mkcheck rig 'echo "chatter"; echo "need plugin is stale | rebuild it | no wallpaper"; echo "!need qml is out of date | copy it"'
out="$(chk rig)"
[[ "$out" == *"plugin is stale"*"no wallpaper"*"fix: rebuild it"* && "$out" == *"qml is out of date"* \
   && "$out" != *chatter* ]] && ok "check: need and !need lines are read, others ignored" || bad "check output: $out"
[[ "$(code rig)" == 2 ]] && ok "a !need is fatal: exit 2" || bad "check fatal exit: $(code rig)"

mkcheck rig 'echo "need only a warning"; exit 3'
[[ "$(chk rig)" == *"only a warning"* && "$(chk rig)" != *"check failed"* && "$(code rig)" == 1 ]] \
    && ok "check: a need line wins over a non-zero exit" || bad "need + exit 3: $(chk rig)"

mkcheck rig 'exit 3'
[[ "$(chk rig)" == *"check failed (exit 3)"* && "$(code rig)" == 1 ]] \
    && ok "check: silent exit 3 is a warning, \"check failed (exit 3)\"" || bad "exit 3: $(chk rig)"

mkcheck rig 'exit 0'
[[ "$(chk rig)" == "rig: everything it asks for is here" ]] \
    && ok "check: a quiet success is clean" || bad "quiet check: $(chk rig)"

mkcheck rig 'sleep 10; echo "need never seen"'
start=$SECONDS
out="$(chk rig)"; elapsed=$((SECONDS - start))
[[ "$out" == *"did not finish in 1 s"* && "$(code rig)" == 1 ]] \
    && ok "check: one that sleeps past the timeout is a warning" || bad "timeout: $out"
(( elapsed < 6 )) && ok "check: the timeout does not wait for the sleep (${elapsed}s)" || bad "timeout took ${elapsed}s"

mkcheck rig 'trap "" TERM; for i in 1 2 3 4 5 6 7 8 9; do sleep 1; done'
start=$SECONDS
out="$(chk rig)"; elapsed=$((SECONDS - start))
[[ "$out" == *"did not finish in 1 s"* ]] && (( elapsed < 6 )) \
    && ok "check: one deaf to SIGTERM is killed and reported the same (${elapsed}s)" || bad "deaf (${elapsed}s): $out"

mkcheck rig 'printf "%s|%s\n" "$1" "$(cat 2>&1 | wc -c)" > "'"$TMP"'/seen"; exit 0'
chk rig >/dev/null
[[ "$(cat "$TMP/seen")" == "$TMP/rigs/rig|0" ]] \
    && ok "check: gets the rig path as \$1 and a closed stdin" || bad "check args: $(cat "$TMP/seen")"

chmod -x "$TMP/rigs/rig/check"
[[ "$(chk rig)" == *"check is not executable"* ]] \
    && ok "check: a file that is not executable is a warning" || bad "non-exec check: $(chk rig)"
rm -f "$TMP/rigs/rig/check"

# A rig's text is data. A need that looks like shell must be printed, not run.
req rig 'font $(touch '"$TMP"'/pwned) | `touch '"$TMP"'/pwned2` | ; touch '"$TMP"'/pwned3'
chk rig >/dev/null
[[ ! -e "$TMP/pwned" && ! -e "$TMP/pwned2" && ! -e "$TMP/pwned3" ]] \
    && ok "text from a rig is never run" || bad "a rig's text was executed"

# ── rigger's side wins over the rig's ───────────────────────────────────────
req rig 'bin nosuchtool'
mkdir -p "$XDG_CONFIG_HOME/rigger/rigs/rig"
printf 'bin havebin\n' > "$XDG_CONFIG_HOME/rigger/rigs/rig/requires"
[[ "$(chk rig)" == "rig: everything it asks for is here" ]] \
    && ok "requires on rigger's side wins over the rig's" || bad "side: $(chk rig)"
rm -rf "$XDG_CONFIG_HOME/rigger/rigs"

# ── --json ──────────────────────────────────────────────────────────────────
req rig '!font Missing Font | sudo pacman -S ttf-x | icons show as boxes' 'bin nosuchtool'
out="$(chk rig --json)"
[[ "$out" == '[{'*'}]' && "$out" == *'"kind":"font"'*'"value":"Missing Font"'* \
   && "$out" == *'"how":"sudo pacman -S ttf-x"'* && "$out" == *'"effect":"icons show as boxes"'* \
   && "$out" == *'"fatal":true'* && "$out" == *'"fatal":false'* && "$out" == *'"detail":'* ]] \
    && ok "--json lists kind, value, how, effect, fatal, detail" || bad "json: $out"
[[ "$(code --json rig)" == 2 ]] && ok "--json keeps the exit code, flag in either place" || bad "json exit: $(code --json rig)"
req rig 'bin havebin'
[[ "$(chk rig --json)" == "[]" ]] && ok "--json on a healthy rig is []" || bad "json clean: $(chk rig --json)"

# ── an unknown rig ──────────────────────────────────────────────────────────
out="$(chk nosuchrig)"
[[ "$out" == 'rigger: no rig named "nosuchrig"'* && "$(code nosuchrig)" == 1 ]] \
    && ok "an unknown rig is an error, like the other commands" || bad "unknown rig: $out"

# ── doctor shows the needs, in text and in json ─────────────────────────────
# ~/.config/hypr made rigger's own first: left alone it reads as "theirs" and
# forces exit 1 by itself, which would hide what these assertions are about.
mkdir -p "$XDG_CONFIG_HOME/hypr"
ln -sfn "$REPO/.config/hypr-shared/entry.lua" "$XDG_CONFIG_HOME/hypr/hyprland.lua"
dr()  { "$REPO/bin/rigger" doctor 2>&1; }
drj() { "$REPO/bin/rigger" doctor --json 2>&1; }
dcode()  { "$REPO/bin/rigger" doctor >/dev/null 2>&1; echo $?; }
dcodej() { "$REPO/bin/rigger" doctor --json >/dev/null 2>&1; echo $?; }

req rig 'bin havebin'
[[ "$(dr)" != *needs* && "$(drj)" == *'"needs":[]'* && "$(dcode)" == 0 ]] \
    && ok "doctor: a healthy rig has no needs and exits 0" || bad "doctor clean: $(dr) / $(drj) / $(dcode)"

req rig 'font Missing Font | sudo pacman -S ttf-x | icons show as boxes'
[[ "$(dr)" == *'needs: font "Missing Font" is not installed — icons show as boxes (fix: sudo pacman -S ttf-x)'* ]] \
    && ok "doctor text: a warning-level need" || bad "doctor text: $(dr)"
[[ "$(drj)" == *'"needs":[{'*'"fatal":false'*'"kind":"font"'*'"value":"Missing Font"'* ]] \
    && ok "doctor json: the same need, with its parts" || bad "doctor json: $(drj)"
[[ "$(dcode)" == 0 && "$(dcodej)" == 0 ]] \
    && ok "doctor: a non-fatal need leaves the exit at 0" || bad "doctor warn exit: $(dcode)/$(dcodej)"

req rig '!bin nosuchtool | get it'
[[ "$(dr)" == *'needs (blocks a switch): command "nosuchtool" is not on PATH'* ]] \
    && ok "doctor text: a fatal need says it blocks" || bad "doctor fatal text: $(dr)"
[[ "$(drj)" == *'"fatal":true'* ]] && ok "doctor json: fatal is true" || bad "doctor fatal json: $(drj)"
[[ "$(dcode)" == 1 && "$(dcodej)" == 1 ]] \
    && ok "doctor: a fatal need exits 1, text and json alike" || bad "doctor fatal exit: $(dcode)/$(dcodej)"
rm -rf "$XDG_CONFIG_HOME/hypr"

# ── a long font list, like a real machine's ─────────────────────────────────
# The match comes first and thousands of lines follow: a reader that stops at
# the first match must not turn an installed font into a missing one under
# bin/rigger's pipefail (it did, with the real fc-list).
{ echo "Rubik,Rubik Light"; for i in $(seq 1 20000); do echo "Filler Font $i,Filler $i"; done; } > "$TMP/fonts"
req rig 'font Rubik | get it'
[[ "$(chk rig)" == *"everything it asks for is here"* ]] \
    && ok "font: found at the top of a long list" || bad "font in a long list: $(chk rig)"
printf 'Material Symbols Rounded\nNoto Sans,Noto Sans Regular\n' > "$TMP/fonts"

# ── programs a rig starts and this machine doesn't have ────────────────────
mkrig starts
mkdir -p "$TMP/rigs/starts/hypr/scripts" "$TMP/rigs/starts/waybar"
: > "$TMP/rigs/starts/hypr/scripts/there.sh"; : > "$TMP/rigs/starts/waybar/launch.sh"
{
    echo 'hl.on("hyprland.start", function()'
    for c in 'havebin --daemon' 'VAR=x gone1' 'env A=1 B=$HOME gone2' 'exec gone3 --flag' \
             'sleep 2 && gone4' 'sleep 1 && exec uwsm app -- gone5' 'gone1 again' 'gone6; havebin' \
             '~/.config/hypr/scripts/there.sh' '~/.config/hypr/scripts/gone.sh' \
             '~/.config/waybar/launch.sh -x' '~/.config/waybar/gone.sh' \
             '~/.config/theirs/run.sh' '~/.config/theirs/gone.sh' \
             'cd /tmp && gone-after-cd' 'if true; then gone-in-if; fi' '[ -f x ] && gone-after-test' \
             '"gone quoted"' '$HOME/bin/gone' '$(which gone)' '`which gone`' '(gone-sub)' \
             'X="a b" gone-after-quoted' 'X=$(date +%s) gone-after-sub' 'env -u X gone-after-option'; do
        printf '    hl.exec_cmd([==[%s]==])\n' "$c"
    done
    echo 'end)'
} > "$TMP/rigs/starts/hypr/hyprland.lua"
mkdir -p "$XDG_CONFIG_HOME/theirs"; : > "$XDG_CONFIG_HOME/theirs/run.sh"
want="starts, but not installed: gone1, gone2, gone3, gone4, gone5, gone6, ~/.config/hypr/scripts/gone.sh, ~/.config/waybar/gone.sh, ~/.config/theirs/gone.sh"
out="$(chk starts)"
[[ "$(printf '%s\n' "$out" | grep '^starts, but')" == "$want" ]] && ok "check names them, once each" || bad "check: $out"
[[ "$(code starts)" == 0 ]] && ok "and the exit code stays 0" || bad "exit $(code starts)"
[[ "$(chk starts --json)" == "[]" ]] && ok "--json is as it was" || bad "json: $(chk starts --json)"
out="$("$REPO/bin/rigger" doctor 2>&1)"
[[ "$out" == *"   $want"$'\n'* ]] && ok "doctor says the same" || bad "doctor: $out"
[[ "$("$REPO/bin/rigger" doctor --json 2>&1)" != *"not installed: gone"* ]] && ok "doctor --json is as it was" || bad "doctor json changed"
# What the config prints while it loads is not a program it starts.
printf 'print("noise")\nio.write("more noise")\nhl.exec_cmd("havebin")\n' > "$TMP/rigs/starts/hypr/hyprland.lua"
out="$(chk starts)"
[[ "$out" != *"not installed"* ]] && ok "all there: no line, whatever the config prints" || bad "check: $out"
# A child the config leaves behind must not hold the reading open. Its pid is
# noted so that it can be ended here.
printf 'os.execute([==[sleep 30 & echo $! > "%s"]==])\nhl.exec_cmd("gone-behind")\n' "$TMP/child" \
    > "$TMP/rigs/starts/hypr/hyprland.lua"
started="$(date +%s)"; out="$(chk starts)"; took=$(( $(date +%s) - started ))
kill "$(cat "$TMP/child")" 2>/dev/null
[[ $took -lt 5 && "$out" == *"starts, but not installed: gone-behind"* ]] \
    && ok "a child left by the config does not hold check" || bad "after ${took}s: $out"
# A start handler changes nothing here, also through a function kept earlier.
echo keep > "$TMP/kept"
cat > "$TMP/rigs/starts/hypr/hyprland.lua" <<LUA
local open, remove, execute = io.open, os.remove, os.execute
hl.on("hyprland.start", function()
    local f = io.open("$TMP/written", "w"); f:write("x"):write("y"); f:flush(); f:close()
    open("$TMP/written", "a"):close(); io.open("$TMP/kept", "r+"):write("gone")
    execute("touch '$TMP/written'"); io.output("$TMP/written")
    os.remove("$TMP/kept"); remove("$TMP/kept"); os.rename("$TMP/kept", "$TMP/written")
    hl.exec_cmd("gone-" .. io.open("$TMP/kept"):read("l"))
    os.exit(0)
end)
hl.on("hyprland.start", function() hl.exec_cmd("gone-next") end)
hl.on("hyprland.start", function() local s = string.rep("x", 5 * (1 << 29)); hl.exec_cmd("gone-big") end)
LUA
out="$(chk starts)"
[[ "$(cat "$TMP/kept" 2>&1)" == keep && ! -e "$TMP/written" ]] && ok "a start handler writes, removes and renames nothing" || bad "written: $(ls "$TMP")"
[[ "$out" == *"not installed: gone-keep, gone-next" ]] && ok "it still reads files, os.exit ends only itself, memory is bounded" || bad "check: $out"
printf 'hl.on("hyprland.start", function() while true do end end)\n' > "$TMP/rigs/starts/hypr/hyprland.lua"
started="$(date +%s)"; out="$(RIGGER_STARTS_TIMEOUT=1 chk starts)"; rc=$?; took=$(( $(date +%s) - started ))
[[ $rc == 0 && $took -lt 5 && "$out" == *"what it starts could not be read"* ]] && ok "a handler that never ends: said, not silence" || bad "exit $rc after ${took}s: $out"
printf 'this is not lua(\n' > "$TMP/rigs/starts/hypr/hyprland.lua"
out="$(chk starts)"; rc=$?
[[ $rc == 0 && "$out" != *"not installed"* ]] && ok "a config that does not load: check still answers" || bad "exit $rc: $out"

# ── nothing escaped the sandbox ─────────────────────────────────────────────
[[ ! -e "$REAL_HOME/.config/rigger/requires" && ! -e "$TMP/pwned" ]] \
    && ok "nothing was written outside the sandbox" || bad "the test wrote outside its sandbox"

exit $failed
