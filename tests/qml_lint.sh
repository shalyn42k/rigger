#!/usr/bin/env bash
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIRS=("shared" "switch" "switch/transitions")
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

    cp "$src_dir"/*.qml "$module_dir/" 2>/dev/null || true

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
