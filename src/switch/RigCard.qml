import QtQuick
import Quickshell

// A rig row in the picker list: the rig's logo + name + subtitle (engine·mode),
// with an active dot / relogin badge on the right. State morph on current
// (caelestia's signature): background surfaceContainer→secondaryContainer, border
// outlineVariant→primary, radius large→row, all through Behavior.
Rectangle {
    id: row
    required property var rig
    property bool current: false
    signal hovered(point at)   // the pointer's place in the window
    signal activated()

    // The logo comes from the rig itself (<rig>/logo.svg) — rigger scan builds the
    // path. No file → the first letter of the name.
    readonly property string logoPath: rig.logo ? "file://" + rig.logo : ""

    width: 300
    height: 58
    radius: current ? Tokens.radRow : Tokens.radLarge
    color: current ? Tokens.c.secondaryContainer : Tokens.c.surfaceContainer
    border.width: current ? 1.5 : 1
    border.color: current ? Tokens.c.primary : Tokens.c.outlineVariant
    clip: true

    Behavior on color { ColorAnimation { duration: Tokens.durEffects; easing.type: Easing.BezierSpline; easing.bezierCurve: Tokens.effectsCurve } }
    Behavior on radius { NumberAnimation { duration: Tokens.durSpring; easing.type: Easing.BezierSpline; easing.bezierCurve: Tokens.springCurve } }
    Behavior on border.color { ColorAnimation { duration: Tokens.durEffects } }

    Row {
        anchors.fill: parent
        anchors.leftMargin: 11
        anchors.rightMargin: 13
        spacing: 12

        // the rig's logo (or a letter placeholder if there's no file)
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: 48; height: 36; radius: 9; clip: true
            color: Tokens.c.surfaceContainerLow

            // The logo is drawn as it is: the assets are multi-colored, and tinting
            // them to a single tone (which used to happen here) killed caelestia's
            // artwork. A dark logo is fixed in its own SVG, not with an effect over
            // everyone's.
            Image {
                id: logo
                anchors.fill: parent
                anchors.margins: 6
                source: row.logoPath
                visible: status === Image.Ready
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                sourceSize.height: 64
            }
            Text {
                anchors.centerIn: parent
                visible: logo.status !== Image.Ready
                text: row.rig.name.charAt(0).toUpperCase()
                color: Tokens.c.onSurfaceVariant
                font.pixelSize: 20; font.bold: true
            }
        }

        // The name only. The "engine · hot-switch" line was removed: you pick a rig
        // by its name, and the engine is the same for everyone now.
        Text {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - 48 - 12 - 40
            text: row.rig.name
            color: row.current ? Tokens.c.onSecondaryContainer : Tokens.c.onSurface
            font.pixelSize: 15; font.weight: Font.DemiBold
            Behavior on color { ColorAnimation { duration: Tokens.durEffects } }
        }
    }

    // active dot / relogin badge (right edge)
    Rectangle {
        visible: row.rig.active && !row.rig.relogin
        width: 8; height: 8; radius: 4
        color: Tokens.c.primary
        anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
    }
    // A rig that needs a relogin is marked with an error-colored dot — no word.
    Rectangle {
        visible: row.rig.relogin
        width: 8; height: 8; radius: 4
        color: Tokens.c.errorContainer
        anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
    }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        onEntered: row.hovered(mapToItem(null, mouseX, mouseY))
        onPositionChanged: mouse => row.hovered(mapToItem(null, mouse.x, mouse.y))
        onClicked: row.activated()
    }
}
