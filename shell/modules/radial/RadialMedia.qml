// Aether radial menu - the Media panel: what plays, in the menu (AGPL-3.0-or-later, part of the Aether shell).
// Cover, title, a seek bar, the controls and the volume; the other players as chips to switch to.
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Services.Mpris
import qs.services

Item {
    id: mp

    required property var win
    readonly property color accent: win.panelColor
    readonly property var p: Players.active
    readonly property string art: Players.getArtUrl(p)

    function time(s: real): string {
        s = Math.max(0, Math.floor(s || 0));
        const m = Math.floor(s / 60), r = s % 60;
        return m + ":" + (r < 10 ? "0" : "") + r;
    }

    // Mpris only says where it is when asked
    Timer {
        running: mp.visible && !!mp.p && mp.p.isPlaying
        interval: 500
        repeat: true
        onTriggered: if (mp.p) mp.p.positionChanged()
    }

    Text {
        anchors.centerIn: parent
        visible: !mp.p
        text: "Nothing is playing"
        font.pixelSize: 16
        color: AetherStyle.textSub
    }

    // the cover, big and blurred, behind it all
    Image {
        id: bg
        anchors.fill: parent
        visible: !!mp.p && mp.art !== ""
        source: mp.art
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        opacity: 0.35
        layer.enabled: true
        layer.effect: MultiEffect { blurEnabled: true; blur: 1; blurMax: 64; saturation: 0.3 }
    }

    Item {
        anchors.fill: parent
        visible: !!mp.p

        Rectangle {
            id: cover
            anchors { left: parent.left; top: parent.top; leftMargin: 6; topMargin: 6 }
            width: Math.min(parent.height - 110, parent.width * 0.42)
            height: width
            radius: 20
            color: Qt.rgba(1, 1, 1, 0.06)
            clip: true
            Image {
                anchors.fill: parent
                source: mp.art
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                visible: status === Image.Ready
            }
            Text {
                anchors.centerIn: parent
                visible: mp.art === ""
                text: "music_note"
                font.family: "Material Symbols Rounded"
                font.pixelSize: 72
                color: mp.accent
            }
            layer.enabled: true
            layer.effect: MultiEffect { shadowEnabled: true; shadowBlur: 0.8; shadowColor: "#a0000000"; shadowVerticalOffset: 8 }
            scale: mp.p && mp.p.isPlaying ? 1 : 0.94
            Behavior on scale { NumberAnimation { duration: 420; easing.type: Easing.OutBack } }
        }

        Column {
            anchors { left: cover.right; leftMargin: 24; right: parent.right; verticalCenter: cover.verticalCenter }
            spacing: 6
            Text {
                width: parent.width
                elide: Text.ElideRight
                text: mp.p ? (mp.p.trackTitle || "Unknown") : ""
                font.pixelSize: 24
                font.weight: Font.Bold
                color: AetherStyle.textMain
            }
            Text {
                width: parent.width
                elide: Text.ElideRight
                text: mp.p ? [mp.p.trackArtist, mp.p.trackAlbum].filter(x => x).join("  ·  ") : ""
                font.pixelSize: 14
                color: AetherStyle.textSub
            }
            Text {
                text: mp.p ? Players.getIdentity(mp.p) : ""
                font.pixelSize: 11
                color: mp.accent
            }
            Item { width: 1; height: 14 }
            // seek
            Item {
                width: parent.width
                height: 18
                visible: !!mp.p && mp.p.length > 0
                Rectangle {
                    id: track
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width; height: 6; radius: 3
                    color: Qt.rgba(1, 1, 1, 0.12)
                    Rectangle {
                        width: mp.p && mp.p.length > 0 ? parent.width * Math.min(1, mp.p.position / mp.p.length) : 0
                        height: parent.height; radius: 3
                        color: mp.accent
                        Behavior on width { NumberAnimation { duration: 450 } }
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    enabled: !!mp.p && mp.p.canSeek
                    onClicked: m => { mp.p.position = mp.p.length * m.x / width; }
                }
            }
            Row {
                width: parent.width
                visible: !!mp.p && mp.p.length > 0
                Text { text: mp.p ? mp.time(mp.p.position) : ""; font.pixelSize: 11; color: AetherStyle.textSub; width: parent.width / 2 }
                Text { text: mp.p ? mp.time(mp.p.length) : ""; font.pixelSize: 11; color: AetherStyle.textSub; width: parent.width / 2; horizontalAlignment: Text.AlignRight }
            }
            Item { width: 1; height: 6 }
            Row {
                spacing: 12
                RadialBtn { size: 46; sym: "skip_previous"; accent: mp.accent; onClicked: if (mp.p && mp.p.canGoPrevious) mp.p.previous() }
                RadialBtn { size: 58; sym: mp.p && mp.p.isPlaying ? "pause" : "play_arrow"; on: true; accent: mp.accent; onClicked: if (mp.p && mp.p.canTogglePlaying) mp.p.togglePlaying() }
                RadialBtn { size: 46; sym: "skip_next"; accent: mp.accent; onClicked: if (mp.p && mp.p.canGoNext) mp.p.next() }
            }
        }
    }

    // volume + the other players, along the bottom
    Row {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: 6; rightMargin: 6 }
        spacing: 12
        RadialBtn {
            id: muteB
            anchors.verticalCenter: parent.verticalCenter
            size: 34
            sym: Audio.muted ? "volume_off" : Audio.volume < 0.4 ? "volume_down" : "volume_up"
            accent: mp.accent
            onClicked: if (Audio.sink && Audio.sink.audio) Audio.sink.audio.muted = !Audio.sink.audio.muted
        }
        Item {
            id: vol
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(120, parent.width - muteB.width - players.width - 60)
            height: 26
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width; height: 8; radius: 4
                color: Qt.rgba(1, 1, 1, 0.12)
                Rectangle {
                    width: parent.width * Math.min(1, Audio.volume)
                    height: parent.height; radius: 4
                    color: Audio.muted ? AetherStyle.textSub : mp.accent
                }
            }
            Text {
                anchors { right: parent.right; bottom: parent.top }
                text: Math.round(Audio.volume * 100) + " %"
                font.pixelSize: 10
                color: AetherStyle.textSub
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                function set(x: real): void { Audio.setVolume(Math.max(0, Math.min(1, x / width))); }
                onPressed: m => set(m.x)
                onPositionChanged: m => { if (pressed) set(m.x); }
                onWheel: w => Audio.setVolume(Math.max(0, Math.min(1, Audio.volume + (w.angleDelta.y > 0 ? 0.05 : -0.05))))
            }
        }
        Row {
            id: players
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6
            Repeater {
                model: Players.list.length > 1 ? Players.list : []
                RadialBtn {
                    required property var modelData
                    size: 28
                    text: Players.getIdentity(modelData)
                    accent: mp.accent
                    on: modelData === mp.p
                    onClicked: Players.manualActive = modelData
                }
            }
        }
    }
}
