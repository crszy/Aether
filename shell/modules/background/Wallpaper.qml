pragma ComponentBehavior: Bound

import QtQuick
import QtMultimedia
import Quickshell
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.filedialog
import qs.components.widgets
import qs.services
import qs.utils
import qs.modules.aetherbar as AB

Item {
    id: root

    property bool completed
    // Aether: each screen draws its own active desktop's wallpaper (or its monitor's), so two monitors on
    // desktops with different wallpapers each show their own; with none set anywhere it is the global one
    property ShellScreen shellScreen
    readonly property var mon: shellScreen ? Hypr.monitorFor(shellScreen) : null
    readonly property string own: AB.AetherBarConfig.perScreenWalls && mon ? AB.AetherBarConfig.screenWall(mon.name, mon.activeWorkspace?.id ?? Hypr.activeWsId) : ""

    // A video wallpaper plays here, on the desktop layer, muted and looping. The still below stays for pictures
    // (and for the moment before the video has its first frame).
    readonly property string path: root.own !== "" && !Wallpapers.showPreview ? root.own : Wallpapers.current
    readonly property bool video: /\.(mp4|webm|mkv|mov|avi|m4v|wmv|flv)$/i.test(root.path)
    readonly property string videoUrl: {
        const p = String(root.path || "").replace(/\\/g, "/");
        return p === "" ? "" : "file:///" + p.replace(/^\/+/, "");
    }

    Component.onCompleted: completed = true

    Loader {
        anchors.fill: parent
        active: root.completed && root.video

        sourceComponent: Item {
            VideoOutput {
                id: videoOut
                anchors.fill: parent
                fillMode: VideoOutput.PreserveAspectCrop
            }
            MediaPlayer {
                id: videoPlayer
                source: root.videoUrl
                loops: MediaPlayer.Infinite
                videoOutput: videoOut
                audioOutput: AudioOutput { muted: true }
                onSourceChanged: if (root.video) play()
            }
            Component.onCompleted: if (root.video) videoPlayer.play()
        }
    }

    Loader {
        asynchronous: true
        anchors.fill: parent

        active: root.completed && !impl.source

        sourceComponent: StyledRect {
            color: Colours.palette.m3surfaceContainer

            Row {
                anchors.centerIn: parent
                spacing: Tokens.spacing.largeIncreased

                MaterialIcon {
                    text: "sentiment_stressed"
                    color: Colours.palette.m3onSurfaceVariant
                    fontStyle: Tokens.font.icon.builders.extraLarge.scale(5).build()
                }

                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Tokens.spacing.small

                    StyledText {
                        text: Tr.tr("Wallpaper missing?")
                        color: Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.body.builders.large.size(28 * 2).weight(Font.Bold).build()
                    }

                    StyledRect {
                        implicitWidth: selectWallText.implicitWidth + Tokens.padding.extraLargeIncreased
                        implicitHeight: selectWallText.implicitHeight + Tokens.padding.small

                        radius: Tokens.rounding.full
                        color: Colours.palette.m3primary

                        FileDialog {
                            id: dialog

                            title: Tr.tr("Select a wallpaper")
                            filterLabel: Tr.tr("Image files")
                            filters: Images.validImageExtensions
                            onAccepted: path => Wallpapers.setWallpaper(path)
                        }

                        StateLayer {
                            radius: parent.radius
                            color: Colours.palette.m3onPrimary
                            onClicked: dialog.open()
                        }

                        StyledText {
                            id: selectWallText

                            anchors.centerIn: parent

                            text: Tr.tr("Set it now!")
                            color: Colours.palette.m3onPrimary
                            font: Tokens.font.body.large
                        }
                    }
                }
            }
        }
    }

    WallpaperImpl {
        id: impl

        anchors.fill: parent
        visible: !root.video
        source: root.path  // picker previews show everywhere
    }
}
