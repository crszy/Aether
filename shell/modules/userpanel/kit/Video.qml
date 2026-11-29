// Kit: a video (mp4, webm, mkv ... whatever Windows can play) for your own panels, widgets and tabs.
//   import qs.modules.userpanel.kit
//   Video { source: "D:/Clips/intro.mp4"; width: 480; height: 270 }
// It loops and is muted unless you say otherwise, and pauses while it is hidden (another tab, panel closed).
import QtQuick
import QtMultimedia
import Quickshell

Item {
    id: root

    property string source: ""          // a file path ("D:/x.mp4", "~/Videos/x.mp4") or a URL
    property bool loop: true
    property bool muted: true
    property real volume: 0.6           // 0..1
    property bool autoPlay: true
    property int fillMode: VideoOutput.PreserveAspectCrop   // .PreserveAspectFit, .Stretch
    readonly property alias player: player
    readonly property bool playing: player.playbackState === MediaPlayer.PlayingState
    readonly property string url: {
        const s = String(source || "").trim().replace(/\\/g, "/");
        if (!s)
            return "";
        if (/^[a-z][a-z0-9+.-]+:\/\//i.test(s))
            return s;   // file:///..., https://...
        const home = String(Quickshell.env("USERPROFILE") || "").replace(/\\/g, "/");
        const p = s.startsWith("~/") ? home + s.slice(1) : s;
        return "file:///" + p.replace(/^\/+/, "");
    }

    function play(): void { player.play(); }
    function pause(): void { player.pause(); }
    function toggle(): void { playing ? player.pause() : player.play(); }

    implicitWidth: 480
    implicitHeight: 270

    MediaPlayer {
        id: player

        source: root.url
        loops: root.loop ? MediaPlayer.Infinite : 1
        videoOutput: out
        audioOutput: AudioOutput {
            muted: root.muted
            volume: root.volume
        }
        onSourceChanged: if (root.autoPlay && root.visible) play()
    }

    VideoOutput {
        id: out

        anchors.fill: parent
        fillMode: root.fillMode
    }

    onVisibleChanged: {
        if (!visible)
            player.pause();
        else if (root.autoPlay)
            player.play();
    }
    Component.onCompleted: if (root.autoPlay && root.visible && root.url) player.play()
}
