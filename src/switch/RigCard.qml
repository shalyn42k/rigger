import QtQuick
import Quickshell

Rectangle {
    id: row
    required property var rig
    property bool current: false
    signal hovered(point at)
    signal activated()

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

        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: 48; height: 36; radius: 9; clip: true
            color: Tokens.c.surfaceContainerLow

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

        Text {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - 48 - 12 - 40
            text: row.rig.name
            color: row.current ? Tokens.c.onSecondaryContainer : Tokens.c.onSurface
            font.pixelSize: 15; font.weight: Font.DemiBold
            Behavior on color { ColorAnimation { duration: Tokens.durEffects } }
        }
    }

    Rectangle {
        visible: row.rig.active && !row.rig.relogin
        width: 8; height: 8; radius: 4
        color: Tokens.c.primary
        anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
    }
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
