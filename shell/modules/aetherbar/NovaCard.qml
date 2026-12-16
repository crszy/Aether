// Aether shell (AGPL-3.0-or-later). NovaAPO in the dashboard: its effects on and off, the mic gain and an EQ.
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services

ColumnLayout {
    id: card

    readonly property var chain: NovaApo.chain
    function db(v) { return (v > 0 ? "+" : "") + Math.round(v * 10) / 10; }
    function hz(f) { return f >= 1000 ? Math.round(f / 100) / 10 + "k" : String(Math.round(f)); }

    spacing: 10
    enabled: NovaApo.editable

    RowLayout {
        Layout.fillWidth: true
        spacing: 10
        ASym { text: "mic"; size: 20; color: AetherStyle.primary }
        ALevel { Layout.fillWidth: true; value: (card.chain.gain + 20) / 40; onMoved: v => NovaApo.setGain(v * 40 - 20) }
        ATxt { Layout.preferredWidth: 56; horizontalAlignment: Text.AlignRight; text: card.db(card.chain.gain) + " dB" }
    }
    Flow {
        Layout.fillWidth: true
        spacing: 6
        // counted, not listed: a list would rebuild the button being pressed
        Repeater {
            model: card.chain.effects.length
            ABtn {
                required property int index
                readonly property var fx: card.chain.effects[index] ?? { line: -1, name: "", on: false }
                size: 28
                on: fx.on
                label: fx.name
                onClicked: NovaApo.toggle(fx.line)
            }
        }
    }
    Row {
        id: eq
        Layout.fillWidth: true
        Layout.fillHeight: true
        Repeater {
            model: card.chain.bands.length
            Item {
                id: band
                required property int index
                readonly property var b: card.chain.bands[index] ?? { freq: 0, gain: 0 }
                readonly property real at: 0.5 - Math.max(-12, Math.min(12, b.gain)) / 24     // 0 top, 1 bottom
                width: eq.width / Math.max(1, card.chain.bands.length)
                height: eq.height
                ATxt { anchors.horizontalCenter: parent.horizontalCenter; text: card.db(band.b.gain); font.pixelSize: 11; opacity: 0.7 }
                Item {
                    id: track
                    anchors.fill: parent
                    anchors.topMargin: 24
                    anchors.bottomMargin: 24
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 5
                        height: parent.height
                        radius: 2.5
                        color: Qt.alpha(AetherStyle.textMain, 0.14)
                    }
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 5
                        radius: 2.5
                        y: parent.height * Math.min(0.5, band.at)
                        height: parent.height * Math.abs(0.5 - band.at)
                        color: AetherStyle.primary
                    }
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: parent.height * band.at - height / 2
                        width: bm.containsMouse || bm.pressed ? 18 : 14
                        height: width
                        radius: width / 2
                        color: AetherStyle.primary
                        Behavior on width { NumberAnimation { duration: 120 } }
                    }
                }
                ATxt { anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; text: card.hz(band.b.freq); font.pixelSize: 11; opacity: 0.7 }
                MouseArea {
                    id: bm
                    anchors.fill: track
                    hoverEnabled: true
                    preventStealing: true
                    cursorShape: Qt.PointingHandCursor
                    function put(y) { NovaApo.setBand(band.index, 12 - 24 * Math.max(0, Math.min(1, y / height))); }
                    onPressed: m => put(m.y)
                    onPositionChanged: m => { if (pressed) put(m.y); }
                    onDoubleClicked: NovaApo.setBand(band.index, 0)
                }
            }
        }
    }
    Row {
        spacing: 8
        ABtn { size: 30; icon: "restart_alt"; label: "Flat EQ"; onClicked: NovaApo.flat() }
        ABtn {
            size: 30
            icon: "open_in_new"
            label: "Open NovaAPO"
            onClicked: {
                NovaApo.open();
                AetherBarConfig.popClose();
            }
        }
    }
}
