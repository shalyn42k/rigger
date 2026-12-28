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
    readonly property bool covered: false
    property real progress: t.relogin ? (t.hasStages ? 1 / t.total : 0) : t.landed / t.total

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

    Behavior on progress {
        NumberAnimation {
            duration: t.stepMs
            easing.type: Easing.BezierSpline
            easing.bezierCurve: t.stepCurve
        }
    }

    Image {
        anchors.fill: parent
        source: t.wallpaper
        fillMode: Image.PreserveAspectCrop
        sourceSize.width: t.width
        sourceSize.height: t.height
        visible: t.wallpaper !== "" && t.framePresent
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
