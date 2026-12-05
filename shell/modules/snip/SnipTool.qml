pragma ComponentBehavior: Bound

// Snip for Windows (Super+Shift+S, the CustomShortcut "snip"; IPC: qs ipc call snip open ; close).
//   1. the screen is grabbed BEFORE the overlay exists, so the overlay can never photograph itself (that was the
//      overlapping / looping picture), and a second press while a snip is running is ignored,
//   2. the overlay shows that frozen picture under a milky veil that fades in; drag a region, it clears to full colour,
//   3. on release the region flashes, the overlay fades out at once and the crop (save to Pictures\Aether Snips +
//      clipboard) runs behind it.
// Speed: modules/snip/snip-helper.cs is built once into %LOCALAPPDATA%\aether\snip-helper.exe with the csc that ships
// with Windows (~0.15 s a grab instead of ~0.75 s through PowerShell); snip.ps1 stays as the fallback.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.components.containers
import qs.components.misc   // CustomShortcut
import qs.services

Scope {
    id: scope

    property bool busy: false             // grabbing, open or closing: a new press is ignored
    property bool open: false
    property bool dragging: false
    property string frozen: ""
    property point origin: Qt.point(0, 0)
    property rect sel: Qt.rect(0, 0, 0, 0)
    property var target: null             // the screen being snipped
    property bool exeReady: false
    readonly property string helper: Quickshell.shellPath("modules/snip/snip.ps1")
    readonly property string helperSrc: Quickshell.shellPath("modules/snip/snip-helper.cs")
    readonly property string exe: (Quickshell.env("LOCALAPPDATA") || "") + "\\aether\\snip-helper.exe"
    readonly property string csc: "C:\\Windows\\Microsoft.NET\\Framework64\\v4.0.30319\\csc.exe"

    function ps(args: var): var {
        return ["powershell.exe", "-NoProfile", "-STA", "-ExecutionPolicy", "Bypass", "-File", helper].concat(args);
    }

    function start(): void {
        if (busy)
            return;
        const s = Screens.screens.find(x => Hypr.monitorFor(x) === Hypr.focusedMonitor) ?? Screens.screens[0];
        if (!s)
            return;
        busy = true;
        target = s;
        sel = Qt.rect(0, 0, 0, 0);
        dragging = false;
        frozen = "";
        const X = String(Math.round(s.x)), Y = String(Math.round(s.y)), W = String(Math.round(s.width)), H = String(Math.round(s.height));
        grabProc.command = exeReady ? [exe, "grab", X, Y, W, H] : ps(["-Mode", "grab", "-X", X, "-Y", Y, "-W", W, "-H", H]);
        grabProc.running = true;
    }

    // the overlay asks to go; it fades itself out first, then calls finish()
    function cancel(): void {
        if (loader.item)
            loader.item.leave(false);
        else
            finish();
    }

    function finish(): void {
        if (frozen.length > 0 && exeReady)
            dropProc.exec([exe, "drop", frozen]);
        open = false;
        dragging = false;
        frozen = "";
        loader.active = false;
        busy = false;
    }

    function crop(x: real, y: real, w: real, h: real): void {
        const X = String(Math.round(x)), Y = String(Math.round(y)), W = String(Math.round(w)), H = String(Math.round(h));
        cropProc.command = exeReady ? [exe, "crop", frozen, X, Y, W, H] : ps(["-Mode", "crop", "-Src", frozen, "-X", X, "-Y", Y, "-W", W, "-H", H]);
        cropProc.running = true;
        frozen = "";   // the crop owns (and deletes) it now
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
        onPressed: scope.open ? scope.cancel() : scope.start()
    }

    // build the fast helper once (or find it built)
    Process {
        running: true
        command: ["cmd.exe", "/c", `if not exist "${scope.exe}" (if not exist "%LOCALAPPDATA%\\aether" mkdir "%LOCALAPPDATA%\\aether" & "${scope.csc}" -nologo -target:winexe -optimize -r:System.Drawing.dll -r:System.Windows.Forms.dll "-out:${scope.exe}" "${scope.helperSrc.replace(/\//g, "\\")}" >nul) & if exist "${scope.exe}" echo ok`]
        stdout: StdioCollector {
            onStreamFinished: scope.exeReady = text.indexOf("ok") >= 0
        }
    }

    Process {
        id: dropProc
    }

    Process {
        id: grabProc

        running: false

        stdout: StdioCollector {
            onStreamFinished: {
                const file = text.trim();
                if (file.length === 0) {
                    Notifs.notifySend("Snip failed", "The screen grab returned nothing", []);
                    scope.busy = false;
                    return;
                }
                scope.frozen = file;
                scope.open = true;
                loader.active = true;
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

            // 0 -> 1 as the veil comes in, back to 0 as it goes
            property real shown: 0
            property real hintIn: 0
            property real flash: 0
            property bool leaving: false
            property bool doCrop: false
            property point mouse: Qt.point(-1, -1)
            readonly property color haze: Qt.rgba(0.90, 0.92, 0.98, 0.20)
            readonly property color dim: Qt.rgba(0.03, 0.04, 0.07, 0.34)

            screen: scope.target
            name: "snip"
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: leaving ? WlrKeyboardFocus.None : WlrKeyboardFocus.Exclusive

            implicitWidth: screen ? screen.width : 1920
            implicitHeight: screen ? screen.height : 1080

            anchors.top: true
            anchors.bottom: true
            anchors.left: true
            anchors.right: true

            function leave(withCrop: bool): void {
                if (leaving)
                    return;
                leaving = true;
                doCrop = withCrop;
                if (withCrop) {
                    // the frozen picture is in device pixels, the window in logical ones
                    const sx = shot.sourceSize.width > 0 ? shot.sourceSize.width / win.width : 1;
                    const sy = shot.sourceSize.height > 0 ? shot.sourceSize.height / win.height : 1;
                    scope.crop(scope.sel.x * sx, scope.sel.y * sy, scope.sel.width * sx, scope.sel.height * sy);
                    flashAnim.start();
                }
                outAnim.start();
            }

            property string pic: ""
            Component.onCompleted: {
                pic = scope.frozen;
                inAnim.start();
            }

            ParallelAnimation {
                id: inAnim
                NumberAnimation { target: win; property: "shown"; from: 0; to: 1; duration: 240; easing.type: Easing.OutCubic }
                SequentialAnimation {
                    PauseAnimation { duration: 60 }
                    NumberAnimation { target: win; property: "hintIn"; from: 0; to: 1; duration: 420; easing.type: Easing.OutBack; easing.overshoot: 1.6 }
                }
            }
            SequentialAnimation {
                id: flashAnim
                NumberAnimation { target: win; property: "flash"; from: 0; to: 0.55; duration: 70; easing.type: Easing.OutQuad }
                NumberAnimation { target: win; property: "flash"; to: 0; duration: 200; easing.type: Easing.InQuad }
            }
            SequentialAnimation {
                id: outAnim
                PauseAnimation { duration: win.doCrop ? 90 : 0 }
                ParallelAnimation {
                    NumberAnimation { target: win; property: "shown"; to: 0; duration: 190; easing.type: Easing.InCubic }
                    NumberAnimation { target: win; property: "hintIn"; to: 0; duration: 140; easing.type: Easing.InCubic }
                }
                ScriptAction { script: scope.finish() }
            }

            Item {
                anchors.fill: parent
                opacity: win.shown

                Image {   // the frozen desktop
                    id: shot

                    anchors.fill: parent
                    fillMode: Image.Stretch
                    asynchronous: false
                    cache: false
                    smooth: false
                    source: win.pic.length > 0 ? "file:///" + win.pic : ""
                }

                // the milky veil: four panels around the selection (with no selection they cover everything)
                Repeater {
                    model: [
                        { x: 0, y: 0, w: 1, h: 0 },   // above
                        { x: 0, y: 2, w: 1, h: 3 },   // below
                        { x: 0, y: 1, w: 0, h: 1 },   // left
                        { x: 1, y: 1, w: 2, h: 1 }    // right
                    ]
                    Rectangle {
                        required property var modelData
                        readonly property rect s: scope.sel
                        x: modelData.x === 0 ? 0 : s.x + s.width
                        y: modelData.y === 0 ? 0 : modelData.y === 1 ? s.y : s.y + s.height
                        width: modelData.w === 1 ? win.width : modelData.w === 0 ? s.x : win.width - (s.x + s.width)
                        height: modelData.h === 0 ? s.y : modelData.h === 1 ? s.height : win.height - (s.y + s.height)
                        color: win.dim
                        Rectangle {
                            anchors.fill: parent
                            color: win.haze
                        }
                    }
                }

                // soft crosshair before the drag starts
                Rectangle {
                    visible: !scope.dragging && win.mouse.x >= 0
                    x: win.mouse.x
                    width: 1
                    height: win.height
                    color: Qt.rgba(1, 1, 1, 0.35)
                }
                Rectangle {
                    visible: !scope.dragging && win.mouse.y >= 0
                    y: win.mouse.y
                    width: win.width
                    height: 1
                    color: Qt.rgba(1, 1, 1, 0.35)
                }

                Item {   // the selection: a white edge with a soft glow, corner dots, size pill
                    id: selBox
                    visible: scope.dragging || win.leaving
                    x: scope.sel.x
                    y: scope.sel.y
                    width: scope.sel.width
                    height: scope.sel.height

                    Rectangle {
                        anchors.fill: parent
                        color: Qt.rgba(1, 1, 1, win.flash)
                    }
                    Repeater {
                        model: [{ m: -7, a: 0.07 }, { m: -4, a: 0.14 }, { m: -2, a: 0.28 }]
                        Rectangle {
                            required property var modelData
                            anchors.fill: parent
                            anchors.margins: modelData.m
                            radius: -modelData.m + 2
                            color: "transparent"
                            border.width: 2
                            border.color: Qt.rgba(1, 1, 1, modelData.a)
                        }
                    }
                    Rectangle {
                        anchors.fill: parent
                        color: "transparent"
                        border.width: 1.5
                        border.color: Qt.rgba(1, 1, 1, 0.95)
                    }
                    Repeater {
                        model: 4
                        Rectangle {
                            required property int index
                            width: 9
                            height: 9
                            radius: 4.5
                            color: "white"
                            x: (index % 2 === 0 ? 0 : selBox.width) - 4.5
                            y: (index < 2 ? 0 : selBox.height) - 4.5
                        }
                    }
                    Rectangle {   // size pill, flips above when there is no room below
                        readonly property bool below: selBox.y + selBox.height + 44 < win.height
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: below ? parent.height + 12 : -height - 12
                        width: readout.width + 22
                        height: readout.height + 10
                        radius: height / 2
                        color: Qt.rgba(1, 1, 1, 0.16)
                        border.width: 1
                        border.color: Qt.rgba(1, 1, 1, 0.30)
                        visible: scope.sel.width > 2 && scope.sel.height > 2 && !win.leaving

                        Text {
                            id: readout
                            anchors.centerIn: parent
                            text: Math.round(scope.sel.width) + " × " + Math.round(scope.sel.height)
                            color: "white"
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                        }
                    }
                }

                Rectangle {   // hint pill, springs up from the bottom
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: win.height - 70 - height + (1 - win.hintIn) * 28
                    opacity: scope.dragging ? 0 : Math.min(1, win.hintIn)
                    Behavior on opacity { NumberAnimation { duration: 160 } }
                    width: hint.width + 36
                    height: hint.height + 18
                    radius: height / 2
                    color: Qt.rgba(1, 1, 1, 0.16)
                    border.width: 1
                    border.color: Qt.rgba(1, 1, 1, 0.30)

                    Text {
                        id: hint
                        anchors.centerIn: parent
                        text: "Drag to snip  ·  Esc to cancel"
                        color: "white"
                        font.pixelSize: 14
                        font.weight: Font.Medium
                    }
                }
            }

            MouseArea {
                anchors.fill: parent
                enabled: !win.leaving
                focus: true
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                cursorShape: Qt.CrossCursor

                onPositionChanged: mouse => {
                    win.mouse = Qt.point(mouse.x, mouse.y);
                    if (!scope.dragging)
                        return;
                    const x = Math.max(0, Math.min(scope.origin.x, mouse.x));
                    const y = Math.max(0, Math.min(scope.origin.y, mouse.y));
                    const x2 = Math.min(win.width, Math.max(scope.origin.x, mouse.x));
                    const y2 = Math.min(win.height, Math.max(scope.origin.y, mouse.y));
                    scope.sel = Qt.rect(x, y, x2 - x, y2 - y);
                }
                onPressed: mouse => {
                    if (mouse.button === Qt.RightButton) {
                        win.leave(false);
                        return;
                    }
                    scope.origin = Qt.point(mouse.x, mouse.y);
                    scope.sel = Qt.rect(mouse.x, mouse.y, 0, 0);
                    scope.dragging = true;
                }
                onReleased: mouse => {
                    if (mouse.button !== Qt.LeftButton || !scope.dragging)
                        return;
                    win.leave(scope.sel.width >= 4 && scope.sel.height >= 4);
                }

                Keys.onEscapePressed: win.leave(false)
            }
        }
    }
}
