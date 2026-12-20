import QtQuick

// sweep (the default): the boundary follows the switch, but it is paced, not
// parked between stages.
//
// Two layers. Underneath, the new rig's wallpaper. On top, the still of the
// desktop being left, clipped to the part the boundary has not reached yet.
//
// Progress is the larger of two things: the share of stages that have reported,
// and a curve of elapsed time, 0.97 * (1 - exp(-t / tau)), with tau a third of the
// time a switch to this rig usually takes (expectedMs; 3 s when nobody knows).
// The curve is fast at first and slows down, so the boundary moves visibly the
// whole time and arrives about when the new shell is drawn. It stops at 97%: only
// the switch finishing takes it the rest of the way (300 ms), and then the new
// wallpaper holds until shell.qml fades the overlay. A failure freezes it where
// it stands; the result panel shows over the scrim.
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
    readonly property bool covered: t.sweeping && t.progress >= 0.999
    readonly property real progress: t.raw + (1 - t.raw) * t.finish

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
    readonly property bool wallReady: t.wallpaper !== "" && wall.status === Image.Ready
    // The switch is over and nothing went wrong: take the boundary to the end.
    readonly property bool arriving: t.finished && !t.failed && !t.relogin
    readonly property bool sweeping: t.arriving && t.wallReady

    // Where the boundary is before the end, 0..0.97.
    property real raw: 0
    property real clock: 0
    readonly property real tau: (t.expectedMs > 0 ? t.expectedMs : 3000) / 3
    readonly property real t0: t.startedAt > 0 ? t.startedAt : t.bornAt
    property real bornAt: Date.now()

    // A relogin gets one step and stops: that switch is cut off at the first
    // symlink and the session goes away by itself, so a sweep would claim a switch
    // that did not happen.
    function pace() {
        if (t.relogin)
            return t.hasStages ? 1 / t.total : 0;
        const byStages = t.landed / t.total;
        const byTime = 0.97 * (1 - Math.exp(-t.clock / t.tau));
        return Math.min(0.97, Math.max(byStages, byTime));
    }

    // 30 ms is enough for a boundary that eases; nothing here loops busily.
    Timer {
        interval: 30
        repeat: true
        triggeredOnStart: true
        running: t.visible && !t.failed && !t.finished
        onTriggered: {
            t.clock = Date.now() - t.t0;
            t.raw = Math.max(t.raw, t.pace());
        }
    }

    // 0 -> 1 over 300 ms once the switch has arrived. Disabled while hidden, so
    // the reset afterwards is instant.
    property real finish: t.arriving ? 1 : 0
    Behavior on finish {
        enabled: t.visible
        NumberAnimation { duration: 300; easing.type: Easing.OutCubic }
    }

    // ── under: where you are going ────────────────────────────────────────
    //
    // Drawn while there is a still on top of it to sweep away. With no still
    // (no grim, or a failed capture) it would be the new wallpaper full-screen
    // from the first frame, so the translucent look stays instead, the live desktop
    // through the scrim, and the wallpaper fades in only once the boundary is done.
    Image {
        id: wall
        anchors.fill: parent
        opacity: t.framePresent || t.covered ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 400 } }
        source: t.wallpaper
        fillMode: Image.PreserveAspectCrop
        // Bounded on purpose: a rig can ship a 2880x1800 image, and decoding it at
        // full size to draw it at 1920x1080 costs memory for nothing.
        sourceSize.width: t.width
        sourceSize.height: t.height
        visible: t.wallpaper !== "" && opacity > 0
    }

    // ── over: where you are leaving ───────────────────────────────────────
    Item {
        id: leaving
        y: 0
        clip: true
        // The still stays put and the window onto it shrinks, so the old desktop
        // looks still rather than dragged off the screen. Explicit geometry only:
        // an anchors.fill here would win over it silently.
        Image {
            id: frameImg
            source: t.frameSource
            width: t.width
            height: t.height
            x: t.direction > 0 ? -leaving.x : 0
            fillMode: Image.PreserveAspectCrop
            cache: false          // it changes every time the menu opens
            asynchronous: false   // it is already on disk and we want it in the first frame
            visible: status === Image.Ready
        }
        // direction decides which edge the window retreats to, so A -> B sweeps the
        // opposite way from B -> A.
        width: t.width * (1 - t.progress)
        height: t.height
        x: t.direction > 0 ? t.width * t.progress : 0
    }

    // ── the edge: the target rig's handwriting ────────────────────────────
    // A hard line for `grid`, a soft gradient for the others. Stays visible at
    // the end while failed, so a failure on the last stage still marks the seam.
    Rectangle {
        id: edge
        visible: t.progress > 0 && (t.progress < 1 || t.failed)
        width: t.style === "grid" ? 2 : 64
        height: t.height
        x: t.direction > 0 ? t.width * t.progress - width : t.width * (1 - t.progress)
        readonly property color tint: t.failed ? t.failColor : t.accent
        gradient: Gradient {
            orientation: Gradient.Horizontal
            // The solid end lands ON the seam; which end that is flips with direction.
            GradientStop { position: 0.0; color: t.direction > 0 ? "transparent" : edge.tint }
            GradientStop { position: 1.0; color: t.direction > 0 ? edge.tint : "transparent" }
        }
        opacity: t.style === "grid" ? 0.9 : 0.35
    }
}
