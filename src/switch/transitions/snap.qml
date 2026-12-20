import QtQuick

// snap: a quick sweep, then hold.
//
// Two layers. Underneath, the new rig's wallpaper. On top, the still of the
// desktop being left, clipped to the part the sweep has not reached yet.
//
// The sweep does not follow the switch: as soon as the new wallpaper is decoded it
// runs from 0 to 1 in ~600 ms and stops, whatever the stages say. The wallpaper
// then holds full-screen, slowly zooming out and drifting, with a thin indicator
// at the bottom, until shell.qml fades the overlay (which happens once the new
// shell has drawn the very same wallpaper). Without a wallpaper to sweep onto, or
// on a relogin, there is no sweep. A failure sweeps the old desktop back.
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
    readonly property bool covered: t.sweeping && t.progress >= 1
    // Not `readonly`: the Behavior below is a value interceptor, and attaching one
    // to a read-only property is a hard load error that qmllint does not see.
    property real progress: t.sweeping ? 1 : 0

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

    // Whether the sweep may run at all: there is a wallpaper, it has been decoded,
    // and nothing has gone wrong. Not on a relogin: the session goes away by itself
    // and a sweep would claim a switch that did not happen.
    readonly property bool sweeping: t.visible && !t.relogin && !t.failed
        && t.wallpaper !== "" && wall.status === Image.Ready

    // Disabled while hidden, so the reset to 0 after a transition is instant and the
    // next one always starts from the beginning.
    Behavior on progress {
        enabled: t.visible
        NumberAnimation { duration: 600; easing.type: Easing.OutCubic }
    }

    // 0 -> 1 over the hold: the zoom and drift. It stops at 1 and stays there if the
    // hold is longer, and starts over from 0 only for the next transition.
    property real drift: 0
    onCoveredChanged: if (!t.covered) t.drift = 0
    NumberAnimation {
        target: t
        property: "drift"
        from: 0
        to: 1
        duration: 6000
        easing.type: Easing.OutQuad
        running: t.covered && !t.settling
    }
    // The zoom finishes within the fade-out, so the wallpaper lands exactly where
    // the shell draws the same image and a short hold doesn't end with a jump.
    NumberAnimation {
        target: t
        property: "drift"
        to: 1
        duration: 300
        easing.type: Easing.OutCubic
        running: t.covered && t.settling
    }

    // ── under: where you are going ────────────────────────────────────────
    // Drawn while there is a still on top of it to sweep away. With no still it
    // fades in (400 ms) only once the sweep has finished and the hold begins.
    Image {
        id: wall
        anchors.fill: parent
        opacity: t.framePresent || t.covered ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 400 } }
        source: t.wallpaper
        fillMode: Image.PreserveAspectCrop
        // Bounded on purpose: decoding a 2880x1800 image at full size to draw it at
        // 1920x1080 costs memory for nothing.
        sourceSize.width: t.width
        sourceSize.height: t.height
        visible: t.wallpaper !== "" && opacity > 0
        // 1.06 -> 1.0 and a slide of a few dozen pixels. The zoom is about the
        // centre, so the edges stay covered: 3% of the width is more than the slide.
        transform: [
            Scale {
                origin.x: t.width / 2
                origin.y: t.height / 2
                xScale: 1.06 - 0.06 * t.drift
                yScale: 1.06 - 0.06 * t.drift
            },
            Translate { x: -32 * (1 - t.drift); y: -12 * (1 - t.drift) }
        ]
    }

    // ── over: where you are leaving ───────────────────────────────────────
    Item {
        id: leaving
        y: 0
        clip: true
        // The still stays put and the window onto it shrinks. Explicit geometry only.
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
        width: t.width * (1 - t.progress)
        height: t.height
        x: t.direction > 0 ? t.width * t.progress : 0
    }

    // ── the edge: the target rig's handwriting ────────────────────────────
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

    // ── the hold's indicator ──────────────────────────────────────────────
    // Thin and indeterminate: it says "still working" without claiming how far.
    Item {
        id: hold
        width: 160
        height: 3
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 56
        opacity: t.covered ? 0.6 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 200 } }

        Rectangle {
            anchors.fill: parent
            radius: 1.5
            color: t.inkColor
            opacity: 0.25
        }
        Rectangle {
            id: segment
            width: 48
            height: parent.height
            radius: 1.5
            color: t.markColor
            SequentialAnimation on x {
                loops: Animation.Infinite
                running: t.covered
                NumberAnimation { from: 0; to: hold.width - segment.width; duration: 900; easing.type: Easing.InOutQuad }
                NumberAnimation { from: hold.width - segment.width; to: 0; duration: 900; easing.type: Easing.InOutQuad }
            }
        }
    }
}
