pragma Singleton
import Quickshell
import QtQuick

// A rig's identity for the transition animation in shell.qml: the accent (the
// color "stitched" onto the assembled chips) and the assembly handwriting (how
// the chips are laid out).
//
// The accent is NOT a constant: it's read from the rig's LIVE palette (Palettes),
// so it changes together with the wallpaper.
// The layouts define the original "handwriting":
//   grid       — an even 3x2 grid, deterministic settling
//   serpentine — plates along a sine wave, springy entrance
//   drift      — a calm vertical column
// A rig's `palette` file may name one (`style grid`); without it the layout
// comes from a hash of the role, or of the name, so it is stable for a rig.
Singleton {
    id: root

    readonly property var styles: ["grid", "serpentine", "drift"]

    function hashOf(s) {
        let h = 0;
        for (let i = 0; i < s.length; i++)
            h = (h * 31 + s.charCodeAt(i)) >>> 0;
        return h;
    }

    // { accent: color, style: "grid"|"serpentine"|"drift" }
    function identityFor(name, role) {
        if (!name)
            return { accent: Tokens.c.primary, style: "drift" };

        const rig = Rigs.byName(name);
        return {
            accent: Palettes.accentFor(name),
            style: rig && rig.style ? rig.style : root.styles[root.hashOf(role || name) % root.styles.length]
        };
    }
}
