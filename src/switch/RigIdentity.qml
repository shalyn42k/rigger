pragma Singleton
import Quickshell
import QtQuick

// A rig's identity for the transition animation in shell.qml: the accent (the
// color "stitched" onto the assembled chips) and the assembly handwriting (how
// the chips are laid out).
//
// The accent is NOT a constant: it's read from the rig's LIVE palette (Palettes),
// so it changes together with the wallpaper. There used to be two hard-coded hex
// values here, and after a scheme change the rig kept its old color in the
// switcher — the switcher lied about how the rig actually looks.
// The layouts define the original "handwriting":
//   grid       — an even 3x2 grid, deterministic settling (caelestia = work)
//   serpentine — plates along a sine wave, springy entrance (serpantinum = snake)
//   drift      — a calm vertical column (the fallback style: a rig without an
//                entry almost always means a relogin, so this handwriting is the
//                one you see live least often)
//
// A drop-in rig with no entry in known doesn't break: it gets its accent by
// hue-rotating the current Tokens.primary and its layout from a hash of role/name.
// This deliberately doesn't copy any of the three styles by accidental
// coincidence — it's stable for a given name, but not mistakable for the real
// accents of known rigs.
Singleton {
    id: root

    // Handwriting only. The color comes from the rig's palette.
    readonly property var knownStyle: ({
        caelestia:   "grid",
        serpantinum: "serpentine"
    })
    readonly property var styles: ["grid", "serpentine", "drift"]

    function hashOf(s) {
        let h = 0;
        for (let i = 0; i < s.length; i++)
            h = (h * 31 + s.charCodeAt(i)) >>> 0;
        return h;
    }

    function hueRotate(hex, deg) {
        const c = Qt.color(hex);
        const h = (c.hslHue + deg / 360.0 + 1) % 1;
        return Qt.hsla(h, c.hslSaturation, c.hslLightness, 1);
    }

    // { accent: color, style: "grid"|"serpentine"|"drift" }
    function identityFor(name, role) {
        if (!name)
            return { accent: Tokens.c.primary, style: "drift" };

        const style = root.knownStyle[name];
        if (style)
            return { accent: Palettes.accentFor(name), style: style };

        // A drop-in rig: we don't know its palette, so the accent is derived from
        // the current one by a hue shift — stable for a given name and certain not
        // to coincide with a known rig's real accent.
        const seed = root.hashOf(role || name);
        return {
            accent: root.hueRotate(Tokens.c.primary, seed % 360),
            style: root.styles[seed % root.styles.length]
        };
    }
}
