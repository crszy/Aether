import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Windows as Win

// Windows stand-in for the Wayland session lock.
//  - useWindowsLock true (or no surface given): hands off to Windows' own lock screen (LockWorkStation).
//  - otherwise: shows the config's lock surface on every screen as a top-most overlay that takes the
//    keyboard, until the config calls unlock() and then sets locked = false (after its unlock animation).
// This is the shell's own lock screen drawn over the desktop, not Windows' secure lock: Ctrl+Alt+Del still
// reaches Windows. Two things close that gap:
//  - watchdog (on by default): while locked, a small hidden PowerShell outside the shell watches it. If the shell
//    stops before unlocking (a crash, or ended from Task Manager after Ctrl+Alt+Del), it locks Windows, so the
//    desktop is never left open.
//  - alsoLockWindows: locking also locks Windows itself, so getting in takes the Windows sign-in first, then this lock.
// While locked, keybinds are off (only binds marked "locked": true run) and the Windows key, Alt+Tab, Alt+Esc,
// Ctrl+Esc and Alt+F4 are swallowed, so nothing opens over the lock or reaches the desktop behind it.
// The lock windows are see-through (not black), so the surface's fade in and out shows the desktop, never a black
// frame. backdrop picks what is behind the surface on the screens that show it:
//  - "" (default): nothing; the surface draws its own background (a wallpaper, or the snapshot below)
//  - "clear": the live desktop, sharp
//  - "blur": the live desktop under Windows' own blur (moving windows stay visible, blurred). Where Windows refuses
//    it, liveBackdrop(screen) is false and the surface should fall back to the snapshot.
// QS_LOCK_TEST_UNLOCK_MS=<n> (testing only) unlocks by itself after n ms.
Scope {
	id: root

	property bool locked: false
	property bool useWindowsLock: false
	property bool watchdog: true
	property bool alsoLockWindows: false
	default property Component surface: null
	property string backdrop: ""
	property var _backdrops: ({})

	// true when the surface on this screen has the live desktop behind it (backdrop "clear", or "blur" applied)
	function liveBackdrop(screen): bool {
		return screen ? (root._backdrops[screen.name] ?? false) : false;
	}
	readonly property bool secure: locked && !useWindowsLock && surface !== null && root._shown > 0

	// Live mode: only the main screen shows the lock surface. The others stay covered by a lock window that
	// swallows every click and key but is see-through, so what is going on behind is visible. The surface checks
	// isLive(screen) to draw itself (dimming, no lock box). mainScreen is read when locking (a screen name;
	// empty or unknown = the first screen) and kept until unlock, so the lock box never jumps monitors.
	property bool liveOthers: false
	property string mainScreen: ""
	property string _main: ""
	readonly property bool live: liveOthers && Quickshell.screens.length > 1

	function isMain(screen): bool {
		if (!screen) return true;
		const name = Quickshell.screens.some(s => s.name === root._main) ? root._main : (Quickshell.screens[0]?.name ?? "");
		return screen.name === name;
	}

	function isLive(screen): bool {
		return root.live && !root.isMain(screen);
	}

	property int _shown: 0
	property bool _ready: false

	// A picture of each screen taken just before the lock appears (file URLs by screen name), for a lock
	// surface that wants the desktop behind it. Windows.Graphics.Capture is refused on some accounts (the
	// built-in Administrator), so this uses the classic capture; the files are deleted on unlock.
	property var snapshots: ({})

	function snapshotFor(screen): string {
		return screen ? (root.snapshots[screen.name] ?? "") : "";
	}

	signal unlock()

	// The watchdog ends when the unlock creates its "done" folder (a folder, since FsUtils can make one; nothing is
	// written to it). It holds the shell's process handle, so a reused process id cannot fool it.
	property int _serial: 0
	property string _doneMark: ""

	function _startWatchdog(temp: string): void {
		const quote = t => "'" + String(t).split("'").join("''") + "'";
		root._serial++;
		root._doneMark = `${temp}/qs-lock-done-${Quickshell.processId}-${root._serial}`;
		Win.FsUtils.removeFile(root._doneMark);
		const done = quote(root._doneMark);
		// also: Ctrl+Alt+Del -> Task Manager is drawn by Windows over this lock (it would reach the desktop, which
		// matters when Aether signs you in by itself): a Task Manager opened while locked locks Windows too
		const script = `$p = Get-Process -Id ${Quickshell.processId} -ErrorAction SilentlyContinue; if (-not $p) { exit }; `
			+ `$seen = @(Get-Process Taskmgr -ErrorAction SilentlyContinue | ForEach-Object Id); `
			+ `while ($true) { if (Test-Path -LiteralPath ${done}) { Remove-Item -LiteralPath ${done} -Recurse -Force; break }; `
			+ `if ($p.HasExited) { rundll32.exe user32.dll,LockWorkStation; break }; `
			+ `$tm = @(Get-Process Taskmgr -ErrorAction SilentlyContinue | ForEach-Object Id | Where-Object { $seen -notcontains $_ }); `
			+ `if ($tm.Count) { $seen += $tm; rundll32.exe user32.dll,LockWorkStation }; Start-Sleep -Milliseconds 400 }`;
		Quickshell.execDetached(["powershell.exe", "-NoProfile", "-NonInteractive", "-WindowStyle", "Hidden",
			"-ExecutionPolicy", "Bypass", "-Command", script]);
	}

	function _stopWatchdog(): void {
		if (root._doneMark.length > 0) Win.FsUtils.makePath(root._doneMark);
		root._doneMark = "";
	}

	// the lock going away while locked (a config reload) would leave the desktop open: Windows locks instead
	Component.onDestruction: {
		if (root.locked && root._doneMark.length > 0) Quickshell.execDetached(["rundll32.exe", "user32.dll,LockWorkStation"]);
		root._stopWatchdog();
	}

	onLockedChanged: {
		if (!locked) {
			Win.Hotkeys.setSessionLock(root, false);
			root._stopWatchdog();
			root._backdrops = {};
			root._shown = 0;
			root._ready = false;
			for (const name in root.snapshots) {
				const url = root.snapshots[name];
				if (url) Win.FsUtils.removeFile(decodeURIComponent(url.replace(/^file:\/\/\//, "")));
			}
			root.snapshots = {};
			return;
		}
		if (root.useWindowsLock || root.surface === null) {
			Quickshell.execDetached(["rundll32.exe", "user32.dll,LockWorkStation"]);
			Qt.callLater(() => { root.locked = false; });
			return;
		}
		root._main = root.mainScreen;
		Win.Hotkeys.setSessionLock(root, true);
		const temp = (Quickshell.env("TEMP") || Quickshell.env("TMP") || ".").split(String.fromCharCode(92)).join("/");
		const shots = {};
		let i = 0;
		for (const s of Quickshell.screens)
			if (!root.live || root.isMain(s))
				shots[s.name] = Win.WindowFrame.grabScreen(s.name, `${temp}/qs-lock-${i++}.png`);
		root.snapshots = shots;
		root._ready = true;
		if (root.watchdog) root._startWatchdog(temp);
		if (root.alsoLockWindows) Quickshell.execDetached(["rundll32.exe", "user32.dll,LockWorkStation"]);
		const test = parseInt(Quickshell.env("QS_LOCK_TEST_UNLOCK_MS") || "0");
		if (test > 0) testTimer.interval = test, testTimer.start();
	}

	// a lock surface whose unlock animation never ran must not leave the screen covered for ever
	onUnlock: safetyTimer.restart()

	Timer {
		id: safetyTimer
		interval: 3000
		onTriggered: if (root.locked) root.locked = false
	}

	Timer {
		id: testTimer
		onTriggered: if (root.locked) root.unlock()
	}

	Variants {
		model: root.locked && root._ready && !root.useWindowsLock && root.surface !== null ? Quickshell.screens : []

		PanelWindow {
			id: win

			required property var modelData

			readonly property bool liveHere: root.live && !root.isMain(modelData)

			screen: modelData
			// a faint tint, not black: every pixel still belongs to the lock window, so clicks never reach the apps
			// behind it, but the surface fading in and out shows the desktop instead of a black frame
			color: Qt.rgba(0, 0, 0, 0.02)
			anchors {
				top: true
				bottom: true
				left: true
				right: true
			}
			exclusionMode: ExclusionMode.Ignore
			WlrLayershell.layer: WlrLayer.Overlay
			WlrLayershell.namespace: "quickshell:sessionlock"
			// only the main screen takes the keyboard, so the PIN box keeps it
			WlrLayershell.keyboardFocus: liveHere ? WlrKeyboardFocus.None : WlrKeyboardFocus.Exclusive

			// The lock windows are left out of screen capture, so a lock surface that captures the screen
			// (a blurred desktop behind the lock) sees the desktop, not the lock itself. They also stay out of
			// screenshots and recordings. Marked before the surface (and its capture) is created.
			Component.onCompleted: Qt.callLater(() => {
				if (Quickshell.env("QS_LOCK_ALLOW_CAPTURE") !== "1")   // testing only: lets a screenshot see the lock
					Win.WindowFrame.excludeFromCapture(loader.Window.window, true);
				if (!win.liveHere && (root.backdrop === "clear"
						|| (root.backdrop === "blur" && Win.WindowFrame.setBackdrop(loader.Window.window, "blur", true)))) {
					const backdrops = Object.assign({}, root._backdrops);
					backdrops[win.modelData.name] = true;
					root._backdrops = backdrops;
				}
				loader.active = true;
			})

			Loader {
				id: loader

				anchors.fill: parent
				focus: !win.liveHere
				active: false
				sourceComponent: root.surface
				onLoaded: {
					item.screen = win.modelData;
					item.anchors.fill = loader;
					item.forceActiveFocus();
					root._shown++;
				}
			}

			Component.onDestruction: if (root._shown > 0) root._shown--
		}
	}
}
