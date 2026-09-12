#!/usr/bin/env bash
# `rigbinds-dump <rig> --verify` — comparing the derived set with a live measurement.
#
# The accuracy anchor. KEYBINDS.md records that the code derivation matched a live
# caelestia measurement exactly, 92 of 92 — but that was done once and by hand.
# Here the check becomes repeatable: a change that makes the extractor stop seeing
# part of a set is caught by a test, not by the keyboard.
#
# Outside a Hyprland session there's nothing to compare with — then it's a skip,
# not a failure: tests/run.sh also runs on the desk.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if ! command -v hyprctl >/dev/null 2>&1 || ! hyprctl binds -j >/dev/null 2>&1; then
    echo "  skip  no live Hyprland session"
    exit 0
fi

active="$("$REPO/bin/rig-active")"
failed=0

# There's nothing to compare an inactive rig with: hyprctl shows the active rig's set.
if "$REPO/bin/rigbinds-dump" no-such-rig --verify >/dev/null 2>&1; then
    echo "  FAIL --verify on a nonexistent rig must fail"
    failed=1
else
    echo "  ok   --verify on a nonexistent rig fails"
fi

out="$("$REPO/bin/rigbinds-dump" "$active" --verify 2>&1)"
status=$?

# A report has to be a report. Without this check the test would go green simply
# because the command silently ignored an unknown flag and exited zero.
if [[ "$out" == *"live:"* && "$out" == *"from code:"* ]]; then
    echo "  ok   --verify prints a comparison instead of staying silent"
else
    echo "  FAIL --verify compared nothing: '${out:0:120}…'"
    failed=1
fi

if [[ $status -eq 0 ]]; then
    echo "  ok   $active: the output matches the live measurement"
else
    echo "  FAIL $active: the output diverged from the live measurement"
    printf '       %s\n' "$out"
    failed=1
fi

exit $failed
