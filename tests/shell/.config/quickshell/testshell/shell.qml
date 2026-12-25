// A shell that misbehaves on request: a wallpaper and a bar on every monitor,
// with the knobs listed below. tests/nested.sh switches to it.
//
//   T_WALL_MS     the wallpaper comes after this long
//   T_BAR_MS      the bar's window comes after this long
//   T_CONTENT_MS  the bar's window is there at once, empty; what is in it comes later
//   T_DIE_MS      the shell exits after this long
//   T_NO_WALL=1   no wallpaper
//   T_LOW_WALL=1  the wallpaper is on the Bottom layer, as end-4 has it
//   T_WIDGETS=1   a clear window on the Bottom layer over the whole monitor, at once
//   T_NO_BAR=1    no bar
//   T_COLOR       the colour of this copy
//   T_NS          the layer namespace of this copy
//   T_LOG         where to write "<ms since epoch> wall|bar|content <monitor>"
//
// 0 or unset means off.
pragma ComponentBehavior: Bound

import Quickshell
import Quickshell.Wayland
import QtQuick

ShellRoot {
    id: root

    function knob(name: string): int {
        return parseInt(Quickshell.env(name) || "0", 10) || 0;
    }

    readonly property string ns: Quickshell.env("T_NS") || "testshell"
    readonly property color tint: Quickshell.env("T_COLOR") || "#35507a"
    readonly property string logFile: Quickshell.env("T_LOG") || ""

    property bool wallDue: knob("T_WALL_MS") === 0
    property bool barDue: knob("T_BAR_MS") === 0
    property bool contentDue: knob("T_CONTENT_MS") === 0

    function note(kind: string, monitor: string) {
        if (root.logFile !== "")
            Quickshell.execDetached(["sh", "-c", 'echo "$1 $2 $3" >> "$4"', "sh",
                                     String(Date.now()), kind, monitor, root.logFile]);
    }

    // Writes its line after the first frame swapped with it in the window: an
    // object that exists is not yet something a person can see.
    component Shown: Item {
        id: probe
        required property string kind
        required property string monitor
        property bool done: false
        Connections {
            target: probe.Window.window
            enabled: !probe.done
            function onFrameSwapped() {
                probe.done = true;
                root.note(probe.kind, probe.monitor);
            }
        }
    }

    Timer { interval: root.knob("T_WALL_MS"); running: interval > 0; onTriggered: root.wallDue = true }
    Timer { interval: root.knob("T_BAR_MS"); running: interval > 0; onTriggered: root.barDue = true }
    Timer { interval: root.knob("T_CONTENT_MS"); running: interval > 0; onTriggered: root.contentDue = true }
    Timer { interval: root.knob("T_DIE_MS"); running: interval > 0; onTriggered: Qt.quit() }

    Variants {
        model: root.wallDue && !root.knob("T_NO_WALL") ? Quickshell.screens : []

        PanelWindow {
            id: wall
            required property var modelData
            screen: wall.modelData
            WlrLayershell.layer: root.knob("T_LOW_WALL") ? WlrLayer.Bottom : WlrLayer.Background
            WlrLayershell.namespace: root.ns + "-wall"
            exclusionMode: ExclusionMode.Ignore
            anchors { top: true; bottom: true; left: true; right: true }
            color: root.tint

            Shown { kind: "wall"; monitor: wall.modelData.name }
        }
    }

    Variants {
        model: root.knob("T_WIDGETS") ? Quickshell.screens : []

        PanelWindow {
            id: widgets
            required property var modelData
            screen: widgets.modelData
            WlrLayershell.layer: WlrLayer.Bottom
            WlrLayershell.namespace: root.ns + "-widgets"
            exclusionMode: ExclusionMode.Ignore
            anchors { top: true; bottom: true; left: true; right: true }
            color: "transparent"
        }
    }

    Variants {
        model: root.barDue && !root.knob("T_NO_BAR") ? Quickshell.screens : []

        PanelWindow {
            id: bar
            required property var modelData
            screen: bar.modelData
            WlrLayershell.namespace: root.ns + "-bar"
            anchors { top: true; left: true; right: true }
            implicitHeight: 32
            color: "transparent"

            Shown { kind: "bar"; monitor: bar.modelData.name }

            Loader {
                anchors.fill: parent
                active: root.contentDue
                sourceComponent: Rectangle {
                    color: Qt.lighter(root.tint, 1.8)
                    Text {
                        anchors.centerIn: parent
                        text: root.ns + " on " + bar.modelData.name
                        color: "black"
                    }
                    Shown { kind: "content"; monitor: bar.modelData.name }
                }
            }
        }
    }
}
