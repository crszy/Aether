// Aether shell (AGPL-3.0-or-later). The panel that slides out of the bar for the widget under the pointer, the way
// Caelestia's bar does it: one panel for every widget, which moves along the bar and changes size as the pointer
// does, while its contents crossfade. Caelestia's own popouts fill it (sound, network, Bluetooth, power mode); the
// middle of the bar opens BarDash. AetherBarWindow decides what is open (`host.popName`) and where (`host.popAt`).
// The window starts `lap` px inside the bar's inner edge, so the panel comes out from behind the bar and covers the
// bar's outline where they meet; two concave corners (`ear`) carry the bar's edge into the panel's.
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import Caelestia.Config
import qs.components
import qs.components.effects
import qs.services
import qs.modules.bar.popouts as BP

PanelWindow {
    id: pop

    required property var host
    readonly property bool vertical: host.vertical
    readonly property string edge: host.edge
    readonly property real lap: 2
    readonly property real inset: host.gap + host.h - lap
    // a bar of separate pills has no straight edge to flow out of
    readonly property real ear: host.pills || host.minimal ? 0 : 20
    readonly property real corner: 20
    readonly property real room: 24                    // past the panel, for its shadow
    readonly property bool open: host.popName !== ""
    readonly property bool hovered: panelHover.hovered
    // a slider held with the pointer off the panel, or someone typing in it: stay
    readonly property bool busy: held.active || (panel.Window.active && (ps.currentName === "wirelesspassword" || (dashL.item !== null && dashL.item.typing)))

    readonly property bool springy: AetherBarConfig.barMotion
    property real t: open ? 1 : 0
    Behavior on t {
        NumberAnimation {
            duration: pop.open ? (pop.springy ? 460 : 380) : 200
            easing.type: pop.open ? (pop.springy ? Easing.OutBack : Easing.OutCubic) : Easing.InCubic
            easing.overshoot: 1.2
        }
    }
    onTChanged: if (t === 0 && !open) ps.currentName = "";

    BP.PopoutState {
        id: ps
        onDetachRequested: mode => {
            const page = ({ audio: "sound", bluetooth: "bluetooth", network: "network-status" })[mode];
            if (page)
                Quickshell.execDetached(["explorer.exe", "ms-settings:" + page]);
            AetherBarConfig.popClose();
        }
    }
    function take() {
        if (host.popName !== "")
            ps.currentName = host.popName;
    }
    Connections {
        target: pop.host
        function onPopNameChanged() { pop.take(); }
    }
    Component.onCompleted: take()

    screen: host.modelData
    visible: t > 0.001
    color: "transparent"
    anchors { top: true; bottom: pop.vertical; left: pop.edge !== "right"; right: pop.edge !== "left" }
    margins.left: edge === "left" ? inset : 0
    margins.right: edge === "right" ? inset : 0
    margins.top: vertical ? 0 : inset
    implicitWidth: 840 + room
    implicitHeight: Math.min(700, host.modelData.height - inset) + room
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.namespace: "aether-bar-popout"
    WlrLayershell.keyboardFocus: open && (ps.currentName === "dash" || ps.currentName === "wirelesspassword") ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    contentItem.Config.screen: host.modelData.name
    contentItem.Tokens.screen: host.modelData.name
    mask: Region { item: panel }

    // The panel's body: the bar's own glass, tint and light edge, drawn as one shape with the corners that flow into the
    // bar and the shadow. It reaches under the bar by one corner radius, so it is square where it leaves the bar.
    LiquidGlass {
        id: body
        readonly property bool glassy: pop.host.glassOn && pop.host.wallSource !== ""
        // how much of the panel is out: the corners grow with it
        readonly property real out: (pop.vertical ? panel.width : panel.height) - panel.slide
        readonly property real earNow: Math.max(0, Math.min(pop.ear, out * 0.5))
        x: !pop.vertical ? panel.x - pop.room : pop.edge === "left" ? 0 : pop.width - width
        y: pop.vertical ? panel.y - pop.room : 0
        width: pop.vertical ? pop.lap + panel.width + pop.room : panel.width + pop.room * 2
        height: pop.vertical ? panel.height + pop.room * 2 : pop.lap + panel.height + pop.room
        visible: out > 0
        shape: Qt.rect(panel.x - x - (pop.edge === "left" ? pop.corner : 0), panel.y - y - (pop.vertical ? 0 : pop.corner),
            panel.width + (pop.vertical ? pop.corner : 0), panel.height + (pop.vertical ? 0 : pop.corner))
        attach: pop.edge === "left" ? Qt.vector4d(1, 0, pop.lap, earNow)
            : pop.edge === "right" ? Qt.vector4d(-1, 0, pop.lap - width, earNow) : Qt.vector4d(0, 1, pop.lap, earNow)
        shadow: 0.35
        radius: pop.corner
        bezel: 10
        refraction: glassy ? pop.host.glassBend : 0
        rim: glassy ? pop.host.glassRim : 0.2
        blur: pop.host.glassBlur
        source: glassy ? pop.host.wallSource : ""
        screenSize: Qt.size(pop.host.modelData.width, pop.host.modelData.height)
        windowOrigin: Qt.point(pop.edge === "left" ? pop.inset : pop.edge === "right" ? pop.host.modelData.width - pop.inset - pop.width : 0, pop.vertical ? 0 : pop.inset)
        tint: glassy ? pop.host.glassTint : pop.host.fill
        opacity: glassy ? 1 : Math.max(0.9, AetherBarConfig.barOpacity)
    }

    Item {
        id: panel

        readonly property real pad: Tokens.padding.large
        readonly property Item cur: {
            for (let i = 0; i < stack.children.length; i++)
                if (stack.children[i].isCur === true)
                    return stack.children[i];
            return null;
        }
        readonly property real along: vertical ? height : width
        readonly property bool vertical: pop.vertical
        // along the bar: on its widget, but never past the straight part of the bar
        readonly property real want: pop.host.popAt - (vertical ? targetH : targetW) / 2
        readonly property real targetW: cur ? cur.implicitWidth + pad * 2 : 0
        readonly property real targetH: cur ? cur.implicitHeight + pad * 2 : 0
        readonly property real lo: pop.host.stripAt + pop.host.pillR + pop.ear
        readonly property real hi: pop.host.stripAt + pop.host.stripLen - pop.host.pillR - pop.ear - (vertical ? targetH : targetW)
        property real at: Math.max(lo, Math.min(want, hi))
        // past 1 (the spring) it goes on out by at most a few px: the corners into the bar are deeper than that
        readonly property real slide: pop.t <= 1 ? (1 - pop.t) * ((vertical ? width : height) + 8) : -(pop.t - 1) * 60
        // an open panel moves and grows; one that was shut starts at the right place and size
        readonly property bool morph: pop.t > 0.25

        width: targetW
        height: targetH
        x: !vertical ? at : pop.edge === "left" ? pop.lap - slide : pop.width - pop.lap - width + slide
        y: vertical ? at : pop.lap - slide

        Behavior on at { enabled: panel.morph; Anim {} }
        Behavior on width { enabled: panel.morph; Anim {} }
        Behavior on height { enabled: panel.morph; Anim {} }

        HoverHandler { id: panelHover; enabled: pop.open }
        PointHandler { id: held; acceptedButtons: Qt.LeftButton }

        MouseArea { anchors.fill: parent }     // clicks in the panel stay in it

        Item {
            id: stack
            anchors.fill: parent
            anchors.margins: panel.pad
            clip: true
            focus: true
            Keys.onEscapePressed: AetherBarConfig.popClose()

            component Pop: Loader {
                id: pl
                property string name: ""
                property bool keep: false           // stays loaded once opened
                property bool used: false
                readonly property bool isCur: ps.currentName === name
                onIsCurChanged: if (isCur) used = true
                anchors.centerIn: parent
                active: isCur || fade > 0.01 || (keep && used)
                property real fade: isCur ? 1 : 0
                Behavior on fade { NumberAnimation { duration: pl.isCur ? 260 : 120; easing.type: Easing.OutCubic } }
                opacity: fade
                visible: fade > 0.01
                enabled: isCur
                scale: 0.94 + 0.06 * fade
            }

            Pop { name: "audio"; sourceComponent: BP.AudioPopout { popouts: ps } }
            Pop { name: "bluetooth"; sourceComponent: BP.Bluetooth { popouts: ps } }
            Pop { name: "battery"; sourceComponent: BP.Battery {} }
            Pop {
                id: netL
                name: "network"
                sourceComponent: BP.Network {
                    popouts: ps
                    view: Nmcli.activeEthernet ? "ethernet" : "wireless"
                }
            }
            Pop {
                id: passL
                name: "wirelesspassword"
                // the network it asks the password of is the one picked in the list, which unloads soon after
                function pick() {
                    const n = netL.item ? netL.item.passwordNetwork : null;
                    if (item && n)
                        item.network = n;
                }
                onLoaded: { pick(); Qt.callLater(pick); }
                sourceComponent: BP.WirelessPassword { popouts: ps }
            }
            Pop { name: "usage"; sourceComponent: usageC }
            Pop { name: "windows"; sourceComponent: windowsC }
            Pop { name: "power"; sourceComponent: powerC }
            Pop {
                id: dashL
                name: "dash"
                keep: true                          // the terminal keeps what it printed
                sourceComponent: BarDash {
                    shown: pop.open && ps.currentName === "dash"
                    maxH: (pop.vertical ? pop.host.stripLen - pop.host.pillR * 2 - pop.ear * 2 : pop.height - pop.room) - panel.pad * 2
                }
            }
        }
    }

    // ---- how busy the PC is ----
    Component {
        id: usageC
        Row {
            spacing: 18
            Component.onCompleted: AetherStats.users++
            Component.onDestruction: AetherStats.users--
            UsageRings {}
        }
    }

    // ---- the windows on this workspace: click one to go to it ----
    Component {
        id: windowsC
        Column {
            id: wl
            width: 280
            spacing: 2
            OpenApps { id: oa; screen: pop.host.modelData }
            Repeater {
                model: ScriptModel { values: oa.wins }
                Rectangle {
                    id: wr
                    required property var modelData
                    width: wl.width
                    height: 36
                    radius: 10
                    color: wm.containsMouse || xm.containsMouse ? Qt.alpha(AetherStyle.textMain, 0.1) : "transparent"
                    IconImage {
                        x: 8
                        anchors.verticalCenter: parent.verticalCenter
                        implicitSize: 20
                        source: oa.icon(oa.appOf(wr.modelData))
                        opacity: oa.away(wr.modelData) ? 0.5 : 1
                    }
                    ATxt {
                        x: 38
                        width: parent.width - 38 - 34
                        anchors.verticalCenter: parent.verticalCenter
                        text: wr.modelData.title || oa.appOf(wr.modelData)
                        textFormat: Text.PlainText
                        color: wr.modelData === Hypr.activeToplevel ? AetherStyle.primary : AetherStyle.textMain
                    }
                    MouseArea {
                        id: wm
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: oa.show(wr.modelData)
                    }
                    ASym {
                        anchors.right: parent.right
                        anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        visible: wm.containsMouse || xm.containsMouse
                        text: "close"
                        size: 18
                        color: xm.containsMouse ? AetherStyle.errorAccent : AetherStyle.textSub
                        MouseArea {
                            id: xm
                            anchors.fill: parent
                            anchors.margins: -6
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: oa.close(wr.modelData)
                        }
                    }
                }
            }
        }
    }

    // ---- lock, sleep, sign out, restart, shut down; the last three ask once more ----
    Component {
        id: powerC
        PowerList { onDone: AetherBarConfig.popClose() }
    }
}
