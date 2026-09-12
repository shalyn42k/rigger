#!/usr/bin/env bash
# Rig twins: whatever is declared has to exist, and it has to be the rig's own.
#
# Two traps, both visible in the live data of 2026-09-04.
#
# 1. A twin pointing at a combo that doesn't exist is a typo. Silently it reads as
#    "the action exists", and the reference lies exactly where it must not.
#
# 2. A twin on a CONTRACT combo isn't a twin. In serpantinum, bin/rigdo hinted
#    "battery lives in the system panel (SUPER+B)", even though SUPER+B had long
#    been taken by the contract itself: it loads last and removed the rig's panel
#    bind. The hint pointed back at itself. Declaring that a twin means writing a
#    breakage into the data and making it invisible.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# Without this rigs_path isn't defined, the rig's path came out empty, and EVERY rig
# reported "no twins declared" — while profiles/caelestia/twins was right there.
# The test went green having checked nothing.
source "$REPO/lib/rigs.sh"
failed=0

for rig in caelestia serpantinum; do
    f="$(rigs_path "$rig")/twins"
    # No file means the rig has no twins. A normal state.
    [[ -f "$f" ]] || { echo "  ok   $rig: no twins declared"; continue; }

    dump="$("$REPO/bin/rigbinds-dump" "$rig" 2>/dev/null)"

    while read -r action keys; do
        [[ -z "$action" || "$action" == \#* ]] && continue

        entry="$(grep -o "{[^{]*\"keys\":\"$keys\"[^}]*}" <<<"$dump" | head -1)"
        if [[ -z "$entry" ]]; then
            echo "  FAIL $rig: $action -> '$keys' — no such combo in the set"
            failed=1
            continue
        fi

        if [[ "$entry" == *'"owner":"shared"'* ]]; then
            echo "  FAIL $rig: $action -> '$keys' — that's a contract combo, not its own"
            failed=1
            continue
        fi

        echo "  ok   $rig: $action -> $keys exists and belongs to the rig"
    done < <(sed -E 's/^([^[:space:]]+)[[:space:]]+/\1\t/' "$f" | awk -F'\t' 'NF==2 {print $1, $2}')
done

# Knowledge that until 2026-09-04 lived as hint strings in bin/rigdo. Step 1 of the
# contract deletes the case along with them, so it has to be declared as data and
# reach the extractor's output.
dump="$("$REPO/bin/rigbinds-dump" caelestia 2>/dev/null)"
for pair in "wallpaper:SUPER + SHIFT + N" "music:SUPER + Z" "guide:SUPER + T"; do
    action="${pair%%:*}"
    keys="${pair#*:}"
    if grep -q "\"action\":\"$action\",\"dispatcher\":[^}]*\"keys\":\"$keys\",\"owner\":\"caelestia\",\"source\":\"twin\"" <<<"$dump"; then
        echo "  ok   caelestia: $action reaches the output as a twin"
    else
        echo "  FAIL caelestia: $action isn't recognized as a twin on '$keys'"
        failed=1
    fi
done

exit $failed
