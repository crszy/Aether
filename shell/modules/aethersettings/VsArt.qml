// One piece of VFX art from the local folder, placed still. Glow art (lightning, flare, fire, smoke, sparks, booms)
// is often painted on black: the vs_key shader turns that black see-through so only the light stays, the way a
// screen blend would. Rocks and meteors are cut-outs already and are drawn as they are.
import QtQuick
import Quickshell

Item {
    id: a

    property var fx: null
    property var e: null              // an index entry { f, w, h }
    property real gain: 1.6           // how hard black is cut away
    property bool mirror: false
    // m in the index: "a" has real transparency (drawn as it is), "k" is light on black (keyed), "x" is never picked.
    // Untagged entries fall back to: rocks and meteors as they are, the rest keyed.
    readonly property bool keyed: e ? (e.m ? e.m === "k" : !/^(rocks|meteor)\//.test(e.f)) : true
    readonly property bool ready: src.status === Image.Ready
    height: width * (e && e.w ? e.h / e.w : 1)
    visible: e !== null && ready && (fx ? fx.amt > 0 : false)

    Image {
        id: src
        anchors.fill: parent
        visible: !a.keyed
        source: a.fx && a.e ? a.fx.url(a.e) : ""
        asynchronous: true
        sourceSize.width: Math.min(900, Math.max(64, Math.round(a.width * 1.25)))
        mirror: a.mirror
        smooth: true
    }
    ShaderEffect {
        anchors.fill: parent
        visible: a.keyed
        property variant source: src
        property real gain: a.gain
        fragmentShader: Quickshell.shellPath("assets/shaders/vs_key.frag.qsb")
    }
}
