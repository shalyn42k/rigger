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
// Spec: docs/design/2026-09-04-cross-rig-binds-reference-design.md
ShellRoot {
    id: root

    property string query: ""
    property bool onlyDivergent: false
    property int selected: 0
    // Empty — the list; otherwise we're rebinding this action from the keyboard.
    property string picking: ""
    // Same idea, for a rig's own key: empty, or the combo being moved. The two
    // never hold a value at the same time — a row is either a contract action
    // or a rig's own bind, never both.
    property string pickingKeys: ""

    // Taken combos for the keyboard picture: normalized combo -> row.
    readonly property var takenByCombo: {
        const out = ({});
        for (const r of Binds.rows) out[r.keys] = r;
        return out;
    }

    readonly property var rigNames: {
        const out = [];
        for (const rig of Binds.rigs) out.push(rig.name);
        return out;
    }

    // The row Enter/Delete act on. Selection is an index into the FILTERED
    // list, so this is recomputed the same way everywhere that needs "the row
    // under the cursor" instead of duplicating the filter-and-index dance.
    readonly property var currentRow: {
        const rowsNow = Binds.rows.filter(root.matches);
        return rowsNow[root.selected] || null;
    }

    function matches(bind) {
        if (root.onlyDivergent && bind.mark !== "≠")
            return false;
        if (root.query === "")
            return true;

        const q = root.query.toLowerCase();
        if (bind.keys.toLowerCase().includes(q))
            return true;
        // Search the action text too: "what does this combo do" is asked more often
        // than "which combo does this action have".
        for (const name of root.rigNames) {
            const b = bind.per[name];
            if (!b) continue;
            if ((b.dispatcher || "").toLowerCase().includes(q)) return true;
            if ((b.action || "").toLowerCase().includes(q)) return true;
        }
        return false;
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
                onClicked: search.forceActiveFocus()
            }

            // The panel fades in where it is, without sliding down from above:
            // vertical movement was exactly what read as "something showed up".
            opacity: 0
            Component.onCompleted: opacity = 1
            Behavior on opacity {
                NumberAnimation {
                    duration: Tokens.durEffects
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Tokens.effectsCurve
                }
            }

            Column {
                anchors.fill: parent
                anchors.margins: 22
                spacing: 14

                // ── header ───────────────────────────────────────────────
                Item {
                    width: parent.width
                    height: 26

                    Text {
                        id: title
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        text: "binds"
                        color: Tokens.c.onSurface
                        font.pixelSize: 17
                        font.weight: Font.DemiBold
                    }

                    Text {
                        anchors.left: title.right
                        anchors.leftMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.rigNames.join("  ")
                        color: Tokens.c.outline
                        font.pixelSize: 12
                    }

                    // Which rig an edit applies to. Tab cycles it. Shown even with
                    // one rig declared: an edit that silently picks a rig for you
                    // is an edit you find out about with your fingers.
                    Text {
                        anchors.right: filterChip.left
                        anchors.rightMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        text: "editing: " + (Binds.target || "—")
                        color: Tokens.c.onSurfaceVariant
                        font.pixelSize: 12
                    }

                    // The counter doubles as the filter toggle: the number you open
                    // the window for is also the button that acts on it.
                    Rectangle {
                        id: filterChip
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        width: chipText.implicitWidth + 26
                        height: 26
                        radius: Tokens.radRow
                        color: root.onlyDivergent ? Tokens.c.secondaryContainer
                                                  : Tokens.c.surfaceContainer
                        border.width: 1
                        border.color: root.onlyDivergent ? Tokens.c.primary
                                                         : Tokens.c.outlineVariant

                        Behavior on color { ColorAnimation { duration: Tokens.durEffects } }
                        Behavior on border.color { ColorAnimation { duration: Tokens.durEffects } }

                        Text {
                            id: chipText
                            anchors.centerIn: parent
                            text: Binds.divergent + " differ"
                            color: root.onlyDivergent ? Tokens.c.onSecondaryContainer
                                                      : Tokens.c.onSurfaceVariant
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                        }

                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: root.onlyDivergent = !root.onlyDivergent
                        }
                    }
                }

                // ── search ───────────────────────────────────────────────
                Rectangle {
                    width: parent.width
                    height: 38
                    radius: Tokens.radRow
                    color: Tokens.c.surfaceContainer
                    border.width: 1
                    border.color: search.activeFocus ? Tokens.c.primary
                                                     : Tokens.c.outlineVariant
                    Behavior on border.color { ColorAnimation { duration: Tokens.durEffects } }

                    TextInput {
                        id: search
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 14
                        verticalAlignment: Text.AlignVCenter
                        color: Tokens.c.onSurface
                        selectionColor: Tokens.c.primary
                        font.pixelSize: 14
                        focus: true
                        // A new query means a new list: keeping the selection on the
                        // old number would mean selecting a random row.
                        onTextChanged: { root.query = text; root.selected = 0; }

                        // A contract action is one combo in every rig and is rebound
                        // through contract.conf. A rig's own key is moved in ONE rig,
                        // through its remap table — the hint has to say which, because
                        // the two do genuinely different things.
                        readonly property string hint: {
                            const row = root.currentRow;
                            if (!row) return "";
                            if (row.rebindable) return "Enter — rebind " + row.action + " everywhere";
                            if (row.remappable) return "Enter — move this key in " + Binds.target;
                            return "this key belongs to a rig that isn't the target";
                        }

                        // Combo capture intercepts EVERYTHING, Esc and arrows
                        // included: otherwise you couldn't rebind onto them.
                        Keys.onPressed: event => {
                            // The picker owns the keyboard while a pick is open: the
                            // list underneath is only hidden, not gone, and its
                            // TextInput keeps focus — without this guard, navigating
                            // or pressing Enter/Delete on it still fires, right under
                            // a picker that's showing a DIFFERENT row entirely. This
                            // is also what makes "picking and pickingKeys never hold
                            // a value at the same time" (see their declaration above)
                            // actually true rather than just asserted: nothing below
                            // this point can set either while one is already set.
                            if (root.picking !== "" || root.pickingKeys !== "") {
                                if (event.key === Qt.Key_Escape) {
                                    root.picking = "";
                                    root.pickingKeys = "";
                                }
                                event.accepted = true;
                                return;
                            }

                            // Delete removes the key in the target rig. The rig's file
                            // is untouched — the bind simply never gets created.
                            if (event.key === Qt.Key_Delete && root.currentRow && root.currentRow.remappable) {
                                Rebind.dropRig(Binds.target, root.currentRow.keys);
                                event.accepted = true;
                                return;
                            }

                            if (event.key === Qt.Key_Escape) {
                                Qt.quit();
                                event.accepted = true;
                            } else if (event.key === Qt.Key_Tab && root.rigNames.length > 1) {
                                // Tab moves the edit target to the next rig.
                                const i = root.rigNames.indexOf(Binds.target);
                                Binds.target = root.rigNames[(i + 1) % root.rigNames.length];
                                event.accepted = true;
                            } else if (event.key === Qt.Key_Tab) {
                                // The filter at hand: reaching for the chip with the
                                // mouse mid-typing is as good as not having it.
                                root.onlyDivergent = !root.onlyDivergent;
                                event.accepted = true;
                            } else if (event.key === Qt.Key_Down) {
                                root.selected = Math.min(root.selected + 1, list.count - 1);
                                list.positionViewAtIndex(root.selected, ListView.Contain);
                                event.accepted = true;
                            } else if (event.key === Qt.Key_Up) {
                                root.selected = Math.max(root.selected - 1, 0);
                                list.positionViewAtIndex(root.selected, ListView.Contain);
                                event.accepted = true;
                            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                const row = root.currentRow;
                                if (row && row.rebindable) {
                                    root.picking = row.action;
                                } else if (row && row.remappable) {
                                    root.pickingKeys = row.keys;
                                }
                                event.accepted = true;
                            }
                        }
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        anchors.leftMargin: 14
                        // The selected row's hint takes over this spot when there is
                        // one: it's the same "what happens if I press Enter now"
                        // question the empty-field placeholder answers otherwise. It
                        // only shows with an empty field — once typed text is there,
                        // this label would sit right on top of it.
                        text: search.hint !== "" ? search.hint : "search"
                        color: Tokens.c.outline
                        font.pixelSize: 13
                        visible: search.text === ""
                    }
                }

                // Rules that moved nothing. Upstream moved its default and the key
                // the person asked for isn't there — the one failure mode that
                // looks exactly like success, so it gets its own line.
                Text {
                    id: orphanBanner
                    readonly property var orphans: Binds.orphansFor(Binds.target)
                    visible: orphans.length > 0
                    width: parent.width
                    wrapMode: Text.WordWrap
                    // onErrorContainer, not "error": the palette is read from the
                    // active rig's own scheme and only carries the container pair.
                    color: Tokens.c.onErrorContainer
                    font.pixelSize: 11
                    text: orphans.length + " rebind(s) in " + Binds.target
                          + " match no bind any more: "
                          + orphans.map(o => o.from).join(", ")
                }

                // ── list ─────────────────────────────────────────────────
                KeyPicker {
                    width: parent.width
                    // The orphan banner above takes its height out of this
                    // budget too, plus the Column's spacing gap it adds — 106
                    // already the (search box + margins) it was tuned against.
                    height: parent.height - 106
                        - (orphanBanner.visible ? orphanBanner.height + 14 : 0)
                    visible: root.picking !== "" || root.pickingKeys !== ""
                    // A contract action is labelled by its name; a rig's own
                    // key has none, so it's labelled by the combo and the rig
                    // it belongs to instead — still honest about what's moving.
                    action: root.picking !== "" ? root.picking
                          : root.pickingKeys !== "" ? root.pickingKeys + " in " + Binds.target
                          : ""
                    // The combo being moved isn't "taken" by the bind it's
                    // currently sitting on — see occupantOf's comment.
                    exempt: root.pickingKeys
                    taken: root.takenByCombo
                    onCancelled: { root.picking = ""; root.pickingKeys = ""; }
                    onChosen: combo => {
                        if (root.pickingKeys !== "") {
                            Rebind.applyRig(Binds.target, root.pickingKeys, combo);
                            root.pickingKeys = "";
                        } else {
                            Rebind.apply(root.picking, combo);
                            root.picking = "";
                        }
                    }
                }

                ListView {
                    id: list
                    visible: root.picking === "" && root.pickingKeys === ""
                    width: parent.width
                    // The orphan banner above takes its height out of this
                    // budget too, plus the Column's spacing gap it adds — 106
                    // already the (search box + margins) it was tuned against.
                    height: parent.height - 106
                        - (orphanBanner.visible ? orphanBanner.height + 14 : 0)
                    clip: true
                    spacing: 6
                    model: Binds.rows.filter(root.matches)

                    delegate: BindRow {
                        required property var modelData
                        required property int index
                        bind: modelData
                        rigNames: root.rigNames
                        width: list.width
                        selected: index === root.selected

                        // A click = select the row and wait for a new combo right
                        // away. A separate "first select, then press Enter" step is
                        // redundant with a mouse: you clicked it, so it's the one
                        // you're changing.
                        // The click opens the picker keyboard. Not a key capture:
                        // that required focus to be exactly where it was listened
                        // for at the right moment, and silently did nothing when it
                        // wasn't.
                        onPicked: {
                            root.selected = index;
                            if (bind.rebindable)
                                root.picking = bind.action;
                        }
                    }

                    // An empty result is a state, not emptiness: otherwise there's no
                    // telling "nothing found" from "the data never arrived".
                    Text {
                        anchors.centerIn: parent
                        visible: list.count === 0
                        text: Binds.error !== "" ? Binds.error
                            : (Binds.rigs.length === 0 ? "loading…" : "nothing found")
                        color: Tokens.c.outline
                        font.pixelSize: 13
                    }
                }
            }

            // The result of an edit goes at the bottom of the panel rather than into
            // a notification: a refusal ("combo taken") is about what's on screen,
            // and that's where it should be read.
            Text {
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
        }
    }
}
