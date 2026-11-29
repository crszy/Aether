pragma ComponentBehavior: Bound

// The one place Caelestia's picker learns how to look: edge, depth, size, shape, surface and dim all come from
// WinSettings (windows.json), and both the real panel (modules/launcher/LauncherPicker.qml) and its miniature in
// Settings (modules/aethersettings/PickerPreview.qml) put their content in here. Change a rule here and the preview
// and the real thing change together - they cannot drift.
import QtQuick
import Caelestia.Config
import qs.services

Item {
    id: root

    default property alias panelContent: holder.data

    property color surfaceColour: Colours.tPalette.m3surface
    property color outlineColour: Colours.palette.m3outlineVariant
    property color accentColour: Colours.palette.m3primary
    property real padding: Tokens.padding.large
    property real margin: 24
    property bool interactive: false     // the real picker closes when the desktop behind it is clicked

    signal backdropClicked()

    readonly property string edge: WinSettings.pickerEdge
    readonly property string depth: WinSettings.pickerDepth
    readonly property string size: WinSettings.pickerSize
    readonly property string shape: WinSettings.pickerShape
    readonly property string skin: WinSettings.pickerSkin
    readonly property string scrimStyle: WinSettings.pickerScrim
    readonly property bool lite: WinSettings.gameLiteShells

    readonly property bool vertical: edge === "left" || edge === "right"
    readonly property real tilt: depth === "flat" ? 0 : depth === "deep" ? 22 : 12
    readonly property real sizeScale: size === "small" ? 0.82 : size === "large" ? 1.18 : 1
    readonly property real scrimAlpha: lite || scrimStyle === "none" ? 0 : scrimStyle === "dark" ? 0.62 : 0.3
    readonly property int rounding: shape === "square" ? 0 : shape === "round" ? Tokens.rounding.extraLarge + 16 : Tokens.rounding.extraLarge

    Rectangle {   // the desktop behind, dimmed
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, root.scrimAlpha)

        MouseArea {
            anchors.fill: parent
            enabled: root.interactive
            onClicked: root.backdropClicked()
        }
    }

    Rectangle {
        id: card

        width: holder.width + root.padding * 2
        height: holder.height + root.padding

        // sits against the chosen edge
        x: root.edge === "left" ? root.margin
            : root.edge === "right" ? parent.width - width - root.margin
            : (parent.width - width) / 2
        y: root.edge === "top" ? root.margin
            : root.edge === "bottom" ? parent.height - height - root.margin
            : (parent.height - height) / 2

        // leans back into the screen from that edge
        transform: Rotation {
            origin.x: root.edge === "right" ? card.width : 0
            origin.y: root.edge === "top" ? 0 : card.height
            axis.x: root.vertical ? 0 : 1
            axis.y: root.vertical ? 1 : 0
            axis.z: 0
            angle: (root.edge === "left" || root.edge === "top") ? root.tilt : -root.tilt
        }
        scale: root.sizeScale
        // grow away from the edge it comes out of, so a big size never pushes it off-screen
        transformOrigin: root.edge === "left" ? Item.Left : root.edge === "right" ? Item.Right
            : root.edge === "top" ? Item.Top : Item.Bottom

        radius: root.rounding
        color: root.lite || root.skin === "surface" ? root.surfaceColour
            : root.skin === "glass" ? Qt.alpha(root.surfaceColour, 0.55)
            : Qt.alpha(root.surfaceColour, 0.35)
        border.width: root.skin === "surface" ? 1 : 1.5
        border.color: root.skin === "surface" ? Qt.alpha(root.outlineColour, 0.4)
            : root.skin === "glass" ? Qt.alpha(root.accentColour, 0.5)
            : Qt.alpha(root.outlineColour, 0.8)

        Item {
            id: holder

            anchors.centerIn: parent
            implicitWidth: childrenRect.width
            implicitHeight: childrenRect.height
        }
    }
}
