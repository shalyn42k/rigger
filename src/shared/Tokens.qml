pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    id: root

    // The overlay is painted with the ACTIVE rig's palette, not one hard-coded
    // rig's. Palettes reads every rig's palette (each has its own file format);
    // this only picks the right one by the profiles/active symlink.
    //
    // This used to be caelestia's scheme.json, hard-coded — which made the switcher
    // look the same in every rig, even though the rigs themselves had long differed.
    readonly property var fallback: ({
        surface: "#0a0f0f",
        surfaceContainer: "#131b1a",
        surfaceContainerLow: "#0e1514",
        onSurface: "#dce8e6",
        onSurfaceVariant: "#a2adac",
        primary: "#9bd0cc",
        secondaryContainer: "#27403e",
        onSecondaryContainer: "#a9c5c2",
        outline: "#6d7876",
        outlineVariant: "#3f4a49",
        errorContainer: "#871f21",
        onErrorContainer: "#ff9993"
    })

    property string activeRig: ""
    property var c: activeRig ? Palettes.paletteFor(activeRig) : fallback

    readonly property var springCurve: [0.38, 1.21, 0.22, 1, 1, 1]
    readonly property var effectsCurve: [0.34, 0.8, 0.34, 1, 1, 1]
    readonly property var decelCurve: [0.05, 0.7, 0.1, 1, 1, 1]
    readonly property int durSpring: 500
    readonly property int durEffects: 200
    readonly property int durDecel: 400
    // The calm "drift" animation (the fallback assembly style) — deliberately
    // slower than the other two handwritings, it's the quietest of the three.
    readonly property int durDrift: 640
    // The selection travelling from one sidebar entry to the next. Between
    // durEffects and durDecel, and neither of those is it: 200 makes the move
    // read as a jump, 400 makes a three-entry sidebar feel slow.
    readonly property int durMove: 300
    // A press answering. Shorter than the move, because it has to finish while
    // the finger is still down.
    readonly property int durPress: 250
    readonly property int radMedium: 12
    readonly property int radLarge: 16
    readonly property int radRow: 22
    readonly property int radPanel: 28

    // The active rig is asked for with a command: the path to the rigs is known to
    // the registry, not to the markup.
    Process {
        command: [Quickshell.env("HOME") + "/.config/hypr-shared/bin/rig-active"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: root.activeRig = this.text.trim()
        }
    }
}
