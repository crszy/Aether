// Live preview of the settings window's opening and closing (Look > This panel). A small stage with a scaled-down
// copy of the window that loops the real timeline from atlas.js: the circle, the splash card, the spring out into
// the window, the rail/header/pages landing, then the fold back into a circle. It restarts when any of its
// settings change, so every slider and switch above it shows its effect at once.
import QtQuick
import "atlas.js" as A

Item {
    id: pv

    property var win: null           // the settings window, for "Play on this window"
    readonly property int vw: 900    // the window the preview pretends to be
    readonly property int vh: 560
    property real clock: 0
    readonly property bool splash: Prefs.splashMode !== "off"
    readonly property var o: ({ splash: splash, splashLen: Prefs.splashLen, bounce: Prefs.bounce, W: vw, H: vh, R: Prefs.winRadius })
    readonly property real tOpen: A.openLen(o)
    readonly property real tHold: tOpen + 1.4
    readonly property real tClose: tHold + (Prefs.closeAnim ? 0.8 : 0)
    readonly property real loopLen: tClose + 0.6
    readonly property var g: clock < tOpen ? A.openGeom(clock, o)
        : clock < tHold ? A.openGeom(tOpen + 1, o)
        : clock < tClose ? A.closeGeom(clock - tHold, o)
        : ({ w: 0, h: 0, r: 300, cardA: 0, splashOp: 0, splashScale: 1, bodyOp: 0, bodyScale: 1, railOff: 0, headOff: 0, pageOff: 0 })

    width: parent ? parent.width : 600
    height: 330

    function restart(): void {
        clock = 0;
        card.replay();
    }
    // any change to what it shows starts it over
    readonly property var watched: [Prefs.splashMode, Prefs.splashLen, Prefs.bounce, Prefs.blob, Prefs.splashStatus,
        Prefs.closeAnim, Prefs.winRadius, Prefs.accent, Prefs.theme]
    onWatchedChanged: restart()

    FrameAnimation {
        running: pv.visible
        onTriggered: {
            pv.clock += frameTime * Prefs.motionSpeed;
            if (pv.clock > pv.loopLen)
                pv.restart();
        }
    }

    Rectangle {
        id: stage
        width: parent.width
        height: parent.height - 52
        radius: M3.rL
        color: M3.surfaceLowest
        border.width: 1
        border.color: M3.edge
        clip: true
        gradient: Gradient {
            GradientStop { position: 0; color: M3.mix(M3.surfaceLowest, M3.primary, 0.06) }
            GradientStop { position: 1; color: M3.surfaceLowest }
        }

        Item {
            id: screen
            width: pv.vw
            height: pv.vh
            anchors.centerIn: parent
            scale: Math.min((stage.width - 24) / pv.vw, (stage.height - 24) / pv.vh)

            // the card
            Rectangle {
                anchors.centerIn: parent
                width: Math.max(0, pv.g.w)
                height: Math.max(0, pv.g.h)
                radius: Math.min(pv.g.r, width / 2, height / 2)
                color: M3.surface
                border.width: 2
                border.color: M3.edge
                opacity: pv.g.cardA
            }
            SplashCard {
                id: card
                anchors.centerIn: parent
                visible: opacity > 0.001 && pv.splash
                opacity: pv.g.splashOp
                scale: pv.g.splashScale
                t: pv.g.splashT === undefined ? 0 : pv.g.splashT
                accent: M3.primary
            }

            // the window's body, made of stand-ins
            Item {
                anchors.fill: parent
                opacity: pv.g.bodyOp
                scale: pv.g.bodyScale

                Rectangle {   // rail
                    width: 96
                    height: parent.height
                    radius: Prefs.winRadius
                    color: M3.surfaceLow
                    transform: Translate { x: pv.g.railOff }
                    Rectangle {
                        anchors.right: parent.right
                        width: Prefs.winRadius
                        height: parent.height
                        color: parent.color
                    }
                    Rectangle {
                        x: 24; y: 18; width: 48; height: 48; radius: 16
                        color: M3.primaryContainer
                    }
                    Repeater {
                        model: 6
                        Rectangle {
                            required property int index
                            x: index === 1 ? 20 : 36
                            y: 92 + index * 56
                            width: index === 1 ? 56 : 24
                            height: 24
                            radius: 12
                            color: index === 1 ? M3.secondaryContainer : M3.surfaceHigh
                        }
                    }
                }
                Item {   // header
                    x: 124
                    width: parent.width - 124
                    height: 90
                    transform: Translate { y: pv.g.headOff }
                    Rectangle { y: 24; width: 90; height: 10; radius: 5; color: M3.primary }
                    Rectangle { y: 44; width: 240; height: 26; radius: 8; color: M3.ink; opacity: 0.85 }
                    Rectangle { x: parent.width - 300; y: 24; width: 220; height: 40; radius: 20; color: M3.surfaceHigh }
                    Rectangle { x: parent.width - 60; y: 24; width: 40; height: 40; radius: 20; color: M3.surfaceHigh }
                }
                Column {   // a page of rows
                    x: 124
                    y: 110
                    width: parent.width - 124 - 28
                    spacing: 12
                    transform: Translate { y: pv.g.pageOff }
                    Repeater {
                        model: 6
                        Rectangle {
                            required property int index
                            width: parent.width
                            height: 58
                            radius: 14 * M3.shapeK
                            color: M3.surfaceC
                            Rectangle { x: 20; y: 16; width: 150 + (index * 37) % 120; height: 10; radius: 5; color: M3.ink; opacity: 0.8 }
                            Rectangle { x: 20; y: 34; width: 220 + (index * 53) % 160; height: 8; radius: 4; color: M3.inkDim; opacity: 0.6 }
                            Rectangle {   // a switch or a slider
                                anchors.right: parent.right
                                anchors.rightMargin: 20
                                anchors.verticalCenter: parent.verticalCenter
                                width: index % 3 === 2 ? 160 : 52
                                height: index % 3 === 2 ? 8 : 30
                                radius: height / 2
                                color: index % 2 === 0 ? M3.primary : M3.surfaceHighest
                            }
                        }
                    }
                }
            }
        }

        T {
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: 12
            scaled: false
            font.pixelSize: 11
            color: M3.inkDim
            text: pv.clock < pv.tOpen ? (pv.splash && pv.clock < A.expandAt(pv.o) ? "splash" : "opening")
                : pv.clock < pv.tHold ? "open" : pv.clock < pv.tClose ? "closing" : ""
        }
    }

    Row {
        anchors.bottom: parent.bottom
        spacing: 10
        Btn {
            text: "Replay"
            sym: "replay"
            onClicked: pv.restart()
        }
        Btn {
            text: "Play on this window"
            sym: "play_arrow"
            primary: true
            visible: !!pv.win
            onClicked: pv.win.replay()
        }
    }
}
