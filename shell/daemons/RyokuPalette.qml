import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Windows as WinFs
import qs.services
import qs.utils

// Ryoku's palette on Windows. On Linux Ryoku's daemon runs matugen and writes ~/.cache/ryoku/colors.json, the one
// file Ryoku's widgets (Hub, iNiR, lock) and the palette bridge read. Windows has no matugen, so the file was never
// written and Ryoku kept its built-in colours. Aether writes it here from its own scheme (state/caelestia/scheme.json),
// in the same shape as Ryoku's matugenColorsJSON: the base16 keys plus the camelCase Material 3 roles.
//
// The palette bridge (<package>/ryoku/bin/ryoku-palette-bridge.exe, http://127.0.0.1:47616) runs while
// WinSettings.paletteBridge is on: Zen, Spotify (Spicetify) and Vesktop follow the colours through it.
// Setting: Aether Settings > Windows settings > Personalisation.
Scope {
    id: root

    readonly property string cacheDir: (Quickshell.env("XDG_CACHE_HOME") || `${Paths.home}/.cache`).replace(/\\/g, "/") + "/ryoku"
    readonly property string colorsPath: cacheDir + "/colors.json"
    readonly property string exe: WinSettings.packageDir ? `${WinSettings.packageDir}/ryoku/bin/ryoku-palette-bridge.exe` : ""
    readonly property bool present: exe !== "" && WinFs.FsUtils.classify(exe) === "file"
    readonly property bool wanted: WinSettings.loaded && WinSettings.paletteBridge && present
    property string lastWritten: ""
    property int quickFails: 0

    // [scheme.json key, colors.json key]: Ryoku's matugenRoleKeys (go/shell/ipc/matugen.go), camelCase on both sides
    readonly property var roles: ["surface", "surfaceVariant", "surfaceContainerLowest", "surfaceContainerLow",
        "surfaceContainer", "surfaceContainerHigh", "surfaceContainerHighest", "inverseSurface", "inverseOnSurface",
        "surfaceTint", "primary", "primaryContainer", "secondary", "secondaryContainer", "tertiary",
        "tertiaryContainer", "error", "errorContainer", "outline", "outlineVariant", "onSurface", "onSurfaceVariant",
        "onPrimary", "onPrimaryContainer", "onSecondary", "onSecondaryContainer", "onTertiary",
        "onTertiaryContainer", "onError", "onErrorContainer", "shadow", "scrim"]

    function hex(v): string {
        const s = String(v || "").replace(/^#/, "");
        return /^[0-9a-fA-F]{6}$/.test(s) ? "#" + s.toLowerCase() : "";
    }

    function build(text: string): string {
        let c;
        try {
            c = JSON.parse(text).colours || {};
        } catch (e) {
            return "";
        }
        const pick = (k, fb) => hex(c[k]) || fb;
        const bg = pick("surface", pick("background", "#121212"));
        const fg = pick("onSurface", pick("onBackground", "#e6e6e6"));
        const primary = pick("primary", "#a8c7fa"), secondary = pick("secondary", "#7cacf8");
        const tertiary = pick("tertiary", "#ffb4a9"), errc = pick("error", "#ffb4ab"), outline = pick("outline", "#8e918f");
        // matugenBase16: the same slot for each role as Ryoku's Linux pipeline
        const out = {
            background: bg, foreground: fg, cursor: fg,
            color0: bg, color1: errc, color2: primary, color3: tertiary, color4: secondary, color5: primary,
            color6: tertiary, color7: fg, color8: outline, color9: errc, color10: primary, color11: tertiary,
            color12: secondary, color13: primary, color14: outline, color15: pick("onPrimaryContainer", fg)
        };
        for (const r of roles) {
            const v = hex(c[r]);
            if (v)
                out[r] = v;
        }
        return JSON.stringify(out, null, 2) + "\n";
    }

    function write(text: string): void {
        const body = build(text);
        if (!body || body === lastWritten || !Paths.home)
            return;
        WinFs.FsUtils.makePath(cacheDir);
        colors.setText(body);
        lastWritten = body;
    }

    FileView {
        path: `${Paths.state}/scheme.json`
        watchChanges: true
        onFileChanged: reload()
        onLoaded: root.write(text())
    }

    FileView { id: colors; path: root.colorsPath; printErrors: false }

    onWantedChanged: {
        root.quickFails = 0;
        if (wanted) {
            bridge.running = true;
        } else if (bridge.running) {
            // a console program with no window: terminate() (WM_CLOSE) does not reach it
            bridge.signal(9);
            bridge.running = false;
        }
    }
    Component.onCompleted: if (wanted) bridge.running = true

    Process {
        id: bridge
        command: [root.exe, "-palette", root.colorsPath]
        stderr: SplitParser { onRead: line => console.log("[palette-bridge]", line) }
        // a copy from the previous shell can still hold the port: try again, a few times
        onExited: if (root.wanted && root.quickFails < 5) { root.quickFails++; respawn.restart(); }
    }
    Timer { id: respawn; interval: 3000; onTriggered: if (root.wanted) bridge.running = true }
    Timer { interval: 60000; running: root.quickFails > 0; repeat: true; onTriggered: root.quickFails = 0 }
}
