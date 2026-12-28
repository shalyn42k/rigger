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
mkdir -p "$XDG_CONFIG_HOME/rigger" "$XDG_STATE_HOME/rigger" "$TMP/fakebin"

CONF="$XDG_CONFIG_HOME/rigger/rigs.conf"
STATE="$XDG_STATE_HOME/rigger/active"
for r in alpha beta; do
    mkdir -p "$TMP/rigs/$r/hypr"
    printf 'hl.bind("SUPER + %s", hl.dsp.exec_cmd("true"))\n' "$r" > "$TMP/rigs/$r/hypr/hyprland.lua"
done
printf 'rigs = %s/rigs\n' "$TMP" > "$CONF"

printf '#!/bin/sh\necho "[]"\n' > "$TMP/fakebin/hyprctl"
chmod +x "$TMP/fakebin/hyprctl"
export PATH="$TMP/fakebin:$PATH"

printf 'beta\n%s/rigs/beta\n%s/rigs/beta/hypr\n' "$TMP" "$TMP" > "$STATE"

out="$("$REPO/bin/kbm" list 2>&1)"; code=$?
want="$("$REPO/bin/kbm" list beta 2>&1)"
[[ $code -eq 0 && -n "$out" ]] && ok "kbm list with no argument answers" || bad "kbm list: code $code, output '$out'"
[[ "$out" == "$want" ]] && ok "kbm list shows the active rig's binds" || bad "kbm list differs from kbm list beta"

rm -f "$STATE"
err="$("$REPO/bin/kbm" list 2>&1 >/dev/null)"; code=$?
[[ $code -ne 0 && -n "$err" ]] && ok "kbm list with no active rig fails with a message" || bad "no state: code $code, stderr '$err'"

exit $failed
