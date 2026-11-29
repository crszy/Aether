pragma ComponentBehavior: Bound

// What the shells cost right now, so choosing a heavier look is a number you can watch rather than a surprise
// later. RAM and CPU are the shell processes themselves; GPU is how busy the card is overall.
import QtQuick
import qs.services as Cae

Rectangle {
    id: root

    readonly property string dash: "—"

    width: parent ? parent.width : 0
    height: 54
    radius: M3.rM
    color: M3.surfaceC

    // sample only while this strip is on screen
    Binding {
        target: Cae.ShellCost
        property: "wanted"
        value: root.visible
    }

    function mb(v: int): string {
        if (v < 0)
            return root.dash;
        return v >= 1024 ? (Math.round(v / 102.4) / 10) + " GB" : v + " MB";
    }
    function pct(v: int): string {
        return v < 0 ? root.dash : v + "%";
    }

    T {
        anchors.left: parent.left
        anchors.leftMargin: 18
        anchors.verticalCenter: parent.verticalCenter
        text: "This desktop is using"
        font.pixelSize: 13
        color: M3.inkDim
    }

    Row {
        anchors.right: parent.right
        anchors.rightMargin: 18
        anchors.verticalCenter: parent.verticalCenter
        spacing: 22

        Row {
            spacing: 6
            anchors.verticalCenter: parent.verticalCenter
            T { anchors.verticalCenter: parent.verticalCenter; text: "RAM"; font.pixelSize: 12; color: M3.inkDim }
            T { anchors.verticalCenter: parent.verticalCenter; text: root.mb(Cae.ShellCost.ramMB); font.pixelSize: 13; font.weight: Font.Medium }
        }
        Row {
            spacing: 6
            anchors.verticalCenter: parent.verticalCenter
            T { anchors.verticalCenter: parent.verticalCenter; text: "CPU"; font.pixelSize: 12; color: M3.inkDim }
            T { anchors.verticalCenter: parent.verticalCenter; text: root.pct(Cae.ShellCost.cpuPct); font.pixelSize: 13; font.weight: Font.Medium }
        }
        Row {
            spacing: 6
            anchors.verticalCenter: parent.verticalCenter
            T { anchors.verticalCenter: parent.verticalCenter; text: "GPU"; font.pixelSize: 12; color: M3.inkDim }
            T { anchors.verticalCenter: parent.verticalCenter; text: root.pct(Cae.ShellCost.gpuPct); font.pixelSize: 13; font.weight: Font.Medium }
        }
    }
}
