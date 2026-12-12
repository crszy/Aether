import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Windows as WinFs
import qs.services

// Key sounds (Ryoku's, for every look): runs <package>/ryoku/bin/ryoku-keysounds.exe while the switch is on and
// hands it the settings through %LOCALAPPDATA%/Aether/ryoku/keysounds.conf (the same key=value file Ryoku's niri
// engine reads). The engine re-reads that file within a second, so profile, volume and release changes need no
// restart. It ends with the shell (Process here, and it watches its parent), and only one copy ever runs.
// Settings: Aether Settings > Windows settings > Mouse & keyboard.
Scope {
    id: root

    readonly property string exe: WinSettings.packageDir ? `${WinSettings.packageDir}/ryoku/bin/ryoku-keysounds.exe` : ""
    readonly property bool present: exe !== "" && WinFs.FsUtils.classify(exe) === "file"
    readonly property bool wanted: WinSettings.loaded && WinSettings.keySounds && present
    readonly property string stateDir: (Quickshell.env("LOCALAPPDATA") || "").replace(/\\/g, "/") + "/Aether/ryoku"
    readonly property string body: `enabled=${WinSettings.keySounds}\nprofile=${(WinSettings.keySoundProfile || "cherry-mx-brown").replace(/[\r\n]/g, "")}\n`
        + `volume=${Math.max(0, Math.min(1, Number(WinSettings.keySoundVolume)))}\nrelease=${WinSettings.keySoundRelease}\n`
    property int quickFails: 0

    onBodyChanged: if (WinSettings.loaded) writeLater.restart()
    onWantedChanged: {
        if (wanted)
            write();
        root.quickFails = 0;
        engine.running = wanted;
    }
    Component.onCompleted: if (wanted) { write(); engine.running = true; }

    function write(): void {
        if (!Quickshell.env("LOCALAPPDATA"))
            return;
        WinFs.FsUtils.makePath(stateDir);
        conf.setText(body);
    }

    Timer { id: writeLater; interval: 300; onTriggered: root.write() }

    FileView { id: conf; path: root.stateDir + "/keysounds.conf" }

    Process {
        id: engine
        command: [root.exe]
        // a copy from the previous shell can still be closing (one copy runs at a time): try again, a few times
        onExited: if (root.wanted && root.quickFails < 5) { root.quickFails++; respawn.restart(); }
    }
    Timer { id: respawn; interval: 2000; onTriggered: if (root.wanted) engine.running = true }
    Timer { interval: 60000; running: root.quickFails > 0; repeat: true; onTriggered: root.quickFails = 0 }
}
