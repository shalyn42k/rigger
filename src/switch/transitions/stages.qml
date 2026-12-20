import QtQuick

// stages: the boundary moves one step per stage that reported. There is no clock
// in here at all: if the switch stalls, the boundary stalls. This is the look the
// switcher had before the wallpaper hand-over.
//
// Two layers. Underneath, the new rig's wallpaper, drawn only while there is a
// still on top of it (without one it would claim the new rig has arrived before
// any of it has). On top, the still of the desktop being left, clipped to the part
// the boundary has not reached yet. Nothing holds at the end: the overlay fades
// when shell.qml says the new shell is up, so this look never reports `covered`.
Item {
    id: t

    // The interface every transition has.
    property string frameSource: ""
    property string wallpaper: ""
    property int landed: 0
    property int total: 1
    property bool failed: false
    property bool finished: false
    property real startedAt: 0
    property real expectedMs: 0
    readonly property bool covered: false
    // Not `readonly`: the Behavior below is a value interceptor, and attaching one
    // to a read-only property is a hard load error that qmllint does not see.
    property real progress: t.relogin ? (t.hasStages ? 1 / t.total : 0) : t.landed / t.total

    // Handed down by Reveal.qml.
    property string style: "drift"
    property int direction: 1
    property color accent: "#ffffff"
    property bool relogin: false
    property bool settling: false
    property bool hasStages: true
    property color failColor: "#ff6666"
    property color inkColor: "#ffffff"
    property color markColor: "#ffffff"
    property int stepMs: 400
    property var stepCurve: [0.05, 0.7, 0.1, 1, 1, 1]

    readonly property bool framePresent: frameImg.status === Image.Ready

    // A relogin gets exactly one step and stops: that switch is cut off at the first
    // symlink, and a boundary that swept the screen would claim a switch that did
    // not happen. With no stages to take that step out of, it takes none.
    Behavior on progress {
        NumberAnimation {
            duration: t.stepMs
            easing.type: Easing.BezierSpline
            easing.bezierCurve: t.stepCurve
        }
    }

    // ── under: where you are going ────────────────────────────────────────
    Image {
        anchors.fill: parent
        source: t.wallpaper
        fillMode: Image.PreserveAspectCrop
        // Bounded on purpose: decoding a 2880x1800 image at full size to draw it at
        // 1920x1080 costs memory for nothing.
        sourceSize.width: t.width
        sourceSize.height: t.height
        visible: t.wallpaper !== "" && t.framePresent
    }

    // ── over: where you are leaving ───────────────────────────────────────
    Item {
        id: leaving
        y: 0
        clip: true
        // The still stays put and the window onto it shrinks, so the old desktop
        // looks still rather than dragged off the screen. Explicit geometry only.
        Image {
            id: frameImg
            source: t.frameSource
            width: t.width
            height: t.height
            x: t.direction > 0 ? -leaving.x : 0
            fillMode: Image.PreserveAspectCrop
            cache: false
            asynchronous: false
            visible: status === Image.Ready
        }
        // direction decides which edge the window retreats to.
        width: t.width * (1 - t.progress)
        height: t.height
        x: t.direction > 0 ? t.width * t.progress : 0
    }

    // ── the edge: the target rig's handwriting ────────────────────────────
    // Stays visible at the end while failed, so a failure on the last stage still
    // marks the seam.
    Rectangle {
        id: edge
        visible: t.progress > 0 && (t.progress < 1 || t.failed)
        width: t.style === "grid" ? 2 : 64
        height: t.height
        x: t.direction > 0 ? t.width * t.progress - width : t.width * (1 - t.progress)
        readonly property color tint: t.failed ? t.failColor : t.accent
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: t.direction > 0 ? "transparent" : edge.tint }
            GradientStop { position: 1.0; color: t.direction > 0 ? edge.tint : "transparent" }
        }
        opacity: t.style === "grid" ? 0.9 : 0.35
    }
}
