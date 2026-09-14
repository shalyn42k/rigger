import QtQuick
import Quickshell

// Picking a combo on a drawn keyboard.
//
// This replaces capturing a key press. Capturing looked simpler but required
// keyboard focus to be exactly where it was listened for at the right moment —
// and it silently did nothing when it wasn't. Here there's nothing to press:
// modifiers are toggled, the key is chosen with a click.
//
// It also shows what's taken: a combo already given to another action is marked,
// and the "combo taken" refusal arrives before the click rather than after.
Item {
    id: picker

    required property string action    // the action being rebound
    required property var taken        // normalized combo -> reference row
    // A combo that isn't "taken" no matter what row holds it: set when the row
    // being moved is a rig's own bind rather than an action, so there's no
    // action name to exempt by. Empty leaves the contract path unchanged.
    property string exempt: ""
    signal chosen(string combo)
    signal cancelled()

    property bool useSuper: true
    property bool useCtrl: false
    property bool useAlt: false
    property bool useShift: false

    // The modifier order is the same as in lib/combo.lua: SUPER, CTRL, ALT,
    // SHIFT. If it drifted, the same combo would land in two different rows.
    function comboWith(key) {
        const parts = [];
        if (picker.useSuper) parts.push("SUPER");
        if (picker.useCtrl)  parts.push("CTRL");
        if (picker.useAlt)   parts.push("ALT");
        if (picker.useShift) parts.push("SHIFT");
        parts.push(key);
        return parts.join(" + ");
    }

    function occupantOf(key) {
        const combo = picker.comboWith(key);
        // The combo being moved isn't taken by itself either — same reasoning
        // as the action exemption below, just keyed on the combo because a
        // rig's own bind has no action name to compare.
        if (picker.exempt !== "" && combo === picker.exempt) return "";
        const row = picker.taken[combo];
        if (!row) return "";
        // Our own action doesn't count as taken: rebinding an action onto its
        // current combo isn't a conflict, it's a no-op.
        if (row.action === picker.action) return "";
        for (const name of Object.keys(row.per)) {
            const b = row.per[name];
            if (b) return b.action ? b.action : b.dispatcher;
        }
        return "taken";
    }

    // An ANSI layout. The key names are the ones rigbinds-dump prints, otherwise
    // the chosen combo wouldn't match the row in the reference.
    readonly property var rows: [
        ["F1","F2","F3","F4","F5","F6","F7","F8","F9","F10","F11","F12"],
        ["grave","1","2","3","4","5","6","7","8","9","0","minus","equal"],
        ["Q","W","E","R","T","Y","U","I","O","P","bracketleft","bracketright"],
        ["A","S","D","F","G","H","J","K","L","semicolon","apostrophe"],
        ["Z","X","C","V","B","N","M","comma","period","slash"],
        ["TAB","RETURN","space"]
    ]

    // What to show on a key: long names don't fit in a square.
    function label(key) {
        if (key === "grave") return "`";
        if (key === "minus") return "-";
        if (key === "equal") return "=";
        if (key === "bracketleft") return "[";
        if (key === "bracketright") return "]";
        if (key === "semicolon") return ";";
        if (key === "apostrophe") return "'";
        if (key === "comma") return ",";
        if (key === "period") return ".";
        if (key === "slash") return "/";
        if (key === "space") return "space";
        return key;
    }

    Column {
        anchors.fill: parent
        spacing: 12

        // ── what we're changing ──────────────────────────────────────────
        Item {
            width: parent.width
            height: 24

            Text {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: picker.action + "  →  " + picker.comboWith("…")
                color: Tokens.c.onSurface
                font.pixelSize: 15
                font.weight: Font.DemiBold
            }

            Text {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: "esc"
                color: Tokens.c.outline
                font.pixelSize: 12
                MouseArea { anchors.fill: parent; onClicked: picker.cancelled() }
            }
        }

        // ── modifiers ────────────────────────────────────────────────────
        Row {
            spacing: 8

            Repeater {
                model: ["SUPER", "CTRL", "ALT", "SHIFT"]

                Rectangle {
                    required property var modelData
                    readonly property bool on: modelData === "SUPER" ? picker.useSuper
                                             : modelData === "CTRL"  ? picker.useCtrl
                                             : modelData === "ALT"   ? picker.useAlt
                                                                     : picker.useShift
                    width: 78
                    height: 32
                    radius: Tokens.radRow
                    color: on ? Tokens.c.secondaryContainer : Tokens.c.surfaceContainer
                    border.width: 1
                    border.color: on ? Tokens.c.primary : Tokens.c.outlineVariant

                    Behavior on color { ColorAnimation { duration: Tokens.durEffects } }
                    Behavior on border.color { ColorAnimation { duration: Tokens.durEffects } }

                    Text {
                        anchors.centerIn: parent
                        text: modelData
                        color: on ? Tokens.c.onSecondaryContainer : Tokens.c.onSurfaceVariant
                        font.pixelSize: 12
                        font.weight: Font.DemiBold
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (modelData === "SUPER")      picker.useSuper = !picker.useSuper;
                            else if (modelData === "CTRL")  picker.useCtrl  = !picker.useCtrl;
                            else if (modelData === "ALT")   picker.useAlt   = !picker.useAlt;
                            else                            picker.useShift = !picker.useShift;
                        }
                    }
                }
            }
        }

        // ── keyboard ─────────────────────────────────────────────────────
        Column {
            spacing: 6

            Repeater {
                model: picker.rows

                Row {
                    required property var modelData
                    spacing: 6

                    Repeater {
                        model: parent.modelData

                        Rectangle {
                            required property var modelData
                            readonly property string occupant: picker.occupantOf(modelData)
                            readonly property bool busy: occupant !== ""

                            width: modelData === "space" ? 150
                                 : modelData.length > 2  ? 74 : 44
                            height: 40
                            radius: Tokens.radMedium
                            // A taken key isn't forbidden, it's marked: the contract
                            // loads last and will win — but the other action
                            // disappears with it, and that's worth knowing in advance.
                            color: busy ? Tokens.c.surfaceContainerLow : Tokens.c.surfaceContainer
                            border.width: 1
                            border.color: busy ? Tokens.c.outline : Tokens.c.outlineVariant

                            Behavior on color { ColorAnimation { duration: Tokens.durEffects } }
                            Behavior on border.color { ColorAnimation { duration: Tokens.durEffects } }

                            Column {
                                anchors.centerIn: parent
                                spacing: 1

                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: picker.label(modelData)
                                    color: busy ? Tokens.c.outline : Tokens.c.onSurface
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                }

                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    visible: busy
                                    text: occupant
                                    color: Tokens.c.outline
                                    font.pixelSize: 8
                                    elide: Text.ElideRight
                                    width: 40
                                    horizontalAlignment: Text.AlignHCenter
                                }
                            }

                            MouseArea {
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onEntered: parent.border.color = Tokens.c.primary
                                onExited: parent.border.color = parent.busy ? Tokens.c.outline
                                                                            : Tokens.c.outlineVariant
                                onClicked: picker.chosen(picker.comboWith(modelData))
                            }
                        }
                    }
                }
            }
        }
    }
}
