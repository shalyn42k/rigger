#!/usr/bin/env bash
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"
export XDG_CONFIG_HOME="$HOME/.config"
export XDG_STATE_HOME="$HOME/.local/state"
mkdir -p "$XDG_CONFIG_HOME/rigger" "$XDG_STATE_HOME/rigger"
CONF="$XDG_CONFIG_HOME/rigger/rigs.conf"
STATE="$XDG_STATE_HOME/rigger"
USERRIG="$XDG_CONFIG_HOME/rigger/rigs"

fail=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; fail=1; }
expect() { [[ "$2" == "$3" ]] && ok "$1" || bad "$1: got '$2', want '$3'"; }

mkrig() {
    mkdir -p "$TMP/rigs/$1/hypr"
    : > "$TMP/rigs/$1/hypr/hyprland.lua"
    printf '%s = %s\n' "$1" "$TMP/rigs/$1" >> "$CONF"
}
: > "$CONF"
mkrig alpha
mkrig beta

run() {
    OUT="$("$REPO/bin/rigger" usual "$@" 2>/dev/null)"; rc=$?
}

run nosuchrig
expect "an unknown rig: exit 1" "$rc" "1"
run
expect "no argument: exit 1" "$rc" "1"

ms() { run "$1"; echo "$OUT"; }
expect "no history: 0" "$(ms alpha)" "0"

lastsw() {
    local f="$1" rig="$2"; shift 2
    { printf 'switch other -> %s 2026-12-20T22:10:10+0100\n' "$rig"; printf '%s\n' "$@"; } > "$STATE/$f"
}
lastsw last-switch alpha 'preflight ok 10 55 45' 'active alpha 1200'
expect "no overlay line: the active line" "$(ms alpha)" "1200"

lastsw last-switch alpha 'active alpha 1200' 'overlay wallpaper DP-1 900'
expect "the overlay's wallpaper line beats the active line" "$(ms alpha)" "900"

lastsw last-switch alpha 'overlay wallpaper DP-1 900' 'overlay wallpaper DP-2 1500' 'active alpha 2000'
expect "the last wallpaper line of a switch counts" "$(ms alpha)" "1500"

lastsw last-switch alpha 'overlay wallpaper DP-1 1000'
lastsw last-switch.1 alpha 'overlay wallpaper DP-1 3000'
lastsw last-switch.2 alpha 'overlay wallpaper DP-1 2000'
expect "an odd count: the middle one" "$(ms alpha)" "2000"

lastsw last-switch.3 alpha 'overlay wallpaper DP-1 4000'
expect "an even count: the mean of the two in the middle" "$(ms alpha)" "2500"

lastsw last-switch.4 beta 'overlay wallpaper DP-1 99999'
lastsw last-switch.5 alpha 'overlay wallpaper DP-1 oops' 'active alpha later'
expect "switches to another rig are ignored" "$(ms alpha)" "2500"
printf 'switch alpha -> alpha 2026-12-20T22:10:10+0100\nactive alpha 100\n' > "$STATE/last-switch.7"
expect "a refresh of the rig that was on is ignored" "$(ms alpha)" "2500"
rm "$STATE/last-switch.7"
expect "and the other rig has its own history" "$(ms beta)" "99999"

printf 'garbage\n' > "$STATE/last-switch.6"
: > "$STATE/last-switch.7"
expect "unreadable history does not break the answer" "$(ms alpha)" "2500"

lastsw last-switch alpha 'overlay wallpaper DP-1 0900'
rm -f "$STATE"/last-switch.[1-9]
expect "a leading zero is not octal" "$(ms alpha)" "900"

mkdir -p "$USERRIG/alpha"
printf 'snap\n' | tee "$USERRIG/alpha/transition" "$TMP/rigs/alpha/transition" "$XDG_CONFIG_HOME/rigger/transition" >/dev/null
run alpha
expect "files that chose a transition for an older rigger are left alone" "$rc $OUT $(cat "$USERRIG/alpha/transition")" "0 900 snap"
OUT="$("$REPO/bin/rigger" rigs list 2>&1)"; rc=$?
expect "and the rigs are read past them" "$rc" "0"
OUT="$("$REPO/bin/rigger" rigs transition alpha snap 2>&1)"; rc=$?
expect "the command that chose one is gone" "$rc" "1"

exit $fail
