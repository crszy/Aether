// Liquid glass for the VS menu (the whole window): a clear slab over the live backdrop (the background video), not a frosted blur.
// The backdrop is a ShaderEffectSource the window keeps of the video; vs_glass.frag bends it through a convex edge
// (refraction, the rim magnifies and pulls the picture in), splits the colours a little at the edge (dispersion),
// lights the rim with a Fresnel term and a specular highlight from a light the mouse moves, and shades the far edge
// for thickness. With nothing behind it (no video) it is the same shader over the flat window colour.
// How it is built follows the public recreations of Apple's Liquid Glass: displacement through a lens height
// profile, Snell-style bending, chromatic aberration, Fresnel + specular rim (liquidGL, ybouane/liquidglass,
// Liquid Glass Studio).
import QtQuick
import Quickshell

Item {
    id: g

    property Item source: null        // a ShaderEffectSource (or any texture provider) of the backdrop
    property real srcW: 1             // the backdrop's size, px
    property real srcH: 1
    property real originX: x          // this slab's top-left in the backdrop, px
    property real originY: y
    property real radius: 24
    property real bezel: Prefs.liqRim               // rim width: how far in the glass is curved
    property real refraction: Prefs.liqRefraction   // px the rim bends the picture
    property real frost: 0                          // no blur: liquid glass is clear
    property color tint: Qt.rgba(0.06, 0.06, 0.09, 1)
    property real tintAmt: Prefs.liqTint            // 5-12 % is glass
    property real reflection: Prefs.liqReflect
    property real glow: 1
    property bool clear: false                      // see-through: only the rim is drawn, the desktop shows in the middle
    readonly property real lightRad: Prefs.liqLight * Math.PI / 180
    property real lightX: Math.cos(lightRad)        // where the light comes from (225 deg = top-left)
    property real lightY: Math.sin(lightRad)

    // no backdrop: plain, still the same shape
    Rectangle {
        anchors.fill: parent
        visible: !g.source
        radius: g.radius
        color: Qt.rgba(g.tint.r, g.tint.g, g.tint.b, 0.9)
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.1)
    }
    ShaderEffect {
        anchors.fill: parent
        visible: !!g.source
        property variant src: g.source
        property size size: Qt.size(width, height)
        property point origin: Qt.point(g.originX, g.originY)
        property size srcSize: Qt.size(Math.max(1, g.srcW), Math.max(1, g.srcH))
        property real radius: g.radius
        property real bezel: g.bezel
        property real refraction: g.refraction
        property real frost: g.frost
        property point light: Qt.point(g.lightX, g.lightY)
        property vector4d tint: Qt.vector4d(g.tint.r, g.tint.g, g.tint.b, g.tintAmt)
        property real reflection: g.reflection
        property real glow: g.glow
        property real clear: g.clear ? 1 : 0
        fragmentShader: Quickshell.shellPath("assets/shaders/vs_glass.frag.qsb")
    }
}
