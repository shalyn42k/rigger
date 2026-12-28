import QtQuick

Item {
    id: reveal

    required property string output
    required property string wallpaper
    required property var stageState
    required property var stageOrder
    property real expectedMs: 0
    property real startedAt: 0
    property string style: "drift"
    property int direction: 1
    property color accent: Tokens.c.primary
    property bool relogin: false
    property bool failed: false
    property bool finished: false

    Frame {
        id: probe
        output: reveal.output
        visible: false
        sourceSize.width: 1
        sourceSize.height: 1
    }
    readonly property bool framePresent: probe.present

    readonly property int total: reveal.stageOrder.length || 1

    readonly property int firstFail: reveal.stageOrder.findIndex(k => reveal.stageState[k] === "fail")
    readonly property int reported: reveal.stageOrder.filter(k => reveal.stageState[k] !== "pending").length
    readonly property int landed: reveal.firstFail === -1
        ? reveal.reported
        : Math.min(reveal.reported, reveal.firstFail + 1)

    readonly property var current: loader.item
    readonly property bool covered: reveal.current ? reveal.current.covered : false
    readonly property real progress: reveal.current ? reveal.current.progress : 0

    Loader {
        id: loader
        anchors.fill: parent
        active: reveal.visible
        sourceComponent: Sweep {
            frameSource: reveal.framePresent ? probe.source : ""
            wallpaper: reveal.wallpaper
            landed: reveal.landed
            total: reveal.total
            failed: reveal.failed
            finished: reveal.finished
            startedAt: reveal.startedAt
            expectedMs: reveal.expectedMs
            style: reveal.style
            direction: reveal.direction
            accent: reveal.accent
            relogin: reveal.relogin
            hasStages: reveal.stageOrder.length > 0
            failColor: Tokens.c.onErrorContainer
        }
    }
}
