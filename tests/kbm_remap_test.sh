#!/usr/bin/env bash
# bin/kbm remap — a rig's own keys, moved without touching the rig.
#
# The surface talks to rigger through commands, so this is the contract the UI is
# written against: what it prints, what it refuses, what it exits with.
#
# KBM_REMAP_TABLE points the commands at a sandbox file. Nothing here may write to
# the real ~/.config/rigger.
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

# `rigremap.list` takes no path argument — it always LOADS the rig and reads
# whatever table sits at its real, resolved location. So the override has to BE
# that location (under the shadowed XDG_CONFIG_HOME, never the real one), or a
# rule written through KBM_REMAP_TABLE would land somewhere the listing never
# looks. Asked from the library itself rather than reassembled here, so this
# can't drift from what remap.lua actually resolves.
TABLE="$(lua -e "package.path='$REPO/lib/?.lua;$REPO/.config/hypr-shared/?.lua;'..package.path
                 print(require('rigremap').path('$rig'))")"

fresh() { rm -f "$TABLE"; }

fresh
if KBM_REMAP_TABLE="$TABLE" "$KBM" remap "$rig" "SUPER + F" "SUPER + SHIFT + F" >/dev/null 2>&1; then
    if grep -qx 'SUPER + F = SUPER + SHIFT + F' "$TABLE"; then
        ok "remap writes the rule"
    else
        bad "the rule isn't in the file: $(cat "$TABLE")"
    fi
else
    bad "remap exited non-zero"
fi

fresh
KBM_REMAP_TABLE="$TABLE" "$KBM" remap "$rig" "SUPER + F" "SUPER + SHIFT + F" >/dev/null 2>&1
out="$(KBM_REMAP_TABLE="$TABLE" "$KBM" remap "$rig" 2>&1)"
if [[ "$out" == *"SUPER + F"*"SUPER + SHIFT + F"* ]]; then
    ok "remap with no rule prints the table"
else
    bad "the listing printed: $out"
fi

fresh
KBM_REMAP_TABLE="$TABLE" "$KBM" remap "$rig" "SUPER + NOSUCHKEY" "SUPER + F12" >/dev/null 2>&1
out="$(KBM_REMAP_TABLE="$TABLE" "$KBM" remap "$rig" 2>&1)"
if [[ "$out" == *"orphan"* ]]; then
    ok "a rule that matched no bind is listed as orphaned"
else
    bad "an orphaned rule isn't marked: $out"
fi

fresh
KBM_REMAP_TABLE="$TABLE" "$KBM" remap "$rig" "SUPER + F" "SUPER + SHIFT + F" >/dev/null 2>&1
if KBM_REMAP_TABLE="$TABLE" "$KBM" unremap "$rig" "SUPER + F" >/dev/null 2>&1; then
    if ! grep -q 'SUPER + F' "$TABLE"; then
        ok "unremap forgets the rule"
    else
        bad "unremap left: $(cat "$TABLE")"
    fi
else
    bad "unremap exited non-zero"
fi

fresh
if KBM_REMAP_TABLE="$TABLE" "$KBM" remap "$rig" "SUPER + F" "SUPER + SHIFT + D" >/dev/null 2>&1; then
    bad "taking the switcher combo must fail"
else
    ok "taking the switcher combo fails with a non-zero code"
fi

fresh
if KBM_REMAP_TABLE="$TABLE" "$KBM" remap "no-such-rig" "SUPER + F" "SUPER + G" >/dev/null 2>&1; then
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
    err="$(KBM_REMAP_TABLE="$TABLE" "$KBM" remap "$rig" "SUPER + NOSUCHKEY" "$taken" 2>&1 >/dev/null)"
    if [[ "$err" == *"warning"* ]]; then
        ok "remapping onto a taken combo warns"
    else
        bad "no warning for a taken combo: $err"
    fi
else
    bad "couldn't read a combo out of the dump to test the conflict with"
fi

exit $failed
