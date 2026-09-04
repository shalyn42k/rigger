#!/usr/bin/env bash
# Встречная зависимость: как риг находит свистелку.
#
# Точки входа обоих ригов делают dofile общих модулей свистелки — реестра
# владения биндами, контракта, группбара. Пока путь к ним вписан как
# ~/dotfiles/.config/hypr-shared, риг не может стать отдельным репозиторием: он
# знает, где лежит проект, который его запускает.
#
# Стабильное место — ~/.config/hypr-shared, по образцу ~/.config/hypr. Куда
# именно оно указывает, решает установка свистелки, а не риг.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$REPO/lib/rigs.sh"

SHARED="${XDG_CONFIG_HOME:-$HOME/.config}/hypr-shared"

failed=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; failed=1; }

# ── стабильное место существует и ведёт к модулям ──────────────────────────
if [[ -d "$SHARED" ]]; then
    ok "$SHARED существует"
else
    bad "$SHARED не существует"
fi

for m in rigbinds.lua contract-binds.lua groupbar.lua; do
    [[ -f "$SHARED/$m" ]] && ok "$m доступен по стабильному пути" \
                          || bad "$m недоступен по стабильному пути"
done

# ── риги не знают, где лежит свистелка ─────────────────────────────────────
while read -r name; do
    dir="$(rigs_path "$name")"
    hits="$(grep -rn 'dotfiles/\.config\|dotfiles/bin' "$dir/hypr" 2>/dev/null || true)"
    if [[ -z "$hits" ]]; then
        ok "$name: путь к свистелке не вписан"
    else
        bad "$name: риг знает, где лежит свистелка:"
        printf '       %s\n' "$hits" | head -5
    fi
done < <(rigs_names)

exit $failed
