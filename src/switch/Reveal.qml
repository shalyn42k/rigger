import QtQuick

// The transition host. What the switcher shows while a switch runs is one file in
// transitions/, chosen by name (`rigger transition <rig>` answers the name, and
// shell.qml hands it down). This file owns only what every look needs the same:
//
//   - the stage bookkeeping (how many stages landed, where the first failure is),
//   - whether this output got a photograph of the desktop being left, which
//     shell.qml reads to keep the scrim at picker strength when there is none,
//   - the Loader that puts the chosen look on screen, and a fallback to `sweep`
//     if the chosen file cannot be loaded.
//
// A transition is a self-contained Item with the interface below. Adding one is
// adding a file to transitions/; nothing here changes.
//
//   in:  frameSource  the old desktop's still (empty when there is none)
//        wallpaper    the new rig's wallpaper URL (may be empty)
//        landed, total, failed, finished, startedAt, expectedMs
//        style, direction, accent, relogin, settling, colours (see the Bindings)
//   out: covered      the new wallpaper fills the screen
//        progress     0..1, how far the old desktop has been swept away
//
// The overlay fades out by shell.qml's own condition (the new shell has drawn its
// wallpaper), never by anything a transition says.
Item {
    id: reveal

    required property string output
    required property string wallpaper
    required property var stageState
    required property var stageOrder
    // Which look, from `rigger transition`. Anything that is not a plain file name
    // is refused here too, so a name can never walk out of transitions/.
    property string name: "sweep"
    property real expectedMs: 0           // how long a switch usually takes, 0 = unknown
    property real startedAt: 0            // Date.now() when the switch started
    property string style: "drift"        // the target rig's handwriting
    property int direction: 1             // +1/-1, which side the sweep comes from
    property color accent: Tokens.c.primary
    property bool relogin: false
    property bool failed: false
    // The switch printed `active:` and nothing failed. Never on a relogin (there the
    // session goes away by itself).
    property bool finished: false
    // The overlay has started to fade out.
    property bool settling: false

    // The still of the desktop being left, written by bin/rigframe before quickshell
    // starts. Frame.qml is the one place that knows where it is. This copy only says
    // whether the file is there (and is decoded at 1x1, so it costs nothing); the
    // transition draws its own from frameSource.
    Frame {
        id: probe
        output: reveal.output
        visible: false
        sourceSize.width: 1
        sourceSize.height: 1
    }
    readonly property bool framePresent: probe.present

    readonly property int total: reveal.stageOrder.length || 1

    // The first stage (in order) that reported "fail", or -1 if none has. A
    // failure stops the boundary where it stands: nothing that arrives after it,
    // however it arrives, may push the sweep further.
    readonly property int firstFail: reveal.stageOrder.findIndex(k => reveal.stageState[k] === "fail")
    readonly property int reported: reveal.stageOrder.filter(k => reveal.stageState[k] !== "pending").length
    readonly property int landed: reveal.firstFail === -1
        ? reveal.reported
        : Math.min(reveal.reported, reveal.firstFail + 1)

    readonly property bool nameOk: /^[a-z0-9-]+$/.test(reveal.name)
    // Set when the chosen file did not load; `sweep` is the one look that is always
    // there.
    property bool broken: false
    readonly property string effective: reveal.nameOk && !reveal.broken ? reveal.name : "sweep"
    onNameChanged: reveal.broken = false

    // Whether the look that is meant to play is the one on screen (and not the
    // fallback). tests/qml_load.sh reads it.
    readonly property bool loaded: loader.status === Loader.Ready && reveal.effective === reveal.name
    // `var`, not Item: the properties below belong to the transition's own type, not
    // to Item, and the linter cannot know which file the Loader will pick.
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
    // The switcher's colours and timings, handed down so that a transition needs
    // no singleton and no import beyond QtQuick.
    Binding { target: loader.item; property: "failColor"; value: Tokens.c.onErrorContainer; when: loader.item !== null }
    Binding { target: loader.item; property: "inkColor"; value: Tokens.c.onSurface; when: loader.item !== null }
    Binding { target: loader.item; property: "markColor"; value: Tokens.c.primary; when: loader.item !== null }
    Binding { target: loader.item; property: "stepMs"; value: Tokens.durDecel; when: loader.item !== null }
    Binding { target: loader.item; property: "stepCurve"; value: Tokens.decelCurve; when: loader.item !== null }
}
