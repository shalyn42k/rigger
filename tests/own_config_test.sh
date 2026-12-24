#!/usr/bin/env bash
# A rig that is the running ~/.config/hypr itself. Once rigger owns that folder,
# such a rig names rigger: entry.lua would load itself and none of the user's
# binds would load. So either `rigs add` (or the preflight) refuses and nothing
# on disk changes, or the user's own bind is there after install.
#
# hyprctl and the other programs that could reach a session are stand-ins that do
# nothing. Every case starts from a fresh HOME.
set -uo pipefail

REPO="$(d="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"; until [[ -f "$d/rigs.conf.example" || "$d" == / ]]; do d="$(dirname "$d")"; done; echo "$d")"
failed=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; failed=1; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
unset HYPRLAND_INSTANCE_SIGNATURE WAYLAND_DISPLAY DBUS_SESSION_BUS_ADDRESS
mkdir -p "$TMP/fakebin"
for tool in hyprctl notify-send systemd-run systemctl pkill gsettings grim kitty; do
    printf '#!/bin/sh\nexit 0\n' > "$TMP/fakebin/$tool"
    chmod +x "$TMP/fakebin/$tool"
done
# The message says `rigger ...`; the commands it gives are run as written.
ln -s "$REPO/bin/rigger" "$TMP/fakebin/rigger"
export PATH="$TMP/fakebin:$PATH"
export XDG_RUNTIME_DIR="$TMP/runtime" RIGGER_UNIT_PREFIX="rigger-test-$$-"
mkdir -p "$XDG_RUNTIME_DIR"

n=0
sandbox() {  # a fresh HOME with an empty ~/.config
    cd "$TMP" || exit 1
    n=$((n + 1))
    export HOME="$TMP/$n/home"
    export XDG_CONFIG_HOME="$HOME/.config" XDG_STATE_HOME="$HOME/.local/state"
    C="$XDG_CONFIG_HOME"
    CONF="$C/rigger/rigs.conf"
    mkdir -p "$C"
}
config() {  # <dir>: a hypr folder with the user's own bind
    mkdir -p "$1"
    echo 'hl.bind("SUPER + T", hl.dsp.exec_cmd("user-bind-marker"))' > "$1/hyprland.lua"
}
good_rig() {  # <dir>
    mkdir -p "$1/hypr"; : > "$1/hypr/hyprland.lua"
}
declare_line() { mkdir -p "$C/rigger"; echo "$1" >> "$CONF"; }
snap() { (cd "$TMP/$n" && find . -printf '%p %y %l %s\n' | LC_ALL=C sort; cat "$CONF" 2>/dev/null); }

# What Hyprland would get: how many of the user's binds load, and last-error.
loaded() {
    local count
    count="$(cd "$TMP" && LIB="$REPO/lib" ENTRY="$C/hypr/hyprland.lua" timeout 60 lua -e '
        package.path = os.getenv("LIB") .. "/?.lua;" .. package.path
        local h, live = require("hl_stub").new(); hl = h
        dofile(os.getenv("ENTRY"))
        local n = 0
        for _, b in ipairs(live) do
            if tostring(b.render):find("user-bind-marker", 1, true) then n = n + 1 end
        end
        io.write(n)
    ' < /dev/null 2>&1)"
    [[ "$count" == 1 && ! -e "$XDG_STATE_HOME/rigger/last-error" ]] && return 0
    echo "       binds: ${count:0:200}; last-error: $(head -c 200 "$XDG_STATE_HOME/rigger/last-error" 2>/dev/null)"
    return 1
}

refused() {  # <label> <path> : `rigs add` exits 3 and nothing changes
    local before out code
    before="$(snap)"
    out="$(rigger rigs add "$2" 2>&1)"; code=$?
    MSG="$out"
    if [[ $code == 3 && "$before" == "$(snap)" && "$out" == "rigger: "* ]]; then
        ok "refused: $1"
    else
        bad "$1: exit $code, $([[ "$before" == "$(snap)" ]] || echo 'disk changed, ')${out:0:200}"
    fi
}

follow() {  # <label> : run the message's own commands, then the rig must load
    local cmds name out
    cmds="$(sed -n 's/^    //p' <<< "$MSG")"
    [[ -n "$cmds" ]] || { bad "$1: the message gives no commands: $MSG"; return; }
    out="$(bash -ec "$cmds" 2>&1)" || { bad "$1: the commands failed: $out"; return; }
    name="$(tail -1 <<< "$out")"
    if [[ -L "$C/hypr/hyprland.lua" && "$(readlink -f "$C/hypr/hyprland.lua")" == "$REPO/.config/hypr-shared/entry.lua" ]]; then
        out="$(rigger switch "$name" 2>&1)" || { bad "$1: switch: $out"; return; }
    else
        out="$(rigger install 2>&1)" || { bad "$1: install: $out"; return; }
    fi
    if loaded; then ok "the message's commands give a rig that loads: $1"; else bad "$1: does not load"; fi
}

# ── refused by `rigs add` ───────────────────────────────────────────────────
sandbox; config "$C/hypr"
refused "~/.config/hypr" "$C/hypr"
follow "a plain ~/.config/hypr"

sandbox; config "$C/hypr"
refused "~/.config" "$C"
refused "a trailing slash" "$C/hypr/"
refused "a doubled slash" "$C//hypr"
refused "a path with .." "$HOME/.config/../.config/hypr"
cd "$C" && refused "a relative path" "hypr"

sandbox; config "$HOME/my dots/hypr"; ln -s "$HOME/my dots/hypr" "$C/hypr"
refused "~/.config/hypr linked into dotfiles" "$C/hypr"
[[ "$MSG" == *"It is a link"* && "$MSG" != *"cp -a"* ]] \
    && ok "a link is answered with the folder it points to, no copy" || bad "link message: $MSG"
follow "~/.config/hypr is a link (path with a space)"

sandbox; config "$C/hypr"; mkdir -p "$HOME/rigs"; ln -s "$C/hypr" "$HOME/rigs/x"
refused "~/rigs/x -> ~/.config/hypr" "$HOME/rigs/x"

sandbox; rmdir "$C"; mkdir -p "$HOME/realconfig"; ln -s realconfig "$C"; config "$C/hypr"
refused "~/.config is a link, the rig given by its real path" "$HOME/realconfig/hypr"

sandbox; config "$C/hypr"; good_rig "$HOME/rigs/my"
declare_line "good = $HOME/rigs/my"
before_lua="$(cat "$C/hypr/hyprland.lua")"
rigger install > /dev/null 2>&1 || bad "setup: install"
refused "a second add after install" "$C/hypr"
[[ "$MSG" == *"cp -a $C/hypr.pre-rig "*"/rigs/my-2/hypr"* ]] \
    && ok "it copies hypr.pre-rig, into a folder that is free" || bad "pre-rig message: $MSG"
follow "after install, from hypr.pre-rig"
[[ "$(cat "$C/hypr.pre-rig/hyprland.lua")" == "$before_lua" ]] && ok "hypr.pre-rig is as it was" || bad "pre-rig changed"

sandbox; config "$HOME/dots/hypr"; ln -s "$HOME/dots/hypr" "$C/hypr"; good_rig "$HOME/rigs/other"
declare_line "other = $HOME/rigs/other"
rigger install > /dev/null 2>&1 || bad "setup: install"
refused "after install over a link" "$C/hypr"
[[ "$MSG" == *"rigger rigs add $HOME/dots/hypr"* ]] \
    && ok "it names the folder the old link pointed to" || bad "was-symlink message: $MSG"
follow "after install over a link"

sandbox; good_rig "$HOME/rigs/other"; declare_line "other = $HOME/rigs/other"
rigger install > /dev/null 2>&1 || bad "setup: install"
refused "rigger's folder, with no config of the user's before it" "$C/hypr"
[[ "$MSG" == *"rigger's own"* && "$MSG" != *"cp -a"* && "$MSG" != *"rigs add"* ]] \
    && ok "it only says the folder is rigger's" || bad "neither message: $MSG"
cp -a "$C/hypr" "$HOME/copy"
refused "a cp -a of rigger's folder" "$HOME/copy"

# ── refused at preflight ────────────────────────────────────────────────────
preflight_refuses() {  # <label> <rigs.conf line>
    sandbox; config "$C/hypr"; declare_line "$2"
    local out code
    out="$(rigger install 2>&1)"; code=$?
    [[ $code == 1 && "$out" == *"rigger takes that folder over"* ]] \
        && ok "install refuses at preflight: $1" || bad "$1 install: $code ${out:0:300}"
    [[ -d "$C/hypr" && ! -L "$C/hypr" && ! -L "$C/hypr/hyprland.lua" && ! -e "$C/hypr.pre-rig" ]] \
        && ok "and hypr is not moved: $1" || bad "$1: hypr was touched"
    [[ "$out" != *"rigger switch"* ]] && ok "no other rig, none suggested: $1" || bad "$1: suggests a switch"

    good_rig "$HOME/rigs/other"; declare_line "other = $HOME/rigs/other"
    out="$(rigger switch "$3" 2>&1)"; code=$?
    [[ $code == 1 && "$out" == *"stage preflight fail"* && "$out" == *"rigger switch other"* ]] \
        && ok "switch refuses at preflight and names another rig: $1" || bad "$1 switch: $code ${out:0:300}"
    [[ ! -e "$C/hypr.pre-rig" && ! -L "$C/hypr/hyprland.lua" ]] && ok "and hypr is still not moved: $1" || bad "$1: switch moved hypr"
}
preflight_refuses "a line written by hand" "mine = $TMP/$((n + 1))/home/.config/hypr" mine
preflight_refuses "rigs = ~/.config" 'rigs = ~/.config' hypr

# ── accepted ────────────────────────────────────────────────────────────────
accepted() {  # <label> <path> : add succeeds; NAME is the rig's name
    NAME="$(rigger rigs add "$2" 2>&1)" && ok "accepted: $1" || bad "$1: $NAME"
}

sandbox; config "$HOME/dotfiles/my/hypr"; ln -s "$HOME/dotfiles/my/hypr" "$C/hypr"
accepted "~/dotfiles/my while ~/.config/hypr links into it" "$HOME/dotfiles/my"
rigger install > /dev/null 2>&1 || bad "linked dotfiles: install"
loaded && ok "its bind loads" || bad "linked dotfiles: does not load"
rigger uninstall > /dev/null 2>&1 || bad "linked dotfiles: uninstall"
[[ "$(readlink "$C/hypr")" == "$HOME/dotfiles/my/hypr" ]] && ok "uninstall puts the link back" || bad "link not restored"

sandbox; config "$C/hypr"; mkdir -p "$HOME/rigs/my"; cp -a "$C/hypr" "$HOME/rigs/my/hypr"
accepted "a plain copy" "$HOME/rigs/my"
rigger install > /dev/null 2>&1 || bad "copy: install"
loaded && ok "the copy's bind loads" || bad "copy: does not load"

sandbox; config "$C/hypr"; good_rig "$HOME/rigs/other"; declare_line "other = $HOME/rigs/other"
rigger install > /dev/null 2>&1 || bad "setup: install"
accepted "hypr.pre-rig after install" "$C/hypr.pre-rig"
rigger switch "$NAME" > /dev/null 2>&1 || bad "pre-rig: switch"
loaded && ok "hypr.pre-rig's bind loads" || bad "pre-rig: does not load"

sandbox; good_rig "$HOME/rigs/other"; config "$HOME/rigs/my/hypr"
declare_line "other = $HOME/rigs/other"
rigger install > /dev/null 2>&1 || bad "setup: install"
declare_line "broken = $C/hypr"
declare_line "my = $HOME/rigs/my"
printf 'broken\n%s\n%s\n' "$C/hypr" "$C/hypr" > "$XDG_STATE_HOME/rigger/active"
out="$(rigger switch my 2>&1)" && ok "switching from a broken active rig to a good one works" || bad "from broken: $out"
loaded && ok "and its bind loads" || bad "from broken: does not load"

# ── the walk itself ─────────────────────────────────────────────────────────
sandbox; ln -s "$HOME/b" "$HOME/a"; ln -s "$HOME/a" "$HOME/b"
out="$(timeout 60 bash -c 'source "$1/lib/rigs.sh"; source "$1/lib/links.sh"
    rigs_is_riggers_own "$HOME/a"; echo "$?"' _ "$REPO" 2>&1)"
[[ "$out" == 1 ]] && ok "a symlink loop ends, and is not rigger's" || bad "loop: $out"

exit $failed
