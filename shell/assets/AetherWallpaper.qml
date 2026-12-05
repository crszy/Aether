// Aether (Windows): your wallpaper under a Linux shell that has none of its own (on Linux hyprpaper / swww draws it).
// Written by the AetherStore next to the shell's shell.qml; it shows the picture Aether last set
// (~/.local/state/caelestia/wallpaper/path.txt) and follows it when you change wallpaper in Aether.
// Per-desktop and per-monitor wallpapers (aether-bar.json: deskWalls, monWalls, sharedWall) are drawn per screen:
// each monitor shows its active desktop's wallpaper, else its own, else the shared one.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

Scope {
    id: root

    readonly property string home: (Quickshell.env("USERPROFILE") || "").split(String.fromCharCode(92)).join("/")
    property string path: ""
    property var deskWalls: []
    property var monWalls: []
    property string sharedWall: ""

    function fix(p) {
        return String(p || "").replace(/^file:\/+/, "").split(String.fromCharCode(92)).join("/");
    }
    function monWall(name) {
        const k = name + "\t";
        for (let i = 0; i < monWalls.length; i++)
            if (String(monWalls[i]).startsWith(k))
                return String(monWalls[i]).slice(k.length);
        return "";
    }
    function wallFor(screen) {
        if (deskWalls.length === 0 && monWalls.length === 0)
            return path;
        const m = Hyprland.monitorFor(screen);
        const ws = m && m.activeWorkspace ? m.activeWorkspace.id : 0;
        const own = (ws > 0 ? deskWalls[ws - 1] : "") || (m ? monWall(m.name) : "") || sharedWall;
        return own ? fix(own) : path;
    }

    FileView {
        path: root.home + "/.local/state/caelestia/wallpaper/path.txt"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: root.path = root.fix(text().trim())
    }
    FileView {
        path: (Quickshell.env("XDG_CONFIG_HOME") || root.home + "/.config") + "/caelestia/aether-bar.json"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                const j = JSON.parse(text());
                root.deskWalls = j.deskWalls || [];
                root.monWalls = j.monWalls || [];
                root.sharedWall = j.sharedWall || "";
            } catch (e) {}
        }
    }

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: w
            required property var modelData
            readonly property string wall: root.wallFor(modelData)

            screen: modelData
            color: "black"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Background
            WlrLayershell.namespace: "aether-wallpaper"
            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }

            Image {
                anchors.fill: parent
                source: w.wall ? "file:///" + w.wall : ""
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                sourceSize.width: parent.width
                sourceSize.height: parent.height
            }
        }
    }
}
