#!/usr/bin/env bash
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
failed=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; failed=1; }
is()  { if [[ "$2" == "$3" ]]; then ok "$1"; else bad "$1: got [$2], want [$3]"; fi; }

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" XDG_RUNTIME_DIR="$TMP/run"
export XDG_CONFIG_HOME="$HOME/.config" XDG_STATE_HOME="$HOME/.local/state"
unset HYPRLAND_INSTANCE_SIGNATURE
C="$XDG_CONFIG_HOME"; R="$TMP/rigs"
mkdir -p "$C/rigger/rigs/new" "$TMP/run" "$TMP/fake" "$R"/{old,new}/hypr
for p in hyprctl systemctl systemd-run busctl notify-send; do printf '#!/bin/sh\nexit 1\n' > "$TMP/fake/$p"; chmod +x "$TMP/fake/$p"; done
export PATH="$TMP/fake:$PATH"
put() { mkdir -p "$(dirname "$1")"; echo x > "$1"; }
for r in old new; do echo '-- lua' > "$R/$r/hypr/hyprland.lua"; done
printf 'old = %s/old\nnew = %s/new\n' "$R" "$R" > "$C/rigger/rigs.conf"

put "$C/quickshell/mine/shell.qml"
put "$R/old/quickshell/theirs/shell.qml"
put "$R/old/foot/foot.ini"
put "$C/fuzzel/mine.ini"; put "$R/old/fuzzel/old.ini"; put "$R/new/fuzzel/new.ini"
put "$C/kitty/mine.conf"; put "$R/old/kitty/old.conf"; put "$R/new/kitty/new.conf"; echo kitty > "$C/rigger/rigs/new/exclude"
put "$C/mpv/mpv.conf"
put "$R/new/wlogout/layout"
put "$R/old/hypr/old.conf"; put "$R/new/hypr/scripts/run.sh"
put "$C/hypr/hyprland.lua"; put "$C/hypr/mine.conf"
put "$HOME/apps/tool"; ln -s ../apps "$C/apps"

yes=(quickshell/mine/shell.qml fuzzel/new.ini kitty/mine.conf mpv/mpv.conf wlogout/layout
     hypr hypr/hyprland.lua hypr/scripts/run.sh apps/tool mpv/../wlogout/layout quickshell)
no=(quickshell/theirs/shell.qml foot foot/foot.ini fuzzel/mine.ini fuzzel/old.ini kitty/new.conf kitty/old.conf
    hypr/old.conf hypr/mine.conf wlogout/gone nowhere/file mpv/gone)

needs() {
    printf '!file ~/.config/%s\n' "${yes[@]}" "${no[@]}" > "$R/new/requires"
    "$REPO/bin/rigger" check new --json 2>/dev/null | lua -e 'for v in io.read("a"):gmatch("\"value\":\"~/.config/([^\"]*)\"") do print(v) end' | LC_ALL=C sort
}
on_disk() { local p; for p in "${yes[@]}" "${no[@]}"; do [[ -e "$C/$p" ]] || echo "$p"; done | LC_ALL=C sort; }
want="$(printf '%s\n' "${no[@]}" | LC_ALL=C sort)"
apply() { bash -c 'source "$1/lib/rigs.sh"; source "$1/lib/links.sh"; links_apply "$2"' _ "$REPO" "$1" >/dev/null 2>&1; }

echo "before anything was switched on"
is "what will be missing is told apart from what is" "$(needs)" "$want"
echo "with the other rig on"
apply old
is "the other rig's links are there" "$(readlink "$C/quickshell") $(ls "$C/quickshell.pre-rig")" "$R/old/quickshell mine"
before="$(find "$C" -printf '%P %l\n' | LC_ALL=C sort)"
is "your own folder counts, the other rig's files don't" "$(needs)" "$want"
is "a list without the record of targets: the same" "$(sed -i '/^#/d' "$XDG_STATE_HOME/rigger/links"; needs)" "$want"
is "asking changes nothing" "$(find "$C" -printf '%P %l\n' | LC_ALL=C sort)" "$before"
rm "$C/quickshell"
is "a link of the other rig's was deleted by hand: yours still comes back" "$(needs)" "$want"
rm -r "$C/mpv"; ln -s "$R/old/foot" "$C/mpv"; echo '!file ~/.config/mpv/foot.ini' > "$R/new/requires"
is "a link of your own stays" "$("$REPO/bin/rigger" check new --json)" "[]"
rm "$C/mpv"; put "$C/mpv/mpv.conf"; put "$C/hypr/later.conf"
ln -s "$REPO/.config/hypr-shared" "$C/hypr-shared"; printf '%s\n' "$C/hypr-shared" >> "$XDG_STATE_HOME/rigger/links"
yes+=(hypr/later.conf hypr-shared/entry.lua "my app/a file"); put "$C/my app/a file"
is "your file in rigger's folder, rigger's own link, a name with spaces" "$(needs)" "$want"
echo "and after the switch"
apply new
is "the disk is as it was told" "$(on_disk)" "$want"
is "and so is the answer" "$(needs)" "$want"

echo "libraries and programs"
apply old
printf '!libs ~/.config/quickshell/mine\n!libs ~/.config/quickshell/theirs\n' > "$R/new/requires"
is "a folder of libraries" "$("$REPO/bin/rigger" check new --json | grep -o '"value":"[^"]*"')" '"value":"~/.config/quickshell/theirs"'
rm "$R/new/requires"
cat > "$R/new/hypr/hyprland.lua" <<'E2'
hl.on("hyprland.start", function()
    for _, p in ipairs({ "quickshell/mine/shell.qml", "quickshell/theirs/shell.qml", "hypr/scripts/run.sh", "kitty/new.conf" }) do
        hl.exec_cmd("~/.config/" .. p)
    end
end)
E2
is "a program it starts" "$("$REPO/bin/rigger" check new 2>&1 | grep -o 'starts, but.*')" \
    "starts, but not installed: ~/.config/quickshell/theirs/shell.qml, ~/.config/kitty/new.conf"

echo "the switch itself"
echo '!file ~/.config/quickshell/mine/shell.qml' > "$R/new/requires"
is "health lets it through" "$("$REPO/bin/rigger" switch new 2>&1 | grep '^stage health')" "stage health ok"
apply old; echo '!file ~/.config/quickshell/theirs/shell.qml' > "$R/new/requires"
is "and stops one that would break" "$("$REPO/bin/rigger" switch new 2>&1 | grep '^stage health')" "stage health fail"

exit $failed
