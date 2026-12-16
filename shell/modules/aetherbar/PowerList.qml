// Aether shell (AGPL-3.0-or-later). Lock, sleep, sign out, restart and shut down, for the bar's power panel. The
// last three ask for a second click.
pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import Caelestia.Services
import Caelestia.State
import qs.services
import qs.utils

Column {
    id: list
    signal done()
    property int armed: -1
    width: 180
    spacing: 2
    readonly property var acts: [
        { icon: "lock", label: "Lock", run: () => WinSettings.ipc("lock", "lock", []) },
        { icon: "bedtime", label: "Sleep", run: () => SessionManager.suspend() },
        { icon: "logout", label: "Sign out", confirm: true, run: () => SessionManager.logout() },
        { icon: "restart_alt", label: "Restart", confirm: true, run: () => SessionManager.reboot() },
        { icon: "power_settings_new", label: "Shut down", confirm: true, run: () => SessionManager.poweroff() }
    ]
    Repeater {
        model: list.acts
        Rectangle {
            id: row
            required property var modelData
            required property int index
            readonly property bool on: list.armed === index
            width: list.width
            height: 38
            radius: 12
            color: on ? AetherStyle.errorContainer : ma.containsMouse ? Qt.alpha(AetherStyle.textMain, 0.1) : "transparent"
            Behavior on color { ColorAnimation { duration: 150 } }
            ASym {
                x: 12
                anchors.verticalCenter: parent.verticalCenter
                text: row.on ? "check" : row.modelData.icon
                color: row.index === 4 ? AetherStyle.errorAccent : AetherStyle.textMain
            }
            ATxt {
                x: 44
                anchors.verticalCenter: parent.verticalCenter
                text: row.on ? "Click again" : row.modelData.label
            }
            MouseArea {
                id: ma
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onExited: if (row.on) list.armed = -1
                onClicked: {
                    if (row.modelData.confirm && !row.on) {
                        list.armed = row.index;
                        return;
                    }
                    list.armed = -1;
                    list.done();
                    row.modelData.run();
                }
            }
        }
    }
}
