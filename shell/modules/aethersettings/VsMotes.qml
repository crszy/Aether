// Hand-made particles for the VS character (this Qt has no QtQuick.Particles): one clock drives them all, each mote
// works out where it is from the clock and its own seed, and starts a new life somewhere else every cycle.
// mood: embers / ki / reiatsu / bubbles (rise), feathers / petals (fall), hearts (float up and pulse),
// sparkle (twinkle in place). front: the nearer, bigger layer drawn over the character.
import QtQuick

Item {
    id: mo

    property real clock: 0
    property string mood: "sparkle"
    property color tint: "white"
    property int count: 12
    property bool front: false

    readonly property bool falls: mood === "feathers" || mood === "petals"
    readonly property bool streak: mood === "ki" || mood === "reiatsu"
    readonly property bool glyph: mood === "hearts" || mood === "sparkle"
    readonly property real speed: mood === "ki" ? 0.45 : mood === "reiatsu" ? 0.55 : mood === "embers" ? 0.8 : mood === "sparkle" ? 0.9 : 1.4
    function rnd(a) { const v = Math.sin(a * 12.9898) * 43758.5453; return v - Math.floor(v); }

    Repeater {
        model: mo.count
        Item {
            id: p
            required property int index
            readonly property real seed: mo.rnd(index + (mo.front ? 101 : 7))
            readonly property real life: (2.4 + 2.6 * mo.rnd(index * 3.7 + 1)) * mo.speed
            readonly property real tt: mo.clock / life + seed
            readonly property real ph: tt - Math.floor(tt)                // 0..1 through this life
            readonly property real cyc: Math.floor(tt)
            readonly property real r1: mo.rnd(index * 17.3 + cyc * 3.1)   // new every life
            readonly property real r2: mo.rnd(index * 5.9 + cyc * 7.7 + 2)
            readonly property real sz: (mo.front ? 1.5 : 1) * (0.6 + r2 * 0.9)
            readonly property real band: mo.streak ? 0.22 + r1 * 0.56 : 0.04 + r1 * 0.92
            x: mo.width * band + Math.sin(mo.clock * (1.2 + r2) + index) * (mo.falls ? 34 : mo.streak ? 4 : 14)
            y: mo.glyph && mo.mood === "sparkle" ? mo.height * (0.1 + r2 * 0.75)
                : mo.falls ? mo.height * (-0.08 + ph * 1.12)
                : mo.height * (1.02 - ph * (mo.streak ? 0.85 : 1.1))
            opacity: (mo.mood === "sparkle" ? Math.pow(Math.sin(Math.PI * ph), 3) : Math.sin(Math.PI * ph)) * (mo.front ? 0.85 : 0.55)

            Rectangle {   // embers, ki, reiatsu, bubbles, feathers, petals
                visible: !mo.glyph
                anchors.centerIn: parent
                width: (mo.streak ? 2.5 : mo.mood === "bubbles" ? 12 : mo.mood === "feathers" ? 6 : mo.mood === "petals" ? 9 : 4) * p.sz
                height: (mo.streak ? 26 + 40 * p.r2 : mo.mood === "bubbles" ? 12 : mo.mood === "feathers" ? 17 : mo.mood === "petals" ? 6 : 4) * p.sz
                radius: mo.mood === "embers" ? 1 : Math.min(width, height) / 2
                rotation: mo.mood === "feathers" ? Math.sin(mo.clock * 1.6 + p.index) * 50
                    : mo.mood === "petals" ? mo.clock * (90 + 120 * p.r2) + p.index * 40
                    : mo.mood === "embers" ? mo.clock * 140 + p.index * 30 : 0
                color: mo.mood === "bubbles" ? "transparent"
                    : mo.mood === "feathers" ? "#FFFFFF"
                    : mo.mood === "embers" ? (p.index % 3 ? mo.tint : "#FFE7A0")
                    : mo.mood === "reiatsu" && p.index % 3 === 0 ? "#05050A" : mo.tint
                border.width: mo.mood === "bubbles" ? 1.5 : 0
                border.color: Qt.lighter(mo.tint, 1.25)
                Rectangle {   // the highlight on a bubble
                    visible: mo.mood === "bubbles"
                    x: parent.width * 0.22; y: parent.height * 0.2
                    width: parent.width * 0.26; height: width; radius: width / 2
                    color: "#FFFFFF"
                    opacity: 0.8
                }
            }
            Text {   // hearts and sparkles
                visible: mo.glyph
                anchors.centerIn: parent
                text: mo.mood === "hearts" ? "♥" : "✦"
                font.family: "Segoe UI Symbol"
                font.pixelSize: (mo.mood === "hearts" ? 16 : 14) * p.sz
                color: p.index % 4 === 0 ? "#FFFFFF" : mo.tint
                scale: mo.mood === "hearts" ? 1 + 0.18 * Math.sin(mo.clock * 7 + p.index) : 0.6 + 0.6 * Math.sin(Math.PI * p.ph)
                rotation: mo.mood === "sparkle" ? p.ph * 90 : Math.sin(mo.clock * 2 + p.index) * 14
            }
        }
    }
}
