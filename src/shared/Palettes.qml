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

    // What a rig is painted with while its own colours are not known: no accent,
    // so that nothing on screen claims to be the rig's.
    readonly property var neutral: Colours.derive(Colours.chooseAccent(["#808080"]), "")

    // Set when a transition starts: nothing on screen changes its colours after.
    property bool frozen: false

    // name -> palette in our tokens
    property var byRig: ({})

    function paletteFor(name) {
        const p = root.byRig[name];
        return p ? p : root.neutral;
    }

    function accentFor(name) {
        return root.paletteFor(name).primary;
    }

    function store(name, palette) {
        if (root.frozen || JSON.stringify(root.byRig[name]) === JSON.stringify(palette))
            return;
        const next = Object.assign({}, root.byRig);
        next[name] = palette;
        root.byRig = next;
    }

    // The accents taken from wallpapers before: reading a big picture takes about
    // 0.1 s, which is seen when the switcher opens. rig -> { stamp, accent }, the
    // stamp being the path and the state of the file. A cache: losing it, or not
    // being able to write it, costs that 0.1 s.
    readonly property string statePath: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/rigger/accents.json"
    readonly property FileView cacheFile: FileView {
        path: root.statePath
        blockLoading: true
        printErrors: false
    }
    property var accents: null

    function remembered(rig) {
        if (root.accents === null) {
            let read = null;
            try { read = JSON.parse(root.cacheFile.text()); } catch (e) {}
            root.accents = read && typeof read === "object" && !Array.isArray(read) ? read : {};
        }
        const kept = root.accents[rig.name];
        return kept && rig.stamp !== "" && kept.stamp === rig.wallpaper + " " + rig.stamp
            && /^#[0-9a-f]{6}$/i.test(kept.accent) ? kept.accent : "";
    }

    function remember(rig, accent) {
        if (rig.stamp === "" || root.remembered(rig) === accent)
            return;
        // Rigs that are no longer in the registry are dropped here.
        const next = {};
        for (const r of Rigs.scanned)
            if (root.accents[r.name]) next[r.name] = root.accents[r.name];
        next[rig.name] = { stamp: rig.wallpaper + " " + rig.stamp, accent: accent };
        root.accents = next;
        root.cacheFile.setText(JSON.stringify(next) + "\n");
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
                const kept = root.remembered(rig.modelData);
                if (kept !== "") {
                    root.store(rig.modelData.name, Colours.derive(kept, ""));
                    return;
                }
                if (!rig.modelData.wallpaper || root.quantizer.status !== Component.Ready) {
                    root.store(rig.modelData.name, root.fallback);
                    return;
                }
                rig.sampler = root.quantizer.createObject(rig);
                rig.sampler.picked.connect(accent => {
                    root.store(rig.modelData.name, Colours.derive(accent, ""));
                    root.remember(rig.modelData, accent);
                });
                rig.sampler.source = Colours.fileUrl(rig.modelData.wallpaper);
            }

            Component.onCompleted: if (rig.modelData.palette === "") rig.sample()
        }
    }
}
