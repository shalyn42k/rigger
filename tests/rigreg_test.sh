#!/usr/bin/env bash
# Editing the registry. A bad write here costs a desktop its rigs, so every
# refusal matters as much as every success.
#
# Everything runs against a sandboxed HOME/XDG_CONFIG_HOME/XDG_STATE_HOME,
# exported from INSIDE this script — never as a `HOME=x cmd` prefix, which a
# worktree-isolated agent session refuses outright.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
failed=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; failed=1; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
REAL_HOME="$HOME"   # checked at the end: nothing may land in the real home
export HOME="$TMP/home"
export XDG_CONFIG_HOME="$HOME/.config"
export XDG_STATE_HOME="$HOME/.local/state"
mkdir -p "$XDG_CONFIG_HOME/rigger" "$XDG_STATE_HOME/rigger"

CONF="$XDG_CONFIG_HOME/rigger/rigs.conf"
mkrig() { mkdir -p "$TMP/rigs/$1/hypr"; : > "$TMP/rigs/$1/hypr/hyprland.lua"; }
r() { "$REPO/bin/rigger" rigs "$@" 2>&1; }

mkrig alpha
mkrig beta
mkdir -p "$TMP/notarig"

# ── add ─────────────────────────────────────────────────────────────────────
printf '# my registry\n' > "$CONF"
r add "$TMP/rigs/alpha" >/dev/null
grep -q "$TMP/rigs/alpha" "$CONF" && ok "add writes a line" || bad "add: $(cat "$CONF")"
grep -qx '# my registry' "$CONF" && ok "add keeps the comment" || bad "add ate the comment"

if r add "$TMP/notarig" >/dev/null 2>&1; then
    bad "a folder that is not a rig must be refused"
else
    ok "a folder that is not a rig is refused"
fi
grep -q notarig "$CONF" && bad "a refused add still wrote" || ok "a refused add wrote nothing"

if r add "$TMP/rigs/alpha" >/dev/null 2>&1; then
    bad "adding the same rig twice must be refused"
else
    ok "adding the same rig twice is refused"
fi

# ── rename, including the scan case that has no line to edit ───────────────
printf 'rigs = %s/rigs\n' "$TMP" > "$CONF"
mkdir -p "$XDG_CONFIG_HOME/rigger/rigs/alpha"
printf 'kitty\n' > "$XDG_CONFIG_HOME/rigger/rigs/alpha/exclude"
r rename alpha Work >/dev/null
r list | grep -q '"name":"Work"' && ok "rename: the new name is what the registry reports" || bad "rename: $(r list)"
r list | grep -q '"name":"alpha"' && bad "rename: the old name survived" || ok "rename: the old name is gone"
# The Rigs pane offers every directory as a toggle, so it needs the ones that are
# NOT excluded too. These fixtures carry nothing but hypr/, so the set is empty —
# what is being pinned is that the field is there and is an array.
r list | grep -q '"links":\[\]' && ok "list reports the handed-over directories" || bad "list has no links field: $(r list)"
[[ -f "$XDG_CONFIG_HOME/rigger/rigs/Work/exclude" ]] \
    && ok "rename carried rigger's own per-rig directory" \
    || bad "rename left the per-rig directory behind"
grep -qx 'rigs = '"$TMP"'/rigs' "$CONF" && ok "rename kept the scan line" || bad "rename touched the scan line"
[[ -d "$TMP/rigs/alpha" ]] && ok "rename did not touch the rig's own folder" || bad "rename MOVED THE RIG"

# ── rename of the active rig carries the state ─────────────────────────────
printf 'beta\n%s/rigs/beta\n%s/rigs/beta/hypr\n' "$TMP" "$TMP" > "$XDG_STATE_HOME/rigger/active"
r rename beta Play >/dev/null
head -1 "$XDG_STATE_HOME/rigger/active" | grep -qx Play \
    && ok "renaming the active rig updated the active state" \
    || bad "active state still says $(head -1 "$XDG_STATE_HOME/rigger/active")"

# ── exclude ────────────────────────────────────────────────────────────────
r exclude Work gtk-3.0 >/dev/null
grep -qx 'gtk-3.0' "$XDG_CONFIG_HOME/rigger/rigs/Work/exclude" && ok "exclude writes the name" || bad "exclude: $(cat "$XDG_CONFIG_HOME/rigger/rigs/Work/exclude" 2>&1)"
r exclude Work gtk-3.0 >/dev/null
[[ "$(grep -c 'gtk-3.0' "$XDG_CONFIG_HOME/rigger/rigs/Work/exclude")" == 1 ]] && ok "exclude twice does not duplicate" || bad "exclude duplicated"
r include Work gtk-3.0 >/dev/null
grep -qx 'gtk-3.0' "$XDG_CONFIG_HOME/rigger/rigs/Work/exclude" && bad "include did not remove it" || ok "include removes the name"

# ── a write must never leave a broken registry ─────────────────────────────
printf 'this line has no equals\n' > "$CONF"
before="$(cat "$CONF")"
r add "$TMP/rigs/beta" >/dev/null 2>&1
[[ "$(cat "$CONF")" == "$before" ]] \
    && ok "an edit on top of an unparseable registry changes nothing" \
    || bad "the broken registry was overwritten: $(cat "$CONF")"

# ── nothing escaped ────────────────────────────────────────────────────────
[[ ! -e "$REAL_HOME"/.config/rigger/rigs.conf.rigreg-test ]] && ok "nothing was written outside the sandbox" || bad "wrote outside the sandbox"

exit $failed
