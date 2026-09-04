#!/usr/bin/env bash
# `rigbinds-dump <риг> --verify` — сверка выведенного набора с живым замером.
#
# Якорь точности. KEYBINDS.md фиксирует, что вывод из кода совпал с живым
# замером caelestia точно, 92 из 92 — но сделано это было один раз и руками.
# Здесь сверка становится повторяемой: изменение, из-за которого извлекатель
# перестанет видеть часть набора, ловится тестом, а не клавиатурой.
#
# Вне сессии Hyprland сверять не с чем — тогда пропуск, а не падение:
# tests/run.sh гоняется и на столе.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if ! command -v hyprctl >/dev/null 2>&1 || ! hyprctl binds -j >/dev/null 2>&1; then
    echo "  skip  нет живой сессии Hyprland"
    exit 0
fi

active="$(basename "$(readlink -f "$REPO/profiles/active")")"
failed=0

# Неактивный риг сверять не с чем: hyprctl показывает набор активного.
if "$REPO/bin/rigbinds-dump" no-such-rig --verify >/dev/null 2>&1; then
    echo "  FAIL --verify на несуществующем риге обязан падать"
    failed=1
else
    echo "  ok   --verify на несуществующем риге падает"
fi

out="$("$REPO/bin/rigbinds-dump" "$active" --verify 2>&1)"
status=$?

# Отчёт обязан быть отчётом. Без этой проверки тест зеленел бы просто оттого,
# что команда молча проигнорировала незнакомый флаг и вышла с нулём.
if [[ "$out" == *"живьём"* && "$out" == *"из кода"* ]]; then
    echo "  ok   --verify печатает сверку, а не молчит"
else
    echo "  FAIL --verify ничего не сверил: '${out:0:120}…'"
    failed=1
fi

if [[ $status -eq 0 ]]; then
    echo "  ok   $active: вывод сходится с живым замером"
else
    echo "  FAIL $active: вывод разошёлся с живым замером"
    printf '       %s\n' "$out"
    failed=1
fi

exit $failed
