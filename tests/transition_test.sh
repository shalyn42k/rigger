#!/usr/bin/env bash
# `rigger transition <rig>`: which look the switcher plays and how long a switch
# usually takes.
#
# Sandboxed: HOME and XDG_* point into a temp dir, exported from inside this
# script — never as a `HOME=x cmd` prefix.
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

# stdout and stderr apart; the exit code in $rc.
run() {
    OUT="$("$REPO/bin/rigger" transition "$@" 2>"$TMP/err")"; rc=$?
    ERR="$(cat "$TMP/err")"
}
# Only the name, which is what the resolution tests are about.
pick() { run "$1"; echo "${OUT%% *}"; }

per_rig() { mkdir -p "$USERRIG/$1"; printf '%b' "$2" > "$USERRIG/$1/transition"; }
rig_own() { printf '%b' "$2" > "$TMP/rigs/$1/transition"; }
global()  { printf '%b' "$1" > "$XDG_CONFIG_HOME/rigger/transition"; }

# ── resolution order ───────────────────────────────────────────────────────
expect "nothing set: sweep" "$(pick alpha)" "sweep"

global 'snap\n'
expect "global file" "$(pick alpha)" "snap"

rig_own alpha 'stages\n'
expect "the rig's own file beats the global one" "$(pick alpha)" "stages"
expect "another rig still gets the global one" "$(pick beta)" "snap"

per_rig alpha 'none\n'
expect "the user's per-rig file beats the rig's own" "$(pick alpha)" "none"

rm "$USERRIG/alpha/transition"
expect "removing the per-rig file ('Default') falls back to the rig's own" "$(pick alpha)" "stages"

# ── the file's format ──────────────────────────────────────────────────────
per_rig alpha '\n# a comment\n\n   snap  \n# more\nsweep\n'
expect "comments, blank lines and spaces are ignored; the first word counts" "$(pick alpha)" "snap"

per_rig alpha 'snap\r\n'
expect "a CRLF line ending" "$(pick alpha)" "snap"

per_rig alpha '# only a comment\n\n'
expect "a file with no value is skipped, the next one is used" "$(pick alpha)" "stages"

per_rig alpha ''
expect "an empty file is skipped" "$(pick alpha)" "stages"

# ── bad values ─────────────────────────────────────────────────────────────
bogus() {
    per_rig alpha "$1"
    run alpha
    expect "$2: plays sweep" "${OUT%% *}" "sweep"
    expect "$2: exit 0" "$rc" "0"
    [[ "$ERR" == 'rigger: unknown transition "'*'" in '"$USERRIG"'/alpha/transition, using sweep' ]] \
        && ok "$2: says so on stderr" || bad "$2: stderr was '$ERR'"
    [[ "$OUT" != *$'\n'* ]] && ok "$2: stdout is one line" || bad "$2: stdout has more than one line"
}
bogus 'fancy\n' "an unknown word"
bogus '../x\n' "a path (../x)"
bogus 'a b\n' "two words (a b)"
bogus '/etc/passwd\n' "an absolute path"
bogus 'Snap\n' "a name in the wrong case"
bogus 'sn$(id)ap\n' "a command substitution"
bogus 'snap.qml\n' "a file name"
rm "$USERRIG/alpha/transition"
mkdir "$USERRIG/alpha/transition"
run alpha
expect "an unreadable file (a directory): plays sweep" "${OUT%% *}" "sweep"
[[ "$ERR" == *"using sweep" ]] && ok "an unreadable file: says so on stderr" || bad "an unreadable file: stderr was '$ERR'"
rmdir "$USERRIG/alpha/transition"

# Control characters in a bad value never reach the terminal.
per_rig alpha 'ev\033[31mil\n'
run alpha
[[ "$ERR" != *$'\033'* ]] && ok "an escape sequence in a bad value is not echoed raw" || bad "an escape reached stderr"
rm "$USERRIG/alpha/transition"

# A transition that exists only as a file in src/switch/transitions is accepted,
# and `..` or a missing file is not.
for n in sweep snap stages none; do
    [[ -f "$REPO/src/switch/transitions/$n.qml" ]] && ok "src/switch/transitions/$n.qml exists" || bad "src/switch/transitions/$n.qml is missing"
done

run nosuchrig
expect "an unknown rig: exit 1" "$rc" "1"
run
expect "no argument: exit 1" "$rc" "1"

# ── expected ms ────────────────────────────────────────────────────────────
rm -f "$USERRIG"/*/transition "$XDG_CONFIG_HOME/rigger/transition" "$TMP/rigs/alpha/transition"
ms() { run "$1"; echo "${OUT#* }"; }
expect "no history: 0" "$(ms alpha)" "0"

# A switch file: header, then the overlay's lines. $1 file, $2 target rig,
# the rest are lines.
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

# Numbers with a leading zero are decimal.
lastsw last-switch alpha 'overlay wallpaper DP-1 0900'
rm -f "$STATE"/last-switch.[1-9]
expect "a leading zero is not octal" "$(ms alpha)" "900"

# The whole line, as the overlay reads it.
global 'snap\n'
lastsw last-switch alpha 'overlay wallpaper DP-1 1800'
run alpha
expect "the answer is '<name> <ms>'" "$OUT" "snap 1800"

# ── writing: rigger rigs transition ────────────────────────────────────────
rm -f "$USERRIG"/*/transition "$XDG_CONFIG_HOME/rigger/transition" "$STATE"/last-switch*
w() { OUT="$("$REPO/bin/rigger" rigs transition "$@" 2>"$TMP/err")"; rc=$?; ERR="$(cat "$TMP/err")"; }

w alpha snap
expect "choose for a rig: exit 0" "$rc" "0"
expect "choose for a rig: the file holds the word" "$(cat "$USERRIG/alpha/transition")" "snap"
expect "choose for a rig: it is what resolves" "$(pick alpha)" "snap"
expect "choose for a rig: another rig is untouched" "$(pick beta)" "sweep"
expect "no temporary file is left behind" "$(find "$USERRIG" "$XDG_CONFIG_HOME/rigger" -name '.transition.*' | wc -l)" "0"

w --global stages
expect "choose for all: the global file" "$(cat "$XDG_CONFIG_HOME/rigger/transition")" "stages"
expect "choose for all: a rig without its own choice follows" "$(pick beta)" "stages"
expect "choose for all: the per-rig choice still wins" "$(pick alpha)" "snap"

w alpha -
expect "Default for a rig removes its file" "$([[ -e "$USERRIG/alpha/transition" ]] && echo there || echo gone)" "gone"
w --global -
expect "Default for all removes the global file" "$([[ -e "$XDG_CONFIG_HOME/rigger/transition" ]] && echo there || echo gone)" "gone"
w alpha -
expect "forgetting what is not there is fine" "$rc" "0"

rig_own beta 'none\n'
w beta snap
expect "a rig's own file is never written" "$(cat "$TMP/rigs/beta/transition")" "none"
w beta -
expect "nor removed" "$(cat "$TMP/rigs/beta/transition")" "none"

w alpha ../x
expect "a bad word is refused: exit 1" "$rc" "1"
w alpha 'snap qml'
expect "a bad word with a space is refused: exit 1" "$rc" "1"
expect "a refused word writes nothing" "$([[ -e "$USERRIG/alpha/transition" ]] && echo there || echo gone)" "gone"
w nosuchrig snap
expect "an unknown rig is refused: exit 1" "$rc" "1"
w
expect "no arguments: exit 1" "$rc" "1"

exit $fail
