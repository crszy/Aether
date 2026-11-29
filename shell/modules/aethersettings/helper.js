.pragma library
// The Aether helper's brain: no AI, just rules. plan(text, ctx) turns what you typed (after ">aether") into one plan
// the Helper page shows: a change you can preview and undo, an answer, an export, an import, or "I can't do this
// here" (the page then offers the claude.ai hand-off). ctx = { keys: windows.json as an object, shells, pieces,
// tabs, schema, wallDir, games, gmShell }.

var partWords = [
    { re: /\b(bar|top ?bar|panel bar|status ?bar)\b/, piece: "bar" },
    { re: /\b(launcher|app ?launcher|spotlight|app menu|start menu)\b/, piece: "launcher" },
    { re: /\b(notifications?|notifs?|toasts?)\b/, piece: "notifs" },
    { re: /\b(osd|volume (pop-?up|osd)|brightness (pop-?up|osd))\b/, piece: "osd" },
    { re: /\b(lock ?screen|lock)\b/, piece: "lock" },
    { re: /\b(wallpaper|background)\b/, piece: "wallpaper" },
    { re: /\b(dock|taskbar dock)\b/, piece: "dock" },
    { re: /\b(desktop widgets?|widgets?)\b/, piece: "widgets" },
    { re: /\b(title ?bars?)\b/, piece: "titlebars" }
];
var shellWords = [
    { re: /\b(aether)('s)?\b/, id: "aether" },
    { re: /\b(caelestia)('s)?\b/, id: "caelestia" },
    { re: /\b(noctalia)('s)?\b/, id: "noctalia" },
    { re: /\b(dms|dank ?material( ?shell)?|dank)('s)?\b/, id: "dms" },
    { re: /\b(zenith)('s)?\b/, id: "zenith" },
    { re: /\b(end-?4|illogical[- ]?impulse|ii)('s)?\b/, id: "end4" },
    { re: /\b(ryoku)('s)?\b/, id: "ryoku" },
    { re: /\b(debian|gnome)('s)?\b/, id: "debian" },
    { re: /\b(serp|serpantinum)('s)?\b/, id: "serp" },
    { re: /\b(dss|dark ?shadow( ?shell)?)('s)?\b/, id: "dss" },
    { re: /\b(off|none|nothing|hide|hidden|no)\b/, id: "off" }
];

function clean(text) {
    var t = String(text || "").trim();
    t = t.replace(/^>\s*aether\b[:,]?\s*/i, "").replace(/^(hey|hi|yo|ok|okay)\s+aether\b[:,]?\s*/i, "").replace(/^aether\b[:,]?\s*/i, "");
    t = t.replace(/^(please|pls|can you|could you|would you|i want( you)? to|i want|i'd like( to)?|help me( to)?)\s+/i, "");
    return t.trim();
}

function human(key) {
    var s = String(key).replace(/[_-]+/g, " ").replace(/([a-z0-9])([A-Z])/g, "$1 $2").toLowerCase();
    return s.charAt(0).toUpperCase() + s.slice(1);
}

function words(s) {
    var stop = { the: 1, a: 1, an: 1, to: 1, of: 1, in: 1, on: 1, my: 1, is: 1, it: 1, and: 1, or: 1, for: 1, how: 1, do: 1, i: 1, what: 1, where: 1,
                 can: 1, does: 1, this: 1, that: 1, with: 1, me: 1, make: 1, turn: 1, set: 1, change: 1, off: 1, from: 1, be: 1, use: 1, when: 1, why: 1 };
    return String(s).toLowerCase().replace(/[^a-z0-9\- ]+/g, " ").split(/\s+/).filter(function (w) { return w.length > 1 && !stop[w]; });
}

function score(query, hay) {
    var q = words(query), h = String(hay).toLowerCase(), n = 0;
    for (var i = 0; i < q.length; i++)
        if (h.indexOf(q[i]) >= 0)
            n += q[i].length > 3 ? 2 : 1;
    return n;
}

function shellName(ctx, id) {
    if (id === "off")
        return "Off";
    if (String(id).indexOf("user:") === 0)
        return String(id).slice(5) + " (yours)";
    for (var i = 0; i < ctx.shells.length; i++)
        if (ctx.shells[i].id === id)
            return ctx.shells[i].name;
    return id;
}

function findKey(ctx, k) {
    if (ctx.keys[k] !== undefined)
        return k;
    var low = String(k).toLowerCase();
    for (var key in ctx.keys)
        if (key.toLowerCase() === low)
            return key;
    return "";
}

function show(v) {
    if (v === undefined || v === null)
        return "(none)";
    if (typeof v === "object")
        return v.length !== undefined ? (v.length ? v.join(", ") : "(empty)") : JSON.stringify(v);
    if (v === "")
        return "(empty)";
    return String(v);
}

function change(ctx, key, to, label) {
    return { key: key, from: ctx.keys[key], to: to, label: label || human(key) };
}

// every place an answer can point at: settings tabs, labelled settings, raw windows.json keys
function search(ctx, q) {
    var hits = [];
    ctx.tabs.forEach(function (t) {
        var s = score(q, t.words);
        if (s > 0)
            hits.push({ s: s + 1, title: t.groupName + " > " + t.name, sub: "A settings page", tab: t.tab });
    });
    ctx.schema.forEach(function (g) {
        (g.items || []).forEach(function (it) {
            var s = score(q, (it.label || "") + " " + (it.desc || ""));
            if (s > 0) {
                var t = it.targets && it.targets.length ? it.targets[0] : { store: g.store, key: it.key };
                hits.push({ s: s, title: it.label, sub: (it.desc || "") + (g.page ? " (Settings > " + g.page + ")" : ""), tab: g.page || "",
                            key: (!t.store || t.store === "aether") && ctx.keys[t.key] !== undefined ? t.key : "" });
            }
        });
    });
    for (var key in ctx.keys) {
        if (/^(pin|weLast)/.test(key))
            continue;
        var s = score(q, human(key) + " " + key);
        if (s > 1)
            hits.push({ s: s - 1, title: human(key), sub: "windows.json: " + key + " = " + show(ctx.keys[key]), tab: "", key: key });
    }
    for (var ck in (ctx.cfg || {})) {
        var cv = ctx.cfg[ck];
        if (cv !== null && typeof cv === "object" && cv.length === undefined)
            continue;
        var cs = score(q, human(ck.split(".").pop()) + " " + ck.replace(/\./g, " "));
        if (cs > 1)
            hits.push({ s: cs - 1, title: ck, sub: "Caelestia option = " + show(cv) + "   (set " + ck + " <value>)", tab: "", key: "" });
    }
    hits.sort(function (a, b) { return b.s - a.s; });
    var seen = {}, out = [];
    for (var i = 0; i < hits.length && out.length < 6; i++) {
        var id = hits[i].title + "|" + hits[i].key;
        if (!seen[id]) {
            seen[id] = true;
            out.push(hits[i]);
        }
    }
    return out;
}

var helpText = "Type what you want, or one of these:\n" +
    "  bar noctalia · launcher dms · dock off          a part and the shell that draws it\n" +
    "  set <key> <value> · get <key>                   any windows.json option\n" +
    "  set launcher.actionPrefix > · get bar.*         any Caelestia option (<file>.<option>)\n" +
    "  walls D:/Wallpapers                             one wallpaper folder for every shell\n" +
    "  gamemode add Game.exe = off · gamemode shell dms · gamemode on\n" +
    "  command add fora = caelestia dashboard                    your own >fora in the launcher\n" +
    "  command remove fora · commands                  (actions below)\n" +
    "  bind Super+D = caelestia dashboard · unbind Super+D · binds   your own shortcuts\n" +
    "  new widget Clock · new panel/lock/osd/dashboard/desktop/mod <Name>\n" +
    "  edit <Name> · <Name> off · <Name> on · mine     your files in ~/.config/caelestia/user\n" +
    "  hotwire >bottom · hotwire >side left            a new panel + the launcher command that opens/closes it\n" +
    "  kit                                             building blocks: tabs, lyrics, uptime, video, terminal box\n" +
    "  paste panel Bottom                              the QML on your clipboard into a file (preview + undo)\n" +
    "  share Bottom                                    one part + its commands as a zip someone can import\n" +
    "  reload · reload shell                           rebuild your files · reload all of Aether (no restart)\n" +
    "  skin <Name> · skin off · panel <Name>\n" +
    "  wm general:gaps_in 10                           an AetherWM (hyprland.conf) option\n" +
    "  ipc · ipc <target> <function> [args]            call anything the shell exposes\n" +
    "  toggle caelestia dashboard · lock · next wallpaper   do it now\n" +
    "  find <words> · open <page>                      where something lives\n" +
    "  export                                          a zip + skill of your build for an AI (or a friend)\n" +
    "  import <zip> · undo                             an Aether pack, with a preview first\n" +
    "Actions (for command / bind): <shell> dashboard (aether, caelestia, dms, noctalia, zenith, serp, end4), launcher, session, sidebar, utilities, osd, bar,\n" +
    "  settings, helper, game mode, lock, wallpaper picker, next wallpaper, snip, dnd, play pause,\n" +
    "  panel <Name>, toggle panel <Name>, run <program>, open <url>, set <key> <value>, ipc <target> <function> [args]\n" +
    "Anything else: I'll say so and can hand it to claude.ai with your build.";

// ---- actions: what a command or a shortcut does. Returns a commands.json entry part ({ ipc } | { panel } | { exec } |
// { url } | { set }) plus a label, or null.
// every shell brings its own dashboard: "caelestia dashboard", "dms dashboard" ... A bare "dashboard" asks which one.
// need: the WinSettings flag that has to be on for that shell to be loaded at all (null = always there)
var dashboards = [
    { id: "aether", re: /\baether\b/, a: { ipc: ["aether", "dash", "home"] }, label: "Aether's dashboard", need: null },
    { id: "caelestia", re: /\bcaelestia\b/, a: { ipc: ["aether", "caelestiaDash"] }, label: "Caelestia's dashboard", need: null },
    { id: "dms", re: /\b(dms|dank( ?material)?|dux)\b/, a: { ipc: ["dms:dash", "toggle", "overview"] }, label: "DankMaterialShell's dashboard", need: "dmsAny" },
    { id: "noctalia", re: /\bnoctalia\b/, a: { ipc: ["controlCenter", "toggle"] }, label: "Noctalia's control center", need: "noctaliaAny" },
    { id: "zenith", re: /\bzenith\b/, a: { ipc: ["zenith:menu", "dashboard"] }, label: "Zenith's dashboard", need: "zenithAny" },
    { id: "serp", re: /\bserp(antinum)?\b/, a: { ipc: ["serp:floating", "toggle"] }, label: "serpantinum's floating dashboard", need: "serpAny" },
    { id: "end4", re: /\b(end-?4|illogical|ii)\b/, a: { ipc: ["end4:sidebarLeft", "toggle"] }, label: "end-4's left sidebar (it has no dashboard)", need: "end4Any" }
];
var noDash = { dss: "DarkShadowShell", ryoku: "Ryoku", debian: "Debian GNOME" };
function dashLoaded(d, ctx) { return !d.need || !ctx.loaded || !!ctx.loaded[d.need]; }
function dashFor(t, ctx) {
    if (!/\b(dashboard|dash)\b/.test(t))
        return null;
    for (var i = 0; i < dashboards.length; i++)
        if (dashboards[i].re.test(t)) {
            var d = dashboards[i];
            return { a: d.a, label: d.label, shell: d.id, note: dashLoaded(d, ctx) ? "" : d.label + " only opens while " + d.id + " is loaded (one of its pieces picked in Mix & match). It is not loaded right now." };
        }
    for (var k in noDash)
        if (new RegExp("\\b" + k + "\\b").test(t))
            return { question: noDash[k] + " has no dashboard I can open. Pick one: " + dashboards.map(function (x) { return x.id + " dashboard"; }).join(", ") + "." };
    var bar = ctx.keys && ctx.keys.mixBar;
    return { question: "Which shell's dashboard? Every shell has its own, so say it with the name, like \"caelestia dashboard\".\n" +
             dashboards.map(function (x) { return "  " + x.id + " dashboard   " + x.label + (x.id === bar ? "  (your bar's)" : "") + (dashLoaded(x, ctx) ? "" : "  (not loaded now)"); }).join("\n") };
}

var drawerWords = [
    { re: /\b(app ?launcher|launcher|app menu)\b/, d: "launcher" },
    { re: /\b(session|power ?menu|logout|log out|shutdown menu)\b/, d: "session" },
    { re: /\b(sidebar|side ?bar)\b/, d: "sidebar" },
    { re: /\b(utilities|quick settings|control center)\b/, d: "utilities" },
    { re: /\b(osd)\b/, d: "osd" },
    { re: /^(the |my )?bar$/, d: "bar" }
];
var namedActions = [
    { re: /\b(aether )?settings\b/, a: { ipc: ["aether", "settings"] }, label: "Open Aether Settings" },
    { re: /\bhelper\b/, a: { ipc: ["aether", "open", "helper"] }, label: "Open the Helper" },
    { re: /\bgame ?mode\b/, a: { ipc: ["gameMode", "toggle"] }, label: "Toggle game mode" },
    { re: /\block( the)?( screen| pc)?\b/, a: { ipc: ["lock", "lock"] }, label: "Lock the screen" },
    { re: /\b(wallpaper picker|pick (a )?wallpaper|walls)\b/, a: { ipc: ["aether", "walls"] }, label: "Wallpaper picker" },
    { re: /\b(next wallpaper)\b/, a: { ipc: ["wallpaper", "next"] }, label: "Next wallpaper" },
    { re: /\b(random wallpaper)\b/, a: { ipc: ["wallpaper", "random"] }, label: "Random wallpaper" },
    { re: /\b(snip|screenshot)\b/, a: { ipc: ["snip", "open"] }, label: "Screenshot" },
    { re: /\b(dnd|do not disturb)\b/, a: { ipc: ["notifs", "toggleDnd"] }, label: "Toggle do not disturb" },
    { re: /\b(clear notifications)\b/, a: { ipc: ["notifs", "clear"] }, label: "Clear notifications" },
    { re: /\b(play ?pause|pause music|play music)\b/, a: { ipc: ["mpris", "playPause"] }, label: "Play / pause" },
    { re: /\b(next (song|track))\b/, a: { ipc: ["mpris", "next"] }, label: "Next track" },
    { re: /\b(window switcher|alt ?tab|task ?view)\b/, a: { ipc: ["switcher", "taskview"] }, label: "Task view" },
    { re: /\b(colou?r ?schemes?|schemes)\b/, a: { ipc: ["launcherpick", "scheme"] }, label: "Colour schemes" }
];

function splitArgs(s) {
    var out = [], m, re = /"([^"]*)"|'([^']*)'|(\S+)/g;
    while ((m = re.exec(s)))
        out.push(m[1] !== undefined ? m[1] : m[2] !== undefined ? m[2] : m[3]);
    return out;
}

function action(text, ctx) {
    // "toggle panel Bottom" / "toggle Bottom" (one of your panels): the same command opens and closes it
    var tg = String(text || "").trim().replace(/^(that |which |to |=\s*|:\s*|would |will |should |it )+/i, "").match(/^toggles?\s+(panel\s+)?([A-Za-z0-9][\w-]*)$/i);
    if (tg && (tg[1] || findUser(ctx, tg[2]).some(function (u) { return u.kind === "panels"; })))
        return { a: { toggle: tg[2] }, label: "Open / close panel " + tg[2] };
    var raw = String(text || "").trim().replace(/^(that |which |to |=\s*|:\s*)+/i, "")
        .replace(/^(would |will |should |it )+/i, "").replace(/^(opens?|shows?|toggles?|runs?|starts?|launch(es)?|brings? up|pops? up)\s+/i, function (v) { return /^(runs?|starts?|launch)/i.test(v) ? "run " : ""; }).trim();
    var t = raw.toLowerCase(), m;
    if ((m = raw.match(/^ipc\s+(\S+)\s+(\S+)\s*(.*)$/i)))
        return { a: { ipc: [m[1], m[2]].concat(splitArgs(m[3])) }, label: "IPC " + m[1] + " " + m[2] + (m[3] ? " " + m[3] : "") };
    if ((m = raw.match(/^(?:open\s+|go to\s+)?(https?:\/\/\S+)$/i)))
        return { a: { url: m[1] }, label: "Open " + m[1] };
    if ((m = raw.match(/^panel\s+(\S+)$/i)) || (m = raw.match(/^(?:my\s+)?(\S+)\s+panel$/i)))
        return { a: { panel: m[1] }, label: "Open panel " + m[1] };
    if ((m = raw.match(/^set\s+(\S+)\s*(?:=|to)?\s*(.+)$/i))) {
        var k = findKey(ctx, m[1]);
        if (k)
            return { a: { set: (function () { var o = {}; o[k] = coerce(m[2], ctx.keys[k]); return o; })() }, label: "Set " + k + " = " + m[2] };
    }
    if ((m = raw.match(/^(?:run|exec|start|launch)\s+(.+)$/i)) || (m = raw.match(/^(\S+\.(?:exe|bat|cmd|ps1|lnk)(?:\s.*)?)$/i)))
        return { a: { exec: splitArgs(m[1]) }, label: "Run " + m[1] };
    var panels = (ctx.user && ctx.user.panels) || [];
    for (var p = 0; p < panels.length; p++)
        if (panels[p].on && new RegExp("\\b" + panels[p].name.toLowerCase() + "\\b").test(t))
            return { a: { panel: panels[p].name }, label: "Open panel " + panels[p].name };
    var dash = dashFor(t, ctx);
    if (dash)
        return dash;
    for (var i = 0; i < namedActions.length; i++)
        if (namedActions[i].re.test(t))
            return { a: namedActions[i].a, label: namedActions[i].label };
    for (var d = 0; d < drawerWords.length; d++)
        if (drawerWords[d].re.test(t))
            return { a: { ipc: ["drawers", "toggle", drawerWords[d].d] }, label: "Toggle Caelestia's " + drawerWords[d].d };
    return null;
}

function describe(a) {
    if (!a) return "?";
    if (a.ipc) return "ipc " + [].concat(a.ipc).join(" ");
    if (a.toggle) return "toggle panel " + a.toggle;
    if (a.panel) return "panel " + a.panel;
    if (a.exec) return "run " + [].concat(a.exec).join(" ");
    if (a.url) return "open " + a.url;
    if (a.set && typeof a.set === "object") return "set " + Object.keys(a.set).map(function (k) { return k + " = " + show(a.set[k]); }).join(", ");
    return "?";
}

// a value typed as text, shaped like the one it replaces
function coerce(v, like) {
    var s = String(v).trim().replace(/^["']|["']$/g, "");
    if (typeof like === "boolean")
        return /^(true|on|yes|1|enabled?)$/i.test(s);
    if (typeof like === "number" && s !== "" && !isNaN(Number(s)))
        return Number(s);
    if (like && typeof like === "object" && like.length !== undefined)
        return s ? s.split(",").map(function (x) { return x.trim(); }) : [];
    return s;
}

var actionHelp = "Say what it should do: <shell> dashboard (caelestia dashboard, dms dashboard...), launcher, session, settings, game mode, lock, next wallpaper, snip, panel <Name>, toggle panel <Name>, run <program>, open <url>, set <key> <value> or ipc <target> <function> [args].";

// ---- your own launcher commands (~/.config/caelestia/user/commands.json)
function commandPlan(ctx, name, what) {
    name = String(name).replace(/^>+/, "").trim();
    if (!/^[A-Za-z0-9][\w -]*$/.test(name))
        return { kind: "answer", title: "Pick a simple name", text: "Letters, numbers, - and _ only, like: command add fora = caelestia dashboard", hits: [] };
    if (ctx.cmdError)
        return { kind: "answer", title: "commands.json has an error", text: ctx.cmdError + "\nFix that first (edit commands) so I don't overwrite it.", hits: [] };
    var ac = action(what, ctx);
    if (ac && ac.question)
        return { kind: "answer", title: "Which one should >" + name + " open?", text: ac.question, hits: [] };
    if (!ac)
        return { kind: "answer", title: "What should >" + name + " do?", text: actionHelp, hits: [], canAsk: true, ask: "Add a launcher command >" + name + " that " + what };
    var list = ctx.cmds.filter(function (c) { return String(c.name).toLowerCase() !== name.toLowerCase(); });
    var old = ctx.cmds.length !== list.length ? ctx.cmds.filter(function (c) { return String(c.name).toLowerCase() === name.toLowerCase(); })[0] : null;
    var entry = { name: name, description: ac.label, icon: "bolt" };
    for (var k in ac.a)
        entry[k] = ac.a[k];
    list.push(entry);
    return { kind: "change", title: "Launcher command >" + name + " - " + ac.label, text: "Type >" + name + " in the launcher: " + ac.label + ". Try it runs it once and adds it; Keep saves it." + (ac.note ? "\n" + ac.note : ""),
             changes: [], run: entry,
             files: [{ path: ctx.cmdPath, label: ">" + name, from: old ? describe(old) : "(new)", to: describe(entry), text: JSON.stringify({ commands: list }, null, 4) + "\n" }] };
}

// ---- hotwire: >name in the launcher + a panel it opens and closes, made in one go (one undo removes both)
//   hotwire >bottom                      a blank panel "Bottom" that slides up from the bottom of the screen
//   hotwire >side left · hotwire >hud top-right · hotwire >stats center
//   hotwire >bottom = caelestia dashboard   just a command (same as command add)
var kitText = "Use them in any of your files - add this line at the top:  import qs.modules.userpanel.kit\n\n" +
    "  Tabs { titles: [\"Music\", \"Clip\"]; icons: [\"lyrics\", \"movie\"]; Lyrics {} Video {...} }   one child per tab\n" +
    "  Lyrics {}  ·  Lyrics { lines: 1 }       the song playing now, synced (DMS lyrics system)\n" +
    "  Uptime {}  ·  Uptime { of: \"pc\" }      how long Aether / the PC has been up\n" +
    "  Video { source: \"~/Videos/clip.mp4\"; muted: false }   an mp4 (loops, pauses when hidden)\n" +
    "  Console { shell: \"pwsh\"; startIn: \"~\" }   a small terminal box (one command per line; not vim/ssh)\n\n" +
    "A panel can sit anywhere:  property string position: \"bottom\"   (top, left, right, top-left ... center)\n" +
    "  property real margin: 12 · property bool fullWidth: true · property real backdrop: 0 · signal close()\n" +
    "Everything Aether's own parts use works too: Colours.palette, Players, Audio, Time, SysInfo, UserExt.runCommand({...}).\n" +
    "Saving the file rebuilds it live. A mistake shows the line and column instead of breaking Aether.";
var positions = /\b(top-left|top-right|bottom-left|bottom-right|top|bottom|left|right|center|centre|middle)\b/;
function cap(s) { s = String(s); return s.charAt(0).toUpperCase() + s.slice(1); }
function hotwirePlan(ctx, name, rest, isAction) {
    name = String(name).replace(/^>+/, "");
    if (isAction && rest)
        return commandPlan(ctx, name, rest);
    if (ctx.cmdError)
        return { kind: "answer", title: "commands.json has an error", text: ctx.cmdError + "\nFix that first (edit commands) so I don't overwrite it.", hits: [] };
    var r = String(rest || "").toLowerCase().replace(/[_ ](left|right)\b/g, "-$1"), pm = r.match(positions) || name.toLowerCase().match(positions);
    var pos = pm ? pm[1].replace(/^(centre|middle)$/, "center") : "center";
    var panel = cap(name), have = findUser(ctx, panel).filter(function (u) { return u.kind === "panels"; })[0];
    var entry = { name: name, description: "Open / close panel " + panel, icon: "dashboard", toggle: panel };
    var list = ctx.cmds.filter(function (c) { return String(c.name).toLowerCase() !== name.toLowerCase(); });
    var old = ctx.cmds.length !== list.length ? ctx.cmds.filter(function (c) { return String(c.name).toLowerCase() === name.toLowerCase(); })[0] : null;
    list.push(entry);
    var files = [{ path: ctx.cmdPath, label: ">" + name, from: old ? describe(old) : "(new)", to: describe(entry), text: JSON.stringify({ commands: list }, null, 4) + "\n" }];
    if (have)
        return { kind: "change", title: ">" + name + " opens / closes your panel " + have.f.name, text: "Type >" + name + " in the launcher once to open it and again to close it.", changes: [], files: files };
    if (!ctx.starter)
        return { kind: "answer", title: "The panel starter is missing", text: "modules/userpanel/starters/panel.qml isn't in this Aether. Use: new panel " + panel + ", then command add " + name + " = toggle panel " + panel, hits: [] };
    files.unshift({ path: ctx.userDir + "/panels/" + panel + ".qml", label: "panels/" + panel + ".qml", from: "(none)", to: "new panel (" + pos + ")", edit: true,
                   text: String(ctx.starter).replace(/__NAME__/g, panel).replace(/__POSITION__/g, pos) });
    return { kind: "change", title: "Hotwire >" + name + " - a new panel " + panel + (pos === "center" ? "" : " from the " + pos), changes: [], files: files,
             text: "Makes panels/" + panel + ".qml (a blank panel, position \"" + pos + "\") and >" + name + " in the launcher to open and close it, then opens the file in your editor. " +
                   "Every save rebuilds it live - Aether never restarts. Type kit for the building blocks (tabs, lyrics, uptime, video, terminal)." };
}

// ---- paste: QML from the clipboard into one of your files (preview + keep/undo like any other change)
function pastePlan(ctx, kindWord, name) {
    var kw = kindWord ? kindOf(kindWord) : null;
    if (kindWord && !kw)
        return { kind: "answer", title: "Paste into what?", text: "paste <kind> <Name>, kind = widget, panel, lock, osd, dashboard, desktop or mod. Like: paste panel Bottom", hits: [] };
    var clip = String(ctx.clip || "");
    if (!/\bimport\s+Qt/.test(clip) || !/\{[\s\S]*\}/.test(clip))
        return { kind: "answer", title: "No QML on your clipboard", text: "Copy the whole file first (it starts with import lines, like import QtQuick). Then: paste " + (kindWord || "panel") + " " + name, hits: [] };
    var have = findUser(ctx, name).filter(function (u) { return !kw || u.kind === kw.k; })[0];
    var k = have ? have.kind : kw ? kw.k : "panels", nm = have ? have.f.name : cap(name);
    var path = have ? have.f.path : ctx.userDir + "/" + k + "/" + nm + ".qml";
    var lines = clip.split(/\r?\n/).length;
    var use = (kindWords.filter(function (w) { return w.k === k; })[0] || { use: "" }).use.replace(/NAME/g, nm);
    return { kind: "change", title: "Paste into " + k + "/" + nm + ".qml", changes: [],
             files: [{ path: path, label: k + "/" + nm + ".qml", from: have ? "your file" : "(none)", to: lines + " lines from the clipboard", text: clip.replace(/\r\n/g, "\n") }],
             text: (have ? "Replaces your " + nm + " (Undo puts it back). " : "A new " + k.replace(/s$/, "") + ". ") + "Try it writes it now - it builds live; if it shows an error, let the countdown run out or press Undo. " + use };
}

// ---- share one part (and the commands that open it) as a small pack someone can import
function sharePlan(ctx, kindWord, name) {
    var kw = kindWord ? kindOf(kindWord) : null;
    var u = findUser(ctx, name).filter(function (x) { return !kw || x.kind === kw.k; })[0];
    if (!u)
        return { kind: "answer", title: "No part called " + name, text: mine(ctx), hits: [] };
    if (u.kind === "skins")
        return { kind: "answer", title: "Skins are folders", text: "Use export for your whole build.", hits: [] };
    var nm = u.f.name, low = nm.toLowerCase();
    var cmds = ctx.cmds.filter(function (c) { return String(c.panel || c.toggle || "").toLowerCase() === low; });
    return { kind: "share", title: "Share " + u.kind + "/" + nm, partKind: u.kind, name: nm, cmds: cmds,
             text: "Makes a small zip with " + u.kind + "/" + nm + ".qml" + (cmds.length ? " and " + cmds.map(function (c) { return ">" + c.name; }).join(", ") : "") +
                   ". Whoever gets it types: import <the zip> - they see what it adds first, and undo takes it out again. Files it points at on your PC (a video, a picture) are not in it." };
}

// ---- your own shortcuts (%LOCALAPPDATA%/caelestia/keybinds.json, Windows reloads it on save)
var globalDrawers = { dashboard: 1, session: 1, launcher: 1, sidebar: 1, utilities: 1 };
function normKeys(k) {
    return String(k).split(/\s*\+\s*/).filter(function (x) { return x; }).map(function (x) {
        var l = x.toLowerCase();
        var map = { win: "Super", windows: "Super", super: "Super", mod: "Super", ctrl: "Ctrl", control: "Ctrl", alt: "Alt", shift: "Shift", enter: "Return", "return": "Return", esc: "Escape", space: "Space", tab: "Tab" };
        return map[l] || (l.length === 1 ? l.toUpperCase() : x.charAt(0).toUpperCase() + x.slice(1));
    }).join("+");
}
function bindPlan(ctx, keys, what) {
    if (!ctx.bindsOk)
        return { kind: "answer", title: "Can't read keybinds.json", text: "I won't overwrite a file I can't read: " + ctx.bindPath, hits: [] };
    keys = normKeys(keys);
    var cur = ctx.binds, binds = (cur.binds || []).slice();
    var mine = binds.filter(function (b) { return b.from !== "hyprland" && b.keys && String(b.keys).toLowerCase() === keys.toLowerCase(); });
    var rest = binds.filter(function (b) { return mine.indexOf(b) < 0; });
    var next = JSON.parse(JSON.stringify(cur));
    if (what === null) {
        if (!mine.length)
            return { kind: "answer", title: "No shortcut of yours on " + keys, text: "Built-in ones are changed in Nexus > Shortcuts.", hits: [] };
        next.binds = rest;
        return { kind: "change", title: "Remove " + keys, text: "", changes: [],
                 files: [{ path: ctx.bindPath, label: keys, from: mine[0].command || mine[0].name || mine[0].dispatch || "?", to: "(none)", text: JSON.stringify(next, null, 2) + "\n" }] };
    }
    var ac = action(what, ctx), b;
    if (ac && ac.question)
        return { kind: "answer", title: "Which one should " + keys + " open?", text: ac.question, hits: [] };
    if (!ac)
        return { kind: "answer", title: "What should " + keys + " do?", text: actionHelp, hits: [] };
    if (ac.a.ipc && ac.a.ipc[0] === "drawers" && globalDrawers[ac.a.ipc[2]])
        b = { keys: keys, action: "global", name: "caelestia:" + ac.a.ipc[2] };
    else if (ac.a.exec)
        b = { keys: keys, action: "exec", command: ac.a.exec.map(function (x) { return /\s/.test(x) ? "\"" + x + "\"" : x; }).join(" ") };
    else if (ac.a.url)
        b = { keys: keys, action: "exec", command: "explorer.exe \"" + ac.a.url + "\"" };
    else if (ac.a.ipc)
        b = { keys: keys, action: "exec", command: ctx.qsCall + " " + ac.a.ipc.map(function (x) { return /\s/.test(x) ? "\"" + x + "\"" : x; }).join(" ") };
    else if (ac.a.panel)
        b = { keys: keys, action: "exec", command: ctx.qsCall + " user panel " + ac.a.panel };
    else
        return { kind: "answer", title: "A shortcut can't change a setting directly", text: "Make a command first (command add <name> = set ...), then: bind " + keys + " = ipc user run <name>", hits: [] };
    b.description = ac.label;
    next.binds = rest.concat([b]);
    if (!next.extends)
        next.extends = "defaults";
    return { kind: "change", title: "Shortcut " + keys, text: "Windows picks it up as soon as it is saved." + (/^(Super\+[A-Z0-9]|Alt\+(Tab|F4))$/.test(keys) ? " If a built-in one uses " + keys + ", yours wins." : ""), changes: [],
             files: [{ path: ctx.bindPath, label: keys, from: mine.length ? (mine[0].command || mine[0].name || "?") : "(none)", to: ac.label, text: JSON.stringify(next, null, 2) + "\n" }] };
}

// ---- your files in ~/.config/caelestia/user
var kindWords = [
    { re: /^(bar ?)?widgets?$/, k: "widgets", use: "Put \"user:NAME\" in a bar (Settings > Bar)." },
    { re: /^panels?$/, k: "panels", use: "Open it with: panel NAME, or a command: command add NAME = panel NAME." },
    { re: /^(lock ?screens?|locks?)$/, k: "lock", use: "Use it with: lock user:NAME." },
    { re: /^(osds?|pop-?ups?)$/, k: "osd", use: "Use it with: osd user:NAME." },
    { re: /^(dashboard( tabs?)?|dash( tabs?)?|tabs?)$/, k: "dashboard", use: "It shows up as a tab in the dashboard." },
    { re: /^(desktop( widgets?)?)$/, k: "desktop", use: "It sits on the desktop; move it in desktop.json." },
    { re: /^(mods?)$/, k: "mods", use: "It runs with Aether. NAME off switches it off." }
];
function kindOf(w) {
    for (var i = 0; i < kindWords.length; i++)
        if (kindWords[i].re.test(String(w).toLowerCase()))
            return kindWords[i];
    return null;
}
function findUser(ctx, name) {
    var n = String(name).toLowerCase().replace(/^_/, "").replace(/\.qml$/, ""), out = [];
    for (var k in (ctx.user || {}))
        ctx.user[k].forEach(function (f) { if (f.name.toLowerCase() === n) out.push({ kind: k, f: f }); });
    return out;
}
function mine(ctx) {
    var lines = [];
    for (var k in (ctx.user || {}))
        if (ctx.user[k].length)
            lines.push(k + ": " + ctx.user[k].map(function (f) { return f.name + (f.on ? "" : " (off)"); }).join(", "));
    lines.push("commands: " + (ctx.cmds.length ? ctx.cmds.map(function (c) { return ">" + c.name; }).join(", ") : "(none)"));
    if (ctx.skins && ctx.skins.length)
        lines.push("skins: " + ctx.skins.join(", ") + (ctx.keys.aetherSkin ? " (using " + ctx.keys.aetherSkin + ")" : ""));
    return lines.join("\n");
}

// ---- Caelestia's own options: <file>.<option>, e.g. launcher.actionPrefix
function cfgKey(ctx, k) {
    if (!ctx.cfg || String(k).indexOf(".") < 0)
        return "";
    if (ctx.cfg[k] !== undefined)
        return k;
    var low = String(k).toLowerCase();
    for (var key in ctx.cfg)
        if (key.toLowerCase() === low)
            return key;
    return "";
}
function cfgList(ctx, prefix) {
    var p = String(prefix).toLowerCase().replace(/\.?\*$/, ""), out = [];
    for (var key in ctx.cfg)
        if (key.toLowerCase().indexOf(p + ".") === 0)
            out.push(key + " = " + show(ctx.cfg[key]));
    return out;
}

function plan(text, ctx) {
    var raw = clean(text), t = raw.toLowerCase(), m;
    if (!t || /^(help|\?|what can you do\??)$/.test(t))
        return { kind: "help", title: "What I can do", text: helpText };
    if (/^(undo|revert|go back|put it back)\b/.test(t))
        return { kind: "undo", title: "Undo", text: "Puts back the last change made here." };

    // the building blocks for your own files
    if (/^(kit|blocks|building blocks|parts list|what can i use)$/.test(t))
        return { kind: "answer", title: "Building blocks for your files", text: kitText, hits: [] };
    // look at every user file again and rebuild them; "reload shell" reloads all of Aether (no restart)
    if (/^(reload|refresh|rescan)( (my )?(files|parts|stuff))?$/.test(t))
        return { kind: "reload", title: "Reload your files", text: "Rebuilds every widget, panel, mod... from ~/.config/caelestia/user. Saving a file already does this by itself; this is for files you copied in by hand.", full: false };
    if (/^(reload|restart) (the )?(shell|aether|everything)$/.test(t))
        return { kind: "reload", title: "Reload Aether", text: "Reloads the whole shell in place (a second or two). Aether keeps running; nothing closes.", full: true };

    // hotwire: a launcher command and a new panel it opens/closes, in one go
    if ((m = raw.match(/^hot-?wire\s+>?([A-Za-z0-9][\w-]*)\s*(?:(?:=|:)\s*(.+))?$/i)) || (m = raw.match(/^hot-?wire\s+>?([A-Za-z0-9][\w-]*)\s+(.+)$/i)))
        return hotwirePlan(ctx, m[1], m[2] || "", /^hot-?wire\s+>?[\w-]+\s*[=:]/i.test(raw));

    // paste: the QML on your clipboard (from claude.ai, a friend, a post) into one of your files, with a preview
    if ((m = raw.match(/^paste(?:\s+(?:as|into|to))?(?:\s+(?:a|my))?(?:\s+(\S+?))?\s+([A-Za-z0-9][\w-]*)$/i)) || (m = raw.match(/^paste(?:\s+(?:as|into|to))?\s+([A-Za-z0-9][\w-]*)()$/i)))
        return pastePlan(ctx, m[2] ? m[1] : "", m[2] || m[1]);

    // share one part: "share Bottom", "export Bottom", "send Bottom to a friend"
    if ((m = raw.match(/^(?:share|export|send)\s+(?:my\s+)?(?:(\S+)\s+)?([A-Za-z0-9_][\w-]*)(?:\s+to\s+.*)?$/i)) && findUser(ctx, m[2]).length)
        return sharePlan(ctx, m[1] || "", m[2]);

    // export: "export", "send me a skill / zip of my config", "backup my build"
    if (/^export\b/.test(t) || (/\b(send|make|give|create|build)\b/.test(t) && /\b(skill|zip|config|build|rice|backup)\b/.test(t) && !/\b(bar|dock|launcher)\b/.test(t)) || /^back ?up\b/.test(t))
        return { kind: "export", title: "Export your build", text: "Makes a small zip with build.md (every shell, part, game and file you changed), your settings with secrets removed, the files you changed, and SKILL.md that tells an AI how to help with it." };

    if ((m = raw.match(/^import\s+["']?(.+?)["']?\s*$/i)))
        return { kind: "import", title: "Import a pack", path: m[1], text: "Reading the pack. Nothing changes until you press Import." };

    // your own launcher commands
    if (/^(commands|my commands|list commands|command list)$/.test(t))
        return { kind: "answer", title: "Your launcher commands", text: ctx.cmds.length ? ctx.cmds.map(function (c) { return ">" + c.name + "   " + describe(c); }).join("\n") : "None yet. Try: command add fora = caelestia dashboard", hits: [] };
    if ((m = raw.match(/^(?:command|cmd)\s+(?:remove|delete|rm)\s+>?(\S+)$/i)) || (m = raw.match(/^(?:remove|delete)\s+(?:the\s+)?(?:command\s+)?>(\S+)$/i))) {
        var rn = m[1].toLowerCase(), left = ctx.cmds.filter(function (c) { return String(c.name).toLowerCase() !== rn; });
        if (left.length === ctx.cmds.length)
            return { kind: "answer", title: "No command >" + m[1], text: "Yours: " + (ctx.cmds.map(function (c) { return ">" + c.name; }).join(", ") || "(none)"), hits: [] };
        return { kind: "change", title: "Remove >" + m[1], text: "", changes: [],
                 files: [{ path: ctx.cmdPath, label: ">" + m[1], from: describe(ctx.cmds.filter(function (c) { return String(c.name).toLowerCase() === rn; })[0]), to: "(none)", text: JSON.stringify({ commands: left }, null, 4) + "\n" }] };
    }
    if (/^edit commands$/.test(t))
        return { kind: "file", title: "commands.json", text: "Opens it in your editor.", path: ctx.cmdPath };
    if ((m = raw.match(/^(?:command|cmd)\s+(?:add\s+)?>?([A-Za-z0-9][\w-]*)\s*(?:=|:|to|that|which)\s*(.+)$/i)) ||
        (m = raw.match(/\b(?:add|make|create|new)\b.*?(?:command|>|action|shortcut in the launcher)\s+(?:called|named)?\s*>?\s*([A-Za-z0-9][\w-]*)\b\s*(.*)$/i)) ||
        (m = raw.match(/^>([A-Za-z0-9][\w-]*)\s*(?:=|:|should|to|that)\s*(.+)$/i)))
        return commandPlan(ctx, m[1], m[2]);

    // your own shortcuts
    if (/^(binds|my binds|shortcuts|my shortcuts|keybinds)$/.test(t)) {
        var bl = ((ctx.binds && ctx.binds.binds) || []).filter(function (b) { return b.keys && b.from !== "hyprland" && !b.disabled; });
        return { kind: "answer", title: "Your shortcuts", text: bl.length ? bl.map(function (b) { return b.keys + "   " + (b.description || b.command || b.name || b.dispatch || ""); }).join("\n") : "None of your own yet. Try: bind Super+D = caelestia dashboard", hits: [] };
    }
    if ((m = raw.match(/^(?:unbind|remove (?:the )?(?:shortcut|bind|keybind))\s+(.+)$/i)))
        return bindPlan(ctx, m[1], null);
    if ((m = raw.match(/^(?:bind|shortcut|keybind)\s+([\w+ ]+?)\s*(?:=|:|to)\s*(.+)$/i)))
        return bindPlan(ctx, m[1], m[2]);

    // your files: new / edit / on / off / mine
    if (/^(mine|my (files|stuff|things)|list (my )?(files|widgets|panels|mods)|what have i (made|got))$/.test(t))
        return { kind: "answer", title: "Your own parts", text: mine(ctx) + "\n\nFolder: " + ctx.userDir, hits: [] };
    if ((m = raw.match(/^(?:new|make|create)\s+(?:a\s+)?(.+?)\s+(?:called\s+|named\s+)?([A-Za-z0-9][\w-]*)$/i)) && kindOf(m[1])) {
        var kw = kindOf(m[1]), nm = m[2].charAt(0).toUpperCase() + m[2].slice(1);
        if (findUser(ctx, nm).length)
            return { kind: "answer", title: nm + " already exists", text: "Type: edit " + nm, hits: [] };
        return { kind: "change", title: "New " + kw.k.replace(/s$/, "") + " " + nm, text: "Starts from Aether's example and opens it in your editor. Saving it reloads it live. " + kw.use.replace(/NAME/g, nm), changes: [],
                 files: [{ path: ctx.userDir + "/" + kw.k + "/" + nm + ".qml", label: kw.k + "/" + nm + ".qml", from: "(none)", to: "new file", copyFrom: ctx.templates[kw.k] || "", edit: true }] };
    }
    if ((m = raw.match(/^(?:edit|open file|code)\s+(?:my\s+)?(?:(\S+)\s+)?([A-Za-z0-9_][\w-]*)$/i))) {
        var fu = findUser(ctx, m[2]);
        if (fu.length)
            return { kind: "file", title: "Edit " + fu[0].kind + "/" + fu[0].f.name, text: "Saving it reloads it live.", path: fu[0].f.path };
    }
    if ((m = raw.match(/^(?:turn |switch )?(on|off|enable|disable)\s+(?:the\s+|my\s+)?(?:\S+\s+)?([A-Za-z0-9_][\w-]*)$/i)) || (m = raw.match(/^(?:\S+\s+)?([A-Za-z0-9_][\w-]*)\s+(on|off)$/i))) {
        var onW = /^(on|off|enable|disable)$/i.test(m[1]) ? m[1] : m[2], nmW = onW === m[1] ? m[2] : m[1];
        var fo = findUser(ctx, nmW);
        if (fo.length) {
            var want = /^(on|enable)$/i.test(onW), f0 = fo[0].f;
            if (f0.on === want)
                return { kind: "answer", title: f0.name + " is already " + (want ? "on" : "off"), text: "", hits: [] };
            var dirp = f0.path.replace(/[^\/]*$/, "");
            return { kind: "change", title: fo[0].kind + "/" + f0.name + (want ? " on" : " off"), text: "A file whose name starts with _ is switched off.", changes: [],
                     renames: [{ from: f0.path, to: dirp + (want ? "" : "_") + f0.name + ".qml", label: f0.name, was: f0.on ? "on" : "off", now: want ? "on" : "off" }] };
        }
    }
    if ((m = raw.match(/^skin\s+(\S+)$/i))) {
        var sk2 = /^(off|none)$/i.test(m[1]) ? "" : m[1];
        if (sk2 && (ctx.skins || []).map(function (s) { return s.toLowerCase(); }).indexOf(sk2.toLowerCase()) < 0)
            return { kind: "answer", title: "No skin " + m[1], text: "Yours: " + ((ctx.skins || []).join(", ") || "(none)") + ". A skin is a folder in " + ctx.userDir + "/skins.", hits: [] };
        if (sk2)
            sk2 = ctx.skins.filter(function (s) { return s.toLowerCase() === sk2.toLowerCase(); })[0];
        return { kind: "change", title: "Skin: " + (sk2 || "none"), text: "", changes: [change(ctx, "aetherSkin", sk2, "Skin")] };
    }
    if ((m = raw.match(/^panel\s+([A-Za-z0-9][\w-]*)$/i)))
        return { kind: "run", title: "Open panel " + m[1], text: "", run: { panel: m[1] } };

    // AetherWM options (hyprland.conf)
    if ((m = raw.match(/^(?:wm|hypr|hyprland)\s+([\w.-]+:[\w.:-]+)\s*(?:=|to)?\s*(.*)$/i))) {
        var wf = ctx.wmGet ? ctx.wmGet(m[1]) : "";
        if (!m[2])
            return { kind: "answer", title: m[1], text: m[1] + " = " + show(wf), hits: [] };
        return { kind: "change", title: "AetherWM: " + m[1], text: "Written to your hyprland.conf; AetherWM applies it now.", changes: [], wm: [{ key: m[1], from: wf, to: m[2].trim(), label: m[1] }] };
    }

    // anything the shell exposes over IPC
    if (/^ipc$/.test(t))
        return { kind: "ipclist", title: "What the shell can be told to do", text: "Loading..." };
    if ((m = raw.match(/^ipc\s+(\S+)\s+(\S+)\s*(.*)$/i)))
        return { kind: "run", title: "IPC " + m[1] + " " + m[2], text: "Runs once. To keep it: command add <name> = ipc " + m[1] + " " + m[2] + (m[3] ? " " + m[3] : ""), run: { ipc: [m[1], m[2]].concat(splitArgs(m[3])) } };
    if ((m = t.match(/^(toggle|open|show|close|hide|do|run)\s+(?:the\s+|my\s+)?(.+)$/)) || (m = t.match(/^()(lock|lock the screen|next wallpaper|random wallpaper|snip|screenshot|dnd|play ?pause)$/))) {
        var nowA = action(m[2], ctx);
        if (nowA && nowA.question)
            return { kind: "answer", title: "Which dashboard?", text: nowA.question, hits: [] };
        if (nowA && !nowA.a.set && !nowA.a.exec && (!/^(open|show)$/.test(m[1]) || (nowA.a.ipc && nowA.a.ipc[0] !== "aether") || nowA.a.panel))
            return { kind: "run", title: nowA.label, text: "To keep it on a key: bind Super+<key> = " + m[2] + ". As a launcher command: command add <name> = " + m[2], run: nowA.a };
    }

    // Caelestia's own options: get/set <file>.<option>
    if ((m = raw.match(/^get\s+([\w-]+)\.\*?$/i)) && cfgList(ctx, m[1]).length)
        return { kind: "answer", title: m[1] + " options", text: cfgList(ctx, m[1]).join("\n"), hits: [] };
    if ((m = raw.match(/^get\s+(\S+\.\S+)$/i)) && cfgKey(ctx, m[1]))
        return { kind: "answer", title: cfgKey(ctx, m[1]), text: cfgKey(ctx, m[1]) + " = " + show(ctx.cfg[cfgKey(ctx, m[1])]), hits: [] };
    if ((m = raw.match(/^set\s+(\S+\.\S+)\s*(?:=|to)?\s*(.*)$/i))) {
        var ck = cfgKey(ctx, m[1]);
        if (!ck)
            return { kind: "answer", title: "No such Caelestia option", text: "\"" + m[1] + "\" isn't one. See a file's options with: get " + m[1].split(".")[0] + ".*", hits: search(ctx, m[1].replace(/\./g, " ")) };
        if (ctx.cfg[ck] !== null && typeof ctx.cfg[ck] === "object" && ctx.cfg[ck].length === undefined)
            return { kind: "answer", title: ck + " is a group", text: cfgList(ctx, ck).join("\n"), hits: [] };
        return { kind: "change", title: ck, text: "Caelestia's " + ck.split(".")[0] + ".json.", changes: [], cfg: [{ path: ck, from: ctx.cfg[ck], to: coerce(m[2], ctx.cfg[ck]), label: ck }] };
    }

    if ((m = raw.match(/^get\s+(\S+)/i))) {
        var gk = findKey(ctx, m[1]);
        return gk ? { kind: "answer", title: human(gk), text: gk + " = " + show(ctx.keys[gk]), hits: [] }
                  : { kind: "answer", title: "No such option", text: "windows.json has no \"" + m[1] + "\". Try: find " + m[1], hits: search(ctx, m[1]) };
    }
    if ((m = raw.match(/^set\s+(\S+)\s*(?:=|to)?\s*(.*)$/i))) {
        var sk = findKey(ctx, m[1]);
        if (!sk)
            return { kind: "answer", title: "No such option", text: "windows.json has no \"" + m[1] + "\". These are close:", hits: search(ctx, m[1]) };
        if (/^(pinHash|pinSalt)$/.test(sk))
            return { kind: "answer", title: "Not here", text: "The lock PIN is set in Settings > Alerts > Lock screen.", hits: [] };
        return { kind: "change", title: human(sk), text: "", changes: [change(ctx, sk, coerce(m[2], ctx.keys[sk]))] };
    }

    // one wallpaper folder
    if ((m = raw.match(/^(?:walls|wallpapers?(?: folder| dir(?:ectory)?)?|use wallpapers from)\s+(?:to\s+|from\s+|in\s+)?["']?([a-zA-Z]:[\\\/].*?|~[\\\/].*?|\/.*?)["']?\s*$/i)))
        return { kind: "change", title: "Wallpaper folder", text: "Every shell's wallpaper picker reads this one folder.", changes: [], wallDir: { from: ctx.wallDir, to: m[1].replace(/\\/g, "/") } };

    // game mode
    if ((m = t.match(/^(?:game ?mode|gm)\s+(.*)$/)) || (m = t.match(/^(?:add|put)\s+(.+?)\s+(?:to|in)\s+game ?mode$/))) {
        var rest = /^(add|remove|delete|shell|on|off|auto|toggle)\b/.test(m[1]) ? m[1] : "add " + m[1];
        var restRaw = raw.slice(raw.toLowerCase().indexOf(m[1]));
        var g;
        if ((g = rest.match(/^(on|off|toggle)$/)))
            return { kind: "gamemode", title: "Game mode " + g[1], text: "", value: g[1] };
        if ((g = rest.match(/^auto\s+(on|off|true|false)$/)))
            return { kind: "change", title: "Game mode by itself", text: "", changes: [change(ctx, "autoGameMode", g[1] === "on" || g[1] === "true", "Turn on by itself")] };
        if ((g = rest.match(/^shell\s+(\S+)/))) {
            var gs = g[1] === "keep" || g[1] === "none" ? "" : g[1];
            if (["", "off", "caelestia", "noctalia", "dms"].indexOf(gs) < 0)
                return { kind: "answer", title: "Not a game-mode shell", text: "While you play, the shell can be: keep, off, caelestia, noctalia or dms.", hits: [] };
            return { kind: "change", title: "Shell while you play", text: "", changes: [change(ctx, "gmShell", gs, "Switch shells")] };
        }
        var list = String(ctx.games || "").split(",").map(function (s) { return s.trim(); }).filter(function (s) { return s.length; });
        if ((g = restRaw.match(/^(?:add)\s+(.+)$/i))) {
            var entry = g[1].trim().replace(/\s*=\s*/, " = ");
            var exe = entry.split(" = ")[0];
            if (!/\.exe$/i.test(exe))
                entry = exe + ".exe" + (entry.indexOf(" = ") > 0 ? " = " + entry.split(" = ")[1] : "");
            var kept = list.filter(function (s) { return s.split("=")[0].trim().toLowerCase() !== entry.split(" = ")[0].toLowerCase(); });
            kept.push(entry);
            return { kind: "change", title: "Game mode games", text: "Game mode turns on while it runs" + (entry.indexOf(" = ") > 0 ? ", with that shell." : "."), changes: [change(ctx, "gmGames", kept.join(", "), "Games")] };
        }
        if ((g = restRaw.match(/^(?:remove|delete)\s+(.+)$/i))) {
            var name = g[1].trim().toLowerCase().replace(/\.exe$/, "");
            var left = list.filter(function (s) { return s.split("=")[0].trim().toLowerCase().replace(/\.exe$/, "") !== name; });
            return left.length === list.length ? { kind: "answer", title: "Not in the list", text: "Games now: " + show(ctx.games), hits: [] }
                : { kind: "change", title: "Game mode games", text: "", changes: [change(ctx, "gmGames", left.join(", "), "Games")] };
        }
    }

    // open a page
    if ((m = t.match(/^(?:open|show|go to|take me to)\s+(.+?)(?:\s+settings|\s+page)?$/))) {
        var best = null, bs = 0;
        ctx.tabs.forEach(function (tb) {
            var s = score(m[1], tb.words);
            if (s > bs) { bs = s; best = tb; }
        });
        if (best)
            return { kind: "open", title: best.groupName + " > " + best.name, text: "", tab: best.tab };
    }

    // a part and a shell: "bar noctalia", "use dms's launcher", "make the dock off", "notifications from end-4"
    // Only when nothing else is said: "turn off lock blur" names the lock and "off" but means a lock option.
    var part = null, shell = null, rest = t.replace(/\buser:\S+/, " ");
    for (var i = 0; i < partWords.length && !part; i++)
        if (partWords[i].re.test(rest)) {
            part = partWords[i].piece;
            rest = rest.replace(partWords[i].re, " ");
        }
    for (var j = 0; j < shellWords.length && !shell; j++)
        if (shellWords[j].re.test(rest)) {
            shell = shellWords[j].id;
            rest = rest.replace(shellWords[j].re, " ");
        }
    var filler = { use: 1, using: 1, please: 1, instead: 1, shell: 1, one: 1, ones: 1, s: 1, now: 1, put: 1, switch: 1, swap: 1, pick: 1, want: 1, have: 1, give: 1, get: 1, like: 1 };
    var leftover = words(rest).filter(function (w) { return !filler[w]; });
    var isQuestion = /^(what|where|how|why|which|can|does|do|is|are|who|when)\b/.test(t) || /\?$/.test(t);
    var userPick = (m = raw.match(/\buser:(\S+)/)) ? "user:" + m[1] : "";
    if (part && ctx.pieces[part] && (shell || userPick) && !isQuestion && leftover.length === 0) {
        var pc = ctx.pieces[part];
        var to = userPick || shell;
        if (part === "titlebars") {
            var tbm = { off: "strip", aether: "themed", caelestia: "themed", dms: "dms" };
            to = tbm[to] || to;
        } else if (to !== "off" && !userPick && pc.from.indexOf(to) < 0) {
            return { kind: "answer", title: "No " + pc.name.toLowerCase() + " from " + shellName(ctx, to) + " yet",
                     text: "The " + pc.name.toLowerCase() + " can come from: " + pc.from.map(function (s) { return shellName(ctx, s); }).join(", ") + ", or Off. Porting " + shellName(ctx, to) + "'s is a job for the claude.ai hand-off.", hits: [], canAsk: true };
        }
        return { kind: "change", title: part === "titlebars" ? pc.name + ": " + ({ system: "Windows", themed: "Themed", strip: "Stripped" }[to] || to) : pc.name + " from " + shellName(ctx, to), text: pc.desc + ".", changes: [change(ctx, pc.mix, to, pc.name)] };
    }

    // "turn on/off <a windows.json switch>"
    if ((m = t.match(/^(turn on|turn off|enable|disable|show|hide|stop|start)\s+(?:the\s+)?(.+)$/))) {
        var on = /^(turn on|enable|show|start)$/.test(m[1]);
        var hits = search(ctx, m[2]).filter(function (h) { return h.key && typeof ctx.keys[h.key] === "boolean"; });
        if (hits.length && hits[0].s >= 2) {
            var hk = hits[0].key, inv = /^(hide|no|disable)/i.test(hk);
            return { kind: "change", title: hits[0].title, text: hits[0].sub, changes: [change(ctx, hk, inv ? !on : on)] };
        }
    }

    // a question, "find", or anything else: answer from the settings when it matches well, else hand off
    var q = t.replace(/^(find|search|where is|where are|where do i|how do i|how can i)\s+/, "");
    var found = search(ctx, q);
    if (found.length && found[0].s >= 2)
        return { kind: "answer", title: isQuestion || /^find\b/.test(t) ? "Here is what I found" : "Closest settings", text: "Pick one, or ask claude.ai if none of these is it.", hits: found, canAsk: true };
    return { kind: "unknown", title: "I can't do that from here", text: "That needs real code changes (a port, a new widget, a bug fix). I can make a zip of your build and a prompt for claude.ai, and you import the pack it gives you back.", ask: raw };
}

function prompt(ask, zip) {
    return "I use Aether, a Windows desktop built on Quickshell (ports of Caelestia, Noctalia, DMS, end-4, Ryoku and more).\n" +
        "My build is attached: " + zip.replace(/^.*[\\\/]/, "") + ". Read its SKILL.md first, then build.md.\n\n" +
        "What I want: " + ask + "\n\n" +
        "Please give me an Aether pack zip (aether-pack.json plus files/, as SKILL.md describes) that I can import with " +
        "\">aether import <zip>\". Keep my own changes from patches/, and tell me what you are unsure of.";
}
