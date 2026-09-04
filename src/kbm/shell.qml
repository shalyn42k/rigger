import Quickshell
import Quickshell.Wayland
import QtQuick
import QtQuick.Controls
import "../shared"

// kbm — справочник биндов по всем ригам.
//
// Отдельная поверхность, а не экран внутри свитчера: у свитчера модель
// «нажал, держишь, отпустил», здесь нужен фокус клавиатуры и поиск. Склейка
// двух окон в одном файле раздула бы shell.qml свитчера, который и так 21 КБ.
//
// Спека: docs/design/2026-09-04-cross-rig-binds-reference-design.md
ShellRoot {
    id: root

    property string query: ""
    property bool onlyDivergent: false

    function matches(row) {
        if (root.onlyDivergent && row.mark !== "≠" && row.mark !== "≈")
            return false;
        if (root.query === "")
            return true;

        const q = root.query.toLowerCase();
        if (row.keys.toLowerCase().includes(q))
            return true;
        // Ищем и по тексту действия: «что делает эта комба» спрашивают чаще,
        // чем «какая комба у этого действия».
        for (const name of Object.keys(row.per)) {
            const b = row.per[name];
            if ((b.dispatcher || "").toLowerCase().includes(q))
                return true;
            if ((b.action || "").toLowerCase().includes(q))
                return true;
        }
        return false;
    }

    PanelWindow {
        id: win
        visible: true
        color: "transparent"

        anchors { top: true; bottom: true; left: true; right: true }
        // Залипающее окно с фокусом: без него ввод уходит в окно под нами, и
        // поиск не работает.
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

        Rectangle {
            anchors.fill: parent
            color: Qt.rgba(0, 0, 0, 0.45)
            MouseArea { anchors.fill: parent; onClicked: Qt.quit() }
        }

        Rectangle {
            id: panel
            anchors.centerIn: parent
            width: Math.min(parent.width - 80, 1100)
            height: Math.min(parent.height - 80, 760)
            radius: Tokens.radPanel
            color: Tokens.c.surface
            border.color: Tokens.c.outline
            border.width: 1

            Column {
                anchors.fill: parent
                anchors.margins: 20
                spacing: 14

                // ── шапка ────────────────────────────────────────────────
                Row {
                    width: parent.width
                    spacing: 12

                    Text {
                        text: "бинды ригов"
                        color: Tokens.c.onSurface
                        font.pixelSize: 20
                        font.bold: true
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Text {
                        text: Binds.divergent + " расхождений"
                        color: Binds.divergent > 0 ? Tokens.c.primary : Tokens.c.onSurfaceVariant
                        font.pixelSize: 14
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Rectangle {
                        width: 190
                        height: 30
                        radius: Tokens.radRow
                        anchors.verticalCenter: parent.verticalCenter
                        color: root.onlyDivergent ? Tokens.c.secondaryContainer
                                                  : Tokens.c.surfaceContainer
                        Text {
                            anchors.centerIn: parent
                            text: root.onlyDivergent ? "только расхождения" : "все комбы"
                            color: Tokens.c.onSurface
                            font.pixelSize: 12
                        }
                        MouseArea {
                            anchors.fill: parent
                            onClicked: root.onlyDivergent = !root.onlyDivergent
                        }
                    }
                }

                // ── поиск ────────────────────────────────────────────────
                Rectangle {
                    width: parent.width
                    height: 36
                    radius: Tokens.radRow
                    color: Tokens.c.surfaceContainer

                    TextInput {
                        id: search
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        verticalAlignment: Text.AlignVCenter
                        color: Tokens.c.onSurface
                        font.pixelSize: 14
                        focus: true
                        onTextChanged: root.query = text

                        Keys.onEscapePressed: Qt.quit()
                        Keys.onPressed: event => {
                            // Фильтр под рукой: тянуться мышью к переключателю
                            // посреди набора — то же самое, что не иметь его.
                            if (event.key === Qt.Key_Tab) {
                                root.onlyDivergent = !root.onlyDivergent;
                                event.accepted = true;
                            }
                        }
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        anchors.leftMargin: 12
                        text: "поиск по комбе или действию · Tab — фильтр · Esc — закрыть"
                        color: Tokens.c.onSurfaceVariant
                        font.pixelSize: 13
                        visible: search.text === ""
                    }
                }

                // ── заголовок колонок ────────────────────────────────────
                Row {
                    width: parent.width
                    spacing: 10
                    Text {
                        text: "комба"; width: 200
                        color: Tokens.c.onSurfaceVariant; font.pixelSize: 12
                    }
                    Repeater {
                        model: Binds.rigs
                        Text {
                            required property var modelData
                            text: modelData.name
                            width: (panel.width - 300) / Math.max(1, Binds.rigs.length)
                            color: Tokens.c.onSurfaceVariant
                            font.pixelSize: 12
                        }
                    }
                }

                // ── таблица ──────────────────────────────────────────────
                ListView {
                    width: parent.width
                    height: parent.height - 130
                    clip: true
                    model: Binds.rows.filter(root.matches)

                    delegate: Rectangle {
                        id: rowItem
                        // Имя своё, а не modelData: внутри есть вложенный
                        // Repeater по ригам, и два modelData перекрыли бы друг
                        // друга — ячейка не знала бы, из какой строки она.
                        required property var modelData
                        readonly property var row: modelData
                        width: ListView.view.width
                        height: 30
                        color: modelData.mark === "≠" ? Tokens.c.surfaceContainerLow
                                                      : "transparent"

                        Row {
                            anchors.fill: parent
                            anchors.leftMargin: 4
                            spacing: 10

                            Text {
                                text: rowItem.row.mark
                                width: 16
                                color: rowItem.row.mark === "≠" ? Tokens.c.primary
                                                              : Tokens.c.onSurfaceVariant
                                font.pixelSize: 13
                                anchors.verticalCenter: parent.verticalCenter
                            }

                            Text {
                                text: rowItem.row.keys
                                width: 184
                                elide: Text.ElideRight
                                color: Tokens.c.onSurface
                                font.pixelSize: 13
                                anchors.verticalCenter: parent.verticalCenter
                            }

                            Repeater {
                                model: Binds.rigs
                                Text {
                                    required property var modelData
                                    readonly property var cell: rowItem.row.per[modelData.name]
                                    // Прочерк — не «пусто», а «у этого рига
                                    // такой комбы нет». Разница видна глазом.
                                    text: cell ? (cell.action ? cell.action + " · " + cell.dispatcher
                                                              : cell.dispatcher)
                                               : "—"
                                    width: (panel.width - 300) / Math.max(1, Binds.rigs.length)
                                    elide: Text.ElideRight
                                    color: cell ? Tokens.c.onSurface : Tokens.c.outline
                                    font.pixelSize: 12
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
