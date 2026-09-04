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
        echo "$HOME/dotfiles/rigs.conf"
    fi
}

# Путь рига по имени. Незаявленное имя — пустой вывод и ненулевой код.
rigs_path() {
    local name="$1"
    local out
    out="$(awk -v want="$name" '
        /^[[:space:]]*#/ { next }
        NF >= 2 && $1 == want { $1 = ""; sub(/^[[:space:]]+/, ""); print; exit }
    ' "$(rigs_config)")"
    [[ -n "$out" ]] || return 1
    echo "${out/#\~/$HOME}"
}

# Имена всех объявленных ригов, по одному в строке, в порядке файла.
rigs_names() {
    awk '/^[[:space:]]*#/ { next } NF >= 2 { print $1 }' "$(rigs_config)"
}
