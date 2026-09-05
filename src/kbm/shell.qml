import Quickshell
import Quickshell.Wayland
import QtQuick

// kbm — справочник биндов по всем ригам.
//
// Отдельная поверхность, а не экран внутри свитчера: у свитчера модель «нажал,
// держишь, отпустил», здесь нужен фокус клавиатуры и поиск. Склейка двух окон в
// одном файле раздула бы shell.qml свитчера, который и так 21 КБ.
//
// Язык оформления берётся у свитчера целиком — токены, кривые, длительности.
// Два окна одного проекта не должны выглядеть как два проекта.
//
// Спека: docs/design/2026-09-04-cross-rig-binds-reference-design.md
ShellRoot {
    id: root

    property string query: ""
    property bool onlyDivergent: false
    property int selected: 0
    // Пусто — список; иначе перебиндиваем это действие клавиатурой.
    property string picking: ""

    // Занятые комбы для картинки клавиатуры: нормализованная комба -> строка.
    readonly property var takenByCombo: {
        const out = ({});
        for (const r of Binds.rows) out[r.keys] = r;
        return out;
    }

    readonly property var rigNames: {
        const out = [];
        for (const rig of Binds.rigs) out.push(rig.name);
        return out;
    }

    function matches(bind) {
        if (root.onlyDivergent && bind.mark !== "≠")
            return false;
        if (root.query === "")
            return true;

        const q = root.query.toLowerCase();
        if (bind.keys.toLowerCase().includes(q))
            return true;
        // Ищем и по тексту действия: «что делает эта комба» спрашивают чаще,
        // чем «какая комба у этого действия».
        for (const name of root.rigNames) {
            const b = bind.per[name];
            if (!b) continue;
            if ((b.dispatcher || "").toLowerCase().includes(q)) return true;
            if ((b.action || "").toLowerCase().includes(q)) return true;
        }
        return false;
    }

    PanelWindow {
        id: win
        visible: true
        color: "transparent"

        anchors { top: true; bottom: true; left: true; right: true }
        // Залипающее окно с фокусом: без него ввод уходит в окно под нами и
        // поиск не работает.
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

        // Клик мимо панели закрывает — но БЕЗ затемнения экрана.
        //
        // Серая заливка поверх всего читалась как «прилетело что-то чужое»:
        // окно справочника перекрывало рабочий стол, вместо того чтобы лечь
        // на него. Прозрачная область даёт то же поведение мыши без этого.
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

            // Панель гасит клики: без этого клик по её пустому месту
            // проваливался на подложку и закрывал окно.
            MouseArea {
                anchors.fill: parent
                onClicked: search.forceActiveFocus()
            }

            // Панель проявляется на месте, без наезда сверху: движение по
            // вертикали и было тем, что читалось как «прилетело».
            opacity: 0
            Component.onCompleted: opacity = 1
            Behavior on opacity {
                NumberAnimation {
                    duration: Tokens.durEffects
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Tokens.effectsCurve
                }
            }

            Column {
                anchors.fill: parent
                anchors.margins: 22
                spacing: 14

                // ── шапка ────────────────────────────────────────────────
                Item {
                    width: parent.width
                    height: 26

                    Text {
                        id: title
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        text: "binds"
                        color: Tokens.c.onSurface
                        font.pixelSize: 17
                        font.weight: Font.DemiBold
                    }

                    Text {
                        anchors.left: title.right
                        anchors.leftMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.rigNames.join("  ")
                        color: Tokens.c.outline
                        font.pixelSize: 12
                    }

                    // Счётчик — он же переключатель фильтра: цифра, ради
                    // которой открывают окно, и есть кнопка к ней.
                    Rectangle {
                        id: filterChip
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        width: chipText.implicitWidth + 26
                        height: 26
                        radius: Tokens.radRow
                        color: root.onlyDivergent ? Tokens.c.secondaryContainer
                                                  : Tokens.c.surfaceContainer
                        border.width: 1
                        border.color: root.onlyDivergent ? Tokens.c.primary
                                                         : Tokens.c.outlineVariant

                        Behavior on color { ColorAnimation { duration: Tokens.durEffects } }
                        Behavior on border.color { ColorAnimation { duration: Tokens.durEffects } }

                        Text {
                            id: chipText
                            anchors.centerIn: parent
                            text: Binds.divergent + " differ"
                            color: root.onlyDivergent ? Tokens.c.onSecondaryContainer
                                                      : Tokens.c.onSurfaceVariant
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                        }

                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: root.onlyDivergent = !root.onlyDivergent
                        }
                    }
                }

                // ── поиск ────────────────────────────────────────────────
                Rectangle {
                    width: parent.width
                    height: 38
                    radius: Tokens.radRow
                    color: Tokens.c.surfaceContainer
                    border.width: 1
                    border.color: search.activeFocus ? Tokens.c.primary
                                                     : Tokens.c.outlineVariant
                    Behavior on border.color { ColorAnimation { duration: Tokens.durEffects } }

                    TextInput {
                        id: search
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 14
                        verticalAlignment: Text.AlignVCenter
                        color: Tokens.c.onSurface
                        selectionColor: Tokens.c.primary
                        font.pixelSize: 14
                        focus: true
                        // Новый запрос — новый список: держать выделение на
                        // прежнем номере значит выделять случайную строку.
                        onTextChanged: { root.query = text; root.selected = 0; }

                        // Захват комбы перехватывает ВСЁ, включая Esc и
                        // стрелки: иначе перебиндить на них было бы нельзя.
                        Keys.onPressed: event => {
                            if (root.picking !== "" && event.key === Qt.Key_Escape) {
                                root.picking = "";
                                event.accepted = true;
                                return;
                            }

                            if (event.key === Qt.Key_Escape) {
                                Qt.quit();
                                event.accepted = true;
                            } else if (event.key === Qt.Key_Tab) {
                                // Фильтр под рукой: тянуться мышью к чипу
                                // посреди набора — всё равно что не иметь его.
                                root.onlyDivergent = !root.onlyDivergent;
                                event.accepted = true;
                            } else if (event.key === Qt.Key_Down) {
                                root.selected = Math.min(root.selected + 1, list.count - 1);
                                list.positionViewAtIndex(root.selected, ListView.Contain);
                                event.accepted = true;
                            } else if (event.key === Qt.Key_Up) {
                                root.selected = Math.max(root.selected - 1, 0);
                                list.positionViewAtIndex(root.selected, ListView.Contain);
                                event.accepted = true;
                            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                const rowsNow = Binds.rows.filter(root.matches);
                                const bind = rowsNow[root.selected];
                                if (bind && bind.rebindable)
                                    root.picking = bind.action;
                                event.accepted = true;
                            }
                        }
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        anchors.leftMargin: 14
                        text: "search"
                        color: Tokens.c.outline
                        font.pixelSize: 13
                        visible: search.text === ""
                    }
                }

                // ── список ───────────────────────────────────────────────
                KeyPicker {
                    width: parent.width
                    height: parent.height - 106
                    visible: root.picking !== ""
                    action: root.picking === "" ? "" : root.picking
                    taken: root.takenByCombo
                    onCancelled: root.picking = ""
                    onChosen: combo => {
                        Rebind.apply(root.picking, combo);
                        root.picking = "";
                    }
                }

                ListView {
                    id: list
                    visible: root.picking === ""
                    width: parent.width
                    height: parent.height - 106
                    clip: true
                    spacing: 6
                    model: Binds.rows.filter(root.matches)

                    delegate: BindRow {
                        required property var modelData
                        required property int index
                        bind: modelData
                        rigNames: root.rigNames
                        width: list.width
                        selected: index === root.selected

                        // Клик = выбрать строку и сразу ждать новую комбу.
                        // Отдельный шаг «сначала выдели, потом жми Enter» на
                        // мыши лишний: ткнул — значит эту и меняю.
                        // Клик открывает клавиатуру выбора. Не захват нажатия:
                        // тот требовал, чтобы фокус в нужный момент был ровно
                        // там, где его слушают, и молча не срабатывал, когда
                        // это было не так.
                        onPicked: {
                            root.selected = index;
                            if (bind.rebindable)
                                root.picking = bind.action;
                        }
                    }

                    // Пустой результат — состояние, а не пустота: иначе не
                    // отличить «ничего не нашлось» от «данные не приехали».
                    Text {
                        anchors.centerIn: parent
                        visible: list.count === 0
                        text: Binds.error !== "" ? Binds.error
                            : (Binds.rigs.length === 0 ? "loading…" : "nothing found")
                        color: Tokens.c.outline
                        font.pixelSize: 13
                    }
                }
            }

            // Итог правки — внизу панели, а не уведомлением: отказ («комба
            // занята») относится к тому, что на экране, и читать его надо здесь.
            Text {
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
        }
    }
}
