pragma ComponentBehavior: Bound
// AetherStore: any rice (Linux dotfiles, Windows rices, Aether rices) part by part, with backups. Browse the list,
// or give it a link / folder / .zip; Uninstall puts your files back. State lives in StoreHub.
import QtQuick
import Quickshell.Widgets
import qs.services as Cae

PageScroll {
    id: page

    property var win: null

    Component.onCompleted: StoreHub.refresh()

    SectionTitle {
        text: "Browse"
        sub: StoreHub.index ? "Shells, looks and parts people made. Get scans it first, so you pick what goes in" : "Loading the list…"
    }
    Flow {   // categories (only the ones that have something)
        visible: !!StoreHub.index
        width: parent.width
        spacing: 6
        Repeater {
            model: StoreHub.index ? [{ id: "", name: "Everything" }].concat((StoreHub.index.categories ?? []).filter(c => StoreHub.index.items.some(i => i.category === c.id))) : []
            Rectangle {
                id: cat
                required property var modelData
                readonly property bool on: StoreHub.category === modelData.id
                height: 34
                width: catText.implicitWidth + 28
                radius: 17
                color: on ? M3.primary : catMouse.containsMouse ? M3.surfaceHighest : M3.surfaceHigh
                Behavior on color { ColorAnimation { duration: 140 } }
                T { id: catText; anchors.centerIn: parent; text: cat.modelData.name; font.pixelSize: 13; color: cat.on ? M3.inkPrimary : M3.ink }
                MouseArea {
                    id: catMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: { Sfx.play("click"); StoreHub.category = cat.modelData.id; }
                }
            }
        }
    }
    Flow {   // the cards
        id: cards
        readonly property int columns: Math.max(1, Math.floor((width + spacing) / 280))
        readonly property real cardWidth: (width - spacing * (columns - 1)) / columns
        visible: !!StoreHub.index
        width: parent.width
        spacing: 10
        Repeater {
            model: StoreHub.index ? StoreHub.index.items.filter(i => !StoreHub.category || i.category === StoreHub.category) : []

            Rectangle {
                id: card
                required property var modelData
                readonly property bool isInstalled: StoreHub.isInstalled(modelData)
                readonly property bool getting: StoreHub.getBusy && StoreHub.getting === modelData.id

                width: cards.cardWidth
                height: cardCol.implicitHeight + 24
                radius: M3.rM + 4
                color: M3.surfaceC

                Column {
                    id: cardCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 12
                    spacing: 6

                    ClippingRectangle {
                        width: parent.width
                        height: width / 2
                        radius: M3.rM
                        color: M3.surfaceHigh
                        Icon {   // no picture (or it didn't load): the category's icon
                            anchors.centerIn: parent
                            visible: preview.status !== Image.Ready
                            name: ((StoreHub.index?.categories ?? []).find(c => c.id === card.modelData.category) ?? {}).icon ?? "image"
                            glyph: ""
                            size: 34
                            color: M3.primary
                        }
                        Image {
                            id: preview
                            anchors.fill: parent
                            source: StoreHub.preview(card.modelData.preview ?? "")
                            // banners (much wider than the card) are shown whole, screenshots fill it
                            fillMode: Image.PreserveAspectCrop
                            onStatusChanged: if (status === Image.Ready && implicitWidth / Math.max(1, implicitHeight) > 2.6)
                                fillMode = Image.PreserveAspectFit
                            asynchronous: true
                            cache: true
                            sourceSize.width: 600
                        }
                    }
                    T { width: parent.width; text: card.modelData.name; font.pixelSize: 15; font.weight: Font.DemiBold; elide: Text.ElideRight }
                    T { width: parent.width; text: `by ${card.modelData.author}  ·  ${card.modelData.license ?? "?"}`; color: M3.inkDim; font.pixelSize: 12; elide: Text.ElideRight }
                    T { kind: "reading"; width: parent.width; text: card.modelData.about ?? ""; color: M3.inkDim; font.pixelSize: 12; wrapMode: Text.WordWrap; maximumLineCount: 3; elide: Text.ElideRight }
                    Row {
                        anchors.right: parent.right
                        spacing: 6
                        Btn {
                            variant: "text"
                            text: "Page"
                            sym: "open_in_new"
                            onClicked: Qt.openUrlExternally(card.modelData.url)
                        }
                        Btn {
                            primary: !card.isInstalled && !card.getting
                            opacity: card.isInstalled || card.getting || !StoreHub.getBusy ? 1 : 0.5
                            sym: card.getting ? "hourglass_top" : card.modelData.builtin ? "settings" : card.isInstalled ? "check" : "download"
                            text: card.getting ? "Getting…" : card.modelData.builtin ? "Open" : card.isInstalled ? "Installed" : "Get"
                            onClicked: {
                                Sfx.play("click");
                                if (card.getting)
                                    return;
                                if (card.modelData.builtin)   // part of Aether: its pages are right here
                                    AetherSettings.open(card.modelData.builtin);
                                else if (!card.isInstalled)
                                    StoreHub.get(card.modelData);
                                else if (StoreHub.isShell(card.modelData))
                                    AetherSettings.open("configs");
                            }
                        }
                    }
                }
            }
        }
    }

    SectionTitle {
        text: "Get a rice"
        sub: "A GitHub repo or git link of someone's dotfiles, a .zip link, or a folder / .zip on this PC. Aether finds the parts it knows (Hyprland, shells' settings, terminals, fastfetch, browser themes, Quickshell configs, wallpapers...)"
    }
    ActionRow {
        label: "Link or file"
        desc: StoreHub.status || "Everything it replaces is backed up first"
        Field {
            id: linkField
            width: Math.min(340, page.width * 0.32)
            placeholder: "https://github.com/someone/dotfiles"
            onAccepted: StoreHub.look(text)
        }
        Btn {
            primary: true
            sym: StoreHub.storeBusy ? "hourglass_top" : "travel_explore"
            text: StoreHub.storeBusy ? "Working…" : "Look inside"
            onClicked: { Sfx.play("click"); StoreHub.look(linkField.text); }
        }
    }
    ActionRow {   // after installing a Hyprlock style
        id: lockRow
        visible: StoreHub.gotLock
        readonly property bool using: Cae.WinSettings.mixLock === "user:Hyprlock"
        label: "Use it as your lock screen"
        desc: using ? "Your lock screen is Hyprlock - it shows the style you just installed" : "Lock screen > Hyprlock draws ~/.config/hypr/hyprlock.conf, the style you just installed"
        Btn {
            primary: !lockRow.using
            sym: lockRow.using ? "check" : "lock"
            text: lockRow.using ? "In use" : "Use it"
            onClicked: Cae.WinSettings.mixLock = "user:Hyprlock"
        }
    }

    // Get / Look inside fills the picker below the list: bring it into view, the button gives no other sign
    Connections {
        target: StoreHub
        function onScanChanged(): void {
            if (StoreHub.scan)
                Qt.callLater(() => page.reveal(whatsIn));
        }
    }

    SectionTitle {
        id: whatsIn
        visible: !!StoreHub.scan
        text: StoreHub.scan ? `What's in ${StoreHub.scan.name}` : ""
        sub: "Switch off what you don't want"
    }
    Repeater {
        model: StoreHub.scan ? StoreHub.scan.parts : []
        ActionRow {
            id: partRow
            required property var modelData
            label: modelData.label || modelData.type || ""
            desc: (modelData.path || "the whole thing") + (modelData.type === "quickshell" ? " - a whole shell made for Linux: may need porting to run on Windows" : modelData.type === "hypr" ? " - keys, looks and rules for AetherWM; programs it starts are Linux ones, so those lines are turned off" : modelData.type === "hyprlock" ? " - a lock screen (one at a time); its fonts are installed for you" : "")
            Tog {
                checked: StoreHub.picked.includes(StoreHub.key(partRow.modelData))
                onToggled: v => StoreHub.togglePart(partRow.modelData, v)
            }
        }
    }
    ActionRow {
        visible: !!StoreHub.scan
        label: "Install what's switched on"
        desc: "Everything it replaces is backed up first - Uninstall puts your setup back exactly"
        Btn {
            primary: true
            opacity: StoreHub.picked.length > 0 && !StoreHub.storeBusy ? 1 : 0.5
            sym: "download_done"
            text: StoreHub.storeBusy ? "Working…" : "Install"
            onClicked: { Sfx.play("click"); if (!StoreHub.storeBusy) StoreHub.installPicked(); }
        }
    }

    SectionTitle {
        visible: StoreHub.installed.length > 0
        text: "Installed"
        sub: "Uninstall puts the files it replaced back"
    }
    Repeater {
        model: StoreHub.installed
        ActionRow {
            id: riceRow
            required property var modelData
            label: modelData.name
            desc: `${[].concat(modelData.parts ?? []).join(", ")}  ·  ${String(modelData.installed ?? "").replace("T", " ")}`
            Btn {
                variant: StoreHub.confirm === riceRow.modelData.id ? "danger" : "tonal"
                sym: StoreHub.confirm === riceRow.modelData.id ? "warning" : "delete"
                text: StoreHub.confirm === riceRow.modelData.id ? "Sure? Puts your files back" : "Uninstall"
                onClicked: { Sfx.play("click"); StoreHub.uninstall(riceRow.modelData.id); }
            }
        }
    }
}
