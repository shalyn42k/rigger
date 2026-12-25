#!/usr/bin/env bash
# With XDG_CONFIG_HOME set, rigger's own files are under it, not under
# ~/.config: the contract binds and `kbm apply` call them there, as entry.lua
# does. The switcher's QML is run for real in tests/qml_load.sh; here only that
# no path in it is built from HOME again.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
failed=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; failed=1; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"
export XDG_STATE_HOME="$TMP/state"
unset KBM_CONTRACT HYPRLAND_INSTANCE_SIGNATURE
mkdir -p "$HOME" "$XDG_STATE_HOME/rigswitch" "$TMP/fakebin"
printf '#!/bin/sh\nprintf "%%s\\n" "$2" > "%s/chunk"\n' "$TMP" > "$TMP/fakebin/hyprctl"
chmod +x "$TMP/fakebin/hyprctl"
export PATH="$TMP/fakebin:$PATH"

# A quote and a backslash: the path goes into Lua and into a shell.
export XDG_CONFIG_HOME="$TMP/it's a \\config"

# The commands the contract binds would run.
commands() {
    BINDS="$REPO/.config/hypr-shared/contract-binds.lua" lua -e '
        hl = { unbind = function() end, bind = function() end,
               dsp = { exec_cmd = function(c) print(c) end } }
        __rig = { own = function(_, f) f() end }
        dofile(os.getenv("BINDS"))
    '
}
said="$(commands)"
menu="$(grep ' menu$' <<< "$said")"
eval "set -- $menu"
[[ "$1" == "$XDG_CONFIG_HOME/hypr-shared/bin/rigger" ]] \
    && ok "the contract binds call rigger under XDG_CONFIG_HOME" || bad "menu bind: $menu"
[[ "$said" != *"$HOME/.config"* ]] && ok "and nothing under ~/.config" || bad "binds: $said"

"$REPO/bin/kbm" apply > /dev/null 2>&1 || bad "kbm apply failed"
got="$(CHUNK="$TMP/chunk" lua -e '
    hl = { unbind = function() end }
    dofile = function(path) io.write(path) end
    loadfile(os.getenv("CHUNK"))()
' 2>&1)"
[[ "$got" == "$XDG_CONFIG_HOME/hypr-shared/contract-binds.lua" ]] \
    && ok "kbm apply loads the contract from XDG_CONFIG_HOME" || bad "kbm apply: $got"
[[ "$(wc -l < "$TMP/chunk")" == 1 ]] && ok "on one line" || bad "chunk: $(cat "$TMP/chunk")"

found="$(grep -rn '/\.config' "$REPO/src/switch" --include='*.qml' | grep -v 'configHome:')"
[[ -z "$found" ]] && ok "the switcher builds no path from ~/.config" || bad "QML: $found"

exit "$failed"
