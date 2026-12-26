#!/usr/bin/env bash
# `rigger rigs add ~/.config/hypr` takes a copy of the user's config and adds
# that (lib/adopt.sh). The source is somebody's only copy: it is only ever read,
# whatever cuts the add off.
#
# hyprctl and the other programs that could reach a session are stand-ins that do
# nothing. Every case starts from a fresh HOME, with a space in its name.
set -uo pipefail

REPO="$(d="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"; until [[ -f "$d/rigs.conf.example" || "$d" == / ]]; do d="$(dirname "$d")"; done; echo "$d")"
failed=0
ok()    { echo "  ok   $1"; }
bad()   { echo "  FAIL $1"; failed=1; }
check() { local label="$1"; shift; if "$@"; then ok "$label"; else bad "$label"; fi; }

TMP="$(mktemp -d)"
trap 'find "$TMP" -type d -exec chmod u+rwx {} + 2>/dev/null; rm -rf "$TMP"' EXIT
unset HYPRLAND_INSTANCE_SIGNATURE WAYLAND_DISPLAY DBUS_SESSION_BUS_ADDRESS
mkdir -p "$TMP/fakebin" "$TMP/cut"
for tool in hyprctl notify-send systemd-run systemctl pkill gsettings grim kitty; do
    printf '#!/bin/sh\nexit 0\n' > "$TMP/fakebin/$tool"
    chmod +x "$TMP/fakebin/$tool"
done
export PATH="$TMP/fakebin:$PATH"
export XDG_RUNTIME_DIR="$TMP/runtime" RIGGER_UNIT_PREFIX="rigger-test-$$-"
mkdir -p "$XDG_RUNTIME_DIR"
RIGGER="$REPO/bin/rigger"

n=0
sandbox() {  # a fresh HOME with an empty ~/.config
    n=$((n + 1))
    export HOME="$TMP/$n/my home"
    export XDG_CONFIG_HOME="$HOME/.config" XDG_STATE_HOME="$HOME/.local/state" XDG_DATA_HOME="$HOME/.local/share"
    C="$XDG_CONFIG_HOME"
    CONF="$C/rigger/rigs.conf"
    STORE="$XDG_DATA_HOME/rigger-rigs"
    mkdir -p "$C"
    cd "$TMP/$n" || exit 1
}
config() {  # <dir>: a hypr folder with the user's own bind
    mkdir -p "$1/scripts"
    echo 'hl.bind("SUPER + T", hl.dsp.exec_cmd("user-bind-marker"))' > "$1/hyprland.lua"
    printf '#!/bin/sh\n' > "$1/scripts/run.sh"; chmod 750 "$1/scripts/run.sh"
}
good_rig() { mkdir -p "$1/hypr"; : > "$1/hypr/hyprland.lua"; }
declare_line() { mkdir -p "$C/rigger"; echo "$1" >> "$CONF"; }

# Content, type, mode and link target of everything under a folder.
fp() {
    (cd "$1" 2>/dev/null || { echo missing; exit; }
     find . -printf '%p|%y|%m|%l\0' | LC_ALL=C sort -z
     find . -type f -print0 | LC_ALL=C sort -z | xargs -0 -r sha256sum -z) | sha256sum
}
# The same plus change times: any write, chmod or rename inside shows.
strict() { echo "$(fp "$1") $(cd "$1" && find . -printf '%p %C@\n' | LC_ALL=C sort | sha256sum)"; }

add() {  # <path>: CODE, OUT (stdout), ERR (stderr)
    "$RIGGER" rigs add "$1" > "$TMP/out" 2> "$TMP/err"; CODE=$?
    OUT="$(cat "$TMP/out")"; ERR="$(cat "$TMP/err")"
}
added() {  # <label> <name>: the last add succeeded and named the rig
    [[ $CODE == 0 && "$OUT" == "$2" ]] && ok "$1" || bad "$1: exit $CODE, out '$OUT', err '${ERR:0:300}'"
}
run() { local out; out="$("$RIGGER" "$@" 2>&1)" || { bad "rigger $*: ${out:0:300}"; return 1; }; }

loaded() {  # what Hyprland would get: the user's bind, once, and no last-error
    local count
    count="$(cd "$TMP" && LIB="$REPO/lib" ENTRY="$C/hypr/hyprland.lua" timeout 60 lua -e '
        package.path = os.getenv("LIB") .. "/?.lua;" .. package.path
        local h, live = require("hl_stub").new(); hl = h
        dofile(os.getenv("ENTRY"))
        local n = 0
        for _, b in ipairs(live) do
            if tostring(b.render):find("user-bind-marker", 1, true) then n = n + 1 end
        end
        io.write(n)
    ' < /dev/null 2>&1)"
    [[ "$count" == 1 && ! -e "$XDG_STATE_HOME/rigger/last-error" ]] && return 0
    echo "       binds: ${count:0:200}; last-error: $(head -c 200 "$XDG_STATE_HOME/rigger/last-error" 2>/dev/null)"
    return 1
}
rigs_count() { "$RIGGER" rigs list 2>/dev/null | grep -o '"name":' | wc -l; }
lines() { grep -c "^$1 = " "$CONF" 2>/dev/null; }

# ── a plain ~/.config/hypr, the whole way round ─────────────────────────────
sandbox; config "$C/hypr"; good_rig "$HOME/rigs/other"
: > "$C/hypr/a file
with a newline"; : > "$C/hypr/a file with spaces"; chmod 600 "$C/hypr/a file with spaces"
declare_line "other = $HOME/rigs/other"
before="$(strict "$C/hypr")"; content="$(fp "$C/hypr")"
add "$C/hypr"
added "add takes a copy and prints its name" my
want='copied your config to ~/.local/share/rigger-rigs/my/hypr
  from now on edit it there; ~/.config/hypr itself was not changed'
[[ "$ERR" == "$want"$'\n''added the rig "my"'* ]] && ok "and says where it is and where to edit" || bad "message: $ERR"
check "~/.config/hypr was not written, chmod-ed or renamed" test "$before" = "$(strict "$C/hypr")"
check "the copy is the same: names, content, modes" test "$content" = "$(fp "$STORE/my/hypr")"
check "the store and its entry are mode 700" test "$(stat -c %a "$STORE" "$STORE/my" | tr '\n' ' ')" = "700 700 "
check "the line is in rigs.conf" grep -qxF "my = $STORE/my" "$CONF"
[[ "$(sed -n 1p "$STORE/my/.origin")" == "$C/hypr" && "$(wc -l < "$STORE/my/.origin")" == 3 ]] \
    && ok ".origin records the source and two fingerprints" || bad ".origin: $(cat "$STORE/my/.origin" 2>&1)"

add "$C/hypr"
added "a second add before install answers with the same rig" my
[[ "$ERR" == 'this is already the rig "my"; nothing was added' && "$(lines my)" == 1 && ! -e "$STORE/my-2" ]] \
    && ok "and says so, without a second copy" || bad "second add: $ERR"

run install; run switch my; check "the user's bind loads from the copy" loaded
check "after install the source is hypr.pre-rig, unchanged" test "$content" = "$(fp "$C/hypr.pre-rig")"
run switch other; run switch my; check "and again after another rig and back" loaded
add "$C/hypr"
added "a second add after install answers with the same rig" my
[[ "$ERR" == 'this is already the rig "my"; nothing was added' && ! -e "$STORE/my-2" ]] \
    && ok "and makes no second copy" || bad "after install: $ERR"

echo '-- edited after adopting' >> "$STORE/my/hypr/hyprland.lua"
edited="$(fp "$STORE/my/hypr")"
out="$("$RIGGER" uninstall 2>&1)" || bad "uninstall: $out"
check "uninstall gives back the original as it was" test "$content" = "$(fp "$C/hypr")"
check "the edited copy is still there" test "$edited" = "$(fp "$STORE/my/hypr")"
[[ "$out" == *'~/.local/share/rigger-rigs/my/hypr'*"you changed it since; those changes are only there"* ]] \
    && ok "uninstall names it and says it was changed" || bad "uninstall: $out"

echo '-- the original edited after uninstall' >> "$C/hypr/hyprland.lua"
add "$C/hypr"
added "an edited original gets a new copy under the next name" my-2
[[ "$ERR" == *'the older copy at ~/.local/share/rigger-rigs/my/hypr stays'* ]] \
    && ok "and the older one is mentioned" || bad "older: $ERR"
check "the older copy is untouched" test "$edited" = "$(fp "$STORE/my/hypr")"
run install; out="$("$RIGGER" uninstall 2>&1)"
[[ "$out" == *'rigger-rigs/my/hypr'* && "$out" == *'rigger-rigs/my-2/hypr'* \
   && "$(grep -c "you changed it since" <<< "$out")" == 1 ]] \
    && ok "only the changed copy is called changed" || bad "two copies: $out"

# ── ~/.config/hypr is a link: the store links to the same folder ────────────
sandbox; config "$HOME/dot files/hypr"; ln -s "$HOME/dot files/hypr" "$C/hypr"; good_rig "$HOME/rigs/other"
declare_line "other = $HOME/rigs/other"
before="$(strict "$HOME/dot files/hypr")"; content="$(fp "$HOME/dot files/hypr")"
add "$C/hypr"
added "a linked ~/.config/hypr is adopted" my
[[ "${ERR%%$'\n'*}" == 'linked to ~/dot files/hypr; keep editing it there' ]] \
    && ok "and says to keep editing the target" || bad "link message: $ERR"
check "the store holds a link to the target" test "$(readlink "$STORE/my/hypr")" = "$HOME/dot files/hypr"
check "the target was only read" test "$before" = "$(strict "$HOME/dot files/hypr")"
run install; run switch my; check "the user's bind loads through the link" loaded
# The folder is the user's own and changes as they work: still the same rig, and
# the changes are not "only" in the store.
echo '-- edited in the dotfiles' >> "$HOME/dot files/hypr/hyprland.lua"
content="$(fp "$HOME/dot files/hypr")"
add "$C/hypr"; added "a linked config edited since is still the same rig" my
check "and no second entry is made" test ! -e "$STORE/my-2"
LINKED="$("$RIGGER" uninstall 2>&1)"
[[ "$LINKED" == *"my/hypr (a link to ~/dot files/hypr)"* && "$LINKED" != *"only there"* ]] \
    && ok "uninstall says the entry is a link, not a changed copy" || bad "linked report: $LINKED"
run install
check "no ~/.config/scripts appears" test ! -e "$C/scripts"
run switch other; run switch my; check "and after another rig and back" loaded
add "$C/hypr"; added "a second add after install, from hypr-was-symlink" my
check "still one copy" test ! -e "$STORE/my-2"
out="$("$RIGGER" uninstall 2>&1)" || bad "uninstall: $out"
[[ "$(readlink "$C/hypr")" == "$HOME/dot files/hypr" && "$content" == "$(fp "$HOME/dot files/hypr")" ]] \
    && ok "uninstall puts the link back, the target unchanged" || bad "link not restored"
[[ "$out" == *'rigger-rigs/my/hypr'* && "$out" != *"changed it since"* ]] \
    && ok "uninstall names the store entry, not as changed" || bad "uninstall: $out"

# The same, but the first add comes after install: only hypr-was-symlink knows.
sandbox; config "$HOME/dots/hypr"; ln -s "$HOME/dots/hypr" "$C/hypr"; good_rig "$HOME/rigs/other"
declare_line "other = $HOME/rigs/other"; run install
add "$C/hypr"; added "a linked config is adopted after install too" my
check "as a link to the same folder" test "$(readlink "$STORE/my/hypr")" = "$HOME/dots/hypr"
run switch my; check "and the user's bind loads" loaded

# An older hypr.pre-rig lying around is not what the user ran.
sandbox; config "$HOME/dots/hypr"; ln -s "$HOME/dots/hypr" "$C/hypr"; config "$C/hypr.pre-rig"
good_rig "$HOME/rigs/other"; declare_line "other = $HOME/rigs/other"; run install
add "$C/hypr"; added "the link wins over an older hypr.pre-rig" my
check "it is the linked folder" test "$(readlink "$STORE/my/hypr")" = "$HOME/dots/hypr"

# ── the name `my` is taken ──────────────────────────────────────────────────
sandbox; config "$C/hypr"; good_rig "$HOME/rigs/my"; good_rig "$HOME/scan/my-2"
declare_line "my = $HOME/rigs/my"; declare_line "rigs = $HOME/scan"
add "$C/hypr"; added "a declared and a scanned rig keep their names" my-3

# ── cut off ─────────────────────────────────────────────────────────────────
realcp="$(command -v cp)"; realmv="$(command -v mv)"
standin() {  # <tool> <body>: only for the next add
    printf '#!/bin/bash\n%s\n' "$2" > "$TMP/cut/$1"; chmod +x "$TMP/cut/$1"
}
half_copy='src="${@: -2:1}"; dst="${@: -1}"; mkdir -p "$dst"; '"'$realcp'"' -a -- "$src/scripts" "$dst/"'
kill_cp="$half_copy; kill -9 \$PPID"
fail_cp="$half_copy; echo 'cp: No space left on device' >&2; exit 1"
fail_mv="[[ \" \$* \" == *' -T '* ]] && exit 1; exec '$realmv' \"\$@\""
kill_mv="'$realmv' \"\$@\" || exit 1; [[ \" \$* \" == *' -T '* ]] && kill -9 \$PPID; exit 0"

cut_off() {  # <label> <tool or -> <body> <exit code>
    sandbox; config "$C/hypr"; good_rig "$HOME/rigs/good"
    declare_line "good = $HOME/rigs/good"
    local before conf path="$PATH"
    before="$(strict "$C/hypr")"; conf="$(sha256sum < "$CONF")"
    rm -f "$TMP/cut/"*
    if [[ "$2" == - ]]; then
        mkdir "$CONF.rigreg-new"      # the registry's temporary can't be written
    else
        standin "$2" "$3"; export PATH="$TMP/cut:$PATH"
    fi
    add "$C/hypr" 2>/dev/null
    export PATH="$path"; rmdir "$CONF.rigreg-new" 2>/dev/null
    [[ $CODE == "$4" ]] && ok "$1: exit $4" || bad "$1: exit $CODE, ${ERR:0:300}"
    if [[ $4 == 1 ]]; then
        [[ "$ERR" == "rigger: couldn't copy your config: "* && "$ERR" != *$'\n'* ]] \
            && ok "$1: one sentence" || bad "$1 message: $ERR"
        check "$1: no temporary folder left" test -z "$(find "$STORE" -maxdepth 1 -name '.adopt-*')"
    fi
    check "$1: the original is intact" test "$before" = "$(strict "$C/hypr")"
    check "$1: rigs.conf is byte for byte the same" test "$conf" = "$(sha256sum < "$CONF")"
    run install; check "$1: install with the good rig works" test -L "$C/hypr/hyprland.lua"
    add "$C/hypr"
    added "$1: the next add works" my
    [[ "$(rigs_count)" == 2 && "$(lines my)" == 1 && ! -e "$STORE/my-2" \
       && -z "$(find "$STORE" -maxdepth 1 -name '.adopt-*')" ]] \
        && ok "$1: exactly one working copy, nothing left over" \
        || bad "$1: $(rigs_count) rigs, store: $(ls -A "$STORE")"
    run switch my; check "$1: and it loads" loaded
}
cut_off "killed during cp"                   cp "$kill_cp" 137
cut_off "cp fails, disk full"                cp "$fail_cp" 1
cut_off "mv into place fails"                mv "$fail_mv" 1
cut_off "the registry can't be written"      -  ""         1
cut_off "killed between mv and the registry" mv "$kill_mv" 137

sandbox; config "$C/hypr"
standin cp "'$realcp' \"\$@\"; echo changed >> \"\${@: -2:1}/hyprland.lua\""
PATH="$TMP/cut:$PATH" "$RIGGER" rigs add "$C/hypr" > /dev/null 2> "$TMP/err"; CODE=$?
[[ $CODE == 1 && "$(cat "$TMP/err")" == *"changed while being copied, run it again"* && ! -e "$STORE/my" && ! -e "$CONF" ]] \
    && ok "a source that changes during the copy is refused" || bad "changed: $CODE $(cat "$TMP/err")"

# ── links inside the config ─────────────────────────────────────────────────
sandbox; config "$C/hypr"; mkdir -p "$HOME/shared" "$C/hypr/ro"; echo s > "$HOME/shared/s.conf"
ln -s scripts/run.sh "$C/hypr/inner"
ln -s ../../shared/s.conf "$C/hypr/outer"
ln -s "$C/hypr/scripts/run.sh" "$C/hypr/absolute-in"
ln -s "$C/hypr/scripts" "$C/hypr/ro/dir-in"; chmod 555 "$C/hypr/ro"
ln -s ../hypr/scripts/run.sh "$C/hypr/out-and-back"
ln -s "$HOME/shared/s.conf" "$C/hypr/absolute-out"
before="$(strict "$C/hypr")"
add "$C/hypr"; added "a config with links is adopted" my
h="$STORE/my/hypr"
is_link() { [[ "$(readlink "$h/$1")" == "$2" ]] && ok "$3" || bad "$3: $1 -> $(readlink "$h/$1")"; }
is_link inner scripts/run.sh "an inner relative link is untouched"
is_link outer "$HOME/shared/s.conf" "an outer relative link becomes absolute"
is_link absolute-in scripts/run.sh "an absolute link into ~/.config/hypr becomes relative"
is_link ro/dir-in ../scripts "also inside a read-only folder"
check "which stays read-only" test "$(stat -c %a "$h/ro")" = 555
is_link out-and-back scripts/run.sh "a link that leaves and comes back stays in the copy"
is_link absolute-out "$HOME/shared/s.conf" "an absolute link elsewhere is untouched"
check "the source's links were not touched" test "$before" = "$(strict "$C/hypr")"
run install; add "$C/hypr"
added "with links into ~/.config/hypr, a second add after install still knows it" my

sandbox; config "$C/hypr"; ln -s nowhere "$C/hypr/broken"; before="$(strict "$C/hypr")"
add "$C/hypr"
[[ $CODE == 1 && "$ERR" == *"broken"* && ! -e "$STORE/my" && ! -e "$CONF" && "$before" == "$(strict "$C/hypr")" ]] \
    && ok "a dangling link is refused by name, before copying" || bad "dangling: $CODE $ERR"

# ── what can't be adopted ───────────────────────────────────────────────────
sandbox; config "$C/hypr"; mkfifo "$C/hypr/a-pipe"
add "$C/hypr"
[[ $CODE == 1 && "$ERR" == *"a-pipe"* && ! -e "$STORE/my" && ! -e "$CONF" ]] \
    && ok "a fifo is refused by name, not read" || bad "fifo: $CODE $ERR"

sandbox; config "$C/hypr"
add "$C/hypr/no-such-folder"
[[ $CODE == 1 && "$ERR" == *"is not a rig"* && ! -e "$STORE" && ! -e "$CONF" ]] \
    && ok "a mistyped folder inside ~/.config/hypr copies nothing" || bad "typo: $CODE $OUT $ERR"

sandbox; mkdir -p "$C/hypr"; : > "$C/hypr/hyprland.conf"
add "$C/hypr"
[[ $CODE == 3 && "$ERR" == *"no hyprland.lua in it"* && ! -e "$STORE/my" && ! -e "$CONF" ]] \
    && ok "a folder without hyprland.lua is refused" || bad "no lua: $CODE $ERR"
[[ "$ERR" == *"old hyprland.conf format"*"0.57"*"lua"* && "$(wc -l <<<"$ERR")" == 1 ]] \
    && ok "and is told to port hyprland.conf to lua" || bad "old format: $ERR"

sandbox; config "$C/hypr"; : > "$C/hypr/hyprland.conf"
add "$C/hypr"
[[ $CODE == 0 && "$ERR" != *"old hyprland.conf format"* && -e "$CONF" ]] \
    && ok "with a hyprland.lua beside it, it is copied as usual" || bad "both files: $CODE $ERR"


# A rig kept deeper inside doesn't turn the answer into "is inside".
sandbox; mkdir -p "$C/hypr/themes/hypr"; : > "$C/hypr/hyprland.conf"; : > "$C/hypr/themes/hypr/hyprland.lua"
add "$C/hypr"
[[ $CODE == 3 && "$ERR" == *"no hyprland.lua in it"* && "$ERR" != *"is inside"* && ! -e "$STORE/my" && ! -e "$CONF" ]] \
    && ok "without a hyprland.lua of its own, that is what it says" || bad "nested: $CODE $ERR"

exit $failed
