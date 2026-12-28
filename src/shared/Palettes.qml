pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick
import QtQml
import "palette.js" as Colours

Singleton {
    id: root

    readonly property var fallback: Colours.fallback

    readonly property var neutral: Colours.derive(Colours.chooseAccent(["#808080"]), "")

    property bool frozen: false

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
        const next = {};
        for (const r of Rigs.scanned)
            if (root.accents[r.name]) next[r.name] = root.accents[r.name];
        next[rig.name] = { stamp: rig.wallpaper + " " + rig.stamp, accent: accent };
        root.accents = next;
        root.cacheFile.setText(JSON.stringify(next) + "\n");
    }

    readonly property Component quantizer: Qt.createComponent(Qt.resolvedUrl("Quantizer.qml"))

    Instantiator {
        model: Rigs.scanned
        delegate: QtObject {
            id: rig
            required property var modelData
            property var sampler: null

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
