pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

// Data for the kbm surface: the contract and every rig's binds.
//
// The markup doesn't parse lua and doesn't know where the rigs live: both arrive
// ready-made from bin/rigbinds-dump and bin/kbm. The boundary between logic and
// visuals runs along JSON.
Singleton {
    id: root

    readonly property string home: Quickshell.env("HOME")
    readonly property string bin: home + "/.config/hypr-shared/bin/"

    // rigs[i] = { name, binds: [{ keys, dispatcher, action, source, owner }] }
    property var rigs: []
    property var contract: []
    property string error: ""

    // Table rows: a combo and what it does in each rig.
    //
    // The mark is computed HERE rather than in the markup: it's the answer to the
    // "do I have to relearn this" question the surface exists for.
    //   "="  — the same thing
    //   "≠"  — both have the combo, the actions differ
    //   "·"  — only one rig has it
    readonly property var rows: {
        const byKeys = ({});
        for (const rig of root.rigs) {
            for (const b of rig.binds) {
                if (!byKeys[b.keys])
                    byKeys[b.keys] = ({ keys: b.keys, per: ({}) });
                byKeys[b.keys].per[rig.name] = b;
            }
        }

        const out = [];
        for (const keys of Object.keys(byKeys).sort()) {
            const row = byKeys[keys];
            let first = null, differs = false, everywhere = true;
            for (const rig of root.rigs) {
                const b = row.per[rig.name];
                if (!b) everywhere = false;
                else if (first === null) first = b.dispatcher;
                else if (b.dispatcher !== first) differs = true;
            }
            row.mark = !everywhere ? "·" : (differs ? "≠" : "=");

            // A contract action can be rebound: its combo lives in contract.conf, a
            // file that belongs to the switcher. A rig bind can't — its source is in
            // the rig, and for a vendored shell it's inside a submodule.
            row.action = null;
            for (const rig of root.rigs) {
                const b = row.per[rig.name];
                if (b && b.source === "contract" && b.action) { row.action = b.action; break; }
            }
            row.rebindable = row.action !== null;
            out.push(row);
        }
        return out;
    }

    readonly property int divergent: {
        let n = 0;
        for (const r of root.rows) if (r.mark === "≠") n++;
        return n;
    }

    function reload() {
        root.rigs = [];
        rigListProc.running = true;
    }

    Component.onCompleted: root.reload()

    // The rig list comes from the registry, as names. The surface doesn't know
    // where they live.
    //
    // We ask with a command rather than parsing rigs.conf with our own sed+awk:
    // that was a second implementation of the registry format and a second path to
    // it — a hard-coded ~/rigger/rigs.conf, which died when the repo moved.
    Process {
        id: rigListProc
        command: [root.bin + "rig-active", "--list"]
        stdout: StdioCollector {
            onStreamFinished: {
                const names = this.text.trim().split("\n").filter(n => n.length > 0);
                for (const name of names)
                    dumpComponent.createObject(root, { rig: name });
            }
        }
    }

    // One process per rig: an inactive rig's set is read the same way as the
    // active one's, so there's no separate branch for it.
    Component {
        id: dumpComponent
        Process {
            required property string rig
            command: [root.bin + "rigbinds-dump", rig]
            running: true
            stdout: StdioCollector {
                onStreamFinished: {
                    try {
                        const data = JSON.parse(this.text);
                        const next = root.rigs.slice();
                        next.push({ name: data.rig, binds: data.binds });
                        // The rig order is kept stable: otherwise the columns jump
                        // between reloads at the scheduler's whim.
                        next.sort((a, b) => a.name.localeCompare(b.name));
                        root.rigs = next;
                    } catch (e) {
                        root.error = "couldn't parse rigbinds-dump output: " + e;
                    }
                }
            }
        }
    }
}
