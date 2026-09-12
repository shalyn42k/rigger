#!/usr/bin/env bash
# The reverse dependency: how a rig finds the switcher.
#
# Both rigs' entry points dofile the switcher's shared modules — the bind
# ownership registry, the contract, the groupbar. While the path to them is
# written as ~/rigger/.config/hypr-shared, a rig can't become a separate
# repository: it knows where the project that runs it lives.
#
# The stable place is ~/.config/hypr-shared, modelled on ~/.config/hypr. Where
# exactly it points is decided by the switcher's install, not by a rig.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$REPO/lib/rigs.sh"

SHARED="${XDG_CONFIG_HOME:-$HOME/.config}/hypr-shared"

failed=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; failed=1; }

# ── the stable place exists and leads to the modules ───────────────────────
if [[ -d "$SHARED" ]]; then
    ok "$SHARED exists"
else
    bad "$SHARED doesn't exist"
fi

for m in rigbinds.lua contract-binds.lua groupbar.lua; do
    [[ -f "$SHARED/$m" ]] && ok "$m is reachable at the stable path" \
                          || bad "$m isn't reachable at the stable path"
done

# ── rigs don't know where the switcher lives ───────────────────────────────
while read -r name; do
    dir="$(rigs_path "$name")"
    hits="$(grep -rn 'dotfiles/\.config\|dotfiles/bin' "$dir/hypr" 2>/dev/null || true)"
    if [[ -z "$hits" ]]; then
        ok "$name: no path to the switcher is written in"
    else
        bad "$name: the rig knows where the switcher lives:"
        printf '       %s\n' "$hits" | head -5
    fi
done < <(rigs_names)

exit $failed
