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

// "DMS:cpumonitor" -> "dms:CpuMonitor" ("" = no shell has it)
function pieceId(ctx, id) {
    var l = String(id).toLowerCase();
    return (ctx.abar && ctx.abar.pieces || []).filter(function (p) { return p.toLowerCase() === l; })[0] || "";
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

function showOne(x) {
    if (x === undefined || x === null)
        return "(none)";
    if (typeof x !== "object")
        return String(x);
    var label = x.name !== undefined ? x.name : x.id !== undefined ? x.id : undefined;
    if (label !== undefined) {
        var extra = x.command !== undefined && x.command !== null ? [].concat(x.command).join(" ") : x.enabled === false ? "off" : "";
        return String(label) + (extra ? " (" + extra + ")" : "");
    }
    try {
        var j = JSON.stringify(x);
        if (j && j !== "{}")
            return j;
    } catch (e) {}
    return String(x).replace(/^.*::/, "").replace(/\(0x[0-9a-f]+\)$/i, "");
}
function show(v) {
    if (v === undefined || v === null)
        return "(none)";
    if (typeof v === "object" && v.length !== undefined) {
        var parts = [];
        for (var i = 0; i < v.length; i++)
            parts.push(showOne(v[i]));
        return parts.length ? parts.join(", ") : "(empty)";
    }
    if (typeof v === "object")
        return showOne(v);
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

var helpText = "Just type what you want in your own words. Every change shows a preview first: Try it, then Keep or Undo.\n\n" +
    "Pick the look\n" +
    "  bar noctalia · launcher dms · dock off          which shell draws each part\n" +
    "  launcher from SekaiPop · rices · port <rice> · edit rice <rice>   borrow parts of another rice\n" +
    "  scheme dynamic · scheme tokyonight · schemes    colours (dynamic = from your wallpaper)\n" +
    "  walls D:/Wallpapers · skins · skin <Name>       wallpaper folder · your skins\n" +
    "  animations · animations off                     window animations (AetherWM)\n\n" +
    "Shortcuts and launcher commands\n" +
    "  bind Super+D = caelestia dashboard · binds · unbind Super+D\n" +
    "  command add fora = caelestia dashboard · commands · command remove fora\n\n" +
    "Make your own parts\n" +
    "  add a widget · new widget Clock · bar add user:Clock left\n" +
    "  new panel / lock / osd / dashboard / desktop / mod <Name> · edit <Name> · <Name> off · mine\n" +
    "  new panel <Name> like coverflow | pill | session   start from an example (plain by default)\n" +
    "  lock preview <Name>                             see your lock screen safely (nothing locks)\n" +
    "  hotwire >bottom                                 a new panel + a launcher command for it\n" +
    "  paste panel Bottom · kit                        code from your clipboard · building blocks\n\n" +
    "Do it now\n" +
    "  caelestia dashboard · lock · next wallpaper · reload shell\n\n" +
    "Share and back up\n" +
    "  share my rice · share <Name> · import <zip> · undo\n\n" +
    "Gaming\n" +
    "  gamemode add Game.exe · gamemode on · gamemode shell off\n\n" +
    "For tinkerers\n" +
    "  set <key> <value> · get <key> · get bar.*        any setting by its name\n" +
    "  wm general:gaps_in 10 · wm animation windowsIn, 1, 4, default, slide\n" +
    "  ipc · ipc <target> <function> [args] · find <words> · open <page>\n\n" +
    "Commands and shortcuts can: <shell> dashboard (aether, caelestia, dms, noctalia, zenith, serp, end4), launcher, session,\n" +
    "  sidebar, settings, helper, game mode, lock, wallpaper picker, next wallpaper, snip, dnd, play pause, panel <Name>,\n" +
    "  toggle panel <Name>, run <program>, open <url>, set <key> <value>, ipc <target> <function> [args]\n" +
    "Something I can't do? I'll say so and can hand it to claude.ai with your build.";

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
    { id: "end4", re: /\b(end-?4|illogical|ii)\b/, a: { ipc: ["end4:sidebarLeft", "toggle"] }, label: "end-4's left sidebar (it has no dashboard)", need: "end4Bar" }
];
var noDash = { dss: "DarkShadowShell", ryoku: "Ryoku", debian: "Debian GNOME" };
function dashLoaded(d, ctx) { return !d.need || !ctx.loaded || !!ctx.loaded[d.need]; }
function dashFor(t, ctx) {
    if (!/\b(dashboard|dash)\b/.test(t))
        return null;
    for (var i = 0; i < dashboards.length; i++)
        if (dashboards[i].re.test(t)) {
            var d = dashboards[i];
            return { a: d.a, label: d.label, shell: d.id, note: dashLoaded(d, ctx) ? "" : d.label + (d.need === "end4Bar" ? " only opens with end-4's bar (bar end4)." : " only opens while " + d.id + " is loaded (one of its pieces picked in Mix & match).") + " It is not loaded right now, so Run does nothing." };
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
    "Everything Aether's own parts use works too (import qs.services): Colours.palette, Players, Audio, Time, SysInfo (PC name,\n" +
    "  uptime, Windows version), UserExt.runCommand({...}).\n" +
    "CPU / memory / disk: import Caelestia.Services, then  ServiceRef { service: Cpu }  and read Cpu.percentage\n" +
    "  (0-1; same for Memory and Storage). The ServiceRef line keeps the numbers updating while your file is shown.\n" +
    "Saving the file rebuilds it live. A mistake in how the file is written shows the line and column instead of breaking\n" +
    "Aether. A name that does not exist, used while it runs (ReferenceError), only shows in the log: qs log.";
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
var mods = { Super: 1, Ctrl: 1, Alt: 1, Shift: 1 };
var namedKeys = /^(Return|Escape|Space|Tab|Backspace|Delete|Insert|Home|End|PageUp|PageDown|Left|Right|Up|Down|Print|Pause|Minus|Equal|Plus|Comma|Period|Slash|Backslash|Semicolon|Apostrophe|Grave|BracketLeft|BracketRight|F([1-9]|1[0-9]|2[0-4])|XF86\w+|mouse:\d+|mouse_(up|down|left|right))$/i;
function keysProblem(keys) {
    var p = String(keys).split("+");
    for (var i = 0; i < p.length - 1; i++)
        if (!mods[p[i]])
            return "\"" + p[i] + "\" isn't Super, Ctrl, Alt or Shift.";
    var last = p[p.length - 1], glued;
    if (!last || mods[last])
        return "it needs a key after the modifiers, like Super+D.";
    if (/^[A-Z0-9]$/.test(last) || namedKeys.test(last))
        return "";
    if ((glued = last.match(/^(super|win|windows|ctrl|control|alt|shift)\+?(.+)$/i)))
        return "did you mean " + normKeys(p.slice(0, -1).concat([glued[1], glued[2]]).join("+")) + "? Put a + between the keys.";
    return "\"" + last + "\" isn't a key name. Use a letter or number, F1-F24, or Return, Escape, Space, Tab, Left, Right, Up, Down, Home, End ...";
}
function bindPlan(ctx, keys, what) {
    if (!ctx.bindsOk)
        return { kind: "answer", title: "Can't read keybinds.json", text: "I won't overwrite a file I can't read: " + ctx.bindPath, hits: [] };
    keys = normKeys(keys);
    var kp = what === null ? "" : keysProblem(keys);
    if (kp)
        return { kind: "answer", title: "\"" + keys + "\" isn't a shortcut", text: "Not a shortcut: " + kp + "\nLike: bind Super+N = caelestia dashboard", hits: [] };
    var cur = ctx.binds, binds = (cur.binds || []).slice();
    var mine = binds.filter(function (b) { return b.from !== "hyprland" && b.keys && String(b.keys).toLowerCase() === keys.toLowerCase(); });
    var rest = binds.filter(function (b) { return mine.indexOf(b) < 0; });
    var next = JSON.parse(JSON.stringify(cur));
    if (what === null) {
        if (!mine.length)
            return { kind: "answer", title: "No shortcut of yours on " + keys, text: "Built-in ones are changed in Nexus > Shortcuts.", hits: [] };
        next.binds = rest;
        return { kind: "change", title: "Remove " + keys, text: "", changes: [],
                 files: [{ path: ctx.bindPath, label: keys, from: mine[0].description || mine[0].command || mine[0].name || mine[0].dispatch || "?", to: "(none)", text: JSON.stringify(next, null, 2) + "\n" }] };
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
             files: [{ path: ctx.bindPath, label: keys, from: mine.length ? (mine[0].description || mine[0].command || mine[0].name || "?") : "(none)", to: ac.label, text: JSON.stringify(next, null, 2) + "\n" }] };
}

// ---- your files in ~/.config/caelestia/user
var kindWords = [
    { re: /^(whole ?)?bars?$/, k: "bars", use: "Use it with: bar user:NAME. Back to the Aether bar: bar aether." },
    { re: /^(bar ?)?widgets?$/, k: "widgets", use: "Put it on the Aether bar with: bar add user:NAME left. On the Noctalia, DMS, end-4, Zenith or Ryoku bar: noctalia bar add user:NAME (and so on)." },
    { re: /^panels?$/, k: "panels", use: "Open it with: panel NAME, or a command: command add NAME = panel NAME." },
    { re: /^(lock ?screens?|locks?)$/, k: "lock", use: "See it safely with: lock preview NAME (nothing locks). Make it your lock screen design with: lock user:NAME (that only picks the design - it doesn't lock the PC)." },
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

    // ---- borrowed parts: another rice's launcher / notifications / OSD / lock (services/GuestHost.qml)
    var rp = ricePlan(raw, t, ctx);
    if (rp)
        return rp;

    // ---- looks: colour schemes (caelestia scheme set), window animations (hyprland.conf animations {})
    if (/^(colou?r ?schemes?|schemes?|themes?|list (colou?r )?schemes)$/.test(t))
        return { kind: "run", title: "Colour schemes", text: "Opens the scheme picker in the launcher. Or type one here: scheme dynamic (from your wallpaper), scheme tokyonight, scheme gruvbox ...", run: { ipc: ["launcherpick", "scheme"] } };
    if (/\b(colou?rs?|scheme|theme|palette)\b.*\b(from|match(ing)?|follow(s|ing)?|based on|like)\b.*\bwall ?paper\b/.test(t) || /\bwall ?paper\b.*\bcolou?rs?\b/.test(t) || /^(dynamic|auto(matic)?) (colou?rs?|scheme|theme)$/.test(t))
        t = "scheme dynamic", raw = "scheme dynamic";
    if ((m = t.match(/^(?:(?:colou?r ?)?(?:scheme|theme|mode)\s+(?:to\s+)?(dark|light)(?:\s+mode)?|(dark|light)\s+(?:mode|theme))$/)))
        return { kind: "run", title: cap(m[1] || m[2]) + " mode", text: "Same colour scheme, " + (m[1] || m[2]) + " version, on every shell.", run: { exec: ["caelestia", "scheme", "set", "-m", m[1] || m[2]] } };
    if ((m = raw.match(/^(?:colou?r ?)?(?:scheme|theme)\s+(?:to\s+)?([A-Za-z][\w-]*)(?:\s+([A-Za-z][\w-]*))?$/i)) && !/^(add|remove|list|picker)$/i.test(m[1])) {
        var schemeArgs = ["caelestia", "scheme", "set", "-n", m[1].toLowerCase()].concat(m[2] ? ["-f", m[2].toLowerCase()] : []);
        return { kind: "run", title: m[1].toLowerCase() === "dynamic" ? "Colours from your wallpaper" : "Colour scheme: " + m[1] + (m[2] ? " " + m[2] : ""),
                 text: (m[1].toLowerCase() === "dynamic" ? "Every shell takes its colours from the wallpaper (and follows it when it changes). " : "If the name isn't a scheme nothing changes - type schemes to browse them. ") +
                       "Light or dark: Settings > Look. Your previous scheme is one click away in schemes.",
                 run: { exec: schemeArgs } };
    }
    if (/^(window )?animations?( settings)?$/.test(t) || /^(how (do i|can i|to) )?(change|edit|set|tweak) (the )?(window )?animations?$/.test(t)) {
        var anims = [];
        for (var ak in (ctx.wmAll || {}))
            if (/^animations:(animation|bezier):/.test(ak))
                anims.push((ak.split(":")[1]) + " = " + ctx.wmAll[ak]);
        return { kind: "answer", title: "Window animations (AetherWM)", hits: [],
                 text: "On: " + show(ctx.wmGet ? (ctx.wmGet("animations:enabled") || "true") : "true") + "   (animations off · animations on)\n" +
                       (anims.length ? "Yours now:\n  " + anims.join("\n  ") + "\n" : "") +
                       "Change one (Hyprland's own lines, written to hyprland.conf; AetherWM applies them at once):\n" +
                       "  wm animation windows, 1, 4, default, slide        name, on, speed (1 = 100 ms), curve, style\n" +
                       "  wm bezier snappy, 0.2, 1, 0.3, 1                 a curve you can name in animation lines\n" +
                       "  wm animation windowsMove, 1, 3, snappy           window moves and tiling\n" +
                       "AetherWM animates window moves and tiling (windowsMove / windows / global); it reads the others but Windows draws its own open/close." };
    }
    if ((m = t.match(/^(?:window )?animations?\s+(on|off|enable|disable|enabled|disabled)$/)) || (m = t.match(/^(?:turn|switch)\s+(on|off)\s+(?:the\s+)?(?:window )?animations?$/)) || (m = t.match(/^(enable|disable)\s+(?:the\s+)?(?:window )?animations?$/))) {
        var animOn = /^(on|enable|enabled)$/.test(m[1]);
        return { kind: "change", title: "Window animations " + (animOn ? "on" : "off"), text: "Written to your hyprland.conf (animations { enabled }); AetherWM applies it now.", changes: [],
                 wm: [{ key: "animations:enabled", from: ctx.wmGet ? ctx.wmGet("animations:enabled") : "", to: animOn ? "true" : "false", label: "Window animations" }] };
    }
    if ((m = raw.match(/^(?:wm\s+|hypr(?:land)?\s+)?(animation|bezier)\s*(?:=|:)?\s*([A-Za-z][\w.-]*)\s*(?:,\s*(.+))?$/i)) && (m[3] || /^(wm|hypr)/i.test(raw))) {
        var akind = m[1].toLowerCase(), akey = "animations:" + akind + ":" + m[2], acur = ctx.wmGet ? ctx.wmGet(akey) : "";
        if (!m[3])
            return { kind: "answer", title: akind + " " + m[2], text: acur ? akind + " = " + acur : "Not set in your hyprland.conf yet. Like: wm " + akind + " " + m[2] + (akind === "bezier" ? ", 0.2, 1, 0.3, 1" : ", 1, 4, default, slide"), hits: [] };
        var aval = m[2] + ", " + m[3].split(",").map(function (x) { return x.trim(); }).join(", ");
        var abad = akind === "bezier" ? (aval.split(",").slice(1).length !== 4 || aval.split(",").slice(1).some(function (x) { return isNaN(parseFloat(x)); }) ? "A bezier is a name and four numbers: wm bezier snappy, 0.2, 1, 0.3, 1" : "")
                                      : (!/^(0|1|true|false)$/.test(aval.split(",")[1].trim()) ? "The second field is on (1) or off (0): wm animation " + m[2] + ", 1, 4, default, slide" : "");
        if (abad)
            return { kind: "answer", title: "That " + akind + " line isn't right", text: abad, hits: [] };
        return { kind: "change", title: "AetherWM " + akind + " " + m[2], text: "Writes \"" + akind + " = " + aval + "\" into animations { } in your hyprland.conf; AetherWM applies it now.", changes: [],
                 wm: [{ key: akey, from: acur, to: aval, label: akind + " " + m[2] }] };
    }

    // ---- skins: a folder with style.json plus one setting
    if (/^(skins?|my skins|list skins|what skins?( are there)?|how do (i|skins) (make|work)( a)? skins?)$/.test(t))
        return { kind: "answer", title: "Skins", hits: [],
                 text: "Yours: " + ((ctx.skins || []).join(", ") || "(none yet)") + (ctx.keys.aetherSkin ? "   (using " + ctx.keys.aetherSkin + ")" : "") + "\n" +
                       "Put one on: skin <Name> · take it off: skin off\n" +
                       "Make one: a folder " + ctx.userDir + "/skins/<Name> with a style.json of colours (copy the example in that folder), then skin <Name>. No code needed." };

    // ---- share the whole rice (vs share <one part> below)
    if (/^(share|send|export|back ?up|save)\s+(my\s+|the\s+|this\s+)?(whole\s+|full\s+|entire\s+)?(rice|setup|build|config|desktop|look|everything|theme|aether)\b/.test(t))
        return { kind: "export", title: "Share your rice", text: "Makes one zip of your whole rice: every shell and part you picked, your settings (secrets removed), your own widgets, panels and skins, and the shell files you changed. A friend imports it with: import <the zip> (they get a preview and undo). Just one part: share <Name>." };

    // ---- lock screen preview: an ordinary window, never the real lock
    if ((m = raw.match(/^(?:show\s+|see\s+|test\s+|try\s+)?(?:(?:a|my|the)\s+)?(?:lock ?screen|lock)\s+preview(?:\s+(?:of\s+)?(?:user:)?([A-Za-z0-9][\w-]*))?$/i)) || (m = raw.match(/^preview\s+(?:(?:a|my|the)\s+)?(?:lock ?screen|lock)(?:\s+(?:user:)?([A-Za-z0-9][\w-]*))?$/i))) {
        var locks = (ctx.user && ctx.user.lock || []).map(function (f) { return f.name; });
        var lname = m[1] || (String(ctx.keys.mixLock || "").indexOf("user:") === 0 ? String(ctx.keys.mixLock).slice(5) : "");
        if (!lname)
            return { kind: "answer", title: "Which lock screen?", text: locks.length ? "Yours: " + locks.join(", ") + ". Type: lock preview " + locks[0] : "Previews work for your own lock designs. Make one: new lock MyLock, then lock preview MyLock.", hits: [] };
        var lhit = locks.filter(function (n) { return n.toLowerCase() === lname.toLowerCase(); })[0];
        if (!lhit)
            return { kind: "answer", title: "No lock design " + lname, text: "Yours: " + (locks.join(", ") || "(none)") + ". Make one: new lock " + cap(lname), hits: [] };
        return { kind: "run", title: "Preview lock screen " + lhit, text: "Shows " + lhit + " in an ordinary window: the PC is NOT locked and no password or PIN is checked. Typing fills the dots. Esc or Close preview ends it.", run: { ipc: ["lockpreview", "open", lhit] } };
    }

    // ---- "add a widget": the two steps, in words
    if (/^(add|make|create|new|put)\s+(a\s+|my\s+|some\s+)?(own\s+|custom\s+)?widgets?(\s+(to|on)\s+(the\s+|my\s+)?bar)?$/.test(t) || /^how (do i|can i|to) (add|make) (a\s+)?(custom\s+)?widgets?/.test(t)) {
        var wl = (ctx.user && ctx.user.widgets || []).map(function (f) { return f.name; });
        return { kind: "answer", title: "Add a widget", hits: [],
                 text: "1. new widget Clock   makes widgets/Clock.qml from an example and opens it (saving reloads it live)\n" +
                       "2. bar add user:Clock left   puts it on the Aether bar (left, middle or right)\n" +
                       "   noctalia bar add user:Clock · dms bar add user:Clock · end4 / zenith / ryoku the same   on those bars\n" +
                       "Desktop widgets instead: new desktop <Name>.  Aether's own bar widgets: Settings > Bar." +
                       (wl.length ? "\nYours already: " + wl.join(", ") : "") };
    }

    // ---- your widget on another shell's bar: "noctalia bar add user:Clock" (barPieces / ryokuPieces)
    if ((m = raw.match(/^(noctalia|dms|dank|end-?4|ii|zenith|ryoku|caelestia)(?:'s)?\s+bar\s+(add|remove|take off)\s+(?:user:)?((?:(?:dms|noctalia|zenith|end4|aether):)?[A-Za-z0-9][\w-]*)$/i))) {
        var bsh = m[1].toLowerCase().replace(/^dank$/, "dms").replace(/^(end-?4|ii)$/, "end4"), badd = m[2].toLowerCase() === "add";
        var bw = (ctx.user && ctx.user.widgets || []).filter(function (f) { return f.name.toLowerCase() === m[3].toLowerCase(); })[0];
        // any shell's widget: "noctalia bar add dms:CpuMonitor"
        var bp = m[3].indexOf(":") > 0 ? pieceId(ctx, m[3]) : "";
        if (badd && m[3].indexOf(":") > 0 && !bp)
            return { kind: "answer", title: "No widget " + m[3], text: "There are: " + ctx.abar.pieces.join(", "), hits: [] };
        if (badd && !bw && !bp)
            return { kind: "answer", title: "No widget " + m[3], text: "Make it first: new widget " + cap(m[3]) + ". Yours: " + ((ctx.user && ctx.user.widgets || []).map(function (f) { return f.name; }).join(", ") || "(none)"), hits: [] };
        var bid = bp || (m[3].indexOf(":") > 0 ? m[3] : "user:" + (bw ? bw.name : m[3]));
        if (bsh === "caelestia")
            return { kind: "answer", title: "Caelestia's bar", hits: [], canAsk: false,
                     text: "Caelestia's bar keeps its own list: Settings > Panels > Bar (or its shell.json, bar > entries: { \"id\": \"" + bid + "\", \"enabled\": true }). The Aether, Noctalia, DMS, end-4, Zenith and Ryoku bars take it from here: bar add " + bid + " · noctalia bar add " + bid };
        var bkey = bsh === "ryoku" ? "ryokuPieces" : "barPieces", bcur = [].concat(ctx.keys[bkey] || []);
        var bhas = bcur.map(function (x) { return String(x).toLowerCase(); }).indexOf(bid.toLowerCase()) >= 0;
        if (badd && bhas)
            return { kind: "answer", title: bid + " is already there", text: "On the " + shellName(ctx, bsh) + " bar's extra widgets: " + bcur.join(", "), hits: [] };
        if (!badd && !bhas)
            return { kind: "answer", title: bid + " isn't there", text: "Extra widgets now: " + (bcur.join(", ") || "(none)"), hits: [] };
        var bnext = badd ? bcur.concat([bid]) : bcur.filter(function (x) { return String(x).toLowerCase() !== bid.toLowerCase(); });
        var bnote = ctx.keys.mixBar === bsh ? "" : " The bar in use now is " + shellName(ctx, ctx.keys.mixBar || "caelestia") + ": type bar " + bsh + " to see it.";
        return { kind: "change", title: shellName(ctx, bsh) + " bar: " + (badd ? "add " : "remove ") + bid, changes: [change(ctx, bkey, bnext, bsh === "ryoku" ? "Ryoku bar widgets" : "Extra widgets (Noctalia, DMS, end-4, Zenith bars)")],
                 text: (bsh === "ryoku" ? "Shown in a small strip on Ryoku's bar." : "The Noctalia, DMS, end-4 and Zenith bars share this list (at their right end).") + bnote };
    }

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
        return { kind: "export", title: "Export your build", text: "Makes a small zip with build.md (every shell, part, game and file you changed), your settings with secrets removed, your own parts (user/), the shell files you changed, and SKILL.md that tells an AI how to help with it." };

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

    // a widget on the Aether bar (yours or Aether's own): bar add user:Clock [left|middle|right] · bar remove clock
    if ((m = raw.match(/^bar\s+(add|remove|take off)\s+((?:user|dms|noctalia|zenith|end4|aether):[A-Za-z0-9][\w-]*|[a-z]+)(?:\s+(?:on\s+|to\s+|at\s+)?(?:the\s+)?(left|middle|center|right|start|end))?$/i)) && ctx.abar) {
        var addW = m[1].toLowerCase() === "add", wid = m[2], zn = ({ left: "start", start: "start", middle: "center", center: "center" })[String(m[3] || "").toLowerCase()] || "end";
        wid = wid.replace(/^aether:/i, "");
        if (/^(dms|noctalia|zenith|end4):/i.test(wid)) {
            var gp = pieceId(ctx, wid);
            if (addW && !gp)
                return { kind: "answer", title: "No widget " + wid, text: "There are: " + ctx.abar.pieces.filter(function (p) { return p.indexOf(wid.split(":")[0].toLowerCase() + ":") === 0; }).join(", "), hits: [] };
            wid = gp || wid;
        } else if (/^user:/i.test(wid)) {
            var uw = (ctx.user && ctx.user.widgets || []).filter(function (f) { return f.name.toLowerCase() === wid.slice(5).toLowerCase(); });
            if (addW && !uw.length)
                return { kind: "answer", title: "No widget " + wid.slice(5), text: "Make it first: new widget " + wid.slice(5) + ". Yours: " + ((ctx.user && ctx.user.widgets || []).map(function (f) { return f.name; }).join(", ") || "(none)"), hits: [] };
            wid = "user:" + (uw.length ? uw[0].name : wid.slice(5));
        } else if (ctx.abar.ids.indexOf(wid.toLowerCase()) < 0)
            return { kind: "answer", title: "No bar widget " + wid, text: "The Aether bar has: " + ctx.abar.ids.join(", ") + ", yours as user:<Name>, and every other shell's: " + ctx.abar.pieces.filter(function (p) { return p.indexOf("aether:") !== 0; }).join(", "), hits: [] };
        else
            wid = wid.toLowerCase();
        var rows = { start: "left", center: "middle", end: "right" }, inZ = ["start", "center", "end"].filter(function (z) { return ctx.abar[z].indexOf(wid) >= 0; });
        var note = ctx.abar.inUse ? "" : "The Aether bar isn't the bar in use: type bar aether to see it. ";
        if (addW) {
            if (inZ.length && wid !== "spacer")
                return { kind: "answer", title: wid + " is already on the bar", text: "On the " + rows[inZ[0]] + ". To move it: bar remove " + wid + ", then bar add " + wid + " " + (zn === "end" ? "left" : "right") + ".", hits: [] };
            return { kind: "change", title: "Bar: add " + wid, text: note + "Saved in aether-bar.json; Settings > Bar moves it.", changes: [],
                     abar: [{ zone: zn, from: ctx.abar[zn], to: ctx.abar[zn].concat([wid]), label: "Bar, " + rows[zn] }] };
        }
        if (!inZ.length)
            return { kind: "answer", title: wid + " isn't on the bar", text: "On it now: " + ctx.abar.start.concat(ctx.abar.center, ctx.abar.end).join(", "), hits: [] };
        return { kind: "change", title: "Bar: remove " + wid, text: note, changes: [],
                 abar: inZ.map(function (z) { return { zone: z, from: ctx.abar[z], to: ctx.abar[z].filter(function (x) { return x !== wid; }), label: "Bar, " + rows[z] }; }) };
    }

    // your files: new / edit / on / off / mine
    if (/^(mine|my (files|stuff|things)|list (my )?(files|widgets|panels|mods)|what have i (made|got))$/.test(t))
        return { kind: "answer", title: "Your own parts", text: mine(ctx) + "\n\nFolder: " + ctx.userDir, hits: [] };
    // "new panel Foo like coverflow": start from one of Aether's examples instead of the plain starter
    var likeM = raw.match(/^(.+?)\s+(?:like|from|as)\s+(?:the\s+)?([A-Za-z0-9][\w-]*)$/i), likeName = "", rawN = raw;
    if (likeM && /^(?:new|make|create)\s/i.test(likeM[1])) {
        rawN = likeM[1];
        likeName = likeM[2].toLowerCase();
    }
    if ((m = rawN.match(/^(?:new|make|create)\s+(?:a\s+)?(.+?)\s+(?:called\s+|named\s+)?([A-Za-z0-9][\w-]*)$/i)) && kindOf(m[1])) {
        var kw = kindOf(m[1]), nm = m[2].charAt(0).toUpperCase() + m[2].slice(1);
        if (findUser(ctx, nm).length)
            return { kind: "answer", title: nm + " already exists", text: "Type: edit " + nm, hits: [] };
        var exs = (ctx.templateList && ctx.templateList[kw.k]) || [];
        var exName = function (p) { return String(p).replace(/^.*[\\/]/, "").replace(/\.qml$/i, "").replace(/^_/, ""); };
        if (likeName) {
            var pick = exs.filter(function (p) { var e = exName(p).toLowerCase(); return e === likeName || e === "aether" + likeName || e.indexOf(likeName) >= 0; })[0];
            if (!pick)
                return { kind: "answer", title: "No " + kw.k.replace(/s$/, "") + " example called " + likeName, text: exs.length ? "Examples: " + exs.map(exName).join(", ") + "\nOr leave it out for a plain one: new " + kw.k.replace(/s$/, "") + " " + nm : "There are no examples for this kind - leave it out: new " + kw.k.replace(/s$/, "") + " " + nm, hits: [] };
            return { kind: "change", title: "New " + kw.k.replace(/s$/, "") + " " + nm + " (like " + exName(pick) + ")", text: "A copy of Aether's " + exName(pick) + " example, opened in your editor. Saving it reloads it live. " + kw.use.replace(/NAME/g, nm), changes: [],
                     files: [{ path: ctx.userDir + "/" + kw.k + "/" + nm + ".qml", label: kw.k + "/" + nm + ".qml", from: "(none)", to: "new file", copyFrom: pick, edit: true }] };
        }
        if (kw.k === "panels" && ctx.starter) {
            var others = exs.length ? " Want an example instead? new panel " + nm + " like " + exs.map(exName).map(function (e) { return e.replace(/^Aether/, "").toLowerCase(); }).join(" | ") : "";
            return { kind: "change", title: "New panel " + nm, text: "A plain panel (a title and a line of text) opened in your editor - the list at the top of the file shows the parts you can add. Saving it reloads it live. " + kw.use.replace(/NAME/g, nm) + others, changes: [],
                     files: [{ path: ctx.userDir + "/panels/" + nm + ".qml", label: "panels/" + nm + ".qml", from: "(none)", to: "new plain panel", edit: true,
                               text: String(ctx.starter).replace(/__NAME__/g, nm).replace(/__POSITION__/g, "center") }] };
        }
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
        if (!sk2 && !ctx.keys.aetherSkin)
            return { kind: "answer", title: "No skin is on", text: "Yours: " + ((ctx.skins || []).join(", ") || "(none)") + ". Put one on with: skin <Name>", hits: [] };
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
    if ((m = t.match(/^(toggle|open|show|close|hide|do|run)\s+(?:the\s+|my\s+)?(.+)$/)) || (m = t.match(/^()(lock|lock the screen|next wallpaper|random wallpaper|snip|screenshot|dnd|play ?pause)$/)) ||
        (m = t.match(/^()((?:aether|caelestia|dms|dank|noctalia|zenith|serp|serpantinum|end-?4|ii)(?:'s)? (?:dashboard|dash|control center))$/))) {
        var nowA = action(m[2].replace(/\bcontrol center\b/, "dashboard"), ctx);
        if (nowA && nowA.question)
            return { kind: "answer", title: "Which dashboard?", text: nowA.question, hits: [] };
        if (nowA && !nowA.a.set && !nowA.a.exec && (!/^(open|show)$/.test(m[1]) || (nowA.a.ipc && nowA.a.ipc[0] !== "aether") || nowA.a.panel || nowA.shell))
            return { kind: "run", title: nowA.label, text: (nowA.note ? nowA.note + " " : "") + "To keep it on a key: bind Super+<key> = " + m[2] + ". As a launcher command: command add <name> = " + m[2], run: nowA.a };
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
        "Please give me an Aether pack zip (aether-pack.json plus user/ for my own parts or files/, as SKILL.md describes) that I can import with " +
        "\">aether import <zip>\". Keep my own changes from patches/ and user/, and tell me what you are unsure of.";
}

// ---- borrowed parts (services/GuestHost.qml): any rice in ~/.config/quickshell/<name> can lend its launcher,
// notifications, OSD or lock. It runs hidden as a second instance and shows only what it opens later.
var borrowParts = { launcher: "mixLauncher", notifs: "mixNotifs", osd: "mixOsd", lock: "mixLock" };
var borrowWords = [
    { re: /\b(launcher|app ?launcher|spotlight|app menu|start menu|search)\b/, part: "launcher" },
    { re: /\b(notifications?|notifs?|toasts?|pop-?ups?)\b/, part: "notifs" },
    { re: /\b(osd|volume( pop-?up)?|brightness( pop-?up)?)\b/, part: "osd" },
    { re: /\b(lock ?screen|lock)\b/, part: "lock" }
];

function riceNamed(ctx, word) {
    var w = String(word || "").toLowerCase().replace(/^config:/, "").replace(/'s$/, "");
    var list = ctx.rices || [];
    for (var i = 0; i < list.length; i++)
        if (list[i].toLowerCase() === w || list[i].toLowerCase().replace(/[-_ ]/g, "") === w.replace(/[-_ ]/g, ""))
            return list[i];
    return "";
}

function partsStarter(name, ctx) {
    var found = (ctx.riceIpc || {})[name] || {};
    var parts = {};
    for (var p in borrowParts)
        if (found[p])
            parts[p] = { ipc: found[p] };
    if (!parts.launcher)
        parts.launcher = { ipc: ["launcher", "toggle"] };
    return JSON.stringify({
        "_help": "Aether borrows parts of this rice: it runs it hidden and shows only what it opens later. ipc = [target, function, args...] as in `qs ipc call` (see: qs ipc -p <this rice>/shell.qml show). settle = seconds its always-on windows (bar, dock, wallpaper) get to show before they are hidden. keep = window titles never hidden.",
        parts: parts, settle: 8, keep: []
    }, null, 4) + "\n";
}

function ricePlan(raw, t, ctx) {
    var m, list = ctx.rices || [];
    var listText = list.length ? list.join(", ") : "(none: put a rice in ~/.config/quickshell/<name> with its shell.qml)";
    if (/^(rices|my rices|other rices|configs|list rices|borrow|what can i borrow\??|which rices\??)$/.test(t))
        return { kind: "answer", title: "Rices that can lend parts", hits: [],
                 text: "Installed: " + listText + "\n\nBorrow a part (the rice runs hidden; only that part shows):\n" +
                       "  launcher from <rice> · notifications from <rice> · osd from <rice> · lock from <rice>\n" +
                       "  launcher back to aether   (or: launcher caelestia)\n\n" +
                       "Port a rice / tell Aether how to open its parts: port <rice> (writes <rice>/.aether/parts.json)\n" +
                       "Edit a rice's own QML (its dock, bar...): edit rice <rice> (opens its folder; saved files reload by themselves)" };

    // "port SekaiPop", "edit SekaiPop parts", "parts.json for SekaiPop"
    if ((m = raw.match(/^(?:port|set ?up|setup)\s+(?:the\s+)?(?:rice\s+)?(\S+)$/i)) || (m = raw.match(/^edit\s+(\S+?)(?:'s)?\s+parts(?:\.json)?$/i)) ||
        (m = raw.match(/^parts(?:\.json)?\s+(?:for|of)\s+(\S+)$/i))) {
        var pn = riceNamed(ctx, m[1]);
        if (!pn)
            return { kind: "answer", title: "No rice called " + m[1], text: "Installed rices: " + listText, hits: [] };
        var have = (ctx.riceParts || {})[pn];
        return { kind: "change", title: (have ? "Edit " : "Port ") + pn + ": .aether/parts.json",
                 text: "Says how Aether opens " + pn + "'s parts (launcher, notifications, OSD, lock) when you borrow them. " +
                       (have ? "Opens the file you have." : "Starts from what " + pn + " answers on `qs ipc show` (when it has run once here), else a guess.") +
                       " Then: launcher from " + pn + ".", changes: [],
                 files: [{ path: ctx.riceBase + "/" + pn + "/.aether/parts.json", label: pn + "/.aether/parts.json", from: have ? "yours" : "(none)", to: have ? "yours" : "starter", edit: true, text: have || partsStarter(pn, ctx) }] };
    }

    // "edit rice SekaiPop", "open SekaiPop's folder", "edit SekaiPop dock"
    if ((m = raw.match(/^(?:edit|open|change)\s+(?:the\s+)?rice\s+(\S+)/i)) || (m = raw.match(/^(?:edit|open)\s+(\S+?)(?:'s)?\s+(?:folder|files|qml|config|dock|bar|launcher)$/i))) {
        var en = riceNamed(ctx, m[1]);
        if (en)
            return { kind: "run", title: "Open the rice " + en, text: "Opens " + ctx.riceBase + "/" + en + " - its QML files (dock, bar, launcher...) are yours to edit; a saved file reloads that rice by itself. Its parts Aether borrows: port " + en + ".", run: { exec: ["explorer.exe", String(ctx.riceBase + "/" + en).replace(/\//g, "\\")] } };
    }

    // "launcher from SekaiPop", "use SekaiPop's notifications", "borrow the lock from x", "notifications config:x"
    var part = "", rice = "", rest = t;
    for (var i = 0; i < borrowWords.length && !part; i++)
        if (borrowWords[i].re.test(rest)) {
            part = borrowWords[i].part;
            rest = rest.replace(borrowWords[i].re, " ");
        }
    if (!part)
        return null;
    var ws = rest.replace(/[^\w:\-' ]/g, " ").split(/\s+/).filter(function (w) { return w; });
    for (var j = 0; j < ws.length && !rice; j++)
        rice = riceNamed(ctx, ws[j]);
    if (!rice)
        return null;
    var filler = { use: 1, using: 1, borrow: 1, from: 1, the: 1, take: 1, get: 1, my: 1, s: 1, want: 1, give: 1, me: 1, please: 1, set: 1, to: 1, make: 1, put: 1, config: 1, rice: 1, as: 1, of: 1, i: 1, show: 1, bring: 1, into: 1, in: 1, aether: 1 };
    var left = ws.filter(function (w) { return !filler[w.replace(/'s$/, "")] && riceNamed(ctx, w) !== rice; });
    if (left.length)
        return null;
    var key = borrowParts[part];
    var note = "";
    var found = ((ctx.riceIpc || {})[rice] || {})[part];
    var declared = (ctx.riceParts || {})[rice] && /"ipc"/.test(ctx.riceParts[rice]);
    if ((part === "launcher" || part === "lock") && !found && !declared)
        note = "\nAether finds how to open it once " + rice + " runs (qs ipc show). If the key does nothing: port " + rice + " and fill in its ipc.";
    return { kind: "change", title: ({ launcher: "Launcher", notifs: "Notifications", osd: "OSD", lock: "Lock screen" })[part] + " from " + rice,
             text: rice + " runs hidden next to Aether: its bar, dock and wallpaper are hidden and only its " + part + " shows." + note,
             changes: [change(ctx, key, "config:" + rice, ({ launcher: "Launcher", notifs: "Notifications", osd: "OSD", lock: "Lock screen" })[part])] };
}
