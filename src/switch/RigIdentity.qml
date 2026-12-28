pragma Singleton
import Quickshell
import QtQuick

Singleton {
    id: root

    readonly property var styles: ["grid", "serpentine", "drift"]

    function hashOf(s) {
        let h = 0;
        for (let i = 0; i < s.length; i++)
            h = (h * 31 + s.charCodeAt(i)) >>> 0;
        return h;
    }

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
