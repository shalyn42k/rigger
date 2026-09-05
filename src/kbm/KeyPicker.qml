import QtQuick
import Quickshell

// Выбор комбы по нарисованной клавиатуре.
//
// Заменяет захват нажатия. Захват выглядел проще, но требовал, чтобы фокус
// клавиатуры в нужный момент был ровно там, где его слушают, — и молча не
// срабатывал, когда это было не так. Здесь нажимать нечего: модификаторы
// переключаются, клавиша выбирается кликом.
//
// Заодно видно занятое: комба, уже отданная другому действию, помечена, и
// отказ «combo taken» приходит до клика, а не после.
Item {
    id: picker

    required property string action    // какое действие перебиндиваем
    required property var taken        // нормализованная комба -> строка справочника
    signal chosen(string combo)
    signal cancelled()

    property bool useSuper: true
    property bool useCtrl: false
    property bool useAlt: false
    property bool useShift: false

    // Порядок модификаторов тот же, что у lib/combo.lua: SUPER, CTRL, ALT,
    // SHIFT. Разойдись он — одна и та же комба легла бы в две разные строки.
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
        const row = picker.taken[picker.comboWith(key)];
        if (!row) return "";
        // Своё же действие занятым не считаем: перебиндить действие на его
        // текущую комбу — не конфликт, а бездействие.
        if (row.action === picker.action) return "";
        for (const name of Object.keys(row.per)) {
            const b = row.per[name];
            if (b) return b.action ? b.action : b.dispatcher;
        }
        return "занято";
    }

    // Раскладка ANSI. Имена клавиш — те же, что печатает rigbinds-dump,
    // иначе выбранная комба не совпала бы со строкой в справочнике.
    readonly property var rows: [
        ["F1","F2","F3","F4","F5","F6","F7","F8","F9","F10","F11","F12"],
        ["grave","1","2","3","4","5","6","7","8","9","0","minus","equal"],
        ["Q","W","E","R","T","Y","U","I","O","P","bracketleft","bracketright"],
        ["A","S","D","F","G","H","J","K","L","semicolon","apostrophe"],
        ["Z","X","C","V","B","N","M","comma","period","slash"],
        ["TAB","RETURN","space"]
    ]

    // Что показать на клавише: длинные имена не влезают в квадрат.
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

        // ── что меняем ───────────────────────────────────────────────────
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

        // ── модификаторы ─────────────────────────────────────────────────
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

        // ── клавиатура ───────────────────────────────────────────────────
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
                            // Занятая клавиша не запрещена, а помечена: контракт
                            // грузится последним и выиграет — но чужое действие
                            // при этом исчезнет, и знать об этом надо заранее.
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
