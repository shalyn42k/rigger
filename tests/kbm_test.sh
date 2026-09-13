#!/usr/bin/env bash
# bin/kbm — the keybind manager.
#
# Writes ONLY to contract.conf, a file that belongs to the switcher. It
# deliberately never writes into rigs: serpantinum keeps its default binds in a
# submodule, and `rig-update` overwrites it with `checkout --force` — an edit
# there would only last until the rig's first update.
#
# Every write has to be validated BEFORE it replaces the real file: a broken
# contract.conf breaks the compositor's config load, i.e. it costs a session.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
KBM="$REPO/bin/kbm"

failed=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; failed=1; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
CONF="$TMP/contract.conf"

# `kbm set` loads every rig to report a conflict, and loading a rig reaches
# contract-binds.lua's remember(), which writes
# $XDG_STATE_HOME/rigswitch/contract-applied — the user's real one unless it's
# pointed elsewhere. A test must not write to the machine it runs on.
export XDG_STATE_HOME="$TMP/state"

fresh() {
    cat > "$CONF" <<'EOF'
launcher = SHIFT + TAB
shell    = SUPER + M
lock     = SUPER + F1 | locked
EOF
}

# ── reading ─────────────────────────────────────────────────────────────────
fresh
out="$(KBM_CONTRACT="$CONF" "$KBM" contract 2>&1)"
if [[ "$out" == *"launcher"*"SHIFT + TAB"* ]]; then
    ok "contract prints actions and combos"
else
    bad "contract printed: $out"
fi

# ── changing a combo ────────────────────────────────────────────────────────
fresh
if KBM_CONTRACT="$CONF" "$KBM" set launcher "SUPER + SPACE" >/dev/null 2>&1; then
    if grep -q '^launcher *= *SUPER + SPACE' "$CONF"; then
        ok "set changes the combo in the file"
    else
        bad "set succeeded, but the file didn't change: $(grep launcher "$CONF")"
    fi
else
    bad "set returned a non-zero code"
fi

# The other lines are untouched.
fresh
KBM_CONTRACT="$CONF" "$KBM" set launcher "SUPER + SPACE" >/dev/null 2>&1
if grep -q '^lock *= *SUPER + F1 | locked' "$CONF"; then
    ok "neighbouring lines and flags are preserved"
else
    bad "neighbouring lines are damaged: $(cat "$CONF")"
fi

# ── refusals ────────────────────────────────────────────────────────────────
fresh
if KBM_CONTRACT="$CONF" "$KBM" set launcher "SUPER + M" >/dev/null 2>&1; then
    bad "a taken combo must be rejected"
else
    ok "a combo taken by another action is rejected"
fi

fresh
if KBM_CONTRACT="$CONF" "$KBM" set launcher "SUPER + SHIFT + D" >/dev/null 2>&1; then
    bad "the switcher combo must be rejected"
else
    ok "the switcher combo is rejected"
fi

fresh
if KBM_CONTRACT="$CONF" "$KBM" set no-such-action "SUPER + Z" >/dev/null 2>&1; then
    bad "an unknown action must be rejected"
else
    ok "an unknown action is rejected"
fi

# ── the real file isn't damaged by a refusal ────────────────────────────────
fresh
before="$(cat "$CONF")"
KBM_CONTRACT="$CONF" "$KBM" set launcher "SUPER + M" >/dev/null 2>&1 || true
if [[ "$before" == "$(cat "$CONF")" ]]; then
    ok "a rejected edit left the file alone"
else
    bad "the file changed despite the refusal"
fi

# ── the project's real contract stays valid ─────────────────────────────────
if "$KBM" contract >/dev/null 2>&1; then
    ok "the real contract.conf is readable"
else
    bad "the real contract.conf isn't readable"
fi

exit $failed
