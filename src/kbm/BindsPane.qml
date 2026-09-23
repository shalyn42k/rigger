import QtQuick

// The keybinds reference: every rig's binds side by side, searchable, editable.
//
// Split out of shell.qml when the surface grew a sidebar. Everything here was
// the window's content before and is unchanged; what moved with it is the state
// that only this pane reads — the query, the selection and the two picks. The
// window keeps the things that are the window's: the panel, the backdrop, and
// which pane is showing.
//
// One place decides what is selected, and it is this one. The state is NOT
// duplicated in the window: a second copy would drift the moment a key handler
// moved between the two.
//
// Spec: docs/design/2026-09-04-cross-rig-binds-reference-design.md
Item {
    id: pane

    // Whether this pane is the one on screen. The window sets it.
    //
    // NOT derivable from `visible`, which is what it looks like it should be.
    // Measured on Qt 6.11.2 (probe, 2026-09-23): an item that is hidden KEEPS
    // active focus — the search field below goes on receiving every keystroke
    // while the Rigs or Health pane is showing. Without this flag, a Delete
    // pressed on another pane still reaches the binds list and writes a remap,
    // which is the bug the previous branch shipped.
    property bool active: true

    property string query: ""
    property bool onlyDivergent: false
    property int selected: 0
    // Empty — the list; otherwise we're rebinding this action from the keyboard.
    property string picking: ""
    // Same idea, for a rig's own key: empty, or the combo being moved. The two
    // never hold a value at the same time — a row is either a contract action
    // or a rig's own bind, never both.
    //
    // TWO combos, and they are not interchangeable. pickingKeys is where the bind
    // sits NOW — what the picker labels itself with and what it must not call
    // "taken", since that is the key being moved. pickingSource is the combo the
    // RIG writes, which is what the rule is keyed on and therefore the only thing
    // an edit may be addressed to. For a key that has already been moved once,
    // these are different strings.
    property string pickingKeys: ""
    property string pickingSource: ""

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
        const rowsNow = Binds.rows.filter(pane.matches);
        return rowsNow[pane.selected] || null;
    }

    // The banners between the search box and the list come and go, and each takes
    // its own height out of the list's budget plus the gap the Column puts above
    // it. 14 is that spacing, spelled out because referencing it would need an id
    // on a Column at a different nesting level.
    readonly property int bannerSpace: {
        let n = 0;
        if (remapErrorBanner.visible) n += remapErrorBanner.height + 14;
        if (loadErrorBanner.visible)  n += loadErrorBanner.height + 14;
        if (orphanBanner.visible)     n += orphanBanner.height + 14;
        if (dropBanner.visible)       n += dropBanner.height + 14;
        return n;
    }

    // Leaving a pick clears all three: a source left behind would be addressed by
    // the next edit, which is how a key ends up moved from a combo nobody picked.
    function cancelPick() {
        pane.picking = "";
        pane.pickingKeys = "";
        pane.pickingSource = "";
    }

    function matches(bind) {
        if (pane.onlyDivergent && bind.mark !== "≠")
            return false;
        if (pane.query === "")
            return true;

        const q = pane.query.toLowerCase();
        if (bind.keys.toLowerCase().includes(q))
            return true;
        // Search the action text too: "what does this combo do" is asked more often
        // than "which combo does this action have".
        for (const name of pane.rigNames) {
            const b = bind.per[name];
            if (!b) continue;
            if ((b.dispatcher || "").toLowerCase().includes(q)) return true;
            if ((b.action || "").toLowerCase().includes(q)) return true;
        }
        return false;
    }

    // The panel hands focus back here on a click, and the window does the same
    // when this pane becomes the current one. A function rather than an exported
    // id: the caller should not have to know what the field is called in here.
    function focusSearch() {
        search.forceActiveFocus();
    }

    Column {
        anchors.fill: parent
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
                text: pane.rigNames.join("  ")
                color: Tokens.c.outline
                font.pixelSize: 12
            }

            // Which rig an edit applies to. Shift+Tab cycles it. Shown even
            // with one rig declared: an edit that silently picks a rig for
            // you is an edit you find out about with your fingers.
            //
            // The key is named here rather than left to be discovered,
            // and only where it does something: with one rig there is
            // nothing to cycle to.
            Text {
                anchors.right: filterChip.left
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                text: "editing: " + (Binds.target || "—")
                    + (pane.rigNames.length > 1 ? "  (shift+tab)" : "")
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
                color: pane.onlyDivergent ? Tokens.c.secondaryContainer
                                          : Tokens.c.surfaceContainer
                border.width: 1
                border.color: pane.onlyDivergent ? Tokens.c.primary
                                                 : Tokens.c.outlineVariant

                Behavior on color { ColorAnimation { duration: Tokens.durEffects } }
                Behavior on border.color { ColorAnimation { duration: Tokens.durEffects } }

                Text {
                    id: chipText
                    anchors.centerIn: parent
                    text: Binds.divergent + " differ"
                    color: pane.onlyDivergent ? Tokens.c.onSecondaryContainer
                                              : Tokens.c.onSurfaceVariant
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                }

                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: pane.onlyDivergent = !pane.onlyDivergent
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
                onTextChanged: { pane.query = text; pane.selected = 0; }

                // The edit actions belong to the LIST, not to a field
                // somebody is typing in. Delete and Ctrl+Z both already
                // mean something inside a text field — forward-delete a
                // character, undo the last keystroke — and an empty query
                // is the only thing that says the keyboard is the list's
                // rather than the field's. The hint has always been gated
                // this way; the handler was not, so a Delete mid-query
                // destroyed a bind the user never chose.
                readonly property bool listOwnsKeys: search.text === ""

                // A contract action is one combo in every rig and is rebound
                // through contract.conf. A rig's own key is moved in ONE rig,
                // through its remap table — the hint has to say which, because
                // the two do genuinely different things.
                readonly property string hint: {
                    const row = pane.currentRow;
                    if (!row) return "";
                    if (row.rebindable) return "Enter — rebind " + row.action + " everywhere";
                    if (!row.remappable) return "this key belongs to a rig that isn't the target";
                    // A key that has already been moved can be moved
                    // again, and put back. Undo is only offered where
                    // there is a rule to forget — everywhere else Ctrl+Z
                    // is left to the search field's own undo.
                    return row.remapped
                        ? "Enter — move again  ·  Ctrl+Z — put it back  ·  Del — remove it"
                        : "Enter — move this key in " + Binds.target + "  ·  Del — remove it";
                }

                // The list's whole keyboard lives here rather than on the
                // rows: selection is an index into the FILTERED list, and
                // the search field is what holds focus.
                Keys.onPressed: event => {
                    // Another pane is showing, so none of this is addressed to
                    // us. Accepted rather than ignored: this field still holds
                    // active focus while hidden (see pane.active), so letting the
                    // event through would type the other pane's keystrokes into
                    // the search query as well as run the list's actions on them.
                    if (!pane.active) {
                        event.accepted = true;
                        return;
                    }

                    // The picker owns the keyboard while a pick is open: the
                    // list underneath is only hidden, not gone, and its
                    // TextInput keeps focus — without this guard, navigating
                    // or pressing Enter/Delete on it still fires, right under
                    // a picker that's showing a DIFFERENT row entirely. This
                    // is also what makes "picking and pickingKeys never hold
                    // a value at the same time" (see their declaration above)
                    // actually true rather than just asserted: nothing below
                    // this point can set either while one is already set.
                    if (pane.picking !== "" || pane.pickingKeys !== "") {
                        if (event.key === Qt.Key_Escape)
                            pane.cancelPick();
                        event.accepted = true;
                        return;
                    }

                    // Delete removes the key in the target rig. The rig's file
                    // is untouched — the bind simply never gets created.
                    //
                    // Addressed by remapSource, not by the row's combo: a
                    // rule is keyed on what the RIG writes, so removing a
                    // key that has already been moved by where it landed
                    // writes a second rule instead of replacing the first,
                    // and the key stays exactly where it was.
                    if (event.key === Qt.Key_Delete && search.listOwnsKeys
                            && pane.currentRow && pane.currentRow.remappable) {
                        Rebind.dropRig(Binds.target, pane.currentRow.remapSource);
                        event.accepted = true;
                        return;
                    }

                    // Ctrl+Z forgets the rule on the selected row: the key
                    // goes back to wherever the rig puts it. Only where
                    // there IS a rule — otherwise the event falls through
                    // to the search field's own undo, which is what Ctrl+Z
                    // means everywhere else.
                    if (event.key === Qt.Key_Z && (event.modifiers & Qt.ControlModifier)
                            && search.listOwnsKeys
                            && pane.currentRow && pane.currentRow.remapped) {
                        Rebind.unremapRig(Binds.target, pane.currentRow.remapSource);
                        event.accepted = true;
                        return;
                    }

                    if (event.key === Qt.Key_Escape) {
                        Qt.quit();
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Backtab
                            || (event.key === Qt.Key_Tab && (event.modifiers & Qt.ShiftModifier))) {
                        // Shift+Tab moves the edit target to the next rig.
                        //
                        // Not plain Tab: that is the divergence filter, and
                        // a new gesture taking its key left it silently
                        // dead on exactly the multi-rig machines this
                        // surface exists for. Qt delivers Shift+Tab as
                        // Key_Backtab in most cases and as Key_Tab with the
                        // modifier in the rest, so both are accepted.
                        if (pane.rigNames.length > 1) {
                            const i = pane.rigNames.indexOf(Binds.target);
                            Binds.target = pane.rigNames[(i + 1) % pane.rigNames.length];
                        }
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Tab) {
                        // The filter at hand: reaching for the chip with the
                        // mouse mid-typing is as good as not having it.
                        pane.onlyDivergent = !pane.onlyDivergent;
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Down) {
                        pane.selected = Math.min(pane.selected + 1, list.count - 1);
                        list.positionViewAtIndex(pane.selected, ListView.Contain);
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Up) {
                        pane.selected = Math.max(pane.selected - 1, 0);
                        list.positionViewAtIndex(pane.selected, ListView.Contain);
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        const row = pane.currentRow;
                        if (row && row.rebindable) {
                            pane.picking = row.action;
                        } else if (row && row.remappable) {
                            // Both combos, kept apart: the picker labels
                            // and exempts the key as it sits now, the
                            // write names the combo the rig writes.
                            pane.pickingKeys = row.keys;
                            pane.pickingSource = row.remapSource;
                        }
                        event.accepted = true;
                    }
                }
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.leftMargin: 14
                // Bounded on the right and elided: the hint names the keys
                // a row accepts and got longer than the box when a row has
                // three of them.
                anchors.right: parent.right
                anchors.rightMargin: 14
                elide: Text.ElideRight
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

        // A remap table the prelude had to refuse. It reverts EVERY rule in
        // the file at once and says nothing on its own — nothing at config
        // load may cost a bind — so without this line an empty table and a
        // broken one look exactly alike. First of the four, because while
        // it shows, no rule in the file is in effect for the rest to report
        // on.
        Text {
            id: remapErrorBanner
            readonly property string why: Binds.remapErrorFor(Binds.target)
            visible: why !== ""
            width: parent.width
            wrapMode: Text.WordWrap
            // onErrorContainer, not "error": the palette is read from the
            // active rig's own scheme and only carries the container pair.
            color: Tokens.c.onErrorContainer
            font.pixelSize: 11
            text: Binds.target + "'s rebinds can't be read, so none of them "
                  + "are in effect: " + why
        }

        // A rig whose config load died halfway. Everything measured about
        // it is a partial set, and in particular NOTHING was applied — so
        // without this the orphan line below would report every rule the
        // rig has as stale, when the rules are fine and the rig is not.
        // orphansFor stands down for the same reason; this is what says so
        // instead, the way `kbm remap <rig>` already does on the CLI.
        Text {
            id: loadErrorBanner
            readonly property string why: Binds.loadErrorFor(Binds.target)
            visible: why !== ""
            width: parent.width
            wrapMode: Text.WordWrap
            color: Tokens.c.onErrorContainer
            font.pixelSize: 11
            text: Binds.target + " failed to load, so which of its rebinds "
                  + "matched a bind is unknown: " + why
        }

        // Rules that moved nothing. Upstream moved its default and the key
        // the person asked for isn't there — the one failure mode that
        // looks exactly like success, so it gets its own line.
        Text {
            id: orphanBanner
            readonly property var orphans: Binds.orphansFor(Binds.target)
            visible: orphans.length > 0 && !remapErrorBanner.visible
            width: parent.width
            wrapMode: Text.WordWrap
            color: Tokens.c.onErrorContainer
            font.pixelSize: 11
            text: orphans.length + " rebind(s) in " + Binds.target
                  + " match no bind any more: "
                  + orphans.map(o => o.from).join(", ")
        }

        // Keys this rig removed. A drop creates no bind, so it produces no
        // row — it is the only kind of rule with nowhere in the table to
        // live, and without this "did my Delete take?" has no answer on
        // screen. Not an error tone: this one worked.
        Text {
            id: dropBanner
            readonly property var drops: Binds.dropsFor(Binds.target)
            visible: drops.length > 0
            width: parent.width
            wrapMode: Text.WordWrap
            color: Tokens.c.onSurfaceVariant
            font.pixelSize: 11
            text: "removed in " + Binds.target + ": "
                  + drops.map(d => d.from).join(", ")
                  + "  —  kbm unremap " + Binds.target + " <combo> puts one back"
        }

        // ── list ─────────────────────────────────────────────────
        KeyPicker {
            width: parent.width
            // The banners above take their height out of this budget too —
            // 106 is already the (search box + margins) it was tuned
            // against. See pane.bannerSpace.
            height: parent.height - 106 - pane.bannerSpace
            visible: pane.picking !== "" || pane.pickingKeys !== ""
            // A contract action is labelled by its name; a rig's own
            // key has none, so it's labelled by the combo and the rig
            // it belongs to instead — still honest about what's moving.
            action: pane.picking !== "" ? pane.picking
                  : pane.pickingKeys !== "" ? pane.pickingKeys + " in " + Binds.target
                  : ""
            // The combo being moved isn't "taken" by the bind it's
            // currently sitting on — see occupantOf's comment. This is
            // the CURRENT combo, deliberately: the key on screen that must
            // not be marked is the one the bind is on now, which for an
            // already-moved key is not the combo the rule is keyed on.
            exempt: pane.pickingKeys
            taken: pane.takenByCombo
            onCancelled: pane.cancelPick()
            onChosen: combo => {
                if (pane.pickingKeys !== "") {
                    // ...and this is the SOURCE: a rule lives under the
                    // combo the rig writes, so moving an already-moved key
                    // by its current one would add a second rule the rig
                    // never triggers instead of replacing the first.
                    Rebind.applyRig(Binds.target, pane.pickingSource, combo);
                } else {
                    Rebind.apply(pane.picking, combo);
                }
                pane.cancelPick();
            }
        }

        ListView {
            id: list
            visible: pane.picking === "" && pane.pickingKeys === ""
            width: parent.width
            // The banners above take their height out of this budget too —
            // 106 is already the (search box + margins) it was tuned
            // against. See pane.bannerSpace.
            height: parent.height - 106 - pane.bannerSpace
            clip: true
            spacing: 6
            model: Binds.rows.filter(pane.matches)

            delegate: BindRow {
                required property var modelData
                required property int index
                bind: modelData
                rigNames: pane.rigNames
                width: list.width
                selected: index === pane.selected

                // A click = select the row and wait for a new combo right
                // away. A separate "first select, then press Enter" step is
                // redundant with a mouse: you clicked it, so it's the one
                // you're changing.
                // The click opens the picker keyboard. Not a key capture:
                // that required focus to be exactly where it was listened
                // for at the right moment, and silently did nothing when it
                // wasn't.
                onPicked: {
                    pane.selected = index;
                    if (bind.rebindable)
                        pane.picking = bind.action;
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
}
