pragma ComponentBehavior: Bound

// A safe look at one of your lock screens (~/.config/caelestia/user/lock/<Name>.qml): an ordinary window over the
// focused monitor - the PC is NOT locked, no password or PIN is checked, Esc or "Close preview" ends it.
// Typing fills the design's password dots (pam.buffer) so you can see them; Enter shows "Wrong password" once.
//   qs ipc call lockpreview open <Name>   (empty = the design in use, windows.json "mixLock": "user:<Name>")
//   qs ipc call lockpreview close
// The Helper's "lock preview" and Settings use this.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.components
import qs.components.containers
import qs.services

Scope {
    id: scope

    property string name: ""

    function show(n: string): string {
        const want = UserExt.validName(n) ? n : UserExt.userName(WinSettings.mixLock);
        if (!want)
            return "no lock design of yours: name one (lockpreview open <Name>) or pick one with lock user:<Name>";
        scope.name = "";
        scope.name = want;
        fakePam.buffer = "";
        fakePam.lockMessage = "";
        return "previewing " + want + " - nothing is locked; Esc closes it";
    }

    QtObject {
        id: fakePam

        property string buffer: ""
        property string lockMessage: ""
        property int state: 0
        readonly property QtObject passwd: QtObject {
            property bool active: false
        }
        readonly property QtObject fprint: QtObject {
            property bool active: false
            property bool available: false
        }
        readonly property QtObject howdy: QtObject {
            property bool active: false
            property bool available: false
        }
        signal flashMsg

        function handleKey(event: var): void {
            if (event.key === Qt.Key_Escape) {
                scope.name = "";
            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                buffer = "";
                lockMessage = "Preview - nothing was checked";
                flashMsg();
            } else if (event.key === Qt.Key_Backspace) {
                buffer = buffer.slice(0, -1);
            } else if (event.text && event.text.length === 1 && event.text >= " ") {
                buffer += "*";      // never keep what was typed, even in a preview
            }
        }
    }

    QtObject {
        id: fakeLock

        property bool locked: true
        property bool unlocking: false
        property bool secure: false
        function unlock(): void {
            scope.name = "";
        }
    }

    LazyLoader {
        active: scope.name !== ""

        StyledWindow {
            id: win

            screen: Screens.screens.find(s => Hypr.monitorFor(s) === Hypr.focusedMonitor) ?? Screens.screens[0]
            name: "aether-lock-preview"
            exclusionMode: ExclusionMode.Ignore
            color: "black"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

            anchors.top: true
            anchors.bottom: true
            anchors.left: true
            anchors.right: true

            Image {
                anchors.fill: parent
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                source: Wallpapers.current ? "file:///" + Wallpapers.current.split("\\").join("/") : ""
            }

            Item {
                anchors.fill: parent
                focus: true
                Keys.onPressed: event => {
                    fakePam.handleKey(event);
                    event.accepted = true;
                }
            }

            UserPiece {
                anchors.fill: parent
                fill: true
                kind: "lock"
                name: scope.name
                context: ({ pam: fakePam, lock: fakeLock, screen: win.screen, preview: true })
            }

            // always on top of the design: what this is, and the way out
            Rectangle {
                anchors.top: parent.top
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.topMargin: 16
                radius: height / 2
                color: Qt.alpha(AetherStyle.palette.m3surfaceContainerHigh, 0.92)
                implicitWidth: bannerRow.implicitWidth + 28
                implicitHeight: bannerRow.implicitHeight + 14

                Row {
                    id: bannerRow

                    anchors.centerIn: parent
                    spacing: 14

                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Preview of " + scope.name + " - the PC is not locked"
                        color: AetherStyle.palette.m3onSurface
                    }

                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        radius: height / 2
                        color: AetherStyle.palette.m3primary
                        implicitWidth: closeText.implicitWidth + 22
                        implicitHeight: closeText.implicitHeight + 10

                        StyledText {
                            id: closeText

                            anchors.centerIn: parent
                            text: "Close preview (Esc)"
                            color: AetherStyle.palette.m3onPrimary
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: scope.name = ""
                        }
                    }
                }
            }
        }
    }

    IpcHandler {
        function open(name: string): string {
            return scope.show(name);
        }

        function close(): void {
            scope.name = "";
        }

        target: "lockpreview"
    }
}
