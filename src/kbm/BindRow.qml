import QtQuick
import Quickshell

// A reference row: the combo on the left, what it does on the right.
//
// The same language as the switcher's RigCard: surfaceContainer→secondaryContainer
// on hover, radius large→row, all through Behavior. Two windows of one project
// shouldn't look like two projects.
//
// It only expands where the rigs diverged. A match takes one line: expanding
// everything turns 113 combos into a wall of text, and the differences get lost in
// it — while they're the only reason anyone looks here.
Rectangle {
    id: row

    required property var bind      // { keys, per: {rig: bind}, mark }
    required property var rigNames  // column order
    property bool hovered: false
    signal picked()

    readonly property bool diverged: bind.mark === "≠"
    readonly property bool partial: bind.mark === "·"
    readonly property bool rebindable: bind.rebindable === true
    // The rule that moved this key in the target rig, or null. Re-exposed like
    // `rebindable` so the markup below reads one name instead of reaching through
    // `bind` every time.
    readonly property var remapped: bind.remapped || null
    property bool selected: false


    width: 300
    height: content.implicitHeight + 18
    radius: (hovered || selected) ? Tokens.radRow : Tokens.radLarge
    color: (hovered || selected) ? Tokens.c.secondaryContainer
                                 : Tokens.c.surfaceContainer
    border.width: (diverged || selected) ? 1.5 : 1
    border.color: (selected || diverged) ? Tokens.c.primary : Tokens.c.outlineVariant
    clip: true

    Behavior on color { ColorAnimation { duration: Tokens.durEffects; easing.type: Easing.BezierSpline; easing.bezierCurve: Tokens.effectsCurve } }
    Behavior on radius { NumberAnimation { duration: Tokens.durSpring; easing.type: Easing.BezierSpline; easing.bezierCurve: Tokens.springCurve } }
    Behavior on border.color { ColorAnimation { duration: Tokens.durEffects } }
    Behavior on height { NumberAnimation { duration: Tokens.durEffects; easing.type: Easing.BezierSpline; easing.bezierCurve: Tokens.effectsCurve } }

    Column {
        id: content
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.leftMargin: 14
        anchors.rightMargin: 14
        anchors.topMargin: 9
        spacing: 4

        // The row's header: the combo and — when the rigs agree — the action too.
        Item {
            width: parent.width
            height: 20

            Text {
                id: keysText
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: row.bind.keys
                color: (row.hovered || row.selected) ? Tokens.c.onSecondaryContainer
                                                     : Tokens.c.onSurface
                font.pixelSize: 15
                font.weight: Font.DemiBold
                Behavior on color { ColorAnimation { duration: Tokens.durEffects } }
            }

            // An agreed action goes on the same line: there's no point expanding
            // something identical.
            Text {
                anchors.left: keysText.right
                anchors.leftMargin: 14
                anchors.right: dot.left
                anchors.rightMargin: 10
                anchors.verticalCenter: parent.verticalCenter
                visible: !row.diverged
                elide: Text.ElideRight
                text: {
                    for (const name of row.rigNames) {
                        const b = row.bind.per[name];
                        if (b) return b.action ? b.action + " · " + b.dispatcher : b.dispatcher;
                    }
                    return "";
                }
                color: Tokens.c.onSurfaceVariant
                font.pixelSize: 13
            }

            // A status dot instead of an icon: the switcher marks the active rig
            // with the same one, and the eye already knows it means "look here".
            // The "this one can be rebound" marker. Without it you'd have to press
            // Enter blindly to find out that a row can't be edited.
            Text {
                anchors.right: dot.left
                anchors.rightMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                visible: row.selected && row.rebindable
                text: "click to rebind"
                color: Tokens.c.onSecondaryContainer
                font.pixelSize: 11
            }
            Text {
                anchors.right: dot.left
                anchors.rightMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                visible: row.selected && !row.rebindable
                text: "rig bind"
                color: Tokens.c.outline
                font.pixelSize: 11
            }

            Rectangle {
                id: dot
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: 8; height: 8; radius: 4
                visible: row.diverged || row.partial
                color: row.diverged ? Tokens.c.primary : Tokens.c.outline
                Behavior on color { ColorAnimation { duration: Tokens.durEffects } }
            }
        }

        // A key this rig moved, and where the rig actually writes it. Worth the
        // pixels because the table and the rig disagree otherwise: the combo in
        // the header is where the bind ENDED UP, not what the rig's own config
        // says, and the source is what an edit or an undo is keyed on.
        //
        // Only a move gets a line here. A removed key creates no bind and so no
        // row at all — those are listed above the table instead.
        Text {
            visible: !!row.remapped
            text: row.remapped ? "moved here from " + row.remapped.from : ""
            color: Tokens.c.primary
            font.pixelSize: 11
        }

        // The per-rig expansion — only for the ones that diverged.
        Repeater {
            model: row.diverged ? row.rigNames : []

            Item {
                required property var modelData
                readonly property var cell: row.bind.per[modelData]
                width: content.width
                height: 18

                Text {
                    id: rigName
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    width: 96
                    text: modelData
                    color: Tokens.c.onSurfaceVariant
                    font.pixelSize: 12
                }

                Text {
                    anchors.left: rigName.right
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    elide: Text.ElideRight
                    // A dash isn't "empty", it's "this rig doesn't have this combo".
                    text: cell ? (cell.action ? cell.action + " · " + cell.dispatcher
                                              : cell.dispatcher)
                               : "—"
                    color: cell ? Tokens.c.onSurface : Tokens.c.outline
                    font.pixelSize: 12
                }
            }
        }
    }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        // The cursor says the row is clickable before the click — otherwise you'd
        // only learn a rebind is possible by poking at it blindly.
        cursorShape: row.rebindable ? Qt.PointingHandCursor : Qt.ArrowCursor
        onEntered: row.hovered = true
        onExited: row.hovered = false
        onClicked: row.picked()
    }
}
