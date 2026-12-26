#!/usr/bin/env bash
# What the registry commands answer: `rigs add`, `remove` and `rename` say what
# happened and what to do next, a folder that is already a rig is not added
# twice, and `doctor` names a config that is listed twice.
#
# The name of the rig is on stdout only when a program reads it; the text for a
# person is always on stderr. `script` gives a command a terminal.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
failed=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; failed=1; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
unset HYPRLAND_INSTANCE_SIGNATURE XDG_DATA_HOME
export HOME="$TMP/home"
export XDG_CONFIG_HOME="$HOME/.config" XDG_STATE_HOME="$HOME/.local/state"
C="$XDG_CONFIG_HOME"; S="$XDG_STATE_HOME/rigger"; CONF="$C/rigger/rigs.conf"
mkdir -p "$C/rigger" "$S" "$C/hypr"
RIGS="$HOME/my rigs"

mkrig() { mkdir -p "$RIGS/$1/hypr"; : > "$RIGS/$1/hypr/hyprland.lua"; }
conf()  { printf '%s\n' "$@" > "$CONF"; }
r()     { "$REPO/bin/rigger" "$@" > "$TMP/out" 2> "$TMP/err"; CODE=$?; OUT="$(cat "$TMP/out")"; ERR="$(cat "$TMP/err")"; }
# In a terminal: everything it shows, as one text.
tty_r() { local q; printf -v q '%q ' "$REPO/bin/rigger" "$@"; SEEN="$(script -qec "$q" /dev/null < /dev/null | tr -d '\r')"; }
has()   { [[ "$2" == *"$3"* ]] && ok "$1" || bad "$1: no \"$3\" in: $2"; }
hasnt() { [[ "$2" != *"$3"* ]] && ok "$1" || bad "$1: \"$3\" in: $2"; }
code()  { [[ $CODE == "$2" ]] && ok "$1: exit $2" || bad "$1: exit $CODE, $OUT / $ERR"; }
same()  { cmp -s "$CONF" "$TMP/conf" && ok "$1: rigs.conf is untouched" || bad "$1: rigs.conf changed: $(cat "$CONF")"; }
keep()  { cp "$CONF" "$TMP/conf"; }
active() { printf '%s\n%s\n%s\n' "$1" "$RIGS/$1" "$RIGS/$1/hypr" > "$S/active"; ln -sfn "$REPO/.config/hypr-shared/entry.lua" "$C/hypr/hyprland.lua"; }

for n in alpha beta gamma; do mkrig "$n"; done

echo "add"
conf "# mine"
r rigs add "$RIGS/alpha"
code "add" 0
[[ "$OUT" == alpha ]] && ok "stdout is the bare name" || bad "stdout: $OUT"
has "says it was added, and from where" "$ERR" 'added the rig "alpha": '
has "says what a rig may lack" "$ERR" "rigger check alpha"
has "rigger isn't set up yet: the next step is install" "$ERR" "rigger install"
hasnt "no shared keys of your own, no word about them" "$ERR" "shared keys"
active alpha
r rigs add "$RIGS/beta"
has "set up: the next step is a switch" "$ERR" "rigger switch beta"
tty_r rigs add "$RIGS/gamma"
has "a terminal shows the text" "$SEEN" 'added the rig "gamma"'
grep -qx gamma <<< "$SEEN" && bad "a terminal shows a stray name: $SEEN" || ok "and no line with the bare name"

echo "shared keys"
mkrig delta; mkrig acts; mkdir "$RIGS/acts/actions"
printf 'launcher = SHIFT + TAB\nlock = SUPER + F1 | locked\n' > "$C/rigger/contract.conf"
r rigs add "$RIGS/delta"
has "names the keys that will do nothing" "$ERR" "SHIFT + TAB, SUPER + F1"
has "says which keys always work" "$ERR" "SUPER + SHIFT + D"
has "says where actions for this rig can go" "$ERR" "~/.config/rigger/rigs/delta/actions"
has "says where one's own keys and layout go" "$ERR" "~/.config/hypr-local/hyprland.lua"
r rigs add "$RIGS/acts"
hasnt "a rig with actions gets no such word" "$ERR" "shared keys"
rm "$C/rigger/contract.conf"

echo "a folder that is a rig already"
keep
r rigs add "$RIGS/alpha/"
code "again" 0
[[ "$OUT" == alpha ]] && has "again: the name, and that nothing was added" "$ERR" 'this is already the rig "alpha"; nothing was added' || bad "again: $OUT / $ERR"
same "again"
ln -s "$RIGS/beta" "$HOME/other"
r rigs add "$HOME/other"
[[ "$OUT" == beta ]] && ok "through a link: the same rig" || bad "link: $OUT / $ERR"
mkdir "$HOME/twin"; ln -s "$RIGS/beta/hypr" "$HOME/twin/hypr"
r rigs add "$HOME/twin"
[[ "$OUT" == beta ]] && ok "another folder around the same hypr: the same rig" || bad "twin: $OUT / $ERR"
same "links"
# The running config is a link into a rig of the list: the case of 26.12.
rm -r "${C:?}/hypr"; ln -s "$RIGS/beta/hypr" "$C/hypr"
r rigs add "$C/hypr"
[[ $CODE == 0 && "$OUT" == beta && "$ERR" == *'already the rig "beta"'* ]] && ok "~/.config/hypr that is a rig already: named, not added" || bad "running: $CODE $OUT / $ERR"
[[ ! -e "$HOME/.local/share/rigger-rigs" ]] && ok "and nothing was put into rigger-rigs" || bad "rigger-rigs was made"
same "the running config"
rm "$C/hypr"; mkdir "$C/hypr"; active alpha

echo "rename"
r rigs rename beta "be ta"
code "rename" 0
has "says both names" "$ERR" '"beta" is called "be ta" now'
[[ -z "$OUT" ]] && ok "nothing on stdout, as before" || bad "stdout: $OUT"

echo "remove"
mkdir -p "$C/rigger/rigs/be ta"; echo kept > "$C/rigger/rigs/be ta/exclude"
r rigs remove "be ta"
code "remove" 0
[[ "$OUT" == "be ta" ]] && ok "stdout is the name" || bad "stdout: $OUT"
grep -q '^be ta' "$CONF" && bad "the line is still there" || ok "the line is gone"
grep -qx '# mine' "$CONF" && grep -q '^alpha = ' "$CONF" && ok "the other lines stay" || bad "conf: $(cat "$CONF")"
[[ -f "$RIGS/beta/hypr/hyprland.lua" ]] && has "the folder stays, and it says so" "$ERR" "its folder was not touched: ~/'my rigs/beta'" || bad "$ERR"
[[ -f "$C/rigger/rigs/be ta/exclude" ]] && has "the settings stay, and it says where" "$ERR" ".config/rigger/rigs/be ta" || bad "$ERR"
keep
r rigs remove alpha
code "the active rig" 1
has "says it is on and what to do" "$ERR" "rigger switch gamma"
same "the active rig"
r rigs remove nobody
code "an unknown name" 1; has "names it" "$ERR" '"nobody"'
r rigs remove
code "no name" 1; has "usage" "$ERR" "usage: rigger rigs remove"
# active says gamma, session still runs alpha's programs: neither can go.
# The switch writes the rig's folder there, not its name.
active gamma; printf '%s\n%s\n' "$RIGS/alpha" "$RIGS/alpha/session.sh" > "$S/session"
r rigs remove alpha; code "the rig whose programs run" 1
r rigs remove gamma; code "the rig that is active" 1
rm "$S/session"; active alpha
# Rigger isn't set up here any more: an old state file doesn't hold a rig.
rm "$C/hypr/hyprland.lua"
r rigs remove alpha; code "after uninstall the last rig can go" 0
conf "alpha = $RIGS/alpha" "gone = $HOME/no such folder" "gamma = $RIGS/gamma"; active alpha
r rigs remove gone
code "a rig whose folder is gone" 0
has "says the folder isn't there" "$ERR" "isn't there"
[[ "$(cat "$CONF")" == "alpha = $RIGS/alpha"$'\n'"gamma = $RIGS/gamma" ]] && ok "only that line went" || bad "conf: $(cat "$CONF")"

echo "remove: a rig found by a rigs = line"
conf "rigs = ~/my rigs  # all of them"; keep
r rigs remove gamma
code "scanned" 1
has "names the line" "$ERR" "line 1"
has "says what can be done: move it out" "$ERR" "move"
has "or one line per rig" "$ERR" "alpha = $RIGS/alpha"
hasnt "without the one to go" "$ERR" "gamma = "
same "scanned"
conf "rigs = $RIGS" "new name = $RIGS/gamma"; keep
r rigs remove "new name"
code "a line of its own over a rigs = line" 1; same "over a scan"

echo "remove: rigger's own copy"
export XDG_DATA_HOME="$HOME/data"
mkdir -p "$XDG_DATA_HOME/rigger-rigs/my/hypr"; : > "$XDG_DATA_HOME/rigger-rigs/my/hypr/hyprland.lua"
printf 'x\ny\nz\n' > "$XDG_DATA_HOME/rigger-rigs/my/.origin"
conf "my = $XDG_DATA_HOME/rigger-rigs/my" "alpha = $RIGS/alpha"
r rigs remove my
[[ $CODE == 0 && -f "$XDG_DATA_HOME/rigger-rigs/my/hypr/hyprland.lua" ]] && has "the copy stays, and it says what it is" "$ERR" "rigger's copy of your own config" || bad "copy: $CODE $ERR"
unset XDG_DATA_HOME

echo "doctor"
conf "alpha = $RIGS/alpha" "gamma = $RIGS/gamma" "my = $HOME/twin" "beta = $RIGS/beta" "gone = $HOME/nowhere"
r doctor
has "a config that is listed twice" "$OUT" 'the same config as "my"'
has "how to drop one" "$OUT" "rigger rigs remove beta"
has "a rig whose folder is gone: how to drop it" "$OUT" "rigger rigs remove gone"
hasnt "no shared keys: no word about actions" "$OUT" "shared keys"
active beta
r doctor
has "never the one that is on" "$OUT" "rigger rigs remove my"
printf 'launcher = SHIFT + TAB\n' > "$C/rigger/contract.conf"
r doctor
has "shared keys and no actions, in plain words" "$OUT" "your shared keys do nothing in this rig"
hasnt "without the word contract" "$OUT" "contract combos"
mkdir -p "$C/rigger/rigs/alpha/actions" "$C/rigger/rigs/gamma/actions" "$C/rigger/rigs/my/actions" "$C/rigger/rigs/beta/actions"
r doctor
hasnt "actions on rigger's side count" "$OUT" "shared keys do nothing"

echo "check"
conf "alpha = $RIGS/alpha" "gamma = $RIGS/gamma"
r check alpha
code "nothing declared" 0
has "it doesn't claim that all is well" "$OUT" "doesn't say what it needs, so rigger can't tell"
has "no README: says so" "$OUT" "no README"
: > "$RIGS/alpha/readme.md"
r check alpha
has "with a README: where it is" "$OUT" "~/'my rigs/alpha/readme.md'"
has "and that its installer is dangerous" "$OUT" "don't let its installer copy configs while rigger is on"
echo 'cmd:sh' > "$RIGS/gamma/requires"

echo "commands to copy work in fish and bash"
mkrig "it's a rig"; conf "alpha = $RIGS/alpha"; active alpha
r rigs add "$RIGS/it's a rig"
line="$(grep -o 'rigger check .*' <<< "$ERR")"
for sh in bash fish; do
    command -v "$sh" >/dev/null || { echo "  skip $sh isn't installed"; continue; }
    got="$("$sh" -c "printf '%s|' ${line#rigger }" 2>&1)"
    [[ "$got" == "check|it's a rig|" ]] && ok "$sh reads the name as one word" || bad "$sh: $got from $line"
done

echo "a name from a rig can't get out of its quotes"
# Inside single quotes fish reads \' and \\, bash doesn't: a backslash has to stay
# outside them. The expected text is checked too, for a machine without fish.
is_word() {  # <value> <expected>
    local got sh
    got="$(source "$REPO/lib/rigs.sh"; shell_word "$1")"
    [[ "$got" == "$2" ]] && ok "$1 is shown as $got" || bad "$1 is shown as $got, not $2"
    for sh in bash fish; do
        command -v "$sh" >/dev/null || { echo "  skip $sh isn't installed"; continue; }
        [[ "$("$sh" -c "printf '%s|' $got" 2>&1)" == "$1|" ]] && ok "$sh reads it as one word" || bad "$sh doesn't read it as one word: $got"
    done
}
is_word "it's" "'it'\\''s'"
is_word 'end\' "'end'\\\\''"
is_word "x\\'; echo HACKED #" "'x'\\\\''\\''; echo HACKED #'"
got="$(source "$REPO/lib/rigs.sh"; shell_word $'a\e[2Jb\nc')"
[[ "$got" == "'a?[2Jb?c'" ]] && ok "control characters don't reach the terminal" || bad "control characters: $(printf %q "$got")"

exit $failed
