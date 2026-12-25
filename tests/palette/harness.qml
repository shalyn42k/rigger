// Run 4 of tests/qml_load.sh, in place of shell.qml. The rigs and their files
// are made by fixtures.py. PAL_QUANT=0: the copy has no ColorQuantizer.
import Quickshell
import QtQuick
import "palette.js" as Colours

ShellRoot {
    id: root
    readonly property bool quant: Quickshell.env("PAL_QUANT") === "1"
    // the first palette each rig was given: it must not be replaced by another
    property var first: ({})
    property var changed: []
    // the palettes that were there when the list of rigs came
    property var atOnce: ({})
    Connections {
        target: Rigs
        function onListChanged() {
            if (Object.keys(root.atOnce).length > 0) return;
            const now = { "": "seen" };
            for (const name in Palettes.byRig) now[name] = JSON.stringify(Palettes.byRig[name]);
            root.atOnce = now;
        }
    }

    Connections {
        target: Palettes
        function onByRigChanged() {
            for (const name in Palettes.byRig) {
                const now = JSON.stringify(Palettes.byRig[name]);
                if (root.first[name] === undefined) root.first[name] = now;
                else if (root.first[name] !== now) root.changed.push(name);
            }
        }
    }

    function check(what, good, got) {
        console.log("PAL " + (good ? "ok " : "FAIL ") + what + (good ? "" : ": " + JSON.stringify(got)));
    }
    function same(a, b) { return String(Qt.color(a)) === String(Qt.color(b)); }
    function hue(c) { return Qt.color(c).hslHue * 360; }
    function near(a, b) { const d = Math.abs(a - b) % 360; return Math.min(d, 360 - d) < 8; }
    function isFallback(name) {
        const p = Palettes.paletteFor(name);
        return Colours.tokenKeys.every(k => root.same(p[k], Colours.fallback[k]));
    }
    function luminance(c) {
        const f = v => v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4);
        const q = Qt.color(c);
        return 0.2126 * f(q.r) + 0.7152 * f(q.g) + 0.0722 * f(q.b);
    }
    function contrast(a, b) {
        const x = root.luminance(a), y = root.luminance(b);
        return (Math.max(x, y) + 0.05) / (Math.min(x, y) + 0.05);
    }
    function readable(what, p) {
        const bad = [];
        const need = (fg, bg, min) => {
            const r = root.contrast(p[fg], p[bg]);
            if (r < min) bad.push(fg + " on " + bg + " " + r.toFixed(2));
        };
        need("onSurface", "surface", 7);
        need("onSurface", "surfaceContainer", 7);
        need("onSurfaceVariant", "surface", 4.5);
        need("onSurfaceVariant", "surfaceContainer", 4.5);
        need("primary", "surface", 4.5);
        root.check("contrast, " + what, bad.length === 0, bad);
    }

    function verify() {
        const P = name => Palettes.paletteFor(name);
        const full = P("json-full");
        // As in fixtures.py: what is drawn on the surfaces is light.
        const drawn = ["onSurface", "onSurfaceVariant", "primary", "onSecondaryContainer",
                       "text", "subtext0", "blue", "subtext1"];
        root.check("material names at the top, no #", Colours.tokenKeys.every(
            (k, i) => root.same(full[k], "#" + (0x102030 + i * 0x050505 + (drawn.indexOf(k) < 0 ? 0 : 0x909090)).toString(16))), full);

        const part = P("json-part");
        root.check("under colours, with and without #",
            root.same(part.primary, "#e0a040") && root.same(part.surface, "#181008")
            && root.same(part.onSurface, "#f0e0d0"), part);
        const junk = ["surfaceContainer", "surfaceContainerLow", "onSurfaceVariant", "outline", "outlineVariant"];
        root.check("junk and missing values are derived, not the teal fallback", junk.every(
            k => /^#[0-9a-f]{6}$/i.test(part[k]) && !root.same(part[k], Colours.fallback[k])
                 && root.near(root.hue(part[k]), root.hue("#e0a040"))), part);
        root.check("the derived surfaces stand on the surface that was read",
            root.luminance(part.surfaceContainer) > root.luminance(part.surface), part);
        root.check("the error pair of a derived palette is fixed",
            root.same(part.errorContainer, Colours.fallback.errorContainer)
            && root.same(part.onErrorContainer, Colours.fallback.onErrorContainer), part);

        const cat = P("json-cat");
        const names = ["base", "surface0", "mantle", "text", "subtext0", "blue", "surface1",
                       "subtext1", "overlay0", "surface2", "red", "maroon"];
        const want = k => "#" + (0x203040 + names.indexOf(k) * 0x070707 + (drawn.indexOf(k) < 0 ? 0 : 0x808080)).toString(16);
        const map = { surface: "base", surfaceContainer: "surface0", surfaceContainerLow: "mantle",
            onSurface: "text", onSurfaceVariant: "subtext0", primary: "blue",
            secondaryContainer: "surface1", onSecondaryContainer: "subtext1", outline: "overlay0",
            outlineVariant: "surface2", errorContainer: "red", onErrorContainer: "maroon" };
        root.check("catppuccin names under colors", Colours.tokenKeys.every(
            k => root.same(cat[k], want(map[k]))), cat);

        const big = P("json-big");
        root.check("a JSON over 256 KiB is not read", root.isFallback("json-big"), big);
        root.check("a text file for a picture: no accent", root.quant ? root.same(P("not-a-picture").primary, Palettes.neutral.primary)
            : root.isFallback("not-a-picture"), P("not-a-picture"));
        const plain = Qt.color(Palettes.neutral.primary);
        root.check("colours not known yet: grey", plain.r === plain.g && plain.g === plain.b
            && root.same(P("no-such-rig").primary, Palettes.neutral.primary), Palettes.neutral);
        root.readable("neutral", Palettes.neutral);
        root.check("nothing at all: the fallback", root.isFallback("bare"), P("bare"));

        if (root.quant) {
            for (const n of ["grey", "json-broken"]) {
                const p = P(n), q = Qt.color(p.primary), s = Qt.color(p.surface);
                root.check(n + ": a grey picture makes a grey accent", !root.isFallback(n)
                    && q.r === q.g && q.g === q.b && s.r === s.g && s.g === s.b, p);
            }
            for (const n of ["red", "json-unknown", "json-null"]) {
                const c = Qt.color(P(n).primary);
                root.check(n + ": a red picture makes a red accent", root.near(root.hue(c), 0)
                    && Math.abs(c.hslLightness - 0.72) < 0.01
                    && c.hslSaturation >= 0.24 && c.hslSaturation <= 0.61, P(n));
            }
            for (const n of ["odd-path", "json-gone"])
                root.check(n + ": spaces, #, % and Cyrillic in the path",
                    root.near(root.hue(P(n).primary), 230), P(n));
        } else {
            for (const n of ["grey", "red", "odd-path", "json-broken", "json-unknown", "json-gone"])
                root.check(n + ": no quantizer, the fallback", root.isFallback(n), P(n));
        }
        root.check("a rig's palette is set once", root.changed.length === 0, root.changed);

        // A palette somebody else wrote: the names of the rigs stay readable on it.
        const pairs = [["onSurface", "surface", 4.5], ["onSurface", "surfaceContainer", 4.5],
            ["onSurface", "surfaceContainerLow", 4.5], ["onSurfaceVariant", "surfaceContainerLow", 4.5],
            ["onSecondaryContainer", "secondaryContainer", 4.5],
            ["primary", "surface", 3], ["primary", "surfaceContainerLow", 3], ["primary", "secondaryContainer", 3]];
        const low = p => pairs.filter(x => root.contrast(p[x[0]], p[x[1]]) < x[2] - 0.01)
            .map(x => x[0] + " on " + x[1] + " " + root.contrast(p[x[0]], p[x[1]]).toFixed(2));
        const bad = {
            "all one colour": k => "#303030", "all one light colour": k => "#e8e8f0", "all middle grey": k => "#777777",
            "text like the surface": k => k.startsWith("on") ? "#1c2024" : "#181c20",
            "light containers on a dark surface": k => k.startsWith("surfaceC") ? "#f0f0f0" : k === "surface" ? "#101010" : "#808080",
            "a dim accent": k => k === "primary" ? "#202a60" : k.startsWith("on") ? "#f0f0f0" : "#181c20",
        };
        for (const what in bad) {
            const j = {};
            Colours.tokenKeys.forEach(k => j[k] = bad[what](k));
            const p = Colours.complete(Colours.recognise(JSON.stringify(j)));
            root.check("readable: " + what, low(p).length === 0, low(p));
        }
        const dim = Colours.complete({ primary: "#202a60", surface: "#181c20" });
        root.check("a lifted accent keeps its hue", root.near(root.hue(dim.primary), root.hue("#202a60")), dim.primary);
        const fine = { primary: "#9bd0cc", surface: "#0a0f0f", onSurface: "#dce8e6", surfaceContainer: "#131b1a" };
        const kept = Colours.complete(Object.assign({}, fine));
        root.check("a readable palette is left as it is", Object.keys(fine).every(k => kept[k] === fine[k]), kept);

        // the choice of an accent
        const pick = Colours.chooseAccent(["#202020", "#3050d0", "#805040", "#f0f0f0"]);
        root.check("the most chroma wins", root.near(root.hue(pick), root.hue("#3050d0")), pick);
        const dull = Qt.color(Colours.chooseAccent(["#7a7d80", "#101010"]));
        root.check("under 0.05 chroma is grey", dull.r === dull.g && dull.g === dull.b, String(dull));

        for (let h = 0; h < 360; h += 15)
            root.readable("hue " + h, Colours.derive(Colours.chooseAccent([String(Qt.hsla(h / 360, 1, 0.5, 1))]), ""));
        root.readable("grey", Colours.derive(Colours.chooseAccent(["#808080"]), ""));

        // layout: the file's word, else a hash of the role or the name
        const styles = ["grid", "serpentine", "drift"];
        const hash = s => { let h = 0; for (let i = 0; i < s.length; i++) h = (h * 31 + s.charCodeAt(i)) >>> 0; return styles[h % 3]; };
        const id = (n, role) => RigIdentity.identityFor(n, role);
        root.check("the style the palette file names",
            id("json-full", "").style === "grid" && id("json-part", "work").style === "serpentine"
            && id("odd-path", "third").style === "drift", [id("json-full", ""), id("json-part", "work")]);
        root.check("no style: the hash of the role, else of the name",
            id("json-cat", "work").style === hash("work") && id("red", "").style === hash("red"),
            [id("json-cat", "work").style, id("red", "").style]);
        root.check("the accent is the palette's primary, for every rig",
            ["json-full", "json-cat", "red", "bare"].every(n => root.same(id(n, "").accent, P(n).primary)), id("bare", ""));
        root.check("the window is painted with the active rig's palette",
            root.same(Tokens.c.primary, P("json-full").primary), Tokens.c);
        // What the last run remembered was there with the list of rigs.
        const again = Quickshell.env("PAL_KEPT") || "";
        if (again !== "") {
            root.check("remembered: the colours come with the list", root.atOnce["odd-path"] === root.first["odd-path"]
                && root.atOnce["odd-path"] !== undefined, root.atOnce["odd-path"]);
            root.check("another picture at the same path is read again", root.atOnce["red"] === undefined
                && root.near(root.hue(P("red").primary), 0), root.atOnce["red"]);
            root.check("a remembered accent that is no colour is read again", root.atOnce["grey"] === undefined
                && root.first["grey"] !== undefined, root.atOnce["grey"]);
        }
        const before = JSON.stringify(Palettes.byRig);
        Palettes.frozen = true;
        Palettes.store("red", Palettes.fallback);
        root.check("frozen: nothing changes", JSON.stringify(Palettes.byRig) === before, P("red"));
        const shown = JSON.stringify(Tokens.c);
        Tokens.hold();
        Tokens.activeRig = "red";
        root.check("held: the window keeps its colours", JSON.stringify(Tokens.c) === shown, Tokens.c);
        console.log("PAL done");
        Qt.quit();
    }

    // touching them is what loads them
    property var rigs: Rigs.list
    property var colours: Tokens.c
    Timer { interval: 3000; running: true; onTriggered: root.verify() }
}
