import QtQuick

Item {
    id: reveal

    required property string output
    required property string wallpaper
    required property var stageState
    required property var stageOrder
    property string name: "sweep"
    property real expectedMs: 0
    property real startedAt: 0
    property string style: "drift"
    property int direction: 1
    property color accent: Tokens.c.primary
    property bool relogin: false
    property bool failed: false
    property bool finished: false
    property bool settling: false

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

    readonly property bool nameOk: /^[a-z0-9-]+$/.test(reveal.name)
    property bool broken: false
    readonly property string effective: reveal.nameOk && !reveal.broken ? reveal.name : "sweep"
    onNameChanged: reveal.broken = false

    readonly property bool loaded: loader.status === Loader.Ready && reveal.effective === reveal.name
    readonly property var current: loader.item
    readonly property bool covered: reveal.current ? reveal.current.covered : false
    readonly property real progress: reveal.current ? reveal.current.progress : 0

    Loader {
        id: loader
        anchors.fill: parent
        active: reveal.visible
        source: "transitions/" + reveal.effective + ".qml"
        onStatusChanged: {
            if (loader.status === Loader.Error && reveal.effective !== "sweep") {
                console.warn("rigger: transition \"" + reveal.effective + "\" did not load, using sweep");
                reveal.broken = true;
            }
        }
    }

    Binding { target: loader.item; property: "frameSource"; value: reveal.framePresent ? probe.source : ""; when: loader.item !== null }
    Binding { target: loader.item; property: "wallpaper"; value: reveal.wallpaper; when: loader.item !== null }
    Binding { target: loader.item; property: "landed"; value: reveal.landed; when: loader.item !== null }
    Binding { target: loader.item; property: "total"; value: reveal.total; when: loader.item !== null }
    Binding { target: loader.item; property: "failed"; value: reveal.failed; when: loader.item !== null }
    Binding { target: loader.item; property: "finished"; value: reveal.finished; when: loader.item !== null }
    Binding { target: loader.item; property: "startedAt"; value: reveal.startedAt; when: loader.item !== null }
    Binding { target: loader.item; property: "expectedMs"; value: reveal.expectedMs; when: loader.item !== null }
    Binding { target: loader.item; property: "style"; value: reveal.style; when: loader.item !== null }
    Binding { target: loader.item; property: "direction"; value: reveal.direction; when: loader.item !== null }
    Binding { target: loader.item; property: "accent"; value: reveal.accent; when: loader.item !== null }
    Binding { target: loader.item; property: "relogin"; value: reveal.relogin; when: loader.item !== null }
    Binding { target: loader.item; property: "settling"; value: reveal.settling; when: loader.item !== null }
    Binding { target: loader.item; property: "hasStages"; value: reveal.stageOrder.length > 0; when: loader.item !== null }
    Binding { target: loader.item; property: "failColor"; value: Tokens.c.onErrorContainer; when: loader.item !== null }
    Binding { target: loader.item; property: "inkColor"; value: Tokens.c.onSurface; when: loader.item !== null }
    Binding { target: loader.item; property: "markColor"; value: Tokens.c.primary; when: loader.item !== null }
    Binding { target: loader.item; property: "stepMs"; value: Tokens.durDecel; when: loader.item !== null }
    Binding { target: loader.item; property: "stepCurve"; value: Tokens.decelCurve; when: loader.item !== null }
}
