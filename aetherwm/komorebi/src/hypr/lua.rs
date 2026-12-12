//! hyprland.lua: Hyprland's Lua config. Aether's hyprlua.exe (Lua 5.5 with a stand-in `hl` table, shipped next to
//! qs.exe) runs the config and prints what it set as JSON; this turns that into the same HyprConf the
//! hyprland.conf parser makes - options, binds (hl.dsp.* calls -> classic dispatchers), exec-once, window rules,
//! workspace rules.
//!
//! Every `hl.dsp.*` dispatcher of Hyprland 0.57 (src/config/lua/bindings/LuaBindingsDispatchers.cpp) is mapped with
//! the same argument rules: directions (left/l, right/r, up/u/t, down/d/b), toggle actions (toggle/enable/on/
//! disable/off), optional `window` selectors, `relative` defaulting to false (exact) for move/resize, and so on.
//! A window-scoped call that has no classic selector form becomes `onwindow <dispatcher>|<arg>|<selector>`.

use std::path::Path;
use std::path::PathBuf;

use serde_json::Value;

use super::conf::Bind;
use super::conf::BindFlags;
use super::conf::HyprConf;
use super::conf::Mods;
use super::conf::WindowRule;

/// hyprlua.exe: next to qs.exe in Aether's package (CAELESTIA_PACKAGE_DIR, set by Aether's launcher)
pub fn hyprlua_exe() -> Option<PathBuf> {
    let package = std::env::var_os("CAELESTIA_PACKAGE_DIR").map(PathBuf::from);
    let mut candidates: Vec<PathBuf> = Vec::new();
    if let Some(package) = package {
        candidates.push(package.join("qs").join("hyprlua.exe"));
    }
    if let Some(local) = std::env::var_os("LOCALAPPDATA") {
        candidates.push(PathBuf::from(local).join("AetherShell").join("CaelestiaShell").join("qs").join("hyprlua.exe"));
    }
    if let Ok(exe) = std::env::current_exe() {
        if let Some(dir) = exe.parent() {
            candidates.push(dir.join("hyprlua.exe"));
        }
    }
    candidates.into_iter().find(|p| p.is_file())
}

pub fn load(path: &Path) -> HyprConf {
    let mut conf = HyprConf::default();
    merge(path, &mut conf);
    conf
}

/// runs a Lua config file and adds what it sets to `conf` (`source = x.lua`, Ryoku's Hub settings.lua)
pub fn merge(path: &Path, conf: &mut HyprConf) {
    let Some(exe) = hyprlua_exe() else {
        conf.errors.push(format!("{}: hyprlua.exe not found (it comes with Aether)", path.display()));
        return;
    };
    use std::os::windows::process::CommandExt;
    let output = std::process::Command::new(exe).arg(path).creation_flags(0x0800_0000).output();
    let output = match output {
        Ok(o) => o,
        Err(error) => {
            conf.errors.push(format!("{}: {error}", path.display()));
            return;
        }
    };
    if !output.status.success() {
        conf.errors.push(format!("{}: {}", path.display(), String::from_utf8_lossy(&output.stderr).trim()));
        return;
    }
    match serde_json::from_slice::<Value>(&output.stdout) {
        Ok(json) => {
            // hyprlua reports a failed config in its own output; a zero exit status does not mean the config loaded, and
            // without this the WM would take an empty config as a valid one
            if let Some(error) = json.get("error").and_then(Value::as_str).map(str::trim).filter(|e| !e.is_empty()) {
                conf.errors.push(format!("{}: hyprlua stopped with an error: {error}", path.display()));
            }
            from_json(&json, conf);
            // binds whose action is a Lua function run it through hyprlua.exe when pressed
            for bind in conf.binds.iter_mut().filter(|b| b.dispatcher == "luabind" && !b.arg.contains('|')) {
                bind.arg = format!("{}|{}", bind.arg, path.display());
            }
        }
        Err(error) => conf.errors.push(format!("{}: hyprlua output: {error}", path.display())),
    }
    conf.files.push(path.to_path_buf());
}

/// runs the Lua function of bind `id` from config `path` (a `luabind` press): hyprlua.exe re-runs the config, calls
/// the function and prints the dispatches it asked for (hl.dispatch / hl.exec_cmd), which are returned as calls
/// `state`: the live clients / workspaces / monitors as JSON, for hl.get_* in the function (prelude.lua reads it)
pub fn run_bind_function(path: &str, id: &str, state: Option<&std::path::Path>) -> Vec<String> {
    let Some(exe) = hyprlua_exe() else { return Vec::new() };
    use std::os::windows::process::CommandExt;
    let mut command = std::process::Command::new(exe);
    command.arg(path).arg("--call-bind").arg(id).creation_flags(0x0800_0000);
    if let Some(state) = state {
        command.env("AETHER_HL_STATE", state);
    }
    let Ok(output) = command.output() else {
        return Vec::new();
    };
    if !output.status.success() {
        tracing::warn!("hypr: lua bind {id}: {}", String::from_utf8_lossy(&output.stderr).trim());
    }
    let Ok(json) = serde_json::from_slice::<Value>(&output.stdout) else { return Vec::new() };
    let mut calls: Vec<String> = json["dispatches"].as_array().into_iter().flatten().map(text).collect();
    for cmd in json["execOnce"].as_array().into_iter().flatten() {
        calls.push(format!("hl.dsp.exec_cmd({:?})", text(cmd)));
    }
    calls
}

fn text(v: &Value) -> String {
    match v {
        Value::String(s) => s.clone(),
        Value::Null => String::new(),
        other => other.to_string(),
    }
}

fn truthy(v: &Value) -> bool {
    match v {
        Value::Bool(b) => *b,
        Value::Null => false,
        Value::Number(n) => n.as_f64().is_some_and(|f| f != 0.0),
        Value::String(s) => !s.is_empty() && s != "false" && s != "0",
        _ => true,
    }
}

pub fn from_json(json: &Value, conf: &mut HyprConf) {
    for call in json["dispatches"].as_array().into_iter().flatten() {
        conf.dispatches.push(text(call));
    }
    if let Some(options) = json["options"].as_object() {
        for (k, v) in options {
            conf.options.insert(k.clone(), text(v));
        }
    }
    for cmd in json["execOnce"].as_array().into_iter().flatten() {
        let cmd = text(cmd);
        if !cmd.is_empty() {
            conf.exec_once.push(cmd);
        }
    }
    for bind in json["binds"].as_array().into_iter().flatten() {
        if bind.get("enabled") == Some(&Value::Bool(false)) {
            continue;
        }
        let keys = text(&bind["keys"]);
        let parts: Vec<&str> = keys.split('+').map(str::trim).filter(|p| !p.is_empty()).collect();
        let Some((key, mods)) = parts.split_last() else { continue };
        // Hyprland's opts are a table { repeating = true, locked = true, description = "..." }; older dumps and
        // hand-written ones use a list { "repeating", "locked" }
        let opts = &bind["opts"];
        let has = |o: &str| -> bool {
            match opts {
                Value::Object(map) => map.get(o).is_some_and(truthy),
                Value::Array(list) => list.iter().any(|x| text(x).eq_ignore_ascii_case(o)),
                _ => false,
            }
        };
        let mut flags = BindFlags {
            repeat: has("repeating") || has("repeat"),
            locked: has("locked"),
            release: has("release"),
            non_consuming: has("non_consuming") || has("nonconsuming"),
            mouse: has("mouse"),
            ..Default::default()
        };
        let (dispatcher, arg) = if bind.get("luaFunction").is_some_and(truthy) {
            ("luabind".to_string(), bind.get("id").map(text).unwrap_or_default())
        } else {
            translate_call(&text(&bind["call"]))
        };
        if key.starts_with("mouse:") && matches!(dispatcher.as_str(), "movewindow" | "resizewindow") && !key.contains("mouse_") {
            // drag binds on a mouse button are mouse binds in Hyprland's Lua too (hl.dsp.window.drag / resize())
            if key.trim_start_matches("mouse:").parse::<u32>().is_ok() {
                flags.mouse = true;
            }
        }
        let description = match opts {
            Value::Object(map) => map.get("description").or_else(|| map.get("desc")).map(text),
            _ => None,
        }
        .or_else(|| bind.get("description").map(text))
        .filter(|s| !s.is_empty());
        conf.binds.push(Bind {
            flags,
            mods: Mods::parse(&mods.join(" ")),
            key: key.to_string(),
            dispatcher,
            arg,
            submap: bind.get("submap").map(text).filter(|s| !s.is_empty()),
            description,
        });
    }
    for rule in json["rules"].as_array().into_iter().flatten() {
        let Some(object) = rule.as_object() else { continue };
        if object.get("enabled") == Some(&Value::Bool(false)) {
            continue;
        }
        let matchers: Vec<(String, String)> = object
            .get("match")
            .and_then(Value::as_object)
            .into_iter()
            .flatten()
            .filter_map(|(k, v)| match v {
                Value::String(s) => Some((k.clone(), s.clone())),
                Value::Bool(b) => Some((k.clone(), if *b { "1" } else { "0" }.to_string())),
                Value::Number(n) => Some((k.clone(), n.to_string())),
                _ => None,
            })
            .collect();
        for (key, value) in object {
            if matches!(key.as_str(), "match" | "name" | "enabled") {
                continue;
            }
            let effect = match value {
                Value::Bool(true) => key.clone(),
                Value::Bool(false) => continue,
                Value::Array(list) => format!("{key} {}", list.iter().map(text).collect::<Vec<_>>().join(" ")),
                other => format!("{key} {}", text(other)),
            };
            conf.window_rules.push(WindowRule { rule: effect, matchers: matchers.clone() });
        }
    }
    for rule in json["workspaceRules"].as_array().into_iter().flatten() {
        let Some(object) = rule.as_object() else { continue };
        if object.get("enabled") == Some(&Value::Bool(false)) {
            continue;
        }
        let Some(id) = object.get("workspace").or_else(|| object.get("id")).map(text) else { continue };
        let mut line = id;
        for (key, value) in object {
            let hypr_key = match key.as_str() {
                "workspace" | "id" | "enabled" => continue,
                "gaps_in" | "gapsin" => "gapsin",
                "gaps_out" | "gapsout" => "gapsout",
                "default_name" | "defaultName" => "defaultName",
                "on_created_empty" | "on-created-empty" => "on-created-empty",
                "border_size" | "bordersize" => "bordersize",
                "no_border" | "border" => "border",
                "no_rounding" | "rounding" => "rounding",
                "decorate" => "decorate",
                "shadow" => "shadow",
                "monitor" => "monitor",
                "default" => "default",
                "persistent" => "persistent",
                "layout" => "layout",
                other => other,
            };
            let value = match value {
                Value::Bool(b) => b.to_string(),
                other => text(other),
            };
            line.push_str(&format!(", {hypr_key}:{value}"));
        }
        conf.workspaces.push(line);
    }
}

// ------------------------------------------------------------------------------------------- Lua literal parser

/// a value the prelude wrote with `lit()`: strings in %q form, numbers/booleans via tostring, tables as
/// `{ pos1, pos2, key = value }`
#[derive(Debug, Clone, PartialEq)]
pub enum Lit {
    Str(String),
    Num(String),
    Bool(bool),
    Nil,
    Table(Vec<Lit>, Vec<(String, Lit)>),
}

impl Lit {
    /// the value as Hyprland's lua_tostring would give it (numbers keep their text, integral floats lose ".0")
    pub fn text(&self) -> Option<String> {
        match self {
            Lit::Str(s) => Some(s.clone()),
            Lit::Num(n) => Some(n.strip_suffix(".0").unwrap_or(n).to_string()),
            Lit::Bool(b) => Some(b.to_string()),
            _ => None,
        }
    }

    pub fn field(&self, key: &str) -> Option<&Lit> {
        match self {
            Lit::Table(_, named) => named.iter().find(|(k, _)| k == key).map(|(_, v)| v).filter(|v| **v != Lit::Nil),
            _ => None,
        }
    }

    fn str_field(&self, key: &str) -> Option<String> {
        self.field(key).and_then(Lit::text)
    }

    /// tableOptBool: a boolean field (Lua truthiness of a present value)
    fn bool_field(&self, key: &str) -> Option<bool> {
        self.field(key).map(|v| !matches!(v, Lit::Bool(false) | Lit::Nil))
    }

    fn is_table(&self) -> bool {
        matches!(self, Lit::Table(..))
    }
}

struct Parser<'a> {
    s: &'a [u8],
    i: usize,
}

impl Parser<'_> {
    fn ws(&mut self) {
        while self.i < self.s.len() && self.s[self.i].is_ascii_whitespace() {
            self.i += 1;
        }
    }

    fn peek(&self) -> Option<u8> {
        self.s.get(self.i).copied()
    }

    fn string(&mut self) -> String {
        let quote = self.s[self.i];
        self.i += 1;
        let mut out: Vec<u8> = Vec::new();
        while let Some(c) = self.peek() {
            self.i += 1;
            if c == quote {
                break;
            }
            if c != b'\\' {
                out.push(c);
                continue;
            }
            let Some(e) = self.peek() else { break };
            self.i += 1;
            match e {
                b'n' | b'\n' => out.push(b'\n'),
                b'r' => out.push(b'\r'),
                b't' => out.push(b'\t'),
                b'a' => out.push(7),
                b'b' => out.push(8),
                b'f' => out.push(12),
                b'v' => out.push(11),
                b'0'..=b'9' => {
                    let mut n: u32 = u32::from(e - b'0');
                    for _ in 0..2 {
                        match self.peek() {
                            Some(d @ b'0'..=b'9') => {
                                n = n * 10 + u32::from(d - b'0');
                                self.i += 1;
                            }
                            _ => break,
                        }
                    }
                    out.push((n & 0xff) as u8);
                }
                b'x' => {
                    let hex = std::str::from_utf8(&self.s[self.i..(self.i + 2).min(self.s.len())]).unwrap_or("");
                    if let Ok(n) = u8::from_str_radix(hex, 16) {
                        out.push(n);
                        self.i += 2;
                    }
                }
                other => out.push(other),
            }
        }
        String::from_utf8_lossy(&out).into_owned()
    }

    fn word(&mut self) -> String {
        let start = self.i;
        while let Some(c) = self.peek() {
            let sign = (c == b'-' || c == b'+') && self.i > start && matches!(self.s[self.i - 1], b'e' | b'E' | b'p' | b'P') && !self.s[start..].starts_with(b"0x");
            if c.is_ascii_alphanumeric() || c == b'_' || c == b'.' || sign || (c == b'-' && self.i == start) {
                self.i += 1;
            } else {
                break;
            }
        }
        String::from_utf8_lossy(&self.s[start..self.i]).into_owned()
    }

    fn value(&mut self) -> Lit {
        self.ws();
        match self.peek() {
            None => Lit::Nil,
            Some(b'"' | b'\'') => Lit::Str(self.string()),
            Some(b'{') => self.table(),
            Some(_) => {
                let w = self.word();
                if w.is_empty() {
                    // something lit() never writes: skip one byte so parsing always moves on
                    self.i += 1;
                    return Lit::Nil;
                }
                match w.as_str() {
                    "true" => Lit::Bool(true),
                    "false" => Lit::Bool(false),
                    "nil" => Lit::Nil,
                    _ if w.starts_with(|c: char| c.is_ascii_digit() || c == '-' || c == '.') || w == "inf" || w == "nan" => Lit::Num(w),
                    _ => Lit::Str(w),
                }
            }
        }
    }

    fn table(&mut self) -> Lit {
        self.i += 1; // {
        let mut list = Vec::new();
        let mut named = Vec::new();
        loop {
            self.ws();
            match self.peek() {
                None => break,
                Some(b'}') => {
                    self.i += 1;
                    break;
                }
                Some(b',' | b';') => {
                    self.i += 1;
                    continue;
                }
                _ => {}
            }
            // `key = value`, `["key"] = value` or a positional value
            let save = self.i;
            let key = if self.peek() == Some(b'[') {
                self.i += 1;
                let k = self.value().text();
                self.ws();
                if self.peek() == Some(b']') {
                    self.i += 1;
                }
                k
            } else if self.peek().is_some_and(|c| c.is_ascii_alphabetic() || c == b'_') {
                let w = self.word();
                Some(w)
            } else {
                None
            };
            self.ws();
            if key.is_some() && self.peek() == Some(b'=') && self.s.get(self.i + 1) != Some(&b'=') {
                self.i += 1;
                let v = self.value();
                named.push((key.unwrap_or_default(), v));
            } else {
                self.i = save;
                list.push(self.value());
            }
        }
        Lit::Table(list, named)
    }

    /// comma-separated arguments up to the closing `)`
    fn args(&mut self) -> Vec<Lit> {
        let mut out = Vec::new();
        loop {
            self.ws();
            match self.peek() {
                None => break,
                Some(b')') => {
                    self.i += 1;
                    break;
                }
                Some(b',') => {
                    self.i += 1;
                    continue;
                }
                _ => out.push(self.value()),
            }
        }
        out
    }
}

/// `hl.dsp.window.move({ workspace = 3 })` -> ("hl.dsp.window.move", [Table])
pub fn parse_call(call: &str) -> Option<(String, Vec<Lit>)> {
    let call = call.trim();
    let open = call.find('(')?;
    let name = call[..open].trim().to_string();
    if name.is_empty() || name.contains(|c: char| c.is_whitespace() || c == ',') {
        return None;
    }
    let mut p = Parser { s: call[open + 1..].as_bytes(), i: 0 };
    Some((name, p.args()))
}

/// parseDirectionStr
fn dir(v: &str) -> Option<&'static str> {
    Some(match v.trim().to_ascii_lowercase().as_str() {
        "left" | "l" => "l",
        "right" | "r" => "r",
        "up" | "u" | "t" | "top" => "u",
        "down" | "d" | "b" | "bottom" => "d",
        _ => return None,
    })
}

/// parseToggleStr on a table's `action` field: "on" / "off" / "toggle"
fn toggle(t: Option<&Lit>) -> &'static str {
    let Some(t) = t else { return "toggle" };
    match t.field("action") {
        Some(Lit::Bool(true)) => "on",
        Some(Lit::Bool(false)) => "off",
        Some(v) => match v.text().unwrap_or_default().to_ascii_lowercase().as_str() {
            "enable" | "on" | "true" | "1" | "set" => "on",
            "disable" | "off" | "false" | "0" | "unset" => "off",
            _ => "toggle",
        },
        None => "toggle",
    }
}

/// a window selector field (a string such as "class:kitty", or a window object with an address)
fn window_sel(t: Option<&Lit>, key: &str) -> Option<String> {
    let v = t?.field(key)?;
    match v {
        Lit::Table(..) => v
            .str_field("address")
            .map(|a| format!("address:{a}"))
            .or_else(|| v.str_field("class").map(|c| format!("class:^({c})$"))),
        other => other.text().filter(|s| !s.is_empty()),
    }
}

/// a dispatcher run on another window than the focused one (Hyprland's optional `window` upvalue)
fn on_window(dispatcher: &str, arg: String, sel: Option<String>) -> (String, String) {
    match sel {
        Some(sel) => ("onwindow".to_string(), format!("{dispatcher}|{arg}|{sel}")),
        None => (dispatcher.to_string(), arg),
    }
}

fn join_sel(arg: String, sel: Option<String>, sep: &str) -> String {
    match sel {
        Some(sel) if arg.is_empty() => sel,
        Some(sel) => format!("{arg}{sep}{sel}"),
        None => arg,
    }
}

/// `hl.dsp.focus({ workspace = 1 })` -> ("workspace", "1"). A classic `"dispatcher, arg"` string is split as is;
/// a call this does not know keeps its text (logged as unsupported)
pub fn translate_call(call: &str) -> (String, String) {
    let call = call.trim();
    let Some((name, args)) = parse_call(call) else {
        // hl.bind("SUPER + Q", "exec, kitty"): the classic form
        return match call.split_once(',') {
            Some((d, a)) => (d.trim().to_string(), a.trim().to_string()),
            None => (call.to_string(), String::new()),
        };
    };
    let first = args.first();
    let t = first.filter(|a| a.is_table());
    let s = |k: &str| t.and_then(|t| t.str_field(k));
    let b = |k: &str| t.and_then(|t| t.bool_field(k));
    let arg_text = || first.and_then(Lit::text).unwrap_or_default();
    let win = || window_sel(t, "window");
    let pair = |d: &str, a: String| (d.to_string(), a);
    let short = name.strip_prefix("hl.dsp.").unwrap_or(&name);
    match short {
        // ---------------------------------------------------------------- top level
        "exec_cmd" | "exec" => {
            let cmd = arg_text();
            let rules = match args.get(1) {
                Some(Lit::Table(list, named)) => {
                    let mut parts: Vec<String> = list.iter().filter_map(Lit::text).collect();
                    for (k, v) in named {
                        match v {
                            Lit::Bool(true) => parts.push(k.clone()),
                            Lit::Bool(false) | Lit::Nil => {}
                            Lit::Table(items, _) => {
                                parts.push(format!("{k} {}", items.iter().filter_map(Lit::text).collect::<Vec<_>>().join(" ")))
                            }
                            other => parts.push(format!("{k} {}", other.text().unwrap_or_default())),
                        }
                    }
                    parts
                }
                Some(other) => other.text().into_iter().filter(|s| !s.is_empty()).collect(),
                None => Vec::new(),
            };
            if rules.is_empty() {
                pair("exec", cmd)
            } else {
                pair("exec", format!("[{}] {cmd}", rules.join("; ")))
            }
        }
        "exec_raw" => pair("execr", arg_text()),
        "exit" => pair("exit", String::new()),
        "reload_config" => pair("reloadconfig", String::new()),
        "submap" => pair("submap", arg_text()),
        "pass" => pair("pass", win().unwrap_or_default()),
        "send_shortcut" => {
            let base = format!("{}, {}", s("mods").unwrap_or_default(), s("key").unwrap_or_default());
            pair("sendshortcut", join_sel(base, win(), ", "))
        }
        "send_key_state" => {
            let base = format!(
                "{}, {}, {}",
                s("mods").unwrap_or_default(),
                s("key").unwrap_or_default(),
                s("state").unwrap_or_else(|| "down".into())
            );
            pair("sendkeystate", join_sel(base, win(), ", "))
        }
        "layout" => pair("layoutmsg", arg_text()),
        "dpms" => {
            let action = toggle(t);
            pair("dpms", join_sel(action.to_string(), s("monitor"), " "))
        }
        "event" => pair("event", arg_text()),
        "global" => pair("global", arg_text()),
        "force_renderer_reload" => pair("forcerendererreload", String::new()),
        "force_idle" => pair("forceidle", arg_text()),
        "release_input_capture" => pair("releaseinputcapture", String::new()),
        "no_op" | "noop" => pair("noop", String::new()),
        "focus" => {
            if let Some(d) = s("direction") {
                pair("movefocus", dir(&d).unwrap_or("l").to_string())
            } else if let Some(m) = s("monitor") {
                pair("focusmonitor", m)
            } else if let Some(w) = s("workspace") {
                if b("on_current_monitor") == Some(true) {
                    pair("focusworkspaceoncurrentmonitor", w)
                } else {
                    pair("workspace", w)
                }
            } else if let Some(w) = window_sel(t, "window") {
                pair("focuswindow", w)
            } else if b("urgent_or_last") == Some(true) {
                pair("focusurgentorlast", String::new())
            } else if b("last") == Some(true) {
                pair("focuscurrentorlast", String::new())
            } else {
                pair("noop", String::new())
            }
        }

        // ---------------------------------------------------------------- cursor
        "cursor.move_to_corner" => on_window("movecursortocorner", s("corner").unwrap_or_else(|| "0".into()), win()),
        "cursor.move" => pair("movecursor", format!("{} {}", s("x").unwrap_or_else(|| "0".into()), s("y").unwrap_or_else(|| "0".into()))),

        // ---------------------------------------------------------------- groups
        "group.toggle" => on_window("togglegroup", String::new(), win()),
        "group.next" => on_window("changegroupactive", "f".into(), win()),
        "group.prev" => on_window("changegroupactive", "b".into(), win()),
        "group.active" => on_window("changegroupactive", s("index").unwrap_or_else(|| "1".into()), win()),
        "group.move_window" => pair("movegroupwindow", if b("forward") == Some(false) { "b" } else { "f" }.into()),
        "group.lock" | "group.lock_active" => {
            let action = match toggle(t) {
                "on" => "lock",
                "off" => "unlock",
                _ => "toggle",
            };
            if short == "group.lock" && b("all") == Some(true) {
                pair("lockgroups", action.into())
            } else {
                on_window("lockactivegroup", action.into(), win())
            }
        }

        // ---------------------------------------------------------------- window
        "window.close" => match win() {
            Some(w) => pair("closewindow", w),
            None => pair("killactive", String::new()),
        },
        "window.kill" => match win() {
            Some(w) => pair("killwindow", w),
            None => pair("forcekillactive", String::new()),
        },
        "window.signal" => {
            let sig = s("signal").unwrap_or_else(|| "15".into());
            match win() {
                Some(w) => pair("signalwindow", format!("{w},{sig}")),
                None => pair("signal", sig),
            }
        }
        "window.float" => {
            let d = match toggle(t) {
                "on" => "setfloating",
                "off" => "settiled",
                _ => "togglefloating",
            };
            pair(d, win().unwrap_or_default())
        }
        "window.fullscreen" => {
            let mode = match s("mode").as_deref() {
                Some("maximized" | "maximize" | "1") => "1",
                _ => "0",
            };
            let action = match s("action").as_deref() {
                Some("set") => " set",
                Some("unset") => " unset",
                _ => "",
            };
            on_window("fullscreen", format!("{mode}{action}"), win())
        }
        "window.fullscreen_state" => {
            let action = s("action").unwrap_or_else(|| "set".into());
            let arg = format!("{} {} {action}", s("internal").unwrap_or_else(|| "0".into()), s("client").unwrap_or_else(|| "0".into()));
            on_window("fullscreenstate", arg, win())
        }
        "window.pseudo" => pair("pseudo", join_sel(toggle(t).to_string(), win(), " ")),
        "window.pin" => pair("pin", join_sel(toggle(t).to_string(), win(), " ")),
        "window.move" => {
            if let Some(d) = s("direction") {
                let d = dir(&d).unwrap_or("l").to_string();
                let disp = if b("group_aware") == Some(true) { "movewindoworgroup" } else { "movewindow" };
                on_window(disp, d, win())
            } else if let (Some(x), Some(y)) = (s("x"), s("y")) {
                let exact = if b("relative") == Some(true) { "" } else { "exact " };
                match win() {
                    Some(w) => pair("movewindowpixel", format!("{exact}{x} {y},{w}")),
                    None => pair("moveactive", format!("{exact}{x} {y}")),
                }
            } else if let Some(ws) = s("workspace") {
                let d = if b("follow") == Some(false) { "movetoworkspacesilent" } else { "movetoworkspace" };
                pair(d, join_sel(ws, win(), ","))
            } else if let Some(m) = s("monitor") {
                let silent = if b("follow") == Some(false) { " silent" } else { "" };
                on_window("movewindow", format!("mon:{m}{silent}"), win())
            } else if let Some(d) = s("into_group").or_else(|| s("into_or_create_group")) {
                on_window("moveintogroup", dir(&d).unwrap_or("l").to_string(), win())
            } else if let Some(v) = t.and_then(|t| t.field("out_of_group")) {
                let d = match v {
                    Lit::Bool(_) => String::new(),
                    other => other.text().and_then(|d| dir(&d)).unwrap_or("").to_string(),
                };
                on_window("moveoutofgroup", d, win())
            } else {
                pair("movewindow", String::new())
            }
        }
        "window.swap" => {
            if let Some(d) = s("direction") {
                on_window("swapwindow", dir(&d).unwrap_or("l").to_string(), win())
            } else if let Some(target) = window_sel(t, "target").or_else(|| window_sel(t, "with")).or_else(|| window_sel(t, "other")) {
                on_window("swapwindow", target, win())
            } else if b("prev") == Some(true) {
                on_window("swapnext", "prev".into(), win())
            } else {
                on_window("swapnext", String::new(), win())
            }
        }
        "window.center" => on_window("centerwindow", String::new(), win()),
        "window.cycle_next" => {
            let mut parts: Vec<&str> = Vec::new();
            if b("next") == Some(false) {
                parts.push("prev");
            }
            match (b("tiled"), b("floating")) {
                (Some(true), _) | (_, Some(false)) => parts.push("tiled"),
                (_, Some(true)) | (Some(false), _) => parts.push("floating"),
                _ => {}
            }
            on_window("cyclenext", parts.join(" "), win())
        }
        "window.tag" => pair("tagwindow", join_sel(s("tag").unwrap_or_default(), win(), " ")),
        "window.clear_tags" => pair("cleartags", win().unwrap_or_default()),
        "window.toggle_swallow" => pair("toggleswallow", String::new()),
        "window.bring_to_top" => pair("bringactivetotop", String::new()),
        "window.alter_zorder" => pair("alterzorder", join_sel(s("mode").unwrap_or_else(|| "top".into()), win(), ",")),
        "window.set_prop" => {
            let sel = win().unwrap_or_else(|| "activewindow".into());
            pair("setprop", format!("{sel} {} {}", s("prop").unwrap_or_default(), s("value").unwrap_or_default()))
        }
        "window.deny_from_group" => pair("denywindowfromgroup", toggle(t).to_string()),
        "window.drag" => pair("movewindow", String::new()),
        "window.resize" => {
            if let (Some(x), Some(y)) = (s("x"), s("y")) {
                let exact = if b("relative") == Some(true) { "" } else { "exact " };
                match win() {
                    Some(w) => pair("resizewindowpixel", format!("{exact}{x} {y},{w}")),
                    None => pair("resizeactive", format!("{exact}{x} {y}")),
                }
            } else if let Some(keep) = b("keep_aspect_ratio") {
                pair("resizewindow", if keep { "1" } else { "2" }.into())
            } else {
                pair("resizewindow", String::new())
            }
        }

        // ---------------------------------------------------------------- workspaces
        "workspace.rename" => pair("renameworkspace", join_sel(s("workspace").unwrap_or_default(), s("name"), " ")),
        "workspace.change_id" => pair("changeworkspaceid", format!("{} {}", s("workspace").unwrap_or_default(), s("id").unwrap_or_default())),
        "workspace.move" => match (s("workspace"), s("monitor")) {
            (Some(ws), Some(m)) => pair("moveworkspacetomonitor", format!("{ws} {m}")),
            (None, Some(m)) => pair("movecurrentworkspacetomonitor", m),
            _ => pair("noop", String::new()),
        },
        "workspace.show" => pair("workspace", s("workspace").unwrap_or_default()),
        "workspace.swap_monitors" => pair("swapactiveworkspaces", format!("{} {}", s("monitor1").unwrap_or_default(), s("monitor2").unwrap_or_default())),
        "workspace.toggle_special" | "workspace.special" => {
            // `toggle_special({ name = "magic" })` has no text form: read the field, and only fall back to the argument
            pair("togglespecialworkspace", s("name").or_else(|| s("workspace")).unwrap_or_else(|| arg_text()))
        }

        _ => (name.clone(), call[call.find('(').map_or(call.len(), |i| i + 1)..].trim_end_matches(')').trim().to_string()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn tc(call: &str) -> (String, String) {
        translate_call(call)
    }

    fn p(d: &str, a: &str) -> (String, String) {
        (d.to_string(), a.to_string())
    }

    #[test]
    fn literals() {
        let (name, args) = parse_call(r#"hl.dsp.exec_cmd("echo \"a, b\" \\ x", { float = true, workspace = "2 silent" })"#).unwrap();
        assert_eq!(name, "hl.dsp.exec_cmd");
        assert_eq!(args[0], Lit::Str("echo \"a, b\" \\ x".into()));
        assert_eq!(args[1].field("float"), Some(&Lit::Bool(true)));
        assert_eq!(args[1].str_field("workspace").as_deref(), Some("2 silent"));
        let (_, args) = parse_call("f({ 1, 2.0, -3, x = { a = 1 } })").unwrap();
        let Lit::Table(list, _) = &args[0] else { panic!() };
        assert_eq!(list.len(), 3);
        assert_eq!(list[1].text().as_deref(), Some("2"));
        assert_eq!(list[2].text().as_deref(), Some("-3"));
        assert!(args[0].field("x").unwrap().is_table());
        let (_, args) = parse_call("f(\"a\\\nb\\9\")").unwrap();
        assert_eq!(args[0], Lit::Str("a\nb\t".into()));
    }

    #[test]
    fn calls() {
        assert_eq!(tc("hl.dsp.exec_cmd(\"kitty\")"), p("exec", "kitty"));
        assert_eq!(tc("hl.dsp.exec_cmd(\"kitty\", { float = true, workspace = \"2 silent\" })"), p("exec", "[float; workspace 2 silent] kitty"));
        assert_eq!(tc("hl.dsp.exec_raw(\"kitty\")"), p("execr", "kitty"));
        assert_eq!(tc("hl.dsp.window.close()"), p("killactive", ""));
        assert_eq!(tc("hl.dsp.window.close({ window = \"class:kitty\" })"), p("closewindow", "class:kitty"));
        assert_eq!(tc("hl.dsp.window.kill()"), p("forcekillactive", ""));
        assert_eq!(tc("hl.dsp.window.signal({ signal = 9 })"), p("signal", "9"));
        assert_eq!(tc("hl.dsp.focus({ workspace = 1 })"), p("workspace", "1"));
        assert_eq!(tc("hl.dsp.focus({ workspace = 2, on_current_monitor = true })"), p("focusworkspaceoncurrentmonitor", "2"));
        assert_eq!(tc("hl.dsp.focus({ direction = \"left\" })"), p("movefocus", "l"));
        assert_eq!(tc("hl.dsp.focus({ direction = \"t\" })"), p("movefocus", "u"));
        assert_eq!(tc("hl.dsp.focus({ window = \"class:kitty\" })"), p("focuswindow", "class:kitty"));
        assert_eq!(tc("hl.dsp.focus({ urgent_or_last = true })"), p("focusurgentorlast", ""));
        assert_eq!(tc("hl.dsp.focus({ last = true })"), p("focuscurrentorlast", ""));
        assert_eq!(tc("hl.dsp.window.move({ workspace = 3, follow = false })"), p("movetoworkspacesilent", "3"));
        assert_eq!(tc("hl.dsp.window.move({ workspace = 3 })"), p("movetoworkspace", "3"));
        assert_eq!(tc("hl.dsp.window.move({ workspace = 3, window = \"class:a\" })"), p("movetoworkspace", "3,class:a"));
        assert_eq!(tc("hl.dsp.window.move({ direction = \"down\", group_aware = true })"), p("movewindoworgroup", "d"));
        assert_eq!(tc("hl.dsp.window.move({ x = 10, y = 20 })"), p("moveactive", "exact 10 20"));
        assert_eq!(tc("hl.dsp.window.move({ x = 10, y = -20, relative = true })"), p("moveactive", "10 -20"));
        assert_eq!(tc("hl.dsp.window.move({ monitor = 1, follow = false })"), p("movewindow", "mon:1 silent"));
        assert_eq!(tc("hl.dsp.window.move({ into_group = \"l\" })"), p("moveintogroup", "l"));
        assert_eq!(tc("hl.dsp.window.move({ out_of_group = true })"), p("moveoutofgroup", ""));
        assert_eq!(tc("hl.dsp.layout(\"togglesplit\")"), p("layoutmsg", "togglesplit"));
        assert_eq!(tc("hl.dsp.workspace.toggle_special(\"magic\")"), p("togglespecialworkspace", "magic"));
        assert_eq!(tc("hl.dsp.workspace.toggle_special({ name = \"magic\" })"), p("togglespecialworkspace", "magic"));
        assert_eq!(tc("hl.dsp.window.resize({ x = 40, y = 0 })"), p("resizeactive", "exact 40 0"));
        assert_eq!(tc("hl.dsp.window.resize({ x = 40, y = 0, relative = true })"), p("resizeactive", "40 0"));
        assert_eq!(tc("hl.dsp.window.resize()"), p("resizewindow", ""));
        assert_eq!(tc("hl.dsp.window.resize({ keep_aspect_ratio = true })"), p("resizewindow", "1"));
        assert_eq!(tc("hl.dsp.window.float({ action = \"enable\" })"), p("setfloating", ""));
        assert_eq!(tc("hl.dsp.window.float({ action = \"off\" })"), p("settiled", ""));
        assert_eq!(tc("hl.dsp.window.float()"), p("togglefloating", ""));
        assert_eq!(tc("hl.dsp.window.fullscreen({ mode = \"maximized\" })"), p("fullscreen", "1"));
        assert_eq!(tc("hl.dsp.window.fullscreen({ action = \"set\" })"), p("fullscreen", "0 set"));
        assert_eq!(tc("hl.dsp.window.fullscreen({ window = \"class:a\" })"), p("onwindow", "fullscreen|0|class:a"));
        assert_eq!(tc("hl.dsp.window.fullscreen_state({ internal = 2, client = 0 })"), p("fullscreenstate", "2 0 set"));
        assert_eq!(tc("hl.dsp.window.pseudo()"), p("pseudo", "toggle"));
        assert_eq!(tc("hl.dsp.window.pin({ action = \"on\", window = \"class:a\" })"), p("pin", "on class:a"));
        assert_eq!(tc("hl.dsp.window.swap({ direction = \"r\" })"), p("swapwindow", "r"));
        assert_eq!(tc("hl.dsp.window.swap({ next = true })"), p("swapnext", ""));
        assert_eq!(tc("hl.dsp.window.swap({ target = \"class:b\" })"), p("swapwindow", "class:b"));
        assert_eq!(tc("hl.dsp.window.cycle_next({ next = false, floating = true })"), p("cyclenext", "prev floating"));
        assert_eq!(tc("hl.dsp.window.tag({ tag = \"+code\" })"), p("tagwindow", "+code"));
        assert_eq!(tc("hl.dsp.window.alter_zorder({ mode = \"bottom\" })"), p("alterzorder", "bottom"));
        assert_eq!(tc("hl.dsp.window.set_prop({ prop = \"alpha\", value = \"0.8\" })"), p("setprop", "activewindow alpha 0.8"));
        assert_eq!(tc("hl.dsp.window.deny_from_group({ action = \"on\" })"), p("denywindowfromgroup", "on"));
        assert_eq!(tc("hl.dsp.group.toggle()"), p("togglegroup", ""));
        assert_eq!(tc("hl.dsp.group.prev()"), p("changegroupactive", "b"));
        assert_eq!(tc("hl.dsp.group.active({ index = 2 })"), p("changegroupactive", "2"));
        assert_eq!(tc("hl.dsp.group.move_window({ forward = false })"), p("movegroupwindow", "b"));
        assert_eq!(tc("hl.dsp.group.lock({ all = true, action = \"on\" })"), p("lockgroups", "lock"));
        assert_eq!(tc("hl.dsp.group.lock()"), p("lockactivegroup", "toggle"));
        assert_eq!(tc("hl.dsp.cursor.move_to_corner({ corner = 2 })"), p("movecursortocorner", "2"));
        assert_eq!(tc("hl.dsp.cursor.move({ x = 5, y = 6 })"), p("movecursor", "5 6"));
        assert_eq!(tc("hl.dsp.workspace.rename({ workspace = 1, name = \"web\" })"), p("renameworkspace", "1 web"));
        assert_eq!(tc("hl.dsp.workspace.change_id({ workspace = 1, id = 9 })"), p("changeworkspaceid", "1 9"));
        assert_eq!(tc("hl.dsp.workspace.move({ monitor = \"+1\" })"), p("movecurrentworkspacetomonitor", "+1"));
        assert_eq!(tc("hl.dsp.workspace.move({ workspace = 3, monitor = 1 })"), p("moveworkspacetomonitor", "3 1"));
        assert_eq!(tc("hl.dsp.workspace.swap_monitors({ monitor1 = 0, monitor2 = 1 })"), p("swapactiveworkspaces", "0 1"));
        assert_eq!(tc("hl.dsp.send_shortcut({ mods = \"CTRL\", key = \"C\", window = \"class:a\" })"), p("sendshortcut", "CTRL, C, class:a"));
        assert_eq!(tc("hl.dsp.send_key_state({ mods = \"\", key = \"A\", state = \"up\" })"), p("sendkeystate", ", A, up"));
        assert_eq!(tc("hl.dsp.dpms({ action = \"off\" })"), p("dpms", "off"));
        assert_eq!(tc("hl.dsp.pass({ window = \"class:obs\" })"), p("pass", "class:obs"));
        assert_eq!(tc("hl.dsp.force_idle(30)"), p("forceidle", "30"));
        assert_eq!(tc("hl.dsp.reload_config()"), p("reloadconfig", ""));
        assert_eq!(tc("hl.dsp.no_op()"), p("noop", ""));
        assert_eq!(tc("exec, kitty"), p("exec", "kitty"));
        assert_eq!(tc("killactive"), p("killactive", ""));
    }

    #[test]
    fn json_to_conf() {
        let json: Value = serde_json::from_str(
            r#"{"options":{"general:gaps_in":"5","general:layout":"dwindle"},
                "binds":[{"call":"hl.dsp.exec_cmd(\"kitty\")","keys":"SUPER + Q","opts":[]},
                         {"call":"hl.dsp.window.drag()","keys":"SUPER + mouse:272","opts":{"mouse":true}},
                         {"call":"hl.dsp.window.resize({ x = 40, y = 0, relative = true })","keys":"SUPER + CTRL + right","opts":{"repeating":true,"locked":true,"description":"grow"}},
                         {"call":"hl.dsp.window.resize({ x = 40, y = 0 })","keys":"SUPER + ALT + right","opts":["repeating"]},
                         {"luaFunction":true,"id":7,"keys":"SUPER + F","opts":{}}],
                "execOnce":["waybar"],
                "rules":[{"float":true,"match":{"class":"hyprland-run"},"move":"20 40","name":"x"}],
                "workspaceRules":[{"workspace":"3","gaps_in":2}]}"#,
        )
        .unwrap();
        let mut conf = HyprConf::default();
        from_json(&json, &mut conf);
        assert_eq!(conf.get_i64("general:gaps_in"), Some(5));
        assert_eq!(conf.binds.len(), 5);
        assert!(conf.binds[0].mods.sup && conf.binds[0].key == "Q" && conf.binds[0].dispatcher == "exec");
        assert!(conf.binds[1].flags.mouse && conf.binds[1].dispatcher == "movewindow");
        assert!(conf.binds[2].flags.repeat && conf.binds[2].flags.locked && conf.binds[2].mods.ctrl && conf.binds[2].arg == "40 0");
        assert_eq!(conf.binds[2].description.as_deref(), Some("grow"));
        assert!(conf.binds[3].flags.repeat && conf.binds[3].arg == "exact 40 0");
        assert_eq!((conf.binds[4].dispatcher.as_str(), conf.binds[4].arg.as_str()), ("luabind", "7"));
        assert_eq!(conf.exec_once, vec!["waybar".to_string()]);
        assert_eq!(conf.window_rules.len(), 2);
        assert!(conf.window_rules.iter().any(|r| r.rule == "float"));
        assert!(conf.window_rules.iter().any(|r| r.rule == "move 20 40"));
        assert_eq!(conf.workspaces, vec!["3, gapsin:2".to_string()]);
    }
}

#[cfg(test)]
mod example {
    /// the real hyprlua.exe output of Hyprland's example hyprland.lua (dotfiles/hyprlua/out/example.json)
    #[test]
    fn hyprland_example_config() {
        let path = "../../dotfiles/hyprlua/out/example.json";
        let Ok(text) = std::fs::read_to_string(path) else { return };
        let json: serde_json::Value = serde_json::from_str(&text).unwrap();
        let mut conf = super::HyprConf::default();
        super::from_json(&json, &mut conf);
        let unknown: Vec<String> = conf
            .binds
            .iter()
            .filter(|b| !crate::hypr::actions::handles(&b.dispatcher))
            .filter(|b| matches!(crate::hypr::dispatch::translate(&b.dispatcher, &b.arg), crate::hypr::dispatch::Action::Unsupported(_) | crate::hypr::dispatch::Action::Invalid(_)))
            .map(|b| format!("{} {}", b.dispatcher, b.arg))
            .collect();
        println!("binds {}, unsupported: {unknown:?}, rules {}, options {}", conf.binds.len(), conf.window_rules.len(), conf.options.len());
        assert!(conf.binds.len() > 20);
        assert!(conf.binds.iter().any(|b| b.flags.mouse));
        assert!(unknown.is_empty(), "{unknown:?}");
    }

    /// the real hyprlua.exe output of the rices' own Hyprland configs (dotfiles/hyprlua/out/*.json besides the
    /// example: SekaiPop, Ryoku): every bind has a dispatcher the WM knows
    #[test]
    fn rice_configs() {
        let Ok(dir) = std::fs::read_dir("../../dotfiles/hyprlua/out") else { return };
        let mut bad = Vec::new();
        for entry in dir.flatten() {
            let path = entry.path();
            if path.extension().is_none_or(|e| e != "json") {
                continue;
            }
            let json: serde_json::Value = serde_json::from_str(&std::fs::read_to_string(&path).unwrap()).unwrap();
            assert!(json.get("error").is_none(), "{}: {}", path.display(), json["error"]);
            let mut conf = super::HyprConf::default();
            super::from_json(&json, &mut conf);
            for b in &conf.binds {
                // the bind path (binds::run) tries these before translate: actions.rs, the IPC's extra dispatchers
                // (global, centerwindow, focuscurrentorlast...) and layoutmsg splitratio
                if crate::hypr::actions::handles(&b.dispatcher)
                    || crate::hypr::ipc::extra_handles(&b.dispatcher)
                    || (b.dispatcher == "layoutmsg" && b.arg.trim().starts_with("splitratio"))
                {
                    continue;
                }
                if matches!(
                    crate::hypr::dispatch::translate(&b.dispatcher, &b.arg),
                    crate::hypr::dispatch::Action::Unsupported(_) | crate::hypr::dispatch::Action::Invalid(_)
                ) {
                    bad.push(format!("{}: {} {}", path.file_name().unwrap().to_string_lossy(), b.dispatcher, b.arg));
                }
            }
            println!("{}: binds {}, rules {}", path.display(), conf.binds.len(), conf.window_rules.len());
        }
        for b in &bad {
            println!("UNSUPPORTED {b}");
        }
        assert!(bad.is_empty(), "{} unsupported", bad.len());
    }
}
