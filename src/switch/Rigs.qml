pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    id: root
    property var list: []
    property string active: ""

    readonly property string configHome: Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")
    readonly property string bin: configHome + "/hypr-shared/bin/"

    Process {
        command: [root.bin + "rig-active"]
        running: true
        stdout: StdioCollector { onStreamFinished: { root.active = this.text.trim(); root.refresh(); } }
    }

    Process {
        command: ["sh", "-c", 'i=0; while [ -n "$1" ] && [ -e "$1.new" ] && [ $i -lt 1000 ]; do sleep 0.01; i=$((i+1)); done; cat "$1" 2>/dev/null || exec "$2" scan',
                  "sh", Quickshell.env("RIGGER_SCAN") || "", root.bin + "rigger"]
        running: true
        stdout: StdioCollector { onStreamFinished: root.parseScan(this.text) }
    }

    property var scanned: []
    property bool answered: false
    function parseScan(t) {
        root.scanned = t.trim().split("\n").filter(l => l).map(l => {
            const p = l.split("\t");
            return { name: p[0], wallpaper: p[2] || "", role: p[3] || "", logo: p[4] || "", current: p[5] === "1",
                     palette: p[6] || "", style: p[7] || "", stamp: p[8] || "" };
        });
        root.refresh();
        root.answered = true;
    }

    function refresh() {
        if (!root.scanned.length) return;
        root.list = root.scanned.map(r => ({
            name: r.name,
            active: r.name === root.active,
            current: r.current,
            wallpaper: r.wallpaper ? "file://" + r.wallpaper : "",
            role: r.role,
            logo: r.logo,
            style: r.style
        }));
    }

    function byName(name) {
        return root.list.find(r => r.name === name);
    }
}
