#!/usr/bin/env bash
# Проверка sync_version_state из bin/rig-update.
#
# Зачем. Вендоренный шелл узнаёт свою версию из одного места —
# $XDG_STATE_HOME/<риг>/version, строка <РИГ>_VERSION=. Пишет её ИХ инсталлер,
# которого мы не запускаем (он делает pacman -Syyu и раскладывает свой конфиг
# поверх рига). Пока файла нет, шелл и его updater.py берут вшитый дефолт
# «2.0.0»: 2026-09-04 риг стоял на v2.1.0, а гайд показывал 2.0 и вечно
# предлагал обновиться на то, что уже установлено.
#
# Забрав шелл в вендоринг, мы забрали и обязанность писать этот файл. Тест
# держит её на месте.
set -uo pipefail

BIN="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/bin/rig-update"

# rig-update — скрипт, а не библиотека: этот флаг обрывает его сразу после
# определения функций, до основной работы.
RIG_UPDATE_SOURCE_ONLY=1 source "$BIN"
# rig-update поднимает `set -e` для себя; тест обязан пройти все проверки, а не
# умереть на первой упавшей.
set +e

failed=0
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

check() {
    local name="$1" expected="$2" actual="$3"
    if [[ "$expected" == "$actual" ]]; then
        echo "  ok   $name"
    else
        echo "  FAIL $name"
        printf '       ожидалось: %s\n' "${expected//$'\n'/ ⏎ }"
        printf '       получено:  %s\n' "${actual//$'\n'/ ⏎ }"
        failed=1
    fi
}

# Свежий каталог рига с вендоренным шеллом заданной версии.
make_rig() {
    local name="$1" version="${2:-}" where="${3:-root}"
    local dir="$tmp/$name/shell"
    mkdir -p "$dir/src"
    if [[ -n "$version" ]]; then
        case "$where" in
            root) echo "$version" > "$dir/version.txt" ;;
            src)  echo "$version" > "$dir/src/version.txt" ;;
        esac
    fi
    echo "$dir"
}

# ── версии нет в state — файл создаётся ─────────────────────────────────────
export XDG_STATE_HOME="$tmp/state-fresh"
shell_dir="$(make_rig fresh 2.1.0)"
sync_version_state fresh "$shell_dir" >/dev/null
check "свежая установка: версия записана" \
    "FRESH_VERSION=2.1.0" \
    "$(cat "$XDG_STATE_HOME/fresh/version" 2>/dev/null)"

# ── version.txt лежит в src/ ────────────────────────────────────────────────
export XDG_STATE_HOME="$tmp/state-src"
shell_dir="$(make_rig insrc 3.4.5 src)"
sync_version_state insrc "$shell_dir" >/dev/null
check "version.txt в src/: тоже находится" \
    "INSRC_VERSION=3.4.5" \
    "$(cat "$XDG_STATE_HOME/insrc/version" 2>/dev/null)"

# ── у файла есть соседи: их нельзя потерять ─────────────────────────────────
# Инсталлер рига держит в этом же файле TELEMETRY_ID и ENABLE_TELEMETRY.
# Затереть файл целиком — сбросить их, то есть на следующем запуске выдать
# новый телеметрийный id и включить отправку, от которой отписались.
export XDG_STATE_HOME="$tmp/state-neighbours"
shell_dir="$(make_rig neigh 2.1.0)"
mkdir -p "$XDG_STATE_HOME/neigh"
cat > "$XDG_STATE_HOME/neigh/version" <<'EOF'
TELEMETRY_ID="a1b2c3d4-0000-0000-0000-00000000beef"
NEIGH_VERSION=2.0.0
ENABLE_TELEMETRY=false
EOF
sync_version_state neigh "$shell_dir" >/dev/null
check "соседние ключи переживают запись" \
    'TELEMETRY_ID="a1b2c3d4-0000-0000-0000-00000000beef"
NEIGH_VERSION=2.1.0
ENABLE_TELEMETRY=false' \
    "$(cat "$XDG_STATE_HOME/neigh/version" 2>/dev/null)"

# ── ключа в существующем файле нет — дописать, а не проигнорировать ─────────
export XDG_STATE_HOME="$tmp/state-nokey"
shell_dir="$(make_rig nokey 2.1.0)"
mkdir -p "$XDG_STATE_HOME/nokey"
echo 'ENABLE_TELEMETRY=false' > "$XDG_STATE_HOME/nokey/version"
sync_version_state nokey "$shell_dir" >/dev/null
check "ключа не было: дописан" \
    'ENABLE_TELEMETRY=false
NOKEY_VERSION=2.1.0' \
    "$(cat "$XDG_STATE_HOME/nokey/version" 2>/dev/null)"

# ── у рига нет version.txt — не наше дело, ничего не создаём ────────────────
# Так живёт caelestia: своей версии в этом виде у него нет, и state-каталог,
# созданный впустую, был бы мусором с чужим именем ключа.
export XDG_STATE_HOME="$tmp/state-noversion"
shell_dir="$(make_rig noversion)"
sync_version_state noversion "$shell_dir" >/dev/null
check "нет version.txt: state не создан" \
    "нет" \
    "$([[ -e "$XDG_STATE_HOME/noversion/version" ]] && echo "есть" || echo "нет")"

# ── повторный вызов не плодит строки ────────────────────────────────────────
export XDG_STATE_HOME="$tmp/state-twice"
shell_dir="$(make_rig twice 2.1.0)"
sync_version_state twice "$shell_dir" >/dev/null
sync_version_state twice "$shell_dir" >/dev/null
check "идемпотентность: одна строка версии" \
    "1" \
    "$(grep -c '^TWICE_VERSION=' "$XDG_STATE_HOME/twice/version" 2>/dev/null)"

exit $failed
