#!/usr/bin/env bash
# Твины ригов: объявленное обязано существовать и обязано быть своим.
#
# Две ловушки, обе видны на живых данных 2026-09-04.
#
# 1. Твин на несуществующую комбу — опечатка. Молча она читается как «действие
#    есть», и справочник врёт ровно там, где обязан не врать.
#
# 2. Твин на КОНТРАКТНУЮ комбу — не твин. У serpantinum bin/rigdo подсказывал
#    «battery lives in the system panel (SUPER+B)», хотя SUPER+B давно занят
#    самим контрактом: он грузится последним и снял риговый бинд панели.
#    Подсказка отсылала к себе же. Объявить такое твином значит записать
#    поломку в данные и сделать её невидимой.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# Без этого rigs_path не определён, путь к ригу выходил пустым, и КАЖДЫЙ риг
# отчитывался «твинов не объявлено» — при живом profiles/caelestia/twins.
# Тест зеленел, ничего не проверив.
source "$REPO/lib/rigs.sh"
failed=0

for rig in caelestia serpantinum; do
    f="$(rigs_path "$rig")/twins"
    # Нет файла — у рига нет твинов. Нормальное состояние.
    [[ -f "$f" ]] || { echo "  ok   $rig: твинов не объявлено"; continue; }

    dump="$("$REPO/bin/rigbinds-dump" "$rig" 2>/dev/null)"

    while read -r action keys; do
        [[ -z "$action" || "$action" == \#* ]] && continue

        entry="$(grep -o "{[^{]*\"keys\":\"$keys\"[^}]*}" <<<"$dump" | head -1)"
        if [[ -z "$entry" ]]; then
            echo "  FAIL $rig: $action -> '$keys' — такой комбы в наборе нет"
            failed=1
            continue
        fi

        if [[ "$entry" == *'"owner":"shared"'* ]]; then
            echo "  FAIL $rig: $action -> '$keys' — это контрактная комба, а не своя"
            failed=1
            continue
        fi

        echo "  ok   $rig: $action -> $keys существует и принадлежит ригу"
    done < <(sed -E 's/^([^[:space:]]+)[[:space:]]+/\1\t/' "$f" | awk -F'\t' 'NF==2 {print $1, $2}')
done

# Знание, которое до 2026-09-04 жило hint-строками в bin/rigdo. Шаг 1 контракта
# удаляет case вместе с ними, поэтому оно обязано быть объявлено данными и
# доезжать до вывода извлекателя.
dump="$("$REPO/bin/rigbinds-dump" caelestia 2>/dev/null)"
for pair in "wallpaper:SUPER + SHIFT + N" "music:SUPER + Z" "guide:SUPER + T"; do
    action="${pair%%:*}"
    keys="${pair#*:}"
    if grep -q "\"action\":\"$action\",\"dispatcher\":[^}]*\"keys\":\"$keys\",\"owner\":\"caelestia\",\"source\":\"twin\"" <<<"$dump"; then
        echo "  ok   caelestia: $action доезжает до вывода как twin"
    else
        echo "  FAIL caelestia: $action не опознан как twin на '$keys'"
        failed=1
    fi
done

exit $failed
