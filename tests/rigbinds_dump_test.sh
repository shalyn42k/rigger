#!/usr/bin/env bash
# bin/rigbinds-dump — a rig's binds as JSON.
#
# We check more than "the command ran": a table of a hundred rows with empty
# dispatchers would run too. So we separately look at whether the "what it does"
# column is filled in and whether a contract action is recognized by the rigdo call.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DUMP="$REPO/bin/rigbinds-dump"

# A rig opens the prelude through $HOME by absolute path, which on this machine is
# the INSTALLED rigger — a different checkout. Everything below has to read the
# prelude in THIS tree, or it tests a file nobody is changing.
source "$REPO/tests/shadow_home.sh"
SHADOW="$(mktemp -d)"
trap 'rm -rf "$SHADOW"' EXIT
shadow_home "$SHADOW" "$REPO/.config/hypr-shared"

if (( ! RIGS_CONF_COPIED )); then
    echo "  skip  no ~/.config/rigger/rigs.conf — nothing to read a rig out of"
    exit 0
fi

failed=0
ok()   { echo "  ok   $1"; }
bad()  { echo "  FAIL $1"; failed=1; }

for rig in caelestia serpantinum; do
    out="$("$DUMP" "$rig" 2>/dev/null)"

    if [[ "$out" == *"\"rig\":\"$rig\""* ]]; then
        ok "$rig: the rig name is in the output"
    else
        bad "$rig: the rig name isn't in the output"
    fi

    if [[ "$out" == *'"partial":null'* ]]; then
        ok "$rig: the set loaded completely"
    else
        bad "$rig: the set loaded partially"
    fi

    n="$(grep -o '"keys":' <<<"$out" | wc -l)"
    if (( n > 20 )); then
        ok "$rig: more than twenty binds ($n)"
    else
        bad "$rig: only $n binds"
    fi

    # The switcher is a contract bind owned by shared in both rigs.
    if [[ "$out" == *'"keys":"SUPER + SHIFT + D"'* ]]; then
        ok "$rig: SUPER + SHIFT + D is there"
    else
        bad "$rig: SUPER + SHIFT + D not found"
    fi

    # A contract action is recognized by the rigdo call, not by the combo: the rig
    # may have overridden the combo, but the call is the action.
    if [[ "$out" == *'"action":"launcher"'* && "$out" == *'rigdo launcher'* ]]; then
        ok "$rig: launcher is recognized as a contract action"
    else
        bad "$rig: launcher isn't recognized"
    fi

    # An empty "what it does" column is the main way to pass the test and stay useless.
    if grep -q '"dispatcher":null' <<<"$out"; then
        bad "$rig: some binds have an empty dispatcher"
    else
        ok "$rig: every bind has a dispatcher"
    fi

    if grep -q '"dispatcher":"<hl\.' <<<"$out"; then
        bad "$rig: the dispatchers are still stub placeholders"
    else
        ok "$rig: the dispatchers are expanded, not <hl.*>"
    fi
done

if "$DUMP" no-such-rig >/dev/null 2>&1; then
    bad "a nonexistent rig must fail"
else
    ok "a nonexistent rig fails with a non-zero code"
fi

if "$DUMP" >/dev/null 2>&1; then
    bad "no argument must fail"
else
    ok "no argument fails"
fi

# ── the remap table in the output ───────────────────────────────────────────
#
# A rig with no table still has to carry the key: a missing "remaps" reads as
# "this dump is from an older rigger", and the surface can't tell that apart from
# "no rules" unless we say so.
out="$("$DUMP" caelestia 2>/dev/null)"
if [[ "$out" == *'"remaps":'* ]]; then
    ok "the dump carries a remaps key"
else
    bad "the dump has no remaps key"
fi

# A rule the rig has no bind for is ORPHANED — upstream moved its default, and
# saying nothing would leave the person pressing a key that was never bound.
#
# The table goes into the sandbox XDG_CONFIG_HOME the shadow already exported, so
# nothing is written outside the test's own directory.
mkdir -p "$XDG_CONFIG_HOME/rigger/rigs/caelestia"
printf 'SUPER + NOSUCHKEY = SUPER + F12\n' > "$XDG_CONFIG_HOME/rigger/rigs/caelestia/binds"

out="$("$DUMP" caelestia 2>/dev/null)"
if [[ "$out" == *'"from":"SUPER + NOSUCHKEY"'* && "$out" == *'"applied":false'* ]]; then
    ok "a rule that matched nothing is reported as not applied"
else
    bad "an orphaned rule isn't reported: $(grep -o '"remaps":\[[^]]*\]' <<<"$out")"
fi

if [[ "$out" == *'"remapError":null'* ]]; then
    ok "a table that reads fine reports no error"
else
    bad "a readable table reported one: $(grep -o '"remapError":[^,]*' <<<"$out")"
fi

# A table the prelude had to refuse. It reverts EVERY rule in the file at once and
# says nothing — nothing in the prelude may cost a bind — so an empty "remaps" has
# to be able to say which of the two it is.
printf 'this is not a rule\n' > "$XDG_CONFIG_HOME/rigger/rigs/caelestia/binds"
out="$("$DUMP" caelestia 2>/dev/null)"
if [[ "$out" == *'"remapError":"'* && "$out" == *'"remaps":[]'* ]]; then
    ok "a table that doesn't parse reports why it moved nothing"
else
    bad "a broken table is indistinguishable from no rules: $(grep -o '"remapError":[^,]*' <<<"$out")"
fi
rm -f "$XDG_CONFIG_HOME/rigger/rigs/caelestia/binds"

exit $failed
