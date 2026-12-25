#!/usr/bin/env bash
# lib/links.sh in a sandbox: links are made, a user's own directory is kept aside
# as <name>.pre-rig, a switch to another rig removes what only the old rig had, a
# clash is refused before anything moves, and releasing gives everything back.
#
# This runs on a real laptop inside a live session, so the sandbox comes first and
# a guard checks that every program that could reach the session is a stub that
# only writes its arguments to a log. No rigger code runs before the guard passes.
# Everything is exported from INSIDE this script, never as a `HOME=x cmd` prefix.
set -euo pipefail

# Repo root: walk up to rigs.conf.example.
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
while [ "$REPO" != / ] && [ ! -f "$REPO/rigs.conf.example" ]; do REPO="$(dirname "$REPO")"; done
[ -f "$REPO/rigs.conf.example" ] || { echo "FAIL: repo root not found"; exit 1; }

failed=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; failed=1; }

# ── sandbox ────────────────────────────────────────────────────────────────
REAL_HOME="$HOME"
real_snapshot() {
    { readlink "$REAL_HOME/.config/hypr/hyprland.lua" 2>/dev/null || echo "(no entry link)"
      # No ~/.config at all (a fresh CI user) is a valid state, not a failure:
      # under pipefail a failing find would end the test before its first line.
      { find "$REAL_HOME/.config" -maxdepth 1 -printf '%p -> %l\n' 2>/dev/null || true; } | LC_ALL=C sort
    }
}
BEFORE="$(real_snapshot)"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"
export XDG_CONFIG_HOME="$HOME/.config"
export XDG_STATE_HOME="$HOME/.local/state"
export XDG_RUNTIME_DIR="$TMP/runtime"
mkdir -p "$XDG_CONFIG_HOME/rigger" "$XDG_STATE_HOME/rigger" "$XDG_RUNTIME_DIR"
unset HYPRLAND_INSTANCE_SIGNATURE WAYLAND_DISPLAY DBUS_SESSION_BUS_ADDRESS

FAKEBIN="$TMP/fakebin"
mkdir -p "$FAKEBIN"
STUBS="hyprctl gsettings pkill systemctl systemd-run notify-send grim kitty"
for s in $STUBS; do
    printf '#!/bin/sh\necho "%s $*" >> "%s/calls.log"\nexit 0\n' "$s" "$TMP" > "$FAKEBIN/$s"
    chmod +x "$FAKEBIN/$s"
done
export PATH="$FAKEBIN:$PATH"
export RIGGER_UNIT_PREFIX="rigger-test-$$-"

# The guard: if any of these resolves outside the fakebin, nothing below may run.
for s in $STUBS; do
    if [ "$(command -v "$s")" != "$FAKEBIN/$s" ]; then
        echo "FAIL guard: $s not stubbed"
        exit 1
    fi
done
ok "guard: every program that could reach the session is a stub"

# ── fake rigs ──────────────────────────────────────────────────────────────
mkdir -p "$TMP/rigs/alpha/hypr" "$TMP/rigs/alpha/kitty" "$TMP/rigs/alpha/foot" "$TMP/rigs/beta/hypr" "$TMP/rigs/beta/kitty"
: > "$TMP/rigs/alpha/hypr/hyprland.lua"
: > "$TMP/rigs/alpha/hypr/extra.conf"
: > "$TMP/rigs/beta/hypr/hyprland.lua"
printf 'alpha = %s/rigs/alpha\nbeta = %s/rigs/beta\n' "$TMP" "$TMP" > "$XDG_CONFIG_HOME/rigger/rigs.conf"

source "$REPO/lib/rigs.sh"
source "$REPO/lib/links.sh"

cfg="$XDG_CONFIG_HOME"
alpha="$TMP/rigs/alpha"; beta="$TMP/rigs/beta"
listing() { find "$cfg" -mindepth 1 -printf '%P -> %l\n' | LC_ALL=C sort; }
reset() { rm -rf "$cfg/hypr" "$cfg/kitty" "$cfg/foot" "$cfg"/*.pre-rig; rm -f "$(links_manifest)" "$(links_manifest).to"; }
listed() { grep -v '^#' "$(links_manifest)" || true; }
# What an older rigger leaves: paths only, no record. After a rollback the
# record of the newer one is still there, and stale.
unmarked() { sed -i '/^#/d' "$(links_manifest)"; [ "${1:-}" = stale ] || rm -f "$(links_manifest).to"; }
# The .pre-rig names anywhere in ~/.config.
asides() { find "$cfg" -name '*.pre-rig*' -printf '%P\n' | LC_ALL=C sort | tr '\n' ' '; }
points_into() { [ -L "$1" ] && case "$(readlink "$1")" in "$2"/*) true ;; *) false ;; esac; }

# ── 1. apply on an empty config ────────────────────────────────────────────
echo "1. links_apply on an empty config"
reset
links_apply alpha
[ -L "$cfg/hypr/hyprland.lua" ] && [ "$(readlink -f "$cfg/hypr/hyprland.lua")" = "$(readlink -f "$(links_entry_target)")" ] \
    && ok "hyprland.lua is rigger's entry point" || bad "hyprland.lua does not resolve to the entry point"
points_into "$cfg/hypr/extra.conf" "$alpha" && ok "extra.conf links into alpha" || bad "extra.conf: $(readlink "$cfg/hypr/extra.conf" || echo none)"
points_into "$cfg/kitty" "$alpha" && ok "kitty links into alpha" || bad "kitty not linked into alpha"
points_into "$cfg/foot" "$alpha" && ok "foot links into alpha" || bad "foot not linked into alpha"
m="$(cat "$(links_manifest)")"
for l in "$cfg/hypr/hyprland.lua" "$cfg/hypr/extra.conf" "$cfg/kitty" "$cfg/foot"; do
    printf '%s\n' "$m" | grep -qxF "$l" && ok "manifest lists $l" || bad "manifest lacks $l"
done

# ── 2. a user's own directory is kept aside ────────────────────────────────
echo "2. a user's own kitty directory"
reset
mkdir -p "$cfg/kitty"; echo mine > "$cfg/kitty/kitty.conf"
links_apply alpha
[ "$(cat "$cfg/kitty.pre-rig/kitty.conf" 2>/dev/null)" = mine ] && ok "the user's file is intact in kitty.pre-rig" || bad "kitty.pre-rig lost the file"
points_into "$cfg/kitty" "$alpha" && ok "kitty now links into the rig" || bad "kitty not linked into the rig"

# ── 3. switching to another rig ────────────────────────────────────────────
echo "3. links_apply beta after alpha"
links_apply beta
[ ! -e "$cfg/foot" ] && [ ! -L "$cfg/foot" ] && ok "foot (alpha only) is gone" || bad "foot is still there"
[ ! -e "$cfg/hypr/extra.conf" ] && [ ! -L "$cfg/hypr/extra.conf" ] && ok "extra.conf (alpha only) is gone" || bad "extra.conf is still there"
points_into "$cfg/kitty" "$beta" && ok "kitty links into beta" || bad "kitty not linked into beta"
[ "$(cat "$cfg/kitty.pre-rig/kitty.conf" 2>/dev/null)" = mine ] && ok "kitty.pre-rig is still there" || bad "kitty.pre-rig vanished"
m="$(listed)"
want="$(printf '%s\n%s\n' "$cfg/hypr/hyprland.lua" "$cfg/kitty")"
[ "$m" = "$want" ] && ok "manifest lists beta's links only" || bad "manifest: $m"

# ── 4. preflight refuses a clash and changes nothing ───────────────────────
echo "4. preflight with foot and foot.pre-rig both real"
reset
mkdir -p "$cfg/foot" "$cfg/foot.pre-rig"
before="$(listing)"
if links_preflight alpha 2>"$TMP/pf.err"; then bad "preflight accepted the clash"; else ok "preflight refuses"; fi
grep -q "foot" "$TMP/pf.err" && ok "the refusal names foot" || bad "refusal does not name foot: $(cat "$TMP/pf.err")"
if links_apply alpha 2>/dev/null; then bad "links_apply went ahead"; else ok "links_apply refuses"; fi
[ "$(listing)" = "$before" ] && ok "nothing on disk changed" || bad "the listing changed"

# ── 5. release gives everything back ───────────────────────────────────────
echo "5. links_release_all"
reset
mkdir -p "$cfg/hypr" "$cfg/kitty"; echo h > "$cfg/hypr/own.conf"; echo k > "$cfg/kitty/own.conf"
links_apply alpha
[ "$(cat "$cfg/hypr.pre-rig/own.conf" 2>/dev/null)" = h ] && ok "the user's hypr became hypr.pre-rig" || bad "hypr.pre-rig missing"
# What `rigger install` writes next: release goes by it to know the rig's links.
printf 'alpha\n%s\n%s\n' "$alpha" "$alpha/hypr" > "$XDG_STATE_HOME/rigger/active"
links_release_all
[ "$(cat "$cfg/hypr/own.conf" 2>/dev/null)" = h ] && ok "hypr is back with its file" || bad "hypr not restored"
[ ! -e "$cfg/hypr.pre-rig" ] && ok "hypr.pre-rig is gone" || bad "hypr.pre-rig remains"
[ "$(cat "$cfg/kitty/own.conf" 2>/dev/null)" = k ] && [ ! -L "$cfg/kitty" ] && ok "kitty is back as the user's own" || bad "kitty not restored"
left="$(find "$cfg" -type l ! -path "$cfg/rigger/*" | wc -l)"
[ "$left" -eq 0 ] && ok "no rig links remain" || bad "$left symlinks remain"
[ ! -s "$(links_manifest)" ] && ok "the manifest is empty" || bad "the manifest is not empty"

# ── 6. rigger's folder, also one whose entry link dangles ──────────────────
echo "6. links__hypr_is_ours"
reset
mkdir -p "$cfg/hypr" "$cfg/other folder"
ln -s "$TMP/gone/hypr-shared/entry.lua" "$cfg/other folder/hyprland.lua"
links__hypr_is_ours "$cfg/other folder" && ok "a dangling entry link counts, in a folder given" || bad "dangling entry not recognised"
links__hypr_is_ours && bad "an empty hypr is rigger's" || ok "an empty hypr is not rigger's"
ln -s "$TMP/gone/else.lua" "$cfg/hypr/hyprland.lua"
links__hypr_is_ours && bad "another dangling link is rigger's" || ok "another dangling link is not"

# ── 7. hypr-was-symlink speaks of the latest install only ──────────────────
echo "7. a stale hypr-was-symlink"
was="$XDG_STATE_HOME/rigger/hypr-was-symlink"
reset; echo /old/one > "$was"; links_apply alpha
[ ! -e "$was" ] && [ "$(cat "$was.old")" = /old/one ] && ok "set aside when hypr was missing" || bad "still there: hypr missing"
reset; echo /old/two > "$was"; mkdir -p "$cfg/hypr"; echo h > "$cfg/hypr/own.conf"; links_apply alpha
[ ! -e "$was" ] && [ "$(cat "$was.old")" = /old/two ] && ok "set aside when a real hypr was moved" || bad "still there: real hypr"
echo /kept > "$was"; links_apply beta
[ "$(cat "$was")" = /kept ] && ok "kept while hypr is rigger's" || bad "lost on a switch"
rm -f "${was:?}" "${was:?}.old"

# ── 8. a place that can't be given back ────────────────────────────────────
echo "8. links_release_all with a clash"
reset
mkdir -p "$cfg/kitty"; echo old > "$cfg/kitty/a"; links_apply alpha
rm "${cfg:?}/kitty"; mkdir "$cfg/kitty"
links_release_all && bad "release says all is well" || ok "release returns non-zero"
[ "$(listed)" = "$cfg/kitty" ] && ok "the manifest keeps what is left" || bad "manifest: $(cat "$(links_manifest)")"
[ ! -e "$cfg/foot" ] && [ ! -L "$cfg/foot" ] && ok "the other links are gone" || bad "foot remains"
[ "$(cat "$cfg/kitty.pre-rig/a")" = old ] && ok "kitty.pre-rig is intact" || bad "kitty.pre-rig lost"

# ── 9. a user's own link ───────────────────────────────────────────────────
echo "9. a link the user made (stow)"
reset
mkdir -p "$HOME/dots/kitty"; echo stow > "$HOME/dots/kitty/a"
ln -s "$HOME/dots/kitty" "$cfg/kitty"
links_apply alpha
[ "$(readlink "$cfg/kitty.pre-rig")" = "$HOME/dots/kitty" ] && ok "it is kept as kitty.pre-rig" || bad "the link is gone"
points_into "$cfg/kitty" "$alpha" && ok "kitty links into the rig" || bad "kitty not linked into the rig"
links_apply beta; links_apply alpha
[ -z "$(find "$cfg" -name '*.pre-rig.pre-rig')" ] && [ "$(find "$cfg" -name '*.pre-rig' | wc -l)" -eq 1 ] \
    && ok "rigger's own links are never kept aside" || bad "extra: $(find "$cfg" -name '*.pre-rig*')"
links_release_all
[ "$(readlink "$cfg/kitty")" = "$HOME/dots/kitty" ] && [ ! -L "$cfg/kitty.pre-rig" ] && ok "and it comes back" || bad "not back: $(readlink "$cfg/kitty")"

# Cut off after rigger's link was made and before anything was written after it.
reset
ln -s "$HOME/dots/kitty" "$cfg/kitty"
mkdir -p "$TMP/cut"
printf '#!/bin/bash\n%s "$@"\n[[ "${@: -1}" == */.config/kitty ]] && kill -9 $PPID\nexit 0\n' "$(command -v ln)" > "$TMP/cut/ln"
chmod +x "$TMP/cut/ln"
( export PATH="$TMP/cut:$PATH"; bash -c 'source "$1/lib/rigs.sh"; source "$1/lib/links.sh"; links_apply alpha' _ "$REPO" ) >/dev/null 2>&1 || true
points_into "$cfg/kitty" "$alpha" && ok "cut off with rigger's link made" || bad "the cut did not happen: $(readlink "$cfg/kitty")"
links_apply alpha
[ "$(readlink "$cfg/kitty.pre-rig")" = "$HOME/dots/kitty" ] && ok "after a run cut off, the kept link is still the user's" || bad "kept: $(readlink "$cfg/kitty.pre-rig")"

# With kitty.pre-rig taken, the switch still goes on and says where the link led.
reset
ln -s "$HOME/dots/kitty" "$cfg/kitty"; mkdir "$cfg/kitty.pre-rig"
said="$(links_apply alpha 2>&1)" && ok "kitty.pre-rig taken: the switch goes on" || bad "it failed: $said"
[[ "$said" == *"$HOME/dots/kitty"* ]] && ok "and says where the link led" || bad "said: $said"
reset

# ── 10. rigger's own folders inside a rig ──────────────────────────────────
echo "10. a rig that holds rigger and hypr-shared"
mkdir -p "$alpha/rigger" "$alpha/hypr-shared"
[ "$(rigs_links alpha | tr '\n' ' ')" = "foot kitty " ] && ok "bash: neither goes to ~/.config" || bad "bash: $(rigs_links alpha | tr '\n' ' ')"
got="$(LUA_PATH="$REPO/lib/?.lua;;" lua -e 'local r = require("rigs"); print(table.concat(r.links(r.find("alpha")), " "))')"
[ "$got" = "foot kitty" ] && ok "lua: neither goes to ~/.config" || bad "lua: $got"
# 0.5.0 linked both and listed them. After the update rigger's own link must stay:
# the entry point is reached through it. A settings folder kept aside comes back.
reset
links_apply alpha
rm -rf "${cfg:?}/hypr-shared"; ln -s "$REPO/.config/hypr-shared" "$cfg/hypr-shared"
mv "$cfg/rigger" "$cfg/rigger.pre-rig"; ln -s "$alpha/rigger" "$cfg/rigger"
cp "$cfg/rigger.pre-rig/rigs.conf" "$alpha/rigger/"
unmarked
printf '%s\n' "$cfg/hypr-shared" "$cfg/rigger" >> "$(links_manifest)"
links_apply alpha
[ "$(readlink "$cfg/hypr-shared")" = "$REPO/.config/hypr-shared" ] && ok "listed by 0.5.0: rigger's hypr-shared stays" || bad "hypr-shared: $(readlink "$cfg/hypr-shared" || echo gone)"
[ ! -L "$cfg/rigger" ] && [ -f "$cfg/rigger/rigs.conf" ] && ok "and the settings folder is the user's again" || bad "rigger: $(ls -ld "$cfg/rigger")"
rm -r "$alpha/rigger"; rmdir "$alpha/hypr-shared"

# ── 11. the record of what rigger wrote ────────────────────────────────────
echo "11. links.to"
reset
links_apply alpha
[ "$(tail -n 1 "$(links_manifest)")" = "# links.to" ] && ok "the manifest says it has a record" || bad "last line: $(tail -n 1 "$(links_manifest)")"
for l in kitty hypr/extra.conf; do
    t="$alpha/$l"
    grep -qxF -- "$cfg/$l"$'\t'"$t" "$(links_manifest).to" 2>/dev/null && ok "the record has $l" || bad "record lacks $l"
done
[[ "$("$REPO/bin/rigger" status)" != *'#'* ]] && ok "status does not show the marker" || bad "status: $("$REPO/bin/rigger" status)"

# A link somebody else put where rigger's was is theirs.
mkdir -p "$HOME/dots/kitty"; : > "$HOME/dots/extra.conf"
theirs() {  # apply alpha, then the user's links over rigger's
    reset; links_apply alpha
    ln -sfnT "$HOME/dots/kitty" "$cfg/kitty"; ln -sfnT "$HOME/dots/extra.conf" "$cfg/hypr/extra.conf"
}
is_theirs() { [ "$(readlink "$1")" = "$HOME/dots/${2}" ]; }
theirs; links_apply beta
is_theirs "$cfg/kitty.pre-rig" kitty && ok "a stow link over rigger's is kept by the next switch" || bad "kitty.pre-rig: $(readlink "$cfg/kitty.pre-rig" || echo none)"
is_theirs "$cfg/hypr/extra.conf" extra.conf && ok "one inside hypr is left where it is" || bad "extra.conf: $(readlink "$cfg/hypr/extra.conf" || echo gone)"
theirs; links_release_all || true
is_theirs "$cfg/kitty" kitty && ok "uninstall leaves it" || bad "kitty: $(readlink "$cfg/kitty" || echo gone)"
# With the user's own kept aside already, release leaves both.
reset; mkdir "$cfg/kitty"; echo old > "$cfg/kitty/a"; links_apply alpha
ln -sfnT "$HOME/dots/kitty" "$cfg/kitty"
links_release_all && bad "release says all is well" || ok "a link of theirs and a .pre-rig: release says so"
is_theirs "$cfg/kitty" kitty && [ "$(cat "$cfg/kitty.pre-rig/a")" = old ] && ok "and leaves both" || bad "$(ls -l "$cfg")"
[[ "${LINKS_FAILED[*]}" == *".config/kitty:"*".config/kitty.pre-rig"* ]] && ok "naming both" || bad "said: ${LINKS_FAILED[*]}"
[ "$(listed)" = "$cfg/kitty" ] && grep -q '^# links.to$' "$(links_manifest)" && ok "the path stays listed, with a record" || bad "manifest: $(cat "$(links_manifest)")"
links_release_all || true
is_theirs "$cfg/kitty" kitty && ok "and a second run leaves it too" || bad "kitty: $(readlink "$cfg/kitty" || echo gone)"

# The mv to .pre-rig fails: the path is listed all the same, the link stays theirs.
reset; ln -s "$HOME/dots/kitty" "$cfg/kitty"
printf '#!/bin/bash\n[[ "${@: -1}" == */kitty.pre-rig ]] && exit 1\nexec %s "$@"\n' "$(command -v mv)" > "$TMP/cut/mv"
chmod +x "$TMP/cut/mv"; rm "$TMP/cut/ln"
saved="$PATH"; export PATH="$TMP/cut:$PATH"; hash -r
links_apply alpha 2>/dev/null && bad "a failed mv is not reported" || ok "a failed mv: non-zero"
export PATH="$saved"; hash -r
is_theirs "$cfg/kitty" kitty && ok "and nothing is replaced" || bad "kitty: $(readlink "$cfg/kitty")"
links_release_all || true
is_theirs "$cfg/kitty" kitty && ok "uninstall leaves that link" || bad "kitty: $(readlink "$cfg/kitty" || echo gone)"
reset

# The user's own link with the very text rigger would write.
ln -s "$alpha/kitty" "$cfg/kitty"
links_apply alpha
[ -z "$(asides)" ] && ! listed | grep -qxF "$cfg/kitty" && ok "a link already right is left, and not listed" || bad "asides: $(asides); listed: $(listed)"
links_apply beta
[ "$(readlink "$cfg/kitty.pre-rig")" = "$alpha/kitty" ] && ok "and is kept aside for another rig" || bad "kitty.pre-rig: $(readlink "$cfg/kitty.pre-rig" || echo none)"
links_release_all || true
[ "$(readlink "$cfg/kitty")" = "$alpha/kitty" ] && ok "and comes back" || bad "kitty: $(readlink "$cfg/kitty" || echo gone)"

# rigger's own links are never taken for the user's: after an update (no record)
# and after a rollback (a record that speaks of another rig), with the rig still
# there, moved, or gone from rigs.conf.
cp "$XDG_CONFIG_HOME/rigger/rigs.conf" "$TMP/rigs.conf.keep"
for how in update rollback moved gone; do
    reset; cp "$TMP/rigs.conf.keep" "$XDG_CONFIG_HOME/rigger/rigs.conf"
    case "$how" in
        rollback) links_apply beta
                  cp "$(links_manifest).to" "$TMP/stale" 2>/dev/null || : > "$TMP/stale"
                  links_apply alpha; cp "$TMP/stale" "$(links_manifest).to"; unmarked stale ;;
        *)        links_apply alpha; unmarked ;;
    esac
    case "$how" in
        moved) cp -r "$alpha" "$TMP/rigs/alpha-moved"; sed -i "s#^alpha = .*#alpha = $TMP/rigs/alpha-moved#" "$XDG_CONFIG_HOME/rigger/rigs.conf" ;;
        gone)  sed -i '/^alpha = /d' "$XDG_CONFIG_HOME/rigger/rigs.conf" ;;
    esac
    links_apply beta
    [ -z "$(asides)" ] && points_into "$cfg/kitty" "$beta" && [ ! -L "$cfg/hypr/extra.conf" ] && [ ! -L "$cfg/foot" ] \
        && ok "$how: beta replaces all of alpha's links" || bad "$how: asides '$(asides)'"
    case "$how" in
        update|rollback) links_apply alpha
            [ -z "$(asides)" ] && points_into "$cfg/kitty" "$alpha" && points_into "$cfg/hypr/extra.conf" "$alpha" \
                && ok "$how: and back again" || bad "$how: asides '$(asides)'" ;;
    esac
done
rm -rf "$TMP/rigs/alpha-moved"; cp "$TMP/rigs.conf.keep" "$XDG_CONFIG_HOME/rigger/rigs.conf"

# The last write failing is not an error: the wider record from before stays.
reset; links_apply alpha
printf '#!/bin/bash\nif [[ "${@: -1}" == */rigger/links ]]; then [[ -e "%s" ]] && exit 1; : > "%s"; fi\nexec %s "$@"\n' \
    "$TMP/once" "$TMP/once" "$(command -v mv)" > "$TMP/cut/mv"
export PATH="$TMP/cut:$PATH"; hash -r
links_apply beta && ok "the final write failing: still zero" || bad "non-zero"
export PATH="$saved"; hash -r
listed | grep -qxF "$cfg/foot" && listed | grep -qxF "$cfg/kitty" && ok "and the wider manifest stays" || bad "manifest: $(listed)"
[ ! -e "$(links_manifest).new" ] && ok "with no .new left" || bad "links.new is left"
reset

# ── 12. ~/.config/hypr was a link, and the switch over was cut off ──────────
echo "12. a linked hypr, cut off after each step"
mine="$HOME/dots/hypr"; mkdir -p "$mine"; echo mine > "$mine/hyprland.conf"
new="$cfg/.hypr-rigger-new"
linked() {  # [pre]: hypr as the user's link; with "pre", an older hypr.pre-rig too
    reset; rm -rf "$new" "$cfg"/.hypr-rigger-old* "$was" "$was.old" "$was.newer"
    [ "${1:-}" != pre ] || mkdir "$cfg/hypr.pre-rig"
    ln -s "$mine" "$cfg/hypr"
}
# links_apply in a shell of its own that dies right after this call of <tool>.
cut_after() {  # <tool> <last argument, as a pattern>
    rm -rf "$TMP/cut"; mkdir -p "$TMP/cut"
    printf '#!/bin/bash\n%s "$@"\n[[ "${@: -1}" == %s ]] && kill -9 $PPID\nexit 0\n' "$(command -v "$1")" "$2" > "$TMP/cut/$1"
    chmod +x "$TMP/cut/$1"
    local rc=0
    ( export PATH="$TMP/cut:$PATH"; bash -c 'source "$1/lib/rigs.sh"; source "$1/lib/links.sh"; links_apply alpha' _ "$REPO" ) >/dev/null 2>&1 || rc=$?
    [ "$rc" -eq 137 ]
}
given_back() {  # <label>
    links_release_all >/dev/null 2>&1 || bad "$1: release failed"
    [ -L "$cfg/hypr" ] && [ "$(readlink "$cfg/hypr")" = "$mine" ] && [ "$(cat "$mine/hyprland.conf")" = mine ] \
        && ok "$1: uninstall gives the link back" || bad "$1: hypr: $(ls -ld "$cfg/hypr" 2>&1)"
    [ -z "$(find "$cfg" -maxdepth 1 -name '.hypr-rigger-*')" ] && ok "$1: no work folder is left" || bad "$1: left: $(ls -A "$cfg")"
}
for pre in "" pre; do
    for step in "mv */hypr-was-symlink" "mkdir */.hypr-rigger-new" "ln */.hypr-rigger-new/hyprland.lua" \
                "rm */.config/hypr" "mv */.config/hypr"; do
        read -r tool at <<< "$step"
        label="cut after $tool ${at##*/}${pre:+, a .pre-rig there}"
        linked $pre
        cut_after "$tool" "$at" && ok "$label: cut off" || bad "$label: the cut did not happen"
        given_back "$label"
        linked $pre
        cut_after "$tool" "$at" || true
        links_apply alpha
        links__hypr_is_ours && [ ! -e "$new" ] && ok "$label: the next switch finishes it" || bad "$label: $(ls -A "$cfg")"
        given_back "$label, then a switch"
    done
done
# An uninstall cut off between its two renames leaves the link under that name.
linked; links_apply alpha
mv "$cfg/hypr" "$cfg/.hypr-rigger-old"; ln -s "$mine" "$new"
links_apply alpha
links__hypr_is_ours && ok "a link left as .hypr-rigger-new: the switch goes on" || bad "$(ls -A "$cfg")"
given_back "a link left as .hypr-rigger-new"

# ── the real home was never touched ────────────────────────────────────────
[ "$(real_snapshot)" = "$BEFORE" ] && ok "the real ~/.config is unchanged" || bad "the real ~/.config changed"

[ "$failed" -eq 0 ] && echo "links: all ok" || { echo "links: FAILED"; exit 1; }
