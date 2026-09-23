#!/usr/bin/env bash
# Load each kbm component offscreen, for real, and say which ones loaded.
#
# tests/qml_lint.sh READS the markup; this RUNS it. The difference is the whole
# point, and it is not theoretical: qmllint called healthy a `Doctor.data` that
# resolved to the singleton's child objects instead of the parsed report, and on
# an earlier branch it called healthy a file that could not load at all.
#
# qml6 cannot load the Quickshell plugin, so the module is assembled here from
# COPIES with the Quickshell imports stripped and the three or four types the
# components touch stubbed. The originals are never edited.
#
# Scope is src/kbm. src/switch has its own types that would need their own
# stubs; extending this to cover it is worth doing and is not this script's job
# today — a check that half-works silently is worse than one with a stated edge.
#
# shell.qml is excluded on purpose: PanelWindow and the WlrLayershell attached
# properties come from the plugin, and stubbing an attached property is not
# worth what it would prove.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
MOD="$WORK/qs"
mkdir -p "$MOD"

QML="$(command -v qml6 || command -v qml || echo /usr/lib/qt6/bin/qml)"
if [[ ! -x "$QML" ]]; then
    echo "  skip  qml6 not found ($QML) — this is NOT a pass"
    exit 0
fi

cp "$REPO"/src/kbm/*.qml "$MOD/"
sed -i -E '/^import Quickshell(\.[A-Za-z]+)?$/d' "$MOD"/*.qml

cat > "$MOD/Quickshell.qml" <<'STUB'
pragma Singleton
import QtQuick
QtObject {
    function env(name) { return "/home/probe"; }
    function execDetached(cmd) {}
}
STUB

cat > "$MOD/Singleton.qml" <<'STUB'
import QtQuick
QtObject { default property list<QtObject> data }
STUB

cat > "$MOD/Process.qml" <<'STUB'
import QtQuick
QtObject {
    default property list<QtObject> data
    property var command: []
    property bool running: false
    property string workingDirectory: ""
    property QtObject stdout
    property QtObject stderr
    signal exited(int exitCode, int exitStatus)
    function startDetached() {}
}
STUB

cat > "$MOD/StdioCollector.qml" <<'STUB'
import QtQuick
QtObject {
    property string text: ""
    signal streamFinished()
}
STUB

# A component that reads a singleton can only be loaded against a known value of
# it. PROBE_SUBST replaces named files in the module with fixtures.
if [[ -n "${PROBE_SUBST:-}" ]]; then
    for f in $PROBE_SUBST; do
        cp "$f" "$MOD/$(basename "$f")"
    done
fi

{
    echo "module qs"
    for f in "$MOD"/*.qml; do
        n="$(basename "$f" .qml)"
        [[ "$n" == "shell" ]] && continue
        if grep -q "^pragma Singleton" "$f"; then
            echo "singleton $n 1.0 $n.qml"
        else
            echo "$n 1.0 $n.qml"
        fi
    done
} > "$MOD/qmldir"

# What each component needs before it can be instantiated at all. A required
# property nobody supplies is a hard load error — which is the point.
props_for() {
    case "$1" in
        BindRow)      echo 'bind: ({ keys: "SUPER + Q", per: ({}), mark: "=" }); rigNames: ["alpha"]' ;;
        KeyPicker)    echo 'action: "close"; taken: ({})' ;;
        SidebarEntry) echo 'label: "health"; shortcut: "ctrl+3"; icon: "H"; current: true; badge: true; progress: 1.0' ;;
        RigsPane)     echo 'rigs: [
            ({ name: "alpha", path: "/home/probe/rigs/alpha", hypr: "/home/probe/rigs/alpha/hypr",
               explicit: false, links: ["gtk-3.0", "kitty"], exclude: [] }),
            ({ name: "Work", path: "/home/probe/dots", hypr: "/home/probe/dots/.config/hypr",
               explicit: true, links: ["fish"], exclude: ["shell", "gtk-4.0"] }),
            ({ name: "bare", path: "/home/probe/rigs/bare", hypr: "/home/probe/rigs/bare/hypr",
               explicit: true, links: [], exclude: [] })
        ]' ;;
        *)            echo '' ;;
    esac
}

components=("$@")
if [[ ${#components[@]} -eq 0 ]]; then
    components=()
    for f in "$MOD"/*.qml; do
        n="$(basename "$f" .qml)"
        case "$n" in
            shell|Quickshell|Singleton|Process|StdioCollector) continue ;;
        esac
        components+=("$n")
    done
fi

failed=0
for name in "${components[@]}"; do
    probe="$WORK/probe_$name.qml"
    if [[ "$name" == "Icons" ]]; then
        # Loading Icons proves nothing: the failure it exists to prevent is
        # picking a family name that Qt cannot resolve, which loads perfectly
        # and paints boxes. Qt.fontFamilies() lists fontconfig's bracketed
        # subset names ("Iosevka Nerd Font [UKWN]") and Qt resolves none of
        # them — measured 2026-09-23, the glyph came out with exactly the
        # advance it had under a family name invented on the spot.
        #
        # So: render the glyph under the chosen family and under a family that
        # certainly does not exist. Same advance means the chosen one fell back.
        cat > "$probe" <<'EOF'
import QtQuick
import qs
Item {
    width: 800; height: 600
    Text { id: chosen; text: Icons.binds; font.family: Icons.family;     font.pixelSize: 15 }
    Text { id: bogus;  text: Icons.binds; font.family: "NoSuchFamilyXZ"; font.pixelSize: 15 }
    Component.onCompleted: {
        if (!Icons.available) {
            console.log("no icon font on this machine — nothing to resolve");
        } else if (chosen.implicitWidth === bogus.implicitWidth) {
            console.log("FONT UNRESOLVED:", Icons.family,
                        "renders exactly as a nonexistent family does");
        } else {
            console.log("icon font resolves:", Icons.family);
        }
    }
}
EOF
    elif grep -q "^pragma Singleton" "$MOD/$name.qml"; then
        # A singleton is not instantiated — naming it is what loads it.
        cat > "$probe" <<EOF
import QtQuick
import qs
Item {
    width: 800; height: 600
    Component.onCompleted: console.log("touched", $name)
}
EOF
    else
        cat > "$probe" <<EOF
import QtQuick
import qs
Item {
    width: 800; height: 600
    $name { anchors.fill: parent; $(props_for "$name") }
}
EOF
    fi

    out="$(QT_FORCE_STDERR_LOGGING=1 QT_QPA_PLATFORM=offscreen \
        timeout 5 "$QML" -I "$WORK" "$probe" 2>&1)"
    rc=$?

    # A binding that throws does not stop the engine: it prints and the
    # component keeps running, so exit 124 alone would call a broken delegate
    # healthy.
    noise="$(grep -E "TypeError|ReferenceError|is not defined|Unable to assign|Cannot read property|FONT UNRESOLVED" <<< "$out")"

    if [[ $rc -eq 124 && -z "$noise" ]]; then
        echo "  loads   $name"
    elif [[ $rc -eq 124 ]]; then
        echo "  NOISY   $name (loaded, but complained)"
        printf '          %s\n' "$noise" | head -20
        failed=1
    else
        echo "  FAILS   $name (exit $rc)"
        printf '          %s\n' "$out" | head -20
        failed=1
    fi
done

exit $failed
