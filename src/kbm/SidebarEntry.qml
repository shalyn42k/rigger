import QtQuick

// One entry in the settings sidebar.
//
// It does NOT paint what "current" looks like. A single highlight behind the
// column does that, so it can travel between entries instead of one fill
// appearing while another disappears — see shell.qml. What is left here is what
// belongs to the entry itself: its contents, its hover, its press, and where it
// is in the opening animation.
//
// Spec: docs/design/2026-09-23-settings-visual-language-design.md
Rectangle {
    id: entry

    required property string label
    // Named here rather than left to be discovered. A keyboard-first surface
    // whose shortcuts are invisible is a mouse surface with extra steps.
    required property string shortcut
    // A glyph, drawn only when Icons found a font that can. Passed in rather
    // than looked up here so the entry stays loadable on its own.
    required property string icon
    required property bool current
    // Where this entry is in the opening animation, 0 to 1. The window owns the
    // stagger; the entry only reports what it was given.
    required property real progress
    // A small filled circle: the only thing in this design that pulls attention
    // rather than waiting for it, because nobody opens a diagnostics pane until
    // they already suspect trouble — which is too late.
    property bool badge: false

    signal picked()

    height: 44
    radius: Tokens.radRow

    // Transparent at rest, in both states. The highlight is behind it, and a
    // fill here would sit on top of the thing that is supposed to show through.
    // Hover is the one exception, and only where the highlight is not.
    color: (area.containsMouse && !entry.current)
        ? Qt.alpha(Tokens.c.surfaceContainer, 0.5)
        : "transparent"
    Behavior on color { ColorAnimation { duration: Tokens.durEffects } }

    scale: area.pressed ? 0.98 : 1.0
    Behavior on scale {
        NumberAnimation { duration: Tokens.durPress; easing.type: Easing.OutQuint }
    }

    opacity: entry.progress
    transform: Translate { x: -24 * (1.0 - entry.progress) }

    Text {
        id: glyph
        visible: Icons.available
        anchors.left: parent.left
        anchors.leftMargin: 14
        anchors.verticalCenter: parent.verticalCenter
        text: entry.icon
        font.family: Icons.family
        font.pixelSize: 15
        color: entry.current ? Tokens.c.onSecondaryContainer : Tokens.c.onSurfaceVariant
        Behavior on color { ColorAnimation { duration: Tokens.durEffects } }
    }

    // The text starts after the glyph when there is one, and at the margin when
    // there is not. No gap is left behind for an icon that was never drawn.
    Text {
        id: name
        anchors.left: parent.left
        anchors.leftMargin: Icons.available ? 40 : 14
        anchors.top: parent.top
        anchors.topMargin: 6
        text: entry.label
        color: entry.current ? Tokens.c.onSecondaryContainer : Tokens.c.onSurface
        font.pixelSize: 13
        font.weight: Font.DemiBold
        Behavior on color { ColorAnimation { duration: Tokens.durEffects } }
    }

    Text {
        anchors.left: name.left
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
        id: area
        anchors.fill: parent
        hoverEnabled: true
        onClicked: entry.picked()
    }
}
