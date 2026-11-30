// Aether shell (AGPL-3.0-or-later). The system as a card (the side rail's system panel): CPU, memory and GPU
// rings with their details (name, cores / threads, GB used, GPU memory and temperature) and a graph of the last
// minute under each. The GPU row only shows with an NVIDIA card (nvidia-smi).
pragma ComponentBehavior: Bound

import QtQuick
import qs.services

Item {
    id: card
    property bool dark: false
    readonly property color fg: dark ? "#ffffff" : AetherStyle.textMain
    readonly property color sub: dark ? Qt.rgba(1, 1, 1, 0.6) : AetherStyle.textSub
    readonly property color tile: dark ? Qt.rgba(1, 1, 1, 0.07) : Qt.alpha(AetherStyle.palette.m3surfaceContainerHigh, 0.8)
    readonly property var st: AetherStats

    Component.onCompleted: AetherStats.users++
    Component.onDestruction: AetherStats.users--

    readonly property var rows: {
        const r = [
            { icon: "memory", name: "CPU", value: st.cpu, hist: st.cpuHist,
              line1: st.cpuName !== "" ? st.cpuName : "Processor",
              line2: st.cores > 0 ? st.cores + " cores · " + st.threads + " threads" : "" },
            { icon: "memory_alt", name: "Memory", value: st.ram, hist: st.ramHist,
              line1: st.ramUsedGb.toFixed(1) + " of " + st.ramTotalGb.toFixed(1) + " GB used",
              line2: (st.ramTotalGb - st.ramUsedGb).toFixed(1) + " GB free" }
        ];
        if (st.hasGpu)
            r.push({ icon: "developer_board", name: "GPU", value: st.gpu, hist: st.gpuHist,
                     line1: st.gpuName,
                     line2: st.gpuMemUsed.toFixed(1) + " / " + st.gpuMemTotal.toFixed(1) + " GB · " + st.gpuTemp + "°C" });
        return r;
    }

    Column {
        width: parent.width
        spacing: 10
        Repeater {
            model: card.rows
            Rectangle {
                id: row
                required property var modelData
                width: parent.width
                height: Math.max(118, (card.height - 20) / 3 - 4)
                radius: 18
                color: card.tile
                ARing {
                    id: ring
                    x: 14
                    y: 14
                    size: 62
                    thickness: 6
                    value: row.modelData.value
                    label: row.modelData.value + "%"
                    track: Qt.alpha(card.fg, 0.14)
                }
                Column {
                    x: ring.x + ring.width + 14
                    y: 16
                    width: parent.width - x - 14
                    spacing: 2
                    Row {
                        spacing: 6
                        ASym { text: row.modelData.icon; size: 16; color: AetherStyle.primary }
                        ATxt { text: row.modelData.name; font.pixelSize: 14; font.weight: Font.Bold; color: card.fg }
                    }
                    ATxt { width: parent.width; text: row.modelData.line1; font.pixelSize: 12; color: card.fg }
                    ATxt { width: parent.width; text: row.modelData.line2; font.pixelSize: 11; color: card.sub; visible: text !== "" }
                }
                ASpark {
                    x: 14
                    width: parent.width - 28
                    y: ring.y + ring.height + 8
                    height: parent.height - y - 10
                    values: row.modelData.hist
                    colour: row.modelData.value > 85 ? AetherStyle.errorAccent : AetherStyle.primary
                }
            }
        }
    }
}
