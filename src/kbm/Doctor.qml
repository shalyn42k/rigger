pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

// What `rigger doctor` found, for the Health pane.
//
// The markup never walks the rigs itself: it reads `rigger doctor --json`, the
// same walk the terminal output is rendered from. Two walks is how a surface and
// a terminal start disagreeing about whether something is wrong.
//
// Spec: docs/design/2026-09-17-settings-rigs-and-health-design.md
Singleton {
    id: root

    readonly property string bin: Quickshell.env("HOME") + "/.config/hypr-shared/bin/"

    // The parsed object, or null before the first run finishes.
    //
    // Its arrays are always arrays and `lastError` is an explicit null — that is
    // doctor --json's contract, so the pane reads fields without guarding each
    // one. `norigs` is the exception: it appears only when no rigs are declared.
    property var data: null

    // "The command would not run", or "that was not JSON". NOT a non-zero exit:
    // doctor exits 1 whenever something is wrong, which is the normal case this
    // pane exists for. Read the JSON, not the status.
    property string error: ""

    // Everything the badge means, in one place, so the badge and the pane cannot
    // disagree about whether this machine is healthy.
    readonly property bool hasProblems: {
        if (root.error !== "") return true;
        if (!root.data) return false;
        if ((root.data.problems || []).length > 0) return true;
        if (root.data.hyprIsOurs === false) return true;
        if (root.data.norigs !== undefined) return true;
        if (root.data.lastError) return true;
        for (const rig of (root.data.rigs || []))
            if ((rig.warnings || []).length > 0) return true;
        return false;
    }

    // Strays are listed but are not a problem on their own: they are files a rig
    // left at the top of ~/.config/hypr, which is worth seeing and is not a
    // failure. Kept out of hasProblems deliberately — a badge that is always on
    // is a badge nobody reads.
    readonly property var stray: root.data ? (root.data.stray || []) : []

    function reload() {
        root.error = "";
        proc.running = true;
    }

    Component.onCompleted: root.reload()

    Process {
        id: proc
        command: [root.bin + "rigger", "doctor", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (this.text.trim() === "") {
                    // An empty stdout means the command never got as far as
                    // printing. The exit code is no help here — doctor's own
                    // non-zero is a normal finding — so the emptiness is the
                    // signal.
                    root.error = "rigger doctor produced no output";
                    return;
                }
                try {
                    root.data = JSON.parse(this.text);
                } catch (e) {
                    root.error = "couldn't parse rigger doctor --json: " + e;
                }
            }
        }
    }
}
