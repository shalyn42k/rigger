pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

// Rebinding: capturing a combo from the keyboard and writing it through bin/kbm.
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

    // The action whose combo we're waiting for. Empty — no capture in progress.
    property string capturing: ""
    // A rig's own key being moved, rather than a contract action being rebound.
    // Empty means the capture in progress is a contract one.
    property string capturingRig: ""
    property string capturingKeys: ""
    property string status: ""
    property bool busy: false
    // What "apply" means depends on what was written. A contract combo is applied
    // with a targeted eval; a remap happens while the config is being READ, so the
    // only way to apply it is to read the config again.
    property bool applyByReload: false

    // Keys that aren't a combo by themselves: waiting for them is pointless,
    // otherwise the very first Shift press would end the capture.
    readonly property var modifierKeys: [
        Qt.Key_Shift, Qt.Key_Control, Qt.Key_Alt, Qt.Key_Meta,
        Qt.Key_Super_L, Qt.Key_Super_R, Qt.Key_AltGr, Qt.Key_CapsLock
    ]

    function start(action) {
        root.capturing = action;
        root.status = "";
    }

    // Move one of a rig's own keys. Unlike a contract action this names a RIG:
    // the same combo means different things in different rigs, and the edit
    // belongs to one of them.
    function startRig(rig, keys) {
        root.capturing = "";
        root.capturingRig = rig;
        root.capturingKeys = keys;
        root.status = "";
    }

    // Remove one of a rig's keys entirely. No capture: there's no combo to wait
    // for.
    function dropRig(rig, keys) {
        root.busy = true;
        root.status = keys + " → removed in " + rig;
        root.applyByReload = true;
        setProc.command = [root.bin + "kbm", "remap", rig, keys, "-"];
        setProc.running = true;
    }

    function cancel() {
        root.capturing = "";
        root.capturingRig = "";
        root.capturingKeys = "";
    }

    // The modifier order is the same as in lib/combo.lua: SUPER, CTRL, ALT,
    // SHIFT. If it drifted, the same combo would land in two table rows.
    function comboFrom(event) {
        const parts = [];
        if (event.modifiers & Qt.MetaModifier)    parts.push("SUPER");
        if (event.modifiers & Qt.ControlModifier) parts.push("CTRL");
        if (event.modifiers & Qt.AltModifier)     parts.push("ALT");
        if (event.modifiers & Qt.ShiftModifier)   parts.push("SHIFT");

        let key = event.text;
        // event.text gives the character with modifiers applied: SHIFT+3 arrives as
        // "№" on a Cyrillic layout. For letters and digits we take the key code,
        // which doesn't depend on the layout.
        if (event.key >= Qt.Key_A && event.key <= Qt.Key_Z)
            key = String.fromCharCode(event.key);
        else if (event.key >= Qt.Key_0 && event.key <= Qt.Key_9)
            key = String.fromCharCode(event.key);
        else if (event.key >= Qt.Key_F1 && event.key <= Qt.Key_F12)
            key = "F" + (event.key - Qt.Key_F1 + 1);
        else if (event.key === Qt.Key_Space)  key = "space";
        else if (event.key === Qt.Key_Return) key = "RETURN";
        else if (event.key === Qt.Key_Tab)    key = "TAB";
        else if (event.key === Qt.Key_QuoteLeft) key = "grave";
        else if (key === "" ) return "";

        parts.push(key);
        return parts.join(" + ");
    }

    // The capture. Returns true if the event was consumed.
    function handleKey(event) {
        if (root.capturing === "" && root.capturingRig === "")
            return false;

        if (event.key === Qt.Key_Escape) {
            root.cancel();
            return true;
        }
        for (const m of root.modifierKeys)
            if (event.key === m) return true;

        const combo = root.comboFrom(event);
        if (combo === "")
            return true;

        if (root.capturingRig !== "") {
            root.applyRig(root.capturingRig, root.capturingKeys, combo);
            root.capturingRig = "";
            root.capturingKeys = "";
        } else {
            root.apply(root.capturing, combo);
            root.capturing = "";
        }
        return true;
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
