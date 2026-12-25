#!/usr/bin/env bash
# A rig's logo and wallpaper: found where dotfiles usually keep them, and
# overridable from rigger's side without touching the rig.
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

fail=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; fail=1; }
expect() { [[ "$2" == "$3" ]] && ok "$1" || bad "$1: got '$2', want '$3'"; }

# A rig: <dir>/<hypr location>/hyprland.lua, registered under a name.
mkrig() {
    local name="$1" hypr="$2"
    mkdir -p "$TMP/rigs/$name/$hypr"
    : > "$TMP/rigs/$name/$hypr/hyprland.lua"
    printf '%s = %s\n' "$name" "$TMP/rigs/$name" >> "$CONF"
}
img() { mkdir -p "$(dirname "$1")"; printf 'x' > "$1"; }
# One field of `rigger scan`: 3 is the wallpaper, 5 the logo.
scan() { "$REPO/bin/rigger" scan | awk -F'\t' -v n="$1" -v f="$2" '$1 == n { print $f }'; }
r() { "$REPO/bin/rigger" rigs "$@" 2>&1; }

: > "$CONF"

# ── logo ────────────────────────────────────────────────────────────────────
mkrig plain hypr
expect "no logo anywhere: empty" "$(scan plain 5)" ""

mkrig rootsvg hypr
img "$TMP/rigs/rootsvg/logo.svg"
img "$TMP/rigs/rootsvg/logo.png"
expect "logo.svg in the root, svg over png" "$(scan rootsvg 5)" "$TMP/rigs/rootsvg/logo.svg"

mkrig named .config/hypr
img "$TMP/rigs/named/assets/named.png"
expect "<rig name>.png under assets/" "$(scan named 5)" "$TMP/rigs/named/assets/named.png"

mkrig gh dots/.config/hypr
img "$TMP/rigs/gh/.github/assets/Logo.SVG"
expect "Logo.SVG under .github/assets, any case" "$(scan gh 5)" "$TMP/rigs/gh/.github/assets/Logo.SVG"

svg() { mkdir -p "$(dirname "$1")"; printf '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 %s %s"/>' "$2" "$3" > "$1"; }

mkrig project dots/.config/hypr
svg "$TMP/rigs/project/.github/assets/illogical-impulse.svg" 100 100
expect "the one square svg in .github/assets, whatever it is called" \
    "$(scan project 5)" "$TMP/rigs/project/.github/assets/illogical-impulse.svg"

# end-4: a wordmark (logo + name, 6885x1824) in .github/assets, the square
# mark installed as an icon. The wordmark is unreadable in a square slot.
mkrig wordmark dots/.config/hypr
svg "$TMP/rigs/wordmark/.github/assets/illogical-impulse.svg" 6884.9998 1824
svg "$TMP/rigs/wordmark/dots/.local/share/icons/illogical-impulse.svg" 1635 1635
expect "a square icon over a wide wordmark" \
    "$(scan wordmark 5)" "$TMP/rigs/wordmark/dots/.local/share/icons/illogical-impulse.svg"

mkrig onlywide hypr
svg "$TMP/rigs/onlywide/assets/banner.svg" 1200 300
expect "a wordmark alone is not taken for a logo" "$(scan onlywide 5)" ""

# ── wallpaper ───────────────────────────────────────────────────────────────
expect "no wallpaper anywhere: empty" "$(scan plain 3)" ""

mkrig paper .config/hypr
img "$TMP/rigs/paper/.config/hypr/walls/sea.png"
printf 'preload = ~/.config/hypr/walls/sea.png\nwallpaper = ,~/.config/hypr/walls/sea.png\n' \
    > "$TMP/rigs/paper/.config/hypr/hyprpaper.conf"
expect "hyprpaper.conf, its ~/.config path mapped into the rig" \
    "$(scan paper 3)" "$TMP/rigs/paper/.config/hypr/walls/sea.png"

mkrig newpaper hypr
img "$TMP/rigs/newpaper/hypr/bg.jpg"
printf 'wallpaper {\n    monitor =\n    path = ~/.config/hypr/bg.jpg\n}\n' > "$TMP/rigs/newpaper/hypr/hyprpaper.conf"
expect "hyprpaper.conf in the block format" "$(scan newpaper 3)" "$TMP/rigs/newpaper/hypr/bg.jpg"

mkrig folder hypr
img "$TMP/rigs/folder/wallpapers/b.jpg"
img "$TMP/rigs/folder/wallpapers/a.png"
img "$TMP/rigs/folder/wallpapers/notes.txt"
expect "the first image in wallpapers/" "$(scan folder 3)" "$TMP/rigs/folder/wallpapers/a.png"

mkrig single hypr
img "$TMP/rigs/single/assets/wallpaper.webp"
expect "a file called wallpaper.* anywhere shallow" "$(scan single 3)" "$TMP/rigs/single/assets/wallpaper.webp"

mkrig deep dots/.config/hypr
img "$TMP/rigs/deep/dots/.config/quickshell/ii/assets/images/default_wallpaper.png"
expect "a *wallpaper* image deep inside the config" \
    "$(scan deep 3)" "$TMP/rigs/deep/dots/.config/quickshell/ii/assets/images/default_wallpaper.png"

mkrig bgname hypr
img "$TMP/rigs/bgname/assets/bg_light.png"
img "$TMP/rigs/bgname/assets/bg_dark.jpg"
expect "bg_*.jpg in assets, dark preferred" "$(scan bgname 3)" "$TMP/rigs/bgname/assets/bg_dark.jpg"

mkrig broken hypr
printf 'wallpaper = ,/nowhere/at/all.png\n' > "$TMP/rigs/broken/hypr/hyprpaper.conf"
expect "a hyprpaper path that doesn't exist is not reported" "$(scan broken 3)" ""

# ── chosen from rigger's side ───────────────────────────────────────────────
img "$TMP/pick/mine.png"
before="$(find "$TMP/rigs/rootsvg" -type f | sort | sha1sum)"
r logo rootsvg "$TMP/pick/mine.png" >/dev/null
expect "a chosen logo wins over the rig's" "$(scan rootsvg 5)" "$XDG_CONFIG_HOME/rigger/rigs/rootsvg/logo.png"
expect "choosing a logo writes nothing into the rig" "$(find "$TMP/rigs/rootsvg" -type f | sort | sha1sum)" "$before"

img "$TMP/pick/other.svg"
r logo rootsvg "$TMP/pick/other.svg" >/dev/null
expect "a second choice replaces the first, whatever its format" \
    "$(ls "$XDG_CONFIG_HOME/rigger/rigs/rootsvg/" | grep -c '^logo\.')" "1"

r logo rootsvg - >/dev/null
expect "- forgets the choice and the rig's own logo is back" "$(scan rootsvg 5)" "$TMP/rigs/rootsvg/logo.svg"

img "$TMP/pick/wall.jpg"
r wallpaper plain "$TMP/pick/wall.jpg" >/dev/null
expect "a chosen wallpaper" "$(scan plain 3)" "$XDG_CONFIG_HOME/rigger/rigs/plain/wallpaper.jpg"

out="$(r logo plain "$TMP/pick/nothing.png")" && bad "a missing file must be refused" \
    || ok "a missing file is refused: $out"
img "$TMP/pick/doc.pdf"
out="$(r logo plain "$TMP/pick/doc.pdf")" && bad "a non-image must be refused" \
    || ok "a non-image is refused: $out"
out="$(r logo ghost "$TMP/pick/mine.png")" && bad "an unknown rig must be refused" \
    || ok "an unknown rig is refused: $out"

# ── a registry long enough to fill a pipe ───────────────────────────────────
# rigs__field read the registry through `| awk … exit`: awk left at the first
# match, the writer died of SIGPIPE, and under pipefail the lookup failed — so
# with more than a few rigs, random ones went missing from every command.
for i in $(seq 1 12); do mkrig "many$i" hypr; done
want="$(grep -c ' = ' "$CONF")"
lost=0
for _ in $(seq 1 10); do
    got="$("$REPO/bin/rigger" scan | wc -l)"
    [[ "$got" == "$want" ]] || lost=$((lost + 1))
done
expect "every rig is seen on every run ($want rigs, 10 runs)" "$lost" "0"
for i in 1 6 12; do
    out="$(r wallpaper "many$i" "$TMP/pick/wall.jpg")" && ok "many$i is found by name" \
        || bad "many$i is found by name: $out"
done

# ── a theme/wallpaper script that misbehaves ───────────────────────────────
# The switcher waits for `scan`, so a rig's script gets a time limit.
script() {
    mkrig "$1" hypr
    img "$TMP/rigs/$1/walls/fallback.png"
    mkdir -p "$TMP/rigs/$1/theme"
    printf '#!/usr/bin/env bash\n%s\n' "$2" > "$TMP/rigs/$1/theme/wallpaper"
    chmod +x "$TMP/rigs/$1/theme/wallpaper"
}
: > "$CONF"
img "$TMP/pick/live.png"
script hangs "echo '$TMP/pick/live.png'; sleep 20"
script deaf "trap '' TERM; echo '$TMP/pick/live.png'; for i in 1 2 3 4 5 6 7 8 9; do sleep 1; done"
script leaves "sleep 8 & echo '$TMP/pick/live.png'"
script reads "cat >/dev/null"
script fails "echo '$TMP/pick/live.png'; exit 1"
mkrig after hypr

export RIGGER_ART_TIMEOUT=1
start=$SECONDS
out="$(timeout 15 "$REPO/bin/rigger" scan)"
took=$(( SECONDS - start ))
wall() { awk -F'\t' -v n="$1" '$1 == n { print $3 }' <<< "$out"; }
(( took < 7 )) && ok "a hanging or lingering script doesn't hold the scan (${took}s)" \
    || bad "scan took ${took}s"
expect "a hanging script: the other ways are tried" "$(wall hangs)" "$TMP/rigs/hangs/walls/fallback.png"
expect "a script deaf to SIGTERM: the other ways are tried" "$(wall deaf)" "$TMP/rigs/deaf/walls/fallback.png"
expect "a script that leaves a child behind still answers" "$(wall leaves)" "$TMP/pick/live.png"
expect "a script that reads stdin gets nothing" "$(wall reads)" "$TMP/rigs/reads/walls/fallback.png"
expect "a failing script: the other ways are tried" "$(wall fails)" "$TMP/rigs/fails/walls/fallback.png"
expect "and the rig after it is still listed" "$(cut -f1 <<< "$out" | grep -cx after)" "1"

# Anything but a positive integer means the usual 2 s.
: > "$CONF"
script slow "sleep 1; echo '$TMP/pick/live.png'"
for bad_value in 0 abc -1 0.1; do
    export RIGGER_ART_TIMEOUT="$bad_value"
    expect "RIGGER_ART_TIMEOUT=$bad_value means 2 s" "$(scan slow 3)" "$TMP/pick/live.png"
done
unset RIGGER_ART_TIMEOUT

# ── the sixth field: the folder that is on ──────────────────────────────────
# The switcher closes without a transition when asked for the rig that is on. A
# rig whose path changed under the same name is not that rig (cmd_switch compares
# the same two strings).
: > "$CONF"
mkrig here hypr
mkrig there hypr
printf 'here\n%s\n%s\n' "$TMP/rigs/here" "$TMP/rigs/here/hypr" > "$XDG_STATE_HOME/rigger/active"
expect "the rig that is on is marked" "$(scan here 6)" "1"
expect "another is not" "$(scan there 6)" ""
printf 'here = %s\n' "$TMP/rigs/there" > "$CONF"
expect "the same name on another path is not" "$(scan here 6)" ""
rm "$XDG_STATE_HOME/rigger/active"
expect "no state/active: nothing is on" "$(scan here 6)" ""

# ── the seventh and eighth fields: a rig's palette file ─────────────────────
# `palette` is looked up like `requires`: rigger's side, then the rig's root.
# One line is the path to a JSON, another may be `style <word>`.
: > "$CONF"
img "$TMP/pick/colours.json"
img "$HOME/state/c olours #1 %.json"
pal() { mkrig "$1" hypr; printf "$2" > "$TMP/rigs/$1/palette"; }

mkrig none hypr
expect "no palette file: both columns empty" "$(scan none 7)|$(scan none 8)" "|"
expect "no palette file: nine columns" "$("$REPO/bin/rigger" scan | awk -F'\t' '{ print NF }')" "9"

pal abs "$TMP/pick/colours.json\n"
expect "the path a palette file names" "$(scan abs 7)" "$TMP/pick/colours.json"
expect "no style line: empty" "$(scan abs 8)" ""

pal tilde "# a comment\n\n   ~/state/c olours #1 %%.json  \nstyle serpentine\n"
expect "~/ is HOME, comments and blank lines skipped, odd names kept" \
    "$(scan tilde 7)" "$HOME/state/c olours #1 %.json"
expect "the style line" "$(scan tilde 8)" "serpentine"

pal crlf "$TMP/pick/colours.json\r\nstyle grid\r\n"
expect "a file with CRLF line ends" "$(scan crlf 7)|$(scan crlf 8)" "$TMP/pick/colours.json|grid"

pal onlystyle 'style drift\n'
expect "a style line alone is a palette file" "$(scan onlystyle 7)|$(scan onlystyle 8)" "|drift"

pal badstyle 'style zigzag\n'
expect "a style that is not one of the three is dropped" "$(scan badstyle 8)" ""

pal missing "$TMP/pick/nothing.json\n"
expect "a path to nothing is not reported" "$(scan missing 7)" ""

pal relative 'pick/colours.json\n'
expect "a relative path is not reported" "$(scan relative 7)" ""

pal folder "$TMP/pick\n"
expect "a folder is not a palette" "$(scan folder 7)" ""

img "$TMP/pick/locked.json"; chmod 000 "$TMP/pick/locked.json"
pal unreadable "$TMP/pick/locked.json\n"
if [[ -r "$TMP/pick/locked.json" ]]; then
    echo "  skip  unreadable: this user reads everything"
else
    expect "an unreadable path is not reported" "$(scan unreadable 7)" ""
fi

img "$TMP/pick/a"$'\t'"b.json"
img "$TMP/pick/a"$'\e'"b.json"
pal tabbed "$TMP/pick/a\tb.json\n"
pal escaped "$TMP/pick/a\033b.json\n"
expect "a tab in the path: dropped" "$(scan tabbed 7)|$(scan tabbed 8)" "|"
expect "a control character in the path: dropped" "$(scan escaped 7)" ""

# Nothing else a rig says may shift the columns either.
pal noisy "$TMP/pick/colours.json\n"
printf 'work\t/etc/passwd\n' > "$TMP/rigs/noisy/role"
expect "a tab in role: the value is dropped, the columns stay" \
    "$(scan noisy 4)|$(scan noisy 7)" "|$TMP/pick/colours.json"
printf 'one\ntwo\n' > "$TMP/rigs/noisy/role"
expect "a second line in role: dropped, one line per rig" \
    "$("$REPO/bin/rigger" scan | grep -c '^two')|$(scan noisy 4)" "0|"
printf 'work\n' > "$TMP/rigs/noisy/role"
expect "the old columns as before" \
    "$("$REPO/bin/rigger" scan | grep '^noisy' | cut -f1-6)" "$(printf 'noisy\tlua\t\twork\t\t')"

pal own "$TMP/pick/colours.json\nstyle grid\n"
mkdir -p "$XDG_CONFIG_HOME/rigger/rigs/own"
printf 'style drift\n' > "$XDG_CONFIG_HOME/rigger/rigs/own/palette"
expect "rigger's side wins over the rig's file, whole" "$(scan own 7)|$(scan own 8)" "|drift"

pal binary ''
head -c 3000000 /dev/zero > "$TMP/rigs/binary/palette"
mkrig endless hypr; ln -s /proc/self/pagemap "$TMP/rigs/endless/palette"
started="$(date +%s)"; got="$(timeout 10 "$REPO/bin/rigger" scan | grep -c .)"
[[ "$got" -gt 5 && $(( $(date +%s) - started )) -lt 5 ]] && ok "a palette file with no end holds nobody" || bad "scan: $got lines after $(( $(date +%s) - started )) s"
rm -f "$TMP/rigs/endless/palette"
expect "a huge junk palette file: empty columns" "$(scan binary 7)|$(scan binary 8)" "|"

# The ninth column says which picture it is, for the colours taken from it.
mkrig stamped hypr
expect "no wallpaper: no stamp" "$(scan stamped 9)" ""
img "$TMP/rigs/stamped/wallpapers/a.png"
one="$(scan stamped 9)"
[[ -n "$one" && "$one" == "$(scan stamped 9)" ]] && ok "the same picture: the same stamp" || bad "stamp: $one"
printf 'other' > "$TMP/rigs/stamped/wallpapers/a.png"
[[ "$(scan stamped 9)" != "$one" ]] && ok "another picture at the same path: another stamp" || bad "stamp: still $one"

exit $fail
