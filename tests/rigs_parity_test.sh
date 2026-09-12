#!/usr/bin/env bash
# lib/rigs.sh and lib/rigs.lua have to read rigs.conf the same way.
#
# There are two implementations on purpose: rigdo runs on every contract combo
# press, and starting lua for a single config line is a noticeable delay. The price
# of that decision is the risk of the two drifting apart, and this test catches it.
#
# Both walk the disk now — they look for a rig's hypr directory and for the
# directories next to it — so parity covers those too, not just names and paths.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$REPO/lib/rigs.sh"

failed=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; failed=1; }

lua_entries() {
    (cd "$REPO/lib" && lua -e '
        local rigs = require("rigs")
        for _, r in ipairs(rigs.list()) do
            io.write(r.name, "\t", r.path, "\t", r.hypr, "\t", r.root, "\n")
        end')
}

sh_entries="$(rigs_entries 2>/dev/null)"
lua_out="$(lua_entries)"

if [[ "$sh_entries" == "$lua_out" ]]; then
    ok "the rig tables match ($(grep -c . <<<"$sh_entries") rigs)"
else
    bad "the tables diverged"
    diff <(printf '%s\n' "$sh_entries") <(printf '%s\n' "$lua_out") | sed 's/^/       /'
fi

# A registry with no rigs is a normal state (a fresh install), but then there's
# nothing to compare per rig.
if [[ -z "$sh_entries" ]]; then
    echo "  skip  no rigs declared — nothing to compare per rig"
    exit $failed
fi

while read -r name; do
    sh_links="$(rigs_links "$name" | tr '\n' ' ')"
    lua_links="$(cd "$REPO/lib" && RIGS_NAME="$name" lua -e '
        local rigs = require("rigs")
        local rig = rigs.find(os.getenv("RIGS_NAME"))
        for _, d in ipairs(rigs.links(rig)) do io.write(d, " ") end')"
    if [[ "$sh_links" == "$lua_links" ]]; then
        ok "$name: the link sets match ($sh_links)"
    else
        bad "$name: link sets diverged — bash='$sh_links' lua='$lua_links'"
    fi

    if [[ -d "$(rigs_path "$name")" ]]; then
        ok "$name: the directory exists"
    else
        bad "$name: no such directory — '$(rigs_path "$name")'"
    fi
done < <(rigs_names)

# An undeclared rig gives a non-zero code in both, not an empty string with a zero.
if rigs_path no-such-rig >/dev/null 2>&1; then
    bad "bash: an undeclared rig must give a non-zero code"
else
    ok "bash: an undeclared rig gives a non-zero code"
fi

if (cd "$REPO/lib" && lua -e 'require("rigs").find("no-such-rig")') >/dev/null 2>&1; then
    bad "lua: an undeclared rig must fail"
else
    ok "lua: an undeclared rig fails"
fi

exit $failed
