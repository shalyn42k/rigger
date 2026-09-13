pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

// Rebinding: writing a combo picked on KeyPicker's drawn keyboard through bin/kbm.
//
// The combo arrives already chosen. Capturing it from a key press lived here once
// and was replaced (392974d) because it needed keyboard focus to be exactly where
// it was listened for at the right moment, and silently did nothing when it
// wasn't.
//
// Two things can move, through two different files. A contract action is one
// combo everywhere, rebound in contract.conf. A rig's own key is edited through
// its remap table instead of its vendored config: a vendored shell keeps its
// defaults in a submodule that rig-update overwrites with `checkout --force`,
// so an edit written into the rig itself would last until the rig's first
// update. The remap table survives that because it isn't part of the rig.
Singleton {
    id: root

    readonly property string bin: Quickshell.env("HOME") + "/.config/hypr-shared/bin/"

    property string status: ""
    property bool busy: false
    // What "apply" means depends on what was written. A contract combo is applied
    // with a targeted eval; a remap happens while the config is being READ, so the
    // only way to apply it is to read the config again.
    property bool applyByReload: false

    // Remove one of a rig's keys entirely. No pick: there's no combo to choose.
    function dropRig(rig, keys) {
        root.busy = true;
        root.status = keys + " → removed in " + rig;
        root.applyByReload = true;
        setProc.command = [root.bin + "kbm", "remap", rig, keys, "-"];
        setProc.running = true;
    }

    function apply(action, combo) {
        root.busy = true;
        root.status = action + " → " + combo;
        root.applyByReload = false;
        setProc.command = [root.bin + "kbm", "set", action, combo];
        setProc.running = true;
    }

    function applyRig(rig, from, to) {
        root.busy = true;
        root.status = from + " → " + to + " in " + rig;
        root.applyByReload = true;
        setProc.command = [root.bin + "kbm", "remap", rig, from, to];
        setProc.running = true;
    }

    Process {
        id: setProc
        // A refusal arrives as text on stderr: the combo is taken, there's no such
        // action, the file would become unreadable. We show it as it is — it's
        // written for a human.
        stderr: StdioCollector {
            onStreamFinished: {
                const text = this.text.trim();
                if (text !== "") root.status = text;
            }
        }
        onExited: exitCode => {
            if (exitCode !== 0) {
                root.busy = false;
                if (root.status.endsWith("…")) root.status = "failed";
                return;
            }
            // Apply to the live session right away: an edit you have to "remember to
            // apply" ends up unapplied every other time.
            applyProc.running = true;
        }
    }

    Process {
        id: applyProc
        command: root.applyByReload
            ? [root.bin + "kbm", "reload"]
            : [root.bin + "kbm", "apply"]
        onExited: exitCode => {
            root.busy = false;
            root.status = exitCode === 0 ? "done" : "written, not applied";
            // Re-read: the table has to show what's in the session.
            Binds.reload();
        }
    }
}
