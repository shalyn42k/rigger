import QtQuick
import Quickshell

// The transition: the desktop you are leaving, swept away to show the one you are
// going to.
//
// Two layers. Underneath, the target rig's wallpaper — the path comes from
// `rigger scan` by way of Rigs.qml, so nothing here knows where a rig lives.
// On top, the frozen photograph of the current desktop, clipped to the part the
// reveal has not reached yet.
//
// The boundary moves ONE STEP PER STAGE THAT REPORTED. There is no timer in here
// at all: if the switch stalls, the boundary stalls, and that is the honest thing
// for it to do. A progress bar that keeps moving while nothing happens is a lie
// the old chip animation was careful not to tell either.
Item {
    id: reveal

    required property string output
    required property string wallpaper
    required property var stageState
    required property var stageOrder
    property string style: "drift"        // the target rig's handwriting
    property int direction: 1             // +1/-1, which side the sweep comes from
    property color accent: Tokens.c.primary
    property bool relogin: false
    property bool failed: false

    // How much of the old desktop has been swept away, 0..1.
    //
    // A relogin gets exactly one step and stops: a cross-engine transition is cut
    // off at the first symlink, so there will be almost no stages, and a boundary
    // that swept the screen would claim a switch that did not happen.
    readonly property int landed: reveal.stageOrder.filter(k => reveal.stageState[k] !== "pending").length
    readonly property int total: reveal.stageOrder.length || 1
    readonly property real progress: reveal.relogin
        ? 1 / reveal.total
        : reveal.landed / reveal.total

    Behavior on progress {
        NumberAnimation {
            duration: Tokens.durDecel
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Tokens.decelCurve
        }
    }

    // ── under: where you are going ────────────────────────────────────────
    Image {
        anchors.fill: parent
        source: reveal.wallpaper
        fillMode: Image.PreserveAspectCrop
        // Bounded on purpose: one of the rigs on this machine ships a 2880x1800
        // image, and decoding it at full size to draw it at 1920x1080 costs
        // memory for nothing.
        sourceSize.width: reveal.width
        sourceSize.height: reveal.height
        visible: reveal.wallpaper !== ""
    }

    // ── over: where you are leaving ───────────────────────────────────────
    Item {
        id: leaving
        anchors.fill: parent
        clip: true

        Frame {
            id: frame
            output: reveal.output
            // The photograph must not move with the clip: it stays put and the
            // window onto it shrinks, so the desktop underneath looks still
            // rather than dragged off the screen.
            width: reveal.width
            height: reveal.height
            x: reveal.direction > 0 ? -leaving.x : 0
        }

        // The clip window. direction decides which edge it retreats to, so A -> B
        // sweeps the opposite way from B -> A and a pair of rigs stays distinct.
        width: reveal.width * (1 - reveal.progress)
        height: reveal.height
        x: reveal.direction > 0 ? reveal.width * reveal.progress : 0
    }

    // ── the edge ──────────────────────────────────────────────────────────
    //
    // The target rig's handwriting, re-pointed from the old chip layout onto the
    // boundary: a hard edge for `grid`, a soft gradient for `drift`. `serpentine`
    // gets the soft edge too for now — a wave needs a shader, and the spec's point
    // is that the three rigs feel different, which direction plus edge already
    // delivers.
    Rectangle {
        visible: reveal.progress > 0 && reveal.progress < 1
        width: reveal.style === "grid" ? 2 : 64
        height: reveal.height
        x: reveal.direction > 0
            ? reveal.width * reveal.progress - width
            : reveal.width * (1 - reveal.progress)
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: "transparent" }
            GradientStop { position: 1.0; color: reveal.failed ? Tokens.c.onErrorContainer : reveal.accent }
        }
        opacity: reveal.style === "grid" ? 0.9 : 0.35
    }
}
