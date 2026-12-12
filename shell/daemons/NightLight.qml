import QtQuick
import Quickshell
import Quickshell.Windows as Win
import qs.services

// Night light: the only thing that turns Win.NightLight on or off. One switch for the whole shell, shown in
// Aether Settings > Windows settings > Display and in the GNOME look's Settings > Displays (same keys).
Scope {
    id: root

    readonly property bool on: WinSettings.loaded && WinSettings.distroNightLight
    readonly property int temp: Math.max(1900, Math.min(6500, WinSettings.distroNightTemp || 4000))

    function apply(): void {
        if (on)
            Win.NightLight.enable(temp);
        else
            Win.NightLight.disable();
    }

    onOnChanged: apply()
    onTempChanged: if (on) apply()
    Component.onCompleted: if (on) apply()
}
