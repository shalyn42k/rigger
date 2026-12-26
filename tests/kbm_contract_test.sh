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

# A failed rename of the contract is a failure, not a printed success. LUA_INIT
# makes the standalone lua fail the final rename of contract.conf; it is set for
# this one call only.
FAIL_RENAME='local r = os.rename; os.rename = function(a, b) if tostring(b):match("contract%.conf$") then return nil, "injected failure" end return r(a, b) end'
printf 'launcher = SHIFT + TAB\n' > "$user"
kept="$(sha1sum "$user")"
code=0
out="$(LUA_INIT="$FAIL_RENAME" "$REPO/bin/kbm" set launcher "SUPER + L" 2>&1)" || code=$?
check "set with a failing rename exits non-zero" '[[ $code -ne 0 ]]'
check "set with a failing rename says it couldn't replace" '[[ "$out" == *"couldn'"'"'t replace"* ]]'
check "set with a failing rename does not claim to be done" '[[ "$out" != *done* ]]'
check "the user's contract is byte-identical" '[[ "$(sha1sum "$user")" == "$kept" ]]'
check "no temp file is left behind" '[[ ! -e "$user.kbm-new" ]]'
out="$("$REPO/bin/kbm" set launcher "SUPER + L" 2>&1)" || true
check "without LUA_INIT set works again" '[[ "$out" == *done* ]]'

# Which rig has which action: the user's own for a rig counts, as in rigdo.
mkdir -p "$TMP/bare/hypr" "$XDG_CONFIG_HOME/rigger/rigs/bare/actions"; : > "$TMP/bare/hypr/hyprland.lua"
printf 'bare = %s\n' "$TMP/bare" > "$XDG_CONFIG_HOME/rigger/rigs.conf"
printf 'launcher = SHIFT + TAB\nlock = SUPER + F1\n' > "$user"
: > "$XDG_CONFIG_HOME/rigger/rigs/bare/actions/launcher"
out="$("$REPO/bin/kbm" contract 2>&1)" || true
check "an action on rigger's side is a yes" 'grep -q "^launcher .*yes" <<< "$out"'
check "a missing one is not" 'grep "^lock " <<< "$out" | grep -qv yes'

exit $fail
