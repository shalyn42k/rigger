#!/usr/bin/env bash
# entry.lua, run whole under the stub `hl`, in a sandbox.
#
# Not a test of Hyprland: only of what entry.lua does with its state files when
# it loads: which load leaves a last-error behind and which clears it. A stale
# last-error once stayed lit forever, because nothing ever removed it.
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
# notify-send is a stand-in that does nothing; entry.lua only queues it anyway.
printf '#!/bin/sh\nexit 0\n' > "$TMP/bin/notify-send"
chmod +x "$TMP/bin/notify-send"
export PATH="$TMP/bin:$PATH"

# A fresh state for each case: a stale last-error, and an active rig whose
# hyprland.lua holds the given Lua (none given: no active rig at all).
setup() {  # [lua-of-the-rig]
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

# 1. a load that goes well leaves no last-error
setup ""
load; rc=$?
[[ $rc == 0 ]] && ok "clean load: entry.lua exits 0" || bad "clean load: rc $rc: $(cat "$TMP/out")"
[[ ! -e "$STATE/last-error" ]] && ok "clean load: the stale last-error is gone" \
    || bad "clean load: last-error still says: $(err)"

# 2. a rig that raises replaces the stale text with its own
setup 'error("boom")'
load
[[ "$(err)" == *boom* && "$(err)" != *old* ]] && ok "broken rig: last-error holds the rig's error" \
    || bad "broken rig: last-error is: $(err)"

# 3. no active rig
setup
load
[[ "$(err)" == "no active rig selected" ]] && ok "no active rig: last-error says so" \
    || bad "no active rig: last-error is: $(err)"

# 4. a rig that loads, a machine config that raises
setup ""
mkdir -p "$XDG_CONFIG_HOME/hypr-local"
echo 'error("local-oops")' > "$XDG_CONFIG_HOME/hypr-local/hyprland.lua"
load
[[ "$(err)" == *local-oops* && "$(err)" != *old* ]] && ok "broken hypr-local: last-error holds its error" \
    || bad "broken hypr-local: last-error is: $(err)"

# 5. a space in the path to the home folder: login is started all the same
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

exit $failed
