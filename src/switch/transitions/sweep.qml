import QtQuick

Item {
    id: t

    property string frameSource: ""
    property string wallpaper: ""
    property int landed: 0
    property int total: 1
    property bool failed: false
    property bool finished: false
    property real startedAt: 0
    property real expectedMs: 0
    readonly property bool covered: t.sweeping && t.progress >= 0.999
    readonly property real progress: t.raw + (1 - t.raw) * t.finish

    property string style: "drift"
    property int direction: 1
    property color accent: "#ffffff"
    property bool relogin: false
    property bool settling: false
    property bool hasStages: true
    property color failColor: "#ff6666"
    property color inkColor: "#ffffff"
    property color markColor: "#ffffff"
    property int stepMs: 400
    property var stepCurve: [0.05, 0.7, 0.1, 1, 1, 1]

    readonly property bool framePresent: frameImg.status === Image.Ready
    readonly property bool wallReady: t.wallpaper !== "" && wall.status === Image.Ready
    readonly property bool arriving: t.finished && !t.failed && !t.relogin
    readonly property bool sweeping: t.arriving && t.wallReady

    property real raw: 0
    property real clock: 0
    readonly property real tau: (t.expectedMs > 0 ? t.expectedMs : 3000) / 3
    readonly property real t0: t.startedAt > 0 ? t.startedAt : t.bornAt
    property real bornAt: Date.now()

    function pace() {
        if (t.relogin)
            return t.hasStages ? 1 / t.total : 0;
        const byStages = t.landed / t.total;
        const byTime = 0.97 * (1 - Math.exp(-t.clock / t.tau));
        return Math.min(0.97, Math.max(byStages, byTime));
    }

    Timer {
        interval: 30
        repeat: true
        triggeredOnStart: true
        running: t.visible && !t.failed && !t.finished
        onTriggered: {
            t.clock = Date.now() - t.t0;
            t.raw = Math.max(t.raw, t.pace());
        }
    }

    property real finish: t.arriving ? 1 : 0
    Behavior on finish {
        enabled: t.visible
        NumberAnimation { duration: 300; easing.type: Easing.OutCubic }
    }

    Image {
        id: wall
        anchors.fill: parent
        opacity: t.framePresent || t.covered ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 400 } }
        source: t.wallpaper
        fillMode: Image.PreserveAspectCrop
        sourceSize.width: t.width
        sourceSize.height: t.height
        visible: t.wallpaper !== "" && opacity > 0
    }

    Item {
        id: leaving
        y: 0
        clip: true
        Image {
            id: frameImg
            source: t.frameSource
            width: t.width
            height: t.height
            x: t.direction > 0 ? -leaving.x : 0
            fillMode: Image.PreserveAspectCrop
            cache: false
            asynchronous: false
            visible: status === Image.Ready
        }
        width: t.width * (1 - t.progress)
        height: t.height
        x: t.direction > 0 ? t.width * t.progress : 0
    }

    Rectangle {
        id: edge
        visible: t.progress > 0 && (t.progress < 1 || t.failed)
        width: t.style === "grid" ? 2 : 64
        height: t.height
        x: t.direction > 0 ? t.width * t.progress - width : t.width * (1 - t.progress)
        readonly property color tint: t.failed ? t.failColor : t.accent
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: t.direction > 0 ? "transparent" : edge.tint }
            GradientStop { position: 1.0; color: t.direction > 0 ? edge.tint : "transparent" }
        }
        opacity: t.style === "grid" ? 0.9 : 0.35
    }
}
