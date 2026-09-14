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
    // A warning is not a status. `kbm` writes "... already holds this combo" to
    // stderr on the SUCCESS path, deliberately — hl.bind stacks, so both binds
    // fire and which one you notice is luck, and that is the user's call to make
    // rather than ours. Kept apart because the apply that follows a successful
    // write overwrites status with "done", and used to take the warning with it.
    property string warning: ""
    property bool busy: false
    // What "apply" means depends on what was written. A contract combo is applied
    // with a targeted eval; a remap happens while the config is being READ, so the
    // only way to apply it is to read the config again.
    property bool applyByReload: false

    // What every edit resets before it runs. Without this the previous edit's
    // warning and the previous run's collected stderr would be read as this one's.
    function begin(line, byReload) {
        root.busy = true;
        root.status = line;
        root.warning = "";
        root.applyByReload = byReload;
        setProc.said = "";
        setProc.code = -1;
        setProc.applied = false;
    }

    // Remove one of a rig's keys entirely. No pick: there's no combo to choose.
    //
    // `from` is the combo the RIG writes, not the one the key currently sits on:
    // a rule is keyed on the source, so removing an already-moved key by where it
    // landed would write a second rule instead of replacing the first.
    function dropRig(rig, from) {
        root.begin(from + " → removed in " + rig, true);
        setProc.command = [root.bin + "kbm", "remap", rig, from, "-"];
        setProc.running = true;
    }

    function apply(action, combo) {
        root.begin(action + " → " + combo, false);
        setProc.command = [root.bin + "kbm", "set", action, combo];
        setProc.running = true;
    }

    // Same as dropRig: `from` is the rig's own combo, which is what the rule is
    // keyed on — the destination would only ever add a rule nothing triggers.
    function applyRig(rig, from, to) {
        root.begin(from + " → " + to + " in " + rig, true);
        setProc.command = [root.bin + "kbm", "remap", rig, from, to];
        setProc.running = true;
    }

    // Forget a rule: the key goes back to wherever the rig puts it. The way back
    // from a move that landed somewhere you didn't want — without it a rig key
    // moved from this surface could only be restored by hand-editing the table.
    function unremapRig(rig, from) {
        root.begin(from + " → back where the rig puts it in " + rig, true);
        setProc.command = [root.bin + "kbm", "unremap", rig, from];
        setProc.running = true;
    }

    Process {
        id: setProc
        // stderr carries two different things and only the exit code tells them
        // apart: a REFUSAL (the combo is taken, there's no such action, the file
        // would become unreadable) and, on the success path, a WARNING that
        // something else already holds the combo. Either is shown as it is — both
        // are written for a human — but they belong in different places, so the
        // text waits here until the exit code is known.
        property string said: ""
        // -1 until it exits. The collector and onExited have no guaranteed order
        // between them, so whichever arrives second is the one that decides.
        property int code: -1
        // settle() runs up to twice per edit, once from each of those, and both
        // take the success path. The apply must happen exactly once whichever
        // order they come in — checking applyProc.running instead would start a
        // second one if the collector ever arrived after the apply had finished.
        property bool applied: false

        function settle() {
            if (setProc.code < 0)
                return;

            if (setProc.code !== 0) {
                root.busy = false;
                root.status = setProc.said !== "" ? setProc.said : "failed";
                return;
            }

            // The write happened, so whatever stderr said is a warning about what
            // it will MEAN, not a refusal. Its own property: applyProc overwrites
            // status with "done" a moment later, which is where it used to be lost.
            root.warning = setProc.said;
            // Apply to the live session right away: an edit you have to "remember
            // to apply" ends up unapplied every other time.
            if (!setProc.applied) {
                setProc.applied = true;
                applyProc.running = true;
            }
        }

        stderr: StdioCollector {
            onStreamFinished: {
                setProc.said = this.text.trim();
                setProc.settle();
            }
        }
        onExited: exitCode => {
            setProc.code = exitCode;
            setProc.settle();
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
