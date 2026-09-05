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

        // Клик мимо панели закрывает: то же, что Esc, но мышью.
        Rectangle {
            anchors.fill: parent
            color: Qt.rgba(0, 0, 0, 0.5)
            MouseArea { anchors.fill: parent; onClicked: Qt.quit() }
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

            // Панель приезжает, а не появляется рывком — как оверлей свитчера.
            opacity: 0
            scale: 0.97
            Component.onCompleted: { opacity = 1; scale = 1; }
            Behavior on opacity { NumberAnimation { duration: Tokens.durEffects } }
            Behavior on scale {
                NumberAnimation {
                    duration: Tokens.durSpring
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Tokens.springCurve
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
                        text: "бинды ригов"
                        color: Tokens.c.onSurface
                        font.pixelSize: 17
                        font.weight: Font.DemiBold
                    }

                    Text {
                        anchors.left: title.right
                        anchors.leftMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.rigNames.join(" · ")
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
                            text: Binds.divergent + " расхождений"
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
                        onTextChanged: root.query = text

                        Keys.onEscapePressed: Qt.quit()
                        Keys.onPressed: event => {
                            // Фильтр под рукой: тянуться мышью к чипу посреди
                            // набора — то же самое, что не иметь фильтра.
                            if (event.key === Qt.Key_Tab) {
                                root.onlyDivergent = !root.onlyDivergent;
                                event.accepted = true;
                            }
                        }
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        anchors.leftMargin: 14
                        text: "комба или действие   ·   Tab — только расхождения   ·   Esc"
                        color: Tokens.c.outline
                        font.pixelSize: 13
                        visible: search.text === ""
                    }
                }

                // ── список ───────────────────────────────────────────────
                ListView {
                    id: list
                    width: parent.width
                    height: parent.height - 106
                    clip: true
                    spacing: 6
                    model: Binds.rows.filter(root.matches)

                    delegate: BindRow {
                        required property var modelData
                        bind: modelData
                        rigNames: root.rigNames
                        width: list.width
                    }

                    // Пустой результат — состояние, а не пустота: иначе не
                    // отличить «ничего не нашлось» от «данные не приехали».
                    Text {
                        anchors.centerIn: parent
                        visible: list.count === 0
                        text: Binds.error !== "" ? Binds.error
                            : (Binds.rigs.length === 0 ? "читаю риги…" : "ничего не нашлось")
                        color: Tokens.c.outline
                        font.pixelSize: 13
                    }
                }
            }
        }
    }
}
