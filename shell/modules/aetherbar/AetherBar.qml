// Aether shell (AGPL-3.0-or-later). The Aether bar on every screen: along the top, left or right edge
// (`position`), with start / centre / end zones (Settings > Bar > Aether bar picks the widgets) in one of the
// looks AetherBarWindow.qml draws. The side rail (AetherRail.qml) is a second one of these bars.
// Shown while Mix & match > Bar is "aether".
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.services

Variants {
    model: Screens.screens

    AetherBarWindow {
        edge: AetherBarConfig.edgeNow
        moving: AetherBarConfig.moving
        look: AetherBarConfig.style
        thick: AetherBarConfig.barHeight
        barGap: AetherBarConfig.gap
        zoneNames: ["start", "center", "end"]
        reserveOn: AetherBarConfig.reserve
        hides: AetherBarConfig.autoHide
        ns: "aether-bar"
    }
}
