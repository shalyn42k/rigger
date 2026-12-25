#!/usr/bin/env bash
# A rig name with a leading dash: `rigger switch -x` reads it as an option, so no
# parser lists such a rig and `rigs add` and `rigs rename` refuse the name. Both
# registry parsers, lib/rigs.sh and lib/rigs.lua, are asked and must agree.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
failed=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; failed=1; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/home/.config" XDG_STATE_HOME="$TMP/home/.state"
mkdir -p "$XDG_CONFIG_HOME/rigger"
conf="$XDG_CONFIG_HOME/rigger/rigs.conf"
source "$REPO/lib/rigs.sh"

mkrig() { mkdir -p "$1/hypr"; : > "$1/hypr/hyprland.lua"; }

# "<name> <path>" lines on stdout, problems on stderr.
ask_sh()  { rigs_entries | awk -F'\t' '{ print $1, $2 }'; }
ask_lua() {
    RIGGER_ROOT="$REPO" lua -e '
        package.path = os.getenv("RIGGER_ROOT") .. "/lib/?.lua;" .. package.path
        local list, problems = require("rigs").list()
        for _, r in ipairs(list) do print(r.name .. " " .. r.path) end
        for _, p in ipairs(problems) do io.stderr:write("problem: " .. p .. "\n") end
    '
}
# <label> <rigs listed> <number of problems>
both() {
    local side got said
    for side in sh lua; do
        got="$(ask_$side 2>"$TMP/err")"
        said="$(grep -c '^problem: ' "$TMP/err")"
        [[ "$got" == "$2" ]] && ok "$1: $side lists what it should" || bad "$1: $side lists: $got"
        [[ "$said" == "$3" ]] && ok "$1: $side: $3 problem(s)" || bad "$1: $side: $(cat "$TMP/err")"
        cp "$TMP/err" "$TMP/err.$side"
    done
    cmp -s "$TMP/err.sh" "$TMP/err.lua" && ok "$1: the same words" || bad "$1: $(diff "$TMP/err.sh" "$TMP/err.lua")"
}

mkrig "$TMP/rigs/-x"; mkrig "$TMP/rigs/good"; mkdir -p "$TMP/rigs/-empty"
printf 'rigs = %s/rigs\n' "$TMP" > "$conf"
both "a scanned folder" "good $TMP/rigs/good" 1
grep -q '"-x".*can.t start with "-"' "$TMP/err" && ok "the problem names it" || bad "problem: $(cat "$TMP/err")"

mkrig "$TMP/solo"
printf -- '-y = %s/solo\n' "$TMP" > "$conf"
both "a line" "" 1

printf -- 'rigs = %s/rigs\nx = %s/rigs/-x\n' "$TMP" "$TMP" > "$conf"
both "another name, on a later line" "good $TMP/rigs/good"$'\n'"x $TMP/rigs/-x" 0
printf -- 'x = %s/rigs/-x\n-y = %s/rigs/-x\n' "$TMP" "$TMP" > "$conf"
both "another name, on an earlier line" "x $TMP/rigs/-x" 0

printf -- '-y = %s/nowhere\n' "$TMP" > "$conf"
both "not a rig at all" "" 0

printf 'good = %s/rigs/good\n' "$TMP" > "$conf"
out="$("$REPO/bin/rigger" rigs add "$TMP/rigs/-x" 2>&1)" && bad "rigs add took -x: $out" || ok "rigs add refuses -x"
[[ "$out" == *'start with "-"'* ]] && ok "and says why" || bad "add: $out"
out="$("$REPO/bin/rigger" rigs rename good -z 2>&1)" && bad "rename took -z" || ok "rigs rename refuses -z"
[[ "$(cat "$conf")" == "good = $TMP/rigs/good" ]] && ok "rigs.conf is as it was" || bad "conf: $(cat "$conf")"

exit "$failed"
