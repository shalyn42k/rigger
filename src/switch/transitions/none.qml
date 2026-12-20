import QtQuick

// none: no sweep. The new rig's wallpaper cuts in as soon as it is decoded and
// holds until shell.qml fades the overlay. The old desktop's still is not drawn at
// all. A relogin or a failure gets no wallpaper: on a failure the session is still
// the old one, and the result panel shows over the scrim as in every transition.
Item {
    id: t

    // The interface every transition has.
    property string frameSource: ""
    property string wallpaper: ""
    property int landed: 0
    property int total: 1
    property bool failed: false
    property bool finished: false
    property real startedAt: 0
    property real expectedMs: 0
    readonly property bool covered: !t.relogin && !t.failed && t.wallpaper !== ""
        && wall.status === Image.Ready
    readonly property real progress: t.covered ? 1 : 0

    // Handed down by Reveal.qml (this look uses only relogin).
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

    Image {
        id: wall
        anchors.fill: parent
        source: t.wallpaper
        fillMode: Image.PreserveAspectCrop
        // Bounded on purpose: decoding a 2880x1800 image at full size to draw it at
        // 1920x1080 costs memory for nothing.
        sourceSize.width: t.width
        sourceSize.height: t.height
        visible: t.covered
    }
}
