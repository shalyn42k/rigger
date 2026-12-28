#!/usr/bin/env bash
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
export LUA_PATH="$REPO/lib/?.lua;;"
STATE="$XDG_STATE_HOME/rigger"
mkdir -p "$XDG_CONFIG_HOME" "$STATE" "$TMP/bin"
ln -s "$REPO/.config/hypr-shared" "$XDG_CONFIG_HOME/hypr-shared"
printf '#!/bin/sh\nexit 0\n' > "$TMP/bin/notify-send"
chmod +x "$TMP/bin/notify-send"
export PATH="$TMP/bin:$PATH"

setup() {
    rm -rf "$STATE" "$XDG_CONFIG_HOME/hypr-local" "$TMP/rig"
    mkdir -p "$STATE"
    echo "old: something broke" > "$STATE/last-error"
    [[ $# -gt 0 ]] || return 0
    mkdir -p "$TMP/rig/hypr"
    printf '%s\n' "$1" > "$TMP/rig/hypr/hyprland.lua"
    printf '%s\n%s\n%s\n' demo "$TMP/rig" "$TMP/rig/hypr" > "$STATE/active"
}

load() {
    lua -e 'hl = require("hl_stub").new()' "$REPO/.config/hypr-shared/entry.lua" >"$TMP/out" 2>&1
}

err() { cat "$STATE/last-error" 2>/dev/null; }

setup ""
load; rc=$?
[[ $rc == 0 ]] && ok "clean load: entry.lua exits 0" || bad "clean load: rc $rc: $(cat "$TMP/out")"
[[ ! -e "$STATE/last-error" ]] && ok "clean load: the stale last-error is gone" \
    || bad "clean load: last-error still says: $(err)"

setup 'error("boom")'
load
[[ "$(err)" == *boom* && "$(err)" != *old* ]] && ok "broken rig: last-error holds the rig's error" \
    || bad "broken rig: last-error is: $(err)"

setup
load
[[ "$(err)" == "no active rig selected" ]] && ok "no active rig: last-error says so" \
    || bad "no active rig: last-error is: $(err)"

setup ""
mkdir -p "$XDG_CONFIG_HOME/hypr-local"
echo 'error("local-oops")' > "$XDG_CONFIG_HOME/hypr-local/hyprland.lua"
load
[[ "$(err)" == *local-oops* && "$(err)" != *old* ]] && ok "broken hypr-local: last-error holds its error" \
    || bad "broken hypr-local: last-error is: $(err)"

export HOME="$TMP/a home" XDG_CONFIG_HOME="$TMP/a home/.config"
mkdir -p "$XDG_CONFIG_HOME/hypr-shared/bin"
printf '#!/bin/sh\necho "started: $*"\n' > "$XDG_CONFIG_HOME/hypr-shared/bin/rigger"
chmod +x "$XDG_CONFIG_HOME/hypr-shared/bin/rigger"
cp "$REPO"/.config/hypr-shared/*.lua "$XDG_CONFIG_HOME/hypr-shared/"
setup ""
lua -e 'hl = require("hl_stub").new()
        hl.on = function(event, f) if event == "hyprland.start" then START = f end end
        hl.exec_cmd = function(cmd) if cmd:find("login", 1, true) then io.stderr:write(cmd) end end
        dofile(arg[0]); START()' "$XDG_CONFIG_HOME/hypr-shared/entry.lua" >"$TMP/out" 2>"$TMP/cmd" < /dev/null || true
[[ "$(sh -c "$(cat "$TMP/cmd")" 2>&1)" == "started: login" ]] && ok "a space in HOME: login is started" \
    || bad "login command: $(cat "$TMP/cmd")"

export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/home/.config"
rig='hl.bind("SUPER + X", "x") hl.env("A", "new") hl.exec_cmd("new-program")'
collect() {
    lua -e 'hl = require("hl_stub").new()
            N = 0 local bind = hl.bind hl.bind = function(...) N = N + 1 return bind(...) end
            dofile(arg[0]); __rigger.collect(); print("binds " .. N); os.exit(0)' \
        "$REPO/.config/hypr-shared/entry.lua" >"$TMP/out" 2>&1 < /dev/null
}
old_lists() { printf 'old-program' > "$STATE/autostart"; printf 'A=old' > "$STATE/env"; }
new_lists() { tr '\0' ' ' < "$STATE/autostart"; printf '|'; tr '\0' ' ' < "$STATE/env"; }

setup "$rig"; old_lists; collect
[[ "$(new_lists)" == "new-program|A=new" ]] && ok "collect writes both lists" || bad "lists: $(new_lists) $(cat "$TMP/out")"
[[ -z "$(find "$STATE" -name '*.new')" ]] && ok "and leaves no .new" || bad "left: $(ls "$STATE")"

for full in autostart.new env.new; do
    setup "$rig"; old_lists; ln -s /dev/full "$STATE/$full"
    collect; rc=$?
    [[ $rc == 0 && "$(cat "$TMP/out")" == *"binds "[1-9]* ]] && ok "$full full: no error, binds load" || bad "$full: rc $rc: $(cat "$TMP/out")"
    [[ "$(new_lists)" == "old-program|A=old" ]] && ok "$full full: both old lists stay" || bad "$full: lists: $(new_lists)"
    [[ -z "$(find "$STATE" -name '*.new')" ]] && ok "$full full: no .new left" || bad "$full: left: $(ls "$STATE")"
    [[ "$(err)" == *"${full%.new}"* ]] && ok "$full full: last-error says so" || bad "$full: last-error: $(err)"
done

setup "$rig"; old_lists; chmod 555 "$STATE"
collect; rc=$?
chmod 755 "$STATE"
[[ $rc == 0 && "$(cat "$TMP/out")" == *"binds "[1-9]* ]] && ok "a state folder that can't be written: binds load" || bad "rc $rc: $(cat "$TMP/out")"
[[ "$(new_lists)" == "old-program|A=old" ]] && ok "and the old lists stay" || bad "lists: $(new_lists)"

own_keys() {
    lua -e 'local stub, live = require("hl_stub").new(), {}
            stub.bind = function(keys, what) live[keys] = (live[keys] or 0) + 1; return { remove = function() live[keys] = live[keys] - 1 end } end
            stub.unbind = function(keys) live[keys] = nil end
            hl = stub; dofile(arg[0])
            print(live["SUPER + SHIFT + D"], live["SUPER + SHIFT + B"], live["SUPER + M"])' "$1/entry.lua" 2>&1 < /dev/null | tail -n 1
}
CONTRACT="$XDG_CONFIG_HOME/rigger/contract.conf"
mkdir -p "$XDG_CONFIG_HOME/rigger"
BOTH='pcall(dofile, os.getenv("HOME") .. "/.config/hypr-shared/contract-binds.lua")'
for loads in "" "$BOTH"; do
    who="${loads:+, and the rig loads it too}"
    setup "$loads"; echo 'launcher = SUPER + M' > "$CONTRACT"
    [[ "$(own_keys "$REPO/.config/hypr-shared")" == $'1\t1\t1' ]] && ok "the shared keys and rigger's two, once each$who" \
        || bad "keys$who: $(own_keys "$REPO/.config/hypr-shared")"
    setup "$loads"; echo 'launcher SUPER + M' > "$CONTRACT"
    [[ "$(own_keys "$REPO/.config/hypr-shared")" == $'1\t1\tnil' ]] && ok "a broken contract.conf: rigger's two stay, once each$who" \
        || bad "broken contract.conf$who: $(own_keys "$REPO/.config/hypr-shared")"
    [[ "$(err)" == *"contract.conf:1"* ]] && ok "and last-error names the line$who" || bad "last-error$who: $(err)"
done
setup ""; printf 'bad = SUPER + NOKEY\nlauncher = SUPER + M\n' > "$CONTRACT"
sed 's/stub.bind = function(keys, what)/& if keys:find("NOKEY") then error("no such key") end/' <<<"$(declare -f own_keys)" > "$TMP/own.sh"
got="$(source "$TMP/own.sh"; own_keys "$REPO/.config/hypr-shared")"
[[ "$got" == $'1\t1\t1' && "$(err)" == *"bad = SUPER + NOKEY"*"no such key"* ]] && ok "a combo Hyprland refuses costs only itself, and last-error names it" || bad "refused combo: $got, $(err)"
for file in contract-binds.lua contract.lua; do
    rm -rf "$TMP/broken"; cp -r "$REPO/.config/hypr-shared" "$TMP/broken"; echo 'not lua(' > "$TMP/broken/$file"
    setup ""; echo 'launcher = SUPER + M' > "$CONTRACT"
    [[ "$(own_keys "$TMP/broken")" == $'1\t1\tnil' ]] && ok "a broken $file: rigger's two stay" || bad "broken $file: $(own_keys "$TMP/broken")"
done

exit $failed
