import QtQuick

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

    // Whether this output actually got a photograph. Everything below is composed
    // around there being one; shell.qml reads it too, to keep the scrim at full
    // picker strength when there is nothing to sweep away.
    readonly property bool framePresent: frame.present

    readonly property int total: reveal.stageOrder.length || 1

    // The first stage (in order) that reported "fail", or -1 if none has. A
    // failure stops the boundary where it stands: nothing that arrives after
    // it — however it arrives — is allowed to push the sweep further, or a
    // failure on the last stage would look identical to a clean finish.
    readonly property int firstFail: reveal.stageOrder.findIndex(k => reveal.stageState[k] === "fail")
    readonly property int reported: reveal.stageOrder.filter(k => reveal.stageState[k] !== "pending").length

    // How much of the old desktop has been swept away, 0..1.
    //
    // A relogin gets exactly one step and stops: a cross-engine transition is cut
    // off at the first symlink, so there will be almost no stages, and a boundary
    // that swept the screen would claim a switch that did not happen. With no
    // stages at all to take that one step out of, it takes none — dividing into
    // a full sweep would be exactly the lie this guard exists to prevent.
    readonly property int landed: reveal.firstFail === -1
        ? reveal.reported
        : Math.min(reveal.reported, reveal.firstFail + 1)
    // Not `readonly`, although nothing outside this file writes it: the Behavior
    // below is a value interceptor, and attaching one to a read-only property is
    // a hard load error ("Invalid property assignment: progress is a read-only
    // property") that takes this component — and with it the whole overlay — down
    // at creation time. qmllint does not see it.
    property real progress: reveal.relogin
        ? (reveal.stageOrder.length > 0 ? 1 / reveal.total : 0)
        : reveal.landed / reveal.total

    Behavior on progress {
        NumberAnimation {
            duration: Tokens.durDecel
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Tokens.decelCurve
        }
    }

    // ── under: where you are going ────────────────────────────────────────
    //
    // Only drawn when there is a photograph on top of it to sweep away. Without a
    // frame — no grim on the system, or a capture that failed on this output —
    // this would otherwise be the target rig's wallpaper full-screen, opaque and
    // unclipped from progress 0, which says the new rig has arrived before any of
    // it has. The spec's fallback is today's translucent look: the real, live
    // desktop through the scrim, not a wallpaper standing in for a screenshot
    // nobody took.
    Image {
        anchors.fill: parent
        source: reveal.wallpaper
        fillMode: Image.PreserveAspectCrop
        // Bounded on purpose: one of the rigs on this machine ships a 2880x1800
        // image, and decoding it at full size to draw it at 1920x1080 costs
        // memory for nothing.
        sourceSize.width: reveal.width
        sourceSize.height: reveal.height
        visible: reveal.wallpaper !== "" && reveal.framePresent
    }

    // ── over: where you are leaving ───────────────────────────────────────
    Item {
        id: leaving
        // Geometry is fully explicit below (x, y, width, height) rather than an
        // anchors.fill mixed with overrides — the previous version left `y` as
        // the only anchor-driven dimension, which read as unintentional.
        y: 0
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
    //
    // Stays visible at progress === 1 while failed: a failure on the very last
    // stage still has to mark the seam, even though the sweep already reached
    // the end — the old chip layout kept a fail-coloured border regardless of
    // overall completion, and this is that guarantee's replacement.
    Rectangle {
        id: edge
        visible: reveal.progress > 0 && (reveal.progress < 1 || reveal.failed)
        width: reveal.style === "grid" ? 2 : 64
        height: reveal.height
        x: reveal.direction > 0
            ? reveal.width * reveal.progress - width
            : reveal.width * (1 - reveal.progress)
        readonly property color tint: reveal.failed ? Tokens.c.onErrorContainer : reveal.accent
        gradient: Gradient {
            orientation: Gradient.Horizontal
            // The solid end must land ON the seam, not off it — and which end
            // that is flips with direction exactly like the clip window above.
            // Without the flip, a B -> A switch bleeds the colour into the
            // already-revealed wallpaper instead of marking the boundary.
            GradientStop { position: 0.0; color: reveal.direction > 0 ? "transparent" : edge.tint }
            GradientStop { position: 1.0; color: reveal.direction > 0 ? edge.tint : "transparent" }
        }
        opacity: reveal.style === "grid" ? 0.9 : 0.35
    }
}
