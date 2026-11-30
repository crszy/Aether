pragma ComponentBehavior: Bound
// Aether settings: every shell's settings in one window, drawn the DarkShadowShell way (navigation rail, big
// page title, search, tabs, shared-axis page motion, shooting stars). The layout follows DarkShadowShell's
// quickshell/rice-settings/shell.qml (MIT, Copyright (c) 2026 shadowww-dev - see LICENSE-DarkShadowShell).
import QtQuick
import Quickshell
import Quickshell.Windows as Win
import qs.services as Cae
import qs.noctalia.Services.UI as NUi
import QtQuick.Effects
import qs.modules.aether as Ae
import QtMultimedia
import "catalog.js" as Cat

FloatingWindow {
    id: win

    property string startTab: ""
    property bool closing: false

    // desktop-widget editing happens on the desktop itself: get out of the way the moment edit mode starts
    Connections {
        target: NUi.DesktopWidgetRegistry
        function onEditModeChanged(): void {
            if (NUi.DesktopWidgetRegistry.editMode)
                win.close();
        }
    }

    // every tab of every group, in rail order; a PageSlot each
    readonly property var flat: {
        const out = [];
        Cat.groups.forEach((g, gi) => g.tabs.forEach((t, ti) => out.push({ group: g.id, groupIdx: gi, groupName: g.name, tab: t.id, tabIdx: ti, name: t.name, page: t.page || "", piece: t.piece || "", words: (g.name + " " + t.name + " " + (t.piece && Cat.pieces[t.piece] ? Cat.pieces[t.piece].desc : "")).toLowerCase() })));
        return out;
    }
    property int curIdx: 0
    readonly property var cur: flat[curIdx] || flat[0]
    readonly property var curGroup: Cat.groups[cur.groupIdx]
    // PageSlot reads these: which way the pages slide
    property int navX: 0
    property int navY: 0
    property bool searchWanted: false
    function pageLoaded() {}

    property string query: ""
    readonly property var hits: query.length < 2 ? [] : flat.filter(t => t.words.indexOf(query.toLowerCase()) >= 0).slice(0, 8)

    function show(i) {
        if (i < 0 || i >= flat.length || i === curIdx)
            return;
        const a = flat[curIdx], b = flat[i];
        navY = a.groupIdx === b.groupIdx ? 0 : (b.groupIdx > a.groupIdx ? 1 : -1);
        navX = a.groupIdx === b.groupIdx ? (b.tabIdx > a.tabIdx ? 1 : -1) : 0;
        Sfx.play(navX < 0 || navY < 0 ? "page-prev" : "page-next");
        curIdx = i;
    }
    function go(groupId, tabId) {
        const i = flat.findIndex(t => t.group === groupId && (!tabId || t.tab === tabId));
        show(i);
    }
    function goTab(tabId) {
        show(flat.findIndex(t => t.tab === tabId));
    }
    property bool picked: false
    function pick(t) {
        picked = true;
        // Aether fix (Buffy): match by group+tab id. flat/hits are re-created bindings, so an object
        // taken from a hit can miss (indexOf -> -1) and clicking the result would do nothing.
        if (!t)
            return;
        const i = flat.findIndex(x => x.group === t.group && x.tab === t.tab);
        if (i >= 0)
            show(i);
    }
    // a deep link (`settingsPage <x>`) by tab id, group id, page key or the name on screen ("performance",
    // "game mode" - the ids alone are short forms like "perf" nobody can guess)
    function findTab(x) {
        const s = String(x).toLowerCase();
        let i = flat.findIndex(t => t.tab === x || t.group === x);
        if (i < 0)
            i = flat.findIndex(t => t.page === s || t.name.toLowerCase() === s || t.groupName.toLowerCase() === s);
        return i;
    }
    function open(tab) {
        if (tab && findTab(tab) >= 0)
            show(findTab(tab));
        visible = true;
        Qt.callLater(applyFrame);
    }
    function close() {
        if (closing)
            return;
        closing = true;
        visible = false;
    }
    // a page inside this window can ask it to get out of the way (Noctalia's desktop-widget edit button does)
    function closeRequested() {
        close();
    }
    function applyFrame() {
        const w = frame.Window.window;
        if (!w)
            return;
        Win.WindowFrame.hideTitleBar(w);
        Win.WindowFrame.setTopmost(w, Cae.WinSettings.nexusTopmost);
        Win.WindowFrame.bringToFront(w);
    }
    // the search box is the first thing anyone types into, so it starts focused (was click-to-focus only,
    // which made the window look like its search did nothing)
    function focusSearch() {
        if (visible)
            search.focusInput();
    }

    title: "Aether settings — " + cur.name
    color: "transparent"
    surfaceFormat.opaque: false
    implicitWidth: Prefs.winW(screen ? screen.width : 1600, Prefs.size)
    implicitHeight: Prefs.winH(screen ? screen.height : 900, Prefs.size)
    minimumSize.width: 860
    minimumSize.height: 560

    Component.onCompleted: {
        Prefs.shown = true;
        Sfx.warm();
        if (startTab) {
            const i = findTab(startTab);
            if (i >= 0)
                curIdx = i;
        }
        Qt.callLater(applyFrame);
        Qt.callLater(focusSearch);   // the window is created already visible, so onVisibleChanged never fires
    }
    Component.onDestruction: Prefs.shown = false
    onVisibleChanged: if (visible) {
        Qt.callLater(applyFrame);
        Qt.callLater(focusSearch);
    }

    Connections {
        target: Cae.WinSettings
        function onNexusTopmostChanged() { win.applyFrame(); }
    }

    Rectangle {
        id: frame
        anchors.fill: parent
        radius: 22
        // glass: the same surface colour, just not solid - the desktop (or the video under it) shows through
        color: Prefs.glass ? M3.alpha(M3.surface, Math.max(0.15, Math.min(0.95, Prefs.glassTint))) : M3.surface
        border.width: 1
        border.color: M3.alpha(M3.outlineVariant, 0.6)
        clip: true
        focus: true
        // Escape: first put back a widget picked up in Bar layout (there is no Shortcut for it, so nothing
        // competes with this), then clear the search, then close. One key, one meaning at a time.
        Keys.onEscapePressed: Cae.BarLayout.heldId !== "" ? Cae.BarLayout.cancelHeld()
            : win.query !== "" ? (search.text = "") : win.close()

        readonly property int railW: 96

        StarField {
            anchors.fill: parent
            count: 14
            running: Prefs.stars && !Prefs.reduceMotion && win.visible
            visible: Prefs.stars && !Prefs.reduceMotion
            opacity: 0.55
        }

        // Your own video behind the pages (Panel page -> Background video). Loaded only when a path is set and
        // motion is not reduced; the scrim under it keeps text readable over bright footage.
        Video {
            id: bgVideo
            anchors.fill: parent
            visible: Prefs.bgVideo.length > 0 && !Prefs.reduceMotion
            source: visible ? "file:///" + Prefs.bgVideo.split("\\").join("/") : ""
            loops: MediaPlayer.Infinite
            muted: true
            autoPlay: true
            fillMode: VideoOutput.PreserveAspectCrop
        }
        Rectangle {
            anchors.fill: parent
            visible: bgVideo.visible
            color: Qt.rgba(0, 0, 0, Prefs.bgVideoDim)
        }

        // drag the window by any empty part of the header
        Item {
            x: frame.railW
            width: parent.width - frame.railW
            height: 84
            DragHandler {
                target: null
                onActiveChanged: if (active) frame.Window.window.startSystemMove()
            }
        }

        // rail
        Rectangle {
            id: rail
            width: frame.railW
            height: parent.height
            color: M3.alpha(M3.surfaceLow, 0.72)

            // the selection marker, sliding down the rail edge as you change group
            Rectangle {
                id: railMark
                x: 4
                y: win.cur.groupIdx * 56 + 21
                width: 3
                height: 22
                radius: 1.5
                color: M3.primary
                Behavior on y { NumberAnimation { duration: M3.d(320); easing.type: Easing.BezierSpline; easing.bezierCurve: M3.emph } }
            }

            Rectangle {   // the Aether mark where DarkShadowShell has its profile blob
                x: (parent.width - 48) / 2
                y: 18
                width: 48
                height: 48
                radius: 16
                color: M3.primaryContainer
                Loader {   // the live Aether mark (modules/aether/AetherLogo, the splash logo)
                    anchors.centerIn: parent
                    sourceComponent: Ae.AetherLogo {
                        size: 22
                        arcColour: M3.primary
                    }
                }
                DragHandler {
                    target: null
                    onActiveChanged: if (active) frame.Window.window.startSystemMove()
                }
            }

            Flickable {
                y: 82
                width: parent.width
                height: parent.height - y - 8
                contentHeight: railCol.height
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                Column {
                    id: railCol
                    width: parent.width
                    Repeater {
                        model: Cat.groups
                        Item {
                            id: ri
                            required property var modelData
                            required property int index
                            readonly property bool on: win.cur.groupIdx === index
                            width: railCol.width
                            height: 56
                            Rectangle {
                                anchors.horizontalCenter: parent.horizontalCenter
                                y: 4
                                width: ri.on || riArea.containsMouse ? 56 : 24
                                height: 32
                                radius: 16
                                color: ri.on ? M3.secondaryContainer : (riArea.containsMouse ? M3.alpha(M3.ink, 0.08) : "transparent")
                                Behavior on width { NumberAnimation { duration: M3.d(260); easing.type: M3.springy } }
                                Behavior on color { ColorAnimation { duration: 140 } }
                            }
                            Image {   // a shell's own tab (serpantinum) shows that shell's logo
                                visible: source != ""
                                anchors.horizontalCenter: parent.horizontalCenter
                                y: 9
                                width: 22
                                height: 22
                                source: Cat.logoFile(ri.modelData.id) ? "logos/" + Cat.logoFile(ri.modelData.id) : ""
                                sourceSize.width: 44
                                sourceSize.height: 44
                                fillMode: Image.PreserveAspectFit
                                opacity: ri.on ? 1 : 0.75
                                layer.enabled: !!Cat.darkLogos[ri.modelData.id]
                                layer.effect: MultiEffect { brightness: 0.85 }   // black mark -> light, like the icons
                            }
                            Icon {
                                visible: !Cat.logoFile(ri.modelData.id)
                                anchors.horizontalCenter: parent.horizontalCenter
                                y: 8
                                name: ri.modelData.icon
                                size: 22
                                color: ri.on ? M3.inkSecondaryC : M3.inkDim
                            }
                            T {
                                anchors.horizontalCenter: parent.horizontalCenter
                                y: 38
                                text: ri.modelData.name
                                font.pixelSize: 11
                                font.weight: ri.on ? Font.DemiBold : Font.Normal
                                color: ri.on ? M3.ink : M3.inkDim
                            }
                            MouseArea {
                                id: riArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: win.go(ri.modelData.id, "")
                            }
                        }
                    }
                }
            }
        }

        // header
        T {
            x: frame.railW + 28
            y: 20
            text: win.cur.groupName.toUpperCase()
            font.pixelSize: 11
            font.letterSpacing: 1.4
            font.weight: Font.Medium
            color: M3.primary
        }
        T {
            kind: "title"
            x: frame.railW + 28
            y: 38
            width: search.x - x - 16
            elide: Text.ElideRight
            text: win.cur.name
            font.pixelSize: 30
            font.weight: Font.DemiBold
        }

        Field {
            id: search
            x: closeBtn.x - width - 12
            y: 22
            width: Math.min(280, Math.max(170, frame.width * 0.27))
            height: 40
            radius: 20
            placeholder: "Search settings"
            onTextChanged: { win.query = text; win.picked = false; }
            onAccepted: if (win.hits.length) win.pick(win.hits[0])
        }

        Rectangle {
            id: closeBtn
            x: frame.width - width - 18
            y: 22
            width: 40
            height: 40
            radius: 20
            color: closeArea.containsMouse ? M3.alpha(M3.ink, 0.1) : "transparent"
            Icon {
                anchors.centerIn: parent
                name: "close"
                glyph: "✕"
                size: 20
                color: M3.ink
            }
            MouseArea {
                id: closeArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: win.close()
            }
        }

        // tabs of the group (hidden when it has one)
        Item {
            id: tabs
            x: frame.railW + 20
            y: 84
            width: frame.width - x - 20
            height: 44
            visible: win.curGroup.tabs.length > 1

            // which tab is on: one pill slides under the labels, the underline follows it
            function sync() {
                for (let i = 0; i < tabRow.children.length; ++i) {
                    const c = tabRow.children[i];
                    if (c && c.on === true) {
                        tabPill.x = c.x + 4;
                        tabPill.width = c.width - 8;
                        underline.x = c.x + 12;
                        underline.width = c.width - 24;
                        return;
                    }
                }
            }
            Rectangle {
                id: tabPill
                y: 4
                height: parent.height - 8
                width: 0
                radius: 12 * M3.shapeK
                color: M3.alpha(M3.primary, 0.12)
                Behavior on x { NumberAnimation { duration: M3.d(320); easing.type: Easing.BezierSpline; easing.bezierCurve: M3.emph } }
                Behavior on width { NumberAnimation { duration: M3.d(320); easing.type: Easing.BezierSpline; easing.bezierCurve: M3.emph } }
            }
            Row {
                id: tabRow
                height: parent.height
                Repeater {
                    model: win.curGroup.tabs
                    Item {
                        id: ti
                        required property var modelData
                        required property int index
                        readonly property bool on: win.cur.tabIdx === index
                        width: tl.implicitWidth + 32 + (tic.visible ? 26 : 0)
                        height: tabRow.height
                        Icon {
                            id: tic
                            visible: Prefs.tabIcons && (ti.modelData.icon || "").length > 0
                            name: ti.modelData.icon || ""
                            anchors.left: parent.left
                            anchors.leftMargin: 12
                            anchors.verticalCenter: parent.verticalCenter
                            size: 16
                            scale: ti.on ? 1 : 0.9
                            Behavior on scale { NumberAnimation { duration: M3.d(220) } }
                            color: ti.on ? M3.primary : M3.inkDim
                        }
                        T {
                            id: tl
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: tic.visible ? tic.right : parent.left
                            anchors.leftMargin: tic.visible ? 8 : 16
                            text: ti.modelData.name
                            font.pixelSize: 14
                            font.weight: Font.Medium
                            color: ti.on ? M3.primary : M3.inkDim
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: win.go(win.curGroup.id, ti.modelData.id)
                        }
                        onOnChanged: if (on) tabs.sync()
                        onWidthChanged: if (on) tabs.sync()
                        // a jump straight to a later tab of another group: the Row places it after it is made
                        onXChanged: if (on) tabs.sync()
                        Component.onCompleted: if (on) tabs.sync()
                    }
                }
            }
            Rectangle {
                id: underline
                y: parent.height - 3
                height: 3
                radius: 1.5
                color: M3.primary
                Behavior on x { NumberAnimation { duration: M3.d(320); easing.type: Easing.BezierSpline; easing.bezierCurve: M3.emph } }
                Behavior on width { NumberAnimation { duration: M3.d(320); easing.type: Easing.BezierSpline; easing.bezierCurve: M3.emph } }
            }
            Rectangle {
                y: parent.height - 1
                width: parent.width
                height: 1
                color: M3.alpha(M3.outlineVariant, 0.5)
            }
        }

        // pages
        Item {
            id: pagesHolder
            x: frame.railW
            y: tabs.visible ? 136 : 92
            width: frame.width - frame.railW
            height: frame.height - y
            clip: true

            Repeater {
                model: win.flat
                PageSlot {
                    id: slot
                    required property var modelData
                    required property int index
                    idx: index
                    cur: win.curIdx
                    nav: win
                    page: modelData.piece ? pieceC : modelData.page === "home" ? homeC : modelData.page === "helper" ? helperC : modelData.page === "looks" ? looksC : modelData.page === "mix" ? mixC : modelData.page === "panel" ? panelC : modelData.page === "more" ? moreC : modelData.page === "serp" ? serpC : modelData.page === "aetherbar" ? aBarC : modelData.page === "aetherdock" ? aDockC : modelData.page === "aetherdash" ? aDashC : modelData.page === "dss" ? dssBarC : modelData.page === "dsswidgets" ? dssWidgetsC : modelData.page === "dssdock" ? dssDockC : modelData.page === "dsswm" ? wmC : modelData.page === "dsskeys" ? keysC : modelData.page === "dssmon" ? monC : modelData.page === "performance" ? perfC : modelData.page === "gamemode" ? gameC : modelData.page === "menu" ? menuC : aboutC

                    Component { id: pieceC; PiecePage { win: win; pieceId: slot.modelData.piece; query: slot.on ? win.query : "" } }
                    Component { id: homeC; HomePage { win: win } }
                    Component { id: helperC; HelperPage { win: win } } // Helper (>aether <words>)
                    Component { id: looksC; LooksPage {} }
                    Component { id: mixC; MixPage { win: win } }
                    Component { id: panelC; PanelPage {} }
                    Component { id: perfC; PerfPage {} }
                    Component { id: gameC; GameModePage {} } // Performance > Game mode
                    Component { id: menuC; MenuPage {} }
                    Component { id: moreC; MorePage { win: win } }
                    Component { id: aboutC; AboutPage {} }
                    Component { id: serpC; SerpPage {} }
                    Component { id: aBarC; AetherPage { win: win; section: "bar" } }
                    Component { id: aDockC; AetherPage { win: win; section: "dock" } }
                    Component { id: aDashC; AetherPage { win: win; section: "dash" } }
                    Component { id: dssBarC; DssPage { section: "bar" } }
                    Component { id: dssWidgetsC; DssPage { section: "widgets" } }
                    Component { id: dssDockC; DssPage { section: "dock" } }
                    Component { id: wmC; WmPage { section: "windows" } }
                    Component { id: keysC; WmPage { section: "keybinds" } }
                    Component { id: monC; WmPage { section: "monitors" } }
                }
            }
        }

        // search results (pages); the open page also hides options that do not match
        Rectangle {
            visible: win.hits.length > 0 && !win.picked
            x: search.x
            y: search.y + search.height + 6
            z: 50
            width: search.width
            height: hitCol.height + 12
            radius: M3.rM
            color: M3.surfaceHighest
            border.width: 1
            border.color: M3.alpha(M3.outlineVariant, 0.6)
            Column {
                id: hitCol
                y: 6
                width: parent.width
                Repeater {
                    model: win.hits
                    Rectangle {
                        id: hit
                        required property var modelData
                        width: hitCol.width
                        height: 44
                        color: hitArea.containsMouse ? M3.alpha(M3.ink, 0.08) : "transparent"
                        Column {
                            x: 14
                            anchors.verticalCenter: parent.verticalCenter
                            T {
                                text: hit.modelData.name
                                font.pixelSize: 13
                            }
                            T {
                                text: hit.modelData.groupName
                                font.pixelSize: 11
                                color: M3.inkDim
                            }
                        }
                        MouseArea {
                            id: hitArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: win.pick(hit.modelData)
                        }
                    }
                }
            }
        }

        // resize from the bottom-right corner (no system frame)
        MouseArea {
            x: frame.width - 16
            y: frame.height - 16
            width: 16
            height: 16
            z: 100
            cursorShape: Qt.SizeFDiagCursor
            onPressed: frame.Window.window.startSystemResize(Qt.BottomEdge | Qt.RightEdge)
        }
    }
}
