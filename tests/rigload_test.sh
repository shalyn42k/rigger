#!/usr/bin/env bash
# Reading rigs the way people actually ship them, found by running rigger over
# public lua dotfiles: a config at the top of its repository, and an entry point
# that reaches its own files through ~/.config/hypr instead of a relative require.
#
# Everything runs against a sandboxed HOME/XDG_CONFIG_HOME/XDG_STATE_HOME,
# exported from INSIDE this script.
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
lua_field() {
    env RIGGER_ROOT="$REPO" RIG="$1" FIELD="$2" lua -e '
        package.path = os.getenv("RIGGER_ROOT") .. "/lib/?.lua;" .. package.path
        print(require("rigs").find(os.getenv("RIG"))[os.getenv("FIELD")])'
}

# ── a config at the top of its repository ──────────────────────────────────
# <repo>/hyprland.lua with the app configs next to it: the folder IS the hypr
# directory, and its subfolders are what the rig hands over.
mkdir -p "$TMP/rigs/flat/wofi" "$TMP/rigs/flat/Screenshots" "$TMP/rigs/other/hypr"
: > "$TMP/rigs/flat/hyprland.lua"
: > "$TMP/rigs/flat/kitty.conf"
: > "$TMP/rigs/other/hypr/hyprland.lua"
printf 'rigs = %s/rigs\n' "$TMP" > "$CONF"

[[ "$(rigs_hypr flat)" == "$TMP/rigs/flat" ]] \
    && ok "bash: a top-level hyprland.lua makes the folder a rig" \
    || bad "bash: hypr of flat = '$(rigs_hypr flat 2>&1)'"
[[ "$(lua_field flat hypr)" == "$TMP/rigs/flat" ]] \
    && ok "lua: a top-level hyprland.lua makes the folder a rig" \
    || bad "lua: hypr of flat = '$(lua_field flat hypr 2>&1)'"
[[ "$(rigs_root flat)" == "$(lua_field flat root)" ]] \
    && ok "bash and lua agree on the root" \
    || bad "root: bash '$(rigs_root flat)' vs lua '$(lua_field flat root)'"

links="$(rigs_links flat | tr '\n' ' ')"
[[ "$links" == *wofi* ]] && ok "its subfolders are handed over" || bad "links: '$links'"
[[ "$links" == *other* ]] \
    && bad "a top-level rig must never hand over its neighbouring rigs: '$links'" \
    || ok "the neighbouring rigs are not handed over"

# hypr/ still wins over a stray hyprland.lua next to it.
mkdir -p "$TMP/rigs/both/hypr"
: > "$TMP/rigs/both/hypr/hyprland.lua"
: > "$TMP/rigs/both/hyprland.lua"
[[ "$(rigs_hypr both)" == "$TMP/rigs/both/hypr" && "$(lua_field both hypr)" == "$TMP/rigs/both/hypr" ]] \
    && ok "hypr/hyprland.lua wins over a top-level one" \
    || bad "both: bash '$(rigs_hypr both)' lua '$(lua_field both hypr)'"

# ── an inactive rig that reaches its files through ~/.config/hypr ──────────
rm -rf "$TMP/rigs"
for r in alpha beta; do mkdir -p "$TMP/rigs/$r/hypr"; done
key() { printf 'hl.bind("SUPER + %s", hl.dsp.exec_cmd("true"))\n' "$1"; }
key A > "$TMP/rigs/alpha/hypr/binds.lua"
key B > "$TMP/rigs/beta/hypr/binds.lua"
for r in alpha beta; do
    cat > "$TMP/rigs/$r/hypr/hyprland.lua" <<'EOF'
local here = os.getenv("HOME") .. "/.config/hypr/"
dofile(here .. "binds.lua")
local f = assert(io.open(here .. "extra.lua", "r"))
load(f:read("a"))()
f:close()
assert(loadfile(here .. "more.lua"))()
package.path = here .. "lib/?.lua;" .. package.path
require("keys")
EOF
done
key A2 > "$TMP/rigs/alpha/hypr/extra.lua"; key B2 > "$TMP/rigs/beta/hypr/extra.lua"
key A3 > "$TMP/rigs/alpha/hypr/more.lua";  key B3 > "$TMP/rigs/beta/hypr/more.lua"
mkdir -p "$TMP/rigs/alpha/hypr/lib" "$TMP/rigs/beta/hypr/lib"
key A4 > "$TMP/rigs/alpha/hypr/lib/keys.lua"; key B4 > "$TMP/rigs/beta/hypr/lib/keys.lua"
printf 'rigs = %s/rigs\n' "$TMP" > "$CONF"
# alpha is the one sitting in ~/.config/hypr, as after a switch to it.
ln -sfn "$TMP/rigs/alpha/hypr" "$XDG_CONFIG_HOME/hypr"

dump="$("$REPO/bin/rigbinds-dump" beta 2>&1)"
keys="$(printf '%s' "$dump" | python3 -c 'import json,sys
d=json.load(sys.stdin); print(" ".join(sorted(b["keys"] for b in d["binds"])), "|", d["partial"])' 2>&1)"
case "$keys" in
    *SUPER*A*) bad "an inactive rig read the ACTIVE rig's files: $keys" ;;
    *B*B2*B3*B4*"| None") ok "an inactive rig reads its own files through ~/.config/hypr" ;;
    *) bad "beta's dump: $keys" ;;
esac
[[ "$(readlink "$XDG_CONFIG_HOME/hypr")" == "$TMP/rigs/alpha/hypr" ]] \
    && ok "~/.config/hypr is left as it was" || bad "~/.config/hypr moved"

# ── what a rig starts ──────────────────────────────────────────────────────
# The commands of the config itself and of its hyprland.start handlers. The
# handlers are run to see them, and must start nothing while they are.
mkdir -p "$TMP/rigs/starts/hypr"
cat > "$TMP/rigs/starts/hypr/hyprland.lua" <<LUA
hl.bind("SUPER + A", hl.dsp.exec_cmd("true"))
hl.exec_cmd("top-level")
hl.on("hyprland.start", function()
    hl.exec_cmd("first")
    os.execute("touch '$TMP/ran-execute'")
    local pipe = io.popen("touch '$TMP/ran-popen'")
    pipe:read("*a"); pipe:read("l"); for _ in pipe:lines() do end; pipe:close()
    hl.bind("SUPER + Z", hl.dsp.exec_cmd("true"))
    hl.unbind("SUPER + A")
    hl.exec_cmd("second")
    error("boom")
end)
hl.on("hyprland.start", function() hl.exec_cmd("third") end)
hl.on("window.open", function() hl.exec_cmd("never") end)
LUA
starts() {
    env RIGGER_ROOT="$REPO" lua -e '
        package.path = os.getenv("RIGGER_ROOT") .. "/lib/?.lua;" .. package.path
        local binds, partial, _, _, _, starts = require("rigload").load("starts", nil, true)
        local keys = {}
        for _, b in ipairs(binds) do keys[#keys + 1] = b.keys end
        print(table.concat(starts, ",") .. " | " .. table.concat(keys, ",") .. " | " .. tostring(partial))' 2>&1
}
got="$(starts)"
[[ "$got" == "top-level,first,second,third | SUPER + A | nil" ]] \
    && ok "what the rig starts is listed, and its binds are the config's" || bad "starts: $got"
[[ ! -e "$TMP/ran-execute" && ! -e "$TMP/ran-popen" ]] \
    && ok "a start handler's os.execute and io.popen run nothing" || bad "a start handler ran something"
# The stand-ins are only there for the handlers.
after="$(env RIGGER_ROOT="$REPO" lua -e '
    package.path = os.getenv("RIGGER_ROOT") .. "/lib/?.lua;" .. package.path
    local execute, popen = os.execute, io.popen
    require("rigload").load("starts", nil, true)
    print(os.execute == execute and io.popen == popen)' 2>&1)"
[[ "$after" == true ]] && ok "os.execute and io.popen are put back" || bad "not restored: $after"

# Only for who asks: the keybinds window and kbm read a rig all the time, and
# a handler that never ends, or exits, would take them along.
cat > "$TMP/rigs/starts/hypr/hyprland.lua" <<LUA
hl.bind("SUPER + A", hl.dsp.exec_cmd("true"))
hl.on("hyprland.start", function() io.open("$TMP/ran-handler", "w"):close(); print("noise"); os.exit(3) end)
LUA
got="$("$REPO/bin/rigbinds-dump" starts | python3 -c 'import json,sys
d=json.load(sys.stdin); print(",".join(b["keys"] for b in d["binds"]), "autostart" in d)' 2>&1)"
[[ "$got" == "SUPER + A False" && ! -e "$TMP/ran-handler" ]] \
    && ok "reading the binds runs no start handler" || bad "dump: $got $(ls "$TMP"/ran-* 2>&1)"

exit $failed
