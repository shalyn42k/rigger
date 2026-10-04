#!/usr/bin/env bash
# `kbm set` writes the contract the compositor actually reads.
#
# contract.lua prefers ~/.config/rigger/contract.conf over the one shipped in the
# repo (which is empty on purpose). bin/kbm used to default to the shipped one,
# so every `kbm set` from the settings window answered "the contract has no
# action" for a contract that plainly had it.
#
# Sandboxed: HOME and XDG_* point into a temp dir, exported from inside this
# script, and the repo's own contract.conf is checked to be untouched.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"
export XDG_CONFIG_HOME="$HOME/.config"
export XDG_STATE_HOME="$HOME/.local/state"
unset KBM_CONTRACT
mkdir -p "$XDG_CONFIG_HOME/rigger" "$XDG_STATE_HOME"

shipped="$REPO/.config/hypr-shared/contract.conf"
before="$(sha1sum "$shipped")"
user="$XDG_CONFIG_HOME/rigger/contract.conf"
printf 'launcher = SHIFT + TAB\n' > "$user"

fail=0
check() { if eval "$2"; then echo "  ok   $1"; else echo "  FAIL $1"; fail=1; fi; }

out="$("$REPO/bin/kbm" set launcher "SUPER + L" 2>&1)" || true
check "set succeeds against the user's contract" '[[ "$out" == *done* ]]'
check "the user's contract has the new combo" 'grep -q "^launcher *= *SUPER + L" "$user"'
check "the shipped contract is untouched" '[[ "$(sha1sum "$shipped")" == "$before" ]]'

rm "$user"
out="$("$REPO/bin/kbm" set launcher "SUPER + L" 2>&1)" || true
check "without a user contract the shipped one is used (and refuses)" '[[ "$out" == *"no action"* ]]'
check "the shipped contract is still untouched" '[[ "$(sha1sum "$shipped")" == "$before" ]]'

exit $fail
