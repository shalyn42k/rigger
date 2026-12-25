pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick
import QtQml
import "palette.js" as Colours

// The palettes of ALL rigs, not just the active one.
//
// Why all at once. The overlay draws itself with the active rig's palette, but the
// target rig's card and assembly animation have to be in ITS colors — otherwise
// the transition looks the same no matter where you're going, and "the switcher
// takes its theme from the rig" is only half true.
//
// Where a rig's colours come from, first found wins:
//   1. the JSON its `palette` file names, when its keys are recognised;
//   2. its wallpaper, through quickshell's colour quantizer;
//   3. the fallback.
// `rigger scan` says which files those are; no rig is known here by name.
Singleton {
    id: root

    readonly property var fallback: Colours.fallback

    // name -> palette in our tokens
    property var byRig: ({})

    function paletteFor(name) {
        const p = root.byRig[name];
        return p ? p : root.fallback;
    }

    function accentFor(name) {
        return root.paletteFor(name).primary;
    }

    function store(name, palette) {
        if (JSON.stringify(root.byRig[name]) === JSON.stringify(palette))
            return;
        const next = Object.assign({}, root.byRig);
        next[name] = palette;
        root.byRig = next;
    }

    // In error where there is no ColorQuantizer: rigs then keep the fallback.
    readonly property Component quantizer: Qt.createComponent(Qt.resolvedUrl("Quantizer.qml"))

    // One per rig. An Instantiator rather than a Repeater: the singleton isn't
    // visual, and a Repeater wants an Item parent.
    Instantiator {
        model: Rigs.scanned
        delegate: QtObject {
            id: rig
            required property var modelData
            property var sampler: null

            // At most 256 KiB of the JSON is read; a longer one does not parse.
            readonly property Process reader: Process {
                command: ["head", "-c", "262144", "--", rig.modelData.palette]
                running: rig.modelData.palette !== ""
                stdout: StdioCollector {
                    onStreamFinished: {
                        const found = Colours.recognise(this.text);
                        if (found)
                            root.store(rig.modelData.name, Colours.complete(found));
                        else
                            rig.sample();
                    }
                }
            }

            function sample() {
                if (!rig.modelData.wallpaper || root.quantizer.status !== Component.Ready)
                    return;
                rig.sampler = root.quantizer.createObject(rig);
                rig.sampler.picked.connect(palette => root.store(rig.modelData.name, palette));
                rig.sampler.source = Colours.fileUrl(rig.modelData.wallpaper);
            }

            Component.onCompleted: if (rig.modelData.palette === "") rig.sample()
        }
    }
}
