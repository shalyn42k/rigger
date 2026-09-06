#!/usr/bin/env bash
# Выводит по ригу: name<TAB>engine<TAB>обои<TAB>role<TAB>логотип.
#
# role — однословная метка из <риг>/role (см. 2026-07-14-fastfetch-rig-design):
# rigswitch читает её, чтобы transition-анимация опиралась на реальную
# идентичность рига, а не на выдуманные соответствия.
#
# Имён ригов здесь нет и быть не должно. Список берётся из реестра, а где у
# рига обои — отвечает он сам, исполняемым theme/wallpaper. Раньше на этот
# вопрос отвечал case по имени рига прямо здесь, и третий риг потребовал бы
# правки кода свистелки.
set -u
# Корень репы — поиском маркера вверх по дереву, а не вшитым путём: скрипт
# зовут и как <репа>/bin/<имя>, и как ~/.config/hypr-shared/bin/<имя>
# (хардлинк той же команды), а глубина у этих путей разная — на «..» не
# опереться. Так репа переживает переезд куда угодно.
RIGGER="$(d="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"; until [[ -f "$d/rigs.conf" || "$d" == / ]]; do d="$(dirname "$d")"; done; echo "$d")"
source "$RIGGER/lib/rigs.sh"

while read -r name; do
    dir="$(rigs_path "$name")" || continue

    engine=hyprlang
    [[ -f "$dir/hypr/hyprland.lua" ]] && engine=lua

    role="$(cat "$dir/role" 2>/dev/null)"

    # Обои: печатаем только существующий файл. Битый путь в карточке рига
    # выглядит как «обоев нет», и причину не отличить от «не выставлены».
    wallpaper=""
    if [[ -x "$dir/theme/wallpaper" ]]; then
        p="$("$dir/theme/wallpaper" 2>/dev/null)"
        [[ -f "$p" ]] && wallpaper="$p"
    fi

    # Логотип живёт У РИГА. Раньше лежал в каталоге свистелки, и «добавить
    # риг» означало положить файл внутрь неё — ровно то, чего контракт избегает.
    logo=""
    [[ -f "$dir/logo.svg" ]] && logo="$dir/logo.svg"

    printf '%s\t%s\t%s\t%s\t%s\n' "$name" "$engine" "$wallpaper" "$role" "$logo"
done < <(rigs_names)
