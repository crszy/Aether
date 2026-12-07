// Aether radial menu - menu data (AGPL-3.0-or-later, part of the Aether shell).
// Reads the menu formats of Kando (https://github.com/kando-menu/kando, MIT, by Simon Schneegans and
// contributors) so a menus.json made in Kando works here as it is. Both of Kando's layouts are understood:
//   v1  items { type: submenu|command|uri|file|hotkey|macro|text|redirect|settings, data, name, icon, iconTheme, angle }
//   v2  root/button/submenu items with workflows { actions: [ { type: execute-command|open-uri|... } ] }
// Everything is turned into one shape:  { name, icon, iconTheme, angle, children: [...] | null, actions: [...] }
// with v2-style actions. Aether adds action types of its own:
//   aether-ipc  { target, function, args }   call Aether over IPC (the same as `aether <target> <function>`)
//   media       { command: play-pause|next|previous|volume-up|volume-down|mute }
//   type-text   { text }                     type the text into the focused window
//   aether-panel { panel: tasks|walls|media|power }   show one of the menu's own panels in the menu (Aether's task
//                manager, wallpaper picker, player, power) instead of opening an app. Task Manager (taskmgr.exe) and
//                the wallpaper picker (aether-ipc aether walls) open their panel this way too.
.pragma library

function v1Actions(item) {
    const d = item.data || {};
    switch (item.type) {
    case "command": return [{ type: "execute-command", command: String(d.command || "") }];
    case "uri": return [{ type: "open-uri", uri: String(d.uri || "") }];
    case "file": return [{ type: "open-file", path: String(d.path || "") }];
    case "hotkey": return [{ type: "simulate-hotkey", hotkey: String(d.hotkey || "") }];
    case "macro": return [{ type: "execute-macro", macro: Array.isArray(d.macro) ? d.macro : [] }];
    case "text": return [{ type: "type-text", text: String(d.text || "") }];
    case "redirect": return [{ type: "open-menu", menu: String(d.menu || "") }];
    case "settings": return [{ type: "open-settings" }];
    default: return [];
    }
}

function normalize(item, depth) {
    if (!item || typeof item !== "object" || depth > 12) return null;
    const out = {
        name: String(item.name || ""),
        icon: String(item.icon || ""),
        iconTheme: String(item.iconTheme || "material-symbols-rounded"),
        angle: typeof item.angle === "number" ? item.angle : null,
        children: null,
        actions: [],
        // a key that picks this item while the menu is open (Kando's quick-select key)
        key: String(item.quickSelectKey || (item.selectWorkflow && item.selectWorkflow.quickSelectKey) || "").toLowerCase()
    };
    const kids = Array.isArray(item.children) ? item.children : null;
    if (item.type === "submenu" || item.type === "root" || (kids && kids.length && !item.selectWorkflow)) {
        out.children = (kids || []).map(k => normalize(k, depth + 1)).filter(k => k);
        return out;
    }
    if (item.selectWorkflow && Array.isArray(item.selectWorkflow.actions))
        out.actions = item.selectWorkflow.actions.slice();
    else if (Array.isArray(item.actions))
        out.actions = item.actions.slice();
    else
        out.actions = v1Actions(item);
    return out;
}

// { version, menus: [ { root, shortcut, shortcutID, ... } ] } -> [ { id, name, root } ]
function parseMenus(text) {
    let json;
    try { json = JSON.parse(text); } catch (e) { return []; }
    const menus = Array.isArray(json) ? json : (json && Array.isArray(json.menus) ? json.menus : []);
    const out = [];
    for (let i = 0; i < menus.length; i++) {
        const m = menus[i];
        const root = normalize(m && m.root, 0);
        if (!root) continue;
        if (!root.children) root.children = [];
        out.push({ id: String(m.shortcutID || m.id || root.name || ("menu" + i)), name: root.name, root: root });
    }
    return out;
}

function findMenu(menus, name) {
    if (!name) return menus[0] || null;
    const n = String(name).toLowerCase();
    return menus.find(m => m.id.toLowerCase() === n || m.name.toLowerCase() === n) || null;
}

// Angles, Kando's way: 0 deg is up, clockwise. Items with a fixed angle keep it; the rest share the gaps between
// them evenly. In a submenu the direction back to the parent stays free.
function layout(children, backAngle) {
    const n = children.length;
    const out = new Array(n);
    if (!n) return out;
    const fixed = [];
    for (let i = 0; i < n; i++)
        if (children[i].angle !== null && children[i].angle !== undefined) fixed.push({ i: i, a: ((children[i].angle % 360) + 360) % 360 });
    if (!fixed.length) {
        if (backAngle === null || backAngle === undefined) {
            for (let i = 0; i < n; i++) out[i] = i * 360 / n;
        } else {
            const step = 360 / (n + 1);
            for (let i = 0; i < n; i++) out[i] = (backAngle + step * (i + 1)) % 360;
        }
        return out;
    }
    fixed.sort((x, y) => x.a - y.a);
    for (const f of fixed) out[f.i] = f.a;
    // walk the items in order; the free ones between two fixed ones are spread over that gap
    const order = [];
    for (let i = 0; i < n; i++) order.push(i);
    const firstFixed = fixed[0].i;
    const rotated = order.slice(firstFixed).concat(order.slice(0, firstFixed));
    let k = 0;
    while (k < rotated.length) {
        const start = rotated[k];
        let j = k + 1;
        const free = [];
        while (j < rotated.length && out[rotated[j]] === undefined) { free.push(rotated[j]); j++; }
        const a0 = out[start];
        let a1 = j < rotated.length ? out[rotated[j]] : out[rotated[0]] + 360;
        if (a1 <= a0) a1 += 360;
        for (let f = 0; f < free.length; f++) out[free[f]] = (a0 + (a1 - a0) * (f + 1) / (free.length + 1)) % 360;
        k = j;
    }
    return out;
}

// the menu used when there is no file yet - written to radial.json so it can be changed
function defaultMenus() {
    const ipc = (target, fn, args) => [{ type: "aether-ipc", target: target, function: fn, args: args || [] }];
    const btn = (name, icon, actions) => ({ type: "button", name: name, icon: icon, iconTheme: "material-symbols-rounded", selectWorkflow: { actions: actions } });
    const panel = name => [{ type: "aether-panel", panel: name }];
    return {
        version: "aether-1",
        menus: [{
            shortcutID: "aether",
            root: {
                type: "root", name: "Aether", icon: "blur_on", iconTheme: "material-symbols-rounded",
                children: [
                    btn("Terminal", "terminal", [{ type: "execute-command", command: "wt.exe" }]),
                    btn("Files", "folder", [{ type: "execute-command", command: "%LOCALAPPDATA%\\AetherShell\\aether-files\\aether-files.exe" }]),
                    btn("Browser", "public", [{ type: "open-uri", uri: "https://www.google.com" }]),
                    {
                        type: "submenu", name: "Media", icon: "music_note", iconTheme: "material-symbols-rounded",
                        children: [
                            btn("Now playing", "queue_music", panel("media")),
                            btn("Play / pause", "play_pause", [{ type: "media", command: "play-pause" }]),
                            btn("Next", "skip_next", [{ type: "media", command: "next" }]),
                            btn("Volume up", "volume_up", [{ type: "media", command: "volume-up" }]),
                            btn("Mute", "volume_off", [{ type: "media", command: "mute" }]),
                            btn("Volume down", "volume_down", [{ type: "media", command: "volume-down" }]),
                            btn("Previous", "skip_previous", [{ type: "media", command: "previous" }])
                        ]
                    },
                    btn("Screenshot", "screenshot_region", ipc("snip", "open")),
                    btn("Wallpapers", "wallpaper", panel("walls")),
                    {
                        type: "submenu", name: "Aether", icon: "auto_awesome", iconTheme: "material-symbols-rounded",
                        children: [
                            btn("Settings", "settings", ipc("aether", "open", ["home"])),
                            btn("Dashboard", "dashboard", ipc("aether", "dash", [""])),
                            btn("Task view", "view_cozy", [{ type: "simulate-hotkey", hotkey: "MetaLeft+Tab" }]),
                            btn("Lock", "lock", ipc("lock", "lock")),
                            btn("Power", "power_settings_new", panel("power"))
                        ]
                    },
                    btn("Task Manager", "monitoring", panel("tasks"))
                ]
            }
        }]
    };
}

// Kando hotkey names (KeyboardEvent.code, e.g. "ControlLeft+KeyC", "MediaPlayPause") -> evdev key codes
const KEYS = {
    Escape: 1, Digit1: 2, Digit2: 3, Digit3: 4, Digit4: 5, Digit5: 6, Digit6: 7, Digit7: 8, Digit8: 9, Digit9: 10, Digit0: 11,
    Minus: 12, Equal: 13, Backspace: 14, Tab: 15, KeyQ: 16, KeyW: 17, KeyE: 18, KeyR: 19, KeyT: 20, KeyY: 21, KeyU: 22,
    KeyI: 23, KeyO: 24, KeyP: 25, BracketLeft: 26, BracketRight: 27, Enter: 28, ControlLeft: 29, KeyA: 30, KeyS: 31,
    KeyD: 32, KeyF: 33, KeyG: 34, KeyH: 35, KeyJ: 36, KeyK: 37, KeyL: 38, Semicolon: 39, Quote: 40, Backquote: 41,
    ShiftLeft: 42, Backslash: 43, KeyZ: 44, KeyX: 45, KeyC: 46, KeyV: 47, KeyB: 48, KeyN: 49, KeyM: 50, Comma: 51,
    Period: 52, Slash: 53, ShiftRight: 54, NumpadMultiply: 55, AltLeft: 56, Space: 57, CapsLock: 58, F1: 59, F2: 60,
    F3: 61, F4: 62, F5: 63, F6: 64, F7: 65, F8: 66, F9: 67, F10: 68, F11: 87, F12: 88, ControlRight: 97, AltRight: 100,
    Home: 102, ArrowUp: 103, PageUp: 104, ArrowLeft: 105, ArrowRight: 106, End: 107, ArrowDown: 108, PageDown: 109,
    Insert: 110, Delete: 111, AudioVolumeMute: 113, AudioVolumeDown: 114, AudioVolumeUp: 115, MetaLeft: 125,
    MetaRight: 126, ContextMenu: 127, MediaTrackNext: 163, MediaPlayPause: 164, MediaTrackPrevious: 165, MediaStop: 166,
    // short names Kando also accepts
    Control: 29, Ctrl: 29, Shift: 42, Alt: 56, Meta: 125, Super: 125, Win: 125
};

function keyCode(name) {
    const k = String(name || "").trim();
    if (KEYS[k] !== undefined) return KEYS[k];
    if (/^[a-zA-Z]$/.test(k)) return KEYS["Key" + k.toUpperCase()];
    if (/^[0-9]$/.test(k)) return KEYS["Digit" + k];
    return -1;
}
