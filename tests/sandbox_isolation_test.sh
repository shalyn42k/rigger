#!/usr/bin/env bash
# The test helpers' own isolation — a test must not touch the machine it runs on.
#
# Both helpers sandbox HOME and XDG_CONFIG_HOME. XDG_STATE_HOME was the one left
# out, and the gap was not theoretical: every test that loads a rig reaches
# contract-binds.lua's remember(), whose applied_file falls back to
# $HOME/.local/state — and shadow_home symlinks $HOME/.local straight through to
# the real one. The suite rewrote the user's real
# ~/.local/state/rigswitch/contract-applied on every run, which is the one shared,
# real, mutable path it still touched.
#
# The last case guards sandbox_xdg's exit code instead. Under LuaJIT os.execute
# returns the exit CODE, and 1 is truthy, so `ok and 0 or 1` turned a FAILING
# sandboxed test into a pass. Silently green is worse than the thing it guards, so
# the check runs under every interpreter tests/run.sh might pick.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

failed=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; failed=1; }

# ── shadow_home ─────────────────────────────────────────────────────────────
#
# In a subshell: the helper exports into the shell that sourced it, and this
# script has to keep its own environment to run the rest of the cases in.
SHADOW="$TMP/shadow"
env_dump="$(
    source "$REPO/tests/shadow_home.sh"
    shadow_home "$SHADOW" "$REPO/.config/hypr-shared" >/dev/null 2>&1
    printf '%s\n%s\n%s\n' "$HOME" "${XDG_CONFIG_HOME:-}" "${XDG_STATE_HOME:-}"
)"
shadow_HOME="$(sed -n 1p <<<"$env_dump")"
shadow_CONFIG="$(sed -n 2p <<<"$env_dump")"
shadow_STATE="$(sed -n 3p <<<"$env_dump")"

for pair in "HOME:$shadow_HOME" "XDG_CONFIG_HOME:$shadow_CONFIG" "XDG_STATE_HOME:$shadow_STATE"; do
    name="${pair%%:*}"
    value="${pair#*:}"
    if [[ -z "$value" ]]; then
        bad "shadow_home leaves $name unset"
    elif [[ "$value" != "$SHADOW"/* ]]; then
        bad "shadow_home points $name outside the sandbox: $value"
    else
        ok "shadow_home sandboxes $name"
    fi
done

# The specific path the suite was writing to. Named literally rather than derived,
# because the whole point is that it must not resolve to the real home any more.
if [[ -n "$shadow_STATE" && "$shadow_STATE/rigswitch" != "$HOME"/* ]]; then
    ok "a rig load's contract-applied no longer lands in the real home"
else
    bad "contract-applied would still be written under $HOME"
fi

# ── sandbox_xdg ─────────────────────────────────────────────────────────────

# Only interpreters that exist. tests/run.sh takes the first of these it finds, so
# a guarantee that holds for one of them and not the others is no guarantee.
interpreters=()
for name in lua lua5.4 luajit; do
    path="$(command -v "$name" 2>/dev/null)" && interpreters+=("$path")
done
if (( ${#interpreters[@]} == 0 )); then
    echo "  skip  no lua interpreter found"
    exit $failed
fi

cat > "$TMP/state_probe.lua" <<EOF
package.path = "$REPO/tests/?.lua;$REPO/lib/?.lua;" .. package.path
require("sandbox_xdg").ensure(false)
print(os.getenv("XDG_STATE_HOME") or "")
EOF

cat > "$TMP/failing_probe.lua" <<EOF
package.path = "$REPO/tests/?.lua;$REPO/lib/?.lua;" .. package.path
require("sandbox_xdg").ensure(false)
os.exit(1)
EOF

for interp in "${interpreters[@]}"; do
    short="$(basename "$interp")"

    state="$("$interp" "$TMP/state_probe.lua" 2>/dev/null | tail -1)"
    if [[ -z "$state" ]]; then
        bad "sandbox_xdg ($short) leaves XDG_STATE_HOME unset in the sandboxed child"
    elif [[ "$state" == "$HOME"/* ]]; then
        bad "sandbox_xdg ($short) points XDG_STATE_HOME at the real home: $state"
    else
        ok "sandbox_xdg ($short) sandboxes XDG_STATE_HOME"
    fi

    "$interp" "$TMP/failing_probe.lua" >/dev/null 2>&1
    if (( $? == 0 )); then
        bad "sandbox_xdg ($short) turned a failing sandboxed test into a pass"
    else
        ok "sandbox_xdg ($short) carries a failing child's exit code out"
    fi
done

exit $failed
