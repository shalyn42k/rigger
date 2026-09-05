#!/usr/bin/env bash
# bin/rig-new — скелет рига, и он обязан работать сразу.
#
# Проверяем не «файлы создались», а что свистелка новый риг ВИДИТ: набор
# грузится, контракт в нём есть, обход по реестру его находит. Скелет, который
# надо чинить руками после создания, хуже отсутствия скелета.
#
# Отдельно — работа ЧЕРЕЗ СИМЛИНК: риг задуман как отдельный репозиторий,
# на который ссылаются, а не копируют. Если что-то в цепочке резолвит путь
# неверно, ломается именно этот случай.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

failed=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; failed=1; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

REAL="$TMP/real/probe"
LINK="$TMP/linked-probe"
CONF="$TMP/rigs.conf"

mkdir -p "$TMP/real"
"$REPO/bin/rig-new" "$REAL" probe >/dev/null 2>&1 \
    && ok "скелет создан" || bad "rig-new вернул ненулевой код"

# ── обязательное на месте ───────────────────────────────────────────────────
for f in hypr/hyprland.lua role session.sh actions theme/wallpaper; do
    [[ -e "$REAL/$f" ]] && ok "есть $f" || bad "нет $f"
done
[[ -x "$REAL/session.sh" ]]      && ok "session.sh исполняемый"      || bad "session.sh не исполняемый"
[[ -x "$REAL/theme/wallpaper" ]] && ok "theme/wallpaper исполняемый" || bad "theme/wallpaper не исполняемый"

# Всё в actions/ обязано быть исполняемым: неисполняемый файл читается как
# «действия нет», и отличить это от опечатки невозможно.
while read -r f; do
    [[ -z "$f" ]] && continue
    base="$(basename "$f")"
    [[ "$base" == "README" ]] && continue
    [[ -x "$f" ]] && ok "actions/$base исполняемый" || bad "actions/$base не исполняемый"
done < <(find "$REAL/actions" -maxdepth 1 -type f | sort)

# ── риг по симлинку ─────────────────────────────────────────────────────────
ln -s "$REAL" "$LINK"
printf 'probe %s\nactive = %s\n' "$LINK" "$TMP/active" > "$CONF"

out="$(cd "$REPO/lib" && RIGS_CONF="$CONF" lua -e '
    package.path = "./?.lua;" .. package.path
    local rigload = require("rigload")
    local binds, partial = rigload.load("probe", os.getenv("RIGS_CONF"))
    if partial then
        io.write("partial: ", tostring(partial))
    else
        local shared = 0
        for _, b in ipairs(binds) do if b.owner == "shared" then shared = shared + 1 end end
        io.write(#binds, " ", shared)
    end
' 2>&1)"

if [[ "$out" == partial:* ]]; then
    bad "набор по симлинку не загрузился: $out"
else
    read -r total shared <<<"$out"
    (( total > 0 ))  && ok "набор по симлинку загрузился ($total биндов)" \
                     || bad "набор по симлинку пуст"
    # Контракт грузится последним и владеет "shared": без него риг остался бы
    # без свитчера, то есть без способа переключиться обратно.
    (( shared > 0 )) && ok "контракт в наборе есть ($shared биндов shared)" \
                     || bad "контракта в наборе нет"
fi

# ── реестр находит риг по симлинку ──────────────────────────────────────────
source "$REPO/lib/rigs.sh"
got="$(RIGS_CONFIG_OVERRIDE=1 XDG_CONFIG_HOME="$TMP/xdg" bash -c "
    source '$REPO/lib/rigs.sh'
    mkdir -p '$TMP/xdg/rigswitch' && cp '$CONF' '$TMP/xdg/rigswitch/rigs.conf'
    rigs_path probe")"
[[ "$got" == "$LINK" ]] && ok "реестр отдаёт путь-симлинк как объявлен" \
                        || bad "реестр вернул '$got', ожидался '$LINK'"

exit $failed
