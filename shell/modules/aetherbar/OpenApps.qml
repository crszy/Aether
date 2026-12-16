// Aether shell (AGPL-3.0-or-later). The windows open on the workspace one screen shows, and the apps they belong
// to. The "openapps" widget draws the apps; the bar's slide-out panel lists the windows. No screen = empty.
import QtQuick
import Quickshell
import qs.services

QtObject {
    id: root

    property var screen: null

    readonly property var mon: screen ? Hypr.monitorFor(screen) : null
    readonly property int wsId: !screen ? -1 : mon && mon.activeWorkspace ? mon.activeWorkspace.id : Hypr.activeWsId
    readonly property var wins: {
        if (!screen)
            return [];
        const ws = Hypr.workspaces.values.find(w => w.id === wsId);
        return ws ? ws.toplevels.values.filter(t => t && appOf(t) !== "" && ["qs", "qsw", "quickshell"].indexOf(appOf(t).toLowerCase()) < 0) : [];
    }
    readonly property var apps: wins.map(t => appOf(t)).filter((a, i, l) => l.indexOf(a) === i)

    function appOf(t) {
        return (t.lastIpcObject && t.lastIpcObject.class) || (t.wayland && t.wayland.appId) || "";
    }
    function winsOf(app) {
        return wins.filter(t => appOf(t) === app);
    }
    function icon(app) {
        const e = DesktopEntries.heuristicLookup(app);
        return Quickshell.iconPath(e && e.icon ? e.icon : app, true) || Quickshell.shellPath("assets/app-generic.svg");
    }
    function away(t) {
        return !!(t.wayland && t.wayland.minimized);
    }
    function show(t) {
        if (!t || !t.wayland)
            return;
        if (t.wayland.minimized)
            t.wayland.minimized = false;
        t.wayland.activate();
    }
    // a click on an app: its window, or the next one when it already has the focus
    function showApp(app) {
        const l = winsOf(app);
        if (l.length === 0)
            return;
        const at = l.findIndex(t => t === Hypr.activeToplevel);
        show(l[(at + 1) % l.length]);
    }
    function close(t) {
        if (t && t.wayland)
            t.wayland.close();
    }
}
