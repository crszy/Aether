// Aether shell (AGPL-3.0-or-later). Processor, memory and graphics as three rings with their numbers. Whoever shows
// it counts itself in AetherStats.users while it is on screen.
pragma ComponentBehavior: Bound

import QtQuick

Row {
    id: rings
    property real ringSize: 76
    spacing: 18
    component Ring: Column {
        id: rg
        property string name: ""
        property int used: 0
        property string note: ""
        spacing: 6
        function sweep() { ring.sweep(); }
        ARing {
            id: ring
            anchors.horizontalCenter: parent.horizontalCenter
            size: rings.ringSize
            thickness: 6
            value: rg.used
            label: (ring.sweeping ? Math.round(ring.shown) : rg.used) + "%"
        }
        ATxt { anchors.horizontalCenter: parent.horizontalCenter; text: rg.name; font.pixelSize: 12; font.weight: Font.DemiBold }
        ATxt { anchors.horizontalCenter: parent.horizontalCenter; text: rg.note; font.pixelSize: 11; opacity: 0.65 }
    }
    function sweep() {
        for (const c of children)
            if (c.sweep)
                c.sweep();
    }
    Component.onCompleted: if (AetherBarConfig.barMotion) sweep()

    Ring { name: "CPU"; used: AetherStats.cpu; note: AetherStats.threads > 0 ? AetherStats.threads + " threads" : " " }
    Ring { name: "Memory"; used: AetherStats.ram; note: AetherStats.ramUsedGb.toFixed(1) + " / " + Math.round(AetherStats.ramTotalGb) + " GB" }
    Ring {
        visible: AetherStats.hasGpu && AetherStats.gpu >= 0
        name: "Graphics"
        used: Math.max(0, AetherStats.gpu)
        note: AetherStats.gpuTemp > 0 ? AetherStats.gpuTemp + " °C" : AetherStats.gpuMemUsed > 0 ? AetherStats.gpuMemUsed.toFixed(1) + " GB" : " "
    }
}
