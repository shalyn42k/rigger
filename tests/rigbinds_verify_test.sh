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

# The real config, read BEFORE the shadow moves HOME out from under us.
REAL_CONFIG="${XDG_CONFIG_HOME:-$HOME/.config}"

# The real active rig, read BEFORE the shadow moves HOME and state out from under us.
# The shadow deliberately starts with empty XDG_STATE_HOME, so rigger_active() would
# fall back to the legacy rigs_active() symlink, which nothing maintains any more —
# a rig moved after the switch would yield the wrong set's binds. The active rig lives
# in rigger's state, not a stale symlink.
REAL_ACTIVE="$("$REPO/bin/rig-active")"

# The shadow, for the same two reasons the other rig-loading tests have one: the
# prelude read has to be THIS checkout's rather than the installed one, and
# loading a rig writes contract-applied, which without a sandboxed XDG_STATE_HOME
# lands in the user's real ~/.local/state.
source "$REPO/tests/shadow_home.sh"
SHADOW="$(mktemp -d)"
trap 'rm -rf "$SHADOW"' EXIT
shadow_home "$SHADOW" "$REPO/.config/hypr-shared"

if (( ! RIGS_CONF_COPIED )); then
    echo "  skip  no ~/.config/rigger/rigs.conf — nothing to read a rig out of"
    exit 0
fi

# The remap tables come along, unlike everywhere else. This test compares a
# DERIVED set against a live measurement, and the live session was loaded with
# whatever tables the machine really has: deriving without them would report a
# divergence for every key the person has moved — a red suite for a correct dump.
# Copied, not shared, so the sandbox stays the only thing this test can write to.
if [[ -d "$REAL_CONFIG/rigger/rigs" ]]; then
    cp -r "$REAL_CONFIG/rigger/rigs" "$XDG_CONFIG_HOME/rigger/"
fi

active="$REAL_ACTIVE"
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
    # The derivation applies the remap table as it is on disk; the session applied
    # it as it was at the last reload. An edit that hasn't been reloaded yet looks
    # exactly like an extractor bug, so say so rather than let it be guessed at.
    [[ -f "$XDG_CONFIG_HOME/rigger/rigs/$active/binds" ]] \
        && echo "       ($active has a remap table — if you edited it without \`kbm reload\`, the session is a reload behind)"
    failed=1
fi

exit $failed
