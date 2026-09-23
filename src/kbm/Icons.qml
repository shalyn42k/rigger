pragma Singleton
import Quickshell
import QtQuick

// Whether this machine can draw the sidebar's glyphs, and which font does it.
//
// serpantinum's own menu puts a nerd-font glyph on every entry and can afford
// to: it is that rig, and it ships the font. Rigger is a tool for OTHER
// people's rigs — it does not assume where a rig keeps its hypr directory, and
// it may not assume a font either. A glyph with no font behind it is not a
// missing icon, it is a tofu box in the sidebar of every machine without it.
//
// So the glyphs are conditional. Found: they are drawn. Not found: the entries
// lay out as though the icon column were not there, and nothing shows a box.
//
// Measured on Qt 6.11.2 (2026-09-23): Qt.fontFamilies() is available to QML and
// returned 668 families on the author's machine, 11 of them nerd fonts. This is
// one string match over a list, run once, for the life of the surface.
//
// Spec: docs/design/2026-09-23-settings-visual-language-design.md
Singleton {
    id: root

    // A name fontconfig qualified with a bracketed subset marker — "Iosevka
    // Nerd Font [UKWN]" and the like. Qt.fontFamilies() lists them, and Qt
    // cannot resolve them: measured on 2026-09-23, the glyph rendered under
    // "Iosevka Nerd Font [UKWN]" had exactly the advance it had under a family
    // name invented on the spot, i.e. it fell back. Picking one of these would
    // mean `available` said yes and the sidebar showed boxes — the one outcome
    // this whole singleton exists to prevent.
    function usable(name) {
        return name.indexOf("[") < 0;
    }

    readonly property string family: {
        const families = Qt.fontFamilies();
        for (const name of families) {
            // "Mono" and "Propo" variants are the same coverage at different
            // widths; the first match is as good as any, and the sidebar sets
            // its own pixel size regardless.
            if (/nerd font/i.test(name) && root.usable(name)) return name;
        }
        // Symbols-only builds carry the glyph range without the Latin text,
        // which is all the icon Text needs.
        for (const name of families) {
            if (/symbols/i.test(name) && root.usable(name)) return name;
        }
        return "";
    }

    readonly property bool available: root.family !== ""

    // Font Awesome, in the range every nerd-font build carries.
    readonly property string binds: ""   // keyboard
    readonly property string rigs: ""    // drive
    readonly property string health: ""  // heartbeat
}
