pragma ComponentBehavior: Bound

// Caelestia's own wallpaper picker, standalone: the launcher's panel (search bar + the ">wallpaper " gallery)
// in its own overlay window, for desktops that run no launcher of ours (a whole-distro look loads no Drawers,
// so there is nothing to open). Same Content component as the real launcher, so it looks and behaves the same;
// ">wallpaper " is filled in, Esc or a pick closes it.
//
// Where it comes out and how it looks is PickerLayout's business (shared with the preview in Settings):
// pickerEdge / pickerDepth / pickerSize / pickerShape / pickerSkin / pickerScrim in windows.json.
// IPC: qs ipc call launcherpick open ; scheme ; variant ; close
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Caelestia.Config
import qs.components
import qs.components.containers
import qs.services
import qs.modules.launcher

Scope {
    id: scope

    // query: what to type into the search ("" = the wallpaper gallery, ">scheme " = the colour schemes ...)
    function open(query): void {
        const q = typeof query === "string" && query.length > 0 ? query : GlobalConfig.launcher.actionPrefix + "wallpaper ";
        // Caelestia's own launcher is up (picked in Mix & match, no distro look): open that one, no second window
        if (WinSettings.mixLauncher === "caelestia" && !WinSettings.distroMode) {
            ShellState.openLauncherWith(q);
            return;
        }
        ShellState.launcherInPicker = true;
        loader.active = true;
        Qt.callLater(() => {
            const s = ShellState.forCursor();
            if (!s)
                return;
            s.launcher = true;
            ShellState.launcherQueryScreen = s.modelData;
            ShellState.launcherQuery = q;
        });
    }

    function close(): void {
        loader.active = false;
        ShellState.launcherInPicker = false;
    }

    IpcHandler {
        function open(): void {
            scope.open("");
        }

        // the colour schemes (">scheme "), for every launcher: the other shells' launchers have no ">scheme"
        function scheme(): void {
            scope.open(GlobalConfig.launcher.actionPrefix + "scheme ");
        }

        function variant(): void {
            scope.open(GlobalConfig.launcher.actionPrefix + "variant ");
        }

        function close(): void {
            scope.close();
        }

        target: "launcherpick"
    }

    LazyLoader {
        id: loader

        active: false

        StyledWindow {
            id: win

            readonly property ScreenState screenState: ShellState.forScreen(screen)
            // only what the launcher's list reads from the panels it usually sits in (no frame in this window)
            readonly property var panels: QtObject {
                property QtObject bar: QtObject {
                    property real implicitWidth: 0
                }
                property QtObject popouts: QtObject {
                    property bool hasCurrent: false
                    property real currentCenter: 0
                    property real nonAnimHeight: 0
                    property real nonAnimWidth: 0
                }
                property QtObject utilities: QtObject {
                    property real implicitWidth: 0
                }
            }

            screen: Screens.screens.find(s => Hypr.monitorFor(s) === Hypr.focusedMonitor) ?? Screens.screens[0]
            name: "launcher-walls"
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

            // this port sizes a PanelWindow from its content, not from anchors: without these it stays 100x100
            implicitWidth: screen ? screen.width : 1920
            implicitHeight: screen ? screen.height : 1080

            anchors.top: true
            anchors.bottom: true
            anchors.left: true
            anchors.right: true

            Connections {
                function onLauncherChanged(): void {
                    if (!win.screenState.launcher)
                        scope.close();
                }

                target: win.screenState
            }

            PickerLayout {
                anchors.fill: parent
                interactive: true

                onBackdropClicked: {
                    win.screenState.launcher = false;
                    scope.close();
                }

                Content {
                    screenState: win.screenState
                    panels: win.panels
                    maxHeight: win.height * 0.6   // not card.height: that would loop through content.implicitHeight
                }
            }
        }
    }
}
