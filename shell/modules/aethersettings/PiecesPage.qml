pragma ComponentBehavior: Bound
// Your pieces: your own QML files in ~/.config/caelestia/user, by kind. Edit one and it reloads live; off = the
// file's name starts with "_" (Aether skips it). Bar widgets go on the bar you use now.
import QtQuick
import qs.services as Cae

PageScroll {
    id: page

    property var win: null

    Component.onCompleted: StoreHub.piecesTick++

    T {
        kind: "reading"
        width: parent.width
        topPadding: 12
        wrapMode: Text.WordWrap
        color: M3.inkDim
        font.pixelSize: 13
        text: `Your own QML files in ${Cae.UserExt.dir} - edit one and it reloads live. Off = the file's name starts with "_". Bar widgets go on the bar you use now: ${StoreHub.pieceBar === "aether" ? "the Aether bar" : StoreHub.pieceBar === "caelestia" ? "Caelestia's" : StoreHub.pieceBar === "ryoku" ? "Ryoku's (Aether shows them in a strip on it)" : "the " + Cae.WinSettings.mixBar + " bar"}.`
    }

    Repeater {
        model: StoreHub.pieceKinds
        Column {
            id: kind
            required property var modelData
            readonly property var files: StoreHub.pieces(modelData.kind)
            width: parent.width
            spacing: 10

            SectionTitle { text: kind.modelData.title }
            Repeater {
                model: kind.files
                ActionRow {
                    id: piece
                    required property var modelData
                    readonly property string how: kind.modelData.how
                    readonly property bool inUse: how === "use" ? Cae.WinSettings[kind.modelData.key] === `user:${modelData.name}`
                        : how === "skin" ? Cae.WinSettings.aetherSkin === modelData.name
                        : how === "bar" ? StoreHub.onBar(modelData.name) : false

                    label: modelData.name + (modelData.off ? "  ·  off" : inUse ? "  ·  in use" : "")
                    desc: `user/${kind.modelData.kind}/${modelData.file}`

                    Btn {
                        variant: "text"
                        sym: "edit"
                        text: "Edit"
                        onClicked: Qt.openUrlExternally("file:///" + `${Cae.UserExt.dir}/${kind.modelData.kind}/${piece.modelData.file}`)
                    }
                    Btn {   // switched-off files first need switching on
                        visible: piece.modelData.off || piece.how === "toggle"
                        primary: piece.modelData.off
                        sym: piece.modelData.off ? "toggle_off" : "toggle_on"
                        text: piece.modelData.off ? "Turn on" : "Turn off"
                        onClicked: StoreHub.setPieceOn(kind.modelData.kind, piece.modelData, piece.modelData.off)
                    }
                    Btn {
                        visible: !piece.modelData.off && piece.how === "bar"
                        primary: !piece.inUse
                        sym: piece.inUse ? "remove" : "add"
                        text: piece.inUse ? "Take off the bar" : "Put on the bar"
                        onClicked: StoreHub.setOnBar(piece.modelData.name, !piece.inUse)
                    }
                    Btn {
                        visible: !piece.modelData.off && piece.how === "open"
                        sym: "open_in_new"
                        text: "Open"
                        onClicked: Cae.UserExt.togglePanel(piece.modelData.name)
                    }
                    Btn {
                        visible: !piece.modelData.off && (piece.how === "use" || piece.how === "skin")
                        primary: !piece.inUse
                        sym: piece.inUse ? "check" : "done"
                        text: piece.inUse ? "Stop using" : "Use"
                        onClicked: {
                            if (piece.how === "skin")
                                Cae.WinSettings.aetherSkin = piece.inUse ? "" : piece.modelData.name;
                            else
                                Cae.WinSettings[kind.modelData.key] = piece.inUse ? (kind.modelData.key === "mixBar" ? "aether" : "caelestia") : `user:${piece.modelData.name}`;
                        }
                    }
                }
            }
            ActionRow {
                visible: kind.files.length === 0
                label: "None yet"
                desc: `Put a .qml file in user/${kind.modelData.kind} (the examples in it show how)`
                Btn {
                    variant: "text"
                    sym: "folder_open"
                    text: "Open folder"
                    onClicked: Qt.openUrlExternally("file:///" + `${Cae.UserExt.dir}/${kind.modelData.kind}`)
                }
            }
        }
    }

    SectionTitle {
        visible: StoreHub.pieceBar === "ryoku"
        text: "Where your widgets sit on Ryoku's bar"
    }
    ActionRow {
        visible: StoreHub.pieceBar === "ryoku"
        label: "Edge"
        desc: "The screen edge / corner the strip sits at - move it so it doesn't cover Ryoku's own widgets"
        Btn {
            sym: "rotate_right"
            text: Cae.WinSettings.ryokuPiecesEdge || "top-right"
            onClicked: {
                const i = StoreHub.ryokuEdges.indexOf(Cae.WinSettings.ryokuPiecesEdge || "top-right");
                Cae.WinSettings.ryokuPiecesEdge = StoreHub.ryokuEdges[(i + 1) % StoreHub.ryokuEdges.length];
            }
        }
    }
    ActionRow {
        visible: StoreHub.pieceBar === "ryoku"
        label: "Distance along the edge"
        desc: "Pixels from that end of the edge"
        Field {
            width: 90
            text: String(Cae.WinSettings.ryokuPiecesOffset ?? 220)
            onEditingFinished: { const n = parseInt(text); if (!isNaN(n)) Cae.WinSettings.ryokuPiecesOffset = Math.max(0, n); }
        }
    }
    ActionRow {
        visible: StoreHub.pieceBar === "ryoku"
        label: "Distance from the edge"
        desc: "Pixels in from the screen edge (match Ryoku's bar)"
        Field {
            width: 90
            text: String(Cae.WinSettings.ryokuPiecesInset ?? 4)
            onEditingFinished: { const n = parseInt(text); if (!isNaN(n)) Cae.WinSettings.ryokuPiecesInset = Math.max(0, n); }
        }
    }
}
