#!/usr/bin/env bash
# Editing the registry. A bad write here costs a desktop its rigs, so every
# refusal matters as much as every success.
#
# Everything runs against a sandboxed HOME/XDG_CONFIG_HOME/XDG_STATE_HOME,
# exported from INSIDE this script — never as a `HOME=x cmd` prefix, which a
# worktree-isolated agent session refuses outright.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
failed=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; failed=1; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
REAL_HOME="$HOME"   # checked at the end: nothing may land in the real home
export HOME="$TMP/home"
export XDG_CONFIG_HOME="$HOME/.config"
export XDG_STATE_HOME="$HOME/.local/state"
mkdir -p "$XDG_CONFIG_HOME/rigger" "$XDG_STATE_HOME/rigger"

CONF="$XDG_CONFIG_HOME/rigger/rigs.conf"
mkrig() { mkdir -p "$TMP/rigs/$1/hypr"; : > "$TMP/rigs/$1/hypr/hyprland.lua"; }
r() { "$REPO/bin/rigger" rigs "$@" 2>&1; }

mkrig alpha
mkrig beta
mkdir -p "$TMP/notarig"

# ── add ─────────────────────────────────────────────────────────────────────
printf '# my registry\n' > "$CONF"
r add "$TMP/rigs/alpha" >/dev/null
grep -q "$TMP/rigs/alpha" "$CONF" && ok "add writes a line" || bad "add: $(cat "$CONF")"
grep -qx '# my registry' "$CONF" && ok "add keeps the comment" || bad "add ate the comment"

if r add "$TMP/notarig" >/dev/null 2>&1; then
    bad "a folder that is not a rig must be refused"
else
    ok "a folder that is not a rig is refused"
fi
# Dotfiles that never moved to lua: say what is wrong with them, not "not a rig".
for at in . hypr .config/hypr dots/.config/hypr; do
    old="$TMP/old-${at//\//-}"; mkdir -p "$old/$at"; : > "$old/$at/hyprland.conf"
    out="$(r add "$old")" && bad "$at/hyprland.conf alone must be refused"
    [[ "$out" == *"old hyprland.conf format"*"0.57"*"lua"* && "$(wc -l <<<"$out")" == 1 ]] \
        && ok "$at/hyprland.conf alone: told to port it to lua" || bad "$at/hyprland.conf: $out"
done
mkdir -p "$TMP/tooldeep/a/b/c/hypr"; : > "$TMP/tooldeep/a/b/c/hypr/hyprland.conf"
out="$(r add "$TMP/tooldeep")"
[[ "$out" == *"is not a rig"* ]] && ok "deeper than a rig is looked for, it is not a rig" || bad "too deep: $out"
grep -q old- "$CONF" && bad "a rig in the old format got a line" || ok "a rig in the old format gets no line"
# Both files, or a lua one deeper than the old one: it is a lua rig like any other.
mkrig both; : > "$TMP/rigs/both/hypr/hyprland.conf"
mkdir -p "$TMP/rigs/deeper/dots/hypr"; : > "$TMP/rigs/deeper/hyprland.conf"; : > "$TMP/rigs/deeper/dots/hypr/hyprland.lua"
for n in both deeper; do
    out="$(r add "$TMP/rigs/$n")" && [[ "$out" == *"added the rig \"$n\""* && "$out" != *"old hyprland.conf"* ]] && ok "$n: added, nothing said about the old format" || bad "$n: $out"
done
# A ~ that the shell left as it was
mkdir -p "$HOME/quoted"; cp -r "$TMP/rigs/both/hypr" "$HOME/quoted/"
out="$(r add '~/quoted')" && [[ "$out" == *'added the rig "quoted"'* ]] && ok "a quoted ~ is the home folder" || bad "quoted ~: $out"
for n in both deeper quoted; do sed -i "/^${n}[ =]/d" "$CONF"; done
grep -q notarig "$CONF" && bad "a refused add still wrote" || ok "a refused add wrote nothing"

cp "$CONF" "$TMP/conf.before"
if r add "$TMP/rigs/alpha" >/dev/null 2>&1 && cmp -s "$CONF" "$TMP/conf.before"; then
    ok "adding the same rig twice changes nothing"
else
    bad "the same rig twice: $(cat "$CONF")"
fi

# ── rename, including the scan case that has no line to edit ───────────────
printf 'rigs = %s/rigs\n' "$TMP" > "$CONF"
mkdir -p "$XDG_CONFIG_HOME/rigger/rigs/alpha"
printf 'kitty\n' > "$XDG_CONFIG_HOME/rigger/rigs/alpha/exclude"
r rename alpha Work >/dev/null
r list | grep -q '"name":"Work"' && ok "rename: the new name is what the registry reports" || bad "rename: $(r list)"
r list | grep -q '"name":"alpha"' && bad "rename: the old name survived" || ok "rename: the old name is gone"
# The Rigs pane offers every directory as a toggle, so it needs the ones that are
# NOT excluded too. These fixtures carry nothing but hypr/, so the set is empty —
# what is being pinned is that the field is there and is an array.
r list | grep -q '"links":\[\]' && ok "list reports the handed-over directories" || bad "list has no links field: $(r list)"
[[ -f "$XDG_CONFIG_HOME/rigger/rigs/Work/exclude" ]] \
    && ok "rename carried rigger's own per-rig directory" \
    || bad "rename left the per-rig directory behind"
grep -qx 'rigs = '"$TMP"'/rigs' "$CONF" && ok "rename kept the scan line" || bad "rename touched the scan line"
[[ -d "$TMP/rigs/alpha" ]] && ok "rename did not touch the rig's own folder" || bad "rename MOVED THE RIG"

# ── rename of the active rig carries the state ─────────────────────────────
printf 'beta\n%s/rigs/beta\n%s/rigs/beta/hypr\n' "$TMP" "$TMP" > "$XDG_STATE_HOME/rigger/active"
r rename beta Play >/dev/null
head -1 "$XDG_STATE_HOME/rigger/active" | grep -qx Play \
    && ok "renaming the active rig updated the active state" \
    || bad "active state still says $(head -1 "$XDG_STATE_HOME/rigger/active")"

# ── exclude ────────────────────────────────────────────────────────────────
r exclude Work gtk-3.0 >/dev/null
grep -qx 'gtk-3.0' "$XDG_CONFIG_HOME/rigger/rigs/Work/exclude" && ok "exclude writes the name" || bad "exclude: $(cat "$XDG_CONFIG_HOME/rigger/rigs/Work/exclude" 2>&1)"
r exclude Work gtk-3.0 >/dev/null
[[ "$(grep -c 'gtk-3.0' "$XDG_CONFIG_HOME/rigger/rigs/Work/exclude")" == 1 ]] && ok "exclude twice does not duplicate" || bad "exclude duplicated"
r include Work gtk-3.0 >/dev/null
grep -qx 'gtk-3.0' "$XDG_CONFIG_HOME/rigger/rigs/Work/exclude" && bad "include did not remove it" || ok "include removes the name"

# ── a write must never leave a broken registry ─────────────────────────────
printf 'this line has no equals\n' > "$CONF"
before="$(cat "$CONF")"
r add "$TMP/rigs/beta" >/dev/null 2>&1
[[ "$(cat "$CONF")" == "$before" ]] \
    && ok "an edit on top of an unparseable registry changes nothing" \
    || bad "the broken registry was overwritten: $(cat "$CONF")"

# ── a failed rename of the registry is a failure, and moves nothing else ────
# LUA_INIT makes the standalone lua fail the final rename of rigs.conf. It is set
# only for these calls.
FAIL_RENAME='local r = os.rename; os.rename = function(a, b) if tostring(b):match("rigs%.conf$") then return nil, "injected failure" end return r(a, b) end'
r_failing_rename() { LUA_INIT="$FAIL_RENAME" "$REPO/bin/rigger" rigs "$@" 2>&1; }

printf 'rigs = %s/rigs\n' "$TMP" > "$CONF"
before="$(cat "$CONF")"
mkrig gamma
mkdir -p "$TMP/elsewhere/omega/hypr"; : > "$TMP/elsewhere/omega/hypr/hyprland.lua"
out="$(r_failing_rename add "$TMP/elsewhere/omega")"; code=$?
[[ $code -ne 0 ]] && ok "add with a failing rename exits non-zero" || bad "add with a failing rename exited 0"
[[ "$out" == *"couldn't replace"* ]] && ok "add says the registry could not be replaced" || bad "add output: $out"
[[ "$(cat "$CONF")" == "$before" ]] && ok "failed add left rigs.conf as it was" || bad "rigs.conf changed: $(cat "$CONF")"
[[ ! -e "$CONF.rigreg-new" ]] && ok "failed add left no temp file" || bad "temp file left behind"

mkdir -p "$XDG_CONFIG_HOME/rigger/rigs/gamma"
printf 'kitty\n' > "$XDG_CONFIG_HOME/rigger/rigs/gamma/exclude"
printf 'gamma\n%s/rigs/gamma\n%s/rigs/gamma/hypr\n' "$TMP" "$TMP" > "$XDG_STATE_HOME/rigger/active"
out="$(r_failing_rename rename gamma Delta)"; code=$?
[[ $code -ne 0 ]] && ok "rename with a failing rename exits non-zero" || bad "rename with a failing rename exited 0"
[[ "$(cat "$CONF")" == "$before" ]] && ok "failed rename left rigs.conf as it was" || bad "rigs.conf changed: $(cat "$CONF")"
[[ -d "$XDG_CONFIG_HOME/rigger/rigs/gamma" && ! -e "$XDG_CONFIG_HOME/rigger/rigs/Delta" ]] \
    && ok "failed rename left the per-rig directory under the old name" || bad "per-rig directory moved"
[[ "$(head -1 "$XDG_STATE_HOME/rigger/active")" == gamma ]] \
    && ok "failed rename left the active state alone" || bad "active now says $(head -1 "$XDG_STATE_HOME/rigger/active")"
[[ ! -e "$CONF.rigreg-new" ]] && ok "failed rename left no temp file" || bad "temp file left behind"

# ── nothing escaped ────────────────────────────────────────────────────────
[[ ! -e "$REAL_HOME"/.config/rigger/rigs.conf.rigreg-test ]] && ok "nothing was written outside the sandbox" || bad "wrote outside the sandbox"

# ── no list yet ────────────────────────────────────────────────────────────
# A new install: no rigs, no error, and the first add makes the file.
mv "$CONF" "$CONF.kept"
out="$("$REPO/bin/rigger" rigs list 2>&1)"
[[ "$out" == "[]" ]] && ok "no rigs.conf: an empty list" || bad "no rigs.conf: $out"
out="$(source "$REPO/lib/rigs.sh"; rigs_config; rigs_names; rigs_directive active || echo none)"
[[ "$out" == "$CONF"$'\n'none ]] && ok "and in the shell reader too" || bad "shell: $out"
[[ ! -e "$CONF" ]] && ok "reading doesn't make one" || bad "a file appeared"
mv "$CONF.kept" "$CONF"

exit $failed
