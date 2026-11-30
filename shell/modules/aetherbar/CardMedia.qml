// Aether shell (AGPL-3.0-or-later). Now playing as a card (the notch's Media tab): the cover spins inside a
// dotted ring while the song plays, title / artist / which app, a seek bar with times, and shuffle, previous,
// play, next and repeat. Fills whatever it is put in; `dark` = drawn on the black notch.
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Widgets
import qs.services

Item {
    id: card
    property bool dark: false
    readonly property var p: Players.active
    readonly property color fg: dark ? "#ffffff" : AetherStyle.textMain
    readonly property color sub: dark ? Qt.rgba(1, 1, 1, 0.6) : AetherStyle.textSub
    property real spin: 0

    function fmt(sec) {
        if (!isFinite(sec) || sec < 0)
            sec = 0;
        const m = Math.floor(sec / 60);
        const s = Math.floor(sec % 60);
        return m + ":" + (s < 10 ? "0" : "") + s;
    }

    // Windows' media session only reports the position on change: ask while visible and playing
    Timer {
        running: card.visible && !!card.p && card.p.isPlaying
        interval: 250
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            card.p && card.p.positionChanged();
            card.spin = (card.spin + 360 * 250 / 16000) % 360;
        }
    }

    Column {
        anchors.centerIn: parent
        visible: !card.p
        spacing: 6
        ASym { anchors.horizontalCenter: parent.horizontalCenter; text: "music_off"; size: 40; color: card.sub }
        ATxt { anchors.horizontalCenter: parent.horizontalCenter; text: "Nothing playing"; color: card.sub }
    }

    Row {
        visible: !!card.p
        anchors.fill: parent
        anchors.margins: 6
        spacing: 22

        // the cover in a dotted ring
        Item {
            id: art
            width: Math.min(parent.height, 190)
            height: width
            anchors.verticalCenter: parent.verticalCenter
            Repeater {
                model: 48
                Rectangle {
                    required property int index
                    readonly property real a: index / 48 * Math.PI * 2 + card.spin * Math.PI / 180 * 0.4
                    width: 3
                    height: 3
                    radius: 1.5
                    color: index % 4 === 0 ? AetherStyle.primary : Qt.alpha(card.fg, 0.35)
                    x: art.width / 2 + Math.cos(a) * (art.width / 2 - 3) - 1.5
                    y: art.height / 2 + Math.sin(a) * (art.height / 2 - 3) - 1.5
                }
            }
            ClippingRectangle {
                anchors.centerIn: parent
                width: parent.width - 22
                height: width
                radius: width / 2
                color: AetherStyle.primaryContainer
                Image {
                    anchors.fill: parent
                    source: card.p ? (card.p.trackArtUrl || "") : ""
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    sourceSize.width: 384
                    rotation: card.spin
                }
                ASym {
                    anchors.centerIn: parent
                    visible: !card.p || !card.p.trackArtUrl
                    text: "album"
                    size: parent.width * 0.4
                    color: AetherStyle.palette.m3onPrimaryContainer
                }
            }
            Rectangle {   // the spindle hole
                anchors.centerIn: parent
                width: 14
                height: 14
                radius: 7
                color: card.dark ? "#000000" : AetherStyle.surface
            }
        }

        Column {
            width: parent.width - art.width - parent.spacing
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6
            ATxt {
                width: parent.width
                text: card.p ? (card.p.trackTitle || "Unknown") : ""
                font.pixelSize: 20
                font.weight: Font.Bold
                color: card.fg
            }
            ATxt {
                width: parent.width
                text: card.p ? (card.p.trackArtist || "") : ""
                font.pixelSize: 14
                color: card.sub
            }
            Row {
                spacing: 6
                ASym { text: "cast"; size: 14; color: AetherStyle.primary }
                ATxt {
                    text: card.p ? Players.getIdentity(card.p) : ""
                    font.pixelSize: 12
                    color: AetherStyle.primary
                }
            }
            Item { width: 1; height: 8 }
            // seek bar
            Item {
                width: parent.width
                height: 14
                readonly property real frac: card.p && card.p.length > 0 ? Math.max(0, Math.min(1, card.p.position / card.p.length)) : 0
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width
                    height: 5
                    radius: 2.5
                    color: Qt.alpha(card.fg, 0.18)
                    Rectangle {
                        width: parent.width * parent.parent.frac
                        height: parent.height
                        radius: 2.5
                        color: AetherStyle.primary
                        Behavior on width { NumberAnimation { duration: 240 } }
                    }
                }
                Rectangle {
                    x: parent.width * parent.frac - 6
                    anchors.verticalCenter: parent.verticalCenter
                    width: 12
                    height: 12
                    radius: 6
                    color: AetherStyle.primary
                    visible: sk.containsMouse
                }
                MouseArea {
                    id: sk
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    enabled: !!card.p && card.p.canSeek !== false && card.p.length > 0
                    onClicked: m => card.p.position = m.x / width * card.p.length
                }
            }
            Item {
                width: parent.width
                height: 16
                ATxt { text: card.fmt(card.p ? card.p.position : 0); font.pixelSize: 11; color: card.sub }
                ATxt { anchors.right: parent.right; text: card.fmt(card.p ? card.p.length : 0); font.pixelSize: 11; color: card.sub }
            }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 10
                ABtn {
                    size: 34
                    icon: "shuffle"
                    base: card.fg
                    on: !!card.p && !!card.p.shuffle
                    opacity: card.p && card.p.shuffleSupported ? 1 : 0.35
                    anchors.verticalCenter: parent.verticalCenter
                    onClicked: if (card.p && card.p.shuffleSupported) card.p.shuffle = !card.p.shuffle
                }
                ABtn {
                    size: 40
                    icon: "skip_previous"
                    base: card.fg
                    anchors.verticalCenter: parent.verticalCenter
                    onClicked: card.p && card.p.previous()
                }
                ABtn {
                    size: 52
                    big: true
                    icon: card.p && card.p.isPlaying ? "pause" : "play_arrow"
                    anchors.verticalCenter: parent.verticalCenter
                    onClicked: card.p && card.p.togglePlaying()
                }
                ABtn {
                    size: 40
                    icon: "skip_next"
                    base: card.fg
                    anchors.verticalCenter: parent.verticalCenter
                    onClicked: card.p && card.p.next()
                }
                ABtn {
                    size: 34
                    readonly property int loop: card.p && card.p.loopState !== undefined ? Number(card.p.loopState) : 0
                    icon: loop === 1 ? "repeat_one" : "repeat"
                    base: card.fg
                    on: loop > 0
                    opacity: card.p && card.p.loopSupported ? 1 : 0.35
                    anchors.verticalCenter: parent.verticalCenter
                    // None -> Playlist -> Track -> None (MprisLoopState: 0 none, 1 track, 2 playlist)
                    onClicked: if (card.p && card.p.loopSupported) card.p.loopState = loop === 0 ? 2 : loop === 2 ? 1 : 0
                }
            }
        }
    }
}
