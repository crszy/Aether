// Aether shell (AGPL-3.0-or-later). The dashboard that comes out of the middle of the bar (`barDash`): who you are,
// how busy the PC is, the lyrics of the song playing, the sound (levels, where it plays, a mixer, reset) and a small
// terminal. `barDashParts` picks the parts. Everything that costs something runs only while it is `shown`.
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import Caelestia.Components
import Caelestia.Services
import qs.components
import qs.services
import qs.utils
import qs.modules.userpanel.kit as Kit

FocusScope {
    id: dash

    property bool shown: false
    property real maxH: 640
    readonly property bool typing: termL.activeFocus

    readonly property var parts: AetherBarConfig.barDashParts
    function on(p) { return parts.indexOf(p) >= 0; }
    readonly property bool leftOn: on("profile") || on("usage") || on("lyrics")
    readonly property bool rightOn: on("audio") || on("terminal")
    readonly property bool tall: on("lyrics") || rightOn
    readonly property real colW: 380

    implicitWidth: leftOn && rightOn ? colW * 2 + 12 : colW
    implicitHeight: tall ? Math.min(maxH, 640) : Math.max(60, Math.min(maxH, left.implicitHeight))
    width: implicitWidth
    height: implicitHeight

    // the numbers are only read while someone looks at them
    readonly property bool reading: shown && on("usage")
    property bool counted: false
    function count(want) {
        if (want !== counted) {
            counted = want;
            AetherStats.users += want ? 1 : -1;
        }
    }
    onReadingChanged: count(reading)
    // `barMotion`: the parts come in one after another and the rings sweep up, each time it opens
    readonly property bool playing: shown && AetherBarConfig.barMotion
    onPlayingChanged: if (playing) usage.sweep()
    Component.onCompleted: count(reading)
    Component.onDestruction: count(false)

    function resetSound() {
        for (const s of Audio.streams) {
            Audio.setStreamVolume(s, 1);
            Audio.setStreamMuted(s, false);
        }
        if (Audio.sink && Audio.sink.audio)
            Audio.sink.audio.muted = false;
        Audio.setVolume(AetherBarConfig.resetVolume / 100);
    }

    component Card: Rectangle {
        id: card
        property int order: 0
        property bool playOn: false
        property real enter: 1
        opacity: enter
        transform: Translate { y: (1 - card.enter) * 14 }
        onPlayOnChanged: if (playOn) rise.play()
        Component.onCompleted: if (playOn) rise.play()
        Rise { id: rise; item: card; order: card.order }
        radius: 16
        color: Qt.alpha(AetherStyle.textMain, 0.06)
    }
    component Head: ATxt {
        font.pixelSize: 12
        font.weight: Font.DemiBold
        opacity: 0.7
    }

    RowLayout {
        anchors.fill: parent
        spacing: 12

        ColumnLayout {
            id: left
            visible: dash.leftOn
            Layout.preferredWidth: dash.colW
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 12

            // ---- you ----
            Card {
                visible: dash.on("profile")
                playOn: dash.playing
                Layout.fillWidth: true
                implicitHeight: 104
                Item {
                    x: 16
                    width: 72
                    height: 72
                    anchors.verticalCenter: parent.verticalCenter
                    Rectangle {
                        anchors.fill: parent
                        radius: 36
                        color: AetherStyle.primaryContainer
                        ASym { anchors.centerIn: parent; text: "person"; size: 38; color: AetherStyle.textOnPrimaryContainer }
                    }
                    Image {
                        anchors.fill: parent
                        source: "file:///" + `${Paths.home}/.face`.split("\\").join("/")
                        sourceSize: Qt.size(144, 144)
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        visible: status === Image.Ready
                        layer.enabled: visible
                        layer.effect: MultiEffect {
                            maskEnabled: true
                            maskSource: round
                            maskThresholdMin: 0.5
                            maskSpreadAtMin: 1
                        }
                    }
                    Item {
                        id: round
                        anchors.fill: parent
                        visible: false
                        layer.enabled: true
                        Rectangle { anchors.fill: parent; radius: 36 }
                    }
                }
                Column {
                    x: 104
                    width: 130
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 3
                    ATxt { width: parent.width; text: SysInfo.user; font.pixelSize: 17; font.weight: Font.Bold }
                    ATxt { width: parent.width; text: SysInfo.hostname; font.pixelSize: 12; opacity: 0.65 }
                    ATxt { width: parent.width; text: "Up " + SysInfo.uptimeShort; font.pixelSize: 12; opacity: 0.65 }
                }
                Column {
                    anchors.right: parent.right
                    anchors.rightMargin: 16
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2
                    ATxt {
                        anchors.right: parent.right
                        text: Time.format(AetherBarConfig.clock24h ? "HH:mm" : "h:mm AP")
                        font.pixelSize: 22
                        font.weight: Font.Bold
                        color: AetherStyle.primary
                    }
                    ATxt { anchors.right: parent.right; text: Time.format("ddd d MMM"); font.pixelSize: 12; opacity: 0.65 }
                }
            }

            // ---- the PC ----
            Card {
                visible: dash.on("usage")
                order: 1
                playOn: dash.playing
                Layout.fillWidth: true
                implicitHeight: usage.implicitHeight + 28
                UsageRings {
                    id: usage
                    anchors.centerIn: parent
                    ringSize: 80
                    spacing: 30
                }
            }

            // ---- the song ----
            Card {
                visible: dash.on("lyrics")
                order: 2
                playOn: dash.playing
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                ATxt {
                    id: song
                    x: 16
                    y: 14
                    width: parent.width - 32 - keys.width - 8
                    text: Players.active && Players.active.trackTitle ? Players.active.trackTitle : "Nothing playing"
                    textFormat: Text.PlainText
                    font.weight: Font.DemiBold
                }
                ATxt {
                    x: 16
                    anchors.top: song.bottom
                    anchors.topMargin: 2
                    width: song.width
                    text: Players.active && Players.active.trackArtist ? Players.active.trackArtist : ""
                    textFormat: Text.PlainText
                    font.pixelSize: 12
                    opacity: 0.65
                }
                Row {
                    id: keys
                    anchors.right: parent.right
                    anchors.rightMargin: 12
                    y: 14
                    spacing: 4
                    visible: !!Players.active
                    ABtn { size: 30; icon: "skip_previous"; onClicked: if (Players.active && Players.active.canGoPrevious) Players.active.previous() }
                    ABtn { size: 30; on: true; icon: Players.active && Players.active.isPlaying ? "pause" : "play_arrow"; onClicked: if (Players.active && Players.active.canTogglePlaying) Players.active.togglePlaying() }
                    ABtn { size: 30; icon: "skip_next"; onClicked: if (Players.active && Players.active.canGoNext) Players.active.next() }
                }
                Loader {
                    anchors.fill: parent
                    anchors.margins: 12
                    anchors.topMargin: 60
                    active: dash.shown && dash.on("lyrics")
                    sourceComponent: Kit.Lyrics {
                        source: "caelestia"
                        color: AetherStyle.textMain
                        activeColor: AetherStyle.primary
                    }
                }
            }
            Item { visible: !dash.on("lyrics"); Layout.fillHeight: true }
        }

        ColumnLayout {
            visible: dash.rightOn
            Layout.preferredWidth: dash.colW
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 12

            // ---- the sound ----
            Card {
                visible: dash.on("audio")
                order: 1
                playOn: dash.playing
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true

                id: sound
                readonly property bool nova: dash.on("nova") && NovaApo.available
                property bool novaTab: false
                readonly property bool live: dash.shown && dash.on("audio") && !(nova && novaTab)
                Row {
                    id: tabs
                    visible: sound.nova
                    x: 12
                    y: 12
                    spacing: 6
                    ABtn { size: 28; icon: "volume_up"; label: "Sound"; on: !sound.novaTab; onClicked: sound.novaTab = false }
                    ABtn { size: 28; icon: "mic"; label: "NovaAPO"; on: sound.novaTab; onClicked: sound.novaTab = true }
                }
                Loader {
                    anchors.fill: parent
                    anchors.margins: 12
                    anchors.topMargin: 52
                    active: sound.nova && sound.novaTab
                    sourceComponent: NovaCard {}
                }
                Item {
                    anchors.fill: parent
                    anchors.topMargin: sound.nova ? 40 : 0
                    visible: !(sound.nova && sound.novaTab)

                    ServiceRef { service: sound.live ? Audio.cava : null }
                    VisualiserBars {
                        id: bars
                        x: 16
                        y: 12
                        width: parent.width - 32
                        height: 54
                        values: Audio.cava.values
                        primaryColor: AetherStyle.primary
                        secondaryColor: Qt.alpha(AetherStyle.primary, 0.4)
                        rounding: 3
                        spacing: 3
                        animationDuration: 120
                    }
                    FrameAnimation {
                        running: sound.live && !bars.settled
                        onTriggered: bars.advance(frameTime)
                    }
                    RowLayout {
                        x: 12
                        y: 74
                        width: parent.width - 28
                        spacing: 10
                        ABtn {
                            size: 32
                            icon: Audio.muted ? "volume_off" : "volume_up"
                            onClicked: if (Audio.sink && Audio.sink.audio) Audio.sink.audio.muted = !Audio.muted
                        }
                        ALevel { Layout.fillWidth: true; value: Audio.volume; dim: Audio.muted; onMoved: v => Audio.setVolume(v) }
                        ATxt { Layout.preferredWidth: 38; horizontalAlignment: Text.AlignRight; text: Math.round(Audio.volume * 100) + "%" }
                    }
                    Flickable {
                        id: scroll
                        anchors.fill: parent
                        anchors.leftMargin: 16
                        anchors.rightMargin: 16
                        anchors.topMargin: 114
                        anchors.bottomMargin: 52
                        contentHeight: lists.height
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        Column {
                            id: lists
                            width: scroll.width
                            spacing: 4
                            Head { text: "Play on" }
                            Repeater {
                                model: Audio.sinks
                                Rectangle {
                                    id: out
                                    required property var modelData
                                    readonly property bool on: !!Audio.sink && Audio.sink.id === modelData.id
                                    width: lists.width
                                    height: 30
                                    radius: 10
                                    color: on ? Qt.alpha(AetherStyle.primary, 0.18) : om.containsMouse ? Qt.alpha(AetherStyle.textMain, 0.08) : "transparent"
                                    ASym { x: 8; anchors.verticalCenter: parent.verticalCenter; size: 17; text: out.on ? "radio_button_checked" : "radio_button_unchecked"; color: out.on ? AetherStyle.primary : AetherStyle.textSub }
                                    ATxt { x: 34; width: parent.width - 42; anchors.verticalCenter: parent.verticalCenter; text: out.modelData.description || out.modelData.name; textFormat: Text.PlainText; font.pixelSize: 12 }
                                    MouseArea { id: om; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: Audio.setAudioSink(out.modelData) }
                                }
                            }
                            Item { width: 1; height: 4 }
                            Head { text: Audio.streams.length > 0 ? "Apps" : "No app is playing sound" }
                            Repeater {
                                model: Audio.streams
                                RowLayout {
                                    id: app
                                    required property var modelData
                                    readonly property bool off: Audio.getStreamMuted(modelData)
                                    width: lists.width
                                    height: 32
                                    spacing: 8
                                    ABtn { size: 26; icon: app.off ? "volume_off" : "volume_up"; onClicked: Audio.setStreamMuted(app.modelData, !app.off) }
                                    ATxt { Layout.preferredWidth: 104; text: Audio.getStreamName(app.modelData); textFormat: Text.PlainText; font.pixelSize: 12 }
                                    ALevel { Layout.fillWidth: true; value: Audio.getStreamVolume(app.modelData); dim: app.off; onMoved: v => Audio.setStreamVolume(app.modelData, v) }
                                    ATxt { Layout.preferredWidth: 36; horizontalAlignment: Text.AlignRight; text: Math.round(Audio.getStreamVolume(app.modelData) * 100) + "%"; font.pixelSize: 12 }
                                }
                            }
                        }
                    }
                    Row {
                        x: 12
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 12
                        spacing: 8
                        ABtn { size: 30; icon: "restart_alt"; label: "Reset volumes"; onClicked: dash.resetSound() }
                        // which app plays on which device is Windows' own page
                        ABtn {
                            size: 30
                            icon: "alt_route"
                            label: "Route each app"
                            onClicked: {
                                Quickshell.execDetached(["explorer.exe", "ms-settings:apps-volume"]);
                                AetherBarConfig.popClose();
                            }
                        }
                    }
                }
            }

            // ---- a terminal: one command at a time; the button opens a real one ----
            FocusScope {
                id: termL
                visible: dash.on("terminal")
                property real enter: 1
                opacity: enter
                transform: Translate { y: (1 - termL.enter) * 14 }
                Rise { id: termRise; item: termL; order: 2 }
                Component.onCompleted: if (dash.playing) termRise.play()
                Connections {
                    target: dash
                    function onPlayingChanged() { if (dash.playing) termRise.play(); }
                }
                Layout.fillWidth: true
                Layout.fillHeight: !dash.on("audio")
                Layout.preferredHeight: 190
                Loader {
                    anchors.fill: parent
                    active: dash.on("terminal")
                    sourceComponent: Kit.Console {
                        textColor: AetherStyle.textMain
                        promptColor: AetherStyle.primary
                        color: Qt.alpha(AetherStyle.textMain, 0.06)
                        border.width: 0
                        radius: 16
                    }
                }
                ABtn {
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 8
                    size: 26
                    icon: "open_in_new"
                    onClicked: {
                        Quickshell.execDetached(GlobalConfig.general.apps.terminal);
                        AetherBarConfig.popClose();
                    }
                }
            }
        }
    }
}
