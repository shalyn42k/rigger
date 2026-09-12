#!/usr/bin/env bash
# bin/rigbinds-dump — a rig's binds as JSON.
#
# We check more than "the command ran": a table of a hundred rows with empty
# dispatchers would run too. So we separately look at whether the "what it does"
# column is filled in and whether a contract action is recognized by the rigdo call.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DUMP="$REPO/bin/rigbinds-dump"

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

exit $failed
