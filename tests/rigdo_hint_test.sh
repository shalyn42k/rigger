#!/usr/bin/env bash
# rigdo берёт комбу для подсказки из файла twins, а не из строкового литерала.
#
# Литералы живут в ветках case, которые шаг 1 контракта удаляет. Данные этот
# переезд переживут, литералы — нет. Заодно один файл отвечает на вопрос «чем
# этот риг покрывает действие» и для rigdo, и для справочника биндов: два
# источника разошлись бы.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# Флаг обрывает rigdo сразу после определения функций, до основной работы.
RIGDO_SOURCE_ONLY=1 source "$REPO/bin/rigdo"
set +e

failed=0
check() {
    local name="$1" want="$2" got="$3"
    if [[ "$got" == *"$want"* ]]; then
        echo "  ok   $name"
    else
        echo "  FAIL $name: ожидалось вхождение '$want', получено '$got'"
        failed=1
    fi
}

check "caelestia/music указывает на SUPER + Z"  "SUPER + Z"  "$(twin_hint caelestia music)"
check "caelestia/guide указывает на SUPER + T"  "SUPER + T"  "$(twin_hint caelestia guide)"
check "caelestia/wallpaper указывает на SUPER + SHIFT + N" "SUPER + SHIFT + N" \
      "$(twin_hint caelestia wallpaper)"

# Необъявленное действие подсказки не даёт: выдуманная комба хуже молчания.
got="$(twin_hint caelestia network)"
if [[ -z "$got" ]]; then
    echo "  ok   необъявленное действие подсказки не даёт"
else
    echo "  FAIL caelestia/network выдумало подсказку: '$got'"
    failed=1
fi

# У рига без файла twins тоже тишина, а не ошибка.
got="$(twin_hint serpantinum battery)"
if [[ -z "$got" ]]; then
    echo "  ok   риг без файла twins не падает и молчит"
else
    echo "  FAIL serpantinum/battery выдумало подсказку: '$got'"
    failed=1
fi

exit $failed
