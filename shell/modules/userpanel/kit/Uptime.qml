// Kit: how long something has been up, as text.
//   import qs.modules.userpanel.kit
//   Uptime {}                      // Aether: since Aether started (a reload counts as a start)
//   Uptime { of: "pc" }            // Windows: since the PC booted
//   Uptime { format: "Aether up %1" }
// `seconds` holds the number if you want to draw it your own way.
import QtQuick
import qs.components
import qs.services
import Quickshell.Windows as Win

StyledText {
    id: root

    property string of: "aether"        // "aether" | "pc"
    property string format: "%1"
    property bool short: true            // "2h 5m" instead of "2 hours, 5 minutes"
    property int seconds: 0

    function pretty(s: int): string {
        const d = Math.floor(s / 86400), h = Math.floor(s % 86400 / 3600), m = Math.floor(s % 3600 / 60), sec = s % 60;
        const parts = short ? [[d, "d"], [h, "h"], [m, "m"], [sec, "s"]].filter(p => p[0] > 0).map(p => p[0] + p[1])
                            : [[d, "day"], [h, "hour"], [m, "minute"]].filter(p => p[0] > 0).map(p => `${p[0]} ${p[1]}${p[0] === 1 ? "" : "s"}`);
        return (short ? parts.slice(0, 2).join(" ") : parts.join(", ")) || (short ? `${sec}s` : "under a minute");
    }
    function update(): void {
        seconds = of === "pc" ? Math.floor(Win.SystemMonitor.uptimeSeconds ?? 0) : Math.floor((Date.now() - UserExt.startedAt) / 1000);
    }

    text: format.arg(pretty(seconds))
    color: Colours.palette.m3onSurface

    Timer {
        running: root.visible
        repeat: true
        triggeredOnStart: true
        interval: root.short && root.seconds < 3600 ? 1000 : 30000
        onTriggered: root.update()
    }
}
