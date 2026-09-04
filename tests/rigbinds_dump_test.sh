#!/usr/bin/env bash
# bin/rigbinds-dump — бинды рига как JSON.
#
# Проверяем не только «команда отработала»: таблица из ста строк с пустыми
# диспатчерами тоже отработает. Поэтому отдельно смотрим, что колонка «что
# делает» заполнена и что контрактное действие опознано по вызову rigdo.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DUMP="$REPO/bin/rigbinds-dump"

failed=0
ok()   { echo "  ok   $1"; }
bad()  { echo "  FAIL $1"; failed=1; }

for rig in caelestia serpantinum; do
    out="$("$DUMP" "$rig" 2>/dev/null)"

    if [[ "$out" == *"\"rig\":\"$rig\""* ]]; then
        ok "$rig: имя рига в выводе"
    else
        bad "$rig: имени рига в выводе нет"
    fi

    if [[ "$out" == *'"partial":null'* ]]; then
        ok "$rig: набор загрузился целиком"
    else
        bad "$rig: набор загружен частично"
    fi

    n="$(grep -o '"keys":' <<<"$out" | wc -l)"
    if (( n > 20 )); then
        ok "$rig: биндов больше двадцати ($n)"
    else
        bad "$rig: биндов всего $n"
    fi

    # Свитчер — контрактный бинд владельца shared в обоих ригах.
    if [[ "$out" == *'"keys":"SUPER + SHIFT + D"'* ]]; then
        ok "$rig: SUPER + SHIFT + D на месте"
    else
        bad "$rig: SUPER + SHIFT + D не найден"
    fi

    # Контрактное действие опознаётся по вызову rigdo, а не по комбе: комбу риг
    # мог перебить, а вызов — это и есть действие.
    if [[ "$out" == *'"action":"launcher"'* && "$out" == *'rigdo launcher'* ]]; then
        ok "$rig: launcher опознан как контрактное действие"
    else
        bad "$rig: launcher не опознан"
    fi

    # Пустая колонка «что делает» — главный способ пройти тест и остаться
    # бесполезным.
    if grep -q '"dispatcher":null' <<<"$out"; then
        bad "$rig: есть бинды с пустым диспатчером"
    else
        ok "$rig: у всех биндов заполнен диспатчер"
    fi

    if grep -q '"dispatcher":"<hl\.' <<<"$out"; then
        bad "$rig: диспатчеры остались заглушками стаба"
    else
        ok "$rig: диспатчеры развёрнуты, а не <hl.*>"
    fi
done

if "$DUMP" no-such-rig >/dev/null 2>&1; then
    bad "несуществующий риг обязан падать"
else
    ok "несуществующий риг падает с ненулевым кодом"
fi

if "$DUMP" >/dev/null 2>&1; then
    bad "без аргумента обязан падать"
else
    ok "без аргумента падает"
fi

exit $failed
