#!/usr/bin/env bash
# The prelude substituting a rig's combos at bind time (.config/hypr-shared/rigbinds.lua).
#
# A shell test rather than a lua one because the remap table is found through
# XDG_CONFIG_HOME and lua has no os.setenv. The sandbox is the whole point: a test
# that read the real ~/.config/rigger would be a test that depends on the machine
# it runs on.
#
# Spec: docs/design/2026-09-12-surfaces-rework-design.md
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

mkdir -p "$TMP/config/rigger/rigs/alpha"

run() {
    XDG_CONFIG_HOME="$TMP/config" lua -e "
        package.path = '$REPO/lib/?.lua;$REPO/.config/hypr-shared/?.lua;' .. package.path
        local hl_stub = require('hl_stub')
        local hl, live = hl_stub.new()
        _G.hl = hl
        _G.__rig = nil
        dofile('$REPO/.config/hypr-shared/rigbinds.lua')
        local rig = _G.__rig
        $1
    "
}

failed=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; failed=1; }

check() { # <name> <lua> <expected stdout>
    local got
    got="$(run "$2" 2>&1)"
    if [[ "$got" == "$3" ]]; then ok "$1"; else bad "$1: got [$got], want [$3]"; fi
}

table() { printf '%s\n' "$@" > "$TMP/config/rigger/rigs/alpha/binds"; }

# A module of the RIG's own, named like one of ours. Plausible in somebody else's
# Hyprland config — `contract`, `entry` and `groupbar` are all ordinary names — and
# rigger is a tool for other people's rigs.
mkdir -p "$TMP/rigmods"
cat > "$TMP/rigmods/contract.lua" <<'EOF'
return { MARKER = "rig", normalize = function(s) return "RIG-" .. tostring(s) end }
EOF

# ── the substitution ────────────────────────────────────────────────────────
table 'SUPER + F = SUPER + SHIFT + F'
check "a remapped bind lands on the new combo" '
    rig.own("alpha", function() hl.bind("SUPER + F", "fullscreen") end)
    print(live[1].keys)
' "SUPER + SHIFT + F"

table 'mod+F = SHIFT + SUPER + F'
check "the rule matches however the rig spelled the combo" '
    rig.own("alpha", function() hl.bind("SUPER+F", "fullscreen") end)
    print(live[1].keys)
' "SUPER + SHIFT + F"

table 'SUPER + T = -'
check "a dropped bind is never created" '
    rig.own("alpha", function() hl.bind("SUPER + T", "term") end)
    print(#live)
' "0"

table 'SUPER + T = -'
check "a dropped bind is not counted as owned" '
    rig.own("alpha", function() hl.bind("SUPER + T", "term") end)
    print(rig.count("alpha"))
' "0"

table 'SUPER + F = SUPER + SHIFT + F'
check "a combo with no rule is bound as written" '
    rig.own("alpha", function() hl.bind("SUPER + Q", "close") end)
    print(live[1].keys)
' "SUPER + Q"

table 'SUPER + F = SUPER + SHIFT + F'
check "another rig gets no rules of its own" '
    rig.own("beta", function() hl.bind("SUPER + F", "fullscreen") end)
    print(live[1].keys)
' "SUPER + F"

table 'SUPER + SHIFT + D = SUPER + X'
check "the contract set is never remapped" '
    rig.own("shared", function() hl.bind("SUPER + SHIFT + D", "menu") end)
    print(live[1].keys)
' "SUPER + SHIFT + D"

check "no table at all changes nothing" '
    rig.own("gamma", function() hl.bind("SUPER + F", "fullscreen") end)
    print(live[1].keys)
' "SUPER + F"

# ── the rig's config load is not interfered with ────────────────────────────
#
# load_rules() runs from __rig.begin(), the rig's SECOND line, so anything it does
# to the global module state is done to the whole rig config load that follows.
table 'SUPER + F = SUPER + SHIFT + F'
check "reading the table leaves package.path alone" '
    local before = package.path
    rig.begin("alpha")
    print(package.path == before and "unchanged" or "changed")
' "unchanged"

table 'SUPER + F = SUPER + SHIFT + F'
check "the rig keeps its own modules, whatever they are called" '
    package.path = "'"$TMP"'/rigmods/?.lua;" .. package.path
    local before = require("contract").MARKER
    rig.begin("alpha")
    -- The rig requires its modules AFTER begin() and gets them fresh: the entry
    -- point resets package.loaded before handing over.
    package.loaded["contract"] = nil
    print(tostring(before) .. " " .. tostring(require("contract").MARKER))
' "rig rig"

# ── the report ──────────────────────────────────────────────────────────────
table 'SUPER + F = SUPER + SHIFT + F'
check "a rule that matched is reported as applied" '
    rig.own("alpha", function() hl.bind("SUPER + F", "fullscreen") end)
    print(tostring(rig.remaps("alpha")[1].applied))
' "true"

table 'SUPER + NOSUCH = SUPER + X'
check "a rule that never matched is reported as orphaned" '
    rig.own("alpha", function() hl.bind("SUPER + F", "fullscreen") end)
    local r = rig.remaps("alpha")[1]
    print(r.from .. " " .. tostring(r.applied))
' "SUPER + NOSUCH false"

check "an owner with no table reports nothing" '
    print(#rig.remaps("gamma"))
' "0"

# ── nothing may cost a bind ─────────────────────────────────────────────────
printf 'this is not a rule\n' > "$TMP/config/rigger/rigs/alpha/binds"
check "a table that does not parse leaves the keys alone" '
    rig.own("alpha", function() hl.bind("SUPER + F", "fullscreen") end)
    print(live[1].keys)
' "SUPER + F"

# ── unbind follows the same table ───────────────────────────────────────────
#
# A rig removes a conflicting combo before binding its own, naming it the way its
# own config spells it. If only bind were remapped, the removal would miss and
# both binds would fire.
table 'SUPER + F = SUPER + SHIFT + F'
check "unbind by the original combo removes the remapped bind" '
    rig.begin("alpha")
    hl.bind("SUPER + F", "fullscreen")
    hl.unbind("SUPER + F")
    print(#live)
' "0"

table 'SUPER + F = SUPER + SHIFT + F'
check "unbind strikes the entry off the registry too" '
    rig.begin("alpha")
    hl.bind("SUPER + F", "fullscreen")
    hl.unbind("SUPER + F")
    print(rig.count("alpha"))
' "0"

table 'SUPER + T = -'
check "unbinding a dropped combo still removes whatever else holds it" '
    rig.own("beta", function() hl.bind("SUPER + T", "term") end)
    rig.begin("alpha")
    hl.unbind("SUPER + T")
    print(#live)
' "0"

# The rule belongs to the owner binds are being attributed to, and to no one
# else. A session holds several rigs' tables at once, and a removal that reached
# for another rig's rule would substitute a combo nothing is bound to — leaving
# the bind it meant to remove alive.
table 'SUPER + F = SUPER + SHIFT + F'
check "another owner's unbind does not borrow this rig's rule" '
    rig.begin("alpha")
    hl.bind("SUPER + F", "fullscreen")
    rig.begin("beta")
    hl.unbind("SUPER + F")
    print(#live)
' "1"

# An unbind alone moved nothing: end4 removes 13 conflicting combos up front, and a
# rule for one of them would report as applied while the key it names was never
# bound anywhere. "applied" is the one signal the orphan report leans on.
table 'SUPER + F = SUPER + SHIFT + F'
check "an unbind alone does not mark the rule applied" '
    rig.begin("alpha")
    hl.unbind("SUPER + F")
    print(tostring(rig.remaps("alpha")[1].applied))
' "false"

table 'SUPER + F = SUPER + SHIFT + F'
check "a bind still marks it applied when an unbind follows" '
    rig.begin("alpha")
    hl.bind("SUPER + F", "fullscreen")
    hl.unbind("SUPER + F")
    print(tostring(rig.remaps("alpha")[1].applied))
' "true"

exit $failed
