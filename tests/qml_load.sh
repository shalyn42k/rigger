#!/usr/bin/env bash
# Load the switcher's QML for real, not just lint it.
#
# qmllint passed a Reveal.qml with no `import QtQuick` and the switcher stopped
# loading: "Failed to load configuration" on the next keypress. A linter reads a
# file; only the engine knows whether it loads. So this runs quickshell's own
# loader, offscreen, in a sandbox, and fails on anything that is not a clean load.
#
# Four runs, each on a copy of src/switch (symlinks followed, as quickshell sees it)
# in a temporary directory:
#   1. The real shell.qml. There is no compositor here, so a clean run ends with
#      "No PanelWindow backend loaded" when it gets to the first window. Getting
#      that far means every file the shell uses compiled. Any other error fails.
#   2. A harness in place of shell.qml: it makes one Reveal per file in
#      src/switch/transitions/ and checks that the transition it asked for is the
#      one that loaded (not the `sweep` fallback), with no errors or warnings about
#      missing types, unresolved names or bad assignments.
#
#   3. A second harness, with XDG_CONFIG_HOME away from ~/.config: the switcher's
#      commands have to be run from there.
#
#   4. Where a rig's colours and layout come from: a harness asks Palettes and
#      RigIdentity about made-up rigs (tests/palette/), with the colour
#      quantizer and, a second time, without it.
#
# A missing quickshell prints a "skip" line and exits 0. That is NOT a pass.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
QS="$(command -v qs || command -v quickshell || true)"

if [[ -z "$QS" ]]; then
    echo "  skip  quickshell (qs) not found — this is NOT a pass"
    exit 0
fi

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" XDG_RUNTIME_DIR="$tmp/run" XDG_STATE_HOME="$tmp/home/.state" XDG_CONFIG_HOME="$tmp/home/.config"
mkdir -p "$HOME" "$XDG_RUNTIME_DIR" "$XDG_STATE_HOME" "$XDG_CONFIG_HOME"
chmod 700 "$XDG_RUNTIME_DIR"
export QT_QPA_PLATFORM=offscreen
unset WAYLAND_DISPLAY HYPRLAND_INSTANCE_SIGNATURE

failed=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; shift; printf '       %s\n' "$@"; failed=1; }

strip() { sed 's/\x1b\[[0-9;]*m//g'; }

# What counts as a problem in the loader's output: every ERROR line, and the
# warnings that mean something in the QML did not resolve or did not apply. The
# Qt version warning and the missing still of the old desktop are normal here.
problems() {
    strip | grep -E 'ERROR|is not a type|unavailable|not defined|Unable to assign|Cannot assign|Invalid property|read-only|Failed to load|Cannot anchor|is not installed|File not found|has no property|Binding loop|TypeError|ReferenceError' || true
}

mapfile -t top < <(cd "$REPO/src/switch" && ls ./*.qml | sed 's|^\./||; s|\.qml$||' | grep -vx shell)
mapfile -t trans < <(cd "$REPO/src/switch/transitions" 2>/dev/null && ls ./*.qml 2>/dev/null | sed 's|^\./||; s|\.qml$||')

if (( ${#trans[@]} == 0 )); then
    bad "src/switch/transitions has no transition files"
    exit 1
fi

# 0. Every top-level file is used by another one, so run 1 really loads it.
# Quantizer.qml is loaded by name, so that a quickshell without ColorQuantizer
# loses only it; run 4 loads it.
for n in "${top[@]}"; do
    if [[ "$n" == Quantizer ]] && grep -q '"Quantizer\.qml"' "$REPO/src/switch/Palettes.qml"; then continue; fi
    if ! grep -lE "(^|[^A-Za-z0-9_.\"])${n}[[:space:]]*(\{|\.)" "$REPO"/src/switch/*.qml | grep -qv "/$n.qml$"; then
        bad "src/switch/$n.qml is not used by any other file, so nothing here loads it"
    fi
done

# 1. The real shell.qml.
cp -rL "$REPO/src/switch" "$tmp/shell"
out="$(timeout 30 "$QS" -p "$tmp/shell" 2>&1)"
rc=$?
rest="$(printf '%s\n' "$out" | problems | grep -vE 'No PanelWindow backend loaded|Failed to load configuration')"
if [[ -n "$rest" ]]; then
    bad "src/switch/shell.qml (and what it uses)" "$rest"
elif ! printf '%s\n' "$out" | grep -q 'No PanelWindow backend loaded'; then
    bad "src/switch/shell.qml did not get as far as its first window (exit $rc)" "$(printf '%s\n' "$out" | strip | tail -5)"
else
    ok "src/switch/shell.qml and ${#top[@]} files it uses: compiled"
fi

# 1b. The same, started the way `rigger menu <rig>` starts it. Nothing here can
# watch select() run (no compositor, no rigs), so this proves the file still
# loads with the variable set, and the grep that it is read at all.
out="$(RIGGER_SWITCH_TO=alpha timeout 30 "$QS" -p "$tmp/shell" 2>&1)"
rest="$(printf '%s\n' "$out" | problems | grep -vE 'No PanelWindow backend loaded|Failed to load configuration')"
if [[ -n "$rest" ]]; then
    bad "src/switch/shell.qml with RIGGER_SWITCH_TO set" "$rest"
elif ! printf '%s\n' "$out" | grep -q 'No PanelWindow backend loaded'; then
    bad "src/switch/shell.qml with RIGGER_SWITCH_TO set did not get as far as its first window" "$(printf '%s\n' "$out" | strip | tail -5)"
elif ! grep -q 'Quickshell.env("RIGGER_SWITCH_TO")' "$REPO/src/switch/shell.qml"; then
    bad "src/switch/shell.qml does not read RIGGER_SWITCH_TO"
else
    ok "src/switch/shell.qml loads with RIGGER_SWITCH_TO set"
fi

# 2. Every transition, through Reveal's own Loader.
cp -rL "$REPO/src/switch" "$tmp/harness"
{
    echo 'import Quickshell'
    echo 'import QtQuick'
    echo 'ShellRoot {'
    for n in "${trans[@]}"; do
        id="r_${n//-/_}"
        echo "    Reveal { id: $id; visible: true; width: 200; height: 120; output: \"t\"; wallpaper: \"\""
        echo "        stageState: ({a: \"ok\", b: \"pending\"}); stageOrder: [\"a\", \"b\"]; name: \"$n\" }"
    done
    echo '    Timer { interval: 700; running: true; onTriggered: {'
    for n in "${trans[@]}"; do
        id="r_${n//-/_}"
        echo "        console.log(\"HARNESS $n loaded=\" + $id.loaded + \" progress=\" + $id.progress);"
    done
    echo '        Qt.quit(); } }'
    echo '}'
} > "$tmp/harness/shell.qml"
out="$(timeout 30 "$QS" -p "$tmp/harness" 2>&1)"
rc=$?
probs="$(printf '%s\n' "$out" | problems)"
for n in "${trans[@]}"; do
    line="$(printf '%s\n' "$out" | strip | grep -E "HARNESS $n loaded=" || true)"
    if [[ "$line" == *"loaded=true"* ]]; then
        ok "src/switch/transitions/$n.qml: loads"
    else
        bad "src/switch/transitions/$n.qml did not load (exit $rc)" "${line:-no answer from the harness}"
    fi
done
if [[ -n "$probs" ]]; then
    bad "the loader reported problems" "$probs"
fi

# 3. With XDG_CONFIG_HOME somewhere else, rigger's commands are run from there.
# The two files that ask for something without a window: Rigs and Tokens.
away="$tmp/elsewhere"
mkdir -p "$away/hypr-shared/bin"
for c in rig-active rigger; do
    printf '#!/bin/sh\ntouch "%s/ran-%s-$1"\nprintf "alpha\\n"\n' "$tmp" "$c" > "$away/hypr-shared/bin/$c"
    chmod +x "$away/hypr-shared/bin/$c"
done
cp -rL "$REPO/src/switch" "$tmp/xdg"
cat > "$tmp/xdg/shell.qml" <<'QML'
import Quickshell
import QtQuick
ShellRoot {
    property var a: Rigs.list
    property var b: Tokens.c
    Timer { interval: 1500; running: true; onTriggered: Qt.quit() }
}
QML
out="$(XDG_CONFIG_HOME="$away" timeout 30 "$QS" -p "$tmp/xdg" 2>&1)"
ran="$(cd "$tmp" && echo ran-*)"
if [[ "$ran" == "ran-rig-active- ran-rigger-scan" && -z "$(printf '%s\n' "$out" | problems)" ]]; then
    ok "rigger's commands are run from XDG_CONFIG_HOME"
else
    bad "XDG_CONFIG_HOME: what ran: $ran" "$(printf '%s\n' "$out" | strip | tail -5)"
fi

# 4. A rig's colours. The fake scan below is the only thing Palettes is told.
if ! command -v python3 >/dev/null; then
    echo "  skip  python3 not found, the palette fixtures were not made — this is NOT a pass"
    exit $failed
fi
pal="$tmp/pal"
mkdir -p "$pal/config/hypr-shared/bin" "$pal/files"
python3 -I "$REPO/tests/palette/fixtures.py" "$pal/files" > "$pal/scan"
printf '#!/bin/sh\ncat "%s/scan"\n' "$pal" > "$pal/config/hypr-shared/bin/rigger"
printf '#!/bin/sh\necho json-full\n' > "$pal/config/hypr-shared/bin/rig-active"
chmod +x "$pal/config/hypr-shared/bin/"*

palettes() {   # <label> <switcher copy> <with the quantizer: 1|0>
    local out lines
    out="$(XDG_CONFIG_HOME="$pal/config" XDG_STATE_HOME="$pal/state-$3" PAL_QUANT="$3" PAL_KEPT="${4:-}" timeout 30 "$QS" -p "$2" 2>&1)"
    lines="$(printf '%s\n' "$out" | strip | grep -o 'PAL .*')"
    if ! grep -q '^PAL done' <<< "$lines"; then
        bad "$1: the harness did not finish" "$(printf '%s\n' "$out" | strip | tail -8)"
    elif grep -q '^PAL FAIL' <<< "$lines"; then
        bad "$1" "$(grep '^PAL FAIL' <<< "$lines" | head -40)"
    elif [[ -n "$(printf '%s\n' "$out" | strip | grep -v 'colorquantizer: Failed to load image.*words\.png' | problems)" ]]; then
        bad "$1: the loader reported problems" "$(printf '%s\n' "$out" | problems | head)"
    else
        ok "$1 ($(grep -c '^PAL ok' <<< "$lines") checks)"
    fi
}

cp -rL "$REPO/src/switch" "$tmp/palettes"
cp "$REPO/tests/palette/harness.qml" "$tmp/palettes/shell.qml"
mkdir -p "$pal/state-1/rigger" "$pal/state-0/rigger"
palettes "a rig's palette and layout" "$tmp/palettes" 1
kept="$pal/state-1/rigger/accents.json"
if [[ -s "$kept" ]]; then
    python3 -I - "$kept" "$pal/scan" <<'PY'
import json, sys
kept = json.load(open(sys.argv[1]))
kept["grey"]["accent"] = "red; }"
json.dump(kept, open(sys.argv[1], "w"))
scan = open(sys.argv[2]).read()
open(sys.argv[2], "w").write("".join(
    l.replace("1:2:3", "1:2:4") if l.startswith("red\t") else l for l in scan.splitlines(True)))
PY
    palettes "the accents remembered from the run before" "$tmp/palettes" 1 kept
else
    bad "the accents were not remembered"
fi
echo '["not", "ours"' > "$kept"
palettes "a broken file of remembered accents" "$tmp/palettes" 1

cp -rL "$tmp/palettes" "$tmp/noquant"
if sed -i 's/^ColorQuantizer {/NoSuchQuantizer {/' "$tmp/noquant/Quantizer.qml" 2>/dev/null \
        && grep -q '^NoSuchQuantizer {' "$tmp/noquant/Quantizer.qml"; then
    palettes "without ColorQuantizer: the fallback, and everything still loads" "$tmp/noquant" 0
else
    bad "without ColorQuantizer: there is no Quantizer.qml to take it from"
fi

exit $failed
