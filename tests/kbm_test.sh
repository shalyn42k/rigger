#!/usr/bin/env bash
# bin/kbm — менеджер биндов.
#
# Пишет ТОЛЬКО в contract.conf, файл самой свистелки. В риги не пишет
# сознательно: у serpantinum дефолтные бинды лежат в сабмодуле, и `rig-update`
# затирает его через `checkout --force` — правка там прожила бы до первого
# обновления рига.
#
# Каждая запись обязана быть проверена ДО того, как заменит рабочий файл:
# испорченный contract.conf ломает загрузку конфига композитора, то есть стоит
# сессии.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
KBM="$REPO/bin/kbm"

failed=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; failed=1; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
CONF="$TMP/contract.conf"

fresh() {
    cat > "$CONF" <<'EOF'
launcher = SHIFT + TAB
shell    = SUPER + M
lock     = SUPER + F1 | locked
EOF
}

# ── чтение ──────────────────────────────────────────────────────────────────
fresh
out="$(KBM_CONTRACT="$CONF" "$KBM" contract 2>&1)"
if [[ "$out" == *"launcher"*"SHIFT + TAB"* ]]; then
    ok "contract печатает действия и комбы"
else
    bad "contract напечатал: $out"
fi

# ── смена комбы ─────────────────────────────────────────────────────────────
fresh
if KBM_CONTRACT="$CONF" "$KBM" set launcher "SUPER + SPACE" >/dev/null 2>&1; then
    if grep -q '^launcher *= *SUPER + SPACE' "$CONF"; then
        ok "set меняет комбу в файле"
    else
        bad "set отработал, но файл не изменился: $(grep launcher "$CONF")"
    fi
else
    bad "set вернул ненулевой код"
fi

# Остальные строки не пострадали.
fresh
KBM_CONTRACT="$CONF" "$KBM" set launcher "SUPER + SPACE" >/dev/null 2>&1
if grep -q '^lock *= *SUPER + F1 | locked' "$CONF"; then
    ok "соседние строки и флаги сохранены"
else
    bad "соседние строки испорчены: $(cat "$CONF")"
fi

# ── отказы ──────────────────────────────────────────────────────────────────
fresh
if KBM_CONTRACT="$CONF" "$KBM" set launcher "SUPER + M" >/dev/null 2>&1; then
    bad "занятая комба обязана отклоняться"
else
    ok "занятая другим действием комба отклонена"
fi

fresh
if KBM_CONTRACT="$CONF" "$KBM" set launcher "SUPER + SHIFT + D" >/dev/null 2>&1; then
    bad "комба свитчера обязана отклоняться"
else
    ok "комба свитчера отклонена"
fi

fresh
if KBM_CONTRACT="$CONF" "$KBM" set no-such-action "SUPER + Z" >/dev/null 2>&1; then
    bad "неизвестное действие обязано отклоняться"
else
    ok "неизвестное действие отклонено"
fi

# ── рабочий файл не портится при отказе ─────────────────────────────────────
fresh
before="$(cat "$CONF")"
KBM_CONTRACT="$CONF" "$KBM" set launcher "SUPER + M" >/dev/null 2>&1 || true
if [[ "$before" == "$(cat "$CONF")" ]]; then
    ok "отклонённая правка не тронула файл"
else
    bad "файл изменился, несмотря на отказ"
fi

# ── настоящий контракт проекта остаётся валидным ────────────────────────────
if "$KBM" contract >/dev/null 2>&1; then
    ok "настоящий contract.conf читается"
else
    bad "настоящий contract.conf не читается"
fi

exit $failed
