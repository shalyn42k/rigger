#!/usr/bin/env bash
# Lint the QML surfaces as separate modules.
#
# The switch surface has a shell.qml entry point, and Tokens.qml and Palettes.qml
# are defined both in it and in shared/. (The settings window was the other
# surface; it is a GTK app now, under src/settings, tested by settings_test.sh.)
# A flat copy would silently overwrite files from one directory with files from
# another, so the linter would never see most of them. Instead, we build and lint each directory as its own
# module, so every file is actually checked.
#
# A bare `qmllint file.qml` does NOT see our own types: quickshell generates the
# module on the fly and there is no qmldir on disk, so the linter doesn't know
# what properties our components have and lets references to them through.
#
# The cost of that gap is known: shell.qml once passed a property that had been
# removed from the component it was passing it to, qmllint said nothing, and the
# overlay answered the bind with "Failed to load configuration".
#
# Here we assemble each module ourselves — a copy of its files plus a generated
# qmldir — and lint with -I. Then cross-component references are checked for real.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIRS=("shared" "switch" "switch/transitions")
# PATH first, the Qt6 location as the fallback. Hard-coding the path made the
# repository's only automated check fail OPEN on any machine that puts qmllint
# somewhere else: it printed a skip line and exited 0, and a skip nobody reads is
# indistinguishable from a pass.
QMLLINT="$(command -v qmllint || echo /usr/lib/qt6/bin/qmllint)"

if [[ ! -x "$QMLLINT" ]]; then
    echo "  skip  qmllint not found ($QMLLINT) — this is NOT a pass"
    exit 0
fi

failed=0
tmpdir=$(mktemp -d)
trap 'rm -rf "$tmpdir"' EXIT

for dir in "${DIRS[@]}"; do
    src_dir="$REPO/src/$dir"

    if [[ ! -d "$src_dir" ]]; then
        continue
    fi

    module_dir="$tmpdir/$dir"
    mkdir -p "$module_dir"

    # Copy all QML files from this directory to the temp module
    cp "$src_dir"/*.qml "$module_dir/" 2>/dev/null || true

    # The qmldir by fact: singletons are the ones with a pragma. shell.qml is an entry
    # point and isn't declared as a component.
    {
        echo "module qs"
        for f in "$module_dir"/*.qml; do
            n="$(basename "$f" .qml)"
            [[ "$n" == "shell" ]] && continue
            if grep -q "^pragma Singleton" "$f"; then
                echo "singleton $n 1.0 $n.qml"
            else
                echo "$n 1.0 $n.qml"
            fi
        done
    } > "$module_dir/qmldir"

    for f in "$module_dir"/*.qml; do
        name="$(basename "$f")"
        # A WHITELIST, not a noise filter — worth being honest about, because the
        # difference decides what this check can ever catch. Only `missing-property`
        # and hard `Error` lines survive it; everything else qmllint says is dropped
        # unread, including `incompatible-type`, `unresolved-type` and every
        # deprecation. What it does catch is the failure this file exists for: a
        # reference to a property the type doesn't have.
        out="$("$QMLLINT" -I "$tmpdir" "$f" 2>&1 | grep -E "missing-property|^Error")"
        if [[ -n "$out" ]]; then
            echo "  FAIL $dir/$name"
            printf '       %s\n' "$out"
            failed=1
        else
            echo "  ok   $dir/$name"
        fi
    done
done

exit $failed
