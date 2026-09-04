#!/usr/bin/env bash
# Действия рига: каталог <риг>/actions/, файл на действие.
#
# Спека: docs/design/2026-09-04-rig-contract-implementation.md, шаг 1.
#
# Смысл переезда: «чего нет — того у рига нет». До этого rigdo держал case из
# 13 веток на два рига, то есть свистелка знала, что умеет каждый риг. Третий
# риг требовал правки кода.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$REPO/lib/rigs.sh"

failed=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; failed=1; }

# 13 действий контракта (KEYBINDS.md §2).
CONTRACT=(launcher shell wallpaper settings screenshot clipboard lock
          battery network guide music calendar movies)

# ── rigdo больше не знает имён ригов ────────────────────────────────────────
if grep -qE '\b(caelestia|serpantinum)\b' "$REPO/bin/rigdo"; then
    bad "в bin/rigdo остались имена ригов:"
    grep -nE '\b(caelestia|serpantinum)\b' "$REPO/bin/rigdo" | sed 's/^/       /'
else
    ok "bin/rigdo не содержит имён ригов"
fi

# ── у каждого рига есть каталог действий ────────────────────────────────────
while read -r name; do
    dir="$(rigs_path "$name")/actions"
    if [[ -d "$dir" ]]; then
        ok "$name: каталог actions/ есть"
    else
        bad "$name: нет каталога actions/"
        continue
    fi

    # Всё в actions/ обязано быть исполняемым: неисполняемый файл читается как
    # «действия нет», и отличить это от опечатки в имени невозможно.
    while read -r f; do
        [[ -z "$f" ]] && continue
        base="$(basename "$f")"
        [[ -x "$f" ]] && ok "$name/$base исполняемый" || bad "$name/$base НЕ исполняемый"

        # Имя вне контракта — не ошибка сама по себе, но почти всегда опечатка.
        if [[ ! " ${CONTRACT[*]} " == *" $base "* ]]; then
            bad "$name/$base: такого действия нет в контракте"
        fi
    done < <(find "$dir" -maxdepth 1 -type f 2>/dev/null | sort)
done < <(rigs_names)

# ── действие и твин не спорят друг с другом ─────────────────────────────────
# Файл в actions/ означает «действие работает на контрактной комбе». Твин
# означает «его там нет, оно на своей». Одновременно — противоречие, и
# справочник покажет действие дважды.
while read -r name; do
    dir="$(rigs_path "$name")"
    [[ -f "$dir/twins" ]] || continue
    while read -r action _; do
        [[ -z "$action" || "$action" == \#* ]] && continue
        if [[ -x "$dir/actions/$action" ]]; then
            bad "$name: $action объявлен и твином, и действием"
        else
            ok "$name: $action только твин, без действия"
        fi
    done < "$dir/twins"
done < <(rigs_names)

exit $failed
