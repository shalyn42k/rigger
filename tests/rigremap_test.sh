#!/usr/bin/env bash
# lib/rigremap.lua — editing a rig's remap table.
#
# The table is read at config load, so a broken one costs keys. Everything here is
# about refusing a bad edit BEFORE it reaches the file, the same way lib/kbm.lua
# guards the contract.
#
# A shell test because the table is found through XDG_CONFIG_HOME, and lua has no
# os.setenv. The sandbox is the point: nothing here may touch the real config.
#
# Spec: docs/design/2026-09-12-surfaces-rework-design.md
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

TABLE="$TMP/binds"

# A fixture rig in a sandbox registry. The name has to be one the registry really
# knows: set() refuses a rig it can't find, which is what makes `kbm remap
# no-such-rig` fail in Task 6. A folder is a rig when a Hyprland config is found
# in it, so an empty hyprland.lua is enough — nothing here LOADS the rig.
mkdir -p "$TMP/rigs/alpha/hypr" "$TMP/xdg/rigger"
: > "$TMP/rigs/alpha/hypr/hyprland.lua"
printf 'alpha = %s/rigs/alpha\n' "$TMP" > "$TMP/xdg/rigger/rigs.conf"
export XDG_CONFIG_HOME="$TMP/xdg"

run() {
    lua -e "
        package.path = '$REPO/lib/?.lua;$REPO/.config/hypr-shared/?.lua;' .. package.path
        local rigremap = require('rigremap')
        local TABLE = '$TABLE'
        $1
    " 2>&1
}

failed=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; failed=1; }

fresh() { rm -f "$TABLE"; }

# ── writing ─────────────────────────────────────────────────────────────────
fresh
run 'rigremap.set("alpha", "mod+F", "SHIFT + SUPER + F", TABLE)' >/dev/null
if grep -qx 'SUPER + F = SUPER + SHIFT + F' "$TABLE"; then
    ok "set writes a normalized rule"
else
    bad "set wrote: $(cat "$TABLE" 2>&1)"
fi

fresh
run 'rigremap.set("alpha", "SUPER + T", "-", TABLE)' >/dev/null
if grep -qx 'SUPER + T = -' "$TABLE"; then
    ok "a dash is written through as a drop"
else
    bad "the drop wasn't written: $(cat "$TABLE" 2>&1)"
fi

fresh
run 'rigremap.set("alpha", "SUPER + F", "SUPER + G", TABLE)' >/dev/null
run 'rigremap.set("alpha", "SUPER + F", "SUPER + H", TABLE)' >/dev/null
if [[ "$(grep -c '^SUPER + F' "$TABLE")" == "1" ]] && grep -qx 'SUPER + F = SUPER + H' "$TABLE"; then
    ok "setting the same combo twice replaces the rule, it doesn't stack"
else
    bad "the rule stacked: $(cat "$TABLE")"
fi

fresh
run 'rigremap.set("alpha", "SUPER + F", "SUPER + G", TABLE)' >/dev/null
run 'rigremap.clear("alpha", "mod + F", TABLE)' >/dev/null
if ! grep -q 'SUPER + F' "$TABLE"; then
    ok "clear forgets the rule, matching however it was spelled"
else
    bad "clear left: $(cat "$TABLE")"
fi

# ── refusals ────────────────────────────────────────────────────────────────
fresh
out="$(run 'rigremap.set("alpha", "SUPER + F", "SUPER + F", TABLE)')"
if [[ "$out" == *"already"* || "$out" == *"nothing"* ]]; then
    ok "moving a combo onto itself is refused"
else
    bad "a no-op rule was accepted: $out"
fi

fresh
out="$(run 'rigremap.set("alpha", "SUPER + F", "SUPER + SHIFT + D", TABLE)')"
if [[ "$out" == *"SUPER + SHIFT + D"* ]]; then
    ok "taking the switcher combo is refused"
else
    bad "the way out was taken: $out"
fi

fresh
out="$(run 'rigremap.set("alpha", "SUPER + F", "SUPER + SHIFT + B", TABLE)')"
if [[ "$out" == *"SUPER + SHIFT + B"* ]]; then
    ok "taking the settings combo is refused"
else
    bad "the settings surface was taken: $out"
fi

fresh
out="$(run 'rigremap.set("alpha", "", "SUPER + G", TABLE)')"
if [[ -n "$out" ]]; then
    ok "an empty combo to move is refused"
else
    bad "an empty combo to move was accepted"
fi

fresh
out="$(run 'rigremap.set("alpha", "SUPER + F", "", TABLE)')"
if [[ -n "$out" && ! -f "$TABLE" ]]; then
    ok "an empty combo to move onto is refused, and nothing is written"
else
    bad "an empty target was accepted: $out"
fi

# A drop has to leave the entry's target genuinely absent, not the string "-":
# everything downstream is entitled to read `to == nil` as "this bind goes away".
fresh
out="$(run 'local _, to = rigremap.set("alpha", "SUPER + T", "-", TABLE)
            print(to == nil and "nil" or tostring(to))')"
if [[ "$out" == "nil" ]]; then
    ok "a drop leaves no target on the entry"
else
    bad "a drop left target = $out"
fi

# The registry is the only thing that knows a rig exists, and an undeclared rig is
# a typo — it has to be loud here, because this is where the CLI's non-zero exit
# comes from.
fresh
out="$(run 'rigremap.set("no-such-rig", "SUPER + F", "SUPER + G", TABLE)')"
if [[ -n "$out" && ! -f "$TABLE" ]]; then
    ok "an undeclared rig is refused and nothing is written"
else
    bad "an undeclared rig was accepted: $out"
fi

# The rules a load saw, and whether the load happened at all. A rig that died
# halfway reports no rules and no orphan marks, which is indistinguishable from a
# rig that simply has none — so the error has to come back with them.
mkdir -p "$TMP/rigs/broken/hypr"
printf 'error("keybinds.lua: attempt to index a nil value")\n' \
    > "$TMP/rigs/broken/hypr/hyprland.lua"
printf 'broken = %s/rigs/broken\n' "$TMP" >> "$TMP/xdg/rigger/rigs.conf"
out="$(run 'local entries, err = rigremap.list("broken")
            print((err and "err" or "no-err") .. " " .. #entries)')"
if [[ "$out" == "err 0" ]]; then
    ok "list hands back the load error next to the rules"
else
    bad "list swallowed the load error: $out"
fi

# A broken table must not be made worse by an edit on top of it.
printf 'nonsense\n' > "$TABLE"
out="$(run 'rigremap.set("alpha", "SUPER + F", "SUPER + G", TABLE)')"
if [[ -n "$out" ]] && grep -qx 'nonsense' "$TABLE"; then
    ok "an edit on top of an unreadable table is refused and changes nothing"
else
    bad "the broken table was overwritten: $(cat "$TABLE")"
fi

exit $failed
