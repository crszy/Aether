// Kit: the lyrics of the song playing now. Two lyrics systems to pick from:
//   source: "dms"        DankMaterialShell's lyrics system (synced when the source has timings, plain text otherwise)
//   source: "caelestia"  Caelestia's lyrics service, the one Aether's own dashboard uses
//   import qs.modules.userpanel.kit
//   Lyrics { width: 600; height: 300 }               // scrolling list, the current line big
//   Lyrics { lines: 1 }                               // just the current line (for a bar widget)
//   Lyrics { source: "caelestia" }
// `current` is the line being sung now, `all` every line, if you want to draw them yourself.
// The DMS one works even when no part of your mix comes from DMS: it starts DMS's services itself.
import QtQuick
import Caelestia.Services as Cs
import qs.components
import qs.services
import qs.dms.Common as DmsCommon
import qs.dms.DCommon.Common as DmsDC
import qs.dms.Services as Dms

Item {
    id: root

    property string source: "dms"         // "dms" | "caelestia"
    property int lines: 0                 // 0 = the whole list, 1 = only the current line
    property color color: Colours.palette.m3onSurface
    property color activeColor: Colours.palette.m3primary
    property real fontSize: 12
    property string empty: "No lyrics for this song"

    readonly property bool dms: source !== "caelestia"
    // DMS's service is only touched when it is the one picked, and only after DMS's services are wired up
    property bool _booted: false
    readonly property var ctl: dms && _booted ? Dms.LyricsService.controller : null
    readonly property bool synced: dms ? !!(ctl && ctl.synced) : Cs.Lyrics.hasLyrics
    readonly property var all: dms ? (!ctl ? [] : ctl.synced ? ctl.lines.map(l => (l.parts ?? []).filter(p => !p.background).map(p => p.x).join(" ").trim())
                                                            : (ctl.plainLines ?? []))
                                   : (Cs.Lyrics.hasLyrics ? Cs.Lyrics.lyrics : [])
    readonly property real now: Players.active ? Players.active.position : 0
    readonly property int at: dms ? (ctl && ctl.synced ? ctl.activeIndex : -1)
                                  : (Cs.Lyrics.hasLyrics ? Cs.Lyrics.indexForTime(now + 0.15) : -1)
    readonly property string current: at >= 0 ? (all[at] ?? "") : ""

    implicitWidth: 520
    implicitHeight: lines === 1 ? one.implicitHeight : 280

    // DMS's services need what dms/DmsHost.qml sets up when it starts. When no part of the mix is DMS, the
    // host isn't loaded, so do the same wiring here first (the same values: harmless if the host comes later).
    function _boot(): void {
        if (_booted || !dms)
            return;
        if (!WinSettings.dmsAny) {
            DmsDC.Style.theme = DmsCommon.Theme;
            DmsDC.Style.settings = DmsCommon.SettingsData;
            DmsDC.I18n.backend = DmsCommon.I18n;
            DmsDC.Paths.backend = DmsCommon.Paths;
            DmsDC.Log.backend = Dms.Log;
            DmsDC.Host.session = Dms.SessionService;
            DmsDC.Host.cache = DmsCommon.CacheData;
            DmsDC.Host.files = Dms.FilesService;
        }
        _booted = true;
    }

    // the DMS lyrics system only works while someone is listening
    property bool _ref: false
    function _sync(): void {
        _boot();
        if (dms && !_ref) { Dms.LyricsService.addRef(); _ref = true; }
        else if (!dms && _ref) { Dms.LyricsService.removeRef(); _ref = false; }
    }
    onDmsChanged: _sync()
    Component.onCompleted: _sync()
    Component.onDestruction: if (_ref) Dms.LyricsService.removeRef()

    // Caelestia's service: tell it the song, and keep the position fresh while shown
    readonly property var _track: {
        if (dms)
            return 0;
        const p = Players.active;
        if (p)
            Cs.Lyrics.setTrack(p.trackArtist, p.trackTitle, p.trackAlbum, p.length);
        return 0;
    }
    Timer {
        running: !root.dms && root.visible && !!Players.active
        interval: 150
        repeat: true
        onTriggered: Players.active && Players.active.positionChanged()
    }
    StyledText {
        id: one

        visible: root.lines === 1 || root.all.length === 0
        anchors.centerIn: parent
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
        text: root.all.length === 0 ? root.empty : (root.current || "♪")
        color: root.all.length === 0 ? Colours.palette.m3outline : root.activeColor
        font.pointSize: root.fontSize
    }

    ListView {
        id: list

        visible: root.lines !== 1 && root.all.length > 0
        anchors.fill: parent
        clip: true
        model: root.all
        spacing: 6
        currentIndex: root.at
        highlightRangeMode: ListView.ApplyRange
        preferredHighlightBegin: height / 2 - 20
        preferredHighlightEnd: height / 2 + 20
        highlightMoveDuration: 300
        boundsBehavior: Flickable.StopAtBounds
        delegate: StyledText {
            required property var modelData
            required property int index
            readonly property bool on: index === root.at

            width: list.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: String(modelData || " ")
            color: on ? root.activeColor : root.color
            opacity: on || !root.synced ? 1 : 0.55
            font.pointSize: on ? root.fontSize * 1.35 : root.fontSize
            font.bold: on

            Behavior on font.pointSize {
                NumberAnimation { duration: 200 }
            }
        }
    }
}
