// The launcher, drawn the way the shell that draws it draws it - not a search pill with a row of icons.
// DarkShadowShell's launcher (dss/Launcher.qml) is a Rofi card: 620 px wide, 18 px corners, a 50 px search field
// at the top, rows of 47 px with the app's own icon on the left and one row picked out in white. Caelestia's
// (modules/launcher) is the M3 list with the search bar at the bottom. The numbers below are those launchers'
// own, and the names and icons are your real desktop entries, so the shape here is the shape you get.
import QtQuick
import Quickshell
import qs.services as Cae

Item {
    id: root

    readonly property string mix: String(Cae.WinSettings.mixLauncher || "")
    readonly property bool dss: root.mix === "dss"
    readonly property string who: {
        switch (root.mix) {
        case "": return "";
        case "off": return "";
        case "aether": return "Aether";
        case "caelestia": return "Caelestia";
        case "dss": return "DarkShadowShell";
        case "ryoku": return "Ryoku";
        case "wing": return "Wing";
        }
        return root.mix;
    }
    readonly property string wall: {
        const own = String(Cae.RiceFile.value("wall.launcher") || "");
        return own !== "" ? own : String(Cae.RiceFile.value("wall.desktop") || "");
    }

    // the launcher's own geometry (dss/Launcher.qml: pad, inputH, rowH, width, radius, nlines)
    readonly property real cardW: 620
    readonly property real pad: 14
    readonly property real inputH: 50
    readonly property real rowH: 48
    readonly property real rad: 18
    readonly property real fx: 13 / 255
    readonly property real alpha: 0.86

    // your apps, the way the launcher lists them with nothing typed: by name, favourites first
    readonly property var favs: {
        const v = Cae.RiceFile.value("caelestia.launcher.favouriteApps");
        return Array.isArray(v) ? v.map(String) : [];
    }
    readonly property var apps: {
        const all = DesktopEntries.applications ? DesktopEntries.applications.values : [];
        const out = [];
        for (let i = 0; i < all.length; i++) {
            const e = all[i];
            if (e && !e.noDisplay && String(e.name || "") !== "")
                out.push(e);
        }
        out.sort(function(a, b) {
            const af = root.favs.indexOf(String(a.id)), bf = root.favs.indexOf(String(b.id));
            if ((af >= 0) !== (bf >= 0))
                return af >= 0 ? -1 : 1;
            if (af >= 0 && bf >= 0 && af !== bf)
                return af - bf;
            return String(a.name).localeCompare(String(b.name));
        });
        return out;
    }
    // the launcher's own list length is 8 (rs.lines); five is what fits here at a readable size
    property int shownRows: 5
    readonly property var rows: root.apps.slice(0, Math.max(3, root.shownRows))
    // one row is picked, the way the real launcher picks one under the pointer or the arrow keys
    readonly property int sel: Math.min(3, Math.max(0, root.rows.length - 1))

    readonly property real cardH: 2 * root.pad + root.inputH + 10 + root.rows.length * root.rowH
    // the panel lives in the band between the label row and the line of numbers, never over either
    readonly property real headBand: 30
    readonly property real footBand: 26
    readonly property real fit: Math.min(1, (root.width - 120) / root.cardW,
        (root.height - root.headBand - root.footBand - 8) / root.cardH)

    readonly property string facts: root.dss
        ? Math.round(root.cardW) + " px wide, " + Math.round(root.rad) + " px corners, " + Math.round(root.rowH) + " px rows - 8 lines, " + root.rows.length + " shown"
        : root.rows.length + " app rows, search at the bottom - Caelestia's list"

    Rectangle {   // the desktop behind it, the same one the launcher is drawn over
        anchors.fill: parent
        radius: M3.rM
        clip: true
        color: M3.alpha(M3.primary, 0.16)
        border.width: 1
        border.color: M3.alpha(M3.ink, 0.13)

        Image {
            anchors.fill: parent
            source: root.wall !== "" ? "file:///" + root.wall.split("\\").join("/") : ""
            sourceSize.width: 900
            asynchronous: true
            fillMode: Image.PreserveAspectCrop
            opacity: 0.75
        }
        Rectangle {
            anchors.fill: parent
            visible: root.wall === ""
            gradient: Gradient {
                GradientStop { position: 0; color: M3.alpha(M3.primary, 0.5) }
                GradientStop { position: 1; color: M3.alpha(M3.secondaryContainer, 0.5) }
            }
        }

        T {
            x: 14
            y: 11
            text: "The launcher"
            font.pixelSize: 11
            font.weight: Font.Medium
            color: M3.inkDim
        }
        T {
            anchors.right: parent.right
            anchors.rightMargin: 14
            anchors.top: parent.top
            anchors.topMargin: 11
            width: parent.width - 220
            horizontalAlignment: Text.AlignRight
            text: root.who === "" ? "not drawn" : root.who
            font.pixelSize: 11
            color: root.who === "" ? M3.inkDim : M3.primary
            elide: Text.ElideRight
        }

        // the panel itself, at the launcher's real size, shrunk only as far as the card needs
        Item {
            id: stage
            width: root.cardW
            height: root.cardH
            x: (root.width - root.cardW) / 2
            // the centre of the band, so the panel cannot reach the label above or the numbers below
            y: root.headBand + (root.height - root.headBand - root.footBand) / 2 - root.cardH / 2
            scale: root.fit

            Rectangle {
                id: card
                anchors.fill: parent
                radius: root.dss ? root.rad : M3.rXL
                color: root.dss ? Qt.rgba(root.fx, root.fx, root.fx, root.alpha) : M3.alpha(M3.surface, 0.96)
                border.width: 1
                border.color: root.dss ? Qt.rgba(1, 1, 1, 0.10) : M3.alpha(M3.ink, 0.13)
            }

            // the search field: at the top in the Rofi card, at the bottom in Caelestia's list
            Rectangle {
                id: field
                x: root.pad
                width: parent.width - 2 * root.pad
                height: root.inputH
                y: root.dss ? root.pad : parent.height - root.pad - root.inputH
                radius: root.dss ? Math.max(8, root.rad - 6) : M3.rL
                color: root.dss ? Qt.rgba(26 / 255, 26 / 255, 26 / 255, 0.95) : M3.alpha(M3.surfaceHigh, 0.95)

                T {
                    id: hint
                    x: 18
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Search"
                    font.pixelSize: root.dss ? 17 : 13
                    color: root.dss ? "#8a8a8a" : M3.inkDim
                }
                // the caret, so it reads as a field you can type in rather than a picture of one
                Rectangle {
                    x: 18
                    anchors.verticalCenter: parent.verticalCenter
                    width: 2
                    height: root.dss ? 22 : 18
                    color: root.dss ? "#F6F5F4" : M3.ink
                    SequentialAnimation on opacity {
                        running: root.visible
                        loops: Animation.Infinite
                        NumberAnimation { to: 0; duration: 520; easing.type: Easing.InOutQuad }
                        NumberAnimation { to: 1; duration: 520; easing.type: Easing.InOutQuad }
                    }
                }
            }

            // the list: real apps, their own icons, the row the launcher would have picked in white
            Column {
                x: root.pad
                y: root.dss ? root.pad + root.inputH + 10 : root.pad
                width: parent.width - 2 * root.pad
                spacing: 0

                Repeater {
                    model: root.rows
                    Item {
                        id: row
                        required property var modelData
                        required property int index
                        width: field.width
                        height: root.rowH

                        Rectangle {
                            anchors.fill: parent
                            visible: row.index === root.sel
                            radius: root.dss ? Math.max(6, root.rad - 8) : M3.rL
                            color: root.dss ? "#F6F5F4" : M3.alpha(M3.ink, 0.08)
                        }
                        Image {
                            id: ico
                            x: 14
                            anchors.verticalCenter: parent.verticalCenter
                            width: root.dss ? 29 : 24
                            height: width
                            sourceSize.width: width * 2
                            sourceSize.height: width * 2
                            asynchronous: true
                            source: Quickshell.iconPath(String(row.modelData.icon || ""), "application-x-executable")
                        }
                        T {
                            x: ico.x + ico.width + 16
                            width: parent.width - x - 16
                            anchors.verticalCenter: parent.verticalCenter
                            text: String(row.modelData.name || "")
                            font.pixelSize: root.dss ? 17 : 13
                            color: row.index === root.sel
                                ? (root.dss ? "#0d0d0d" : M3.ink)
                                : (root.dss ? "#e4e2e0" : M3.inkDim)
                            elide: Text.ElideRight
                        }
                    }
                }
            }
        }

        T {
            visible: root.rows.length === 0
            anchors.centerIn: parent
            text: "no apps to list yet"
            font.pixelSize: 11
            color: M3.inkDim
        }

        T {
            x: 14
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 8
            width: parent.width - 28
            text: root.facts
            font.pixelSize: 10
            color: M3.inkDim
            elide: Text.ElideRight
        }

        // the preview is a picture of the launcher: nothing in it opens a panel or changes a setting
        MouseArea {
            anchors.fill: parent
            z: 99
            onClicked: {}
        }
    }
}
