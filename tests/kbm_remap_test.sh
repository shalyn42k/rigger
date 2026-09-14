#!/usr/bin/env bash
# bin/kbm remap — a rig's own keys, moved without touching the rig.
#
# The surface talks to rigger through commands, so this is the contract the UI is
# written against: what it prints, what it refuses, what it exits with.
#
# There is no test-only override for the table's path: `rigremap.set`/`clear`
# default to the rig's real, resolved location, and `rigremap.list` has no path
# parameter at all — it always loads the rig and reads from there. So isolation
# comes entirely from the shadow below (XDG_CONFIG_HOME points into a sandbox,
# never at the real ~/.config/rigger); TABLE is just where that resolves to, kept
# here so the test can inspect and reset it between cases.
#
# Spec: docs/design/2026-09-12-surfaces-rework-design.md
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
KBM="$REPO/bin/kbm"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

failed=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; failed=1; }

# `kbm remap <rig>` and the conflict warning both LOAD the rig, so the prelude
# they read has to be this checkout's rather than the installed one.
source "$REPO/tests/shadow_home.sh"
SHADOW="$(mktemp -d)"
trap 'rm -rf "$TMP" "$SHADOW"' EXIT
shadow_home "$SHADOW" "$REPO/.config/hypr-shared"

# The rig has to be one the registry really knows: the commands ask it where the
# rig lives, and inventing a name here would only test the error path.
rig="$(lua -e "package.path='$REPO/lib/?.lua;'..package.path
               local l = require('rigs').list()
               print(l[1] and l[1].name or '')")"
if [[ -z "$rig" ]]; then
    echo "  skip  no rigs declared in the registry"
    exit 0
fi

# Where `set`/`clear`/`list` all resolve to for this rig under the shadow — asked
# from the library itself rather than reassembled here, so it can't drift from
# what remap.lua actually computes.
TABLE="$(lua -e "package.path='$REPO/lib/?.lua;$REPO/.config/hypr-shared/?.lua;'..package.path
                 print(require('rigremap').path('$rig'))")"

fresh() { rm -f "$TABLE"; }

# Three combos for the conflict cases, read out of the rig rather than written
# down here: which combos a rig has is the rig's business and changes with it.
#
#   own1, own2 — two binds the rig itself makes, so a move really moves something
#                and a target really is held by something else
#   free       — a combo nothing in the rig holds
#
# An empty field means the rig couldn't supply one; the case below says so rather
# than asserting against nothing.
IFS='|' read -r own1 own2 free <<<"$(lua -e "
package.path = '$REPO/lib/?.lua;$REPO/.config/hypr-shared/?.lua;' .. package.path
local rigload, combo = require('rigload'), require('combo')
local rig = '$rig'
local held, own = {}, {}
for _, b in ipairs(rigload.load(rig)) do
    local k = combo.normalize(b.keys)
    if not held[k] then
        held[k] = true
        -- The rig's OWN binds only: 'shared' is the contract, which the prelude
        -- refuses to remap, so a rule keyed on one would never apply.
        if b.owner == rig then own[#own + 1] = k end
    end
end
-- Tried in order rather than assumed free: a rig is allowed to bind anything.
local free
for _, k in ipairs({
    'SUPER + CTRL + ALT + SHIFT + F13',
    'SUPER + CTRL + ALT + SHIFT + F14',
    'SUPER + CTRL + ALT + SHIFT + F15',
}) do
    if not held[combo.normalize(k)] then free = k; break end
end
print(table.concat({ own[1] or '', own[2] or '', free or '' }, '|'))
")"

# A rig nobody has ever remapped is the common case, not an edge one: every rig
# starts out this way. The listing has to say "nothing to show", not fail.
fresh
if out="$("$KBM" remap "$rig" 2>&1)"; then
    if [[ -z "$out" ]]; then
        ok "a rig with no remap table lists nothing"
    else
        bad "expected an empty listing, got: $out"
    fi
else
    bad "listing a rig with no table exited non-zero"
fi

fresh
if "$KBM" remap "$rig" "SUPER + F" "SUPER + SHIFT + F" >/dev/null 2>&1; then
    if grep -qx 'SUPER + F = SUPER + SHIFT + F' "$TABLE"; then
        ok "remap writes the rule"
    else
        bad "the rule isn't in the file: $(cat "$TABLE")"
    fi
else
    bad "remap exited non-zero"
fi

fresh
"$KBM" remap "$rig" "SUPER + F" "SUPER + SHIFT + F" >/dev/null 2>&1
out="$("$KBM" remap "$rig" 2>&1)"
if [[ "$out" == *"SUPER + F"*"SUPER + SHIFT + F"* ]]; then
    ok "the listing shows a rule that was just written"
else
    bad "the listing printed: $out"
fi

fresh
"$KBM" remap "$rig" "SUPER + NOSUCHKEY" "SUPER + F12" >/dev/null 2>&1
out="$("$KBM" remap "$rig" 2>&1)"
if [[ "$out" == *"orphan"* ]]; then
    ok "a rule that matched no bind is listed as orphaned"
else
    bad "an orphaned rule isn't marked: $out"
fi

fresh
"$KBM" remap "$rig" "SUPER + F" "SUPER + SHIFT + F" >/dev/null 2>&1
if "$KBM" unremap "$rig" "SUPER + F" >/dev/null 2>&1; then
    if ! grep -q 'SUPER + F' "$TABLE"; then
        ok "unremap forgets the rule"
    else
        bad "unremap left: $(cat "$TABLE")"
    fi
else
    bad "unremap exited non-zero"
fi

fresh
if "$KBM" remap "$rig" "SUPER + F" "SUPER + SHIFT + D" >/dev/null 2>&1; then
    bad "taking the switcher combo must fail"
else
    ok "taking the switcher combo fails with a non-zero code"
fi

fresh
if "$KBM" remap "no-such-rig" "SUPER + F" "SUPER + G" >/dev/null 2>&1; then
    bad "an undeclared rig must fail"
else
    ok "an undeclared rig fails with a non-zero code"
fi

# A conflict is a warning on stderr, not a refusal: the contract loads last and
# wins, so the rig's action silently disappears — that has to be said out loud,
# not decided for the user.
fresh
taken="$("$REPO/bin/rigbinds-dump" "$rig" 2>/dev/null \
    | grep -o '"keys":"[^"]*"' | head -1 | sed 's/"keys":"//; s/"$//')"
if [[ -n "$taken" ]]; then
    err="$("$KBM" remap "$rig" "SUPER + NOSUCHKEY" "$taken" 2>&1 >/dev/null)"
    if [[ "$err" == *"warning"* ]]; then
        ok "remapping onto a taken combo warns"
    else
        bad "no warning for a taken combo: $err"
    fi
else
    bad "couldn't read a combo out of the dump to test the conflict with"
fi

# Every ordinary move used to report a conflict with itself. The conflict was
# measured AFTER the rule had been written, so the table on disk was already in
# effect and the just-moved bind was found sitting on its own target — the warning
# named the dispatcher of the very bind being moved. A signal that fires on every
# successful move is a signal the user learns to ignore.
fresh
if [[ -n "$own1" && -n "$free" ]]; then
    err="$("$KBM" remap "$rig" "$own1" "$free" 2>&1 >/dev/null)"
    if [[ "$err" != *"warning"* ]]; then
        ok "moving onto a free combo warns about nothing"
    else
        bad "a move onto a free combo reported a conflict with itself: $err"
    fi
else
    bad "couldn't find one of the rig's own binds and a free combo to move it onto"
fi

# ...and the warning still has to fire when something ELSE really holds the
# target. That is the whole point of it: hl.bind stacks, so both binds would fire.
fresh
if [[ -n "$own1" && -n "$own2" ]]; then
    err="$("$KBM" remap "$rig" "$own1" "$own2" 2>&1 >/dev/null)"
    if [[ "$err" == *"warning"* ]]; then
        ok "moving onto a combo the rig really holds still warns"
    else
        bad "no warning for a combo another of the rig's binds holds: $err"
    fi
else
    bad "the rig has fewer than two binds of its own to test the conflict with"
fi

# A table that doesn't parse is refused by the prelude WHOLE and in silence —
# nothing there may cost a bind. Swallowed at this edge too, one typo would list
# nothing at all for a file whose every rule has silently reverted, and the only
# way to find out would be to attempt an edit.
fresh
mkdir -p "$(dirname "$TABLE")"
printf 'this is not a rule\n' > "$TABLE"
if out="$("$KBM" remap "$rig" 2>&1)"; then
    bad "a table that doesn't parse listed cleanly: $out"
elif [[ "$out" == *"not a rule"* && "$out" == *"in effect"* ]]; then
    ok "a table that doesn't parse is named, and so is what it costs"
else
    bad "the parse error isn't reported: $out"
fi

# A rig that failed to load gives no rules and no orphan marks — which reads
# exactly like "this rig has none".
fresh
mkdir -p "$TMP/rigs/broken/hypr"
printf 'error("keybinds.lua: attempt to index a nil value")\n' \
    > "$TMP/rigs/broken/hypr/hyprland.lua"
printf 'broken = %s/rigs/broken\n' "$TMP" >> "$XDG_CONFIG_HOME/rigger/rigs.conf"
if out="$("$KBM" remap broken 2>&1)"; then
    bad "a rig that failed to load listed as though it were fine: $out"
elif [[ "$out" == *"failed to load"* ]]; then
    ok "a rig that failed to load is reported, not read as 'no rules'"
else
    bad "the load failure isn't reported: $out"
fi

# `kbm reload` re-reads the config through hyprctl. Nothing here can drive a real
# compositor, but the one branch that doesn't need one — hyprctl missing — has to
# fail loudly rather than claim success. A PATH with no hyprctl in it is enough to
# force that branch, so long as `bin/kbm` itself can still run: give it just the
# handful of tools its own startup needs (bash as the interpreter, dirname and
# readlink to locate the repo), and leave hyprctl out.
BINDIR="$TMP/bin"
mkdir -p "$BINDIR"
for tool in bash dirname readlink; do
    ln -sf "$(command -v "$tool")" "$BINDIR/$tool"
done
if err="$(PATH="$BINDIR" "$KBM" reload 2>&1)"; then
    bad "reload without hyprctl must fail"
elif [[ "$err" == *"hyprctl"* ]]; then
    ok "reload without hyprctl fails and says so"
else
    bad "reload failed for the wrong reason: $err"
fi

exit $failed
