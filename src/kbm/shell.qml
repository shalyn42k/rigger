import Quickshell
import Quickshell.Wayland
import QtQuick

// kbm — the keybinds reference across all rigs.
//
// A separate surface rather than a screen inside the switcher: the switcher's
// model is "press, hold, release", while this one needs keyboard focus and
// search. Gluing two windows into one file would bloat the switcher's shell.qml,
// which is already 21 KB.
//
// The design language is taken from the switcher wholesale — tokens, curves,
// durations. Two windows of one project shouldn't look like two projects.
//
// This file is the WINDOW: the layer, the backdrop, the panel and the lines that
// report an edit. What the window shows lives in its own pane — see BindsPane.
//
// Spec: docs/design/2026-09-04-cross-rig-binds-reference-design.md
ShellRoot {
    id: root

    PanelWindow {
        id: win
        visible: true
        color: "transparent"

        anchors { top: true; bottom: true; left: true; right: true }
        // A sticky window with focus: without it typing goes to the window below
        // and search doesn't work.
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

        // A click outside the panel closes it — but WITHOUT dimming the screen.
        //
        // A gray fill over everything read as "something foreign showed up": the
        // reference window covered the desktop instead of lying on top of it. A
        // transparent area gives the same mouse behavior without that.
        MouseArea {
            anchors.fill: parent
            onClicked: Qt.quit()
        }

        Rectangle {
            id: panel
            anchors.centerIn: parent
            width: Math.min(parent.width - 120, 860)
            height: Math.min(parent.height - 120, 720)
            radius: Tokens.radPanel
            color: Tokens.c.surface
            border.color: Tokens.c.outlineVariant
            border.width: 1

            // The panel swallows clicks: without this, a click on its empty space
            // fell through to the backdrop and closed the window.
            MouseArea {
                anchors.fill: parent
                onClicked: binds.focusSearch()
            }

            // The panel fades in where it is, without sliding down from above:
            // vertical movement was exactly what read as "something showed up".
            opacity: 0
            Component.onCompleted: opacity = 1
            Behavior on opacity {
                NumberAnimation {
                    duration: Tokens.durEffects
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Tokens.effectsCurve
                }
            }

            BindsPane {
                id: binds
                anchors.fill: parent
                anchors.margins: 22
            }

            // The result of an edit goes at the bottom of the panel rather than into
            // a notification: a refusal ("combo taken") is about what's on screen,
            // and that's where it should be read.
            Text {
                id: statusLine
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: 10
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
                visible: Rebind.status !== ""
                text: Rebind.status
                color: Rebind.busy ? Tokens.c.onSurfaceVariant : Tokens.c.primary
                font.pixelSize: 12
            }

            // A warning from a write that SUCCEEDED — "the contract already holds
            // this combo". `kbm` says it on the success path deliberately: a bind
            // stacks rather than replaces, so both fire and which one you notice is
            // luck. Its own line above the status, because the status becomes
            // "done" a moment later and used to take this with it.
            Text {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: statusLine.top
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                visible: Rebind.warning !== ""
                text: Rebind.warning
                color: Tokens.c.onErrorContainer
                font.pixelSize: 11
            }
        }
    }
}
