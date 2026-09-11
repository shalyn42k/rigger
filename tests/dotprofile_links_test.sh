#!/usr/bin/env bash
# bin/dotprofile — раскладка симлинков в ~/.config не уничтожает чужие файлы.
#
# У человека, который впервые ставит свистелку, в ~/.config/hypr и gtk-* лежат
# НАСТОЯЩИЕ каталоги — его рабочий конфиг. Раньше ensure_links делал по ним
# `rm -rf` без бэкапа, и первый же свитч стирал конфиг молча.
#
# Контракт, который проверяем:
#   * настоящий каталог уезжает в <каталог>.pre-rig, на его место — симлинк;
#   * риг, у которого этого каталога нет, возвращает пользователю оригинал;
#   * бэкап уже занят — стадия links падает и не трогает ни каталог, ни бэкап;
#   * `dotprofile update` отказывается работать поверх настоящего каталога.
#
# Всё — в песочнице: HOME подменён, реальный ~/.config тест не видит.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

failed=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; failed=1; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

SANDBOX="$TMP/home"
RIGS="$TMP/rigs"
CFG="$SANDBOX/.config"

# alpha отдаёт hypr и gtk-3.0, beta — только hypr.
mkdir -p "$RIGS/alpha/hypr" "$RIGS/alpha/gtk-3.0" "$RIGS/beta/hypr" "$CFG/rigswitch"
echo rig > "$RIGS/alpha/gtk-3.0/settings.ini"
cat > "$CFG/rigswitch/rigs.conf" <<EOF
alpha $RIGS/alpha
beta  $RIGS/beta
active   = $RIGS/active
dotfiles = $TMP/dotfiles
EOF

# Команда в песочнице. Всё, что могло бы увести пути наружу, снято.
dp() {
    env -u XDG_CONFIG_HOME -u XDG_STATE_HOME -u RIGS_ACTIVE_LINK -u RIGS_DOTFILES_DIR \
        HOME="$SANDBOX" PATH="/usr/bin:/bin" \
        bash "$REPO/bin/dotprofile" "$@" </dev/null 2>&1
}

content() { cat "$1" 2>/dev/null || echo "<нет файла>"; }

# ── A. первый свитч: настоящий каталог уезжает в бэкап ──────────────────────
mkdir -p "$CFG/gtk-3.0" "$CFG/hypr"
echo mine > "$CFG/gtk-3.0/user.ini"
echo mine > "$CFG/hypr/hyprland.conf"

dp switch alpha --links-only >/dev/null

for d in gtk-3.0 hypr; do
    if [[ -L "$CFG/$d" && "$(readlink -f "$CFG/$d")" == "$RIGS/alpha/$d" ]]; then
        ok "A: ~/.config/$d — симлинк на риг"
    else
        bad "A: ~/.config/$d не стал симлинком на риг"
    fi
done
[[ "$(content "$CFG/gtk-3.0.pre-rig/user.ini")" == mine ]] \
    && ok "A: пользовательский gtk-3.0 сохранён в gtk-3.0.pre-rig" \
    || bad "A: пользовательский gtk-3.0 потерян (в бэкапе: $(content "$CFG/gtk-3.0.pre-rig/user.ini"))"
[[ "$(content "$CFG/hypr.pre-rig/hyprland.conf")" == mine ]] \
    && ok "A: пользовательский hypr сохранён в hypr.pre-rig" \
    || bad "A: пользовательский hypr потерян (в бэкапе: $(content "$CFG/hypr.pre-rig/hyprland.conf"))"

# ── B. риг без каталога возвращает оригинал ─────────────────────────────────
dp switch beta --links-only >/dev/null

if [[ -d "$CFG/gtk-3.0" && ! -L "$CFG/gtk-3.0" && "$(content "$CFG/gtk-3.0/user.ini")" == mine ]]; then
    ok "B: у beta нет gtk-3.0 — пользователю вернулся его каталог"
else
    bad "B: пользовательский gtk-3.0 не вернулся на место"
fi
[[ ! -e "$CFG/gtk-3.0.pre-rig" ]] \
    && ok "B: бэкап gtk-3.0 израсходован" \
    || bad "B: gtk-3.0.pre-rig остался рядом с восстановленным каталогом"
[[ "$(content "$CFG/hypr.pre-rig/hyprland.conf")" == mine ]] \
    && ok "B: бэкап hypr не тронут — beta hypr отдаёт" \
    || bad "B: бэкап hypr пропал"

# ── C. бэкап уже занят: отказ, ничего не трогаем ────────────────────────────
rm -rf "$CFG/gtk-3.0" "$CFG/gtk-3.0.pre-rig"
mkdir -p "$CFG/gtk-3.0" "$CFG/gtk-3.0.pre-rig"
echo second > "$CFG/gtk-3.0/user.ini"
echo first  > "$CFG/gtk-3.0.pre-rig/user.ini"

out="$(dp switch alpha --links-only)"

[[ "$out" == *"stage links fail"* ]] \
    && ok "C: стадия links сообщила о провале" \
    || bad "C: стадия links не упала при занятом бэкапе"
[[ ! -L "$CFG/gtk-3.0" && "$(content "$CFG/gtk-3.0/user.ini")" == second ]] \
    && ok "C: каталог не тронут" \
    || bad "C: каталог затёрт (сейчас: $(content "$CFG/gtk-3.0/user.ini"))"
[[ "$(content "$CFG/gtk-3.0.pre-rig/user.ini")" == first ]] \
    && ok "C: прежний бэкап не тронут" \
    || bad "C: прежний бэкап затёрт (сейчас: $(content "$CFG/gtk-3.0.pre-rig/user.ini"))"

# ── D. update поверх настоящего каталога — отказ ────────────────────────────
rm -rf "$CFG/gtk-3.0.pre-rig"
dp switch alpha --links-only >/dev/null   # привести раскладку в порядок
rm -f "$CFG/gtk-3.0"
mkdir -p "$CFG/gtk-3.0"
echo mine > "$CFG/gtk-3.0/user.ini"

dp update alpha >/dev/null
rc=$?

[[ $rc -ne 0 ]] \
    && ok "D: update отказался (код $rc)" \
    || bad "D: update вернул 0 поверх настоящего каталога"
[[ ! -L "$CFG/gtk-3.0" && "$(content "$CFG/gtk-3.0/user.ini")" == mine ]] \
    && ok "D: пользовательский gtk-3.0 цел" \
    || bad "D: update уничтожил пользовательский gtk-3.0"

exit $failed
