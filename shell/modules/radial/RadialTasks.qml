// Aether radial menu - the Tasks panel: Aether's own task manager inside the menu (AGPL-3.0-or-later).
// Open windows on top (click: go to it and the menu closes; x: close it), then every program - processes grouped by
// name like Task Manager's rows - with CPU and memory, sampled by procs.ps1 only while this panel is open.
// Typing filters. Ending a task is press-and-hold, so a stray click never kills anything.
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.services

Item {
    id: tp

    required property var win
    readonly property string q: win.panelQuery.toLowerCase()
    readonly property color accent: win.panelColor

    property var data: null
    property string sortBy: "cpu"      // cpu | mem | name
    property var gone: ({})            // names just ended - hidden until the next sample drops them

    // the rows are kept in a ListModel changed in place, so a new sample does not throw away the scroll position
    ListModel { id: rowModel }
    onRowsChanged: {
        const r = tp.rows;
        for (let i = 0; i < r.length; i++) {
            const o = { n: r[i].n, c: r[i].c, m: r[i].m, k: r[i].k, ids: (r[i].ids || []).join(","), t: r[i].t || "", w: !!r[i].w };
            if (i < rowModel.count) rowModel.set(i, o);
            else rowModel.append(o);
        }
        if (rowModel.count > r.length)
            rowModel.remove(r.length, rowModel.count - r.length);
    }

    readonly property var windows: ToplevelManager.toplevels.values.filter(t => t && t.appId && !t.parent
        && !["qs", "qsw", "quickshell"].includes(t.appId.toLowerCase())
        && (!tp.q || (t.title + " " + t.appId).toLowerCase().includes(tp.q)))
    readonly property var rows: {
        if (!data || !data.rows)
            return [];
        let r = data.rows.filter(x => !tp.gone[x.n] && (!tp.q || (x.n + " " + x.t).toLowerCase().includes(tp.q)));
        if (sortBy === "cpu") r.sort((a, b) => b.c - a.c || b.m - a.m);
        else if (sortBy === "mem") r.sort((a, b) => b.m - a.m);
        else r.sort((a, b) => a.n.localeCompare(b.n));
        return r;
    }

    function icon(name: string): string {
        const e = DesktopEntries.heuristicLookup(name);
        return Quickshell.iconPath(e?.icon ?? name, true) || "";
    }
    function mem(mb: real): string {
        return mb >= 1024 ? (mb / 1024).toFixed(1) + " GB" : Math.round(mb) + " MB";
    }
    function endTask(row: var): void {
        const args = ["taskkill.exe", "/F"];
        for (const id of String(row.ids).split(","))
            args.push("/PID", id);
        Quickshell.execDetached(args);
        const g = Object.assign({}, gone);
        g[row.n] = true;
        gone = g;
    }

    Process {
        running: tp.visible
        command: ["powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", Quickshell.shellPath("modules/radial/procs.ps1")]
        stdout: SplitParser {
            onRead: line => {
                try {
                    tp.data = JSON.parse(line);
                    tp.gone = ({});
                } catch (e) {}
            }
        }
    }

    // ---- the machine ----
    Row {
        id: meters
        anchors { left: parent.left; right: parent.right; top: parent.top }
        spacing: 14
        Repeater {
            model: [
                { label: "CPU", sym: "memory", v: tp.data ? tp.data.cpu / 100 : 0, txt: tp.data ? tp.data.cpu.toFixed(0) + " %" : "…" },
                { label: "Memory", sym: "memory_alt", v: tp.data ? tp.data.used / tp.data.total : 0, txt: tp.data ? tp.data.used.toFixed(1) + " / " + tp.data.total.toFixed(0) + " GB" : "…" },
                { label: "Processes", sym: "stacks", v: -1, txt: tp.data ? String(tp.data.procs) : "…" }
            ]
            Rectangle {
                id: meter
                required property var modelData
                required property int index
                width: (meters.width - 28) / 3
                height: 58
                radius: 16
                color: Qt.rgba(1, 1, 1, 0.05)
                border.width: 1
                border.color: Qt.rgba(tp.accent.r, tp.accent.g, tp.accent.b, 0.25)
                // the fill
                Rectangle {
                    visible: meter.modelData.v >= 0
                    anchors { left: parent.left; top: parent.top; bottom: parent.bottom; margins: 1 }
                    width: Math.max(0, (parent.width - 2) * Math.min(1, meter.modelData.v))
                    radius: 15
                    color: Qt.rgba(tp.accent.r, tp.accent.g, tp.accent.b, 0.22)
                    Behavior on width { NumberAnimation { duration: 600; easing.type: Easing.OutCubic } }
                }
                Text {
                    x: 14; anchors.verticalCenter: parent.verticalCenter
                    text: meter.modelData.sym
                    font.family: "Material Symbols Rounded"
                    font.pixelSize: 22
                    color: tp.accent
                }
                Column {
                    x: 46; anchors.verticalCenter: parent.verticalCenter
                    Text { text: meter.modelData.label; font.pixelSize: 11; color: AetherStyle.textSub }
                    Text { text: meter.modelData.txt; font.pixelSize: 16; font.weight: Font.DemiBold; color: AetherStyle.textMain }
                }
            }
        }
    }

    // ---- open windows ----
    Text {
        id: winTitle
        anchors { left: parent.left; top: meters.bottom; topMargin: 16 }
        text: "Windows  ·  " + tp.windows.length
        font.pixelSize: 12; font.weight: Font.DemiBold; font.letterSpacing: 0.6
        color: AetherStyle.textSub
    }
    ListView {
        id: winList
        anchors { left: parent.left; right: parent.right; top: winTitle.bottom; topMargin: 8 }
        height: 46
        orientation: ListView.Horizontal
        spacing: 8
        clip: true
        model: tp.windows
        boundsBehavior: Flickable.StopAtBounds
        delegate: Rectangle {
            id: wc
            required property var modelData
            required property int index
            width: Math.min(260, wrow.implicitWidth + 24)
            height: 46
            radius: 14
            color: wma.containsMouse ? Qt.rgba(tp.accent.r, tp.accent.g, tp.accent.b, 0.22) : Qt.rgba(1, 1, 1, 0.06)
            border.width: modelData.activated ? 1.5 : 1
            border.color: modelData.activated ? tp.accent : Qt.rgba(1, 1, 1, 0.1)
            opacity: 0
            Component.onCompleted: opacity = 1
            Behavior on opacity { NumberAnimation { duration: 260 + wc.index * 40 } }
            MouseArea {
                id: wma
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    if (wc.modelData.minimized)
                        wc.modelData.minimized = false;
                    wc.modelData.activate();
                    tp.win.close();
                }
            }
            Row {
                id: wrow
                anchors.verticalCenter: parent.verticalCenter
                x: 10
                spacing: 8
                Image {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 22; height: 22
                    sourceSize: Qt.size(44, 44)
                    source: tp.icon(wc.modelData.appId) || Quickshell.shellPath("assets/app-generic.svg")
                    asynchronous: true
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, 170)
                    elide: Text.ElideRight
                    text: wc.modelData.title || wc.modelData.appId
                    font.pixelSize: 13
                    color: AetherStyle.textMain
                }
                RadialBtn {
                    anchors.verticalCenter: parent.verticalCenter
                    size: 24
                    sym: "close"
                    danger: true
                    onClicked: wc.modelData.close()
                }
            }
        }
    }

    // ---- programs ----
    Row {
        id: head
        anchors { left: parent.left; right: parent.right; top: winList.bottom; topMargin: 16 }
        spacing: 8
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: "Programs  ·  " + tp.rows.length
            font.pixelSize: 12; font.weight: Font.DemiBold; font.letterSpacing: 0.6
            color: AetherStyle.textSub
            width: head.width - sorts.width - 8
        }
        Row {
            id: sorts
            spacing: 6
            Repeater {
                model: [{ id: "cpu", t: "CPU" }, { id: "mem", t: "Memory" }, { id: "name", t: "Name" }]
                RadialBtn {
                    required property var modelData
                    size: 26
                    text: modelData.t
                    accent: tp.accent
                    on: tp.sortBy === modelData.id
                    onClicked: tp.sortBy = modelData.id
                }
            }
        }
    }
    ListView {
        id: list
        anchors { left: parent.left; right: parent.right; top: head.bottom; topMargin: 8; bottom: parent.bottom }
        clip: true
        spacing: 2
        model: rowModel
        boundsBehavior: Flickable.StopAtBounds
        Text {
            anchors.centerIn: parent
            visible: !tp.data
            text: "Looking at what runs…"
            font.pixelSize: 14
            color: AetherStyle.textSub
        }
        delegate: Rectangle {
            id: r
            required property var model
            readonly property var modelData: model
            width: list.width
            height: 40
            radius: 12
            color: rma.containsMouse ? Qt.rgba(1, 1, 1, 0.07) : "transparent"
            MouseArea { id: rma; anchors.fill: parent; hoverEnabled: true }
            // the CPU share as a bar behind the row
            Rectangle {
                anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                width: parent.width * Math.min(1, r.modelData.c / 100)
                radius: 12
                color: Qt.rgba(tp.accent.r, tp.accent.g, tp.accent.b, 0.16)
                Behavior on width { NumberAnimation { duration: 500; easing.type: Easing.OutCubic } }
            }
            Image {
                id: ricon
                x: 10; anchors.verticalCenter: parent.verticalCenter
                width: 20; height: 20
                sourceSize: Qt.size(40, 40)
                source: tp.icon(r.modelData.n)
                asynchronous: true
                visible: status === Image.Ready
            }
            Text {
                visible: !ricon.visible
                x: 10; anchors.verticalCenter: parent.verticalCenter
                width: 20
                horizontalAlignment: Text.AlignHCenter
                text: r.modelData.w ? "web_asset" : "settings"
                font.family: "Material Symbols Rounded"
                font.pixelSize: 18
                color: AetherStyle.textSub
            }
            Column {
                x: 40; anchors.verticalCenter: parent.verticalCenter
                width: parent.width - 40 - 250
                Text {
                    width: parent.width
                    elide: Text.ElideRight
                    text: r.modelData.n + (r.modelData.k > 1 ? "  (" + r.modelData.k + ")" : "")
                    font.pixelSize: 13
                    font.weight: r.modelData.w ? Font.DemiBold : Font.Normal
                    color: AetherStyle.textMain
                }
                Text {
                    visible: r.modelData.t !== ""
                    width: parent.width
                    elide: Text.ElideRight
                    text: r.modelData.t
                    font.pixelSize: 10
                    color: AetherStyle.textSub
                }
            }
            Text {
                anchors { right: memT.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                width: 60
                horizontalAlignment: Text.AlignRight
                text: r.modelData.c.toFixed(1) + " %"
                font.pixelSize: 12
                font.features: { "tnum": 1 }
                color: r.modelData.c > 25 ? AetherStyle.warnAccent : AetherStyle.textMain
            }
            Text {
                id: memT
                anchors { right: endB.left; rightMargin: 12; verticalCenter: parent.verticalCenter }
                width: 70
                horizontalAlignment: Text.AlignRight
                text: tp.mem(r.modelData.m)
                font.pixelSize: 12
                font.features: { "tnum": 1 }
                color: AetherStyle.textMain
            }
            RadialBtn {
                id: endB
                anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                size: 28
                text: fill > 0 ? "Hold…" : "End"
                danger: true
                hold: 650
                opacity: rma.containsMouse || hovered || fill > 0 ? 1 : 0.35
                onClicked: tp.endTask(r.modelData)
            }
        }
    }
}
