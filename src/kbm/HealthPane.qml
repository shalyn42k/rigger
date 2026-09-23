import QtQuick

// What `rigger doctor` found, on screen instead of in a terminal.
//
// Read-only, deliberately. Every fix doctor implies belongs to the Rigs pane or
// to a terminal, and a button that half-fixes something is worse than a sentence
// saying what to run — so where a fix exists, the command is named.
Item {
    id: pane

    Flickable {
        anchors.fill: parent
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
                    text: "health"
                    color: Tokens.c.onSurface
                    font.pixelSize: 17
                    font.weight: Font.DemiBold
                }

                Text {
                    anchors.left: title.right
                    anchors.leftMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    text: Doctor.hasProblems ? "something needs attention" : "nothing wrong"
                    color: Doctor.hasProblems ? Tokens.c.onErrorContainer : Tokens.c.outline
                    font.pixelSize: 12
                }
            }

            // The command would not run, or its output was not JSON. Not the same
            // thing as doctor finding something — that arrives as data.
            Text {
                width: parent.width
                wrapMode: Text.WordWrap
                visible: Doctor.error !== ""
                text: Doctor.error
                color: Tokens.c.onErrorContainer
                font.pixelSize: 12
            }

            Text {
                width: parent.width
                visible: Doctor.data === null && Doctor.error === ""
                text: "reading…"
                color: Tokens.c.outline
                font.pixelSize: 13
            }

            // ── the registry ─────────────────────────────────────────
            Text {
                width: parent.width
                wrapMode: Text.WrapAnywhere
                visible: Doctor.data !== null
                text: "registry: " + (Doctor.data ? Doctor.data.config : "")
                color: Tokens.c.onSurfaceVariant
                font.pixelSize: 12
            }

            Text {
                width: parent.width
                wrapMode: Text.WordWrap
                visible: Doctor.data !== null && Doctor.data.norigs !== undefined
                text: "no rigs are declared. Add one with the Rigs pane, or write "
                      + "a line into the registry by hand."
                color: Tokens.c.onErrorContainer
                font.pixelSize: 12
            }

            // ── problems ─────────────────────────────────────────────
            //
            // A problem is worth reading, so it is shown whole rather than
            // squeezed into a row.
            Column {
                width: parent.width
                spacing: 6
                visible: Doctor.data !== null && Doctor.data.problems.length > 0

                Text {
                    text: "problems"
                    color: Tokens.c.onSurface
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                }

                Repeater {
                    model: Doctor.data ? Doctor.data.problems : []

                    Text {
                        required property var modelData
                        width: content.width
                        wrapMode: Text.WordWrap
                        text: modelData
                        color: Tokens.c.onErrorContainer
                        font.pixelSize: 12
                    }
                }
            }

            // ── the rigs ─────────────────────────────────────────────
            Repeater {
                model: Doctor.data ? Doctor.data.rigs : []

                Rectangle {
                    required property var modelData

                    width: content.width
                    height: rigBlock.implicitHeight + 20
                    radius: Tokens.radLarge
                    color: Tokens.c.surfaceContainer
                    border.width: 1
                    border.color: modelData.warnings.length > 0 ? Tokens.c.primary
                                                                : Tokens.c.outlineVariant

                    Column {
                        id: rigBlock
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 10
                        spacing: 3

                        Text {
                            text: modelData.name
                            color: Tokens.c.onSurface
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                        }

                        Text {
                            width: parent.width
                            wrapMode: Text.WrapAnywhere
                            text: modelData.path
                            color: Tokens.c.onSurfaceVariant
                            font.pixelSize: 11
                        }

                        Text {
                            width: parent.width
                            wrapMode: Text.WrapAnywhere
                            text: "config: " + modelData.hypr
                            color: Tokens.c.onSurfaceVariant
                            font.pixelSize: 11
                        }

                        Text {
                            width: parent.width
                            wrapMode: Text.WordWrap
                            text: modelData.links.length > 0
                                ? "links: " + modelData.links.join("  ")
                                : "links: none — this rig hands nothing to ~/.config"
                            color: Tokens.c.outline
                            font.pixelSize: 11
                        }

                        Repeater {
                            model: modelData.warnings

                            Text {
                                required property var modelData
                                width: rigBlock.width
                                wrapMode: Text.WordWrap
                                text: modelData
                                color: Tokens.c.onErrorContainer
                                font.pixelSize: 11
                            }
                        }
                    }
                }
            }

            // ── ~/.config/hypr ───────────────────────────────────────
            Text {
                width: parent.width
                wrapMode: Text.WordWrap
                visible: Doctor.data !== null
                text: Doctor.data && Doctor.data.hyprIsOurs
                    ? "~/.config/hypr: rigger's entry point is in place"
                    : "~/.config/hypr is not rigger's — a switch would not reach "
                      + "the compositor. Put it back with: rigger install"
                color: Doctor.data && Doctor.data.hyprIsOurs ? Tokens.c.onSurfaceVariant
                                                             : Tokens.c.onErrorContainer
                font.pixelSize: 12
            }

            // ── strays ───────────────────────────────────────────────
            Column {
                width: parent.width
                spacing: 4
                visible: Doctor.stray.length > 0

                Text {
                    width: parent.width
                    wrapMode: Text.WordWrap
                    text: "files a rig left at the top of ~/.config/hypr — they sit "
                          + "on rigger's side, so they are invisible after a switch:"
                    color: Tokens.c.onSurfaceVariant
                    font.pixelSize: 12
                }

                Repeater {
                    model: Doctor.stray

                    Text {
                        required property var modelData
                        width: content.width
                        wrapMode: Text.WrapAnywhere
                        text: modelData
                        color: Tokens.c.outline
                        font.pixelSize: 11
                    }
                }
            }

            // ── the last error ───────────────────────────────────────
            //
            // A lua traceback, several lines long. Wrapped and allowed to be
            // tall: truncating it to fit a row is how a diagnostics pane becomes
            // decoration.
            Column {
                width: parent.width
                spacing: 4
                visible: Doctor.data !== null && Doctor.data.lastError

                Text {
                    text: "what rigger last failed at"
                    color: Tokens.c.onSurface
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                }

                Text {
                    width: parent.width
                    wrapMode: Text.WordWrap
                    text: Doctor.data && Doctor.data.lastError ? Doctor.data.lastError : ""
                    color: Tokens.c.onErrorContainer
                    font.pixelSize: 11
                }
            }
        }
    }
}
