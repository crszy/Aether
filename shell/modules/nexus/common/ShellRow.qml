pragma ComponentBehavior: Bound

// RowButton with a shell's own logo where the icon goes: modules/nexus/assets/shells/<shell>.svg, else the one
// Aether Settings uses (modules/aethersettings/logos/<shell>.jpg/.png/.svg). A shell with no logo anywhere (Zenith)
// gets its initial in the scheme's colours.
import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import Quickshell.Windows as Win
import Caelestia.Config
import qs.components
import qs.services

ConnectedRect {
    id: root

    property string shell
    property alias text: label.text
    property alias subtext: subLabel.text
    property string trailingIcon

    readonly property string logo: {
        const own = Quickshell.shellPath(`modules/nexus/assets/shells/${shell}.svg`);
        if (Win.FsUtils.classify(own) === "file")
            return `file:///${own}`;
        // a square picture first (Aether's is aether.jpg; its aether.svg is Caelestia's mark)
        for (const ext of [".jpg", ".png", ".svg"]) {
            const f = Quickshell.shellPath(`modules/aethersettings/logos/${shell}${ext}`);
            if (Win.FsUtils.classify(f) === "file")
                return `file:///${f}`;
        }
        return "";
    }
    // logos drawn in black: lightened so they show on the dark rows (as Aether Settings does)
    readonly property bool darkLogo: shell === "serp"

    signal clicked(event: MouseEvent)

    Layout.fillWidth: true
    implicitHeight: row.implicitHeight + Tokens.padding.medium * 2

    StateLayer {
        onClicked: e => root.clicked(e)
    }

    RowLayout {
        id: row

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.margins: Tokens.padding.largeIncreased
        spacing: Tokens.spacing.medium

        Item {
            implicitWidth: 32
            implicitHeight: 32

            // Caelestia's own logo component, in the scheme's colours
            Logo {
                visible: root.shell === "caelestia"
                anchors.centerIn: parent
                width: parent.width
                height: width * implicitHeight / implicitWidth
            }
            Image {
                anchors.fill: parent
                visible: root.logo !== "" && root.shell !== "caelestia"
                source: root.logo
                sourceSize.width: 64
                sourceSize.height: 64
                fillMode: Image.PreserveAspectFit
                layer.enabled: root.darkLogo
                layer.effect: MultiEffect { brightness: 0.9 }
            }
            StyledRect {
                anchors.fill: parent
                visible: root.logo === ""
                radius: width / 2
                color: Colours.palette.m3secondaryContainer

                StyledText {
                    anchors.centerIn: parent
                    text: root.text.charAt(0)
                    color: Colours.palette.m3onSecondaryContainer
                    font: Tokens.font.body.medium
                }
            }
        }

        Column {
            Layout.fillWidth: true
            spacing: 0

            StyledText {
                id: label

                anchors.left: parent.left
                anchors.right: parent.right
                font: Tokens.font.body.small
                elide: Text.ElideRight
            }

            StyledText {
                id: subLabel

                anchors.left: parent.left
                anchors.right: parent.right
                visible: text
                color: Colours.palette.m3outline
                font: Tokens.font.label.small
                elide: Text.ElideRight
            }
        }

        MaterialIcon {
            visible: root.trailingIcon !== ""
            text: root.trailingIcon
            color: Colours.palette.m3onSurfaceVariant
            fontStyle: Tokens.font.icon.medium
        }
    }
}
