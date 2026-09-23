import Quickshell
import Quickshell.Io
import QtQuick

// The registry on screen: which rigs this machine knows about, and the edits
// that do not need a terminal.
//
// Nothing here parses rigs.conf. Every read is `rigger rigs list` and every write
// is a `rigger rigs …` command — the same library the CLI calls, so the surface
// and the terminal cannot disagree about what a valid write is. A refusal arrives
// on stderr written for a human and is shown exactly as it came.
Item {
    id: pane

    readonly property string bin: Quickshell.env("HOME") + "/.config/hypr-shared/bin/"

    property var rigs: []
    property string error: ""
    // What the last command said. A refusal and a success line are both written
    // for a person, so both land here as they are.
    property string status: ""
    property bool busy: false
    // The rig whose name is being edited, or "".
    property string renaming: ""

    function reload() {
        listProc.running = true;
    }

    // Every write goes through here so the reload after it cannot be forgotten.
    // The registry is a file a person also edits by hand, so this pane's idea of
    // it is a cache and should be a short-lived one.
    function run(args, line) {
        pane.busy = true;
        pane.status = line;
        // Both, before every run: the previous command's stderr and exit code
        // would otherwise be read as this one's, and a code left at 0 would make
        // settle() report a refusal as "done".
        writeProc.said = "";
        writeProc.code = -1;
        writeProc.command = [pane.bin + "rigger", "rigs"].concat(args);
        writeProc.running = true;
    }

    Component.onCompleted: pane.reload()

    Flickable {
        anchors.fill: parent
        anchors.bottomMargin: statusLine.visible ? statusLine.height + 10 : 0
        contentWidth: width
        contentHeight: content.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: content
            width: parent.width
            spacing: 14

            Item {
                width: parent.width
                height: 26

                Text {
                    id: title
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    text: "rigs"
                    color: Tokens.c.onSurface
                    font.pixelSize: 17
                    font.weight: Font.DemiBold
                }

                Text {
                    anchors.left: title.right
                    anchors.leftMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    text: pane.rigs.length + " declared"
                    color: Tokens.c.outline
                    font.pixelSize: 12
                }
            }

            // ── add one ──────────────────────────────────────────────
            Rectangle {
                width: parent.width
                height: 38
                radius: Tokens.radRow
                color: Tokens.c.surfaceContainer
                border.width: 1
                border.color: addField.activeFocus ? Tokens.c.primary
                                                   : Tokens.c.outlineVariant
                Behavior on border.color { ColorAnimation { duration: Tokens.durEffects } }

                TextInput {
                    id: addField
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    verticalAlignment: Text.AlignVCenter
                    color: Tokens.c.onSurface
                    selectionColor: Tokens.c.primary
                    font.pixelSize: 13

                    Keys.onPressed: event => {
                        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                            if (addField.text.trim() !== "")
                                pane.run(["add", addField.text.trim()],
                                         "declaring " + addField.text.trim());
                            addField.text = "";
                            event.accepted = true;
                        }
                    }
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: parent.left
                    anchors.leftMargin: 14
                    anchors.right: parent.right
                    anchors.rightMargin: 14
                    elide: Text.ElideRight
                    visible: addField.text === ""
                    text: "add a rig by path, then Enter"
                    color: Tokens.c.outline
                    font.pixelSize: 13
                }
            }

            Text {
                width: parent.width
                wrapMode: Text.WordWrap
                visible: pane.error !== ""
                text: pane.error
                color: Tokens.c.onErrorContainer
                font.pixelSize: 12
            }

            Text {
                width: parent.width
                visible: pane.rigs.length === 0 && pane.error === ""
                text: "no rigs declared — add one above"
                color: Tokens.c.outline
                font.pixelSize: 13
            }

            // ── one block per rig ────────────────────────────────────
            Repeater {
                model: pane.rigs

                Rectangle {
                    id: rigBlock
                    required property var modelData

                    // links and exclude together are every directory the rig has
                    // next to its config: the ones it hands over, and the ones it
                    // would if they were not switched off.
                    readonly property var dirs: {
                        const all = modelData.links.concat(modelData.exclude);
                        all.sort();
                        return all;
                    }

                    width: content.width
                    height: body.implicitHeight + 20
                    radius: Tokens.radLarge
                    color: Tokens.c.surfaceContainer
                    border.width: 1
                    border.color: Tokens.c.outlineVariant

                    Column {
                        id: body
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 10
                        spacing: 5

                        Item {
                            width: parent.width
                            height: 22

                            Text {
                                id: rigName
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                visible: pane.renaming !== rigBlock.modelData.name
                                text: rigBlock.modelData.name
                                color: Tokens.c.onSurface
                                font.pixelSize: 13
                                font.weight: Font.DemiBold

                                MouseArea {
                                    anchors.fill: parent
                                    onClicked: {
                                        pane.renaming = rigBlock.modelData.name;
                                        renameField.text = rigBlock.modelData.name;
                                        renameField.forceActiveFocus();
                                    }
                                }
                            }

                            TextInput {
                                id: renameField
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                width: 200
                                visible: pane.renaming === rigBlock.modelData.name
                                color: Tokens.c.primary
                                selectionColor: Tokens.c.primary
                                font.pixelSize: 13
                                font.weight: Font.DemiBold

                                Keys.onPressed: event => {
                                    if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                        const wanted = renameField.text.trim();
                                        pane.renaming = "";
                                        if (wanted !== "" && wanted !== rigBlock.modelData.name)
                                            pane.run(["rename", rigBlock.modelData.name, wanted],
                                                     rigBlock.modelData.name + " → " + wanted);
                                        event.accepted = true;
                                    } else if (event.key === Qt.Key_Escape) {
                                        pane.renaming = "";
                                        event.accepted = true;
                                    }
                                }
                            }

                            Text {
                                anchors.right: switchChip.left
                                anchors.rightMargin: 10
                                anchors.verticalCenter: parent.verticalCenter
                                // A scanned rig has no line of its own: it was
                                // found inside a folder the registry scans. Worth
                                // saying, because a rename gives it one.
                                text: rigBlock.modelData.explicit ? "declared" : "scanned"
                                color: Tokens.c.outline
                                font.pixelSize: 11
                            }

                            Rectangle {
                                id: switchChip
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                width: switchText.implicitWidth + 20
                                height: 22
                                radius: Tokens.radRow
                                color: switchArea.containsMouse ? Tokens.c.secondaryContainer
                                                                : Tokens.c.surfaceContainerLow
                                border.width: 1
                                border.color: Tokens.c.outlineVariant
                                Behavior on color { ColorAnimation { duration: Tokens.durEffects } }

                                Text {
                                    id: switchText
                                    anchors.centerIn: parent
                                    text: "switch"
                                    color: Tokens.c.onSurfaceVariant
                                    font.pixelSize: 11
                                }

                                MouseArea {
                                    id: switchArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    // Detached, then quit. `rigger switch` takes
                                    // over the session and shows its own overlay;
                                    // running it while this surface still holds
                                    // exclusive keyboard focus would put the switch
                                    // behind a window that hides it.
                                    onClicked: {
                                        Quickshell.execDetached([pane.bin + "rigger", "switch",
                                                                 rigBlock.modelData.name]);
                                        Qt.quit();
                                    }
                                }
                            }
                        }

                        Text {
                            width: parent.width
                            wrapMode: Text.WrapAnywhere
                            text: rigBlock.modelData.path
                            color: Tokens.c.onSurfaceVariant
                            font.pixelSize: 11
                        }

                        Text {
                            width: parent.width
                            visible: rigBlock.dirs.length === 0
                            text: "hands nothing to ~/.config besides its config"
                            color: Tokens.c.outline
                            font.pixelSize: 11
                        }

                        // One chip per directory. Lit means it goes to ~/.config;
                        // dim means it is excluded and stays where it is.
                        Flow {
                            width: parent.width
                            spacing: 6
                            visible: rigBlock.dirs.length > 0

                            Repeater {
                                model: rigBlock.dirs

                                Rectangle {
                                    id: chip
                                    required property var modelData

                                    readonly property bool off:
                                        rigBlock.modelData.exclude.indexOf(modelData) >= 0

                                    width: chipLabel.implicitWidth + 18
                                    height: 22
                                    radius: Tokens.radRow
                                    color: chip.off ? Tokens.c.surfaceContainerLow
                                                    : Tokens.c.secondaryContainer
                                    border.width: 1
                                    border.color: Tokens.c.outlineVariant
                                    Behavior on color { ColorAnimation { duration: Tokens.durEffects } }

                                    Text {
                                        id: chipLabel
                                        anchors.centerIn: parent
                                        text: chip.modelData
                                        color: chip.off ? Tokens.c.outline
                                                        : Tokens.c.onSecondaryContainer
                                        font.pixelSize: 11
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        onClicked: {
                                            const verb = chip.off ? "include" : "exclude";
                                            pane.run([verb, rigBlock.modelData.name, chip.modelData],
                                                     verb + " " + chip.modelData
                                                     + " in " + rigBlock.modelData.name);
                                        }
                                    }
                                }
                            }
                        }

                        Text {
                            width: parent.width
                            wrapMode: Text.WordWrap
                            visible: rigBlock.modelData.exclude.length > 0
                            text: "excluded directories come back on the next switch "
                                  + "— they are not removed from the rig"
                            color: Tokens.c.outline
                            font.pixelSize: 11
                        }
                    }
                }
            }
        }
    }

    Text {
        id: statusLine
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.WordWrap
        visible: pane.status !== ""
        text: pane.status
        color: pane.busy ? Tokens.c.onSurfaceVariant : Tokens.c.primary
        font.pixelSize: 12
    }

    Process {
        id: listProc
        command: [pane.bin + "rigger", "rigs", "list"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                if (this.text.trim() === "") {
                    pane.error = "rigger rigs list produced no output";
                    return;
                }
                try {
                    pane.rigs = JSON.parse(this.text);
                    pane.error = "";
                } catch (e) {
                    pane.error = "couldn't parse rigger rigs list: " + e;
                }
            }
        }
    }

    Process {
        id: writeProc
        // The same two-sided settle as Rebind's: stderr and the exit code have no
        // guaranteed order between them, so whichever arrives second decides.
        property string said: ""
        property int code: -1

        function settle() {
            if (writeProc.code < 0)
                return;
            pane.busy = false;
            if (writeProc.code !== 0)
                pane.status = writeProc.said !== "" ? writeProc.said : "refused";
            else
                pane.status = writeProc.said !== "" ? writeProc.said : "done";
            // The list is re-read either way: a refusal changed nothing, and
            // reading again is how we find out that is actually true.
            pane.reload();
        }

        stderr: StdioCollector {
            onStreamFinished: {
                writeProc.said = this.text.trim();
                writeProc.settle();
            }
        }
        onExited: exitCode => {
            writeProc.code = exitCode;
            writeProc.settle();
        }
    }
}
