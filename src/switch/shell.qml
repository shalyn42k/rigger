pragma ComponentBehavior: Bound

import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick

ShellRoot {
    id: root

    // switch-launch-script: begin (tests/switch_launch_test.sh reads this line)
    readonly property string switchLaunchScript: 'rm -f "$1"/rigswitch-*.log; : > "$2"; exec "$3" switch "$4" ${5:+"$5"} > "$2" 2>&1'
    // switch-launch-script: end

    readonly property string timingScript: 'printf "%s\\n" "$2" >> "$1/last-switch" 2>/dev/null; exit 0'
    property double switchT0: 0

    function noteTiming(text) {
        if (root.switchT0 === 0)
            return;
        const state = Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state");
        Quickshell.execDetached(["sh", "-c", root.timingScript, "sh", state + "/rigger", text]);
    }

    readonly property string checkScript: 'out=$(timeout 20 "$1" check "$2" --json 2>/dev/null); printf "%s\\n%s\\n" "$?" "$out"'
    property bool checking: false
    property bool asking: false
    property int askCode: 0
    property var askNeeds: []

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

    property string phase: "picker"
    property string target: ""
    property string fromName: ""
    property bool targetRelogin: false
    property int direction: 1

    readonly property var stageOrder: ["preflight", "links", "settings", "animations", "rules", "reload", "theme", "daemons", "hooks"]
    property var stageState: ({
        preflight: "pending", links: "pending", settings: "pending", animations: "pending",
        rules: "pending", reload: "pending", theme: "pending", daemons: "pending", hooks: "pending"
    })
    property bool anyFailed: false
    property bool kept: false
    property string problem: ""
    property bool refused: false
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

    function needText(n) {
        const head = n.kind === "libs" ? "libs " + n.value + ": " + n.detail : n.detail;
        return (n.fatal ? "! " : "  ") + head
            + (n.effect ? "\n    " + n.effect : "")
            + (n.how ? "\n    fix: " + n.how : "");
    }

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
        root.pointerRest = null;
        root.pointerMoved = false;
        root.askNeeds = [];
    }

    function launchSwitch(name, force) {
        const runtimeDir = Quickshell.env("XDG_RUNTIME_DIR") || "/tmp";
        const stamp = Date.now() + "-" + Math.floor(Math.random() * 1000000);
        root.logPath = runtimeDir + "/rigswitch-" + name + "-" + stamp + ".log";
        const rigger = Rigs.bin + "rigger";
        Quickshell.execDetached(["sh", "-c", root.switchLaunchScript, "sh", runtimeDir, root.logPath, rigger, name, force ? "--force" : ""]);
    }

    function startSwitch(name, force) {
        if (phase !== "picker" || quitting)
            return;
        root.asking = false;
        const rig = Rigs.list.find(r => r.name === name);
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

        root.baseBg = ({});
        root.baseOk = false;
        root.wallSeen = ({});
        root.wallReady = false;
        baseProc.running = true;

        root.launchSwitch(name, force);

        transitionProc.command = [Rigs.bin + "rigger", "transition", name];
        transitionProc.running = true;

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
            if (status === "fail")
                root.anyFailed = true;
            return;
        }
        if (trimmed === "bare" || (trimmed === "kept" && root.baseOk
                && Object.values(root.baseBg).every(l => l.length > 0)))
            root.kept = true;
        const p = /^(problem|refused): (.*)$/.exec(trimmed);
        if (p) {
            if (!root.refused)
                root.problem = p[2];
            root.refused = root.refused || p[1] === "refused";
            return;
        }
        if (/^active: /.test(trimmed))
            root.finishSwitch();
    }

    function finishSwitch() {
        if (root.switchDone)
            return;
        root.switchDone = true;
        root.noteTiming("overlay active " + (Date.now() - root.switchT0));
        tailProc.running = false;

        if (root.problem !== "") {
            problemHold.start();
            return;
        }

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

    Timer { id: checkCeiling; interval: 25000; onTriggered: root.checkDone("") }

    Process {
        id: tailProc
        running: false
        stdout: SplitParser { onRead: line => root.handleLogLine(line) }
    }

    Timer {
        id: problemHold
        interval: root.refused ? 10000 : 4000
        onTriggered: root.fadeOutAndQuit("problem")
    }

    Timer {
        id: resultHold
        interval: root.anyFailed ? 1800 : 700
        onTriggered: root.fadeOutAndQuit()
    }

    property string layersSeen: ""
    property int layersStable: 0
    property var baseBg: ({})
    property bool baseOk: false
    property var wallSeen: ({})
    property var lowSeen: ({})
    property bool wallReady: false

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
                if (now === root.layersSeen && (now !== "" || root.kept))
                    root.layersStable += 1;
                else
                    root.layersStable = 0;
                root.layersSeen = now;
                root.maybeFade();
            }
        }
    }

    Timer {
        id: layersPoll
        interval: 250
        repeat: true
        onTriggered: {
            if (!layersProc.running) layersProc.running = true;
            if (root.baseOk && !bgProc.running) bgProc.running = true;
        }
    }

    Timer { id: settleCeiling; interval: 8000; onTriggered: root.fadeOutAndQuit("ceiling") }

    Timer { id: safetyQuit; interval: 5000; onTriggered: root.requestDismiss() }
    Timer { id: watchdog; interval: 20000; onTriggered: root.requestDismiss("watchdog") }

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
            const names = root.layersSeen.split(/\s+/).filter(n => n !== "").map(n => n.replace(/[^A-Za-z0-9._:@-]/g, "_"));
            root.noteTiming("overlay layers " + names.join(" "));
        }
        quitTimer.start();
    }

    Timer { id: quitTimer; interval: 300; onTriggered: Qt.quit() }

    property int currentIndex: 0

    property string switchTo: Quickshell.env("RIGGER_SWITCH_TO") || ""
    property bool switchToHandled: false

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
    Timer { interval: 3000; running: true; onTriggered: root.showPanel() }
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
            readonly property string outputName: win.modelData.name

            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "rigswitch"
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
            color: "#00000000"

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
                opacity: root.quitting ? 0 : 1
                Behavior on opacity { NumberAnimation { duration: 300 } }
            }

            Rectangle {
                id: surface
                anchors.fill: parent
                color: Qt.rgba(0.03, 0.06, 0.06,
                               root.phase === "transition" && reveal.covered ? 0
                               : root.phase === "transition" && root.anyFailed ? 0.55
                               : root.phase === "transition" && reveal.framePresent ? 0.25 : 0.55)
                Behavior on color { ColorAnimation { duration: Tokens.durEffects } }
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

                Rectangle {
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

                Item {
                    anchors.fill: parent
                    visible: opacity > 0
                    opacity: root.phase === "transition" && !reveal.covered
                             && !(root.switchDone && root.problem !== "") ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: Tokens.durEffects; easing.type: Easing.BezierSpline; easing.bezierCurve: Tokens.effectsCurve } }

                    Column {
                        anchors.centerIn: parent
                        spacing: 20
                        scale: root.phase === "transition" ? 1 : 0.9
                        Behavior on scale { NumberAnimation { duration: Tokens.durSpring; easing.type: Easing.BezierSpline; easing.bezierCurve: Tokens.springCurve } }

                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 88; height: 88; radius: Tokens.radPanel
                            color: Tokens.c.surfaceContainerLow
                            border.width: 1.5
                            border.color: root.lerpColor(root.fromIdentity.accent, root.toIdentity.accent,
                                                          reveal.progress)
                            Behavior on border.color { ColorAnimation { duration: Tokens.durEffects } }

                            Image {
                                id: splashLogo
                                anchors.centerIn: parent
                                width: 52; height: 52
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
