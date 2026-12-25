pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    id: root
    property var list: []
    property string active: ""
    property string sessionEngine: ""   // "lua" | "hyprlang"

    // Where rigger's own commands are, under XDG_CONFIG_HOME as entry.lua has it.
    // The whole switcher takes them from here.
    readonly property string configHome: Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")
    readonly property string bin: configHome + "/hypr-shared/bin/"

    // The active rig is asked for with a command rather than by reading a symlink
    // at a hard-coded path: where the rigs live is known to the registry, not to
    // the markup.
    Process {
        command: [root.bin + "rig-active"]
        running: true
        stdout: StdioCollector { onStreamFinished: { root.active = this.text.trim(); root.refresh(); } }
    }

    // the session engine, the way rigger reads it
    Process {
        command: ["sh", "-c", "hyprctl systeminfo 2>/dev/null | awk -F': ' '/configProvider/{print $2}'"]
        running: true
        stdout: StdioCollector { onStreamFinished: { root.sessionEngine = this.text.trim(); root.refresh(); } }
    }

    // the rig list + each one's engine + a resolved wallpaper preview path
    Process {
        command: [root.bin + "rigger", "scan"]
        running: true
        stdout: StdioCollector { onStreamFinished: root.parseScan(this.text) }
    }

    property var scanned: []   // [{name, engine, wallpaper, role, logo, current, palette, style, stamp}]
    property bool answered: false   // the scan has ended, with rigs or without
    function parseScan(t) {
        // lines of the form: name<TAB>engine<TAB>wallpaper<TAB>role<TAB>logo<TAB>current<TAB>palette<TAB>style<TAB>stamp
        // (empty fields allowed)
        root.scanned = t.trim().split("\n").filter(l => l).map(l => {
            const p = l.split("\t");
            return { name: p[0], engine: p[1], wallpaper: p[2] || "", role: p[3] || "", logo: p[4] || "", current: p[5] === "1",
                     palette: p[6] || "", style: p[7] || "", stamp: p[8] || "" };
        });
        root.refresh();
        root.answered = true;
    }

    function refresh() {
        if (!root.scanned.length) return;
        root.list = root.scanned.map(r => ({
            name: r.name,
            engine: r.engine,
            active: r.name === root.active,
            // The folder that is on, not only the name: see rigger scan.
            current: r.current,
            relogin: root.sessionEngine !== "" && r.engine !== root.sessionEngine,
            wallpaper: r.wallpaper ? "file://" + r.wallpaper : "",
            role: r.role,
            logo: r.logo,
            style: r.style
        }));
    }

    // A rig by name, for the transition animation (the identity is needed for both
    // the source and the target rig). undefined if the list hasn't loaded yet —
    // the caller has to supply its own default.
    function byName(name) {
        return root.list.find(r => r.name === name);
    }
}
