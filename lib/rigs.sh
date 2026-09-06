# Реестр ригов для bash-потребителей. Подключается через source.
#
# Тот же rigs.conf, что читает lib/rigs.lua. Отдельная реализация на awk, а не
# вызов lua, по одной причине: rigdo срабатывает на каждое нажатие контрактной
# комбы, и поднимать там интерпретатор ради одной строки конфига — заметная
# задержка на пути, который обязан быть мгновенным.
#
# Формат и семантика обязаны совпадать с lua-версией; расхождение поймает
# tests/rigs_parity_test.sh.

# Путь к конфигу: пользовательский перебивает проектный.
rigs_config() {
    local xdg="${XDG_CONFIG_HOME:-$HOME/.config}"
    if [[ -f "$xdg/rigswitch/rigs.conf" ]]; then
        echo "$xdg/rigswitch/rigs.conf"
    else
        # Проектный конфиг — рядом с этим модулем, а не по вшитому пути:
        # репозиторий должен работать из любого каталога.
        echo "$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd)/rigs.conf"
    fi
}

# Путь рига по имени. Незаявленное имя — пустой вывод и ненулевой код.
rigs_path() {
    local name="$1"
    local out
    out="$(awk -v want="$name" '
        /^[[:space:]]*#/ { next }
        $2 == "=" { next }                      # директива, не риг
        NF >= 2 && $1 == want { $1 = ""; sub(/^[[:space:]]+/, ""); print; exit }
    ' "$(rigs_config)")"
    [[ -n "$out" ]] || return 1
    echo "${out/#\~/$HOME}"
}

# Имена всех объявленных ригов, по одному в строке, в порядке файла.
rigs_names() {
    # Строки вида «ключ = значение» — директивы (active), а не риги.
    awk '/^[[:space:]]*#/ { next } $2 == "=" { next } NF >= 2 { print $1 }' "$(rigs_config)"
}

# Симлинк на активный риг.
#
# Это не «ещё один путь к ригам», а точка опоры всей раскладки: ~/.config/hypr,
# gtk-4.0, qt6ct и matugen — симлинки ВНУТРЬ него. Поэтому он обязан оставаться
# одним стабильным путём, даже когда риги разъедутся по своим репозиториям, и
# определён ровно здесь — чтобы переезд был правкой одной строки.
rigs_active_link() {
    [[ -n "${RIGS_ACTIVE_LINK:-}" ]] && { echo "$RIGS_ACTIVE_LINK"; return; }
    local from_conf
    from_conf="$(awk '/^[[:space:]]*#/ { next }
                      $1 == "active" && $2 == "=" { print $3; exit }' "$(rigs_config)")"
    [[ -n "$from_conf" ]] || { echo "rigs: в rigs.conf нет строки «active = <путь>»" >&2; return 1; }
    echo "${from_conf/#\~/$HOME}"
}

# Имя активного рига, либо пустая строка и ненулевой код.
rigs_active() {
    local link
    link="$(rigs_active_link)"
    [[ -L "$link" ]] || return 1
    basename "$(readlink -f "$link")"
}

# Корень ЛИЧНОЙ репы дотфайлов — не проекта. Оттуда берутся вещи, которые
# принадлежат пользователю, а не свистелке: шаблон баннера fastfetch, bin/
# личных скриптов. До сплита это был один и тот же каталог, поэтому в коде
# стояло $HOME/rigger — и после сплита такие пути стали указывать в пустоту.
#
# Только для bash: единственный потребитель — dotprofile. В lib/rigs.lua
# зеркала нет намеренно, там это никому не нужно; tests/rigs_parity_test.sh
# сверяет список ригов и пути, директивы в парность не входят.
rigs_dotfiles_dir() {
    [[ -n "${RIGS_DOTFILES_DIR:-}" ]] && { echo "$RIGS_DOTFILES_DIR"; return; }
    local from_conf
    from_conf="$(awk '/^[[:space:]]*#/ { next }
                      $1 == "dotfiles" && $2 == "=" { print $3; exit }' "$(rigs_config)")"
    [[ -n "$from_conf" ]] || { echo "rigs: в rigs.conf нет строки «dotfiles = <путь>»" >&2; return 1; }
    echo "${from_conf/#\~/$HOME}"
}

# Каталог состояния свистелки: что она помнит между запусками.
rigs_state_dir() {
    echo "${XDG_STATE_HOME:-$HOME/.local/state}/rigswitch"
}
