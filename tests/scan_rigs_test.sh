#!/usr/bin/env bash
# scan-rigs.sh — что свитчер знает о ригах.
#
# Главная проверка здесь не «формат строки», а отсутствие имён ригов в самом
# скрипте. До 2026-09-04 в нём стоял case по имени рига, решавший, где у него
# лежат обои: третий риг потребовал бы правки кода свистелки. Теперь на вопрос
# отвечает сам риг исполняемым theme/wallpaper.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCAN="$REPO/.config/quickshell/rigswitch/scan-rigs.sh"
source "$REPO/lib/rigs.sh"

failed=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; failed=1; }

# ── свистелка не знает имён ригов ───────────────────────────────────────────
if grep -qE 'caelestia|serpantinum' "$SCAN"; then
    bad "в scan-rigs.sh остались имена ригов:"
    grep -nE 'caelestia|serpantinum' "$SCAN" | sed 's/^/       /'
else
    ok "scan-rigs.sh не содержит имён ригов"
fi

out="$("$SCAN")"

# ── строка на каждый объявленный риг ────────────────────────────────────────
want="$(rigs_names | wc -l)"
got="$(printf '%s\n' "$out" | grep -c .)"
if [[ "$want" == "$got" ]]; then
    ok "строк по числу ригов в реестре ($got)"
else
    bad "ригов в реестре $want, строк $got"
fi

while IFS=$'\t' read -r name engine wallpaper role; do
    [[ -z "$name" ]] && continue

    if rigs_path "$name" >/dev/null; then
        ok "$name: объявлен в реестре"
    else
        bad "$name: нет в реестре"
    fi

    [[ "$engine" == lua ]] && ok "$name: движок lua" || bad "$name: движок '$engine'"
    [[ -n "$role" ]] && ok "$name: role есть ($role)" || bad "$name: role пуст"

    # Обои могут отсутствовать (не выставлены) — это не ошибка. Но если путь
    # напечатан, файл обязан существовать: битый путь в карточке рига
    # выглядит как «обоев нет», и причину не отличить.
    if [[ -z "$wallpaper" ]]; then
        ok "$name: обои не выставлены (допустимо)"
    elif [[ -f "$wallpaper" ]]; then
        ok "$name: обои существуют"
    else
        bad "$name: путь к обоям битый — '$wallpaper'"
    fi
done <<< "$out"

# ── риг сам отвечает, где его обои ──────────────────────────────────────────
while read -r name; do
    exe="$(rigs_path "$name")/theme/wallpaper"
    if [[ -x "$exe" ]]; then
        ok "$name: theme/wallpaper исполняемый"
    else
        bad "$name: нет исполняемого theme/wallpaper"
    fi
done < <(rigs_names)

exit $failed
