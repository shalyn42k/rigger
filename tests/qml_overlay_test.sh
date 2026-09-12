#!/usr/bin/env bash
# Checking the switcher's QML for properties that don't exist across components.
#
# Why a separate test when qmllint exists. A bare `qmllint file.qml` does NOT see
# our own types: quickshell generates the module on the fly and there's no qmldir
# on disk, so the linter doesn't know what properties Assembly or RigCard have and
# silently lets references to them through.
#
# The cost of that gap is known: on 2026-09-03 shell.qml still passed
# `stageLabels`, which had already been removed from Assembly.qml. qmllint said
# nothing, and the overlay answered the bind with "Failed to load configuration" —
# i.e. the switcher simply didn't open, and the only way to find out why was its log.
#
# Here we assemble the module ourselves: a copy of the files plus a generated
# qmldir, and lint with -I. Then cross-component references are checked for real.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIRS=("$REPO/src/shared" "$REPO/src/switch" "$REPO/src/kbm")
QMLLINT=/usr/lib/qt6/bin/qmllint

if [[ ! -x "$QMLLINT" ]]; then
    echo "  skip  qmllint not found ($QMLLINT)"
    exit 0
fi

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# Every surface is linted as one module: qmllint doesn't know our types (quickshell
# generates them on the fly), so we build the module ourselves — a copy of the
# files plus a generated qmldir. The shared tokens from src/shared go in there too:
# in the real layout they arrive through a relative "../shared" import.
mkdir -p "$tmp/qs"
for d in "${DIRS[@]}"; do
    cp "$d"/*.qml "$tmp/qs/" 2>/dev/null || true
done

# The qmldir by fact: singletons are the ones with a pragma. shell.qml is an entry
# point and isn't declared as a component.
{
    echo "module qs"
    for f in "$tmp"/qs/*.qml; do
        n="$(basename "$f" .qml)"
        [[ "$n" == "shell" ]] && continue
        if grep -q "^pragma Singleton" "$f"; then
            echo "singleton $n 1.0 $n.qml"
        else
            echo "$n 1.0 $n.qml"
        fi
    done
} > "$tmp/qs/qmldir"

failed=0
for f in "$tmp"/qs/*.qml; do
    name="$(basename "$f")"
    # We only care about real breakage in how components fit together: a reference
    # to a property the type doesn't have. The other categories (a missing qmldir in
    # third-party modules, ComponentBehavior) are background noise, the same for
    # every file.
    out="$("$QMLLINT" -I "$tmp" "$f" 2>&1 | grep -E "missing-property|^Error")"
    if [[ -n "$out" ]]; then
        echo "  FAIL $name"
        printf '       %s\n' "$out"
        failed=1
    else
        echo "  ok   $name"
    fi
done

[[ $failed -eq 0 ]] || exit 1
