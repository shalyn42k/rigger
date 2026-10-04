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

exit $fail
