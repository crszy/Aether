// Kit: a small terminal box for your own panels and tabs. Type a command, Enter runs it, the output shows below.
//   import qs.modules.userpanel.kit
//   Console { width: 600; height: 300; shell: "pwsh"; startIn: "~/Projects"; welcome: "my box" }
// Each line runs as its own command (PowerShell, pwsh or cmd) in the folder you are in; `cd` moves that folder,
// `cls` / `clear` empties it, Up / Down go through what you typed. It is NOT a full terminal: programs that
// take over the screen or wait for keys (vim, ssh password prompts, htop) don't work in it - open Windows
// Terminal for those (run: ["wt.exe"]).
import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.services

Rectangle {
    id: root

    property string shell: "powershell"     // "powershell" | "pwsh" | "cmd"
    property string startIn: "~"
    property string welcome: ""
    property string prompt: "›"
    property color textColor: Colours.palette.m3onSurface
    property color promptColor: Colours.palette.m3primary
    property string fontFamily: "Consolas"
    property real fontSize: 10
    property int maxLines: 2000
    property string cwd: ""
    readonly property bool busy: proc.running

    function home(): string {
        return String(Quickshell.env("USERPROFILE") || "C:/").replace(/\\/g, "/");
    }
    function expand(p: string): string {
        const s = String(p || "").trim().replace(/\\/g, "/");
        return s === "~" ? home() : s.startsWith("~/") ? home() + s.slice(1) : s;
    }
    function say(text: string, kind: string): void {
        const a = out.lines.concat(String(text).split(/\r?\n/).map(l => ({ t: l, k: kind || "out" })));
        out.lines = a.length > maxLines ? a.slice(a.length - maxLines) : a;
        Qt.callLater(() => view.positionViewAtEnd());
    }
    function clear(): void {
        out.lines = [];
    }
    // runs one line as if typed
    function run(line: string): void {
        const l = String(line || "").trim();
        if (!l || proc.running)
            return;
        say(`${prompt} ${l}`, "cmd");
        history.push(l);
        histAt = history.length;
        let m;
        if (/^(cls|clear)$/i.test(l))
            return clear();
        if ((m = l.match(/^cd\s*(.*)$/i)) && !/[;&|]/.test(l)) {
            const want = expand(m[1].replace(/^["']|["']$/g, "") || "~");
            cdProc.want = /^[a-z]:\//i.test(want) || want.startsWith("//") ? want : `${cwd}/${want}`;
            cdProc.running = true;
            return;
        }
        proc.command = shell === "cmd" ? ["cmd.exe", "/d", "/c", l]
                     : [shell === "pwsh" ? "pwsh.exe" : "powershell.exe", "-NoProfile", "-NoLogo", "-Command", l];
        proc.workingDirectory = cwd;
        proc.running = true;
    }

    property var history: []
    property int histAt: 0

    implicitWidth: 560
    implicitHeight: 300
    radius: 12
    color: Qt.alpha(Colours.palette.m3surfaceContainerLowest, 0.92)
    border.color: Qt.alpha(Colours.palette.m3outline, 0.4)
    clip: true

    Component.onCompleted: {
        cwd = expand(startIn) || home();
        if (welcome)
            say(welcome, "info");
    }

    QtObject {
        id: out

        property var lines: []
    }

    Process {
        id: proc

        stdout: SplitParser { onRead: l => root.say(l, "out") }
        stderr: SplitParser { onRead: l => root.say(l, "err") }
        onExited: code => { if (code !== 0) root.say(`(exit ${code})`, "info"); }
    }

    // `cd`: ask the shell where that really is (.., relative paths, a folder that isn't there)
    Process {
        id: cdProc

        property string want: ""
        command: ["powershell.exe", "-NoProfile", "-Command", "(Resolve-Path -LiteralPath $args[0] -ErrorAction Stop).ProviderPath", want]
        stdout: SplitParser { onRead: l => { if (l.trim()) root.cwd = l.trim().replace(/\\/g, "/"); } }
        stderr: SplitParser { onRead: l => root.say(`no folder: ${cdProc.want}`, "err") }
    }

    ListView {
        id: view

        anchors.fill: parent
        anchors.margins: 10
        anchors.bottomMargin: inputRow.height + 14
        clip: true
        model: out.lines
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar {}
        delegate: Text {
            required property var modelData
            width: view.width
            text: modelData.t
            wrapMode: Text.WrapAnywhere
            textFormat: Text.PlainText
            font.family: root.fontFamily
            font.pointSize: root.fontSize
            color: modelData.k === "err" ? Colours.palette.m3error : modelData.k === "cmd" ? root.promptColor
                 : modelData.k === "info" ? Colours.palette.m3outline : root.textColor
        }
    }

    Item {
        id: inputRow

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: 10
        height: field.implicitHeight

        Text {
            id: where

            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: `${root.cwd.replace(/^.*\//, "") || root.cwd} ${root.busy ? "…" : root.prompt}`
            font.family: root.fontFamily
            font.pointSize: root.fontSize
            color: root.promptColor
        }

        TextInput {
            id: field

            anchors.left: where.right
            anchors.leftMargin: 6
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            font.family: root.fontFamily
            font.pointSize: root.fontSize
            color: root.textColor
            selectByMouse: true
            focus: true
            clip: true
            onAccepted: {
                root.run(text);
                text = "";
            }
            Keys.onUpPressed: if (root.histAt > 0) text = root.history[--root.histAt]
            Keys.onDownPressed: {
                if (root.histAt < root.history.length - 1)
                    text = root.history[++root.histAt];
                else {
                    root.histAt = root.history.length;
                    text = "";
                }
            }
        }
    }

    MouseArea {
        anchors.fill: parent
        z: -1
        onClicked: field.forceActiveFocus()
    }
}
