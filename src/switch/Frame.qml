import QtQuick
import Quickshell

// One output's frozen photograph — the desktop as it was when the menu opened.
//
// The file is written by bin/rigframe before quickshell starts, which is why it
// can show the desktop without the picker in it. A missing file is a normal
// state: grim may not be installed, or the capture may have failed on this one
// output, and neither is allowed to cost the switch anything.
Image {
    id: frame

    required property string output

    // Nothing is derived here: the path convention belongs to bin/rigframe and is
    // repeated in exactly one place.
    readonly property string runtimeDir: Quickshell.env("XDG_RUNTIME_DIR") || "/tmp"
    source: "file://" + runtimeDir + "/rigger/frame-" + output + ".png"

    readonly property bool present: frame.status === Image.Ready

    anchors.fill: parent
    fillMode: Image.PreserveAspectCrop
    cache: false          // it changes every time the menu opens
    asynchronous: false   // it is already on disk and we want it in the first frame
    visible: frame.present
}
