// Aether radial menu - menu themes (AGPL-3.0-or-later, part of the Aether shell).
// Kando's menu themes (https://github.com/kando-menu/kando, assets/menu-themes), redrawn in QML. Kando's themes are
// CSS on a web page; this keeps what each one looks like (sizes, shapes, colours, how it reacts to the pointer) and
// takes the same colour names, so the colours someone set in Kando - its config.json "menuThemeColors", or a preset -
// come out the same here. Themes by Simon Schneegans (CC0-1.0) and Purity by Luctarie (CC-BY-4.0).
//   style   how items are drawn: orb (Aether's glass) | disc (Default) | clean (Clean Circle) | neon (Neon Lights)
//           | purity (Purity) | labels (Rainbow Labels)
//   center / child / grand   sizes in px, distance / grandDistance where children and grandchildren sit,
//   hoverScale + wave (+ wavePow)  the hovered item's size, and how much the others grow by how near they point
// A theme Kando has that is not here (one the user installed in %APPDATA%/kando/menu-themes) is read for its name
// and colours and drawn with the built-in style its colour names fit best (see adopt()).
.pragma library

const THEMES = {
    "aether": {
        name: "Aether glass", author: "Aether", license: "AGPL-3.0-or-later",
        style: "orb", center: 92, child: 58, grand: 5, distance: 0, grandDistance: 7,
        hoverScale: 1.24, waveBase: 1.1, wave: 0.14, wavePow: 0.6, wedges: true, centerText: true,
        colors: {}, presets: {}
    },
    "default": {
        name: "Default", author: "Simon Schneegans", license: "CC0-1.0",
        style: "disc", center: 100, child: 50, grand: 15, distance: 100, grandDistance: 25, connector: 10,
        hoverScale: 1.15, wave: 0.15, wavePow: 0.25, wedges: true, centerText: true,
        colors: {
            "background-color": "rgb(255, 255, 255)",
            "text-color": "rgb(60, 60, 60)",
            "border-color": "rgb(109, 109, 109)",
            "hover-color": "rgb(255, 200, 200)",
            "wedge-highlight-color": "rgba(0, 0, 0, 0.1)",
            "wedge-color": "rgba(0, 0, 0, 0.2)"
        },
        presets: {
            "Blue Glass": {
                "background-color": "rgb(60 67 107 / 0.81)", "text-color": "rgb(255 255 255)",
                "border-color": "rgb(82 64 87 / 0)", "hover-color": "rgb(60 67 107 / 0.52)",
                "wedge-highlight-color": "rgb(45 93 168 / 0.07)", "wedge-color": "rgb(0 0 0 / 0)"
            },
            "Dark Night": {
                "background-color": "rgb(36 39 47)", "text-color": "rgb(255 255 255)", "border-color": "rgb(82 64 87)",
                "hover-color": "rgb(62 21 39)", "wedge-highlight-color": "rgb(245 0 0 / 0)", "wedge-color": "rgb(0 0 0 / 0.2)"
            }
        }
    },
    "clean-circle": {
        name: "Clean Circle", author: "Simon Schneegans", license: "CC0-1.0",
        style: "clean", center: 100, child: 60, submenu: 50, grand: 15, distance: 100, grandDistance: 25, connector: 10,
        hoverScale: 1.2, wave: 0.1, wavePow: 0.2, wedges: false, centerText: true,
        colors: {
            "action-icon-color": "rgba(255, 200, 225, 1)",
            "submenu-icon-color": "#333",
            "text-color": "#222",
            "background-color": "#fff"
        },
        presets: {
            "Cotton Candy": {
                "action-icon-color": "rgb(255 255 255)", "submenu-icon-color": "rgb(138 43 111)",
                "text-color": "rgb(62 21 39)", "background-color": "rgb(255 217 249)"
            },
            "Dark and Cozy": {
                "action-icon-color": "rgb(255 210 210)", "submenu-icon-color": "rgb(255 210 210)",
                "text-color": "rgb(255 255 255)", "background-color": "rgb(30 20 23)"
            }
        }
    },
    "neon-lights": {
        name: "Neon Lights", author: "Simon Schneegans", license: "CC0-1.0",
        style: "neon", center: 100, child: 50, grand: 15, distance: 100, grandDistance: 16, connector: 5,
        hoverScale: 1.5, wave: 0.5, wavePow: 0.25, wedges: true, separators: true, centerText: true,
        colors: {
            "glow-color": "rgba(255, 140, 210, 0.75)",
            "connector-color": "rgba(255, 200, 255, 0.75)",
            "separator-color": "rgba(255, 255, 255, 0.2)",
            "wedge-color": "rgba(255, 140, 210, 0.1)"
        },
        presets: {
            "Blue Glow": {
                "glow-color": "rgb(82 73 255)", "connector-color": "rgb(207 199 255 / 0.75)",
                "separator-color": "rgb(255 255 255 / 0.2)", "wedge-color": "rgb(140 142 255 / 0.1)"
            },
            "Green Glow": {
                "glow-color": "rgb(84 255 74)", "connector-color": "rgb(199 255 201 / 0.75)",
                "separator-color": "rgb(255 255 255 / 0.2)", "wedge-color": "rgb(140 255 162 / 0.1)"
            }
        }
    },
    "purity": {
        name: "Purity", author: "Luctarie", license: "CC-BY-4.0",
        style: "purity", center: 110, child: 40, grand: 0, distance: 110, grandDistance: 0,
        ringInner: 78, ringOuter: 142, hoverScale: 1.18, wave: 0.0, wavePow: 1, wedges: true, separators: true, centerText: true,
        colors: {
            "text-color": "rgb(255 255 255 / 0.9)",
            "icon-color": "rgb(255 255 255 / 0.9)",
            "icon-hover-color": "rgb(255 255 255 / 1.0)",
            "ring-color": "rgb(13 13 13 / 0.86)",
            "inner-circle": "rgba(255, 255, 255, 0.4)",
            "wedge-color": "rgb(132 0 255 / 0.50)",
            "sector-color-submenu": "rgb(103 0 237 / 0.82)",
            "sector-color-action": "rgb(198 118 255 / 0.82)",
            "background-main": "rgb(0 0 0 / 0)",
            "background-secondary": "rgb(0 0 0 / 0.85)"
        },
        presets: {
            "Electric": {
                "text-color": "rgb(255 255 255 / 0.9)", "icon-color": "rgb(0 15 34 / 0.8)", "icon-hover-color": "rgb(211 236 255)",
                "ring-color": "rgb(232 232 232 / 0.51)", "inner-circle": "rgb(98 168 255 / 0.74)", "wedge-color": "rgb(135 200 255 / 0.77)",
                "sector-color-submenu": "rgb(59 150 230 / 0.82)", "sector-color-action": "rgb(136 164 255 / 0.82)",
                "background-main": "rgb(0 0 0 / 0.41)", "background-secondary": "rgb(0 0 0 / 0.82)"
            },
            "Orange": {
                "text-color": "rgb(255 255 255 / 0.9)", "icon-color": "rgb(224 224 224 / 0.8)", "icon-hover-color": "rgb(255 255 255 / 1.0)",
                "ring-color": "rgb(0 0 0 / 0.34)", "inner-circle": "rgba(255, 255, 255, 0.4)", "wedge-color": "rgb(221 93 29 / 0.65)",
                "sector-color-submenu": "rgb(189 58 4 / 0.88)", "sector-color-action": "rgb(214 137 14 / 0.82)",
                "background-main": "rgb(0 0 0 / 0.31)", "background-secondary": "rgb(0 0 0 / 0.59)"
            },
            "Pink": {
                "text-color": "rgb(255 255 255 / 0.9)", "icon-color": "rgb(255 255 255)", "icon-hover-color": "rgb(255 255 255)",
                "ring-color": "rgb(255 161 209 / 0.73)", "inner-circle": "rgba(255, 255, 255, 0.4)", "wedge-color": "rgb(255 54 211 / 0.47)",
                "sector-color-submenu": "rgb(254 222 255 / 0.55)", "sector-color-action": "rgb(255 139 220)",
                "background-main": "rgb(255 255 255 / 0.19)", "background-secondary": "rgb(255 138 202 / 0.41)"
            }
        }
    },
    "rainbow-labels": {
        name: "Rainbow Labels", author: "Simon Schneegans", license: "CC0-1.0",
        style: "labels", center: 80, child: 40, grand: 15, distance: 80, grandDistance: 16, connector: 10,
        hoverScale: 1.12, wave: 0.0, wavePow: 1, wedges: false, centerText: false,
        colors: {
            "icon-color": "#333",
            "label-background-color": "#333",
            "label-color": "#ddd"
        },
        presets: {
            "Bright Prism": { "icon-color": "rgb(56 56 56)", "label-background-color": "rgb(255 255 255)", "label-color": "rgb(36 36 36)" }
        }
    }
};

const ORDER = ["aether", "default", "clean-circle", "neon-lights", "purity", "rainbow-labels"];

function list() {
    return ORDER.map(id => ({ id: id, name: THEMES[id].name, author: THEMES[id].author, presets: Object.keys(THEMES[id].presets) }));
}

// ---- CSS colours: #rgb #rgba #rrggbb #rrggbbaa, rgb()/rgba() with commas or spaces and "/ alpha", hsl(), names ----
function clamp01(v) { return Math.max(0, Math.min(1, v)); }
function num(s, scale) {
    s = String(s).trim();
    if (s.endsWith("%")) return clamp01(parseFloat(s) / 100);
    return clamp01(parseFloat(s) / scale);
}
function hslToRgb(h, s, l) {
    h = ((h % 360) + 360) % 360 / 360;
    if (s === 0) return [l, l, l];
    const q = l < 0.5 ? l * (1 + s) : l + s - l * s, p = 2 * l - q;
    const f = t => {
        if (t < 0) t += 1;
        if (t > 1) t -= 1;
        if (t < 1 / 6) return p + (q - p) * 6 * t;
        if (t < 1 / 2) return q;
        if (t < 2 / 3) return p + (q - p) * (2 / 3 - t) * 6;
        return p;
    };
    return [f(h + 1 / 3), f(h), f(h - 1 / 3)];
}
const NAMED = { transparent: [0, 0, 0, 0], white: [1, 1, 1, 1], black: [0, 0, 0, 1] };
// -> { r, g, b, a } in 0..1, or null
function parseColor(css) {
    const s = String(css || "").trim().toLowerCase();
    if (!s) return null;
    if (NAMED[s]) { const n = NAMED[s]; return { r: n[0], g: n[1], b: n[2], a: n[3] }; }
    if (s[0] === "#") {
        let h = s.slice(1);
        if (h.length === 3 || h.length === 4) h = h.split("").map(c => c + c).join("");
        if (h.length !== 6 && h.length !== 8) return null;
        const v = i => parseInt(h.substr(i, 2), 16) / 255;
        return { r: v(0), g: v(2), b: v(4), a: h.length === 8 ? v(6) : 1 };
    }
    const m = /^(rgba?|hsla?)\((.*)\)$/.exec(s);
    if (!m) return null;
    let body = m[2], alpha = 1;
    const slash = body.indexOf("/");
    if (slash >= 0) { alpha = num(body.slice(slash + 1), 1); body = body.slice(0, slash); }
    const parts = body.split(/[\s,]+/).filter(p => p);
    if (parts.length === 4) alpha = num(parts[3], 1);
    if (parts.length < 3) return null;
    if (m[1].startsWith("rgb"))
        return { r: num(parts[0], 255), g: num(parts[1], 255), b: num(parts[2], 255), a: alpha };
    const rgb = hslToRgb(parseFloat(parts[0]), num(parts[1], 100), num(parts[2], 100));
    return { r: rgb[0], g: rgb[1], b: rgb[2], a: alpha };
}
function toColor(css, fallback) {
    const c = parseColor(css);
    return c ? Qt.rgba(c.r, c.g, c.b, c.a) : fallback;
}

// ---- JSON5 as Kando's theme.json5 files use it: comments, bare keys, single quotes, trailing commas ----
function parseJson5(text) {
    let out = "", i = 0;
    const s = String(text || "");
    while (i < s.length) {
        const c = s[i];
        if (c === "/" && s[i + 1] === "/") { while (i < s.length && s[i] !== "\n") i++; continue; }
        if (c === "/" && s[i + 1] === "*") { i = s.indexOf("*/", i + 2); i = i < 0 ? s.length : i + 2; continue; }
        if (c === "'" || c === '"') {
            let j = i + 1, str = "";
            while (j < s.length && s[j] !== c) {
                if (s[j] === "\\") { str += s[j + 1] === c ? c : s[j] + s[j + 1]; j += 2; continue; }
                str += s[j] === '"' ? '\\"' : s[j];
                j++;
            }
            out += '"' + str + '"';
            i = j + 1;
            continue;
        }
        out += c;
        i++;
    }
    out = out.replace(/([{,]\s*)([A-Za-z_$][\w$-]*)\s*:/g, '$1"$2":').replace(/,(\s*[}\]])/g, "$1");
    try { return JSON.parse(out); } catch (e) { return null; }
}

// a theme Kando knows and Aether does not: keep its name and colours, draw it with the closest style
function adopt(id, def) {
    const colors = def && def.colors && typeof def.colors === "object" ? def.colors : {};
    const keys = Object.keys(colors).join(" ");
    let base = "default";
    if (/glow/.test(keys)) base = "neon-lights";
    else if (/ring-color|sector-color/.test(keys)) base = "purity";
    else if (/label-/.test(keys)) base = "rainbow-labels";
    else if (/action-icon|submenu-icon/.test(keys)) base = "clean-circle";
    const b = THEMES[base];
    const t = Object.assign({}, b);
    t.name = String((def && def.name) || id);
    t.author = String((def && def.author) || "");
    t.license = String((def && def.license) || "");
    t.basedOn = base;
    // Kando's own names, falling back to the style's: a colour this style needs that the theme lacks keeps its default
    t.colors = Object.assign({}, b.colors);
    for (const k in colors) t.colors[k] = colors[k];
    // the common names custom themes use, mapped onto what the style reads
    const alias = { "accent-color": ["hover-color", "glow-color", "sector-color-action"], "icon-color": ["action-icon-color"] };
    for (const k in alias) if (colors[k]) for (const to of alias[k]) if (!colors[to] && t.colors[to] !== undefined) t.colors[to] = colors[k];
    if (def && typeof def.maxMenuRadius === "number") t.maxRadius = def.maxMenuRadius;
    if (def && def.drawCenterText === false) t.centerText = false;
    t.presets = {};
    return t;
}

// the theme to draw: id (one of ours, or a custom Kando theme given as customDef), a preset's colours, then the
// user's own colour overrides on top. Colours come back as Qt colours under t.c["name"].
function resolve(id, preset, overrides, customDef) {
    let t = THEMES[id] ? Object.assign({}, THEMES[id]) : (customDef ? adopt(id, customDef) : Object.assign({}, THEMES.aether));
    t.id = THEMES[id] || customDef ? id : "aether";
    // the ring is drawn for every theme (hidden unless it uses it), so it needs sizes even where the theme sets none
    if (typeof t.ringInner !== "number") t.ringInner = 78;
    if (typeof t.ringOuter !== "number") t.ringOuter = 142;
    const css = Object.assign({}, t.colors, (preset && t.presets && t.presets[preset]) || {}, overrides || {});
    t.css = css;
    t.c = {};
    for (const k in css) t.c[k] = toColor(css[k], Qt.rgba(1, 1, 1, 1));
    return t;
}
