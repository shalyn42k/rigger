#!/usr/bin/env bash
# Test runner. Needs lua (Hyprland is on 5.5, and the tests are written for it).
#
#   tests/run.sh            — everything
#   tests/run.sh rigbinds   — only files whose name contains the substring
set -uo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")"
filter="${1:-}"
lua_bin="$(command -v lua || command -v lua5.4 || command -v luajit)"
[[ -n "$lua_bin" ]] || { echo "no lua interpreter found" >&2; exit 1; }

failed=0
for f in *_test.lua; do
    [[ -n "$filter" && "$f" != *"$filter"* ]] && continue
    echo "── $f"
    "$lua_bin" "$f" || failed=1
done

# Shell tests: the QML overlay is linted by its own script, not by lua.
for f in *_test.sh; do
    [[ -e "$f" ]] || continue
    [[ -n "$filter" && "$f" != *"$filter"* ]] && continue
    echo "── $f"
    bash "$f" || failed=1
done

[[ $failed -eq 0 ]] && echo "ALL PASS" || echo "FAILURES"
exit $failed
