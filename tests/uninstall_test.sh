#!/usr/bin/env bash
# `rigger install` then `rigger uninstall`, in a sandbox: ~/.config comes back
# exactly as it was (apart from rigger's own folder), and the output says
# plainly what stays behind instead of promising a full undo. Then everything
# that can be in the way: files rigger didn't make, places that can't be given
# back, and runs cut off halfway. Nothing with content is ever lost.
#
# hyprctl, notify-send, systemd-run, systemctl, pkill and gsettings are
# stand-ins that only record their calls; nothing here talks to a real session.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
failed=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; failed=1; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"
export XDG_CONFIG_HOME="$HOME/.config"
export XDG_STATE_HOME="$HOME/.local/state"
unset HYPRLAND_INSTANCE_SIGNATURE
mkdir -p "$XDG_CONFIG_HOME/hypr" "$XDG_CONFIG_HOME/rigger" "$TMP/fakebin"

for tool in hyprctl notify-send systemd-run systemctl pkill gsettings; do
    printf '#!/bin/sh\necho "%s $*" >> "%s/calls.log"\nexit 0\n' "$tool" "$TMP" > "$TMP/fakebin/$tool"
    chmod +x "$TMP/fakebin/$tool"
done
export PATH="$TMP/fakebin:$PATH"

# The user's own Hyprland config, and a rig with hypr/ and kitty/.
printf 'monitor=,preferred,auto,1\n' > "$XDG_CONFIG_HOME/hypr/hyprland.conf"
mkdir -p "$TMP/rigs/alpha/hypr" "$TMP/rigs/alpha/kitty"
: > "$TMP/rigs/alpha/hypr/hyprland.lua"
: > "$TMP/rigs/alpha/kitty/kitty.conf"
printf 'rigs = %s/rigs\n' "$TMP" > "$XDG_CONFIG_HOME/rigger/rigs.conf"

snap() { (cd "$HOME" && find . -path ./.config/rigger -prune -o -path ./.local -prune -o -printf '%p %y %l\n' | LC_ALL=C sort); }
snap > "$TMP/before"
cp "$XDG_CONFIG_HOME/hypr/hyprland.conf" "$TMP/user-hyprland.conf"

iout="$("$REPO/bin/rigger" install 2>&1)"; code=$?
[[ $code == 0 ]] && ok "install succeeds in the sandbox" || bad "install: $code $iout"
[[ -L "$XDG_CONFIG_HOME/hypr/hyprland.lua" ]] && ok "install put rigger's entry point in place" || bad "no entry point after install"

out="$("$REPO/bin/rigger" uninstall 2>&1)"; code=$?
[[ $code == 0 ]] && ok "uninstall succeeds" || bad "uninstall: $code $out"

snap > "$TMP/after"
if diff -u "$TMP/before" "$TMP/after" > "$TMP/diff"; then
    ok "~/.config is as before, apart from ~/.config/rigger"
else
    bad "~/.config differs after uninstall: $(cat "$TMP/diff")"
fi
cmp -s "$TMP/user-hyprland.conf" "$XDG_CONFIG_HOME/hypr/hyprland.conf" \
    && ok "the user's hyprland.conf is back with its content" || bad "hyprland.conf not restored"

# What the output must say.
say() { [[ "$out" == *"$1"* ]] && ok "output says: $1" || bad "output lacks: $1"; }
say "$XDG_CONFIG_HOME/rigger"
say "$XDG_STATE_HOME/rigger"
say "rm -r"
say "until you log out"
say "theme"
say "restored"


# ── the harder cases ────────────────────────────────────────────────────────
# Every case starts from a fresh HOME with a space in its name.
unset WAYLAND_DISPLAY DBUS_SESSION_BUS_ADDRESS
export XDG_RUNTIME_DIR="$TMP/runtime" RIGGER_UNIT_PREFIX="rigger-test-$$-"
mkdir -p "$XDG_RUNTIME_DIR"
BASE_PATH="$PATH"
realmv="$(command -v mv)"; realrm="$(command -v rm)"
RIGGER="$REPO/bin/rigger"
n=0

# <kind>: what ~/.config/hypr was before rigger: a folder (pre), a link into
# dotfiles (link), or nothing (none). `sandbox` stops before install.
sandbox() {
    n=$((n + 1)); T="$TMP/c$n"
    export HOME="$T/my home"
    export XDG_CONFIG_HOME="$HOME/.config" XDG_STATE_HOME="$HOME/.local/state" XDG_DATA_HOME="$HOME/.local/share"
    export PATH="$BASE_PATH"
    C="$XDG_CONFIG_HOME"; H="$C/hypr"; P="$C/hypr.pre-rig"; L="$C/hypr.leftover"
    S="$XDG_STATE_HOME/rigger"; W="$S/hypr-was-symlink"; M="$S/links"
    RIG="$T/my rigs/alpha"
    mkdir -p "$C/rigger" "$RIG/hypr" "$RIG/kitty"
    : > "$RIG/hypr/hyprland.lua"; echo rig-extra > "$RIG/hypr/extra.conf"
    : > "$RIG/hypr/hyprlock.conf"; echo rig-kitty > "$RIG/kitty/kitty.conf"
    printf 'alpha = %s\n' "$RIG" > "$C/rigger/rigs.conf"
    case "$1" in
        pre)  userconf "$H" ;;
        link) userconf "$HOME/dot files/hypr"; ln -s "$HOME/dot files/hypr" "$H" ;;
    esac
}
userconf() {
    mkdir -p "$1/scripts"
    echo 'monitor=,preferred,auto,1 # mine' > "$1/hyprland.conf"; chmod 600 "$1/hyprland.conf"
    echo 'echo mine' > "$1/scripts/run.sh"; chmod 750 "$1/scripts/run.sh"
}
inst() {
    local out; out="$("$RIGGER" install 2>&1)" || bad "setup: install: $out"
}
start() {
    sandbox "$1"
    case "$1" in
        pre)  USERFP="$(fp "$H")" ;;
        link) USERFP="$(fp "$HOME/dot files/hypr")" ;;
    esac
    inst
}

fp() {
    (cd "$1" 2>/dev/null || { echo missing; exit; }
     find . -printf '%p|%y|%m|%l\0' | LC_ALL=C sort -z
     find . -type f -print0 | LC_ALL=C sort -z | xargs -0 -r sha256sum -z) | sha256sum
}
# The content of every file there is now, so that none may disappear.
keep() { SUMS="$(find "$T" -type f ! -path "$S/*" -exec sha256sum {} + | awk '{print $1}' | sort -u)"; }
kept() {
    local now lost
    now="$(find "$T" -type f -exec sha256sum {} + | awk '{print $1}' | sort -u)"
    lost="$(comm -23 <(echo "$SUMS") <(echo "$now"))"
    [[ -z "$lost" ]] && ok "$1: every file is still somewhere" || bad "$1: files lost: $lost"
}
un() {  # CODE, OUT, ERR
    "$RIGGER" uninstall > "$TMP/out" 2> "$TMP/err"; CODE=$?
    OUT="$(cat "$TMP/out")"; ERR="$(cat "$TMP/err")"
}
code() { [[ $CODE == "$2" ]] && ok "$1: exit $2" || bad "$1: exit $CODE, out '${OUT:0:300}' err '${ERR:0:300}'"; }
has()  { [[ "$2" == *"$3"* ]] && ok "$1" || bad "$1: '${2:0:500}'"; }
hasnt(){ [[ "$2" != *"$3"* ]] && ok "$1" || bad "$1: '${2:0:500}'"; }
is()   { local label="$1"; shift; if "$@"; then ok "$label"; else bad "$label"; fi; }
gone() { [[ ! -e "$1" && ! -L "$1" ]]; }
no_work_folders() { [[ -z "$(find "$C/" -maxdepth 1 -name '.hypr-rigger-*')" ]]; }
ours() { [[ -d "$H" && ! -L "$H" && -L "$H/hyprland.lua" && -e "$H/hyprland.lua" ]]; }
back() {  # <label> <kind>: the user's config is where it was
    if [[ $2 == link ]]; then
        [[ -L "$H" && "$(readlink "$H")" == "$HOME/dot files/hypr" && "$(fp "$HOME/dot files/hypr")" == "$USERFP" ]] \
            && ok "$1: the link and its folder are back as they were" || bad "$1: link: $(ls -la "$H" 2>&1)"
    else
        [[ -d "$H" && ! -L "$H" && "$(fp "$H")" == "$USERFP" ]] && gone "$P" \
            && ok "$1: the config is back, content and modes" || bad "$1: config: $(ls -lA "$H" "$P" 2>&1)"
    fi
}
done_fully() {  # <label>
    is "$1: the manifest is empty" test ! -s "$M"
    is "$1: hypr-shared is gone" gone "$C/hypr-shared"
    is "$1: no work folder is left" no_work_folders
}

# ── files rigger didn't make ────────────────────────────────────────────────
for kind in pre link; do
    start $kind; mkdir -p "$H/backups"; echo old > "$H/backups/hyprland.lua.1"; keep
    before="$(fp "$H/backups")"
    un; code "backups/ ($kind)" 0; back "backups/ ($kind)" $kind
    is "backups/ ($kind): whole in hypr.leftover" test "$(fp "$L/backups")" = "$before"
    is "backups/ ($kind): nothing else in it" test "$(ls -A "$L")" = backups
    has "backups/ ($kind): the output names it" "$OUT" \
        "files rigger didn't make were in ~/.config/hypr; they are in ~/.config/hypr.leftover"
    has "backups/ ($kind): and says the config is back" "$OUT" "your own ~/.config/hypr is back"
    done_fully "backups/ ($kind)"; kept "backups/ ($kind)"
    un; code "a second run ($kind)" 0; back "a second run ($kind)" $kind
    inst; is "install after uninstall ($kind)" ours
    is "and a switch after it ($kind)" bash -c '"$1" switch alpha > /dev/null 2>&1' _ "$RIGGER"
    is "the leftover is untouched ($kind)" test "$(fp "$L/backups")" = "$before"
done

start pre; rm "$H/extra.conf"; echo my-own > "$H/extra.conf"
ln -s /etc/hostname "$H/my link"; ln -s "$HOME/elsewhere" "$H/new.conf"
rm "$H/hyprlock.conf"; ln -s "$HOME/my lock.conf" "$H/hyprlock.conf"; echo lock > "$HOME/my lock.conf"; keep
un; code "own files and links" 0; back "own files and links" pre
is "a real file in place of a rig's link is kept" test "$(cat "$L/extra.conf")" = my-own
is "a user's own link is kept" test "$(readlink "$L/my link")" = /etc/hostname
is "a user's link in place of a rig's link is kept" test "$(readlink "$L/hyprlock.conf")" = "$HOME/my lock.conf"
is "a dangling one too" test -L "$L/new.conf"
kept "own files and links"

start pre; mv "$S/active" "$T/active"; un; code "no active file" 0; back "no active file" pre
is "no active file: the rig's links are kept, not deleted" test -L "$L/extra.conf"

# A link with a manifest name in the restored config is the user's.
start pre; ln -s /etc/hostname "$P/extra.conf"; USERFP="$(fp "$P")"
un; code "a manifest name in the restored config" 0; back "a manifest name in the restored config" pre
is "that link is untouched" test "$(readlink "$H/extra.conf")" = /etc/hostname

start pre; rm "$H/extra.conf"; echo backed > "$H/extra.conf.pre-rig"; keep
un; code "X.pre-rig inside hypr" 0; back "X.pre-rig inside hypr" pre
is "it comes back under its name, in the leftover" test "$(cat "$L/extra.conf" 2>/dev/null)" = backed
kept "X.pre-rig inside hypr"

start pre; mkdir -p "$L"; echo first > "$L/a"; echo second > "$H/b"; keep
un; code "hypr.leftover is taken" 0
is "the new one is hypr.leftover-2" test "$(cat "$L-2/b" 2>/dev/null)" = second
is "the old one is as it was" test "$(ls -A "$L")" = a
has "and the output names -2" "$OUT" "~/.config/hypr.leftover-2"
kept "hypr.leftover is taken"

# ── no config before install ────────────────────────────────────────────────
start none; un; code "no config before" 0
is "no config before: hypr is gone" gone "$H"
has "no config before: says so" "$OUT" "there was none before rigger"
hasnt "no config before: doesn't claim it is back" "$OUT" "is back"
done_fully "no config before"
un; code "no config before, a second run" 0
hasnt "a second run doesn't claim it either" "$OUT" "is back"

start none; echo foreign > "$H/own.conf"; keep
un; code "no config before, foreign files" 0
is "they stay in ~/.config/hypr" test "$(ls -A "$H")" = own.conf
has "and the output says it stays" "$OUT" "~/.config/hypr stays, with files rigger didn't make"
is "no leftover folder for them" gone "$L"
done_fully "no config before, foreign files"; kept "no config before, foreign files"

sandbox none; mkdir -p "$S"; echo "$T/old target" > "$W"; inst
un; code "stale W, no config before" 0
is "no link appears" gone "$H"
is "W was set aside" test "$(cat "$W.old" 2>/dev/null)" = "$T/old target"

sandbox pre; mkdir -p "$S"; echo "$T/old target" > "$W"; USERFP="$(fp "$H")"; inst
un; code "stale W, a real hypr since" 0; back "stale W, a real hypr since" pre

# ── what the old bug left ───────────────────────────────────────────────────
aftermath() {  # <kind>: hyprland.lua gone, the manifest empty, the config not back
    start "$1"; mkdir -p "$H/backups"; echo b > "$H/backups/b"
    rm "${H:?}/hyprland.lua" "${H:?}/extra.conf" "${H:?}/hyprlock.conf" "${C:?}/kitty"; : > "$M"; keep
}
for kind in pre link; do
    aftermath $kind
    un; code "aftermath ($kind)" 0; back "aftermath ($kind)" $kind
    is "aftermath ($kind): the files are in hypr.leftover" test "$(cat "$L/backups/b")" = b
    has "aftermath ($kind): and it is named" "$OUT" "~/.config/hypr.leftover"
    done_fully "aftermath ($kind)"; kept "aftermath ($kind)"
done

start pre; mv "$H" "$T/riggers"; mkdir "$H"; echo lock > "$H/hyprlock.conf"; keep
un; code "a folder with no config, one before" 0; back "a folder with no config, one before" pre
is "that folder went to hypr.leftover whole" test "$(cat "$L/hyprlock.conf")" = lock
kept "a folder with no config, one before"

start pre; mv "$H" "$T/riggers"
un; code "hypr is missing" 0; back "hypr is missing" pre
start link; mv "$H" "$T/riggers"
un; code "hypr is missing, was a link" 0; back "hypr is missing, was a link" link

# ── a config the user made since ────────────────────────────────────────────
start pre; mv "$H" "$T/riggers"; mkdir "$H"; echo new > "$H/hyprland.conf"; keep
man="$(cat "$M")"; new="$(fp "$H")"
un; code "a new config and hypr.pre-rig" 1
is "the new one is untouched" test "$(fp "$H")" = "$new"
is "the old one too" test "$(fp "$P")" = "$USERFP"
is "the manifest is untouched" test "$(cat "$M")" = "$man"
is "the rig's kitty link is still there" test -L "$C/kitty"
is "hypr-shared too" test -L "$C/hypr-shared"
has "the message says it isn't finished" "$ERR" "rigger: uninstall isn't finished."
has "and names one" "$ERR" "~/.config/hypr "
has "and the other" "$ERR" "~/.config/hypr.pre-rig"
has "and what to do" "$ERR" 'run `rigger uninstall` again'
kept "a new config and hypr.pre-rig"
mv "$H" "$T/new"; un; code "after moving the new one away" 0; back "after moving the new one away" pre
done_fully "after moving the new one away"

start link; mv "$H" "$T/riggers"; mkdir "$H"; echo new > "$H/hyprland.conf"; new="$(fp "$H")"; keep
un; code "a new config and only W" 0
is "it is untouched" test "$(fp "$H")" = "$new"
done_fully "a new config and only W"; kept "a new config and only W"
is "W was set aside" gone "$W"

# ── places that can't be given back ─────────────────────────────────────────
sandbox pre; mkdir -p "$C/kitty"; echo mine > "$C/kitty/kitty.conf"; USERFP="$(fp "$H")"; inst
rm "${C:?}/kitty"; mkdir "$C/kitty"; echo newer > "$C/kitty/kitty.conf"; keep
un; code "kitty and kitty.pre-rig" 1
back "kitty and kitty.pre-rig" pre
has "the message says the config is back" "$ERR" "done: your ~/.config/hypr is back"
has "and what is not done" "$ERR" \
    "not done: ~/.config/kitty: a folder is there, and your old one is in ~/.config/kitty.pre-rig"
is "the manifest keeps only that link" test "$(grep -v '^#' "$M")" = "$C/kitty"
is "and says it has a record of it" grep -qx '# links.to' "$M"
is "hypr-shared stays" test -L "$C/hypr-shared"
kept "kitty and kitty.pre-rig"
mv "$C/kitty" "$T/newer"
un; code "after moving it away" 0
is "the old kitty is back" test "$(cat "$C/kitty/kitty.conf")" = mine
done_fully "after moving it away"; kept "after moving it away"

# A link to a target that is gone is put back anyway.
start link; mv "$HOME/dot files" "$HOME/moved"; keep
un; code "W's target is gone" 0
is "the link is back" test "$(readlink "$H")" = "$HOME/dot files/hypr"
has "and it is said" "$OUT" "nothing is there"
done_fully "W's target is gone"; kept "W's target is gone"

# ~/.config is itself a link.
sandbox none; mv "$C" "$HOME/real config"; ln -s "real config" "$C"; userconf "$H"
USERFP="$(fp "$H")"; inst; echo extra > "$H/own"; keep
un; code "~/.config is a link" 0; back "~/.config is a link" pre
is "~/.config is still a link" test -L "$C"
kept "~/.config is a link"

# ── stand-ins for mv and rm ─────────────────────────────────────────────────
standin() {  # <tool> <body>: each call gets a folder of its own
    n=$((n + 1)); mkdir -p "$TMP/cut$n"
    printf '#!/bin/bash\n%s\n' "$2" > "$TMP/cut$n/$1"; chmod +x "$TMP/cut$n/$1"
    export PATH="$TMP/cut$n:$BASE_PATH"
}
plain() { export PATH="$BASE_PATH"; }
no_exchange="[[ \" \$* \" == *' --exchange '* ]] && { echo \"mv: unrecognized option '--exchange'\" >&2; exit 1; }"

for kind in pre link; do
    start $kind; echo own > "$H/own"; keep
    standin mv "$no_exchange"$'\n'"exec '$realmv' \"\$@\""
    un; plain; code "no --exchange ($kind)" 0; back "no --exchange ($kind)" $kind
    done_fully "no --exchange ($kind)"; kept "no --exchange ($kind)"
done

start pre; keep; man="$(cat "$M")"
standin mv "$no_exchange"$'\n'"[[ \"\${@: -2:1}\" == */hypr.pre-rig ]] && exit 1"$'\n'"exec '$realmv' \"\$@\""
un; plain; code "the second rename fails" 1
is "rigger's folder is back in place" ours
is "hypr.pre-rig is untouched" test "$(fp "$P")" = "$USERFP"
is "the manifest is untouched" test "$(cat "$M")" = "$man"
is "links and hypr-shared are untouched" test -L "$C/kitty" -a -L "$C/hypr-shared" -a -L "$H/extra.conf"
has "the message says it isn't finished" "$ERR" "rigger: uninstall isn't finished."
kept "the second rename fails"
un; code "the run after it" 0; back "the run after it" pre

start link; keep
standin mv "$no_exchange"$'\n'"[[ \"\${@: -2:1}\" == */.hypr-rigger-new ]] && exit 1"$'\n'"exec '$realmv' \"\$@\""
un; plain; code "the second rename fails (link)" 1
is "rigger's folder is back in place (link)" ours
is "W is untouched" test -s "$W"
un; code "the run after it (link)" 0; back "the run after it (link)" link

# ── cut off ─────────────────────────────────────────────────────────────────
# The stand-in kills rigger, its parent, before or after the real command.
kill_at() {  # <tool> <bash condition on the arguments> <before|after> [no-exchange]
    local real="$realmv" body=""
    [[ $1 == rm ]] && real="$realrm"
    [[ -n "${4:-}" ]] && body="$no_exchange"$'\n'
    if [[ $3 == before ]]; then
        body+="if $2; then kill -9 \$PPID; exit 1; fi"$'\n'"exec '$real' \"\$@\""
    else
        body+="'$real' \"\$@\"; rc=\$?"$'\n'"if $2; then kill -9 \$PPID; fi"$'\n'"exit \$rc"
    fi
    standin "$1" "$body"
}
exch='[[ " $* " == *" --exchange "* ]]'
to_old='[[ " $* " != *" --exchange "* && "${@: -1}" == */.hypr-rigger-old* ]]'
to_manifest='[[ "${@: -1}" == */rigger/links ]]'
drop_entry='[[ "${@: -1}" == */.hypr-rigger-old*/hyprland.lua ]]'
drop_kitty='[[ "${@: -1}" == */.config/kitty ]]'
from_h='[[ "${@: -2:1}" == */.config/hypr ]]'

cut_off() {  # <label> <kind> <tool> <condition> <before|after> <H at the cut> [no-exchange]
    local label="$1 ($2)" kind=$2
    start "$kind"; echo own > "$H/own"; keep
    kill_at "$3" "$4" "$5" "${7:-}"
    un; plain
    [[ $CODE == 137 ]] && ok "$label: cut off" || bad "$label: the cut didn't happen, exit $CODE"
    case "$6" in
        ours)    is "$label: hypr is still rigger's working folder" ours ;;
        users)   if [[ $kind == link ]]; then is "$label: hypr is the user's link" test -L "$H"
                 else is "$label: hypr is the user's config" test "$(fp "$H")" = "$USERFP"; fi ;;
        missing) is "$label: hypr is missing" gone "$H" ;;
    esac
    kept "$label, at the cut"
    un; code "$label: the next run" 0; back "$label" "$kind"
    is "$label: the own file is in hypr.leftover" test "$(cat "$L/own" 2>/dev/null)" = own
    is "$label: kitty is gone" gone "$C/kitty"
    done_fully "$label"; kept "$label"
}
for kind in pre link; do
    cut_off "before the exchange"  $kind mv "$exch"        before ours
    cut_off "after the exchange"   $kind mv "$exch"        after  users
    cut_off "before the rename"    $kind mv "$to_old"      before users
    cut_off "in the cleaning"      $kind rm "$drop_entry"  before users
    cut_off "between the links"    $kind rm "$drop_kitty"  after  users
    cut_off "before the manifest"  $kind mv "$to_manifest" before users
    cut_off "between two renames"  $kind mv "$from_h"      after  missing no-exchange
done

# Cut off in the old bug's aftermath, between its renames.
aftermath pre; kill_at mv "$from_h" after
un; plain; code "aftermath cut off" 137
un; code "aftermath, the next run" 0; back "aftermath cut off" pre; kept "aftermath cut off"

# The W case cut off after the exchange, then install and uninstall again.
start link; kill_at mv "$exch" after; un; plain
inst; keep; un; code "cut off, install, uninstall" 0; back "cut off, install, uninstall" link
done_fully "cut off, install, uninstall"; kept "cut off, install, uninstall"

# ~/.config/hypr was a link, and an older hypr.pre-rig happened to be there: the
# link is what the user ran last.
sandbox link; USERFP="$(fp "$HOME/dot files/hypr")"; mkdir "$P"; echo 'monitor=old' > "$P/hyprland.conf"
inst; keep; un; code "a link, with an older hypr.pre-rig" 0
back "a link, with an older hypr.pre-rig" link
is "the older one stays where it was" test "$(cat "$P/hyprland.conf")" = monitor=old
has "and is named" "$OUT" "an older config is in ~/.config/hypr.pre-rig"
done_fully "a link, with an older hypr.pre-rig"
un; code "the same, a second run" 0; back "the same, a second run" link
inst; kill_at mv "$exch" after; un; plain; un; code "the same, cut off" 0
back "the same, cut off" link; kept "a link, with an older hypr.pre-rig"

# In older versions the record of a link outlived a later install that took a folder:
# with no word on which is newer, the folder comes back, as it always did.
start pre; echo "$HOME/gone/hypr" > "$W"; keep
un; code "a stale record from an older rigger" 0; back "a stale record from an older rigger" pre
done_fully "a stale record from an older rigger"; kept "a stale record from an older rigger"

# ── links somebody else put at a listed path ────────────────────────────────
# What an older rigger left: paths only, no record.
unmarked() { sed -i '/^#/d' "$M"; rm -f "$S/links.to"; }
# The user's stow link at ~/.config/kitty before rigger.
stowed() {
    sandbox pre; USERFP="$(fp "$H")"
    mkdir -p "$HOME/dots/kitty"; echo stow > "$HOME/dots/kitty/a"; ln -s "$HOME/dots/kitty" "$C/kitty"
    inst
}
stow_back() {
    [[ -L "$C/kitty" && "$(readlink "$C/kitty")" == "$HOME/dots/kitty" ]] && gone "$C/kitty.pre-rig" \
        && ok "$1: the user's kitty link is back" || bad "$1: kitty: $(ls -ld "$C/kitty" "$C/kitty.pre-rig" 2>&1)"
}
from_kitty_pre='[[ "${@: -2:1}" == */.config/kitty.pre-rig ]]'
for record in new older; do
    stowed; [[ $record == new ]] || unmarked
    kill_at mv "$from_kitty_pre" after; un; plain
    code "cut off after the link came back ($record)" 137
    un; code "the run after it ($record)" 0; stow_back "cut off after the link came back ($record)"
    back "cut off after the link came back ($record)" pre
done

# Put over rigger's later: theirs, and left alone.
start pre; ln -sfnT "$HOME/dots" "$C/kitty"; mkdir -p "$HOME/dots"
un; code "a link put over rigger's" 0; back "a link put over rigger's" pre
is "it stays" test "$(readlink "$C/kitty")" = "$HOME/dots"
done_fully "a link put over rigger's"

stowed; ln -sfnT "$HOME/other dots" "$C/kitty"
un; code "a link put over rigger's, a .pre-rig there" 1
is "theirs stays" test "$(readlink "$C/kitty")" = "$HOME/other dots"
is "and the kept one" test "$(readlink "$C/kitty.pre-rig")" = "$HOME/dots/kitty"
has "the message names both" "$ERR" "not done: ~/.config/kitty: "
has "and the other" "$ERR" "~/.config/kitty.pre-rig"

# ── hypr-shared ─────────────────────────────────────────────────────────────
# Listed by 0.5.0: it must not go with the other links, only at the very end.
sandbox pre; mkdir -p "$C/kitty"; inst
rm "${C:?}/kitty"; mkdir "$C/kitty"; echo "$C/hypr-shared" >> "$M"
un; code "hypr-shared listed, another link failing" 1
is "hypr-shared stays for the next run" test -L "$C/hypr-shared"

start pre; mkdir "$HOME/my shared"; ln -sfnT "$HOME/my shared" "$C/hypr-shared"
un; code "a hypr-shared that leads elsewhere" 0
is "it is the user's and stays" test "$(readlink "$C/hypr-shared")" = "$HOME/my shared"

start pre; ln -s "$HOME/my shared" "$C/hypr-shared.pre-rig"
un; code "hypr-shared.pre-rig" 0
is "it comes back" test "$(readlink "$C/hypr-shared")" = "$HOME/my shared"
is "and nothing is left aside" gone "$C/hypr-shared.pre-rig"

# ── a full disk ─────────────────────────────────────────────────────────────
start pre; chmod 555 "$S"; un; chmod 755 "$S"
back "a state folder that can't be written" pre
is "a state folder that can't be written: the rig's links are gone" gone "$C/kitty"

# The first install with no room: the user's config isn't even moved.
for full in links.to.new links.new active.new; do
    sandbox pre; USERFP="$(fp "$H")"; mkdir -p "$S"; ln -s /dev/full "$S/$full"
    "$RIGGER" install > /dev/null 2>&1 && bad "install, $full full: exit 0" || ok "install, $full full: fails"
    back "install, $full full" pre
    is "install, $full full: kitty was not linked" gone "$C/kitty"
done

# ── killed at every mv ──────────────────────────────────────────────────────
for record in new older; do
    for when in before after; do
        kills=0
        for at in $(seq 1 20); do
            stowed; [[ $record == new ]] || unmarked; keep
            kill_at mv "{ echo >> '$T/mvs'; (( \$(wc -l < '$T/mvs') == $at )); }" $when
            un; plain
            [[ $CODE == 137 ]] || break     # fewer mv calls than that
            label="killed $when mv $at ($record)"
            kills=$((kills + 1))
            un; code "$label: the next run" 0; back "$label" pre; stow_back "$label"; kept "$label"
        done
        # A loop that never kills would pass without a single case.
        (( kills )) && ok "killed $when mv ($record): $kills cuts" || bad "killed $when mv ($record): no kill happened"
    done
done

# ── the user's own config needs rigger's files ──────────────────────────────
# ~/.config/hypr was a link into a rig whose hyprland.lua runs a file of
# hypr-shared: without it Hyprland stops there, with no keys and no shell.
leans() { printf '%s\n' '-- hypr-shared in a comment' 'dofile(os.getenv("HOME") .. "/.config/hypr-shared/rigbinds.lua")' >> "$1/hyprland.lua"; }
whole() { (cd "$T" && find . -printf '%p %y %l %s\n' | LC_ALL=C sort); }
refused() {  # <label>
    code "$1" 1; has "$1: names the file and the line" "$ERR" "hyprland.lua:2"
    has "$1: says nothing was changed" "$ERR" "nothing was changed"
    [[ "$(whole)" == "$WHOLE" ]] && ok "$1: and nothing was" || bad "$1: something changed"
}
for kind in link pre; do
    sandbox $kind
    [[ $kind == link ]] && leans "$HOME/dot files/hypr" || leans "$H"
    inst; WHOLE="$(whole)"
    un < /dev/null; refused "leans ($kind), no terminal"
    has "leans ($kind): how to go on" "$ERR" "rigger uninstall --force"
    printf 'n\n' | script -qec "$(printf '%q uninstall' "$RIGGER")" /dev/null > "$TMP/tty"
    [[ "$(cat "$TMP/tty")" == *"[y/N]"*"nothing was changed"* && "$(whole)" == "$WHOLE" ]] && ok "leans ($kind): no in a terminal" || bad "no: $(cat "$TMP/tty")"
    script -qec "$(printf '%q uninstall' "$RIGGER")" /dev/null > "$TMP/tty" < /dev/null
    [[ "$(cat "$TMP/tty")" == *"nothing was changed"* && "$(whole)" == "$WHOLE" ]] && ok "leans ($kind): the end of input is a no" || bad "eof: $(cat "$TMP/tty")"
    "$RIGGER" uninstall --force > "$TMP/out" 2> "$TMP/err" < /dev/null; CODE=$?; ERR="$(cat "$TMP/err")"; OUT="$(cat "$TMP/out")"
    code "leans ($kind), --force" 0; has "leans ($kind), --force: still says it" "$ERR" "hyprland.lua:2"
    is "leans ($kind), --force: hypr-shared is gone" gone "$C/hypr-shared"
    un < /dev/null; code "leans ($kind): a second run has nothing to ask" 0
done
sandbox link; leans "$HOME/dot files/hypr"; inst
printf 'y\n' | script -qec "$(printf '%q uninstall' "$RIGGER")" /dev/null > "$TMP/tty"
is "leans: yes in a terminal goes on" test -L "$H" -a ! -e "$C/hypr-shared"
# A relative link, as stow makes them.
sandbox none; userconf "$HOME/dot files/hypr"; leans "$HOME/dot files/hypr"; ln -s "../dot files/hypr" "$H"; inst; WHOLE="$(whole)"
un < /dev/null; refused "leans (a relative link)"
# hypr is the user's own already: put there by hand, or by a run that was cut
# off. It is asked all the same, and --force finishes.
sandbox link; leans "$HOME/dot files/hypr"; inst
rm -r "${H:?}"; ln -s "$HOME/dot files/hypr" "$H"; WHOLE="$(whole)"
un < /dev/null; refused "leans, hypr is the user's already"
"$RIGGER" uninstall --force > /dev/null 2>&1 < /dev/null; CODE=$?; code "and --force finishes" 0
is "with hypr-shared gone" gone "$C/hypr-shared"
# An uninstall that couldn't finish: the advice keeps the --force it was given.
sandbox pre; leans "$H"; mkdir "$C/kitty"; echo mine > "$C/kitty/x"; inst
[[ -L "$C/kitty" ]] && rm "$C/kitty" && mkdir "$C/kitty" && echo new > "$C/kitty/y"
"$RIGGER" uninstall --force > /dev/null 2> "$TMP/err" < /dev/null; CODE=$?; ERR="$(cat "$TMP/err")"
code "in the way" 1; has "in the way: the advice has --force" "$ERR" "run \`rigger uninstall --force\` again"
# hypr is an empty folder now: what comes back is hypr.pre-rig.
sandbox pre; leans "$H"; inst; rm -r "${H:?}"; mkdir "$H"; WHOLE="$(whole)"
un < /dev/null; refused "leans (hypr.pre-rig, hypr is empty)"
# Nothing to warn about: a comment, pcall, a command on a key; a hypr-shared that stays.
sandbox pre
printf '%s\n' '  -- hypr-shared' 'pcall(dofile, "/x/.config/hypr-shared/groupbar.lua")' 'local r = "/x/.config/hypr-shared/bin/rigdo "' > "$H/hyprland.lua"
inst; un < /dev/null; code "a comment, pcall and a command don't stop it" 0
hasnt "and nothing is said" "$ERR" "needs files"
sandbox pre; leans "$H"; inst; rm "$C/hypr-shared"; mkdir "$C/hypr-shared"
un < /dev/null; code "a hypr-shared that isn't rigger's stays: no question" 0
# An older rigger's own folder in hypr.pre-rig is not the user's config.
sandbox link; inst; mkdir "$P"; ln -s "$REPO/.config/hypr-shared/entry.lua" "$P/hyprland.lua"; ln -s "$REPO/.config/hypr-shared" "$P/shared"
un < /dev/null; code "rigger's own hypr.pre-rig doesn't count" 0
sandbox pre; inst; WHOLE="$(whole)"
"$RIGGER" uninstall --froce > /dev/null 2>&1; CODE=$?; code "an unknown word" 1
[[ "$(whole)" == "$WHOLE" ]] && ok "and nothing was changed" || bad "--froce changed something"

# links_returning and links__restore_hypr have the same branches: what the first
# says is what the second leaves, in every state above and in these.
agree() {  # <label>
    local said now
    said="$(source "$REPO/lib/rigs.sh"; source "$REPO/lib/links.sh"; links_returning)"
    said="$( [[ -n "$said" ]] && cd "$said" 2>/dev/null && pwd -P && ls -A)"
    [[ "$said" != "$P"* ]] || said="$H${said#"$P"}"
    "$RIGGER" uninstall --force > /dev/null 2>&1
    now="$( [[ -e "$H" ]] && cd "$H" && pwd -P && ls -A)"
    [[ "$said" == "$now" ]] && ok "returning: $1" || bad "returning: $1: said '$said', got '$now'"
}
start pre;  agree "a folder"
start link; agree "a link"
start none; agree "none before rigger"
start link; mkdir "$P"; echo x > "$P/hyprland.conf"; agree "a link, and an older hypr.pre-rig"
start link; mkdir "$P"; echo x > "$P/hyprland.conf"; : > "$W.newer"; agree "a link that is newer than hypr.pre-rig"
start pre;  rm -r "${H:?}"; agree "a folder, hypr is missing"
start link; rm -r "${H:?}"; mkdir "$H"; agree "a link, hypr is empty"
start link; rm -r "${H:?}"; userconf "$H"; agree "a config of the user's is there already"

# ── what stops working ──────────────────────────────────────────────────────
# Without rigger nothing reads these files. Uninstall names those there are, says
# that they stay, and gives the line that loads hypr-local from the user's config.
mine() { mkdir -p "$C/hypr-local"; printf 'hl.monitor({ output = "DP-1" })\nhl.bind("SUPER + U", 1)\n' > "$C/hypr-local/hyprland.lua"; }
luaconf() { USERFP=""; rm "$P/hyprland.conf"; printf '%s\n' "${1:--- mine}" > "$P/hyprland.lua"; }
start pre; un
hasnt "none of these files: nothing about them" "$OUT$ERR" "no longer read"
hasnt "and no warning" "$ERR" "your own keys"
start pre; luaconf; mkdir -p "$C/rigger/rigs/alpha/actions" "$C/rigger/rigs/none"; mine
echo 'launcher = SUPER + D' > "$C/rigger/contract.conf"; echo 'SUPER + A = SUPER + B' > "$C/rigger/rigs/alpha/binds"
: > "$C/rigger/rigs/alpha/actions/lock"; printf '# SUPER + A = SUPER + B\n\n' > "$C/rigger/rigs/none/binds"
un; code "what stops working" 0
has "hypr-local is named" "$OUT" "~/.config/hypr-local/hyprland.lua"
has "and the shared keys" "$OUT" "~/.config/rigger/contract.conf"
has "and a rig's changed keys" "$OUT" "~/.config/rigger/rigs/alpha/binds"
has "and a rig's own actions" "$OUT" "~/.config/rigger/rigs/alpha/actions"
hasnt "one with nothing but comments is not" "$OUT" "rigs/none"
has "where the line goes" "$OUT" "at the end of ~/.config/hypr/hyprland.lua"
has "a monitor is spoken of before anything is changed" "$ERR" "a monitor may go dark"
has "and the keys too" "$ERR" "your own keys kept with rigger stop working after this"
has "what to do with the rest" "$OUT" "the keys in the others work only through rigger"
is "the files are still there" test -s "$C/hypr-local/hyprland.lua" -a -s "$C/rigger/contract.conf"
# The line itself, as printed, in a real lua.
line="$(grep -o 'if not __rigger and .*' <<< "$OUT")"
echo 'print("read")' > "$C/hypr-local/hyprland.lua"
[[ -n "$line" && "$(lua -e "$line")" == read ]] && ok "the line loads the file" || bad "the line: '$line'"
[[ -n "$line" && "$(lua -e "$line $line")" == read ]] && ok "written in two places: once" || bad "two places: '$(lua -e "$line $line")'"
has "and if it is there already" "$OUT" "nothing to do if it is there already"
[[ -n "$line" && -z "$(lua -e "__rigger = {} $line")" ]] && ok "and not when rigger is on again" || bad "twice with rigger: '$line'"
[[ -n "$line" && "$(env -u XDG_CONFIG_HOME lua -e "$line")" == read ]] && ok "also with no XDG_CONFIG_HOME" || bad "no XDG_CONFIG_HOME"

start pre; mine; un
has "a hyprland.conf comes back: the file is named" "$OUT" "~/.config/hypr-local/hyprland.lua"
hasnt "but no lua line for it" "$OUT" "if not __rigger"
has "and why" "$OUT" "is not in lua"
hasnt "hypr-local alone: nothing about others" "$OUT" "work only through rigger"
start pre; echo 'launcher = SUPER + D' > "$C/rigger/contract.conf"; un
has "shared keys alone: a warning" "$ERR" "your own keys"
hasnt "but not about monitors" "$ERR" "monitor"
has "and what to do" "$OUT" "the keys in them work only through rigger"
hasnt "and no line for hypr-local" "$OUT" "if not __rigger"
sandbox none; inst; mine; un; code "no config before rigger" 0
has "no config before rigger: the file is named" "$OUT" "~/.config/hypr-local/hyprland.lua"
hasnt "with no line" "$OUT" "if not __rigger"
start pre; luaconf 'dofile(os.getenv("HOME") .. "/.config/hypr-local/hyprland.lua")'; mine; un
hasnt "a config that loads it by itself: not said" "$OUT$ERR" "hypr-local"
start pre; luaconf '-- see hypr-local'; mine; un
has "a comment about it doesn't count" "$OUT" "if not __rigger"

# ── the program itself ──────────────────────────────────────────────────────
sandbox pre
prog="$XDG_DATA_HOME/rigger"; mkdir -p "$XDG_DATA_HOME" "$HOME/.local/bin"
git clone -q "$REPO" "$prog" 2>/dev/null
cp -a "$REPO/bin" "$REPO/lib" "$REPO/.config" "$prog/"
git -C "$prog" -c user.name=t -c user.email=t@t commit -qam now --allow-empty
git -C "$prog" add -A; git -C "$prog" -c user.name=t -c user.email=t@t commit -qm now --allow-empty
git -C "$prog" update-ref "refs/remotes/origin/$(git -C "$prog" branch --show-current)" HEAD
ln -s "$prog/bin/rigger" "$HOME/.local/bin/rigger"
RIGGER="$prog/bin/rigger"
inst; un
has "the program: where it is and how to delete it" "$OUT" "rm -rf ~/.local/share/rigger"
has "and the command" "$OUT" "rm ~/.local/bin/rigger"
is "uninstall itself deletes neither" test -x "$prog/bin/rigger" -a -L "$HOME/.local/bin/rigger"
git -C "$prog" checkout -q --detach; git -C "$prog" -c user.name=t -c user.email=t@t commit -qm mine --allow-empty; inst; un
hasnt "a commit of yours outside any branch: no command either" "$OUT" "rm -rf"
git -C "$prog" checkout -q -; echo "# mine" >> "$prog/README.md"; inst; un
hasnt "a clone with changes of yours: no command to delete it" "$OUT" "rm -rf"
has "only where it is" "$OUT" "rigger itself: ~/.local/share/rigger"
RIGGER="$REPO/bin/rigger"

# ── the repository moved ────────────────────────────────────────────────────
sandbox pre; USERFP="$(fp "$H")"
mkdir "$T/repo-a"; cp -a "$REPO/bin" "$REPO/lib" "$REPO/.config" "$REPO/src" "$T/repo-a/"
"$T/repo-a/bin/rigger" install > /dev/null 2>&1 || bad "moved: install"
mv "$T/repo-a" "$T/repo-b"
is "moved: hypr-shared and the entry link dangle" test ! -e "$H/hyprland.lua" -a ! -e "$C/hypr-shared"
RIGGER="$T/repo-b/bin/rigger"
out="$("$RIGGER" switch alpha 2>&1)" && ok "moved: a switch from the new place works" || bad "moved: switch: $out"
keep; un; code "moved: uninstall" 0; back "moved: the user's config, not rigger's old folder" pre
kept "moved"
RIGGER="$REPO/bin/rigger"

exit "$failed"
