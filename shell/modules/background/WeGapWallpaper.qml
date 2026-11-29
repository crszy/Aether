pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.components.containers
import qs.services

// Aether: while Wallpaper Engine shows, every shell's wallpaper is turned off (it would cover WE). WE often has a
// wallpaper on one monitor only, so the other screens went black. This keeps Aether's current wallpaper on the
// screens WE is not drawing on (WinSettings.weRects, read from WE's own desktop windows).
Variants {
    model: Quickshell.screens.filter(s => !WinSettings.weCovers(s))

    StyledWindow {
        id: win

        required property ShellScreen modelData

        screen: modelData
        name: "we-gap-wallpaper"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Background
        color: "black"

        anchors.top: true
        anchors.bottom: true
        anchors.left: true
        anchors.right: true

        Image {
            anchors.fill: parent
            asynchronous: true
            cache: false
            fillMode: Image.PreserveAspectCrop
            sourceSize.width: win.modelData.width
            sourceSize.height: win.modelData.height
            source: Wallpapers.actualCurrent ? "file:///" + Wallpapers.actualCurrent.split("\\").join("/").replace(/^file:\/+/, "") : ""
        }
    }
}
