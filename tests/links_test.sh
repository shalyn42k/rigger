#!/usr/bin/env bash
# lib/links.sh in a sandbox: links are made, a user's own directory is kept aside
# as <name>.pre-rig, a switch to another rig removes what only the old rig had, a
# clash is refused before anything moves, and releasing gives everything back.
#
# This runs on a real laptop inside a live session, so the sandbox comes first and
# a guard checks that every program that could reach the session is a stub that
# only writes its arguments to a log. No rigger code runs before the guard passes.
# Everything is exported from INSIDE this script, never as a `HOME=x cmd` prefix.
set -euo pipefail

# Repo root: walk up to rigs.conf.example.
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
while [ "$REPO" != / ] && [ ! -f "$REPO/rigs.conf.example" ]; do REPO="$(dirname "$REPO")"; done
[ -f "$REPO/rigs.conf.example" ] || { echo "FAIL: repo root not found"; exit 1; }

failed=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; failed=1; }

# ── sandbox ────────────────────────────────────────────────────────────────
REAL_HOME="$HOME"
real_snapshot() {
    { readlink "$REAL_HOME/.config/hypr/hyprland.lua" 2>/dev/null || echo "(no entry link)"
      # No ~/.config at all (a fresh CI user) is a valid state, not a failure:
      # under pipefail a failing find would end the test before its first line.
      { find "$REAL_HOME/.config" -maxdepth 1 -printf '%p -> %l\n' 2>/dev/null || true; } | LC_ALL=C sort
    }
}
BEFORE="$(real_snapshot)"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"
export XDG_CONFIG_HOME="$HOME/.config"
export XDG_STATE_HOME="$HOME/.local/state"
export XDG_RUNTIME_DIR="$TMP/runtime"
mkdir -p "$XDG_CONFIG_HOME/rigger" "$XDG_STATE_HOME/rigger" "$XDG_RUNTIME_DIR"
unset HYPRLAND_INSTANCE_SIGNATURE WAYLAND_DISPLAY DBUS_SESSION_BUS_ADDRESS

FAKEBIN="$TMP/fakebin"
mkdir -p "$FAKEBIN"
STUBS="hyprctl gsettings pkill systemctl systemd-run notify-send grim kitty"
for s in $STUBS; do
    printf '#!/bin/sh\necho "%s $*" >> "%s/calls.log"\nexit 0\n' "$s" "$TMP" > "$FAKEBIN/$s"
    chmod +x "$FAKEBIN/$s"
done
export PATH="$FAKEBIN:$PATH"
export RIGGER_UNIT_PREFIX="rigger-test-$$-"

# The guard: if any of these resolves outside the fakebin, nothing below may run.
for s in $STUBS; do
    if [ "$(command -v "$s")" != "$FAKEBIN/$s" ]; then
        echo "FAIL guard: $s not stubbed"
        exit 1
    fi
done
ok "guard: every program that could reach the session is a stub"

# ── fake rigs ──────────────────────────────────────────────────────────────
mkdir -p "$TMP/rigs/alpha/hypr" "$TMP/rigs/alpha/kitty" "$TMP/rigs/alpha/foot" "$TMP/rigs/beta/hypr" "$TMP/rigs/beta/kitty"
: > "$TMP/rigs/alpha/hypr/hyprland.lua"
: > "$TMP/rigs/alpha/hypr/extra.conf"
: > "$TMP/rigs/beta/hypr/hyprland.lua"
printf 'alpha = %s/rigs/alpha\nbeta = %s/rigs/beta\n' "$TMP" "$TMP" > "$XDG_CONFIG_HOME/rigger/rigs.conf"

source "$REPO/lib/rigs.sh"
source "$REPO/lib/links.sh"

cfg="$XDG_CONFIG_HOME"
alpha="$TMP/rigs/alpha"; beta="$TMP/rigs/beta"
listing() { find "$cfg" -mindepth 1 -printf '%P -> %l\n' | LC_ALL=C sort; }
reset() { rm -rf "$cfg/hypr" "$cfg/kitty" "$cfg/foot" "$cfg"/*.pre-rig; rm -f "$(links_manifest)"; }
points_into() { [ -L "$1" ] && case "$(readlink "$1")" in "$2"/*) true ;; *) false ;; esac; }

# ── 1. apply on an empty config ────────────────────────────────────────────
echo "1. links_apply on an empty config"
reset
links_apply alpha
[ -L "$cfg/hypr/hyprland.lua" ] && [ "$(readlink -f "$cfg/hypr/hyprland.lua")" = "$(readlink -f "$(links_entry_target)")" ] \
    && ok "hyprland.lua is rigger's entry point" || bad "hyprland.lua does not resolve to the entry point"
points_into "$cfg/hypr/extra.conf" "$alpha" && ok "extra.conf links into alpha" || bad "extra.conf: $(readlink "$cfg/hypr/extra.conf" || echo none)"
points_into "$cfg/kitty" "$alpha" && ok "kitty links into alpha" || bad "kitty not linked into alpha"
points_into "$cfg/foot" "$alpha" && ok "foot links into alpha" || bad "foot not linked into alpha"
m="$(cat "$(links_manifest)")"
for l in "$cfg/hypr/hyprland.lua" "$cfg/hypr/extra.conf" "$cfg/kitty" "$cfg/foot"; do
    printf '%s\n' "$m" | grep -qxF "$l" && ok "manifest lists $l" || bad "manifest lacks $l"
done

# ── 2. a user's own directory is kept aside ────────────────────────────────
echo "2. a user's own kitty directory"
reset
mkdir -p "$cfg/kitty"; echo mine > "$cfg/kitty/kitty.conf"
links_apply alpha
[ "$(cat "$cfg/kitty.pre-rig/kitty.conf" 2>/dev/null)" = mine ] && ok "the user's file is intact in kitty.pre-rig" || bad "kitty.pre-rig lost the file"
points_into "$cfg/kitty" "$alpha" && ok "kitty now links into the rig" || bad "kitty not linked into the rig"

# ── 3. switching to another rig ────────────────────────────────────────────
echo "3. links_apply beta after alpha"
links_apply beta
[ ! -e "$cfg/foot" ] && [ ! -L "$cfg/foot" ] && ok "foot (alpha only) is gone" || bad "foot is still there"
[ ! -e "$cfg/hypr/extra.conf" ] && [ ! -L "$cfg/hypr/extra.conf" ] && ok "extra.conf (alpha only) is gone" || bad "extra.conf is still there"
points_into "$cfg/kitty" "$beta" && ok "kitty links into beta" || bad "kitty not linked into beta"
[ "$(cat "$cfg/kitty.pre-rig/kitty.conf" 2>/dev/null)" = mine ] && ok "kitty.pre-rig is still there" || bad "kitty.pre-rig vanished"
m="$(cat "$(links_manifest)")"
want="$(printf '%s\n%s\n' "$cfg/hypr/hyprland.lua" "$cfg/kitty")"
[ "$m" = "$want" ] && ok "manifest lists beta's links only" || bad "manifest: $m"

# ── 4. preflight refuses a clash and changes nothing ───────────────────────
echo "4. preflight with foot and foot.pre-rig both real"
reset
mkdir -p "$cfg/foot" "$cfg/foot.pre-rig"
before="$(listing)"
if links_preflight alpha 2>"$TMP/pf.err"; then bad "preflight accepted the clash"; else ok "preflight refuses"; fi
grep -q "foot" "$TMP/pf.err" && ok "the refusal names foot" || bad "refusal does not name foot: $(cat "$TMP/pf.err")"
if links_apply alpha 2>/dev/null; then bad "links_apply went ahead"; else ok "links_apply refuses"; fi
[ "$(listing)" = "$before" ] && ok "nothing on disk changed" || bad "the listing changed"

# ── 5. release gives everything back ───────────────────────────────────────
echo "5. links_release_all"
reset
mkdir -p "$cfg/hypr" "$cfg/kitty"; echo h > "$cfg/hypr/own.conf"; echo k > "$cfg/kitty/own.conf"
links_apply alpha
[ "$(cat "$cfg/hypr.pre-rig/own.conf" 2>/dev/null)" = h ] && ok "the user's hypr became hypr.pre-rig" || bad "hypr.pre-rig missing"
links_release_all
[ "$(cat "$cfg/hypr/own.conf" 2>/dev/null)" = h ] && ok "hypr is back with its file" || bad "hypr not restored"
[ ! -e "$cfg/hypr.pre-rig" ] && ok "hypr.pre-rig is gone" || bad "hypr.pre-rig remains"
[ "$(cat "$cfg/kitty/own.conf" 2>/dev/null)" = k ] && [ ! -L "$cfg/kitty" ] && ok "kitty is back as the user's own" || bad "kitty not restored"
left="$(find "$cfg" -type l ! -path "$cfg/rigger/*" | wc -l)"
[ "$left" -eq 0 ] && ok "no rig links remain" || bad "$left symlinks remain"
[ ! -s "$(links_manifest)" ] && ok "the manifest is empty" || bad "the manifest is not empty"

# ── the real home was never touched ────────────────────────────────────────
[ "$(real_snapshot)" = "$BEFORE" ] && ok "the real ~/.config is unchanged" || bad "the real ~/.config changed"

[ "$failed" -eq 0 ] && echo "links: all ok" || { echo "links: FAILED"; exit 1; }
