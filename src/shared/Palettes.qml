pragma Singleton
import Quickshell
import QtQml
import Quickshell.Io
import QtQuick

// The palettes of ALL rigs, not just the active one.
//
// Why all at once. The overlay draws itself with the active rig's palette, but the
// target rig's card and assembly animation have to be in ITS colors — otherwise
// the transition looks the same no matter where you're going, and "the switcher
// takes its theme from the rig" is only half true. There are two rigs and the
// files are tiny, so we read both at startup.
//
// The formats differ because each rig's palette is written by its own pipeline:
//   caelestia   — ~/.local/state/caelestia/scheme.json, material-you keys
//                 ({"colours":{"primary":"9bd0cc",...}}, WITHOUT a hash)
//   serpantinum — ~/.local/state/serpantinum/qs_colors.json, catppuccin-like keys
//                 ({"base":"#0c0e13","blue":"#b9c3ff",...}, WITH a hash), written
//                 by the shell's own matugen
//
// So each rig gets its own adapter: where the file is and what its keys are called
// in our terms. A new rig is one entry here and nothing more.
Singleton {
    id: root

    readonly property var tokenKeys: [
        "surface", "surfaceContainer", "surfaceContainerLow",
        "onSurface", "onSurfaceVariant", "primary",
        "secondaryContainer", "onSecondaryContainer",
        "outline", "outlineVariant", "errorContainer", "onErrorContainer"
    ]

    // The palette the overlay draws itself with when nothing is known about the rig.
    readonly property var fallback: ({
        surface: "#0a0f0f",
        surfaceContainer: "#131b1a",
        surfaceContainerLow: "#0e1514",
        onSurface: "#dce8e6",
        onSurfaceVariant: "#a2adac",
        primary: "#9bd0cc",
        secondaryContainer: "#27403e",
        onSecondaryContainer: "#a9c5c2",
        outline: "#6d7876",
        outlineVariant: "#3f4a49",
        errorContainer: "#871f21",
        onErrorContainer: "#ff9993"
    })

    readonly property string home: Quickshell.env("HOME")

    readonly property var adapters: ({
        caelestia: {
            path: root.home + "/.local/state/caelestia/scheme.json",
            // the keys sit under "colours" and have no leading hash
            root: "colours",
            hashPrefix: true,
            map: {
                surface: "surface", surfaceContainer: "surfaceContainer",
                surfaceContainerLow: "surfaceContainerLow",
                onSurface: "onSurface", onSurfaceVariant: "onSurfaceVariant",
                primary: "primary",
                secondaryContainer: "secondaryContainer",
                onSecondaryContainer: "onSecondaryContainer",
                outline: "outline", outlineVariant: "outlineVariant",
                errorContainer: "errorContainer", onErrorContainer: "onErrorContainer"
            }
        },
        serpantinum: {
            path: root.home + "/.local/state/serpantinum/qs_colors.json",
            root: "",
            hashPrefix: false,
            // "blue" is the same key bin/kbd-theme-sync takes as the rig's accent;
            // the rest is mapped by meaning: base is darker than mantle, which is
            // darker than surface0; text/subtext0 are the main and muted text.
            map: {
                surface: "base", surfaceContainer: "surface0",
                surfaceContainerLow: "mantle",
                onSurface: "text", onSurfaceVariant: "subtext0",
                primary: "blue",
                secondaryContainer: "surface1",
                onSecondaryContainer: "subtext1",
                outline: "overlay0", outlineVariant: "surface2",
                errorContainer: "red", onErrorContainer: "maroon"
            }
        }
    })

    // name -> palette in our tokens
    property var byRig: ({})

    function paletteFor(name) {
        const p = root.byRig[name];
        return p ? p : root.fallback;
    }

    function accentFor(name) {
        return root.paletteFor(name).primary;
    }

    function parseInto(name, txt) {
        const a = root.adapters[name];
        if (!a)
            return;
        let src;
        try {
            const j = JSON.parse(txt);
            src = a.root ? (j[a.root] || {}) : j;
        } catch (e) {
            return;   // a broken/empty file — the rig simply stays on the fallback
        }
        const out = {};
        for (const t of root.tokenKeys) {
            const v = src[a.map[t]];
            out[t] = (typeof v === "string" && v.length >= 6)
                ? (a.hashPrefix ? "#" + v : v)
                : root.fallback[t];
        }
        const next = Object.assign({}, root.byRig);
        next[name] = out;
        root.byRig = next;
    }

    // Readers: one per rig, from the adapter list — adding a rig needs no edits
    // here. An Instantiator rather than a Repeater: the singleton isn't visual, and
    // a Repeater wants an Item parent.
    Instantiator {
        model: Object.keys(root.adapters)
        delegate: QtObject {
            required property string modelData
            readonly property Process reader: Process {
                command: ["cat", root.adapters[modelData].path]
                running: true
                stdout: StdioCollector {
                    onStreamFinished: root.parseInto(modelData, this.text)
                }
            }
        }
    }
}
