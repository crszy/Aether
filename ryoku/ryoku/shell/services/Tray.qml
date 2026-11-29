pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Services.SystemTray

// Windows (Aether): Ryoku's tray from the Windows notification area (Quickshell's SystemTray on Windows) instead of
// the daemon's StatusNotifier host (D-Bus). Same view as upstream services/Tray.qml: `items` frames shaped like
// tray.go's ({service, id, title, status, iconPath, tooltip, itemIsMenu, menu}) and the same click intents. Reading
// an app's menu right clicks it, so a menu is only read when a bar asks (withMenu); it is then published as the
// {children: [...]} tree Ryoku draws, and menuEvent triggers an entry. iconPath carries the icon URL as is
// (ryoku-port.js keeps non-file URLs intact).
Singleton {
    id: root

    readonly property var sources: SystemTray.items.values.filter(i => i.status !== Status.Passive)
    property int menuRev: 0
    property var openers: ({})
    property var menus: ({}) // service -> the tree of the menu last read
    property var menuEntries: ({}) // service -> that menu's entries; a node's id is its place here, from 1
    property var pending: null // { service, shown }: who waits for a menu being read
    readonly property var items: {
        root.menuRev;
        return root.sources.map(it => root.frame(it));
    }

    function key(it) {
        return `${it.id}|${it.title}`;
    }

    function statusName(s) {
        return s === Status.NeedsAttention ? "NeedsAttention" : s === Status.Passive ? "Passive" : "Active";
    }

    function menuNodes(entries, found) {
        return entries.map(e => {
            const id = found.push(e);
            let children = [];
            if (e.hasChildren) {
                submenu.menu = e;
                const nested = Array.from(submenu.children.values);
                submenu.menu = null;
                children = root.menuNodes(nested, found);
            }
            const node = {
                id: id,
                label: e.text ?? "",
                type: e.isSeparator ? "separator" : "standard",
                enabled: e.enabled !== false,
                visible: true,
                children: children
            };
            if (e.buttonType !== QsMenuButtonType.None) {
                node.toggleType = e.buttonType === QsMenuButtonType.RadioButton ? "radio" : "checkmark";
                node.toggleState = e.checkState === Qt.Checked ? 1 : 0;
            }
            return node;
        });
    }

    function setMenu(service, tree) {
        const next = Object.assign({}, root.menus);
        next[service] = tree;
        root.menus = next;
        root.menuRev++;
    }

    // Reads the item's menu, then calls `shown` with the item's frame holding it. Nothing is called when the app
    // shows its own menu.
    function withMenu(service, shown) {
        const it = find(service);
        root.pending = null;
        if (!it)
            return;
        setMenu(service, undefined);
        if (it.openMenu())
            root.pending = { service: service, shown: shown };
    }

    function publish() {
        const wanted = root.pending;
        const opener = wanted ? root.openers[wanted.service] : null;
        const entries = opener ? Array.from(opener.children.values) : [];
        if (entries.length === 0)
            return;
        root.pending = null;
        const found = [];
        const tree = { id: 0, children: root.menuNodes(entries, found) };
        root.menuEntries[wanted.service] = found;
        setMenu(wanted.service, tree);
        const it = find(wanted.service);
        if (it)
            wanted.shown(root.frame(it));
    }

    function frame(it) {
        return {
            service: root.key(it),
            id: String(it.id ?? ""),
            title: it.title || it.tooltipTitle || "",
            status: root.statusName(it.status),
            category: "ApplicationStatus",
            iconPath: String(it.icon ?? ""),
            iconName: "",
            tooltip: { title: it.tooltipTitle ?? "", description: it.tooltipDescription ?? "", iconName: "" },
            itemIsMenu: it.onlyMenu === true,
            menu: root.menus[root.key(it)]
        };
    }

    function find(service) {
        return root.sources.find(it => root.key(it) === service) ?? null;
    }

    function activate(service, x, y) {
        const it = find(service);
        if (it)
            it.activate();
    }

    // Windows' own right click on the icon: the app shows its menu
    function contextMenu(service, x, y) {
        const it = find(service);
        if (it)
            it.display(null, 0, 0);
    }

    function secondaryActivate(service, x, y) {
        const it = find(service);
        if (it)
            it.secondaryActivate();
    }

    function scroll(service, delta, orientation) {
        const it = find(service);
        if (it)
            it.scroll(delta, orientation === "horizontal");
    }

    function aboutToShow(service) {
        root.menuRev++;
    }

    function menuEvent(service, id) {
        const entry = root.menuEntries[service]?.[Number(id) - 1];
        if (entry && !entry.isSeparator)
            entry.triggered();
    }

    function send(method, args) {
        const a = args ?? {};
        switch (method) {
        case "tray.activate":
            return activate(a.service, a.x, a.y);
        case "tray.secondaryActivate":
            return secondaryActivate(a.service, a.x, a.y);
        case "tray.contextMenu":
            return contextMenu(a.service, a.x, a.y);
        case "tray.scroll":
            return scroll(a.service, a.delta, a.orientation);
        case "tray.aboutToShow":
            return aboutToShow(a.service);
        case "tray.menuEvent":
            return menuEvent(a.service, a.item);
        }
    }

    QsMenuOpener {
        id: submenu
    }

    Instantiator {
        model: root.sources

        delegate: QsMenuOpener {
            id: opener

            required property var modelData

            menu: modelData.menu
            // the entries arrive one by one: publish once they are all in
            readonly property Connections watch: Connections {
                target: opener.children

                function onValuesChanged() {
                    if (root.pending)
                        Qt.callLater(root.publish);
                }
            }
        }

        onObjectAdded: (index, object) => {
            const next = Object.assign({}, root.openers);
            next[root.key(object.modelData)] = object;
            root.openers = next;
            root.menuRev++;
        }
        onObjectRemoved: (index, object) => {
            const next = Object.assign({}, root.openers);
            delete next[root.key(object.modelData)];
            root.openers = next;
        }
    }
}
