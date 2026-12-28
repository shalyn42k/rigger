pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    id: root

    property string activeRig: ""
    property var c: held ? held : Palettes.paletteFor(activeRig)
    property var held: null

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
    readonly property int radLarge: 16
    readonly property int radRow: 22
    readonly property int radPanel: 28

    Process {
        command: [Rigs.bin + "rig-active"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: root.activeRig = this.text.trim()
        }
    }
}
