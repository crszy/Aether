pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import qs.components.containers
import qs.services
import qs.modules.bar as Bar

Scope {
    id: root

    required property ShellScreen screen
    required property Bar.BarWrapper bar

    ExclusionZone {
        anchors.left: true
        exclusiveZone: root.bar.exclusiveZone
    }

    ExclusionZone {
        anchors.top: true
        // Aether: another shell's bar reserves the top itself
        exclusiveZone: WinSettings.mixBar !== "caelestia" ? 0 : contentItem.Config.border.thickness
    }

    ExclusionZone {
        anchors.right: true
    }

    ExclusionZone {
        anchors.bottom: true
    }

    component ExclusionZone: StyledWindow {
        screen: root.screen
        name: "border-exclusion"
        exclusiveZone: WinSettings.screenFrame ? contentItem.Config.border.thickness : 0
        mask: Region {}
        implicitWidth: 1
        implicitHeight: 1
    }
}
