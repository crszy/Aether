pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Windows as QW
import Caelestia
import qs.components
import qs.services

Singleton {
    property ShellRoot shellRoot

    function anySidebarOpen(): bool {
        return states.instances.some(s => s.sidebar);
    }

    function forScreen(screen: ShellScreen): ScreenState {
        for (const s of states.instances)
            if (s.modelData === screen)
                return s;
        return null;
    }

    // the screen under the mouse (the monitor you clicked on), not the one with the focused app
    function forCursor(): ScreenState {
        for (const o of states.instances)   // already open somewhere: that one, so the key closes it
            if (o.launcher)
                return o;
        const c = QW.Input.cursorPosition();
        if (c && c.screen)
            for (const s of states.instances)
                if (s.modelData.name === c.screen)
                    return s;
        return forActive();
    }

    // one-shot: open the launcher with text already in it (Super+W routed to Caelestia's wallpaper list).
    // Not persisted on ScreenState, or a stale query would reopen the launcher after a shell start.
    property string launcherQuery: ""
    property ShellScreen launcherQueryScreen
    // the launcher panel is open in LauncherPicker's own window (another shell's launcher is picked, or a distro look):
    // the launcher key's hand-off to that other launcher must leave it alone
    property bool launcherInPicker: false
    // Caelestia's dashboard was asked for by name (`aether caelestiaDash`, the Helper's "caelestia dashboard"):
    // it opens even when another shell's bar is in use (dashboard/Wrapper.qml); cleared when it closes
    property bool caeDashAsked: false // read by modules/dashboard/Wrapper.qml
    function openLauncherWith(query: string): void {
        const s = forCursor();
        if (!s)
            return;
        launcherQueryScreen = s.modelData;
        s.launcher = true;
        launcherQuery = query;
    }

    function forActive(): ScreenState {
        const mon = Hypr.focusedMonitor;
        for (const s of states.instances)
            if (Hypr.monitorFor(s.modelData) === mon)
                return s;
        return null;
    }

    function componentsFor(screen: ShellScreen): Components {
        for (const c of components.instances)
            if (c.modelData === screen)
                return c;
        return null;
    }

    function componentsForActive(): Components {
        const mon = Hypr.focusedMonitor;
        for (const c of components.instances)
            if (Hypr.monitorFor(c.modelData) === mon)
                return c;
        return null;
    }

    Variants {
        id: states

        model: Screens.screens

        ScreenState {}
    }

    Variants {
        id: components

        model: Screens.screens

        Components {}
    }

    component Components: QtObject {
        required property ShellScreen modelData

        property var background
        property var rootWindow
        property var interactionWrapper
        property var bar
        property var panels

        function find(name: string, rootItem: Item): var {
            return CUtils.findChild(rootItem ?? rootWindow?.contentItem, name);
        }

        function findAll(name: string, rootItem: Item): var {
            return CUtils.findChildren(rootItem ?? rootWindow?.contentItem, name);
        }

        function findMatching(pattern: string, rootItem: Item): var {
            return CUtils.findChildrenMatching(rootItem ?? rootWindow?.contentItem, pattern);
        }
    }

    component ComponentRef: QtObject {
        required property ShellScreen screen
        required property string slot
        required property var component

        readonly property QtObject target: ShellState.componentsFor(screen)

        onTargetChanged: {
            if (target)
                target[slot] = component;
        }
        Component.onDestruction: {
            if (target && target[slot] === component)
                target[slot] = null;
        }
    }
}
