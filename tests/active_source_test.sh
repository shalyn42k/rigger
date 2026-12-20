#!/usr/bin/env bash
# The active rig comes from rigger's state file, not from the old `active`
# symlink that nothing writes any more. kbm list, rigbinds-dump --verify and
# rig-update must all ask the state file.
#
# Everything runs against a sandboxed HOME/XDG_*, exported from inside this script.
set -uo pipefail

# The repo root is found by walking up to the marker, not by "..".
REPO="$(d="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"; until [[ -f "$d/rigs.conf.example" || "$d" == / ]]; do d="$(dirname "$d")"; done; echo "$d")"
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
# No `active =` line: the old symlink cannot be found even if it were looked for.
printf 'rigs = %s/rigs\n' "$TMP" > "$CONF"

# A hyprctl that reports no binds, first on PATH.
printf '#!/bin/sh\necho "[]"\n' > "$TMP/fakebin/hyprctl"
chmod +x "$TMP/fakebin/hyprctl"
export PATH="$TMP/fakebin:$PATH"

printf 'beta\n%s/rigs/beta\n%s/rigs/beta/hypr\n' "$TMP" "$TMP" > "$STATE"

# ── kbm list with no argument ──────────────────────────────────────────────
out="$("$REPO/bin/kbm" list 2>&1)"; code=$?
want="$("$REPO/bin/kbm" list beta 2>&1)"
[[ $code -eq 0 && -n "$out" ]] && ok "kbm list with no argument answers" || bad "kbm list: code $code, output '$out'"
[[ "$out" == "$want" ]] && ok "kbm list shows the active rig's binds" || bad "kbm list differs from kbm list beta"

# ── rigbinds-dump --verify ─────────────────────────────────────────────────
msg="only works for the active rig"
v="$("$REPO/bin/rigbinds-dump" beta --verify 2>&1 || true)"
[[ "$v" != *"$msg"* ]] && ok "--verify accepts the active rig" || bad "--verify refused the active rig: $v"
v="$("$REPO/bin/rigbinds-dump" alpha --verify 2>&1 || true)"
[[ "$v" == *"$msg"* && "$v" == *"currently 'beta'"* ]] \
    && ok "--verify refuses another rig and names the active one" || bad "--verify on alpha: $v"

# ── no state file ──────────────────────────────────────────────────────────
rm -f "$STATE"
err="$("$REPO/bin/kbm" list 2>&1 >/dev/null)"; code=$?
[[ $code -ne 0 && -n "$err" ]] && ok "kbm list with no active rig fails with a message" || bad "no state: code $code, stderr '$err'"

# ── nothing reads the old link any more ────────────────────────────────────
# Allowed: the definitions, the fallback inside rigger_active, and the one
# fallback line in cmd_install. Outside a git checkout (a release tarball) this
# check can't see the tree, and a check that can't run must not pass.
if ! git -C "$REPO" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    bad "not a git checkout: can't list who reads the old active link"
fi
unexpected="$(cd "$REPO" && git grep -n -E 'rigs_active_link|rigs_active\b|active_link' -- . ':!tests' \
    | grep -v -E '^lib/rigs\.sh:' \
    | grep -v -E '^lib/rigs\.lua:[0-9]+:function M\.active_link\(' \
    | grep -v -E '^bin/rigger:[0-9]+:        name="\$\(rigs_active 2>/dev/null \|\| true\)"$' || true)"
if [[ -z "$unexpected" ]]; then
    ok "no caller reads the old active link outside the fallbacks"
else
    bad "new reader of the old link:"; echo "$unexpected"
fi
# lib/rigs.sh may only call it from rigger_active.
inlib="$(cd "$REPO" && git grep -n -E 'rigs_active\b' -- lib/rigs.sh | grep -v -E 'rigs_active\(\) \{|^lib/rigs.sh:[0-9]+:    rigs_active$' || true)"
[[ -z "$inlib" ]] && ok "rigs.sh calls rigs_active only from rigger_active" || { bad "extra call in lib/rigs.sh:"; echo "$inlib"; }

exit $failed
