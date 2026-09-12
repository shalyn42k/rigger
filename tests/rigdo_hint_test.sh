#!/usr/bin/env bash
# rigdo takes the hint combo from the twins file, not from a string literal.
#
# The literals live in case branches that step 1 of the contract deletes. The data
# survives that move, the literals don't. It also means one file answers "what does
# this rig cover the action with" for both rigdo and the keybinds reference: two
# sources would drift apart.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# The flag stops rigdo right after the function definitions, before its main work.
RIGDO_SOURCE_ONLY=1 source "$REPO/bin/rigdo"
set +e

failed=0
check() {
    local name="$1" want="$2" got="$3"
    if [[ "$got" == *"$want"* ]]; then
        echo "  ok   $name"
    else
        echo "  FAIL $name: expected to contain '$want', got '$got'"
        failed=1
    fi
}

check "caelestia/music points at SUPER + Z"  "SUPER + Z"  "$(twin_hint caelestia music)"
check "caelestia/guide points at SUPER + T"  "SUPER + T"  "$(twin_hint caelestia guide)"
check "caelestia/wallpaper points at SUPER + SHIFT + N" "SUPER + SHIFT + N" \
      "$(twin_hint caelestia wallpaper)"

# An undeclared action gives no hint: a made-up combo is worse than silence.
got="$(twin_hint caelestia network)"
if [[ -z "$got" ]]; then
    echo "  ok   an undeclared action gives no hint"
else
    echo "  FAIL caelestia/network made up a hint: '$got'"
    failed=1
fi

# A rig without a twins file stays silent too, instead of failing.
got="$(twin_hint serpantinum battery)"
if [[ -z "$got" ]]; then
    echo "  ok   a rig without a twins file doesn't fail and stays silent"
else
    echo "  FAIL serpantinum/battery made up a hint: '$got'"
    failed=1
fi

exit $failed
