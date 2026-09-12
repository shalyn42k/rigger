import QtQuick

// The visual "assembly" of a rig from switch stages. One chip = one rigger
// stage (stage <name> ok|fail on stdout, see bin/rigger cmd_switch).
//
// The chips deliberately carry no labels: the technical stage names say nothing
// to someone who is just switching rigs, and the transition should read as
// movement. What exactly arrived is visible in the terminal, if you run the
// switch from there.
// A chip comes alive ONLY when shell.qml actually received its line — there are
// no blind timers here, the whole animation is driven by stageState.
//
// The layout and the entrance direction depend on the (from, to) pair:
//   style     — the TARGET rig's handwriting (RigIdentity.identityFor), which
//               decides the layout shape (grid/serpentine/drift) and the entrance
//               curve and duration
//   direction — the sign of the difference between the source and target
//               positions in Rigs.list: the chips always "fly in" from one side
//               on a switch A→B and from the opposite one on B→A, and that's what
//               makes a pair distinct
Item {
    id: root
    property var stageState: ({})   // { links: "pending"|"ok"|"fail", ... }
    property var stageOrder: []
    property string style: "drift"
    property color accent: Tokens.c.primary
    property int direction: 1
    // relogin: there will be almost no real stages (a cross-engine transition is
    // cut off at the very first symlink) — the placeholder chips are dimmed so
    // they don't lie about being "almost done"
    property bool relogin: false

    readonly property int landedCount: root.stageOrder.filter(k => root.stageState[k] !== "pending").length

    implicitWidth: cluster.width
    implicitHeight: cluster.height

    function layout() {
        const n = root.stageOrder.length || 1;
        const slots = [];
        for (let i = 0; i < n; i++) {
            if (root.style === "grid") {
                const col = i % 3, row = Math.floor(i / 3);
                slots.push({ x: (col - 1) * 58, y: (row - 0.5) * 30, rot: 0 });
            } else if (root.style === "serpentine") {
                const t = i - (n - 1) / 2;
                slots.push({ x: t * 40, y: Math.sin(i * 1.15) * 22, rot: Math.sin(i * 1.15) * 12 });
            } else {
                slots.push({ x: 0, y: (i - (n - 1) / 2) * 24, rot: 0 });
            }
        }
        return slots;
    }
    readonly property var slots: root.layout()

    readonly property var styleMotion: root.style === "grid"
        ? ({ dur: Tokens.durDecel, curve: Tokens.decelCurve, travel: 76 })
        : root.style === "serpentine"
            ? ({ dur: Tokens.durSpring, curve: Tokens.springCurve, travel: 132 })
            : ({ dur: Tokens.durDrift, curve: Tokens.effectsCurve, travel: 46 })

    Item {
        id: cluster
        anchors.centerIn: parent
        width: 220
        height: 110

        // ── The frame ────────────────────────────────────────────────────
        // The link between neighbouring chips: it grows once the SECOND of the
        // pair has arrived. Without it the stages just appear one by one and read
        // as a list; with it you can see the rig actually assembling — the parts
        // screw into each other in the order rigger applies them.
        //
        // Drawn UNDER the chips (declared earlier), so the line goes beneath them
        // rather than crossing out the labels.
        Repeater {
            model: Math.max(0, root.stageOrder.length - 1)
            delegate: Rectangle {
                id: link
                required property int index

                readonly property var a: root.slots[index] || ({ x: 0, y: 0 })
                readonly property var b: root.slots[index + 1] || ({ x: 0, y: 0 })
                readonly property real dx: b.x - a.x
                readonly property real dy: b.y - a.y
                readonly property real len: Math.sqrt(dx * dx + dy * dy)

                // A link counts as made only when BOTH of its ends are in place.
                readonly property bool joined:
                    root.stageState[root.stageOrder[index]] !== undefined &&
                    root.stageState[root.stageOrder[index]] !== "pending" &&
                    root.stageState[root.stageOrder[index + 1]] !== undefined &&
                    root.stageState[root.stageOrder[index + 1]] !== "pending"

                property real grown: joined ? 1 : 0
                Behavior on grown {
                    NumberAnimation {
                        duration: root.styleMotion.dur
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: root.styleMotion.curve
                    }
                }

                width: link.len * link.grown
                height: 2
                radius: 1
                antialiasing: true
                // The growth point is the end of the chip that's already there, so
                // the line stretches FROM it towards the next one instead of
                // appearing from its middle.
                x: cluster.width / 2 + link.a.x
                y: cluster.height / 2 + link.a.y - height / 2
                transformOrigin: Item.Left
                rotation: Math.atan2(link.dy, link.dx) * 180 / Math.PI

                color: root.accent
                opacity: root.relogin ? 0.10 : 0.30 * link.grown
            }
        }

        Repeater {
            model: root.stageOrder
            delegate: Item {
                id: chip
                required property int index
                required property string modelData
                readonly property string key: modelData
                readonly property string status: root.stageState[key] || "pending"
                readonly property var slot: root.slots[index] || ({ x: 0, y: 0, rot: 0 })
                property real shakeOffset: 0

                width: 46
                height: 14
                x: cluster.width / 2 + slot.x - width / 2 + shakeOffset
                y: cluster.height / 2 + slot.y - height / 2

                property real landed: status !== "pending" ? 1 : 0
                Behavior on landed {
                    NumberAnimation { duration: root.styleMotion.dur; easing.type: Easing.BezierSpline; easing.bezierCurve: root.styleMotion.curve }
                }

                opacity: root.relogin ? (chip.status !== "pending" ? 1 : 0.22)
                                       : (0.2 + 0.8 * chip.landed)
                scale: 0.86 + 0.14 * chip.landed
                rotation: chip.slot.rot + (1 - chip.landed) * root.direction * (root.style === "serpentine" ? 24 : 9)
                transform: Translate { x: (1 - chip.landed) * root.direction * root.styleMotion.travel }

                // The shake fires on the status actually changing (once), not
                // through a binding on running: the same binding, after the
                // animation stops itself, can behave unpredictably (the engine
                // writes running=false, and with an active binding it isn't obvious
                // how that ends). onStatusChanged is an unambiguous one-time trigger.
                onStatusChanged: if (status === "fail") shakeAnim.start();
                SequentialAnimation {
                    id: shakeAnim
                    running: false
                    NumberAnimation { target: chip; property: "shakeOffset"; from: 0; to: -5; duration: 55 }
                    NumberAnimation { target: chip; property: "shakeOffset"; from: -5; to: 5; duration: 90 }
                    NumberAnimation { target: chip; property: "shakeOffset"; from: 5; to: 0; duration: 55 }
                }

                Rectangle {
                    anchors.fill: parent
                    radius: Tokens.radMedium
                    color: chip.status === "fail" ? Tokens.c.errorContainer
                         : chip.status === "ok"   ? Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.22)
                                                   : "transparent"
                    border.width: chip.status === "pending" ? 1 : 1.5
                    border.color: chip.status === "fail" ? Tokens.c.errorContainer
                                : chip.status === "ok"   ? root.accent
                                                          : Tokens.c.outlineVariant
                    Behavior on color { ColorAnimation { duration: Tokens.durEffects } }
                    Behavior on border.color { ColorAnimation { duration: Tokens.durEffects } }

                }
            }
        }
    }
}
