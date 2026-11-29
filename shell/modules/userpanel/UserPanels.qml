pragma ComponentBehavior: Bound

// Shows the panel from ~/.config/caelestia/user/panels/<name>.qml (UserExt.panel) over the focused monitor.
// Esc or a click outside closes it. A file with a mistake shows the error instead (line, column, message).
// The panel is your own QML: it sizes itself (implicitWidth/Height) and is centred - or sits on an edge and
// slides in from it (`property string position: "bottom"`, `margin`, `fullWidth`/`fullHeight`; see below).
// Closing removes it at once (no slide-out).
// It may declare `property string panelName` and `signal close()` - both are wired up if present.
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.components
import qs.components.containers
import qs.services

Scope {
    id: scope

    LazyLoader {
        active: UserExt.panel !== ""

        StyledWindow {
            id: win

            screen: Screens.screens.find(s => Hypr.monitorFor(s) === Hypr.focusedMonitor) ?? Screens.screens[0]
            name: "aether-user-panel"
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

            anchors.top: true
            anchors.bottom: true
            anchors.left: true
            anchors.right: true

            // dim backdrop: a click outside the panel closes it
            Rectangle {
                anchors.fill: parent
                // a panel may set its own dim: `readonly property real backdrop: 0.1`
                color: Qt.alpha(AetherStyle.palette.m3scrim, piece.item && typeof piece.item.backdrop === "number" ? piece.item.backdrop : 0.35)
                opacity: 0
                Component.onCompleted: opacity = 1

                Behavior on opacity {
                    Anim {}
                }

                MouseArea {
                    anchors.fill: parent
                    onClicked: UserExt.closePanel()
                }
            }

            Item {
                anchors.fill: parent
                focus: true
                Keys.onEscapePressed: UserExt.closePanel()
            }

            UserPiece {
                id: piece

                // where the panel sits: the file may declare
                //   property string position: "bottom"   center | top | bottom | left | right | top-left | top-right | bottom-left | bottom-right
                //   property real margin: 0               gap to that edge
                //   property bool fullWidth: true         stretch across the screen (fullHeight for left/right)
                readonly property string pos: item && typeof item.position === "string" ? item.position.toLowerCase() : "center"
                readonly property real gap: item && typeof item.margin === "number" ? item.margin : 0
                readonly property bool wide: !!(item && item.fullWidth === true)
                readonly property bool tall: !!(item && item.fullHeight === true)
                readonly property string vEdge: pos.indexOf("top") >= 0 ? "top" : pos.indexOf("bottom") >= 0 ? "bottom" : ""
                readonly property string hEdge: pos.indexOf("left") >= 0 ? "left" : pos.indexOf("right") >= 0 ? "right" : ""
                // the edge it slides in from ("" = center: it springs open instead)
                readonly property string from: vEdge || hEdge
                property real shown: 0

                width: wide ? win.width - gap * 2 : implicitWidth
                height: tall ? win.height - gap * 2 : implicitHeight
                x: hEdge === "left" ? gap : hEdge === "right" ? win.width - width - gap : (win.width - width) / 2
                y: vEdge === "top" ? gap : vEdge === "bottom" ? win.height - height - gap : (win.height - height) / 2
                kind: "panels"
                name: UserExt.panel
                context: ({ panelName: UserExt.panel })

                transform: Translate {
                    x: piece.from === "left" ? -(piece.width + piece.gap) * (1 - piece.shown) : piece.from === "right" ? (piece.width + piece.gap) * (1 - piece.shown) : 0
                    y: piece.from === "top" ? -(piece.height + piece.gap) * (1 - piece.shown) : piece.from === "bottom" ? (piece.height + piece.gap) * (1 - piece.shown) : 0
                }

                onItemChanged: {
                    if (item && typeof item.close === "function" && item.close.connect)
                        item.close.connect(() => UserExt.closePanel());
                    // read the flags off the item itself: piece.wide/tall may not have caught up with the new item yet
                    if (item && item.fullWidth === true)
                        item.width = Qt.binding(() => piece.width);
                    if (item && item.fullHeight === true)
                        item.height = Qt.binding(() => piece.height);
                    // Aether motion: the panel springs open (center) or slides in from its edge - unless it
                    // animates itself (`ownMotion: true`)
                    piece.animOn = false;
                    if (item && item.ownMotion === true) {
                        piece.scale = 1;
                        piece.opacity = 1;
                        piece.shown = 1;
                        return;
                    }
                    piece.scale = piece.from ? 1 : 0.82;
                    piece.opacity = 0;
                    piece.shown = 0;
                    piece.animOn = true;
                    piece.scale = 1;
                    piece.opacity = 1;
                    piece.shown = 1;
                }

                property bool animOn: false

                Behavior on shown {
                    enabled: piece.animOn

                    SpringAnimation {
                        spring: AetherStyle.springExpressive.s
                        damping: AetherStyle.springExpressive.d
                        epsilon: 0.002
                    }
                }

                Behavior on scale {
                    enabled: piece.animOn

                    SpringAnimation {
                        spring: AetherStyle.springExpressive.s
                        damping: AetherStyle.springExpressive.d
                        epsilon: 0.002
                    }
                }

                Behavior on opacity {
                    enabled: piece.animOn

                    NumberAnimation {
                        duration: 160
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: AetherStyle.emphasizedDecel
                    }
                }

                // clicks on the panel never reach the backdrop
                MouseArea {
                    anchors.fill: parent
                    z: -1
                }
            }
        }
    }
}
