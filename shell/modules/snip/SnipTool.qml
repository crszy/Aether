pragma ComponentBehavior: Bound

// Snip for Windows. Aether's areapicker finishes with wl-copy / notify-send, so on Windows it delivers nothing;
// this one uses modules/snip/snip.ps1 (GDI):
//   1. grab mode freezes the screen into a temp PNG,
//   2. the overlay shows that frozen picture full-screen (opaque, so it always composites) and you drag a region,
//   3. crop mode cuts the region out, saves it to Pictures\Aether Snips, puts it on the clipboard, deletes the temp.
// Freezing also means the desktop cannot move under the selection while you drag.
// Shortcut: the CustomShortcut "snip". IPC: qs ipc call snip open ; close
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.components.containers
import qs.components.misc   // CustomShortcut
import qs.services

Scope {
    id: scope

    property bool picking: false
    property bool dragging: false
    property bool freezing: false
    property string frozen: ""            // temp PNG the overlay shows
    property point origin: Qt.point(0, 0)
    property rect sel: Qt.rect(0, 0, 0, 0)
    readonly property string helper: Quickshell.shellPath("modules/snip/snip.ps1")

    function start(): void {
        sel = Qt.rect(0, 0, 0, 0);
        dragging = false;
        frozen = "";
        picking = true;
        freezing = true;
        loader.active = true;
        // the window's own id is not visible from here (ids inside a LazyLoader are private), so it does the grab
        Qt.callLater(() => {
            if (loader.item)
                loader.item.grab();
        });
    }

    function cancel(): void {
        picking = false;
        dragging = false;
        freezing = false;
        frozen = "";
        loader.active = false;
    }

    function crop(x: real, y: real, w: real, h: real): void {
        if (w < 4 || h < 4) {
            cancel();
            return;
        }
        picking = false;
        dragging = false;
        cropProc.command = ["powershell.exe", "-NoProfile", "-STA", "-ExecutionPolicy", "Bypass", "-File", helper,
            "-Mode", "crop", "-Src", scope.frozen,
            "-X", String(Math.round(x)), "-Y", String(Math.round(y)),
            "-W", String(Math.round(w)), "-H", String(Math.round(h))];
        cropProc.running = true;
        loader.active = false;
        frozen = "";
    }

    IpcHandler {
        function open(): void {
            scope.start();
        }

        function close(): void {
            scope.cancel();
        }

        target: "snip"
    }

    CustomShortcut {
        name: "snip"
        description: "Snip a region of the screen (saved to Pictures\\Aether Snips, copied)"
        onPressed: scope.start()
    }

    Process {
        id: grabProc

        running: false

        stdout: StdioCollector {
            onStreamFinished: {
                const file = text.trim();
                if (file.length === 0) {
                    Notifs.notifySend("Snip failed", "The screen grab returned nothing", []);
                    scope.cancel();
                    return;
                }
                scope.frozen = file;
                scope.freezing = false;
            }
        }
    }

    Process {
        id: cropProc

        running: false

        stdout: StdioCollector {
            onStreamFinished: {
                const file = text.trim();
                if (file.length > 0)
                    Notifs.notifySend("Snip saved", file, []);
                else
                    Notifs.notifySend("Snip failed", "The crop returned nothing", []);
            }
        }
    }

    LazyLoader {
        id: loader

        active: false

        StyledWindow {
            id: win

            screen: Screens.screens.find(s => Hypr.monitorFor(s) === Hypr.focusedMonitor) ?? Screens.screens[0]
            name: "snip"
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

            function grab(): void {
                grabProc.command = ["powershell.exe", "-NoProfile", "-STA", "-ExecutionPolicy", "Bypass", "-File", scope.helper,
                    "-Mode", "grab", "-X", String(Math.round(screen.x)), "-Y", String(Math.round(screen.y)),
                    "-W", String(Math.round(screen.width)), "-H", String(Math.round(screen.height))];
                grabProc.running = true;
            }

            Image {   // the frozen desktop: opaque, so the window composites
                id: shot

                anchors.fill: parent
                fillMode: Image.Stretch
                asynchronous: false
                cache: false
                source: scope.frozen.length > 0 ? "file:///" + scope.frozen : ""
            }

            // four dim panels around the selection, so the chosen part stays at full brightness
            Rectangle {
                visible: scope.dragging
                x: 0
                y: 0
                width: parent.width
                height: scope.sel.y
                color: Qt.rgba(0, 0, 0, 0.45)
            }
            Rectangle {
                visible: scope.dragging
                x: 0
                y: scope.sel.y + scope.sel.height
                width: parent.width
                height: parent.height - (scope.sel.y + scope.sel.height)
                color: Qt.rgba(0, 0, 0, 0.45)
            }
            Rectangle {
                visible: scope.dragging
                x: 0
                y: scope.sel.y
                width: scope.sel.x
                height: scope.sel.height
                color: Qt.rgba(0, 0, 0, 0.45)
            }
            Rectangle {
                visible: scope.dragging
                x: scope.sel.x + scope.sel.width
                y: scope.sel.y
                width: parent.width - (scope.sel.x + scope.sel.width)
                height: scope.sel.height
                color: Qt.rgba(0, 0, 0, 0.45)
            }

            Item {   // border + size readout on the selection itself
                visible: scope.dragging
                x: scope.sel.x
                y: scope.sel.y
                width: scope.sel.width
                height: scope.sel.height

                Rectangle {
                    anchors.fill: parent
                    color: "transparent"
                    border.width: 2
                    border.color: "#d0bcff"
                }

                Rectangle {   // size readout
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.top: parent.bottom
                    anchors.topMargin: 6
                    width: readout.width + 14
                    height: readout.height + 8
                    radius: 5
                    color: Qt.rgba(0, 0, 0, 0.72)

                    Text {
                        id: readout
                        anchors.centerIn: parent
                        text: Math.round(scope.sel.width) + " x " + Math.round(scope.sel.height)
                        color: "#f5f2ff"
                        font.pixelSize: 12
                    }
                }
            }

            Text {   // hint while freezing / before dragging
                visible: !scope.dragging
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 60
                text: scope.freezing ? "Freezing the screen..." : "Drag to snip  ·  Esc to cancel"
                color: "#f5f2ff"
                font.pixelSize: 15
                style: Text.Outline
                styleColor: Qt.rgba(0, 0, 0, 0.7)
            }

            MouseArea {
                anchors.fill: parent
                enabled: !scope.freezing
                focus: true
                cursorShape: Qt.CrossCursor

                onPressed: mouse => {
                    scope.origin = Qt.point(mouse.x, mouse.y);
                    scope.sel = Qt.rect(mouse.x, mouse.y, 0, 0);
                    scope.dragging = true;
                }
                onPositionChanged: mouse => {
                    if (!scope.dragging)
                        return;
                    const x = Math.min(scope.origin.x, mouse.x);
                    const y = Math.min(scope.origin.y, mouse.y);
                    scope.sel = Qt.rect(x, y, Math.abs(mouse.x - scope.origin.x), Math.abs(mouse.y - scope.origin.y));
                }
                onReleased: () => {
                    // the frozen picture is in device pixels, the window in logical ones
                    const sx = shot.sourceSize.width > 0 ? shot.sourceSize.width / win.width : 1;
                    const sy = shot.sourceSize.height > 0 ? shot.sourceSize.height / win.height : 1;
                    scope.crop(scope.sel.x * sx, scope.sel.y * sy, scope.sel.width * sx, scope.sel.height * sy);
                }

                Keys.onEscapePressed: scope.cancel()
            }
        }
    }
}
