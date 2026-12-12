pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import Caelestia.Config
import qs.components.misc
import qs.services

Scope {
    id: root

    property alias lock: lock

    // Mix & match: the lock key/IPC locks with Noctalia's lock screen instead
    function lockNow(): void {
        // Windows' own lock style while the Win+L policy is set (it refuses LockWorkStation): lift it, then lock
        if (WinSettings.useWindowsLock && root.replaceWinL) {
            root.setWinLPolicy(false, "rundll32.exe user32.dll,LockWorkStation");
            policyTimer.restart();
            return;
        }
        if (WinSettings.mixLock === "caelestia" || !WinSettings.callPart("lock", WinSettings.mixLock))
            lock.locked = true;
    }

    // Settings > Lock "Lock when the shell starts": once per shell process (a crash restart counts), not on every
    // config reload, as soon as windows.json is read. Another shell's lock answers its IPC only once that shell
    // has loaded, so it gets longer.
    PersistentProperties {
        id: startState

        property bool checked: false

        reloadableId: "lockOnStart"
    }

    Timer {
        id: startLockTimer

        interval: WinSettings.mixLock === "caelestia" ? 1500 : 8000
        onTriggered: if (WinSettings.lockOnStart && !lock.locked) root.lockNow()
    }

    function checkLockOnStart(): void {
        if (startState.checked || !WinSettings.loaded)
            return;
        startState.checked = true;
        if (WinSettings.lockOnStart)
            startLockTimer.start();
    }

    Component.onCompleted: {
        checkLockOnStart();
        if (replaceWinL)   // windows.json was read before this: no change to react to
            policyTimer.restart();
    }

    Connections {
        target: WinSettings

        function onLoadedChanged(): void {
            root.checkLockOnStart();
        }
    }

    // Settings > Lock "Win+L opens this lock". A keyboard hook cannot stop Windows' own Win+L; Windows' per-user
    // DisableLockWorkstation policy does, and then Win+L reaches the shell (the "winl" shortcut below). The policy
    // also refuses LockWorkStation, which the lock's fallbacks need (its watchdog locks Windows when the shell dies
    // or Task Manager opens while locked), so it is only set while this lock is NOT showing: lifted the moment it
    // locks, set again a few seconds after it unlocks. Aether marks the value as its own (HKCU\Software\Aether
    // OwnsLockPolicy), so turning the option off never removes a policy the user set; the launcher lifts it when the
    // shell stops (CaelestiaShell.cpp releaseWinLPolicy), so Win+L is never left doing nothing.
    readonly property bool replaceWinL: WinSettings.loaded && WinSettings.lockReplaceWinL === true
    readonly property string policyKey: "HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Policies\\System"
    readonly property string markKey: "HKCU\\Software\\Aether"

    function setWinLPolicy(on: bool, then: string): void {
        const p = root.policyKey, m = root.markKey;
        const cmd = on
            ? `reg query ${p} /v DisableLockWorkstation >nul 2>&1 || (reg add ${p} /v DisableLockWorkstation /t REG_DWORD /d 1 /f >nul & reg add ${m} /v OwnsLockPolicy /t REG_DWORD /d 1 /f >nul)`
            : `reg query ${m} /v OwnsLockPolicy >nul 2>&1 && (reg delete ${p} /v DisableLockWorkstation /f >nul & reg delete ${m} /v OwnsLockPolicy /f >nul)`;
        policyProc.command = ["cmd.exe", "/c", then ? `${cmd} & ${then}` : cmd];
        policyProc.running = true;
    }

    // on: a few seconds late, so a Windows lock asked for just before is never refused; off: at once
    onReplaceWinLChanged: replaceWinL ? policyTimer.restart() : (policyTimer.stop(), setWinLPolicy(false, ""))

    Timer {
        id: policyTimer

        interval: 5000
        onTriggered: if (root.replaceWinL && !lock.locked) root.setWinLPolicy(true, "")
    }

    Process {
        id: policyProc

        onExited: (code, status) => console.info(`lock: Win+L policy ${root.replaceWinL ? "set" : "lifted"} (exit ${code})`)
    }

    Connections {
        target: lock

        function onLockedChanged(): void {
            if (!root.replaceWinL)
                return;
            if (lock.locked) {
                policyTimer.stop();
                root.setWinLPolicy(false, "");
            } else {
                policyTimer.restart();
            }
        }
    }

    WlSessionLock {
        id: lock

        useWindowsLock: WinSettings.useWindowsLock
        // locking also locks Windows: Ctrl+Alt+Del cannot get past. Not with Win+L opening this lock: only this one shows
        alsoLockWindows: WinSettings.lockWindowsToo && !root.replaceWinL
        // lock box on one monitor (the chosen one, else the focused one); the others show the live desktop
        liveOthers: WinSettings.lockLiveOthers
        mainScreen: WinSettings.lockScreen || (Quickshell.screens.find(s => Hyprland.monitorFor(s) === Hypr.focusedMonitor)?.name ?? "")
        // "Show your desktop behind the lock": the live desktop (blurred by Windows when the blur is above 0), so
        // what moves behind the lock stays visible. Set only where the engine has it (an older engine has no backdrop).
        Component.onCompleted: if (lock.backdrop !== undefined)
            lock.backdrop = Qt.binding(() => GlobalConfig.lock.useWallpaper ? "" : (WinSettings.lockBlur > 0 ? "blur" : "clear"))

        LockSurface {
            lock: lock
            pam: pam
        }
    }

    Pam {
        id: pam

        lock: lock
    }

    Loader {
        asynchronous: true
        active: true
        onLoaded: active = false

        // Force a load of a screencopy so the one in the lock works
        // My guess is the ICC backend loads async on first request, which if the lock is
        // the first request it fails to capture (because it's async and the compositor
        // refuses capture when locked)
        sourceComponent: ScreencopyView {
            captureSource: Quickshell.screens[0]
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "lock"
        description: "Lock the current session"
        onPressed: root.lockNow()
    }

    // Win+L (defaults/windows/keybinds.json). With the option off Windows locks by itself and the hook cannot stop
    // it; locking Windows again here is harmless and covers a hook that did swallow the key.
    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "winl"
        description: "Win+L: this lock when it replaces Windows' lock"
        onPressed: {
            if (root.replaceWinL)
                root.lockNow();
            else
                Quickshell.execDetached(["rundll32.exe", "user32.dll,LockWorkStation"]);
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "unlock"
        description: "Unlock the current session"
        onPressed: lock.unlock()
    }

    IpcHandler {
        function lock(): void {
            root.lockNow();
        }

        function unlock(): void {
            lock.unlock();
        }

        function isLocked(): bool {
            return lock.locked;
        }

        target: "lock"
    }
}
