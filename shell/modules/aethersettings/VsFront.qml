// The front of the select screen (Prefs.vsMenu), over the pages: the camera kick when you change section or tab and
// the command bar, whose keycaps are buttons too (Q E / A D / Ctrl F / Esc, the same as the keys).
// sx / sy: the shake, the window applies it to the layers under this.
import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import "catalog.js" as Cat

Item {
    id: f

    property var win: null
    property var fx: null
    property bool running: true
    property real leftW: 340
    property real px: 0
    property var chr: null            // VsChar: its VFX kinds and tint flavour the hit
    readonly property color hot: M3.vsHot
    readonly property color ink: "#F4F2EE"
    readonly property color base: M3.wallDeep
    readonly property int gi: win ? win.cur.groupIdx : 0
    readonly property int idx: win ? win.curIdx : 0
    property real sx: 0
    property real sy: 0

    // the hit: just the camera kicking, hard and short (a section kicks harder than a tab). The character does
    // its own impact frame; nothing generated flies about.
    function hit(big) {
        kick = big ? 1 : 0.45;
        shake.restart();
    }
    property real kick: 1
    // one hit per change: big when the section changed, small for a tab
    property int lastG: -1
    onIdxChanged: {
        const g = win ? win.cur.groupIdx : 0;
        if (running) hit(g !== lastG);
        lastG = g;
    }
    Component.onCompleted: lastG = gi

    // ── shake: three hard frames, no easing tail ──
    SequentialAnimation {
        id: shake
        PropertyAction { target: f; property: "sx"; value: -7 * f.kick }
        PropertyAction { target: f; property: "sy"; value: 3 * f.kick }
        PauseAnimation { duration: 33 }
        PropertyAction { target: f; property: "sx"; value: 5 * f.kick }
        PropertyAction { target: f; property: "sy"; value: -2 * f.kick }
        PauseAnimation { duration: 33 }
        PropertyAction { target: f; property: "sx"; value: -2 * f.kick }
        PropertyAction { target: f; property: "sy"; value: 1 * f.kick }
        PauseAnimation { duration: 33 }
        PropertyAction { target: f; property: "sx"; value: 0 }
        PropertyAction { target: f; property: "sy"; value: 0 }
    }

    // a keycap clicked: the same as the key
    function press(k) {
        if (!win) return;
        if (k === "Q") win.navSection(-1);
        else if (k === "E") win.navSection(1);
        else if (k === "A") win.navTab(-1);
        else if (k === "D") win.navTab(1);
        else if (k === "Ctrl F") win.navSearch();
        else if (k === "Esc") win.navBack();
        else if (k === "F2") Prefs.setVsMenu(false);
    }

    // ── the command bar: quiet, rounded keys ──
    Item {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: 44
        Row {
            x: 24
            anchors.verticalCenter: parent.verticalCenter
            spacing: 22
            Repeater {
                model: [{ k: ["Q", "E"], t: "Section" }, { k: ["A", "D"], t: "Tab" }, { k: ["Ctrl F"], t: "Search" }, { k: ["Esc"], t: "Back" }, { k: ["F2"], t: "Classic menu" }]
                Row {
                    id: cmd
                    required property var modelData
                    spacing: 5
                    Repeater {
                        model: cmd.modelData.k
                        Rectangle {
                            id: cap
                            required property string modelData
                            width: Math.max(26, kt.implicitWidth + 16)
                            height: 26
                            radius: 8
                            y: ma.pressed ? 2 : 0
                            color: ma.pressed ? M3.alpha(f.hot, 0.35) : M3.alpha(M3.ink, ma.containsMouse ? 0.16 : 0.08)
                            border.width: 1
                            border.color: ma.containsMouse ? M3.alpha(f.hot, 0.8) : M3.alpha(M3.ink, 0.14)
                            // the key's bottom edge, gone while it is held down
                            Rectangle { z: -1; x: 0; y: 2; width: parent.width; height: parent.height; radius: parent.radius; color: Qt.rgba(0, 0, 0, 0.45); visible: !ma.pressed }
                            Text { id: kt; anchors.centerIn: parent; text: cap.modelData; font.family: Fonts.ui; font.weight: Font.DemiBold; font.pixelSize: 11; color: M3.ink }
                            MouseArea {
                                id: ma
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: f.press(cap.modelData)
                            }
                        }
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        leftPadding: 3
                        text: cmd.modelData.t
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: f.press(cmd.modelData.k[cmd.modelData.k.length - 1]) }
                        font.family: Fonts.ui
                        font.pixelSize: 12
                        color: M3.inkDim
                    }
                }
            }
        }
        DragHandler {
            target: null
            onActiveChanged: if (active) f.Window.window.startSystemMove()
        }
    }
}
