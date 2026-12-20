import QtQuick

// The transition: the desktop you are leaving, swept away to show the one you are
// going to.
//
// Two layers. Underneath, the target rig's wallpaper — the path comes from
// `rigger scan` by way of Rigs.qml, so nothing here knows where a rig lives.
// On top, the frozen photograph of the current desktop, clipped to the part the
// sweep has not reached yet.
//
// Snap and hold. The sweep does not follow the switch: as soon as the transition
// starts, it runs from 0 to 1 in ~600 ms and stops, whatever the stages say. The
// new wallpaper then holds full-screen — slowly zooming out and drifting, with a
// thin indicator at the bottom — until shell.qml fades the overlay, which happens
// only once the new shell has drawn the very same wallpaper. So the screen is
// never still, and the switch itself is never made to look faster or slower than
// it is. Without a wallpaper to sweep onto, or on a relogin, there is no sweep:
// the splash and scrim stay as they were. A failure sweeps the old desktop back.
Item {
    id: reveal

    required property string output
    required property string wallpaper
    property string style: "drift"        // the target rig's handwriting
    property int direction: 1             // +1/-1, which side the sweep comes from
    property color accent: Tokens.c.primary
    property bool relogin: false
    property bool failed: false

    // Whether this output actually got a photograph. Everything below is composed
    // around there being one; shell.qml reads it too, to keep the scrim at full
    // picker strength when there is nothing to sweep away.
    readonly property bool framePresent: frame.present

    // Whether the sweep may run at all: there is a wallpaper to sweep onto, it has
    // been decoded, and nothing has gone wrong. Not on a relogin: there the session
    // goes away by itself, and a sweep would claim a switch that did not happen.
    readonly property bool sweeping: reveal.visible && !reveal.relogin && !reveal.failed
        && reveal.wallpaper !== "" && wall.status === Image.Ready

    // How much of the old desktop has been swept away, 0..1.
    //
    // Not `readonly`, although nothing outside this file writes it: the Behavior
    // below is a value interceptor, and attaching one to a read-only property is
    // a hard load error ("Invalid property assignment: progress is a read-only
    // property") that takes this component — and with it the whole overlay — down
    // at creation time. qmllint does not see it.
    property real progress: reveal.sweeping ? 1 : 0

    // Disabled while hidden, so the reset to 0 after a transition is instant and
    // the next one always starts from the beginning.
    Behavior on progress {
        enabled: reveal.visible
        NumberAnimation { duration: 600; easing.type: Easing.OutCubic }
    }

    // The sweep has arrived and nothing has failed: the new wallpaper is the
    // picture. The scrim in shell.qml reads it and gets out of the way, so the last
    // frame is the wallpaper at its own brightness, the same as the real one.
    readonly property bool covered: reveal.sweeping && reveal.progress >= 1

    // 0 -> 1 over the hold: the zoom and drift. It stops at 1 and stays there if
    // the hold is longer, and starts over from 0 only for the next transition.
    property real drift: 0
    onCoveredChanged: if (!reveal.covered) reveal.drift = 0
    NumberAnimation {
        target: reveal
        property: "drift"
        from: 0
        to: 1
        duration: 6000
        easing.type: Easing.OutQuad
        running: reveal.covered && !reveal.settling
    }

    // Set when the overlay starts fading out. The zoom finishes within the fade,
    // so the wallpaper lands exactly where the shell draws the same image and a
    // short hold doesn't end with a small jump.
    property bool settling: false
    NumberAnimation {
        target: reveal
        property: "drift"
        to: 1
        duration: 300
        easing.type: Easing.OutCubic
        running: reveal.covered && reveal.settling
    }

    // ── under: where you are going ────────────────────────────────────────
    //
    // Drawn while there is a photograph on top of it to sweep away. Without a
    // frame — no grim on the system, or a capture that failed on this output —
    // it would otherwise be the target rig's wallpaper full-screen, opaque and
    // unclipped from progress 0. So with no frame the fallback stays: today's
    // translucent look, the real, live desktop through the scrim, and the
    // wallpaper fades in (400 ms) only once the sweep has finished and the hold
    // begins.
    Image {
        id: wall
        anchors.fill: parent
        opacity: reveal.framePresent || reveal.covered ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 400 } }
        source: reveal.wallpaper
        fillMode: Image.PreserveAspectCrop
        // Bounded on purpose: one of the rigs on this machine ships a 2880x1800
        // image, and decoding it at full size to draw it at 1920x1080 costs
        // memory for nothing.
        sourceSize.width: reveal.width
        sourceSize.height: reveal.height
        visible: reveal.wallpaper !== "" && opacity > 0
        // 1.06 -> 1.0 and a slide of a few dozen pixels. The zoom is about the
        // centre, so the edges stay covered: 3% of the width is more than the slide.
        transform: [
            Scale {
                origin.x: reveal.width / 2
                origin.y: reveal.height / 2
                xScale: 1.06 - 0.06 * reveal.drift
                yScale: 1.06 - 0.06 * reveal.drift
            },
            Translate { x: -32 * (1 - reveal.drift); y: -12 * (1 - reveal.drift) }
        ]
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

    // ── the hold's indicator ──────────────────────────────────────────────
    //
    // Thin and indeterminate: it says "still working" without claiming how far.
    // Only while the wallpaper holds; it fades in over 200 ms.
    Item {
        id: hold
        width: 160
        height: 3
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 56
        opacity: reveal.covered ? 0.6 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 200 } }

        Rectangle {
            anchors.fill: parent
            radius: 1.5
            color: Tokens.c.onSurface
            opacity: 0.25
        }
        Rectangle {
            id: segment
            width: 48
            height: parent.height
            radius: 1.5
            color: Tokens.c.primary
            SequentialAnimation on x {
                loops: Animation.Infinite
                running: reveal.covered
                NumberAnimation { from: 0; to: hold.width - segment.width; duration: 900; easing.type: Easing.InOutQuad }
                NumberAnimation { from: hold.width - segment.width; to: 0; duration: 900; easing.type: Easing.InOutQuad }
            }
        }
    }
}
