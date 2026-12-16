// The bar, as the bar itself draws it: the same widget list (aether-bar.json), mounted through the same
// `BarWidget` component the shell uses (modules/aetherbar/AetherBarWindow.qml), at the same height, corner
// radius, gap, spacing, look and opacity, over your wallpaper. Nothing here is drawn by hand and nothing is
// invented: if a widget shows an icon on your bar, that icon is here because that widget drew it.
import QtQuick
import Quickshell
import qs.services as Cae
import qs.modules.aetherbar as AB

Item {
    id: root

    readonly property var conf: Cae.BarFiles.aether || ({})
    // the list the bar itself draws, so a chip dragged on the Rice page appears here at once; BarLayout is only
    // the fallback for a shell that has not written its own list yet
    readonly property var lay: {
        let l = Cae.BarLayout.layout || { start: [], center: [], end: [] };
        if (conf && Array.isArray(conf.start) && (conf.start.length + (conf.center || []).length + (conf.end || []).length) > 0)
            l = { start: conf.start || [], center: conf.center || [], end: conf.end || [] };
        // a preview narrower than the bar's real 1920 px screen: the song and the system numbers would run into
        // the clock, so the preview drops them. On the real bar, at full width, nothing is dropped.
        if (root.tight) {
            const drop = { music: 1, lyrics: 1, sysmon: 1 };
            const clip = a => (a || []).filter(x => !drop[String(x)]);
            return { start: clip(l.start), center: clip(l.center), end: clip(l.end) };
        }
        return l;
    }
    // bare = the composed desktop preview, which is a column wide, not a screen wide
    readonly property bool tight: root.bare && root.width > 0 && root.width < 1500
    readonly property var cfg: AB.AetherBarConfig
    // the same look, edge and numbers the real bar computes (see AetherBarWindow.qml)
    readonly property string look: String(root.conf.style || (root.cfg ? root.cfg.style : "floating"))
    readonly property string edge: String(root.conf.position || (root.cfg ? root.cfg.position : "top"))
    readonly property bool vertical: root.edge === "left" || root.edge === "right"
    readonly property bool pills: root.look === "islands" || root.look === "notch"
    readonly property bool minimal: root.look === "minimal"
    readonly property bool full: root.look === "full"
    readonly property bool hypr: root.look === "hypr"
    // the strip's own fill: the hypr look is a darker one (AetherBarWindow.hyprFill)
    readonly property color fill: root.hypr && Cae.AetherStyle.surface.hslLightness < 0.5
        ? Qt.hsla(Cae.AetherStyle.surface.hslHue, Cae.AetherStyle.surface.hslSaturation, Math.min(0.065, Cae.AetherStyle.surface.hslLightness), 1) : M3.surface
    readonly property real endPad: root.hypr ? 16 : root.barH * 0.45
    readonly property bool each: root.look === "islands" && root.cfg && root.cfg.islandEach === true
    readonly property real barH: root.conf.barHeight !== undefined ? Number(root.conf.barHeight) : 25
    readonly property real gap: root.full ? 0 : (root.conf.gap !== undefined ? Number(root.conf.gap) : 8)
    readonly property real radius: root.full || root.minimal ? 0
        : root.pills ? root.barH / 2 : Math.min(root.barH / 2, root.conf.radius !== undefined ? Number(root.conf.radius) : 12)
    readonly property real alpha: root.conf.barOpacity !== undefined ? Number(root.conf.barOpacity) : 0.8
    readonly property bool glass: Cae.WinSettings.glass === "liquid" && !Cae.WinSettings.distroMode
        && root.look !== "black" && root.look !== "notch" && !root.hypr
    // the screen the widgets belong to (they ask it for panels; nothing is opened from here)
    readonly property var scr: Quickshell.screens.length > 0 ? Quickshell.screens[0] : null
    readonly property string wall: String(Cae.RiceFile.value("wall.desktop") || "")
    // the real bar's own spacing between widgets inside a zone
    readonly property real widgetGap: root.each ? 22 : root.hypr ? 16 : 2

    property string now: Qt.formatTime(new Date(), "HH:mm")

    readonly property string facts: Math.round(root.barH) + " px tall, " + (root.look === "minimal" ? "no background" : "corners " + Math.round(root.radius) + " px")
        + ", " + Math.round(root.gap) + " px gap, " + root.alpha.toFixed(2) + " opacity, " + root.look
        + (root.vertical ? ", on the " + root.edge : "") + (root.glass ? ", liquid glass" : "")

    // embedded in a bigger picture (the desktop preview): no backdrop of its own, no wallpaper of its own
    property bool bare: false
    width: parent ? parent.width : 0
    height: root.vertical ? 320 : 96

    Timer {
        interval: 15000
        running: root.visible
        repeat: true
        triggeredOnStart: true
        onTriggered: root.now = Qt.formatTime(new Date(), "HH:mm")
    }

    // ── one zone: the real widgets, in the real order, with the bar's spacing ──
    component ZoneRow: Row {
        id: zr
        required property string zone
        spacing: root.widgetGap
        Repeater {
            model: (root.lay && root.lay[zone]) || []
            AB.BarWidget {
                required property string modelData
                wid: modelData
                screen: root.scr
                barH: root.barH
                vertical: false
                edge: root.edge
                barLook: root.look
                barEach: root.each
                barRadius: root.radius
                barGlass: root.glass
                inset: root.gap + root.barH
            }
        }
    }
    component ZoneCol: Column {
        id: zc
        required property string zone
        spacing: root.widgetGap
        Repeater {
            model: (root.lay && root.lay[zone]) || []
            AB.BarWidget {
                required property string modelData
                wid: modelData
                screen: root.scr
                barH: root.barH
                vertical: true
                edge: root.edge
                barLook: root.look
                barEach: root.each
                barRadius: root.radius
                barGlass: root.glass
                inset: root.gap + root.barH
            }
        }
    }

    // a pill of widgets, the way "islands" and "notch" draw one per zone
    component Group: Rectangle {
        id: gp
        default property alias content: gpRow.data
        height: root.barH
        radius: root.radius
        color: root.look === "notch" ? "#000000" : M3.alpha(M3.surface, root.glass ? root.alpha * 0.5 : root.alpha)
        border.width: root.glass && root.look !== "notch" ? 1 : 0
        border.color: M3.alpha(M3.ink, 0.18)
        implicitWidth: gpRow.implicitWidth + 28
        Row {
            id: gpRow
            anchors.centerIn: parent
            spacing: 0
        }
    }

    Rectangle {   // the desktop behind it, so translucency and corners are seen for what they are
        anchors.fill: parent
        radius: root.bare ? 0 : M3.rM
        clip: true
        color: root.bare ? "transparent" : M3.alpha(M3.primary, 0.16)
        border.width: root.bare ? 0 : 1
        border.color: M3.alpha(M3.ink, 0.13)

        Image {
            anchors.fill: parent
            visible: !root.bare
            source: root.wall !== "" ? "file:///" + root.wall.split("\\").join("/") : ""
            sourceSize.width: 900
            asynchronous: true
            fillMode: Image.PreserveAspectCrop
            opacity: 0.85
        }
        Rectangle {
            anchors.fill: parent
            visible: root.wall === "" && !root.bare
            gradient: Gradient {
                GradientStop { position: 0; color: M3.alpha(M3.primary, 0.5) }
                GradientStop { position: 1; color: M3.alpha(M3.secondaryContainer, 0.5) }
            }
        }

        // ── horizontal bar ──
        Item {
            id: hbar
            visible: !root.vertical
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: root.gap
            anchors.rightMargin: root.gap
            anchors.topMargin: 8
            height: root.barH

            // floating / full: one strip for the whole bar
            Rectangle {
                visible: !root.pills
                anchors.fill: parent
                radius: root.radius
                color: root.minimal ? "transparent" : M3.alpha(root.fill, root.glass ? root.alpha * 0.5 : root.alpha)
                border.width: root.glass && !root.minimal ? 1 : 0
                border.color: M3.alpha(M3.ink, 0.18)
            }

            // islands / notch: one pill per zone, the way the bar draws them
            Group {
                visible: root.pills
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                implicitWidth: zs.implicitWidth + 28
                height: root.barH
                ZoneRow { id: zs; zone: "start" }
            }
            Group {
                visible: root.pills
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.verticalCenter: parent.verticalCenter
                implicitWidth: zc.implicitWidth + 28
                height: root.barH
                ZoneRow { id: zc; zone: "center" }
            }
            Group {
                visible: root.pills
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                implicitWidth: ze.implicitWidth + 28
                height: root.barH
                ZoneRow { id: ze; zone: "end" }
            }

            ZoneRow {
                visible: !root.pills
                zone: "start"
                anchors.left: parent.left
                anchors.leftMargin: root.endPad
                anchors.verticalCenter: parent.verticalCenter
            }
            ZoneRow {
                visible: !root.pills
                zone: "center"
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.verticalCenter: parent.verticalCenter
            }
            ZoneRow {
                visible: !root.pills
                zone: "end"
                anchors.right: parent.right
                anchors.rightMargin: root.endPad
                anchors.verticalCenter: parent.verticalCenter
            }

            T {   // told plainly, so nobody has to guess whether this is the real thing
                visible: ((root.lay.start || []).length + (root.lay.center || []).length + (root.lay.end || []).length) === 0
                anchors.centerIn: parent
                text: "the bar has no widgets yet - add one below"
                font.pixelSize: 11
                color: M3.inkDim
            }
        }

        // ── a bar on the left or right edge: the same widgets, stacked ──
        Item {
            visible: root.vertical
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.horizontalCenter: parent.horizontalCenter
            width: root.barH + root.gap * 2

            Rectangle {
                visible: !root.pills
                anchors.fill: parent
                radius: root.radius
                color: root.minimal ? "transparent" : M3.alpha(root.fill, root.glass ? root.alpha * 0.5 : root.alpha)
                border.width: root.glass && !root.minimal ? 1 : 0
                border.color: M3.alpha(M3.ink, 0.18)
            }
            ZoneCol {
                zone: "start"
                anchors.top: parent.top
                anchors.topMargin: root.gap + 8
                anchors.horizontalCenter: parent.horizontalCenter
            }
            ZoneCol {
                zone: "center"
                anchors.verticalCenter: parent.verticalCenter
                anchors.horizontalCenter: parent.horizontalCenter
            }
            ZoneCol {
                zone: "end"
                anchors.bottom: parent.bottom
                anchors.bottomMargin: root.gap + 8
                anchors.horizontalCenter: parent.horizontalCenter
            }
        }

        // the preview is a picture of the bar, not the bar: nothing in it opens a panel or changes a setting
        MouseArea {
            anchors.fill: parent
            z: 99
            onClicked: {}
        }
    }
}
