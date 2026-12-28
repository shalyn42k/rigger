#!/usr/bin/env bash
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
failed=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; failed=1; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

REAL_HOME="$HOME"
export HOME="$TMP/home"
export XDG_CONFIG_HOME="$HOME/.config"
export XDG_STATE_HOME="$HOME/.local/state"
mkdir -p "$XDG_CONFIG_HOME/rigger" "$XDG_STATE_HOME/rigger"

mkrig() {
    mkdir -p "$TMP/rigs/$1/hypr"
    : > "$TMP/rigs/$1/hypr/hyprland.lua"
    [[ "${2:-}" == "no-actions" ]] || mkdir -p "$TMP/rigs/$1/actions"
}

conf() { printf '%s\n' "$@" > "$XDG_CONFIG_HOME/rigger/rigs.conf"; }

run()      { "$REPO/bin/rigger" doctor 2>&1; }
runjson()  { "$REPO/bin/rigger" doctor --json 2>&1; }
status()   { "$REPO/bin/rigger" doctor >/dev/null 2>&1; echo $?; }
statusj()  { "$REPO/bin/rigger" doctor --json >/dev/null 2>&1; echo $?; }

conf "# empty"
[[ "$(run)" == *"no rigs declared"* ]] && ok "no rigs: the text says so" || bad "no rigs: $(run)"
[[ "$(runjson)" == *'"norigs"'* ]] && ok "no rigs: the json says so" || bad "no rigs json: $(runjson)"
[[ "$(status)" == 1 && "$(statusj)" == 1 ]] && ok "no rigs: both exit 1" || bad "no rigs: exits $(status)/$(statusj)"

mkdir -p "$TMP/notarig"
conf "Broken = $TMP/notarig"
[[ "$(runjson)" == *'"problems"'*'notarig'* ]] && ok "a non-rig is reported as a problem" || bad "non-rig: $(runjson)"
[[ "$(status)" == 1 ]] && ok "a non-rig exits 1" || bad "non-rig exit: $(status)"

conf "this has no equals"
expected_line="rigs $XDG_CONFIG_HOME/rigger/rigs.conf:1: expected \"<name> = <path>\", got \"this has no equals\""
[[ $'\n'"$(run)"$'\n' == *$'\n'"$expected_line"$'\n'* ]] \
    && ok "a malformed rigs.conf line is reported unindented, like the old code did" \
    || bad "malformed line: $(run)"
[[ "$(runjson)" == *'expected'*'no equals'* ]] \
    && ok "a malformed rigs.conf line is reported in json too" \
    || bad "malformed line json: $(runjson)"

export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
mkdir -p "$TMP/sub" && git -C "$TMP/sub" init -q && : > "$TMP/sub/f" \
    && git -C "$TMP/sub" add f && git -C "$TMP/sub" commit -qm s
mkrig withsub
git -C "$TMP/rigs/withsub" init -q
git -C "$TMP/rigs/withsub" -c protocol.file.allow=always submodule add -q "$TMP/sub" shell/parts >/dev/null 2>&1
git -C "$TMP/rigs/withsub" commit -qm r
git -C "$TMP/rigs/withsub" submodule deinit -q -f shell/parts
conf "rigs = $TMP/rigs"
[[ "$(run)" == *"shell/parts"*"not checked out"* ]] \
    && ok "an empty submodule is reported" || bad "empty submodule: $(run)"
[[ "$(runjson)" == *"submodule update --init"* ]] \
    && ok "the report says how to fix it" || bad "submodule fix json: $(runjson)"
cp "$TMP/sub/f" "$TMP/rigs/withsub/shell/parts/"
[[ "$(run)" != *"not checked out"* ]] \
    && ok "a submodule with its files but no 'init' is not reported" || bad "files present: $(run)"
rm -f "$TMP/rigs/withsub/shell/parts/f"
git -C "$TMP/rigs/withsub" -c protocol.file.allow=always submodule update -q --init >/dev/null 2>&1
[[ "$(run)" != *"not checked out"* ]] \
    && ok "a checked-out submodule is not reported" || bad "checked-out submodule: $(run)"
rm -rf "$TMP/rigs/withsub"

printf 'launcher = SHIFT + TAB\n' > "$XDG_CONFIG_HOME/rigger/contract.conf"
mkrig alpha no-actions
conf "rigs = $TMP/rigs"
[[ "$(run)" == *"no actions/"* ]] && ok "a rig with no actions/ warns in text" || bad "no actions text: $(run)"
[[ "$(runjson)" == *"no actions/"* ]] && ok "a rig with no actions/ warns in json" || bad "no actions json: $(runjson)"
mkdir -p "$XDG_CONFIG_HOME/hypr"
ln -sfn "$REPO/.config/hypr-shared/entry.lua" "$XDG_CONFIG_HOME/hypr/hyprland.lua"
[[ "$(status)" == 0 ]] && ok "a warning alone exits 0" || bad "warning changed the exit: $(status)"
rm -rf "$XDG_CONFIG_HOME/hypr"

mkrig beta
mkdir -p "$TMP/rigs/beta/matugen"
[[ "$(run)" == *"ships matugen"* ]] && ok "matugen without theme/apply warns in text" || bad "matugen text: $(run)"
[[ "$(runjson)" == *"ships matugen"* ]] && ok "matugen without theme/apply warns in json" || bad "matugen json: $(runjson)"

mkdir -p "$XDG_CONFIG_HOME/hypr"
: > "$XDG_CONFIG_HOME/hypr/hyprland.conf"
[[ "$(run)" == *"NOT rigger's"* ]] && ok "a foreign ~/.config/hypr is reported" || bad "foreign hypr: $(run)"
[[ "$(runjson)" == *'"hyprIsOurs":false'* ]] && ok "the json says hyprIsOurs is false" || bad "hyprIsOurs: $(runjson)"
[[ "$(status)" == 1 ]] && ok "a foreign ~/.config/hypr exits 1" || bad "foreign hypr exit: $(status)"

[[ "$(run)" == *"hyprland.conf"* ]] && ok "a stray file is listed in text" || bad "stray text: $(run)"
[[ "$(runjson)" == *'"stray"'*'hyprland.conf'* ]] && ok "a stray file is listed in json" || bad "stray json: $(runjson)"

printf '' > "$XDG_CONFIG_HOME/hypr/strayfile"$'\t'"tail"
[[ "$(run)" == *"strayfile"$'\t'"tail"* ]] \
    && ok "a stray filename with an embedded tab survives whole in text" \
    || bad "stray tab text: $(run)"
[[ "$(runjson)" == *'strayfile\ttail'* ]] \
    && ok "a stray filename with an embedded tab survives whole in json" \
    || bad "stray tab json: $(runjson)"

before="$(status)"
printf 'caelestia:\tsomething\nexploded\n' > "$XDG_STATE_HOME/rigger/last-error"
[[ "$(runjson)" == *'caelestia:\tsomething\nexploded'* ]] && ok "last-error reaches the json as it is" || bad "last-error: $(runjson)"
said="$(run)"
line="the last config load had an error: caelestia: something exploded"
grep -qxF "$line" <<< "$said" && ok "the text says the load had an error, on one line" || bad "last-error text: $said"
[[ "${said#*'~/.config/hypr:'}" == *$'\n'"$line"* ]] && ok "after the ~/.config/hypr line" || bad "order: $said"
[[ "$(status)" == "$before" ]] && ok "the exit status is what it was" || bad "status changed: $before -> $(status)"
rm "$XDG_STATE_HOME/rigger/last-error"
[[ "$(run)" != *"config load had an error"* ]] && ok "no error, no line" || bad "a line with no error: $(run)"
printf 'caelestia: something exploded\n' > "$XDG_STATE_HOME/rigger/last-error"

[[ "$(status)" == "$(statusj)" ]] && ok "text and json agree on the exit status" || bad "status disagreement: $(status) vs $(statusj)"

[[ ! -e "$REAL_HOME"/.config/rigger/rigs.conf.doctor-test ]] && ok "nothing was written outside the sandbox" || bad "the test wrote outside its sandbox"

exit $failed
