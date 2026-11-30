// Aether shell (AGPL-3.0-or-later). The side rail: a second Aether bar down the left (or right) edge of every
// screen (Settings > Aether shell > Bar > Side rail). It is the same bar as the top one, so every widget fits in
// it and each is picked one by one: its own top / middle / bottom zones (railStart / railItems / railEnd), its own
// look (`railStyle`: "black" = one solid pill, the rival look, or any bar style), width and gap. By default its
// middle holds the panel buttons (apps, forecast, stats, today) whose frosted panels slide out beside it
// (AetherPanel.qml). When the main bar is on the same edge the rail moves to the other one.
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.services

Variants {
    model: Screens.screens

    AetherBarWindow {
        edge: AetherBarConfig.railEdge
        look: AetherBarConfig.railStyle
        thick: AetherBarConfig.railWidth
        barGap: AetherBarConfig.railGap
        zoneNames: ["railStart", "railItems", "railEnd"]
        reserveOn: AetherBarConfig.railReserve
        hides: false
        ns: "aether-rail"
    }
}
