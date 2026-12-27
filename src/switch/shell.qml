// Here for what it lets the linter see. Without it, every reference from inside
// a Variants or Repeater delegate to an id declared outside it — root, win,
// reveal — is an unqualified access qmllint cannot resolve, and it says so
// thirty-five times over this file. With it they resolve, and a name that
// resolves to nothing at all is the only warning left: measured 35 -> 0 on the
// clean tree, and exactly 1, on the offending line, with a root-owned timer
// started by id from inside a delegate. That is the bug that once left this
// overlay unclosable, and it is the one the linter could not point at before,
// because it looked exactly like the thirty-five that were fine.
//
// It is a real change to how delegates resolve names, not only a linter
// setting. What it asks is that a delegate declare its `required` properties,
// which both delegates here already do — the PanelWindow's modelData, the
// RigCard's index and modelData.
pragma ComponentBehavior: Bound

import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick

ShellRoot {
    id: root

    // The script `select()` hands to `sh -c`. It is a constant: every value it
    // uses (runtime dir, log path, rigger path, rig name) arrives as a positional
    // argument, so nothing that came from a rig is ever parsed by the shell.
    // switch-launch-script: begin (tests/switch_launch_test.sh reads this line)
    readonly property string switchLaunchScript: 'rm -f "$1"/rigswitch-*.log; : > "$2"; exec "$3" switch "$4" ${5:+"$5"} > "$2" 2>&1'
    // switch-launch-script: end

    // One line appended to the switch's timing file (see last-switch in bin/rigger).
    // $1 is the state directory, $2 the whole line; both are arguments, and the
    // line is built from numbers and sanitized names only. Failure is ignored: a
    // measurement must never get in the way of a switch.
    readonly property string timingScript: 'printf "%s\\n" "$2" >> "$1/last-switch" 2>/dev/null; exit 0'
    property double switchT0: 0           // Date.now() at startSwitch, 0 outside a switch

    function noteTiming(text) {
        if (root.switchT0 === 0)
            return;
        const state = Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state");
        Quickshell.execDetached(["sh", "-c", root.timingScript, "sh", state + "/rigger", text]);
    }

    // `rigger check <name> --json` for the question asked before a switch. Same
    // rule: a constant script, the rigger path and the rig name as arguments. It
    // prints the exit code on the first line and the JSON after it.
    readonly property string checkScript: 'out=$(timeout 20 "$1" check "$2" --json 2>/dev/null); printf "%s\\n%s\\n" "$?" "$out"'
    property bool checking: false
    property bool asking: false           // the picker is showing what a rig is missing
    property int askCode: 0               // 1: warnings, Enter may go on; 2: fatal
    property var askNeeds: []

    // Which look the switch plays and how long a switch to this rig usually takes,
    // from `rigger transition <rig>` (one line: "<name> <expected_ms>"). Until the
    // answer arrives, or if it never does, it is `sweep` with no expectation.
    property string transitionName: "sweep"
    property real transitionMs: 0

    function transitionAnswer(text) {
        if (root.quitting)
            return;
        const m = /^([a-z0-9-]+) ([0-9]{1,9})$/.exec(text.trim());
        if (!m)
            return;
        root.transitionName = m[1];
        root.transitionMs = parseInt(m[2], 10);
    }

    property string phase: "picker"       // "picker" | "transition"
    property string target: ""
    property string fromName: ""          // the rig we're leaving (Rigs.active at click time)
    property bool targetRelogin: false
    property int direction: 1             // +1/-1 — by target's position relative to fromName in Rigs.list

    // The contract with the stages of `rigger switch` (`stage <name> ok|warn|fail`;
    // `warn` counts as ok). The `health` stage before preflight is not drawn: the
    // overlay asks `rigger check` itself before it starts a switch.
    //
    // preflight comes first and can refuse the whole switch: if a place the new rig
    // needs is occupied, nothing is changed at all. The layer stages only do
    // something when the rig has that layer, and reload is what actually swaps the
    // rig — Hyprland re-reads rigger's entry point, which loads the new one.
    readonly property var stageOrder: ["preflight", "links", "settings", "animations", "rules", "reload", "theme", "daemons", "hooks"]
    property var stageState: ({
        preflight: "pending", links: "pending", settings: "pending", animations: "pending",
        rules: "pending", reload: "pending", theme: "pending", daemons: "pending", hooks: "pending"
    })
    property bool anyFailed: false
    property bool kept: false             // no new shell will draw: the rig has none, or its own never left
    property string problem: ""           // the `problem:` line: an error at config load
    property bool refused: false          // or the `refused:` line: programs would have been closed
    property bool switchDone: false
    property bool dismissed: false
    property string logPath: ""

    function roleOf(name) {
        const r = Rigs.byName(name);
        return r ? r.role : "";
    }

    readonly property var fromIdentity: RigIdentity.identityFor(root.fromName, root.roleOf(root.fromName))
    readonly property var toIdentity: RigIdentity.identityFor(root.target, root.roleOf(root.target))

    function lerpColor(c1, c2, t) {
        const a = Qt.color(c1), b = Qt.color(c2);
        return Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, 1);
    }

    function computeDirection(fromName, toName) {
        const list = Rigs.list;
        const i1 = list.findIndex(r => r.name === fromName);
        const i2 = list.findIndex(r => r.name === toName);
        if (i1 < 0 || i2 < 0 || i1 === i2)
            return 1;
        return i2 > i1 ? 1 : -1;
    }

    // What one missing thing looks like on screen: what is missing, what breaks,
    // how to fix it. All of it comes from a rig and is shown as plain text.
    function needText(n) {
        const head = n.kind === "libs" ? "libs " + n.value + ": " + n.detail : n.detail;
        return (n.fatal ? "! " : "  ") + head
            + (n.effect ? "\n    " + n.effect : "")
            + (n.how ? "\n    fix: " + n.how : "");
    }

    // Ask `rigger check` first. Anything unexpected from the check itself (no
    // output, not JSON, a crash) means: switch as before. The switch has its own
    // health stage, so a broken check never blocks anything and never lets a
    // fatal need through either.
    function select(name) {
        if (phase !== "picker" || asking || checking || quitting)
            return;
        root.target = name;
        checking = true;
        checkProc.command = ["sh", "-c", root.checkScript, "sh", Rigs.bin + "rigger", name];
        checkProc.running = true;
        checkCeiling.restart();
    }

    function checkDone(text) {
        if (!checking)
            return;
        checking = false;
        const nl = text.indexOf("\n");
        const code = nl < 0 ? -1 : parseInt(text.slice(0, nl));
        let needs = [];
        if (code === 1 || code === 2) {
            try {
                needs = JSON.parse(text.slice(nl + 1));
            } catch (e) {
                needs = [];
            }
        }
        // A clean check (exit 0) was just done here; running it again in the
        // switch would only add its time (~0.3 s for a rig with a check script)
        // to a desktop with no bar. Anything else: let the switch check itself.
        if (code === 0) {
            root.startSwitch(root.target, true);
            return;
        }
        if (!Array.isArray(needs) || needs.length === 0) {
            root.startSwitch(root.target, false);
            return;
        }
        root.askCode = code;
        root.askNeeds = needs;
        root.showPanel();
        root.asking = true;
    }

    // The picker opens under a pointer that may rest anywhere, so a card under it
    // gets a hover nobody meant, and Enter would go there and not to the marked
    // rig. Hover chooses only once the pointer has left the place it was first
    // seen at. In window coordinates: the cards slide in under a resting one.
    property var pointerRest: null
    property bool pointerMoved: false

    function hoverCard(index, at) {
        if (!root.pointerMoved) {
            if (root.pointerRest === null)
                root.pointerRest = at;
            if (Math.abs(at.x - root.pointerRest.x) < 1 && Math.abs(at.y - root.pointerRest.y) < 1)
                return;
            root.pointerMoved = true;
        }
        root.currentIndex = index;
    }

    function cancelAsk() {
        root.asking = false;
        // The picker is shown again, maybe under a pointer at rest.
        root.pointerRest = null;
        root.pointerMoved = false;
        root.askNeeds = [];
    }

    function launchSwitch(name, force) {
        // The switch runs COMPLETELY separately from us (execDetached, not
        // Process) — the overlay can die at any moment (Escape; pressing the bind
        // again sends us a pkill FROM OUTSIDE, which no QML handler can catch; our
        // own watchdog; or simply a crash), and the switch has to reach the end
        // regardless: by the time the overlay could die, the links are already
        // moved and the compositor reloaded, and a switch cut in half leaves a
        // desktop assembled from two rigs.
        // We read progress with a SEPARATE tail -F on a file — if we get killed,
        // only the tail dies and the switch never notices.
        const runtimeDir = Quickshell.env("XDG_RUNTIME_DIR") || "/tmp";
        const stamp = Date.now() + "-" + Math.floor(Math.random() * 1000000);
        root.logPath = runtimeDir + "/rigswitch-" + name + "-" + stamp + ".log";
        const rigger = Rigs.bin + "rigger";
        // "rm -f $1/rigswitch-*.log" — old logs from previous overlay runs (every
        // select() takes a new unique path and nobody cleaned the old ones up).
        // The pattern is tied to our prefix and to this exact runtimeDir ($1) — the
        // glob can't touch anything that isn't ours.
        // It goes BEFORE the ": > $2" below, so the freshly created file can't be
        // caught by the removal — it doesn't exist yet at rm time.
        // ": > $2" as the next step guarantees the file is created/empty before the
        // switch writes into it (and before our tail -F even gets a chance to start).
        // The values are positional ($1..$4), not pasted into the script: a rig name
        // with a quote or $(...) in it must not be parsed by the shell.
        Quickshell.execDetached(["sh", "-c", root.switchLaunchScript, "sh", runtimeDir, root.logPath, rigger, name, force ? "--force" : ""]);
    }

    function startSwitch(name, force) {
        if (phase !== "picker" || quitting)
            return;
        root.asking = false;
        const rig = Rigs.list.find(r => r.name === name);
        // The rig that is already on, the folder included (rig.current). The switch
        // refreshes it and its shell stays, so there is no new desktop to sweep in
        // and no new wallpaper to wait for.
        if (name === Rigs.active && rig && rig.current) {
            root.launchSwitch(name, force);
            root.fadeOutAndQuit();
            return;
        }
        root.showPanel();
        Palettes.frozen = true;
        root.fromName = Rigs.active;
        root.target = name;
        root.targetRelogin = rig ? rig.relogin : false;
        root.direction = root.computeDirection(root.fromName, root.target);
        root.stageState = {
            preflight: "pending", links: "pending", settings: "pending", animations: "pending",
            rules: "pending", reload: "pending", theme: "pending", daemons: "pending", hooks: "pending"
        };
        root.anyFailed = false;
        root.problem = "";
        root.refused = false;
        root.kept = false;
        root.switchDone = false;
        root.switchT0 = Date.now();
        root.transitionName = "sweep";
        root.transitionMs = 0;
        phase = "transition";

        // The Background surfaces before the switch, per output. The new rig's
        // wallpaper is whatever shows up there afterwards. Started before the
        // switch is launched below; hyprctl answers in milliseconds and the old
        // shell's wallpaper stays until the daemons stage, so the sample is the
        // old desktop's. Without an answer the overlay falls back to the stable
        // layer set alone.
        root.baseBg = ({});
        root.baseOk = false;
        root.wallSeen = ({});
        root.wallReady = false;
        baseProc.running = true;

        root.launchSwitch(name, force);

        // Which look to play. A separate short-lived process with the rig name as an
        // argument (never through a shell); the switch above does not wait for it.
        transitionProc.command = [Rigs.bin + "rigger", "transition", name];
        transitionProc.running = true;

        // -F (not -f): if our tail does start before the shell above manages to
        // create the file, -F waits and reopens instead of failing with an error.
        //
        // timeout 120 — a self-healing ceiling on the life of the TAIL, not the
        // switch. If we get killed from outside (pressing the bind again = pkill by
        // the `qs -c rigswitch` cmdline — the tail isn't matched by it, and
        // finishSwitch() doesn't get to run either), the tail would be orphaned and,
        // since -F never ends on EOF, would hang forever holding an inotify watch.
        // 120s covers the slowest stage with a wide margin (daemons: the old rig's
        // session.sh stop plus the new one's start) and still stays a hard ceiling
        // rather than another progress timer.
        tailProc.command = ["timeout", "120", "tail", "-n", "+1", "-F", root.logPath];
        tailProc.running = true;

        if (root.targetRelogin)
            safetyQuit.start();
        else
            watchdog.start();
    }

    function handleLogLine(line) {
        const trimmed = line.trim();
        const m = /^stage (\S+) (ok|warn|fail)$/.exec(trimmed);
        if (m) {
            const key = m[1], status = m[2];
            if (key in root.stageState) {
                const next = Object.assign({}, root.stageState);
                next[key] = status;
                root.stageState = next;
            }
            // A stage the overlay doesn't draw (health) can still fail the switch.
            if (status === "fail")
                root.anyFailed = true;
            return;
        }
        // `bare`: the rig starts nothing. `kept`: its programs never left; its shell
        // may still have died, and then there was no wallpaper before the switch.
        if (trimmed === "bare" || (trimmed === "kept" && root.baseOk
                && Object.values(root.baseBg).every(l => l.length > 0)))
            root.kept = true;
        const p = /^(problem|refused): (.*)$/.exec(trimmed);
        if (p) {
            // Both can come: what keeps the old rig on the screen matters more.
            if (!root.refused)
                root.problem = p[2];
            root.refused = root.refused || p[1] === "refused";
            return;
        }
        // Completion is detected by content, not by the process exiting (we don't
        // track it anymore): `active: <name>` is the last line of a successful
        // cmd_switch, and `relogin -> ...` is the only thing a cross-engine
        // transition prints before the session goes away on its own.
        // The rest of the switch's stdout/stderr (diagnostics) isn't our contract
        // and isn't shown raw in the UI.
        if (/^active: /.test(trimmed) || /^relogin -> /.test(trimmed))
            root.finishSwitch();
    }

    function finishSwitch() {
        if (root.switchDone)
            return;   // `active:` is guaranteed to be a single line, but better safe than sorry
        root.switchDone = true;
        root.noteTiming("overlay active " + (Date.now() - root.switchT0));
        tailProc.running = false;   // this is our disposable tail, not the switch itself — stopping it breaks nothing

        // An error at load is held long enough to be read. No waiting for a
        // shell: a config that did not load may never start one.
        if (root.problem !== "") {
            problemHold.start();
            return;
        }

        // A failure is held on screen for a moment and then dismissed: there is no
        // new shell coming, so there is nothing to wait for settling.
        if (root.anyFailed) {
            resultHold.start();
            return;
        }
        root.layersStable = 0;
        root.layersSeen = "";
        root.wallSeen = ({});
        root.lowSeen = ({});
        root.wallReady = false;
        layersPoll.start();
        settleCeiling.start();
    }

    Process {
        id: transitionProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: root.transitionAnswer(this.text)
        }
    }

    Process {
        id: checkProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: root.checkDone(this.text)
        }
    }

    // The check has its own 20 s limit; this only keeps the picker from waiting
    // for a process that never started.
    Timer { id: checkCeiling; interval: 25000; onTriggered: root.checkDone("") }

    Process {
        id: tailProc
        running: false
        stdout: SplitParser { onRead: line => root.handleLogLine(line) }
    }

    Timer {
        id: problemHold
        interval: root.refused ? 10000 : 4000   // there is a command to read
        onTriggered: root.fadeOutAndQuit("problem")
    }

    // Hold the result on screen so failures are SEEN instead of blinking past.
    Timer {
        id: resultHold
        interval: root.anyFailed ? 1800 : 700
        onTriggered: root.fadeOutAndQuit()
    }

    // When the new shell is up. NOT a progress timer: the reveal is finished by
    // the time this matters — this only decides when the overlay stops standing
    // in front of a desktop that has not arrived yet. Two conditions, both needed:
    //   - the new rig's wallpaper is on screen: every output that existed before
    //     the switch has a Background surface that was not there before it;
    //   - the layer set is stable: two equal non-empty samples in a row.
    // If the baseline could not be taken, only the second one counts.
    property string layersSeen: ""
    property int layersStable: 0
    property var baseBg: ({})        // output -> [address:pid] before the switch
    property bool baseOk: false
    property var wallSeen: ({})      // output -> ms (since switch start) a new surface was first seen
    property var lowSeen: ({})       // addr:pid -> ms this new surface was first seen
    property bool wallReady: false

    // "<output> <addr>:<pid> ..." per line -> { output: ["addr:pid", ...] }. Data from
    // hyprctl is only compared, never run.
    function parseBg(text) {
        const map = ({});
        text.split("\n").forEach(line => {
            const p = line.trim().split(/\s+/).filter(x => x !== "");
            if (p.length > 0)
                map[p[0]] = p.slice(1);
        });
        return map;
    }

    function maybeFade() {
        const stable = root.layersStable >= 2;
        if (root.baseOk && !root.kept) {
            if (stable && root.wallReady)
                root.fadeOutAndQuit("wallpaper");
        } else if (stable) {
            root.fadeOutAndQuit("stable");
        }
    }

    Process {
        id: baseProc
        command: [Rigs.bin + "riglayers", "--background"]
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                const map = root.parseBg(this.text);
                root.baseBg = map;
                root.baseOk = Object.keys(map).length > 0;
            }
        }
    }

    Process {
        id: bgProc
        command: [Rigs.bin + "riglayers", "--background"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (!root.baseOk || root.quitting)
                    return;
                const now = root.parseBg(this.text);
                const outs = Object.keys(root.baseBg);
                for (const o of outs) {
                    if (o in root.wallSeen)
                        continue;
                    const before = root.baseBg[o];
                    const fresh = (now[o] || []).filter(a => before.indexOf(a) === -1);
                    const ms = Date.now() - root.switchT0;
                    // One on the Bottom layer may be a clear window for widgets
                    // that came before the wallpaper: it counts after a second.
                    fresh.forEach(a => root.lowSeen[a] = root.lowSeen[a] || ms);
                    if (fresh.some(a => !a.endsWith(":bottom") || ms - root.lowSeen[a] >= 1000)) {
                        const next = Object.assign({}, root.wallSeen);
                        next[o] = ms;
                        root.wallSeen = next;
                        root.noteTiming("overlay wallpaper " + o.replace(/[^A-Za-z0-9._:@-]/g, "_") + " " + ms);
                    }
                }
                root.wallReady = outs.every(o => o in root.wallSeen);
                root.maybeFade();
            }
        }
    }

    Process {
        id: layersProc
        command: [Rigs.bin + "riglayers"]
        stdout: StdioCollector {
            onStreamFinished: {
                const now = this.text.trim();
                // No layers at all is an answer only from a rig that has no shell.
                if (now === root.layersSeen && (now !== "" || root.kept))
                    root.layersStable += 1;
                else
                    root.layersStable = 0;
                root.layersSeen = now;
                // Two consecutive equal samples 250 ms apart is the ~500 ms of
                // quiet that say the layers have settled.
                root.maybeFade();
            }
        }
    }

    Timer {
        id: layersPoll
        interval: 250
        repeat: true
        // Guarded: a probe that has not come back yet must not be started again.
        // hyprctl under load can take longer than the interval, and stacking runs
        // would both waste work and feed the comparison samples out of order.
        onTriggered: {
            if (!layersProc.running) layersProc.running = true;
            if (root.baseOk && !bgProc.running) bgProc.running = true;
        }
    }

    // The ceiling. A rig whose shell raises no layers at all must not leave the
    // overlay waiting forever.
    //
    // It starts at `active:`, the line after every stage has reported, and not at
    // the `daemons` stage: later by a fraction of a second, and it needs no second
    // clock. 8 s: a shell can take that long to
    // draw its wallpaper, and a rig that draws none ends here.
    Timer { id: settleCeiling; interval: 8000; onTriggered: root.fadeOutAndQuit("ceiling") }

    // A relogin cuts the hot switch off at the first stage — the session will go
    // away by itself, and this is a short backstop in case systemctl/hyprctl exit
    // didn't work.
    Timer { id: safetyQuit; interval: 5000; onTriggered: root.requestDismiss() }
    // A backstop for the hot switch: NOT a progress timer (that one is honest and
    // driven by content from the log) — just a ceiling saying "the overlay must not
    // hang forever" in case active:/relogin -> somehow never arrived (for example,
    // the tail couldn't open the file). It doesn't affect the switch at all — we no
    // longer hold it by the tail, so we're free to close at any moment.
    Timer { id: watchdog; interval: 20000; onTriggered: root.requestDismiss("watchdog") }

    // The switch is no longer our child (execDetached), so closing the overlay —
    // Escape, pressing the bind again (an external pkill), the watchdog — risks
    // nothing: there's no need to hide the window and wait anymore, we can just go.
    function requestDismiss(reason) {
        if (root.dismissed)
            return;
        root.dismissed = true;
        root.fadeOutAndQuit(reason || "dismiss");
    }

    property bool quitting: false
    function fadeOutAndQuit(reason) {
        if (quitting) return;
        quitting = true;
        if (root.switchT0 !== 0) {
            root.noteTiming("overlay fade " + (Date.now() - root.switchT0) + " " + (reason || "result"));
            // The layers it saw last: any character outside [A-Za-z0-9._:@-] becomes _,
            // names stay space-separated.
            const names = root.layersSeen.split(/\s+/).filter(n => n !== "").map(n => n.replace(/[^A-Za-z0-9._:@-]/g, "_"));
            root.noteTiming("overlay layers " + names.join(" "));
        }
        quitTimer.start();
    }

    // Fires Qt.quit() once every window's fade (bound to root.quitting on each
    // window's `surface`, below) has had time to finish. This has to be a plain
    // Timer owned by root rather than an animation root starts by id: Variants
    // turns each window into its own Component delegate, so a window's ids —
    // `quitAnim` included, before this became a Timer — live in a child
    // QQmlContext root can't see. A bare `quitAnim.start()` from here would be
    // an unqualified reference into that invisible scope, and throw instead of
    // running — which used to make Escape (and the watchdog, and everything
    // else funnelled through fadeOutAndQuit) unable to ever actually quit.
    Timer { id: quitTimer; interval: 300; onTriggered: Qt.quit() }

    // Selection state lives on root, not on any one window: with a window per
    // output (below), each PanelWindow would otherwise keep its own idea of
    // which rig is selected, and the keyboard handlers on one output would
    // move only that output's copy.
    property int currentIndex: 0

    // `rigger menu <rig>` (the settings window's Switch button) starts this shell
    // with RIGGER_SWITCH_TO set: once the rig list is in, do what Enter on that
    // card does, once. A name the list doesn't hold leaves the picker as it is.
    property string switchTo: Quickshell.env("RIGGER_SWITCH_TO") || ""
    property bool switchToHandled: false

    // The panel is not drawn until the colours of the rig that is on are known,
    // and doesn't change them afterwards. Known ones are there with the list of
    // rigs. A new wallpaper has to be read: past `colourWait` the panel opens
    // without an accent. `scanWait` is for a scan that never answers.
    property bool coloured: false
    function showPanel() {
        if (root.coloured || root.quitting)
            return;
        Tokens.hold();
        root.coloured = true;
    }
    function showIfColoured() {
        if (Tokens.activeRig !== "" && Palettes.byRig[Tokens.activeRig])
            root.showPanel();
    }
    Timer { id: colourWait; interval: 200; onTriggered: root.showPanel() }
    Timer { id: scanWait; interval: 3000; running: true; onTriggered: root.showPanel() }
    Connections {
        target: Palettes
        function onByRigChanged() { root.showIfColoured(); }
    }
    Connections {
        target: Tokens
        function onActiveRigChanged() { root.showIfColoured(); }
    }

    Connections {
        target: Rigs
        function onAnsweredChanged() { if (!root.coloured) colourWait.start(); }
        function onListChanged() {
            const i = Rigs.list.findIndex(r => r.active);
            if (i >= 0) root.currentIndex = i;
            if (root.switchTo !== "" && !root.switchToHandled && Rigs.list.length > 0) {
                root.switchToHandled = true;
                const j = Rigs.list.findIndex(r => r.name === root.switchTo);
                if (j >= 0) {
                    root.currentIndex = j;
                    root.select(root.switchTo);
                }
            }
        }
    }

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: win
            required property var modelData
            screen: win.modelData
            // The name is what bin/rigframe used for the file, and the two
            // enumerations have no reason to agree on order — match by name.
            readonly property string outputName: win.modelData.name

            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "rigswitch"
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
            color: "#00000000"

            // Behind the scrim and everything else: the transition itself.
            Reveal {
                id: reveal
                anchors.fill: parent
                visible: root.phase === "transition"
                settling: root.quitting
                name: root.transitionName
                expectedMs: root.transitionMs
                startedAt: root.switchT0
                stageState: root.stageState
                stageOrder: root.stageOrder
                finished: root.switchDone && !root.anyFailed && !root.targetRelogin
                output: win.outputName
                wallpaper: {
                    const r = Rigs.byName(root.target);
                    return r ? r.wallpaper : "";
                }
                style: root.toIdentity.style
                direction: root.direction
                accent: root.toIdentity.accent
                relogin: root.targetRelogin
                failed: root.anyFailed
                // A sibling of `surface`, so its opacity is not carried along by
                // surface's own fade (opacity does not propagate across siblings) —
                // it needs the exact same fade-out or the boundary is the last
                // thing left on screen, bare and unscrimmed, for the final 300ms.
                opacity: root.quitting ? 0 : 1
                Behavior on opacity { NumberAnimation { duration: 300 } }
            }

            Rectangle {
                id: surface
                anchors.fill: parent
                // a translucent scrim — the desktop blur comes from a hyprland layer_rule
                // 0.55 over the desktop while you are choosing; thinner during the
                // transition, where the point is to see the desktop being replaced.
                // Thinner only when there IS a photograph being swept away, though:
                // with no frame the reveal draws nothing, so the scrim stays at its
                // full strength and the transition is today's translucent look over
                // the live desktop, which is what a machine without grim gets.
                color: Qt.rgba(0.03, 0.06, 0.06,
                               root.phase === "transition" && reveal.covered ? 0
                               : root.phase === "transition" && root.anyFailed ? 0.55
                               : root.phase === "transition" && reveal.framePresent ? 0.25 : 0.55)
                Behavior on color { ColorAnimation { duration: Tokens.durEffects } }
                // Fades this window out in step with every other output when root
                // asks all of them to quit (root.quitTimer then fires Qt.quit() once,
                // after the fade). Driven by the shared flag rather than an animation
                // started by id from root: this window's own ids aren't reachable from
                // outside its Variants delegate.
                opacity: root.quitting ? 0 : 1
                Behavior on opacity { NumberAnimation { duration: 300 } }
                focus: true
                Keys.onEscapePressed: root.asking ? root.cancelAsk() : root.requestDismiss()
                Keys.onUpPressed: if (root.phase === "picker" && !root.asking) root.currentIndex = Math.max(0, root.currentIndex - 1)
                Keys.onDownPressed: if (root.phase === "picker" && !root.asking) root.currentIndex = Math.min(Rigs.list.length - 1, root.currentIndex + 1)
                Keys.onReturnPressed: {
                    if (root.asking) {
                        if (root.askCode === 1)
                            root.startSwitch(root.target, true);
                    } else if (root.phase === "picker" && root.coloured && Rigs.list.length) {
                        root.select(Rigs.list[root.currentIndex].name);
                    }
                }

                // ── Phase 1: the framed-panel picker ──
                Rectangle {
                    id: panel
                    anchors.centerIn: parent
                    visible: opacity > 0 && root.coloured
                    opacity: root.phase === "picker" && !root.asking ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: Tokens.durEffects; easing.type: Easing.BezierSpline; easing.bezierCurve: Tokens.effectsCurve } }
                    width: pickerCol.width + 40
                    height: pickerCol.height + 40
                    radius: Tokens.radPanel
                    color: Qt.rgba(Qt.color(Tokens.c.surfaceContainerLow).r,
                                   Qt.color(Tokens.c.surfaceContainerLow).g,
                                   Qt.color(Tokens.c.surfaceContainerLow).b, 0.85)
                    border.width: 1.5
                    border.color: Tokens.c.outline

                    Column {
                        id: pickerCol
                        anchors.centerIn: parent
                        spacing: 9

                        Row {
                            anchors.horizontalCenter: parent.horizontalCenter
                            spacing: 6
                            bottomPadding: 5
                            // rigger's own mark, in its own colours over any rig
                            Image {
                                anchors.verticalCenter: title.verticalCenter
                                visible: status === Image.Ready
                                source: Qt.resolvedUrl("rigger.svg")
                                width: 16; height: 16
                                sourceSize: Qt.size(64, 64)
                                smooth: true
                                mipmap: true
                            }
                            Text {
                                id: title
                                text: "RIGGER"
                                color: Tokens.c.primary
                                font.pixelSize: 11
                                font.weight: Font.Bold
                                font.letterSpacing: 2
                            }
                        }

                        Repeater {
                            model: root.coloured ? Rigs.list : []
                            RigCard {
                                id: card
                                required property int index
                                required property var modelData
                                rig: modelData
                                current: index === root.currentIndex
                                onHovered: at => root.hoverCard(index, at)
                                onActivated: { root.currentIndex = index; root.select(rig.name); }

                                // staggered entrance: from below + fade, delayed by index
                                opacity: 0
                                transform: Translate { id: tr; y: 12 }
                                Component.onCompleted: entrance.start()
                                ParallelAnimation {
                                    id: entrance
                                    PauseAnimation { duration: card.index * 40 }
                                    NumberAnimation { target: card; property: "opacity"; to: 1; duration: Tokens.durDecel; easing.type: Easing.BezierSpline; easing.bezierCurve: Tokens.decelCurve }
                                    NumberAnimation { target: tr; property: "y"; to: 0; duration: Tokens.durDecel; easing.type: Easing.BezierSpline; easing.bezierCurve: Tokens.decelCurve }
                                }
                            }
                        }
                    }
                }

                // ── The question: this rig is missing something ──
                Rectangle {
                    anchors.centerIn: parent
                    visible: root.asking
                    width: 560
                    height: askCol.height + 40
                    radius: Tokens.radPanel
                    color: Qt.rgba(Qt.color(Tokens.c.surfaceContainerLow).r,
                                   Qt.color(Tokens.c.surfaceContainerLow).g,
                                   Qt.color(Tokens.c.surfaceContainerLow).b, 0.85)
                    border.width: 1.5
                    border.color: Tokens.c.outline

                    Column {
                        id: askCol
                        anchors.centerIn: parent
                        width: parent.width - 40
                        spacing: 9

                        Text {
                            text: root.target + " is missing something"
                            color: Tokens.c.primary
                            font.pixelSize: 14
                            font.weight: Font.Bold
                        }
                        Repeater {
                            model: root.asking ? root.askNeeds : []
                            Text {
                                required property var modelData
                                width: askCol.width
                                text: root.needText(modelData)
                                textFormat: Text.PlainText
                                wrapMode: Text.Wrap
                                color: Tokens.c.onSurface
                                font.pixelSize: 12
                            }
                        }
                        Text {
                            text: root.askCode === 1 ? "Enter: switch anyway · Esc: stay" : "Esc: stay"
                            color: Tokens.c.onSurface
                            opacity: 0.7
                            font.pixelSize: 11
                            topPadding: 6
                        }
                    }
                }

                // ── The config loaded with an error ──
                Rectangle {
                    anchors.centerIn: parent
                    visible: root.phase === "transition" && root.switchDone && root.problem !== ""
                    width: 560
                    height: problemCol.height + 40
                    radius: Tokens.radPanel
                    color: Qt.rgba(Qt.color(Tokens.c.surfaceContainerLow).r,
                                   Qt.color(Tokens.c.surfaceContainerLow).g,
                                   Qt.color(Tokens.c.surfaceContainerLow).b, 0.95)
                    border.width: 1.5
                    border.color: Tokens.c.outline

                    Column {
                        id: problemCol
                        anchors.centerIn: parent
                        width: parent.width - 40
                        spacing: 9

                        Text {
                            width: parent.width
                            text: root.refused ? "Your programs would have been closed"
                                               : "The config had an error while loading"
                            wrapMode: Text.Wrap
                            color: Tokens.c.primary
                            font.pixelSize: 14
                            font.weight: Font.Bold
                        }
                        // It quotes the rig: plain text only.
                        Text {
                            width: parent.width
                            text: root.problem
                            textFormat: Text.PlainText
                            wrapMode: Text.Wrap
                            color: Tokens.c.onSurface
                            font.pixelSize: 12
                        }
                    }
                }

                // ── Phase 2: the target rig assembling itself, stage by stage ──
                Item {
                    id: splash
                    anchors.fill: parent
                    visible: opacity > 0
                    // Hidden while the new wallpaper holds: the wallpaper is the show.
                    // Out of the way of the words about an error, too.
                    opacity: root.phase === "transition" && !reveal.covered
                             && !(root.switchDone && root.problem !== "") ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: Tokens.durEffects; easing.type: Easing.BezierSpline; easing.bezierCurve: Tokens.effectsCurve } }

                    Column {
                        anchors.centerIn: parent
                        spacing: 20
                        scale: root.phase === "transition" ? 1 : 0.9
                        Behavior on scale { NumberAnimation { duration: Tokens.durSpring; easing.type: Easing.BezierSpline; easing.bezierCurve: Tokens.springCurve } }

                        // the rig's logo on a dark plate; the border is recolored live
                        // by the fraction of stages that actually arrived — from the
                        // source rig's accent to the target's, not instantly (honest progress)
                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 88; height: 88; radius: Tokens.radPanel
                            color: Tokens.c.surfaceContainerLow
                            border.width: 1.5
                            // Reads the boundary's own progress rather than recomputing from
                            // stageState: reveal.progress is capped at the first failed stage, so a
                            // second count that just tallied non-pending stages would keep climbing
                            // past a failure while the boundary stopped — the same disagreement
                            // between two indicators of one thing that the 220x3 bar used to have
                            // against the chips, before it was deleted.
                            // It is progress and not landed/total because those two part company
                            // on a relogin: the boundary takes its one fixed step while `landed`
                            // goes on counting whatever reported, and the plate would then race
                            // ahead of the seam it is supposed to agree with.
                            border.color: root.lerpColor(root.fromIdentity.accent, root.toIdentity.accent,
                                                          reveal.progress)
                            Behavior on border.color { ColorAnimation { duration: Tokens.durEffects } }

                            Image {
                                id: splashLogo
                                anchors.centerIn: parent
                                width: 52; height: 52
                                // The logo comes from the rig itself through Rigs, not from
                                // a file name in the switcher's directory.
                                source: {
                                    for (const r of Rigs.list)
                                        if (r.name === root.target && r.logo)
                                            return "file://" + r.logo;
                                    return "";
                                }
                                visible: status === Image.Ready
                                fillMode: Image.PreserveAspectFit
                                sourceSize.height: 104
                            }
                            Text {
                                anchors.centerIn: parent
                                visible: splashLogo.status !== Image.Ready
                                text: root.target.charAt(0).toUpperCase()
                                color: Tokens.c.onSurface
                                font.pixelSize: 40; font.bold: true
                            }
                        }
                        // The rig's name only. The role ("work"/"third") and a worded
                        // status were removed on purpose: the transition should read as
                        // a picture, not as captions to one.
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: root.target
                            color: Tokens.c.onSurface
                            font.pixelSize: 34; font.weight: Font.Bold
                        }
                    }
                }
            }
        }
    }
}
