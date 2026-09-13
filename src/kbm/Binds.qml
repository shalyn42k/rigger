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

    // Which rig an edit applies to. A contract action is one combo everywhere, but
    // a rig's own key belongs to that rig alone — the same combo means different
    // things in three rigs, so an edit needs a target and has to name it.
    property string target: ""
    property string active: ""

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

            // A rig's own bind is editable too now — but only in ONE rig at a
            // time: the same combo means different things in different rigs, so
            // the edit needs a target, not just a row.
            const own = row.per[root.target];
            row.remappable = !!own && own.owner !== "shared";
            row.remapped = root.remapFor(root.target, keys);
            out.push(row);
        }
        return out;
    }

    readonly property int divergent: {
        let n = 0;
        for (const r of root.rows) if (r.mark === "≠") n++;
        return n;
    }

    // The rule that moved this combo in this rig, or null. The combo is the one
    // the RIG writes, which is what the rule is keyed on.
    function remapFor(rigName, keys) {
        for (const rig of root.rigs) {
            if (rig.name !== rigName) continue;
            for (const r of rig.remaps)
                if (r.from === keys) return r;
        }
        return null;
    }

    // Rules that matched no bind at all. Upstream moved its default, and the key
    // the person asked for silently isn't there — the one failure mode that looks
    // exactly like success.
    function orphansFor(rigName) {
        for (const rig of root.rigs) {
            if (rig.name !== rigName) continue;
            return rig.remaps.filter(r => !r.applied);
        }
        return [];
    }

    function reload() {
        root.rigs = [];
        activeProc.running = true;
        rigListProc.running = true;
    }

    Component.onCompleted: root.reload()

    // The active rig: the default target for an edit. Asked for rather than
    // guessed — the surface doesn't know where rigs live or which one is on.
    Process {
        id: activeProc
        command: [root.bin + "rig-active"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.active = this.text.trim();
                if (root.target === "")
                    root.target = root.active;
            }
        }
    }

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
                        next.push({ name: data.rig, binds: data.binds, remaps: data.remaps || [] });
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
