pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    id: root

    // The overlay is painted with the ACTIVE rig's palette. Palettes finds every
    // rig's palette; this only picks the right one by the active rig, which
    // rig-active reads from rigger's state file.
    property string activeRig: ""
    property var c: held ? held : Palettes.paletteFor(activeRig)
    property var held: null

    // From here on the window keeps the colours it has.
    function hold() {
        if (!root.held)
            root.held = root.c;
    }

    readonly property var springCurve: [0.38, 1.21, 0.22, 1, 1, 1]
    readonly property var effectsCurve: [0.34, 0.8, 0.34, 1, 1, 1]
    readonly property var decelCurve: [0.05, 0.7, 0.1, 1, 1, 1]
    readonly property int durSpring: 500
    readonly property int durEffects: 200
    readonly property int durDecel: 400
    // The calm "drift" animation (the fallback assembly style) — deliberately
    // slower than the other two handwritings, it's the quietest of the three.
    readonly property int durDrift: 640
    readonly property int radMedium: 12
    readonly property int radLarge: 16
    readonly property int radRow: 22
    readonly property int radPanel: 28

    // The active rig is asked for with a command: the path to the rigs is known to
    // the registry, not to the markup.
    Process {
        command: [Rigs.bin + "rig-active"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: root.activeRig = this.text.trim()
        }
    }
}
