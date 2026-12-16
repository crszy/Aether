// The clock on Aether's lock screen, in the style picked under Aether Settings > Lock screen > The clock
// (windows.json "lockFace"). Colours are the colour scheme's, so every style follows the wallpaper.
// Only the chosen style is loaded. Use it in your own lock file:
//   import qs.modules.lock.faces
//   LockFace { u: root.height / 1080 }
import QtQuick
import Caelestia.Config
import qs.services

Item {
    id: root

    property string face: WinSettings.lockFace       // plain flip vintage vertical mac tall pixel cyber terminal
    property real u: 1                               // 1 = drawn for a 1080 px high screen
    property bool seconds: WinSettings.lockFaceSeconds
    property bool showDate: WinSettings.lockFaceDate
    property int side: Qt.AlignHCenter               // Qt.AlignLeft / AlignRight when it sits at an edge

    readonly property var pal: Colours.palette
    readonly property string hh: Qt.formatTime(Time.date, "hh")     // 24 hours, like AetherLock's own clock
    readonly property string mm: Time.minuteStr
    readonly property string ss: String(Time.seconds).padStart(2, "0")
    readonly property string hms: hh + ":" + mm + (seconds ? ":" + ss : "")
    readonly property string day: Qt.formatDate(Time.date, "dddd, d MMMM")
    readonly property string sans: Tokens.font.body.small.family
    // the monospace font from the settings, else the first one this PC has
    readonly property string mono: {
        const all = Qt.fontFamilies();
        return [Tokens.font.mono.small.family, "JetBrainsMono NF", "JetBrainsMono Nerd Font", "Cascadia Mono"].find(f => all.indexOf(f) >= 0) ?? "Consolas";
    }
    readonly property var faces: ({ flip: flip, vintage: vintage, vertical: vertical, mac: mac, tall: tall, pixel: pixel, cyber: cyber, terminal: terminal })

    implicitWidth: loader.implicitWidth
    implicitHeight: loader.implicitHeight

    Loader {
        id: loader

        sourceComponent: root.faces[root.face] ?? plain
    }

    Component { id: plain; PlainFace { clock: root } }
    Component { id: flip; FlipFace { clock: root } }
    Component { id: vintage; FlipFace { clock: root; vintage: true } }
    Component { id: vertical; VerticalFace { clock: root } }
    Component { id: mac; MacFace { clock: root } }
    Component { id: tall; MacFace { clock: root; stretch: 1.7 } }
    Component { id: pixel; PixelFace { clock: root } }
    Component { id: cyber; CyberFace { clock: root } }
    Component { id: terminal; TerminalFace { clock: root } }
}
