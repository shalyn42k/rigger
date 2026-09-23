import Quickshell
import Quickshell.Wayland
import QtQuick

// kbm — the keybinds reference across all rigs.
//
// A separate surface rather than a screen inside the switcher: the switcher's
// model is "press, hold, release", while this one needs keyboard focus and
// search. Gluing two windows into one file would bloat the switcher's shell.qml,
// which is already 21 KB.
//
// The design language is taken from the switcher wholesale — tokens, curves,
// durations. Two windows of one project shouldn't look like two projects.
//
// This file is the WINDOW: the layer, the backdrop, the panel and the lines that
// report an edit. What the window shows lives in its own pane — see BindsPane.
//
// Spec: docs/design/2026-09-04-cross-rig-binds-reference-design.md
ShellRoot {
    id: root

    // Which pane is showing: "binds", "rigs" or "health". The sidebar sets it.
    property string pane: "binds"

    // How far into the opening animation a given sidebar entry is, 0 to 1.
    //
    // serpantinum staggers twelve tabs by `idx * 0.04`. We have three, and at
    // that spacing the stagger is not visible at all — the whole point is that
    // the window ASSEMBLES rather than appears, which is the same handwriting
    // the switcher uses when a rig comes up. 0.12 over a durSpring run is what
    // three entries need; it is a number to judge on screen, not a constant to
    // defend.
    //
    // The last entry starts at 0.24 and is fully arrived at 0.79, comfortably
    // inside the run. Widen the stagger and that sum is what has to be redone:
    // push start + 0.55 past 1.0 and an entry stays dim forever.
    property real intro: 0.0

    function entryProgress(i) {
        if (root.intro >= 1.0) return 1.0;
        const start = i * 0.12;
        const p = Math.max(0.0, Math.min(1.0, (root.intro - start) / 0.55));
        // OutQuart: arrives fast and settles, matching the OutQuint the
        // highlight and the press use without being the same curve twice.
        return 1.0 - Math.pow(1.0 - p, 4);
    }


    // Ctrl, not a plain digit: the search field has focus by default and owns
    // every bare key. Shortcut rather than a Keys handler because the pane
    // switch has to work from panes that have nothing focusable in them.
    Shortcut { sequences: ["Ctrl+1"]; onActivated: root.pane = "binds" }
    Shortcut { sequences: ["Ctrl+2"]; onActivated: root.pane = "rigs" }
    Shortcut { sequences: ["Ctrl+3"]; onActivated: root.pane = "health" }

    // Escape closes the surface from the panes that have no key handler of their
    // own. Disabled on binds, where Escape first cancels a pick — BindsPane
    // handles it there, and a Shortcut would take the key before it could.
    Shortcut {
        sequences: ["Escape"]
        enabled: root.pane !== "binds"
        onActivated: Qt.quit()
    }

    // Hiding a pane does NOT take the keyboard away from the field inside it —
    // measured on Qt 6.11.2, see BindsPane.active. So leaving binds moves focus
    // off it by hand, and coming back puts it on the search field again.
    onPaneChanged: {
        if (root.pane === "binds")
            binds.focusSearch();
        else
            panel.forceActiveFocus();
    }

    PanelWindow {
        id: win
        visible: true
        color: "transparent"

        anchors { top: true; bottom: true; left: true; right: true }
        // A sticky window with focus: without it typing goes to the window below
        // and search doesn't work.
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

        // A click outside the panel closes it — but WITHOUT dimming the screen.
        //
        // A gray fill over everything read as "something foreign showed up": the
        // reference window covered the desktop instead of lying on top of it. A
        // transparent area gives the same mouse behavior without that.
        MouseArea {
            anchors.fill: parent
            onClicked: Qt.quit()
        }

        Rectangle {
            id: panel
            anchors.centerIn: parent
            width: Math.min(parent.width - 120, 860)
            height: Math.min(parent.height - 120, 720)
            radius: Tokens.radPanel
            color: Tokens.c.surface
            border.color: Tokens.c.outlineVariant
            border.width: 1

            // The panel swallows clicks: without this, a click on its empty space
            // fell through to the backdrop and closed the window.
            MouseArea {
                anchors.fill: parent
                onClicked: binds.focusSearch()
            }

            // The panel fades in where it is, without sliding down from above:
            // vertical movement was exactly what read as "something showed up".
            opacity: 0
            Component.onCompleted: {
                opacity = 1;
                introAnim.start();
            }

            // It grows the last 5% into place while it fades. Still not a
            // slide — a scale has no direction, which is the whole reason it is
            // allowed where a downward slide was not.
            scale: 0.95 + (0.05 * root.intro)

            // Driving `root.intro` from here rather than from ShellRoot: this
            // file is the one component the offscreen load harness cannot check
            // (PanelWindow and the WlrLayershell attached properties need the
            // plugin), so whether ShellRoot's default property would accept a
            // non-visual child is a question nothing here can answer. A
            // Rectangle's certainly does.
            NumberAnimation {
                id: introAnim
                target: root
                property: "intro"
                from: 0.0
                to: 1.0
                duration: Tokens.durSpring
                easing.type: Easing.OutQuint
            }
            Behavior on opacity {
                NumberAnimation {
                    duration: Tokens.durEffects
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Tokens.effectsCurve
                }
            }

            // The sidebar first, then whichever pane is current.
            Row {
                anchors.fill: parent
                anchors.margins: 22
                spacing: 18

                // The sidebar: one highlight, three entries, and nothing else
                // deciding what the selection looks like.
                //
                // 190, not serpantinum's 260. Their popup is far wider than
                // ours. At this panel's 860 cap, less its 22 margins and the 18
                // between sidebar and pane, there are 816 to divide: 260 would
                // leave the binds table 538, and that table is already the
                // widest thing in here. 190 leaves it 608, thirty less than the
                // 638 it had.
                Item {
                    id: sidebar
                    width: 190
                    height: parent.height

                    // The sidebar comes in from the left, and its entries come
                    // in after it, each on its own delay. Both are driven by the
                    // one `intro` value, so they cannot drift apart.
                    opacity: root.intro
                    transform: Translate { x: -30 * (1.0 - root.intro) }

                    // The selection TRAVELS. One rectangle, told where the
                    // current entry is, animating there — rather than one fill
                    // appearing while another disappears, which is what the
                    // entries did before and what read as the selection
                    // blinking from place to place.
                    //
                    // Positioned off the entry items themselves rather than off
                    // an index times a row height: the two would have to be kept
                    // in step by hand, and the first spacing change would break
                    // it silently.
                    //
                    // Those y values are the entries' own, inside `entries`, and
                    // are used here as if they were the sidebar's. That holds
                    // only while `entries` sits at y 0, which it does — it has
                    // no anchors and a Column defaults to (0, 0). Give that
                    // Column a y or an anchor and this has to add `entries.y`.
                    Rectangle {
                        id: highlight
                        z: 0

                        // Typed as the component, not as Item: the opacity below
                        // reads `progress`, which only a SidebarEntry has, and
                        // qmllint refuses the loose type outright.
                        readonly property SidebarEntry target: root.pane === "rigs" ? eRigs
                                                             : root.pane === "health" ? eHealth
                                                             : eBinds

                        x: 0
                        width: sidebar.width
                        y: highlight.target.y
                        height: highlight.target.height
                        radius: Tokens.radRow
                        color: Tokens.c.secondaryContainer
                        border.width: 1
                        border.color: Tokens.c.primary
                        opacity: highlight.target.progress

                        Behavior on y {
                            NumberAnimation { duration: Tokens.durMove; easing.type: Easing.OutQuint }
                        }
                        Behavior on height {
                            NumberAnimation { duration: Tokens.durMove; easing.type: Easing.OutQuint }
                        }
                    }

                    // z on the column, not on each entry: the entries are the
                    // column's children, so their z orders them against each
                    // other, not against the highlight. The column is the
                    // highlight's sibling and is what has to sit above it.
                    Column {
                        id: entries
                        z: 1
                        width: parent.width
                        spacing: 8

                        SidebarEntry {
                            id: eBinds
                            width: parent.width
                            label: "binds"
                            shortcut: "ctrl+1"
                            icon: Icons.binds
                            current: root.pane === "binds"
                            progress: root.entryProgress(0)
                            onPicked: root.pane = "binds"
                        }

                        SidebarEntry {
                            id: eRigs
                            width: parent.width
                            label: "rigs"
                            shortcut: "ctrl+2"
                            icon: Icons.rigs
                            current: root.pane === "rigs"
                            progress: root.entryProgress(1)
                            onPicked: root.pane = "rigs"
                        }

                        SidebarEntry {
                            id: eHealth
                            width: parent.width
                            label: "health"
                            shortcut: "ctrl+3"
                            icon: Icons.health
                            current: root.pane === "health"
                            progress: root.entryProgress(2)
                            badge: Doctor.hasProblems
                            onPicked: root.pane = "health"
                        }
                    }
                }

                Item {
                    width: parent.width - sidebar.width - parent.spacing
                    height: parent.height

                    BindsPane {
                        id: binds
                        anchors.fill: parent
                        visible: root.pane === "binds"
                        active: root.pane === "binds"
                    }

                    RigsPane {
                        anchors.fill: parent
                        visible: root.pane === "rigs"
                    }

                    HealthPane {
                        anchors.fill: parent
                        visible: root.pane === "health"
                    }
                }
            }

            // The result of an edit goes at the bottom of the panel rather than into
            // a notification: a refusal ("combo taken") is about what's on screen,
            // and that's where it should be read.
            Text {
                id: statusLine
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: 10
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
                visible: Rebind.status !== ""
                text: Rebind.status
                color: Rebind.busy ? Tokens.c.onSurfaceVariant : Tokens.c.primary
                font.pixelSize: 12
            }

            // A warning from a write that SUCCEEDED — "the contract already holds
            // this combo". `kbm` says it on the success path deliberately: a bind
            // stacks rather than replaces, so both fire and which one you notice is
            // luck. Its own line above the status, because the status becomes
            // "done" a moment later and used to take this with it.
            Text {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: statusLine.top
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                visible: Rebind.warning !== ""
                text: Rebind.warning
                color: Tokens.c.onErrorContainer
                font.pixelSize: 11
            }
        }
    }
}
