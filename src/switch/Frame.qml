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

    // No anchors here, and none may be added back. The one call site sets x, width
    // and height itself, so that the photograph stays put while the window onto it
    // shrinks; an anchors.fill in THIS file silently wins over that geometry in the
    // other one, and Qt warns about it no more than qmllint does. With the anchor
    // in place the frame tracked the shrinking clip instead — a 1:1 image
    // centre-cropped into an ever narrower box, so the old desktop panned across
    // the screen and lost its outer edges as the boundary advanced. That is the
    // "dragged off the screen" artefact the call site's comment says it prevents.
    // The same class of bug was fixed on the clip item and missed here, because the
    // anchor and the geometry live in different files.
    fillMode: Image.PreserveAspectCrop
    cache: false          // it changes every time the menu opens
    asynchronous: false   // it is already on disk and we want it in the first frame
    visible: frame.present
}
