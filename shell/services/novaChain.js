.pragma library

// Aether shell (AGPL-3.0-or-later). Reads and edits the text of NovaAPO's config.txt (one command per line, the
// Equalizer APO syntax). Pure text in, pure text out: a line nobody touched stays byte for byte what it was.

var NAMES = {
    vstplugin: "VST", vst3plugin: "VST3", graphiceq: "Graphic EQ", limiter: "Limiter", delay: "Delay", include: "Include",
    convolution: "Convolution", loudnesscorrection: "Loudness", reverb: "Reverb", distortion: "Distortion",
    voiceshaper: "Auto EQ", phasedist: "Yeti Phase", cammic: "Cam mic", gate: "Noise gate", compressor: "Compressor",
    goodizer: "Goodizer", novagain: "Nova Gain", headset: "Headset", character: "Character"
};
var FREQS = [100, 300, 1000, 3000, 10000];
var CMD = /^\s*([A-Za-z][A-Za-z0-9]*)\s*\d*\s*:(.*)$/;
var OFF = /^\s*#off\s+/i;
var PREAMP = /^(\s*Preamp\s*:\s*)([-+]?\d+(?:\.\d+)?)(\s*dB.*)$/i;
var BAND = /^(\s*Filter\s*\d*\s*:\s*)(ON|OFF)(\s+.*?\bFc\s+(\d+(?:\.\d+)?)\s*Hz.*?\bGain\s+)([-+]?\d+(?:\.\d+)?)(\s*dB.*)$/i;

function num(v) { return String(Math.round(v * 10) / 10); }
function clamp(v, m) { return Math.max(-m, Math.min(m, v)); }
function split(text) {
    return text.split("\n").map(function(l) { return l.slice(-1) === "\r" ? { s: l.slice(0, -1), r: "\r" } : { s: l, r: "" }; });
}
function join(ls) { return ls.map(function(l) { return l.s + l.r; }).join("\n"); }

// { effects: [{line, name, on}], gain: dB, bands: [{line, freq, gain}] }; line is -1 for a band that is not in the file yet
function parse(text) {
    var ls = split(text), effects = [], bands = [], gain = 0, gained = false, seen = {};
    for (var i = 0; i < ls.length; i++) {
        var s = ls[i].s, m;
        if (!gained && (m = PREAMP.exec(s))) {
            gain = Number(m[2]);
            gained = true;
            continue;
        }
        if ((m = BAND.exec(s))) {
            bands.push({ line: i, freq: Number(m[4]), gain: m[2].toUpperCase() === "ON" ? Number(m[5]) : 0 });
            continue;
        }
        var on = !/^\s*#/.test(s);
        m = CMD.exec(on ? s : OFF.test(s) ? s.replace(OFF, "") : s.replace(/^\s*#\s*/, ""));
        var kind = m ? m[1].toLowerCase() : "";
        if (!NAMES.hasOwnProperty(kind))
            continue;
        var name = NAMES[kind], lib = kind.indexOf("vst") === 0 && /\bLibrary\s+(?:"([^"]+)"|(\S+))/i.exec(m[2]);
        if (lib)
            name = (lib[1] || lib[2]).split(/[\\\/]/).pop().replace(/\.(dll|vst3)$/i, "");
        seen[name] = (seen[name] || 0) + 1;
        effects.push({ line: i, name: seen[name] > 1 ? name + " " + seen[name] : name, on: on });
    }
    if (!bands.length)
        bands = FREQS.map(function(f) { return { line: -1, freq: f, gain: 0 }; });
    return { effects: effects, gain: gain, bands: bands.slice(0, 8) };
}

function toggle(text, line) {
    var ls = split(text), l = ls[line];
    if (!l)
        return text;
    if (OFF.test(l.s))
        l.s = l.s.replace(OFF, "");
    else if (/^\s*#/.test(l.s))
        l.s = l.s.replace(/^\s*#\s*/, "");
    else
        l.s = "#off " + l.s;
    return join(ls);
}

function setGain(text, db) {
    var ls = split(text);
    for (var i = 0; i < ls.length; i++) {
        var m = PREAMP.exec(ls[i].s);
        if (m) {
            ls[i].s = m[1] + num(clamp(db, 20)) + m[3];
            return join(ls);
        }
    }
    return join([{ s: "Preamp: " + num(clamp(db, 20)) + " dB", r: ls[0].r }].concat(ls));
}

// `index` counts the bands parse() returned; the first change to a file without bands writes all five
function setBand(text, index, db) {
    var bands = parse(text).bands, ls = split(text);
    if (!bands[index])
        return text;
    if (bands[index].line >= 0) {
        var l = ls[bands[index].line], m = BAND.exec(l.s);
        l.s = m[1] + "ON" + m[3] + num(clamp(db, 12)) + m[6];
        return join(ls);
    }
    var at = 0;
    for (var i = 0; i < ls.length; i++) {
        if (PREAMP.test(ls[i].s)) {
            at = i + 1;
            break;
        }
    }
    if (at >= ls.length)    // the gain is the last line and has no line end
        ls.push({ s: "", r: "" });
    var add = bands.map(function(b, n) {
        return { s: "Filter: ON PK Fc " + b.freq + " Hz Gain " + (n === index ? num(clamp(db, 12)) : "0") + " dB Q 1", r: ls[0].r };
    });
    return join(ls.slice(0, at).concat(add, ls.slice(at)));
}

function flat(text) {
    return join(split(text).map(function(l) {
        var m = BAND.exec(l.s);
        return m ? { s: m[1] + m[2] + m[3] + "0" + m[6], r: l.r } : l;
    }));
}
