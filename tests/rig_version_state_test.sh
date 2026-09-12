#!/usr/bin/env bash
# Checking sync_version_state from bin/rig-update.
#
# Why. A vendored shell learns its version from exactly one place —
# $XDG_STATE_HOME/<rig>/version, the <RIG>_VERSION= line. THEIR installer writes
# it, and we never run it (it does pacman -Syyu and lays its own config over the
# rig). While the file is missing, the shell and its updater.py fall back to a
# built-in "2.0.0": on 2026-09-04 the rig was on v2.1.0 while the guide showed 2.0
# and kept offering an update to what was already installed.
#
# By vendoring the shell we also took over the job of writing this file. This test
# keeps it in place.
set -uo pipefail

BIN="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/bin/rig-update"

# rig-update is a script, not a library: this flag stops it right after the
# function definitions, before its main work.
RIG_UPDATE_SOURCE_ONLY=1 source "$BIN"
# rig-update turns on `set -e` for itself; the test has to run every check rather
# than dying on the first failing one.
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
        printf '       expected: %s\n' "${expected//$'\n'/ ⏎ }"
        printf '       got:      %s\n' "${actual//$'\n'/ ⏎ }"
        failed=1
    fi
}

# A fresh rig directory with a vendored shell of the given version.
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

# ── no version in state — the file is created ──────────────────────────────
export XDG_STATE_HOME="$tmp/state-fresh"
shell_dir="$(make_rig fresh 2.1.0)"
sync_version_state fresh "$shell_dir" >/dev/null
check "a fresh install: the version is written" \
    "FRESH_VERSION=2.1.0" \
    "$(cat "$XDG_STATE_HOME/fresh/version" 2>/dev/null)"

# ── version.txt sits in src/ ───────────────────────────────────────────────
export XDG_STATE_HOME="$tmp/state-src"
shell_dir="$(make_rig insrc 3.4.5 src)"
sync_version_state insrc "$shell_dir" >/dev/null
check "version.txt in src/: found as well" \
    "INSRC_VERSION=3.4.5" \
    "$(cat "$XDG_STATE_HOME/insrc/version" 2>/dev/null)"

# ── the file has neighbours: they mustn't be lost ──────────────────────────
# The rig's installer keeps TELEMETRY_ID and ENABLE_TELEMETRY in the same file.
# Wiping the file would reset them, i.e. issue a new telemetry id on the next run
# and re-enable reporting that was opted out of.
export XDG_STATE_HOME="$tmp/state-neighbours"
shell_dir="$(make_rig neigh 2.1.0)"
mkdir -p "$XDG_STATE_HOME/neigh"
cat > "$XDG_STATE_HOME/neigh/version" <<'EOF'
TELEMETRY_ID="a1b2c3d4-0000-0000-0000-00000000beef"
NEIGH_VERSION=2.0.0
ENABLE_TELEMETRY=false
EOF
sync_version_state neigh "$shell_dir" >/dev/null
check "neighbouring keys survive the write" \
    'TELEMETRY_ID="a1b2c3d4-0000-0000-0000-00000000beef"
NEIGH_VERSION=2.1.0
ENABLE_TELEMETRY=false' \
    "$(cat "$XDG_STATE_HOME/neigh/version" 2>/dev/null)"

# ── the key isn't in an existing file — append it, don't ignore it ─────────
export XDG_STATE_HOME="$tmp/state-nokey"
shell_dir="$(make_rig nokey 2.1.0)"
mkdir -p "$XDG_STATE_HOME/nokey"
echo 'ENABLE_TELEMETRY=false' > "$XDG_STATE_HOME/nokey/version"
sync_version_state nokey "$shell_dir" >/dev/null
check "the key was missing: it's appended" \
    'ENABLE_TELEMETRY=false
NOKEY_VERSION=2.1.0' \
    "$(cat "$XDG_STATE_HOME/nokey/version" 2>/dev/null)"

# ── the rig has no version.txt — not our business, create nothing ──────────
# That's how caelestia lives: it has no version of this kind, and a state directory
# created for nothing would be junk with someone else's key name.
export XDG_STATE_HOME="$tmp/state-noversion"
shell_dir="$(make_rig noversion)"
sync_version_state noversion "$shell_dir" >/dev/null
check "no version.txt: no state is created" \
    "no" \
    "$([[ -e "$XDG_STATE_HOME/noversion/version" ]] && echo "yes" || echo "no")"

# ── a repeated call doesn't multiply lines ─────────────────────────────────
export XDG_STATE_HOME="$tmp/state-twice"
shell_dir="$(make_rig twice 2.1.0)"
sync_version_state twice "$shell_dir" >/dev/null
sync_version_state twice "$shell_dir" >/dev/null
check "idempotent: a single version line" \
    "1" \
    "$(grep -c '^TWICE_VERSION=' "$XDG_STATE_HOME/twice/version" 2>/dev/null)"

exit $failed
