import QtQuick
import Quickshell

Image {
    id: frame

    required property string output

    readonly property string runtimeDir: Quickshell.env("XDG_RUNTIME_DIR") || "/tmp"
    source: "file://" + runtimeDir + "/rigger/frame-" + output + ".png"

    readonly property bool present: frame.status === Image.Ready

    fillMode: Image.PreserveAspectCrop
    cache: false
    asynchronous: false
    visible: frame.present
}
