#!/usr/bin/env bash
# lib/links.sh — what a rig hands over to ~/.config, and how it's taken back.
#
# The rules this pins down:
#   * ~/.config/hypr belongs to rigger: its hyprland.lua is rigger's entry point,
#     and everything else in it is a symlink into the rig's hypr directory;
#   * the other directories next to the rig's hypr go to ~/.config as they are;
#   * whatever was there before the switcher moves to <name>.pre-rig and comes
#     back when a rig doesn't take that place;
#   * a switch removes the previous set by a manifest, so a rig dropped from the
#     registry doesn't leave its links behind;
#   * the whole thing is checked BEFORE anything changes: an occupied backup means
#     refusing without touching a single file.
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
CFG="$XDG_CONFIG_HOME"
RIGS="$TMP/rigs"

# alpha keeps its config at the top level and hands over kitty;
# beta keeps everything inside .config, like a dotfiles repo, and hands over fish.
mkdir -p "$RIGS/alpha/hypr/scripts" "$RIGS/alpha/kitty" \
         "$RIGS/beta/.config/hypr" "$RIGS/beta/.config/fish" \
         "$CFG/rigger"
echo '-- alpha' > "$RIGS/alpha/hypr/hyprland.lua"
echo 'alpha'    > "$RIGS/alpha/hypr/variables.lua"
echo 'alpha'    > "$RIGS/alpha/kitty/kitty.conf"
echo '-- beta'  > "$RIGS/beta/.config/hypr/hyprland.lua"
echo 'beta'     > "$RIGS/beta/.config/fish/config.fish"

cat > "$CFG/rigger/rigs.conf" <<EOF
rigs = $RIGS
EOF

source "$REPO/lib/rigs.sh"
source "$REPO/lib/links.sh"

# ── the plan says what would be created, before anything is ────────────────
plan="$(links_plan alpha)"
if grep -q $'\t'"$CFG/hypr/variables.lua"$ <<<"$plan"; then
    ok "plan: the rig's hypr files are linked one by one"
else
    bad "plan: hypr/variables.lua isn't in the plan: $plan"
fi
if grep -q "$RIGS/alpha/kitty"$'\t'"$CFG/kitty" <<<"$plan"; then
    ok "plan: the directories next to hypr go to ~/.config"
else
    bad "plan: kitty isn't in the plan: $plan"
fi
if grep -q $'\t'"$CFG/hypr/hyprland.lua"$ <<<"$plan"; then
    bad "plan: the rig's hyprland.lua must not be linked — that place is rigger's"
else
    ok "plan: hyprland.lua stays rigger's own"
fi

# ── applying it ────────────────────────────────────────────────────────────
mkdir -p "$CFG/kitty"
echo mine > "$CFG/kitty/kitty.conf"

links_apply alpha >/dev/null 2>&1

[[ -L "$CFG/hypr/variables.lua" && "$(readlink -f "$CFG/hypr/variables.lua")" == "$RIGS/alpha/hypr/variables.lua" ]] \
    && ok "apply: hypr files point into the rig" \
    || bad "apply: ~/.config/hypr/variables.lua doesn't point into the rig"
[[ -d "$CFG/hypr" && ! -L "$CFG/hypr" ]] \
    && ok "apply: ~/.config/hypr is rigger's own directory" \
    || bad "apply: ~/.config/hypr is not a real directory"
[[ -L "$CFG/kitty" && "$(readlink -f "$CFG/kitty")" == "$RIGS/alpha/kitty" ]] \
    && ok "apply: kitty points into the rig" \
    || bad "apply: ~/.config/kitty doesn't point into the rig"
[[ "$(cat "$CFG/kitty.pre-rig/kitty.conf" 2>/dev/null)" == mine ]] \
    && ok "apply: the user's kitty is kept in kitty.pre-rig" \
    || bad "apply: the user's kitty was lost"

# ── switching to a rig with a different layout ─────────────────────────────
links_apply beta >/dev/null 2>&1

[[ -L "$CFG/hypr/hyprland.lua" || -f "$CFG/hypr/hyprland.lua" ]] \
    && ok "switch: rigger's entry point is still in place" \
    || bad "switch: ~/.config/hypr/hyprland.lua disappeared"
[[ ! -e "$CFG/hypr/variables.lua" ]] \
    && ok "switch: the previous rig's hypr files are gone" \
    || bad "switch: variables.lua from alpha is still there"
[[ -L "$CFG/fish" && "$(readlink -f "$CFG/fish")" == "$RIGS/beta/.config/fish" ]] \
    && ok "switch: beta's fish is linked from its .config" \
    || bad "switch: ~/.config/fish doesn't point into beta"
[[ ! -L "$CFG/kitty" && "$(cat "$CFG/kitty/kitty.conf" 2>/dev/null)" == mine ]] \
    && ok "switch: beta has no kitty — the user's own came back" \
    || bad "switch: the user's kitty didn't come back"

# ── the preflight refuses on an occupied backup and changes nothing ────────
rm -rf "$CFG/fish" "$CFG/kitty" "$CFG/kitty.pre-rig"
mkdir -p "$CFG/kitty" "$CFG/kitty.pre-rig"
echo second > "$CFG/kitty/kitty.conf"
echo first  > "$CFG/kitty.pre-rig/kitty.conf"

if links_preflight alpha >/dev/null 2>&1; then
    bad "preflight: an occupied backup must be refused"
else
    ok "preflight: an occupied backup is refused"
fi
[[ "$(cat "$CFG/kitty/kitty.conf")" == second && "$(cat "$CFG/kitty.pre-rig/kitty.conf")" == first ]] \
    && ok "preflight: nothing was touched" \
    || bad "preflight: the files changed despite the refusal"

# ── uninstall puts everything back ─────────────────────────────────────────
rm -rf "$CFG/kitty" "$CFG/kitty.pre-rig"
mkdir -p "$CFG/kitty"
echo mine > "$CFG/kitty/kitty.conf"
links_apply alpha >/dev/null 2>&1
links_release_all >/dev/null 2>&1

[[ ! -L "$CFG/kitty" && "$(cat "$CFG/kitty/kitty.conf" 2>/dev/null)" == mine ]] \
    && ok "release: the user's kitty is back where it was" \
    || bad "release: the user's kitty didn't come back"
[[ ! -e "$CFG/hypr/variables.lua" ]] \
    && ok "release: the rig's hypr files are unlinked" \
    || bad "release: hypr files are still linked"

# ── an install over the old layout can be undone ───────────────────────────
#
# Before rigger owned ~/.config/hypr, that path was a symlink straight at the
# active rig. A symlink can't be moved into a backup directory, so where it
# pointed has to be written down — otherwise uninstall has nothing to put back.
rm -rf "$CFG/hypr" "$CFG/hypr.pre-rig"
ln -sfn "$RIGS/alpha/hypr" "$CFG/hypr"

links_apply alpha >/dev/null 2>&1
[[ -d "$CFG/hypr" && ! -L "$CFG/hypr" ]] \
    && ok "old layout: the symlink gave way to rigger's directory" \
    || bad "old layout: ~/.config/hypr is still a symlink"

links_release_all >/dev/null 2>&1
[[ -L "$CFG/hypr" && "$(readlink "$CFG/hypr")" == "$RIGS/alpha/hypr" ]] \
    && ok "old layout: uninstall puts the original symlink back" \
    || bad "old layout: the symlink wasn't restored (now: $(ls -ld "$CFG/hypr" 2>/dev/null))"

exit $failed
