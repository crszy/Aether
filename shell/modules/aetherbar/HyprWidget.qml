// Aether shell (AGPL-3.0-or-later). The widgets of the "hypr" look: a Waybar the way Hyprland setups wear it - one dark
// strip, small monospace text, no pill behind any widget, workspace dots with a wide one for where you are.
// Sizes were measured off a real setup at 1080p: 10 px dots 6 px apart, 28 px active pill, 13 px text, 17 px icons,
// 16 px between widgets. On a side bar only the icons stay. BarWidget.qml picks this for the hypr look, and for
// "cpu", "bluetooth", "layout", "openapps" and "powermode" on any look (there they take that look's font and padding).
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Services.UPower
import Quickshell.Widgets
import Quickshell.Windows as Win
import Caelestia.Config
import qs.components
import qs.services

Item {
    id: hw

    required property string wid
    property var screen: null
    property real barH: 38
    property bool vertical: false
    property bool bare: true            // the hypr look: no padding of its own, the bar spaces the widgets

    // nothing to show: the bar then leaves no gap for it
    readonly property bool empty: (wid === "window" && vertical) || (wid === "openapps" && !!body.item && body.item.none)
    property bool pops: false           // the bar has slide-out panels: the clock and the power button use them

    readonly property string nerd: {
        const all = Qt.fontFamilies();
        return ["JetBrainsMono NF", "JetBrainsMono Nerd Font", "JetBrainsMono NFM", "JetBrainsMono Nerd Font Mono"].find(f => all.indexOf(f) >= 0) || "";
    }
    readonly property string textFont: !bare ? Tokens.font.body.small.family : nerd !== "" ? nerd : "Cascadia Mono"

    readonly property real pad: bare ? 0 : 10
    implicitWidth: vertical ? barH - 8 : (body.item ? body.item.implicitWidth : 0) + pad * 2
    implicitHeight: vertical ? (body.item ? body.item.implicitHeight : 0) + (bare ? 0 : 12) : barH
    width: implicitWidth
    height: implicitHeight

    component Txt: Text {
        color: area.containsMouse && hw.wid !== "window" ? AetherStyle.primary : AetherStyle.textMain
        font.family: hw.textFont
        font.pixelSize: 13
        // a styled Text is smoothed in grey; a plain one gets coloured (subpixel) edges that show on a see-through bar
        style: Text.Raised
        styleColor: "transparent"
        verticalAlignment: Text.AlignVCenter
        horizontalAlignment: Text.AlignHCenter
        Behavior on color { ColorAnimation { duration: 150 } }
    }
    // a Nerd Font glyph (what Waybar setups use), or the shell's own icon when that font is not installed
    component Ico: Item {
        id: ico
        property int glyph: 0
        property string sym: ""
        property real size: 17
        property bool dim: false
        property color base: AetherStyle.textMain
        readonly property color ink: area.containsMouse ? AetherStyle.primary : base
        implicitWidth: hw.nerd !== "" ? Math.max(size, g.implicitWidth) : size
        implicitHeight: size
        opacity: dim ? 0.45 : 1
        Text {
            id: g
            visible: hw.nerd !== ""
            anchors.centerIn: parent
            text: String.fromCodePoint(ico.glyph || 32)
            font.family: hw.nerd
            font.pixelSize: ico.size + 1     // the glyphs do not fill their box
            color: ico.ink
            style: Text.Raised
            styleColor: "transparent"
        }
        MaterialIcon {
            visible: hw.nerd === ""
            anchors.centerIn: parent
            text: ico.sym
            color: ico.ink
        }
    }
    // an icon with its number after it; a side bar shows the icon alone
    component IcoNum: Row {
        property alias glyph: ic.glyph
        property alias sym: ic.sym
        property alias size: ic.size
        property alias dim: ic.dim
        property alias num: tx.text
        spacing: 7
        Ico { id: ic; anchors.verticalCenter: parent.verticalCenter }
        Txt { id: tx; visible: !hw.vertical && text !== ""; anchors.verticalCenter: parent.verticalCenter }
    }

    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: hw.wid === "window" || hw.wid === "workspaces" ? Qt.ArrowCursor : Qt.PointingHandCursor
        onClicked: m => {
            switch (hw.wid) {
            case "clock":
                if (hw.pops && AetherBarConfig.barDash)
                    AetherBarConfig.popToggle("dash", hw.screen);
                else
                    AetherBarConfig.toggleDash("home", hw.screen);
                break;
            case "power": AetherBarConfig.popToggle("power", hw.screen); break;
            case "powermode": {
                const l = [PowerProfile.PowerSaver, PowerProfile.Balanced, PowerProfile.Performance];
                PowerProfiles.profile = l[(l.indexOf(PowerProfiles.profile) + 1) % 3];
                break;
            }
            case "cpu": AetherBarConfig.toggleDash("system", hw.screen); break;
            case "volume":
                if (m.button === Qt.LeftButton && Audio.sink && Audio.sink.audio)
                    Audio.sink.audio.muted = !Audio.muted;
                break;
            case "network": Quickshell.execDetached(["explorer.exe", "ms-settings:network-status"]); break;
            case "bluetooth": Quickshell.execDetached(["explorer.exe", "ms-settings:bluetooth"]); break;
            case "layout":
                // left: the bar goes between the top and the left edge; right: the tiling layout flips
                if (m.button === Qt.LeftButton)
                    AetherBarConfig.position = AetherBarConfig.position === "top" ? "left" : "top";
                else
                    Hypr.dispatch(Hypr.usingLua ? 'hl.dsp.layout("togglesplit")' : "layoutmsg togglesplit");
                break;
            }
        }
        onWheel: e => {
            if (hw.wid === "volume")
                e.angleDelta.y > 0 ? Audio.incrementVolume(0.05) : Audio.decrementVolume(0.05);
            else if (hw.wid === "workspaces" && body.item)
                body.item.step(e.angleDelta.y < 0 ? 1 : -1);
        }
    }

    Loader {
        id: body
        anchors.centerIn: parent
        sourceComponent: {
            switch (hw.wid) {
            case "workspaces": return wsC;
            case "window": return hw.vertical ? null : winC;
            case "clock": return clockC;
            case "cpu": return cpuC;
            case "volume": return volC;
            case "network": return netC;
            case "bluetooth": return btC;
            case "layout": return layC;
            case "openapps": return appsC;
            case "powermode": return modeC;
            case "power": return powC;
            }
            return null;
        }
    }

    // ---- workspaces: at least four dots, and as many more as are in use ----
    Component {
        id: wsC
        Item {
            id: ws
            implicitWidth: dots.implicitWidth
            implicitHeight: dots.implicitHeight
            readonly property var occ: {
                const o = {};
                const l = Hypr.workspaces.values;
                for (let i = 0; i < l.length; i++)
                    if (l[i].id > 0 && l[i].toplevels.values.length > 0)
                        o[l[i].id] = true;
                return o;
            }
            // each monitor has its own group of workspaces (as in BarWidget's)
            readonly property var mon: hw.screen ? Hypr.monitorFor(hw.screen) : null
            readonly property int activeId: mon && mon.activeWorkspace ? mon.activeWorkspace.id : Hypr.activeWsId
            readonly property int group: Math.max(1, AetherBarConfig.workspaces)
            readonly property int base: Math.floor(Math.max(0, activeId - 1) / group) * group
            readonly property int shown: {
                let top = Math.max(4, activeId - base);
                for (let i = 1; i <= group; i++)
                    if (occ[base + i])
                        top = Math.max(top, i);
                return Math.min(group, top);
            }
            function step(d) {
                const next = activeId + d;
                if (next > base && next <= base + group)
                    Hypr.focusWorkspace(next);
            }

            // Caelestia's stretchy pill: its two ends move apart, the leading one first and the trailing one 1.5x slower,
            // on the expressive spatial curve (it overshoots). Dots are 10 px with 6 px gaps; the active one is 28 px.
            readonly property int idx: activeId - base - 1
            property real wStart: Math.max(0, idx) * 16
            property real wEnd: Math.max(0, idx) * 16 + 28
            function runWorm(): void {
                if (idx < 0 || idx >= shown)
                    return;
                const s = idx * 16, goingBack = s < wStart;
                const lead = Tokens.anim.durations.expressiveDefaultSpatial;
                startA.stop(); endA.stop();
                startA.to = s; endA.to = s + 28;
                startA.duration = goingBack ? lead : lead * 1.5;
                endA.duration = goingBack ? lead * 1.5 : lead;
                startA.start(); endA.start();
            }
            onIdxChanged: runWorm()
            NumberAnimation { id: startA; target: ws; property: "wStart"; easing: Tokens.anim.expressiveDefaultSpatial }
            NumberAnimation { id: endA; target: ws; property: "wEnd"; easing: Tokens.anim.expressiveDefaultSpatial }

            Grid {
            id: dots
            rows: hw.vertical ? -1 : 1
            columns: hw.vertical ? 1 : -1
            spacing: 6
            Repeater {
                model: ws.shown
                Rectangle {
                    id: dot
                    required property int index
                    readonly property int wsId: ws.base + index + 1
                    readonly property bool on: ws.activeId === wsId
                    readonly property real len: on ? 28 : 10
                    width: hw.vertical ? 10 : len
                    height: hw.vertical ? len : 10
                    radius: 5
                    // the wallpaper's accent where windows are, the text colour (faint) where none are
                    color: on || ws.occ[wsId] ? AetherStyle.primary : AetherStyle.textMain
                    // the active one is drawn by the stretchy pill above
                    opacity: on ? 0 : ws.occ[wsId] ? 1 : dotArea.containsMouse ? 0.5 : 0.25
                    Behavior on width { NumberAnimation { duration: Tokens.anim.durations.expressiveDefaultSpatial; easing: Tokens.anim.expressiveDefaultSpatial } }
                    Behavior on height { NumberAnimation { duration: Tokens.anim.durations.expressiveDefaultSpatial; easing: Tokens.anim.expressiveDefaultSpatial } }
                    Behavior on opacity { NumberAnimation { duration: 200 } }
                    Behavior on color { ColorAnimation { duration: 200 } }
                    MouseArea {
                        id: dotArea
                        anchors.centerIn: parent
                        width: hw.vertical ? hw.barH - 8 : parent.width + 6
                        height: hw.vertical ? parent.height + 6 : hw.barH - 8
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: if (!dot.on) Hypr.focusWorkspace(dot.wsId)
                    }
                }
            }
            }

            Rectangle {
                visible: ws.idx >= 0 && ws.idx < ws.shown
                x: hw.vertical ? 0 : ws.wStart
                y: hw.vertical ? ws.wStart : 0
                width: hw.vertical ? 10 : ws.wEnd - ws.wStart
                height: hw.vertical ? ws.wEnd - ws.wStart : 10
                radius: 5
                color: AetherStyle.primary
            }
        }
    }

    // ---- the focused window's title; "Desktop" with none ----
    Component {
        id: winC
        Item {    // an elided Text still reports its full implicitWidth, so the cap is the Item's
            implicitWidth: Math.min(title.implicitWidth, 380)
            implicitHeight: title.implicitHeight
            Txt {
                id: title
                anchors.fill: parent
                text: Hypr.activeToplevel && Hypr.activeToplevel.title ? Hypr.activeToplevel.title : "Desktop"
                textFormat: Text.PlainText
                elide: Text.ElideRight
                horizontalAlignment: Text.AlignLeft
                opacity: 0.85
            }
        }
    }

    Component {
        id: clockC
        Grid {
            rows: hw.vertical ? -1 : 1
            columns: hw.vertical ? 1 : -1
            columnSpacing: 7
            horizontalItemAlignment: Grid.AlignHCenter
            verticalItemAlignment: Grid.AlignVCenter
            Ico { visible: !hw.vertical; glyph: 0xF0150; sym: "schedule" }
            Txt {
                text: hw.vertical ? Time.format(AetherBarConfig.clock24h ? "HH" : "h AP").split(" ")[0] : Time.format(AetherBarConfig.clock24h ? "HH:mm" : "h:mm AP")
                font.weight: Font.Bold
            }
            Txt { visible: hw.vertical; text: Time.format("mm") }
            Txt { visible: hw.vertical && !AetherBarConfig.clock24h; text: Time.format("AP"); font.pixelSize: 10; opacity: 0.75 }
            Txt { visible: hw.vertical && AetherBarConfig.clockDate; topPadding: 6; text: Time.format("ddd"); font.pixelSize: 10; opacity: 0.75 }
            Txt { visible: hw.vertical && AetherBarConfig.clockDate; text: Time.format("d"); font.pixelSize: 11; opacity: 0.75 }
            Txt { visible: !hw.vertical && AetherBarConfig.clockDate; text: "· " + Time.format("ddd, dd MMM") }
        }
    }

    Component {
        id: cpuC
        IcoNum {
            id: cpu
            property int used: 0
            property var last: null
            glyph: 0xEB51
            sym: "settings"
            num: used + "%"
            Timer {
                interval: 2000
                repeat: true
                running: true
                triggeredOnStart: true
                onTriggered: {
                    const s = Win.FsUtils.systemStats();
                    if (!s || !s.total)
                        return;
                    if (cpu.last) {
                        const busy = (s.kernel - cpu.last.kernel) + (s.user - cpu.last.user);
                        if (busy > 0)
                            cpu.used = Math.max(0, Math.min(100, Math.round((1 - (s.idle - cpu.last.idle) / busy) * 100)));
                    }
                    cpu.last = { idle: s.idle, kernel: s.kernel, user: s.user };
                }
            }
        }
    }

    Component {
        id: volC
        IcoNum {
            glyph: Audio.muted ? 0xF0581 : Audio.volume >= 0.5 ? 0xF028 : 0xF027
            sym: Audio.muted ? "no_sound" : "volume_up"
            num: Math.round(Audio.volume * 100) + "%"
            dim: Audio.muted
        }
    }

    Component {
        id: netC
        Ico {
            glyph: !Nmcli.isConnected ? 0xF05AA : Win.Network.ethernetConnected ? 0xF0200 : 0xF05A9
            sym: !Nmcli.isConnected ? "signal_wifi_off" : Win.Network.ethernetConnected ? "lan" : "wifi"
            dim: !Nmcli.isConnected
        }
    }

    Component {
        id: btC
        IcoNum {
            readonly property bool on: !!Bluetooth.defaultAdapter && Bluetooth.defaultAdapter.enabled
            readonly property int n: on ? Bluetooth.devices.values.filter(d => d.connected).length : 0
            glyph: on ? 0xF293 : 0xF00B2
            sym: on ? "bluetooth" : "bluetooth_disabled"
            num: n > 0 ? String(n) : ""
            dim: !on
        }
    }

    Component {
        id: layC
        Ico { glyph: 0xF0DB; sym: "view_column_2" }
    }

    // ---- the apps open on this screen's workspace, one icon each: click goes to it (again: its next window),
    // middle-click closes the window ----
    Component {
        id: appsC
        Grid {
            id: ag
            readonly property bool none: oa.apps.length === 0
            readonly property int most: 7
            property OpenApps oa: OpenApps { screen: hw.screen }
            rows: hw.vertical ? -1 : 1
            columns: hw.vertical ? 1 : -1
            spacing: 8
            horizontalItemAlignment: Grid.AlignHCenter
            verticalItemAlignment: Grid.AlignVCenter
            Repeater {
                model: ScriptModel { values: ag.oa.apps.slice(0, ag.most) }
                IconImage {
                    id: ai
                    required property string modelData
                    readonly property var mine: ag.oa.winsOf(modelData)
                    readonly property bool on: mine.some(t => t === Hypr.activeToplevel)
                    implicitSize: 20
                    source: ag.oa.icon(modelData)
                    opacity: on || am.containsMouse ? 1 : mine.length > 0 && mine.every(t => ag.oa.away(t)) ? 0.35 : 0.7
                    scale: am.pressed ? 0.88 : am.containsMouse ? 1.12 : 1
                    Behavior on opacity { NumberAnimation { duration: 160 } }
                    Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                    MouseArea {
                        id: am
                        anchors.fill: parent
                        anchors.margins: -4
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                        cursorShape: Qt.PointingHandCursor
                        onClicked: m => {
                            if (m.button === Qt.MiddleButton)
                                ag.oa.close(ai.mine.find(t => t === Hypr.activeToplevel) || ai.mine[0]);
                            else
                                ag.oa.showApp(ai.modelData);
                        }
                    }
                }
            }
            Txt { visible: ag.oa.apps.length > ag.most; text: "…" }
        }
    }

    // ---- the power mode: click goes to the next one ----
    Component {
        id: modeC
        Ico {
            readonly property int mode: PowerProfiles.profile
            glyph: mode === PowerProfile.PowerSaver ? 0xF06C : mode === PowerProfile.Performance ? 0xF135 : 0xF24E
            sym: mode === PowerProfile.PowerSaver ? "energy_savings_leaf" : mode === PowerProfile.Performance ? "rocket_launch" : "balance"
        }
    }

    Component {
        id: powC
        Ico { glyph: 0xF011; sym: "power_settings_new"; base: AetherStyle.errorAccent }
    }
}
