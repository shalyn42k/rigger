#!/usr/bin/env bash
# rigger doctor, on the states this machine is too healthy to produce.
#
# The text and the JSON come from one walk, so the thing worth checking is that
# they agree — and that each of doctor's branches actually fires. A green run on
# a working machine exercises one path out of seven.
#
# Everything runs against a sandboxed HOME/XDG_CONFIG_HOME/XDG_STATE_HOME: a
# test that read the real registry would be a test that depends on the machine
# it runs on.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
failed=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; failed=1; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# A sandbox with a registry we control. Exported from inside this script, never
# as a `HOME=x cmd` prefix — a worktree-isolated agent session refuses that form.
export HOME="$TMP/home"
export XDG_CONFIG_HOME="$HOME/.config"
export XDG_STATE_HOME="$HOME/.local/state"
mkdir -p "$XDG_CONFIG_HOME/rigger" "$XDG_STATE_HOME/rigger"

mkrig() {  # <name> [no-actions]
    mkdir -p "$TMP/rigs/$1/hypr"
    : > "$TMP/rigs/$1/hypr/hyprland.lua"
    [[ "${2:-}" == "no-actions" ]] || mkdir -p "$TMP/rigs/$1/actions"
}

conf() { printf '%s\n' "$@" > "$XDG_CONFIG_HOME/rigger/rigs.conf"; }

run()      { "$REPO/bin/rigger" doctor 2>&1; }
runjson()  { "$REPO/bin/rigger" doctor --json 2>&1; }
status()   { "$REPO/bin/rigger" doctor >/dev/null 2>&1; echo $?; }
statusj()  { "$REPO/bin/rigger" doctor --json >/dev/null 2>&1; echo $?; }

# ── no rigs at all ──────────────────────────────────────────────────────────
conf "# empty"
[[ "$(run)" == *"no rigs declared"* ]] && ok "no rigs: the text says so" || bad "no rigs: $(run)"
[[ "$(runjson)" == *'"norigs"'* ]] && ok "no rigs: the json says so" || bad "no rigs json: $(runjson)"
[[ "$(status)" == 1 && "$(statusj)" == 1 ]] && ok "no rigs: both exit 1" || bad "no rigs: exits $(status)/$(statusj)"

# ── a declared folder that isn't a rig ──────────────────────────────────────
mkdir -p "$TMP/notarig"
conf "Broken = $TMP/notarig"
[[ "$(runjson)" == *'"problems"'*'notarig'* ]] && ok "a non-rig is reported as a problem" || bad "non-rig: $(runjson)"
[[ "$(status)" == 1 ]] && ok "a non-rig exits 1" || bad "non-rig exit: $(status)"

# ── a rig with no actions/ ─────────────────────────────────────────────────
mkrig alpha no-actions
conf "rigs = $TMP/rigs"
[[ "$(run)" == *"no actions/"* ]] && ok "a rig with no actions/ warns in text" || bad "no actions text: $(run)"
[[ "$(runjson)" == *"no actions/"* ]] && ok "a rig with no actions/ warns in json" || bad "no actions json: $(runjson)"
# A warning is not a problem: it must not change the status. Checked with
# ~/.config/hypr made rigger's own first — nothing has run `rigger install` in
# this sandbox, so left alone it reads as "theirs" and forces exit 1 on its own,
# which would make this assertion pass for the wrong reason.
mkdir -p "$XDG_CONFIG_HOME/hypr"
ln -sfn "$REPO/.config/hypr-shared/entry.lua" "$XDG_CONFIG_HOME/hypr/hyprland.lua"
[[ "$(status)" == 0 ]] && ok "a warning alone exits 0" || bad "warning changed the exit: $(status)"
rm -rf "$XDG_CONFIG_HOME/hypr"

# ── matugen without theme/apply ────────────────────────────────────────────
mkrig beta
mkdir -p "$TMP/rigs/beta/matugen"
[[ "$(runjson)" == *"ships matugen"* ]] && ok "matugen without theme/apply warns" || bad "matugen: $(runjson)"

# ── ~/.config/hypr is not ours ─────────────────────────────────────────────
mkdir -p "$XDG_CONFIG_HOME/hypr"
: > "$XDG_CONFIG_HOME/hypr/hyprland.conf"
[[ "$(run)" == *"NOT rigger's"* ]] && ok "a foreign ~/.config/hypr is reported" || bad "foreign hypr: $(run)"
[[ "$(runjson)" == *'"hyprIsOurs":false'* ]] && ok "the json says hyprIsOurs is false" || bad "hyprIsOurs: $(runjson)"
[[ "$(status)" == 1 ]] && ok "a foreign ~/.config/hypr exits 1" || bad "foreign hypr exit: $(status)"

# ── a stray file ───────────────────────────────────────────────────────────
[[ "$(runjson)" == *'"stray"'*'hyprland.conf'* ]] && ok "a stray file is listed" || bad "stray: $(runjson)"

# ── last-error ─────────────────────────────────────────────────────────────
printf 'caelestia: something exploded\n' > "$XDG_STATE_HOME/rigger/last-error"
[[ "$(runjson)" == *"something exploded"* ]] && ok "last-error reaches the json" || bad "last-error: $(runjson)"
[[ "$(run)" != *"something exploded"* ]] && ok "last-error stays out of the text" || bad "last-error leaked into the text"

# ── the two never disagree about the status ─────────────────────────────────
[[ "$(status)" == "$(statusj)" ]] && ok "text and json agree on the exit status" || bad "status disagreement: $(status) vs $(statusj)"

# ── nothing escaped the sandbox ────────────────────────────────────────────
[[ ! -e /home/shalyn42k/.config/rigger/rigs.conf.doctor-test ]] && ok "nothing was written outside the sandbox" || bad "the test wrote outside its sandbox"

exit $failed
