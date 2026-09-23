import QtQuick

// One entry in the settings sidebar.
//
// The same language as BindRow and the switcher's RigCard:
// surfaceContainer→secondaryContainer on hover, radius large→row, all through
// Behavior. Two surfaces of one project should not look like two projects.
Rectangle {
    id: entry

    required property string label
    // Named here rather than left to be discovered. A keyboard-first surface
    // whose shortcuts are invisible is a mouse surface with extra steps.
    required property string shortcut
    required property bool current
    // A small filled circle: the only thing in this design that pulls attention
    // rather than waiting for it, because nobody opens a diagnostics pane until
    // they already suspect trouble — which is too late.
    property bool badge: false

    property bool hovered: false
    signal picked()

    height: 46
    radius: (hovered || current) ? Tokens.radRow : Tokens.radLarge
    color: (hovered || current) ? Tokens.c.secondaryContainer
                                : Tokens.c.surfaceContainer
    border.width: 1
    border.color: current ? Tokens.c.primary : Tokens.c.outlineVariant

    Behavior on color { ColorAnimation { duration: Tokens.durEffects; easing.type: Easing.BezierSpline; easing.bezierCurve: Tokens.effectsCurve } }
    Behavior on radius { NumberAnimation { duration: Tokens.durSpring; easing.type: Easing.BezierSpline; easing.bezierCurve: Tokens.springCurve } }
    Behavior on border.color { ColorAnimation { duration: Tokens.durEffects } }

    Text {
        id: name
        anchors.left: parent.left
        anchors.leftMargin: 14
        anchors.top: parent.top
        anchors.topMargin: 7
        text: entry.label
        color: entry.current ? Tokens.c.onSecondaryContainer : Tokens.c.onSurface
        font.pixelSize: 13
        font.weight: Font.DemiBold
    }

    Text {
        anchors.left: parent.left
        anchors.leftMargin: 14
        anchors.top: name.bottom
        text: entry.shortcut
        color: Tokens.c.onSurfaceVariant
        font.pixelSize: 11
    }

    Rectangle {
        anchors.right: parent.right
        anchors.rightMargin: 14
        anchors.verticalCenter: parent.verticalCenter
        width: 8
        height: 8
        radius: 4
        visible: entry.badge
        color: Tokens.c.onErrorContainer
    }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        onEntered: entry.hovered = true
        onExited: entry.hovered = false
        onClicked: entry.picked()
    }
}
