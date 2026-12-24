#!/usr/bin/env bash
# `rigger install` then `rigger uninstall`, in a sandbox: ~/.config comes back
# exactly as it was (apart from rigger's own folder), and the output says
# plainly what stays behind instead of promising a full undo.
#
# hyprctl, notify-send, systemd-run and systemctl are stand-ins that only record
# their calls; nothing here talks to a real session.
set -uo pipefail

REPO="$(d="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"; until [[ -f "$d/rigs.conf.example" || "$d" == / ]]; do d="$(dirname "$d")"; done; echo "$d")"
failed=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; failed=1; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"
export XDG_CONFIG_HOME="$HOME/.config"
export XDG_STATE_HOME="$HOME/.local/state"
unset HYPRLAND_INSTANCE_SIGNATURE
mkdir -p "$XDG_CONFIG_HOME/hypr" "$XDG_CONFIG_HOME/rigger" "$TMP/fakebin"

for tool in hyprctl notify-send systemd-run systemctl; do
    printf '#!/bin/sh\necho "%s $*" >> "%s/calls.log"\nexit 0\n' "$tool" "$TMP" > "$TMP/fakebin/$tool"
    chmod +x "$TMP/fakebin/$tool"
done
export PATH="$TMP/fakebin:$PATH"

# The user's own Hyprland config, and a rig with hypr/ and kitty/.
printf 'monitor=,preferred,auto,1\n' > "$XDG_CONFIG_HOME/hypr/hyprland.conf"
mkdir -p "$TMP/rigs/alpha/hypr" "$TMP/rigs/alpha/kitty"
: > "$TMP/rigs/alpha/hypr/hyprland.lua"
: > "$TMP/rigs/alpha/kitty/kitty.conf"
printf 'rigs = %s/rigs\n' "$TMP" > "$XDG_CONFIG_HOME/rigger/rigs.conf"

snap() { (cd "$HOME" && find . -path ./.config/rigger -prune -o -path ./.local -prune -o -printf '%p %y %l\n' | LC_ALL=C sort); }
snap > "$TMP/before"
cp "$XDG_CONFIG_HOME/hypr/hyprland.conf" "$TMP/user-hyprland.conf"

iout="$("$REPO/bin/rigger" install 2>&1)"; code=$?
[[ $code == 0 ]] && ok "install succeeds in the sandbox" || bad "install: $code $iout"
[[ -L "$XDG_CONFIG_HOME/hypr/hyprland.lua" ]] && ok "install put rigger's entry point in place" || bad "no entry point after install"

out="$("$REPO/bin/rigger" uninstall 2>&1)"; code=$?
[[ $code == 0 ]] && ok "uninstall succeeds" || bad "uninstall: $code $out"

snap > "$TMP/after"
if diff -u "$TMP/before" "$TMP/after" > "$TMP/diff"; then
    ok "~/.config is as before, apart from ~/.config/rigger"
else
    bad "~/.config differs after uninstall: $(cat "$TMP/diff")"
fi
cmp -s "$TMP/user-hyprland.conf" "$XDG_CONFIG_HOME/hypr/hyprland.conf" \
    && ok "the user's hyprland.conf is back with its content" || bad "hyprland.conf not restored"

# What the output must say.
say() { [[ "$out" == *"$1"* ]] && ok "output says: $1" || bad "output lacks: $1"; }
say "$XDG_CONFIG_HOME/rigger"
say "$XDG_STATE_HOME/rigger"
say "rm -r"
say "until you log out"
say "theme"
say "restored"

exit "$failed"
