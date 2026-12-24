#!/usr/bin/env bash
# A comment at the end of a rigs.conf line. A "#" at the start of a line, or one
# after a space or tab, starts a comment; a "#" inside a word stays. Both parsers
# (lib/rigs.sh and lib/rigs.lua) and the registry editor (lib/rigreg.lua) must
# read the file the same way.
#
# Sandboxed HOME/XDG_*, exported from inside this script.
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
mkdir -p "$XDG_CONFIG_HOME/rigger" "$XDG_STATE_HOME/rigger"
CONF="$XDG_CONFIG_HOME/rigger/rigs.conf"

source "$REPO/lib/rigs.sh"
lua_entries() {
    env RIGGER_ROOT="$REPO" lua -e '
        package.path = os.getenv("RIGGER_ROOT") .. "/lib/?.lua;" .. package.path
        for _, r in ipairs(require("rigs").list()) do
            print(r.name .. "\t" .. r.path .. "\t" .. r.hypr .. "\t" .. r.root)
        end'
}
lua_directive() {
    env RIGGER_ROOT="$REPO" KEY="$1" lua -e '
        package.path = os.getenv("RIGGER_ROOT") .. "/lib/?.lua;" .. package.path
        print(require("rigs").directive(os.getenv("KEY")))'
}

mkrig() { mkdir -p "$1/hypr"; : > "$1/hypr/hyprland.lua"; }
mkrig "$TMP/rigs/one"
mkrig "$TMP/rigs/two"
mkrig "$TMP/work"
mkrig "$TMP/dots#2"

printf '%s\n' \
    "# a comment line" \
    "rigs = $TMP/rigs   # a folder" \
    "Work = $TMP/work	# tab before the comment" \
    "Hash = $TMP/dots#2" \
    "dotfiles = $TMP/df   # note" \
    "active = $TMP/act#1 # real hash inside" > "$CONF"

sh_out="$(rigs_entries 2>&1)"
lua_out="$(lua_entries 2>&1)"

for n in one two Work Hash; do
    grep -q "^$n	" <<<"$sh_out" && ok "bash lists $n" || bad "bash misses $n: $sh_out"
    grep -q "^$n	" <<<"$lua_out" && ok "lua lists $n" || bad "lua misses $n: $lua_out"
done
[[ "$(rigs_path Work)" == "$TMP/work" ]] && ok "bash: tab-separated comment dropped" || bad "bash Work path: $(rigs_path Work)"
[[ "$(rigs_path Hash)" == "$TMP/dots#2" ]] && ok "bash: a # inside a word stays" || bad "bash Hash path: $(rigs_path Hash)"
grep -q "^Hash	$TMP/dots#2	" <<<"$lua_out" && ok "lua: a # inside a word stays" || bad "lua Hash: $lua_out"
[[ "$sh_out" == "$lua_out" ]] && ok "bash and lua return identical entries" || bad "differ: bash [$sh_out] lua [$lua_out]"

[[ "$(rigs_directive dotfiles)" == "$TMP/df" ]] && ok "bash: dotfiles directive without its comment" || bad "bash dotfiles: $(rigs_directive dotfiles)"
[[ "$(lua_directive dotfiles)" == "$TMP/df" ]] && ok "lua: dotfiles directive without its comment" || bad "lua dotfiles: $(lua_directive dotfiles)"
[[ "$(rigs_directive active)" == "$TMP/act#1" ]] && ok "bash: directive keeps a # inside a word" || bad "bash active: $(rigs_directive active)"
[[ "$(lua_directive active)" == "$TMP/act#1" ]] && ok "lua: directive keeps a # inside a word" || bad "lua active: $(lua_directive active)"

# ── the editor: a rename keeps the comment and every other line ─────────────
before_other="$(grep -v '^Work' "$CONF")"
"$REPO/bin/rigger" rigs rename Work Job >/dev/null 2>&1
grep -q "^Job = $TMP/work[[:space:]]*# tab before the comment$" "$CONF" \
    && ok "rename keeps the end-of-line comment after the new line" || bad "rename: $(cat "$CONF")"
[[ "$(grep -v '^Job' "$CONF")" == "$before_other" ]] \
    && ok "rename leaves the other lines as written" || bad "other lines changed: $(cat "$CONF")"
"$REPO/bin/rigger" rigs rename Hash Hash2 >/dev/null 2>&1
grep -q "^Hash2 = $TMP/dots#2$" "$CONF" && ok "rename of a path with # keeps the path whole" || bad "Hash rename: $(cat "$CONF")"
r() { env RIGGER_ROOT="$REPO" N="$1" lua -e '
    package.path = os.getenv("RIGGER_ROOT") .. "/lib/?.lua;" .. package.path
    print(require("rigreg").is_explicit(os.getenv("N")))'; }
[[ "$(r Job)" == true ]] && ok "is_explicit sees a name on a line with a comment" || bad "is_explicit Job: $(r Job)"
[[ "$(r one)" == false ]] && ok "is_explicit: a scanned rig is not explicit" || bad "is_explicit one: $(r one)"

exit $failed
