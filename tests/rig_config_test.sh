#!/usr/bin/env bash
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"
unset XDG_CONFIG_HOME XDG_STATE_HOME XDG_DATA_HOME RIGGER_INSTALLING HYPRLAND_INSTANCE_SIGNATURE
C="$HOME/.config"; S="$HOME/.local/state/rigger"; CONF="$C/rigger/rigs.conf"; RIGS="$HOME/rigs"
mkdir -p "$C/rigger" "$S" "$RIGS" "$TMP/bin"
printf '#!/bin/sh\nexit 1\n' > "$TMP/bin/hyprctl"; chmod +x "$TMP/bin/hyprctl"; export PATH="$TMP/bin:$PATH"

failed=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; failed=1; }
is()  { [[ "$2" == "$3" ]] && ok "$1" || bad "$1: got '$2', want '$3'"; }
has() { [[ "$2" == *"$3"* ]] && ok "$1" || bad "$1: no '$3' in: $2"; }

source "$REPO/lib/rigs.sh"
lua_entries() {
    env RIGGER_ROOT="$REPO" lua -e '
        package.path = os.getenv("RIGGER_ROOT") .. "/lib/?.lua;" .. package.path
        local rigs, problems = require("rigs").list()
        for _, r in ipairs(rigs) do
            print(r.name .. "\t" .. r.path .. "\t" .. r.hypr .. "\t" .. r.root)
        end
        for _, p in ipairs(problems) do io.stderr:write("problem: " .. p .. "\n") end'
}
conf() { printf '%s\n' "$@" > "$CONF"; }
lua_file() { mkdir -p "$1"; echo 'hl.bind("SUPER + T", hl.dsp.exec_cmd("true"))' > "$1/hyprland.lua"; }
add() { ERR="$("$REPO/bin/rigger" rigs add "$@" 2>&1 >"$TMP/out")"; CODE=$?; OUT="$(cat "$TMP/out")"; }
both() {
    local b l
    b="$(rigs_entries 2>"$TMP/b")"; l="$(lua_entries 2>"$TMP/l")"
    [[ "$b" == "$l" ]] && ok "$1: bash and lua list the same" || bad "$1: bash [$b] lua [$l]"
    diff <(LC_ALL=C sort "$TMP/b") <(LC_ALL=C sort "$TMP/l") >/dev/null && ok "$1: and the same problems" || bad "$1: problems: bash [$(cat "$TMP/b")] lua [$(cat "$TMP/l")]"
}

serp="$RIGS/serp ent"
lua_file "$serp/compositors/hyprland"; mkdir -p "$serp/config" "$serp/compositors/niri" "$serp/lock"
lua_file "$serp/lock"
mv "$serp/lock" "$serp/shell-lock"

echo "nothing found: what there is, and nothing written"
: > "$CONF"
add "$serp"
is "its own exit code" "$CODE" 4
has "one command" "$ERR" "rigger rigs add ~/'rigs/serp ent' --config compositors/hyprland"
is "and the list is as it was" "$(cat "$CONF")" ""
deep="$RIGS/locker"; lua_file "$deep/ui/MacLock"
add "$deep"
is "a lock screen alone is not taken" "$CODE $(cat "$CONF")" "4 "
has "only offered" "$ERR" "--config ui/MacLock"
mkdir "$RIGS/empty"; add "$RIGS/empty"
is "nothing at all: the old answer" "$CODE" 1; has "with its words" "$ERR" "is not a rig"

echo "the three layouts"
lua_file "$RIGS/dots/.config/hypr"; mkdir -p "$RIGS/dots/.config/kitty"
lua_file "$RIGS/flat"; mkdir -p "$RIGS/flat/kitty"
for r in dots flat; do add "$RIGS/$r"; is "$r is added" "$CODE $OUT" "0 $r"; done
is "a .config layout hands over its neighbours" "$(rigs_links dots)" kitty
is "so does a config at the top" "$(rigs_links flat)" kitty
add "$serp" serp --config compositors/hyprland/
is "a folder of its own, with a name" "$CODE $OUT" "0 serp"
is "is one line" "$(tail -n 1 "$CONF")" "serp = $serp/./compositors/hyprland"
is "the rig is the folder" "$(rigs_path serp)" "$serp"
is "the config is where it says" "$(rigs_hypr serp)" "$serp/compositors/hyprland"
is "and no neighbour is handed over" "$(rigs_links serp; echo $?)" 0
has "what is missing is said at once" "$ERR" "doesn't say what it needs"
both "three layouts"
RIG_JSON="$("$REPO/bin/rigger" rigs list)"
has "the settings window gets it" "$RIG_JSON" "compositors/hyprland"
has "its keys are read" "$("$REPO/bin/kbm" list serp 2>&1)" "SUPER + T"

echo "a program it starts and nobody has"
echo 'hl.on("hyprland.start", function() hl.exec_cmd("no-such-shelld start") end)' >> "$RIGS/locker/ui/MacLock/hyprland.lua"
add "$RIGS/locker" --config="$RIGS/locker/ui/MacLock/hyprland.lua"
is "a full path to the file will do" "$CODE $(rigs_hypr locker)" "0 $RIGS/locker/ui/MacLock"
has "named when the rig is added" "$ERR" "starts, but not installed: no-such-shelld"

echo "a config folder called hypr"
lua_file "$RIGS/stow/a/b/src/.config/hypr"; mkdir -p "$RIGS/stow/a/b/src/.config/waybar"
add "$RIGS/stow" --config a/b/src/.config/hypr
is "hands over its neighbours" "$(rigs_links stow)" waybar

echo "again"
kept="$(cat "$CONF")"
add "$serp"; is "the same folder: already on the list" "$CODE $OUT" "0 serp"
add "$serp" --config compositors/hyprland; is "with the same config too" "$CODE $OUT" "0 serp"
add "$serp" other --config compositors/hyprland; is "under another name: no" "$CODE" 1; has "but how" "$ERR" "rigger rigs rename serp other"
add "$serp" --config shell-lock; is "with another config: no" "$CODE" 1; has "but how" "$ERR" "serp = $serp/./shell-lock"
is "nothing was written" "$(cat "$CONF")" "$kept"

add "$serp" --config nowhere; is "a config that isn't there: no" "$CODE" 1
has "and no advice to use it" "$ERR" "no hyprland.lua in"
conf "moved = $serp/./gone" "scan = $RIGS/dots"; before="$(cat "$CONF")"
add "$serp" --config compositors/hyprland
is "a line of this rig that can't be used" "$CODE $(cat "$CONF")" "1 $before"; has "is named" "$ERR" "line 1 of"; has "and what to do" "$ERR" "rigger rigs remove 'moved'"
add "$RIGS/flat" moved; is "its name isn't free either" "$CODE $(cat "$CONF")" "1 $before"
"$REPO/bin/rigger" rigs remove moved >/dev/null 2>&1; add "$serp" moved --config compositors/hyprland
is "then it can be added again" "$CODE $(rigs_hypr moved)" "0 $serp/compositors/hyprland"
mkdir -p "$RIGS/oldie/hypr"; : > "$RIGS/oldie/hypr/hyprland.conf"; lua_file "$RIGS/oldie/lock"
add "$RIGS/oldie"; is "an old config beside a lock screen" "$CODE" 4; has "says that it is old" "$ERR" "old hyprland.conf format"
printf '%s\n' "$kept" > "$CONF"

echo "links"
source "$REPO/lib/links.sh"
conf "f = $RIGS/flat"; lua_file "$RIGS/flat/desk"; mkdir -p "$C/kitty"; echo mine > "$C/kitty/kitty.conf"
links_apply f >/dev/null 2>&1
is "found by itself: kitty is the rig's" "$(readlink "$C/kitty")" "$RIGS/flat/kitty"
conf "f = $RIGS/flat/./desk"; links_apply f >/dev/null 2>&1
is "named: your kitty is back" "$(cat "$C/kitty/kitty.conf") $(ls -d "$C"/*.pre-rig 2>/dev/null)" "mine "
is "and the config is the named one" "$(rigs_hypr f)" "$RIGS/flat/desk"
has "lua hands over nothing" "$("$REPO/bin/rigger" rigs list)" '"links":[]'
rm -r "$C/hypr" "$C/kitty" "$RIGS/flat/desk"; rm -f "$S"/links*
printf '%s\n' "$kept" > "$CONF"

echo "out of the rig"
ln -s "$RIGS/dots/.config" "$serp/out"
for c in ../dots/.config/hypr out/hypr /etc "$RIGS/dots/.config/hypr" nowhere; do
    add "$RIGS/empty/../serp ent" x --config "$c"; is "--config $c" "$CODE" 1
done
is "nothing was written" "$(cat "$CONF")" "$kept"

echo "by hand"
conf "a = ~/rigs/serp ent/././compositors//hyprland/ # mine" "b = ~/rigs/flat/./." "c = ~/rigs/dots/./.config/hypr" "d = ~/rigs/stow"
both "loose spelling"
is "slashes and dots are dropped" "$(rigs_hypr a 2>/dev/null)" "$serp/compositors/hyprland"
is "the top, named: no neighbours" "$(rigs_hypr b 2>/dev/null) $(rigs_links b)" "$RIGS/flat "
is "hypr, named: neighbours" "$(rigs_links c)" kitty
conf "a = ~/rigs/dots/./gone" "b = ~/rigs/dots/./../flat" "c = ~/rigs/serp ent/./out/hypr" "d = ~/rigs/flat"
both "unusable"
is "each is a problem, none is guessed at" "$(rigs_names) $(rigs_entries 2>&1 >/dev/null | wc -l)" "d 3"
has "doctor names it" "$("$REPO/bin/rigger" doctor 2>&1)" "no hyprland.lua in $RIGS/dots/gone"
for order in "rigs = $RIGS|dots = $RIGS/dots/./gone" "dots = $RIGS/dots/./gone|rigs = $RIGS"; do
    conf "${order%%|*}" "${order#*|}"; both "over a folder of rigs"
    rigs_names | grep -qx dots && bad "a scan took the rig with a guess: $order" || ok "a scan doesn't take it with a guess"
done

echo "with a folder of rigs"
rm "$serp/out"; conf "rigs = $RIGS"
add "$RIGS/flat" --config kitty; is "another config of a rig the scan found" "$CODE" 1
lua_file "$RIGS/flat/kitty"
add "$RIGS/flat" --config kitty; is "takes a line of its own" "$CODE" 1; has "and says which" "$ERR" "add this line"
conf "rigs = $RIGS" "$(grep -o 'flat = .*' <<< "$ERR")"
is "and that line does it" "$(rigs_hypr flat) $(rigs_names | grep -c flat)" "$RIGS/flat/kitty 1"
rm -r "$RIGS/flat/kitty"; mkdir "$RIGS/flat/kitty"; conf "rigs = $RIGS"
add "$serp" --config compositors/hyprland
is "a rig the scan doesn't see can be added" "$CODE $(rigs_hypr "serp ent" 2>/dev/null)" "0 $serp/compositors/hyprland"
ERR="$("$REPO/bin/rigger" rigs remove "serp ent" 2>&1)"; is "and removed" "$? $(cat "$CONF")" "0 rigs = $RIGS"
conf "one = $serp/./compositors/hyprland  # mine"
"$REPO/bin/rigger" rigs rename one two >/dev/null 2>&1
is "a rename keeps it all" "$(cat "$CONF")" "two = $serp/./compositors/hyprland  # mine"
add "$C/hypr" name; [[ $CODE != 0 ]] && ok "your own config takes no name" || bad "own: $ERR"

conf "rigs = $RIGS" "flat = $RIGS/flat/./gone"
"$REPO/bin/rigger" rigs remove flat >/dev/null 2>"$TMP/err"; is "a line that can't be used goes, though the scan has the folder" "$? $(grep -c gone "$CONF")" "0 0"
is "and the scan has the rig again" "$(rigs_hypr flat)" "$RIGS/flat"
"$REPO/bin/rigger" rigs remove flat >/dev/null 2>"$TMP/err"; is "one that works still stays with the scan" "$?" 1

echo "0.7.4 reads the line"
if git -C "$REPO" rev-parse -q --verify v0.7.4 >/dev/null 2>&1; then
    mkdir "$TMP/old"; git -C "$REPO" archive v0.7.4 lib | tar -x -C "$TMP/old"
    conf "serp = $serp/./compositors/hyprland" "flat = $RIGS/flat"
    old="$(env RIGGER_ROOT="$TMP/old" bash -c 'source "$RIGGER_ROOT/lib/rigs.sh"; rigs_hypr serp; rigs_names' 2>&1)"
    is "the rig is there, with its config" "$(readlink -m "${old%%$'\n'*}") ${old#*$'\n'}" "$serp/compositors/hyprland serp"$'\n'flat
else
    echo "  skip  no v0.7.4 here: this did not run"
fi

exit $failed
