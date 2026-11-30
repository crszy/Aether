//! Aether: niri on AetherWM - scrollable tiling.
//!
//! Every window (container) is a column on an endless horizontal strip. Columns keep their own width - a share of
//! the screen from `preset-column-widths` (1/3, 1/2, 2/3 by default), cycled with `switch-preset-column-width` - and
//! the view scrolls in pixels: only as far as needed to show the focused column whole (`center-focused-column
//! "never"`), or always centring it (`"always"`), or centring it when it would not fit next to its neighbours
//! (`"on-overflow"`). Windows stacked into a column show as tabs (niri's tabbed column display).
//!
//! `aetherwm --niri` reads `~/.config/niri/config.kdl` (written with Aether's defaults when missing) and translates it
//! into the same config `hyprland.conf` produces, so gaps, borders, binds, animations and window rules all run
//! through the Hyprland machinery. `Mod` is Alt on Windows (Super combinations belong to Windows itself).
//! The scrolling layout of Hyprland mode (`general:layout = scrolling`) uses these columns too.

use std::fmt::Write as _;
use std::path::PathBuf;
use std::sync::Arc;
use std::sync::LazyLock;
use std::sync::atomic::AtomicBool;
use std::sync::atomic::Ordering;

use parking_lot::Mutex;

use crate::core::Rect;
use crate::window_manager::WindowManager;

/// `aetherwm --niri` (or AETHERWM_CONFIG=niri): config.kdl instead of hyprland.conf
static MODE: AtomicBool = AtomicBool::new(false);
/// `center-column`: the next layout centres the focused column once
static CENTER_ONCE: AtomicBool = AtomicBool::new(false);

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Width {
    /// share of the screen width
    Proportion(f32),
    /// pixels
    Fixed(i32),
}

impl Width {
    fn px(self, view: i32) -> i32 {
        match self {
            Self::Proportion(p) => (view as f32 * p).round() as i32,
            Self::Fixed(px) => px,
        }
    }

    fn proportion(self, view: i32) -> f32 {
        match self {
            Self::Proportion(p) => p,
            Self::Fixed(px) => px as f32 / view.max(1) as f32,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Center {
    Never,
    Always,
    OnOverflow,
}

#[derive(Clone, Debug)]
pub struct NiriConfig {
    pub presets: Vec<Width>,
    pub default_width: Width,
    pub center: Center,
    /// niri's `always-center-single-column`: a lone column sits in the middle of the screen
    pub center_single: bool,
    /// Hyprland's `fullscreen_on_one_column`: a lone column (at its default width) fills the screen
    pub fill_single: bool,
}

impl Default for NiriConfig {
    fn default() -> Self {
        Self {
            presets: vec![Width::Proportion(1.0 / 3.0), Width::Proportion(0.5), Width::Proportion(2.0 / 3.0)],
            default_width: Width::Proportion(0.5),
            center: Center::Never,
            center_single: false,
            fill_single: true,
        }
    }
}

static CONFIG: LazyLock<Mutex<NiriConfig>> = LazyLock::new(|| Mutex::new(NiriConfig::default()));

pub fn set_mode(on: bool) {
    MODE.store(on, Ordering::SeqCst);
}

/// Which config AetherWM runs: `hyprland` (hyprland.conf), `niri` (config.kdl) or `infinitedesk` (hypr/infinitedesk.conf,
/// the infinite canvas setup). From `--niri`, `$AETHERWM_CONFIG`, or the one word in `~/.config/aetherwm/mode`.
pub fn wm_mode() -> String {
    if MODE.load(Ordering::SeqCst) {
        return "niri".into();
    }
    if let Ok(mode) = std::env::var("AETHERWM_CONFIG") {
        return mode.trim().to_ascii_lowercase();
    }
    let home = std::env::var_os("USERPROFILE").or_else(|| std::env::var_os("HOME")).map(PathBuf::from).unwrap_or_default();
    std::fs::read_to_string(home.join(".config").join("aetherwm").join("mode"))
        .map(|m| m.trim().to_ascii_lowercase())
        .unwrap_or_else(|_| "hyprland".into())
}

/// niri mode: config.kdl is the config
pub fn mode() -> bool {
    wm_mode() == "niri"
}

/// InfiniteDesk mode: `~/.config/hypr/infinitedesk.conf` is the config (a Hyprland config built around the canvas)
pub fn infinitedesk() -> bool {
    wm_mode() == "infinitedesk"
}

pub fn config() -> NiriConfig {
    CONFIG.lock().clone()
}

pub fn set_config(config: NiriConfig) {
    *CONFIG.lock() = config;
}

/// `~/.config/niri/config.kdl` (or `$NIRI_CONFIG`, like niri)
pub fn config_path() -> PathBuf {
    if let Some(path) = std::env::var_os("NIRI_CONFIG") {
        return PathBuf::from(path);
    }
    let home = std::env::var_os("USERPROFILE").or_else(|| std::env::var_os("HOME")).map(PathBuf::from).unwrap_or_default();
    home.join(".config").join("niri").join("config.kdl")
}

// ------------------------------------------------------------------ the layout

/// The columns of a scrolling workspace. `widths` = each column's own share of the screen (None = the default
/// width), `latest` = where the columns were drawn last time (the view only moves as far as it has to).
pub fn columns(area: &Rect, widths: &[Option<f32>], focused: usize, latest: &[Rect], padding: i32) -> Vec<Rect> {
    let config = config();
    let view = area.right.max(1);
    let px: Vec<i32> = widths
        .iter()
        .map(|w| match w {
            Some(p) => (view as f32 * p).round() as i32,
            None => config.default_width.px(view),
        })
        .map(|w| w.clamp(96, view))
        .collect();
    if px.is_empty() {
        return vec![];
    }
    // one column alone: Hyprland fills the screen with it (unless its width was set by hand), niri can centre it
    if px.len() == 1 && (config.fill_single && widths[0].is_none() || config.center_single) {
        let w = if config.fill_single && widths[0].is_none() { view } else { px[0] };
        let mut rect = Rect { left: area.left + (view - w) / 2, top: area.top, right: w, bottom: area.bottom };
        rect.add_padding(padding);
        return vec![rect];
    }
    let mut xs = Vec::with_capacity(px.len());
    let mut x = 0;
    for w in &px {
        xs.push(x);
        x += w;
    }
    let total = x;
    let f = focused.min(px.len() - 1);
    let (fx, fw) = (xs[f], px[f]);

    // where the view was: the first column was drawn at area.left - camera (+ its padding)
    let mut camera = latest.first().map_or(0, |r| area.left + padding - r.left);
    let center = |camera: &mut i32| *camera = fx + fw / 2 - view / 2;
    let visible = fx >= camera && fx + fw <= camera + view;
    if CENTER_ONCE.swap(false, Ordering::SeqCst) || config.center == Center::Always {
        center(&mut camera);
    } else if !visible {
        // on-overflow: centred when the column can't share the screen with the neighbour it came from
        let fits_with_neighbour = |n: usize| px.get(n).is_some_and(|w| w + fw <= view);
        if config.center == Center::OnOverflow && !(f > 0 && fits_with_neighbour(f - 1)) && !fits_with_neighbour(f + 1) {
            center(&mut camera);
        } else if fx < camera {
            camera = fx;
        } else {
            camera = fx + fw - view;
        }
    }
    if config.center != Center::Always {
        // the strip never scrolls past its ends while it is wider than the screen
        camera = camera.clamp(0, (total - view).max(0));
        if total <= view {
            camera = 0;
        }
    }

    xs.iter()
        .zip(&px)
        .map(|(x, w)| {
            let mut rect = Rect { left: area.left + x - camera, top: area.top, right: *w, bottom: area.bottom };
            rect.add_padding(padding);
            rect
        })
        .collect()
}

// ------------------------------------------------------------------ niri's actions

/// `niri <action> [arg]` dispatcher (from config.kdl binds, or `bind = ALT, R, niri, switch-preset-column-width`).
/// True when it was a niri action.
pub fn action(wm: &Arc<Mutex<WindowManager>>, action: &str, arg: &str) -> bool {
    // a column with more windows is a tabbed column here (komorebi's stacks)
    match action {
        "consume-window-into-column" => {
            let _ = crate::process_command::run_command(wm, crate::core::SocketMessage::StackWindow(crate::core::OperationDirection::Left));
            return true;
        }
        "expel-window-from-column" => {
            let _ = crate::process_command::run_command(wm, crate::core::SocketMessage::UnstackWindow);
            return true;
        }
        _ => {}
    }
    let config = config();
    let mut wm = wm.lock();
    let Ok(workspace) = wm.focused_workspace_mut() else { return false };
    let view = workspace.globals.work_area.right.max(1);
    let presets: Vec<f32> = config.presets.iter().map(|w| w.proportion(view)).collect();
    let default = config.default_width.proportion(view);
    let Some(container) = workspace.focused_container_mut() else { return false };
    let current = container.column_width.unwrap_or(default);

    match action {
        "switch-preset-column-width" | "switch-preset-column-width-back" => {
            if presets.is_empty() {
                return true;
            }
            let back = action.ends_with("-back");
            // the next preset after the current width (or before it, going back)
            let next = if back {
                presets.iter().rev().find(|p| **p < current - 0.01).copied().unwrap_or(*presets.last().unwrap())
            } else {
                presets.iter().find(|p| **p > current + 0.01).copied().unwrap_or(presets[0])
            };
            container.column_width = Some(next);
        }
        "maximize-column" => {
            container.column_width = if current > 0.99 { None } else { Some(1.0) };
        }
        "reset-window-width" | "reset-column-width" => container.column_width = None,
        "set-column-width" => {
            // "50%", "+10%", "-10%", "1280", "+100"
            let arg = arg.trim().trim_matches('"');
            let relative = arg.starts_with('+') || arg.starts_with('-');
            let number = arg.trim_start_matches('+').trim_end_matches('%');
            let Ok(value) = number.parse::<f32>() else { return true };
            let share = if arg.ends_with('%') { value / 100.0 } else { value / view as f32 };
            let width = if relative { current + share } else { share };
            container.column_width = Some(width.clamp(0.05, 1.0));
        }
        "center-column" | "center-visible-columns" => CENTER_ONCE.store(true, Ordering::SeqCst),
        _ => return false,
    }
    let _ = workspace.update();
    true
}

// ------------------------------------------------------------------ config.kdl

/// A KDL node: name, positional arguments, properties and children
#[derive(Debug, Default, Clone)]
struct Node {
    name: String,
    args: Vec<String>,
    props: Vec<(String, String)>,
    children: Vec<Node>,
}

impl Node {
    fn child(&self, name: &str) -> Option<&Node> {
        self.children.iter().find(|c| c.name == name)
    }
    fn arg(&self) -> Option<&str> {
        self.args.first().map(String::as_str)
    }
    fn prop(&self, name: &str) -> Option<&str> {
        self.props.iter().find(|(k, _)| k == name).map(|(_, v)| v.as_str())
    }
}

/// Enough of KDL for niri's config: nodes, quoted and raw strings, numbers, `key=value`, `{ children }`, `;`,
/// `//` and `/* */` comments and `/-` (comment out the next node)
fn parse_kdl(text: &str) -> Vec<Node> {
    let chars: Vec<char> = text.chars().collect();
    let mut pos = 0;
    parse_nodes(&chars, &mut pos, false)
}

fn skip_space(c: &[char], pos: &mut usize, newlines: bool) {
    while *pos < c.len() {
        match c[*pos] {
            ' ' | '\t' | '\r' => *pos += 1,
            '\n' if newlines => *pos += 1,
            '\\' if c.get(*pos + 1).is_some_and(|n| *n == '\n' || *n == '\r') => *pos += 2, // line continuation
            '/' if c.get(*pos + 1) == Some(&'/') => {
                while *pos < c.len() && c[*pos] != '\n' {
                    *pos += 1;
                }
            }
            '/' if c.get(*pos + 1) == Some(&'*') => {
                *pos += 2;
                while *pos + 1 < c.len() && !(c[*pos] == '*' && c[*pos + 1] == '/') {
                    *pos += 1;
                }
                *pos += 2;
            }
            _ => return,
        }
    }
}

fn parse_token(c: &[char], pos: &mut usize) -> String {
    let mut out = String::new();
    if c[*pos] == '"' {
        *pos += 1;
        while *pos < c.len() && c[*pos] != '"' {
            if c[*pos] == '\\' && *pos + 1 < c.len() {
                *pos += 1;
                out.push(match c[*pos] {
                    'n' => '\n',
                    't' => '\t',
                    other => other,
                });
            } else {
                out.push(c[*pos]);
            }
            *pos += 1;
        }
        *pos += 1;
    } else if c[*pos] == 'r' && matches!(c.get(*pos + 1), Some('"') | Some('#')) {
        // raw string r"..." / r#"..."#
        *pos += 1;
        let mut hashes = 0;
        while c.get(*pos) == Some(&'#') {
            hashes += 1;
            *pos += 1;
        }
        *pos += 1;
        while *pos < c.len() {
            if c[*pos] == '"' && (0..hashes).all(|i| c.get(*pos + 1 + i) == Some(&'#')) {
                *pos += 1 + hashes;
                break;
            }
            out.push(c[*pos]);
            *pos += 1;
        }
    } else {
        while *pos < c.len() && !matches!(c[*pos], ' ' | '\t' | '\r' | '\n' | ';' | '{' | '}' | '=') {
            out.push(c[*pos]);
            *pos += 1;
        }
    }
    out
}

fn parse_nodes(c: &[char], pos: &mut usize, nested: bool) -> Vec<Node> {
    let mut nodes = vec![];
    loop {
        skip_space(c, pos, true);
        while *pos < c.len() && c[*pos] == ';' {
            *pos += 1;
            skip_space(c, pos, true);
        }
        if *pos >= c.len() {
            return nodes;
        }
        if c[*pos] == '}' {
            if nested {
                *pos += 1;
            } else {
                *pos += 1; // stray brace at the top level: skip it
                continue;
            }
            return nodes;
        }
        let commented = c[*pos] == '/' && c.get(*pos + 1) == Some(&'-');
        if commented {
            *pos += 2;
            skip_space(c, pos, true);
        }
        let mut node = Node { name: parse_token(c, pos), ..Default::default() };
        loop {
            skip_space(c, pos, false);
            if *pos >= c.len() || matches!(c[*pos], '\n' | ';' | '}') {
                break;
            }
            if c[*pos] == '{' {
                *pos += 1;
                node.children = parse_nodes(c, pos, true);
                break;
            }
            if c[*pos] == '/' && c.get(*pos + 1) == Some(&'-') {
                // a commented-out argument or block
                *pos += 2;
                skip_space(c, pos, false);
                if c.get(*pos) == Some(&'{') {
                    *pos += 1;
                    let _ = parse_nodes(c, pos, true);
                } else {
                    let _ = parse_token(c, pos);
                }
                continue;
            }
            let token = parse_token(c, pos);
            if c.get(*pos) == Some(&'=') {
                *pos += 1;
                let value = parse_token(c, pos);
                node.props.push((token, value));
            } else if !token.is_empty() {
                node.args.push(token);
            } else {
                *pos += 1; // something unexpected: move on
            }
        }
        if !commented && !node.name.is_empty() {
            nodes.push(node);
        }
    }
}

/// niri key names -> Hyprland's ("Mod+Shift+Left" -> ("ALT SHIFT", "left"))
fn keys(combo: &str) -> Option<(String, String)> {
    let parts: Vec<&str> = combo.split('+').collect();
    let (key, mods) = parts.split_last()?;
    if key.starts_with("Wheel") || key.starts_with("Touchpad") || key.starts_with("Mouse") {
        return None; // pointer binds: not on Windows yet
    }
    let mods = mods
        .iter()
        .map(|m| match m.to_ascii_lowercase().as_str() {
            // Mod is Super on niri; Aether's tiling keys are Alt (Super combinations belong to Windows)
            "mod" | "alt" => "ALT",
            "super" | "win" => "SUPER",
            "ctrl" | "control" => "CTRL",
            "shift" => "SHIFT",
            _ => "ALT",
        })
        .fold(Vec::<&str>::new(), |mut seen, m| {
            if !seen.contains(&m) {
                seen.push(m); // Mod+Alt is just Alt here
            }
            seen
        })
        .join(" ");
    let key = match *key {
        "Left" => "left",
        "Right" => "right",
        "Up" => "up",
        "Down" => "down",
        "Return" | "Enter" => "Return",
        "Space" | "space" => "space",
        "Comma" | "comma" => "comma",
        "Period" | "period" => "period",
        "Minus" | "minus" => "minus",
        "Equal" | "equal" => "equal",
        "Slash" | "slash" => "slash",
        "BracketLeft" | "bracketleft" => "bracketleft",
        "BracketRight" | "bracketright" => "bracketright",
        "Tab" => "Tab",
        "Escape" => "Escape",
        "Home" => "Home",
        "End" => "End",
        "Page_Up" => "Prior",
        "Page_Down" => "Next",
        "Print" => "Print",
        other => other,
    };
    Some((mods, key.to_string()))
}

/// a niri action -> a Hyprland dispatcher line ("dispatcher, args"), or None when Windows has no such thing
fn dispatcher(action: &Node) -> Option<String> {
    let arg = action.arg().unwrap_or("");
    Some(match action.name.as_str() {
        "spawn" => format!("exec, {}", action.args.join(" ")),
        "spawn-sh" => format!("exec, {arg}"),
        "close-window" => "killactive,".into(),
        "focus-column-left" | "focus-column-or-monitor-left" | "focus-window-or-monitor-left" => "movefocus, l".into(),
        "focus-column-right" | "focus-column-or-monitor-right" | "focus-window-or-monitor-right" => "movefocus, r".into(),
        "focus-window-up" | "focus-window-or-workspace-up" => "movefocus, u".into(),
        "focus-window-down" | "focus-window-or-workspace-down" => "movefocus, d".into(),
        "move-column-left" | "move-column-left-or-to-monitor-left" => "swapwindow, l".into(),
        "move-column-right" | "move-column-right-or-to-monitor-right" => "swapwindow, r".into(),
        "move-window-up" | "move-window-up-or-to-workspace-up" => "swapwindow, u".into(),
        "move-window-down" | "move-window-down-or-to-workspace-down" => "swapwindow, d".into(),
        "focus-monitor-left" => "focusmonitor, l".into(),
        "focus-monitor-right" => "focusmonitor, r".into(),
        "move-column-to-monitor-left" => "movewindow, mon:l".into(),
        "move-column-to-monitor-right" => "movewindow, mon:r".into(),
        "focus-workspace" => format!("workspace, {arg}"),
        "focus-workspace-down" => "workspace, e+1".into(),
        "focus-workspace-up" => "workspace, e-1".into(),
        "move-column-to-workspace" | "move-window-to-workspace" => format!("movetoworkspace, {arg}"),
        "move-column-to-workspace-down" | "move-window-to-workspace-down" => "movetoworkspace, e+1".into(),
        "move-column-to-workspace-up" | "move-window-to-workspace-up" => "movetoworkspace, e-1".into(),
        "toggle-window-floating" => "togglefloating,".into(),
        "fullscreen-window" | "toggle-windowed-fullscreen" => "fullscreen, 0".into(),
        "maximize-column" => "niri, maximize-column".into(),
        "center-column" | "center-visible-columns" => "niri, center-column".into(),
        "switch-preset-column-width" => "niri, switch-preset-column-width".into(),
        "switch-preset-column-width-back" => "niri, switch-preset-column-width-back".into(),
        "reset-window-height" | "reset-column-width" => "niri, reset-column-width".into(),
        "set-column-width" => format!("niri, set-column-width {arg}"),
        // a column with more windows is a tabbed column here (komorebi stacks)
        "consume-window-into-column" | "consume-or-expel-window-left" => "niri, consume-window-into-column".into(),
        "expel-window-from-column" | "consume-or-expel-window-right" => "niri, expel-window-from-column".into(),
        "toggle-overview" | "open-overview" => "overview,".into(),
        "screenshot" | "screenshot-screen" | "screenshot-window" => "exec, snippingtool /clip".into(),
        "quit" | "power-off-monitors" | "show-hotkey-overlay" | "suspend" => return None,
        _ => return None,
    })
}

fn colour(value: &str) -> Option<String> {
    let hex = value.trim().trim_start_matches('#');
    match hex.len() {
        6 => Some(format!("rgb({hex})")),
        8 => Some(format!("rgba({hex})")),
        _ => None,
    }
}

/// niri curve names -> Hyprland curves
fn curve(name: &str) -> &'static str {
    match name {
        "linear" => "linear",
        "ease-out-quad" | "ease-out-cubic" => "default",
        "ease-out-expo" => "easeOutQuint",
        _ => "default",
    }
}

/// a niri spring -> (Hyprland speed in 100 ms steps, bouncy). Mass 1: settles in about 4 / (damping * sqrt(stiffness)) s;
/// a damping ratio under 0.8 overshoots visibly. Custom shaders (GLSL) are ignored: Windows windows are DWM's.
fn spring_feel(spring: &Node) -> (f32, bool) {
    let damping = spring.prop("damping-ratio").and_then(|d| d.parse::<f32>().ok()).unwrap_or(1.0).max(0.1);
    let stiffness = spring.prop("stiffness").and_then(|s| s.parse::<f32>().ok()).unwrap_or(800.0).max(1.0);
    let settle = 4.0 / (damping.min(1.0) * stiffness.sqrt());
    ((settle * 10.0).clamp(1.5, 8.0), damping < 0.8)
}

/// `include "other.kdl"`: the included file's nodes take the include's place, path relative to the including file.
/// Missing files are skipped; 8 levels at most.
fn expand_includes(nodes: Vec<Node>, dir: &std::path::Path, depth: u32) -> Vec<Node> {
    let mut out = vec![];
    for node in nodes {
        if node.name != "include" {
            out.push(node);
            continue;
        }
        let Some(file) = node.arg() else { continue };
        let path = dir.join(file);
        match std::fs::read_to_string(&path) {
            Ok(text) if depth < 8 => {
                let sub = path.parent().unwrap_or(dir).to_path_buf();
                out.extend(expand_includes(parse_kdl(&text), &sub, depth + 1));
            }
            _ => tracing::warn!("niri: include {} not read", path.display()),
        }
    }
    out
}

/// config.kdl -> hyprland.conf text + the niri column settings
fn translate(nodes: &[Node]) -> (String, NiriConfig) {
    let mut out = String::from("# translated from config.kdl by AetherWM\ngeneral {\n  layout = scrolling\n");
    let mut config = NiriConfig::default();
    let layout = nodes.iter().find(|n| n.name == "layout");
    if let Some(layout) = layout {
        if let Some(gaps) = layout.child("gaps").and_then(|g| g.arg()).and_then(|g| g.parse::<f32>().ok()) {
            let _ = writeln!(out, "  gaps_in = {}\n  gaps_out = {}", (gaps / 2.0).round(), gaps.round());
        }
        // the focus ring (or border) is AetherWM's border
        let ring = layout.child("focus-ring").filter(|r| r.child("off").is_none()).or_else(|| layout.child("border"));
        if let Some(ring) = ring {
            if let Some(w) = ring.child("width").and_then(|w| w.arg()) {
                let _ = writeln!(out, "  border_size = {w}");
            }
            if let Some(c) = ring.child("active-color").and_then(|c| c.arg()).and_then(colour) {
                let _ = writeln!(out, "  col.active_border = {c}");
            }
            if let Some(c) = ring.child("inactive-color").and_then(|c| c.arg()).and_then(colour) {
                let _ = writeln!(out, "  col.inactive_border = {c}");
            }
        }
        config.center = match layout.child("center-focused-column").and_then(|c| c.arg()) {
            Some("always") => Center::Always,
            Some("on-overflow") => Center::OnOverflow,
            _ => Center::Never,
        };
        // a flag node (`always-center-single-column`), or with `false` to turn it off
        config.center_single = layout.child("always-center-single-column").is_some_and(|c| c.arg() != Some("false"));
    }
    // niri never stretches a lone column
    config.fill_single = false;
    if let Some(layout) = layout {
        let widths = |node: &Node| {
            node.children
                .iter()
                .filter_map(|w| {
                    let v = w.arg()?.parse::<f32>().ok()?;
                    Some(match w.name.as_str() {
                        "fixed" => Width::Fixed(v as i32),
                        _ => Width::Proportion(v),
                    })
                })
                .collect::<Vec<_>>()
        };
        if let Some(presets) = layout.child("preset-column-widths").map(widths).filter(|p| !p.is_empty()) {
            config.presets = presets;
        }
        if let Some(default) = layout.child("default-column-width").map(widths).and_then(|d| d.first().copied()) {
            config.default_width = default;
        }
    }
    out.push_str("}\n");

    // window-rule without a match: geometry-corner-radius is every window's corner (Windows 11 rounding)
    let radius = nodes
        .iter()
        .filter(|n| n.name == "window-rule" && n.child("match").is_none())
        .find_map(|n| n.child("geometry-corner-radius").and_then(|r| r.arg()).and_then(|r| r.parse::<f32>().ok()));
    if let Some(radius) = radius {
        let _ = writeln!(out, "decoration {{\n  rounding = {}\n}}", radius.round());
    }

    // animations: off, or the open / close / move / workspace leaves with their duration
    if let Some(animations) = nodes.iter().find(|n| n.name == "animations") {
        out.push_str("animations {\n  bezier = niriBounce, 0.34, 1.4, 0.64, 1.0\n");
        if animations.child("off").is_some() {
            out.push_str("  enabled = no\n");
        } else {
            for (niri, hypr) in [
                ("window-open", "windowsIn"),
                ("window-close", "windowsOut"),
                ("window-movement", "windowsMove"),
                ("window-resize", "windowsMove"),
                ("workspace-switch", "workspaces"),
            ] {
                let Some(leaf) = animations.child(niri) else { continue };
                if leaf.child("off").is_some() {
                    let _ = writeln!(out, "  animation = {hypr}, 0, 1, default");
                    continue;
                }
                let ms = leaf.child("duration-ms").and_then(|d| d.arg()).and_then(|d| d.parse::<f32>().ok());
                let mut curve = leaf.child("curve").and_then(|c| c.arg()).map_or("default", curve);
                let spring = leaf.child("spring").map(spring_feel);
                if let Some((_, bouncy)) = spring {
                    curve = if bouncy { "niriBounce" } else { "easeOutQuint" };
                }
                // springs have no duration: how long this spring takes to settle
                let speed = ms.map_or(spring.map_or(2.5, |(s, _)| s), |ms| ms / 100.0);
                let style = match niri {
                    "window-open" | "window-close" => ", popin 80%",
                    _ => "",
                };
                let _ = writeln!(out, "  animation = {hypr}, 1, {speed:.1}, {curve}{style}");
            }
        }
        out.push_str("}\n");
    }

    // binds
    if let Some(binds) = nodes.iter().find(|n| n.name == "binds") {
        for bind in &binds.children {
            let Some((mods, key)) = keys(&bind.name) else {
                let _ = writeln!(out, "# {} - pointer binds are not on Windows yet", bind.name);
                continue;
            };
            let Some(action) = bind.children.first() else { continue };
            match dispatcher(action) {
                Some(line) => {
                    let _ = writeln!(out, "bind = {mods}, {key}, {line}");
                }
                None => {
                    let _ = writeln!(out, "# {} {} - not available on Windows", bind.name, action.name);
                }
            }
        }
    }

    // window rules: match app-id (the exe on Windows) / title; open-floating, open-maximized
    for rule in nodes.iter().filter(|n| n.name == "window-rule") {
        let matchers: Vec<String> = rule
            .children
            .iter()
            .filter(|c| c.name == "match")
            .flat_map(|m| {
                m.props.iter().filter_map(|(k, v)| match k.as_str() {
                    "app-id" => Some(format!("class:{v}")),
                    "title" => Some(format!("title:{v}")),
                    _ => None,
                })
            })
            .collect();
        for matcher in &matchers {
            if rule.child("open-floating").is_some_and(|c| c.arg() != Some("false")) {
                let _ = writeln!(out, "windowrule = float, {matcher}");
            }
            if rule.child("open-maximized").is_some_and(|c| c.arg() != Some("false")) {
                let _ = writeln!(out, "windowrule = maximize, {matcher}");
            }
            // Aether extras, same as hyprland.conf: noanim / animation "popin 90%" / animspeed 2
            if rule.child("noanim").is_some_and(|c| c.arg() != Some("false")) {
                let _ = writeln!(out, "windowrule = noanim, {matcher}");
            }
            if let Some(style) = rule.child("animation").and_then(|c| c.arg()) {
                let _ = writeln!(out, "windowrule = animation {style}, {matcher}");
            }
            if let Some(speed) = rule.child("animspeed").and_then(|c| c.arg()) {
                let _ = writeln!(out, "windowrule = animspeed {speed}, {matcher}");
            }
        }
        // Aether: title-bar colours (`caption "#303030" "#ffffff"`); a rule with no match = every window
        // written without "#": in hyprland.conf text "#" starts a comment
        if let Some(colours) = rule.child("caption").map(|c| c.args.iter().map(|a| a.trim_start_matches('#')).collect::<Vec<_>>().join(" ")) {
            let all = vec!["class:.*".to_string()];
            for matcher in if matchers.is_empty() { &all } else { &matchers } {
                let _ = writeln!(out, "windowrule = caption {colours}, {matcher}");
            }
        }
    }

    (out, config)
}

/// Aether's starter config.kdl (written when there is none): niri's keys with Mod = Alt
pub const STARTER: &str = r##"// AetherWM in niri mode (aetherwm --niri). Like niri: every window is a column on an endless strip.
// Mod is Alt on Windows. Save this file and AetherWM reloads it.
layout {
    gaps 12
    center-focused-column "never"
    preset-column-widths {
        proportion 0.33333
        proportion 0.5
        proportion 0.66667
    }
    default-column-width { proportion 0.5; }
    focus-ring {
        width 2
        active-color "#d0bcff"
        inactive-color "#49454f"
    }
}

// per-app animations (Aether): window-rule { match app-id="Discord"; noanim; }
//   or animation "popin 90%" / animspeed 2 inside a window-rule
animations {
    window-open { duration-ms 300; curve "ease-out-expo"; }
    window-close { duration-ms 220; curve "ease-out-quad"; }
    window-movement { duration-ms 280; curve "ease-out-expo"; }
}

binds {
    Mod+Return { spawn "wt"; }
    Mod+Q { close-window; }
    Mod+F4 { close-window; }

    Mod+H { focus-column-left; }
    Mod+L { focus-column-right; }
    Mod+J { focus-window-down; }
    Mod+K { focus-window-up; }
    Mod+Left  { focus-column-left; }
    Mod+Right { focus-column-right; }

    Mod+Shift+H { move-column-left; }
    Mod+Shift+L { move-column-right; }

    Mod+R { switch-preset-column-width; }
    Mod+Shift+R { switch-preset-column-width-back; }
    Mod+F { maximize-column; }
    Mod+C { center-column; }
    Mod+Minus { set-column-width "-10%"; }
    Mod+Equal { set-column-width "+10%"; }

    Mod+BracketLeft  { consume-or-expel-window-left; }
    Mod+BracketRight { consume-or-expel-window-right; }
    Mod+T { toggle-window-floating; }
    Mod+Shift+F { fullscreen-window; }
    Mod+O { toggle-overview; }

    Mod+1 { focus-workspace 1; }
    Mod+2 { focus-workspace 2; }
    Mod+3 { focus-workspace 3; }
    Mod+4 { focus-workspace 4; }
    Mod+5 { focus-workspace 5; }
    Mod+Shift+1 { move-column-to-workspace 1; }
    Mod+Shift+2 { move-column-to-workspace 2; }
    Mod+Shift+3 { move-column-to-workspace 3; }
    Mod+Shift+4 { move-column-to-workspace 4; }
    Mod+Shift+5 { move-column-to-workspace 5; }
}
"##;

/// config.kdl as a Hyprland config (written from STARTER when missing); also sets the niri column settings
pub fn load_as_hypr() -> crate::hypr::conf::HyprConf {
    let path = config_path();
    if !path.is_file() {
        if let Some(dir) = path.parent() {
            let _ = std::fs::create_dir_all(dir);
        }
        let _ = std::fs::write(&path, STARTER);
        tracing::info!("niri: wrote a starter config to {}", path.display());
    }
    let text = std::fs::read_to_string(&path).unwrap_or_else(|_| STARTER.to_string());
    let dir = path.parent().unwrap_or(std::path::Path::new(".")).to_path_buf();
    let (hypr, config) = translate(&expand_includes(parse_kdl(&text), &dir, 0));
    set_config(config);
    tracing::info!("niri: config.kdl translated:\n{hypr}");
    crate::hypr::conf::HyprConf::parse_str(&hypr, path.parent().unwrap_or(std::path::Path::new(".")))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn starter_translates() {
        let (hypr, config) = translate(&parse_kdl(STARTER));
        assert!(hypr.contains("layout = scrolling"));
        assert!(hypr.contains("gaps_in = 6"));
        assert!(hypr.contains("bind = ALT, R, niri, switch-preset-column-width"));
        assert!(hypr.contains("bind = ALT SHIFT, H, swapwindow, l"));
        assert!(hypr.contains("bind = ALT, Return, exec, wt"));
        assert!(hypr.contains("animation = windowsIn, 1, 3.0, easeOutQuint, popin 80%"));
        assert_eq!(config.presets.len(), 3);
        assert_eq!(config.default_width, Width::Proportion(0.5));
    }

    #[test]
    fn springs_rounding_and_alt_mod() {
        let kdl = r##"
window-rule { geometry-corner-radius 20; caption "#303030" "#ffffff"; }
animations { window-open { spring damping-ratio=0.55 stiffness=600 epsilon=0.0001; } }
binds { Mod+Alt+H { move-column-left; } }
"##;
        let (hypr, _) = translate(&parse_kdl(kdl));
        assert!(hypr.contains("rounding = 20"));
        assert!(hypr.contains("windowrule = caption 303030 ffffff, class:.*"), "{hypr}");
        assert_eq!(crate::hypr::rules::caption_for_test("caption #303030 #ffffff"), Some((0x303030, 0xffffff, 0x303030)));
        assert!(hypr.contains("animation = windowsIn, 1, 3.0, niriBounce, popin 80%"), "{hypr}");
        assert!(hypr.contains("bind = ALT, H, swapwindow, l"));
    }

    #[test]
    fn columns_scroll_only_as_needed() {
        let area = Rect { left: 0, top: 0, right: 1000, bottom: 800 };
        // three half-width columns, focus on the last: the view moves right by one column
        let layout = columns(&area, &[None, None, None], 2, &[], 0);
        assert_eq!(layout[2].left, 500);
        assert_eq!(layout[0].left, -500);
        // focus back on the middle one: it is already on screen, nothing moves
        let again = columns(&area, &[None, None, None], 1, &layout, 0);
        assert_eq!(again[1].left, layout[1].left);
    }

    #[test]
    fn lone_column_fills_or_centres() {
        let area = Rect { left: 100, top: 0, right: 1000, bottom: 800 };
        // Hyprland mode (default config): the one window fills the screen
        set_config(NiriConfig::default());
        let one = columns(&area, &[None], 0, &[], 0);
        assert_eq!((one[0].left, one[0].right), (100, 1000));
        // a width set by hand stays, at the left like Hyprland
        let set = columns(&area, &[Some(0.5)], 0, &[], 0);
        assert_eq!((set[0].left, set[0].right), (100, 500));
        // niri with always-center-single-column: half width, in the middle
        let (_, config) = translate(&parse_kdl("layout { always-center-single-column }"));
        assert!(config.center_single && !config.fill_single);
        set_config(config);
        let mid = columns(&area, &[None], 0, &[], 0);
        assert_eq!((mid[0].left, mid[0].right), (350, 500));
        // two columns: left-aligned as before
        let two = columns(&area, &[None, None], 0, &[], 0);
        assert_eq!(two[0].left, 100);
        set_config(NiriConfig::default());
    }
}
