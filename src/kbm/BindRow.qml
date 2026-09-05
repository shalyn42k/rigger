import QtQuick
import Quickshell

// Строка справочника: комба слева, что она делает — справа.
//
// Тот же язык, что у RigCard свитчера: surfaceContainer→secondaryContainer на
// наведении, radius large→row, всё через Behavior. Два окна одного проекта не
// должны выглядеть как два проекта.
//
// Раскрывается только там, где риги разъехались. Совпавшее занимает одну
// строку: если разворачивать всё, 113 комб превращаются в простыню, и
// расхождения в ней теряются — а они здесь единственное, ради чего смотрят.
Rectangle {
    id: row

    required property var bind      // { keys, per: {риг: бинд}, mark }
    required property var rigNames  // порядок колонок
    property bool hovered: false
    signal picked()

    readonly property bool diverged: bind.mark === "≠"
    readonly property bool partial: bind.mark === "·"
    readonly property bool rebindable: bind.rebindable === true
    property bool selected: false
    readonly property bool capturing: rebindable && Rebind.capturing === bind.action

    width: 300
    height: content.implicitHeight + 18
    radius: (hovered || selected) ? Tokens.radRow : Tokens.radLarge
    color: capturing ? Tokens.c.primary
         : (hovered || selected) ? Tokens.c.secondaryContainer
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

        // Шапка строки: комба и — когда риги согласны — сразу действие.
        Item {
            width: parent.width
            height: 20

            Text {
                id: keysText
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                // Во время захвата строка сама говорит, чего от неё ждут.
                text: row.capturing ? "press a key…" : row.bind.keys
                color: row.capturing ? Tokens.c.surface
                     : (row.hovered || row.selected) ? Tokens.c.onSecondaryContainer
                                                     : Tokens.c.onSurface
                font.pixelSize: 15
                font.weight: Font.DemiBold
                Behavior on color { ColorAnimation { duration: Tokens.durEffects } }
            }

            // Согласованное действие пишем той же строкой: разворачивать
            // одинаковое незачем.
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

            // Точка статуса вместо значка: у свитчера ей же помечен активный
            // риг, и глаз уже знает, что она значит «смотри сюда».
            // Метка «эту можно перебиндить». Без неё пришлось бы жать Enter
            // наугад, чтобы выяснить, что строка не правится.
            Text {
                anchors.right: dot.left
                anchors.rightMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                visible: row.selected && row.rebindable && !row.capturing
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

        // Разворот по ригам — только для разъехавшихся.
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
                    // Прочерк — не «пусто», а «у этого рига такой комбы нет».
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
        // Курсор говорит, что строка кликабельна, до клика — иначе про
        // возможность перебиндить узнаёшь только ткнув наугад.
        cursorShape: row.rebindable ? Qt.PointingHandCursor : Qt.ArrowCursor
        onEntered: row.hovered = true
        onExited: row.hovered = false
        onClicked: row.picked()
    }
}
