#!/usr/bin/env bash
# A rig's actions: the <rig>/actions/ directory, one file per action.
#
# Spec: docs/design/2026-09-04-rig-contract-implementation.md, step 1.
#
# The point of the move: "whatever isn't there, the rig can't do". Before it,
# rigdo held a 13-branch case for two rigs — i.e. the switcher knew what each rig
# could do, and a third rig required editing code.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$REPO/lib/rigs.sh"

failed=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; failed=1; }

# The contract's actions, read from the contract in effect rather than listed
# here: rigger ships an empty contract, and what a rig should be able to do is
# whatever the person who installed it declared.
mapfile -t CONTRACT < <(cd "$REPO/lib" && lua -e '
    package.path = "../.config/hypr-shared/?.lua;" .. package.path
    for _, e in ipairs(require("contract").read()) do print(e.action) end')

# ── rigdo no longer knows any rig names ────────────────────────────────────
if grep -qE '\b(caelestia|serpantinum)\b' "$REPO/bin/rigdo"; then
    bad "bin/rigdo still contains rig names:"
    grep -nE '\b(caelestia|serpantinum)\b' "$REPO/bin/rigdo" | sed 's/^/       /'
else
    ok "bin/rigdo contains no rig names"
fi

# ── every rig has an actions directory ─────────────────────────────────────
while read -r name; do
    dir="$(rigs_path "$name")/actions"
    if [[ -d "$dir" ]]; then
        ok "$name: the actions/ directory is there"
    else
        bad "$name: no actions/ directory"
        continue
    fi

    # Everything in actions/ has to be executable: a non-executable file reads as
    # "no such action", and there's no way to tell that apart from a typo in the name.
    while read -r f; do
        [[ -z "$f" ]] && continue
        base="$(basename "$f")"
        [[ -x "$f" ]] && ok "$name/$base is executable" || bad "$name/$base is NOT executable"

        # A name outside the contract isn't an error by itself, but it's almost
        # always a typo.
        if [[ ! " ${CONTRACT[*]} " == *" $base "* ]]; then
            bad "$name/$base: there's no such action in the contract"
        fi
    done < <(find "$dir" -maxdepth 1 -type f 2>/dev/null | sort)
done < <(rigs_names)

# ── an action and a twin don't contradict each other ───────────────────────
# A file in actions/ means "the action works on the contract combo". A twin means
# "it isn't there, it's on its own combo". Both at once is a contradiction, and the
# reference would show the action twice.
while read -r name; do
    dir="$(rigs_path "$name")"
    [[ -f "$dir/twins" ]] || continue
    while read -r action _; do
        [[ -z "$action" || "$action" == \#* ]] && continue
        if [[ -x "$dir/actions/$action" ]]; then
            bad "$name: $action is declared both as a twin and as an action"
        else
            ok "$name: $action is only a twin, with no action"
        fi
    done < "$dir/twins"
done < <(rigs_names)

exit $failed
