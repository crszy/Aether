//! Hyprland's window rules and workspace rules.
//!
//! Window rules (`windowrule` / `windowrulev2`, old and new syntax, and hyprland.lua's hl.window_rule) apply when a
//! window opens: float, tile, workspace N [silent], monitor N, size W H, move X Y, center, fullscreen, maximize.
//! Matching: `class` (the exe name as written, lower case, or the Win32 window class), `title`, `initialClass`,
//! `initialTitle`, with Hyprland's `negative:` prefix. Regexes match anywhere unless anchored, like Hyprland.
//!
//! Workspace rules (`workspace = 3, gapsin:2, gapsout:8, defaultName:web, on-created-empty:kitty`): gaps and names
//! apply when the config loads; on-created-empty runs when you go to that workspace while it is empty.

use std::sync::Arc;
use std::sync::LazyLock;
use std::sync::OnceLock;

use crossbeam_channel::Sender;
use parking_lot::Mutex;
use parking_lot::RwLock;
use regex::Regex;

use super::conf::HyprConf;
use super::conf::WindowRule;
use crate::Window;
use crate::core::Rect;
use crate::core::SocketMessage;
use crate::window_manager::WindowManager;
use crate::windows_api::WindowsApi;

#[derive(Debug, Clone)]
struct Matcher {
    field: String,
    regex: Regex,
    negative: bool,
}

#[derive(Debug, Clone)]
struct Compiled {
    effect: String,
    matchers: Vec<Matcher>,
}

#[derive(Debug, Clone, Default)]
pub struct WorkspaceRule {
    pub id: i64,
    pub gaps_in: Option<i32>,
    pub gaps_out: Option<i32>,
    pub name: Option<String>,
    pub on_created_empty: Option<String>,
}

static RULES: RwLock<Vec<Compiled>> = RwLock::new(Vec::new());
static WORKSPACE_RULES: RwLock<Vec<WorkspaceRule>> = RwLock::new(Vec::new());
static NEW_WINDOWS: OnceLock<Sender<isize>> = OnceLock::new();
/// the last workspace on-created-empty ran for (so it runs once per visit)
static LAST_EMPTY: LazyLock<Mutex<Option<i64>>> = LazyLock::new(|| Mutex::new(None));
/// the workspace last reported as shown, so returning to one that stayed empty runs its command again
static LAST_SHOWN: LazyLock<Mutex<Option<i64>>> = LazyLock::new(|| Mutex::new(None));

fn compile(rule: &WindowRule) -> Option<Compiled> {
    let mut matchers = Vec::new();
    for (field, pattern) in &rule.matchers {
        let (negative, pattern) = match pattern.strip_prefix("negative:") {
            Some(rest) => (true, rest),
            None => (false, pattern.as_str()),
        };
        let field = field.trim().to_ascii_lowercase().replace('_', "");
        // window state matchers (floating:1, fullscreen:1, workspace:...) are not known when a window opens
        if !matches!(field.as_str(), "class" | "title" | "initialclass" | "initialtitle") {
            return None;
        }
        let regex = Regex::new(pattern).ok()?;
        matchers.push(Matcher { field, regex, negative });
    }
    Some(Compiled { effect: rule.rule.trim().to_string(), matchers })
}

pub fn set_rules(window_rules: &[WindowRule], workspace_rules: Vec<WorkspaceRule>) -> usize {
    let compiled: Vec<Compiled> = window_rules.iter().filter_map(compile).collect();
    let count = compiled.len();
    let has_glass = compiled.iter().any(|rule| backdrop_for(std::slice::from_ref(&rule.effect)).is_some() || caption_for(std::slice::from_ref(&rule.effect)).is_some());
    *RULES.write() = compiled;
    *WORKSPACE_RULES.write() = workspace_rules;
    // glass rules also reach the windows that are already open (and leave the ones a removed rule had glassed)
    if !cfg!(test) && (has_glass || !GLASSED.lock().is_empty() || !CAPTIONED.lock().is_empty()) {
        let _ = std::thread::Builder::new().name("hypr-glass".into()).spawn(reglass_open_windows);
    }
    count
}

// ---- Aether: glass backdrops (`windowrule = acrylic, class:...` / `mica` / `mica-alt`, `... light`, `... off`) ----
// Windows 11's own system backdrop (DWMWA_SYSTEMBACKDROP_TYPE) behind the whole window, set from outside like
// MicaForEveryone does. It shows where the app draws see-through pixels (eg. alacritty's window.opacity).

/// what a glassed window had before the rule, so removing the rule puts it back (a rule forces dark mode for the
/// acrylic's tint; leaving it on a window that was not dark was a visible leftover)
#[derive(Clone, Copy)]
struct GlassState {
    fill: bool,
    dark: Option<i32>,
}

/// windows this process gave a backdrop to (so a removed rule can take it off again)
static GLASSED: LazyLock<Mutex<std::collections::HashMap<isize, GlassState>>> =
    LazyLock::new(|| Mutex::new(std::collections::HashMap::new()));

/// the backdrop the effects ask for: (DWMSBT type: 2 mica, 3 acrylic, 4 mica-alt; dark; fill), the last one wins.
/// `fill` also extends the frame over the whole window (for apps that draw black where they mean see-through); off by
/// default, as it makes Windows draw ghost caption buttons on borderless windows (alacritty, 2026-11-21)
fn backdrop_for(effects: &[String]) -> Option<(i32, bool, bool)> {
    let mut out = None;
    for effect in effects {
        let mut words = effect.split_whitespace();
        let kind = match words.next().unwrap_or("").to_ascii_lowercase().as_str() {
            "acrylic" | "glass" => 3,
            "mica" => 2,
            "mica-alt" | "micaalt" | "tabbed" => 4,
            _ => continue,
        };
        let (mut on, mut dark, mut fill) = (true, true, false);
        for word in words {
            match word.to_ascii_lowercase().as_str() {
                "0" | "off" | "false" | "no" => on = false,
                "light" => dark = false,
                "dark" => dark = true,
                "fill" => fill = true,
                _ => {}
            }
        }
        out = if on { Some((kind, dark, fill)) } else { None };
    }
    out
}

/// effects that only change how a window looks or animates (no reason to focus it for them)
fn is_passive(effect: &str) -> bool {
    let name = effect.split_whitespace().next().unwrap_or("").to_ascii_lowercase();
    matches!(name.as_str(), "acrylic" | "glass" | "mica" | "mica-alt" | "micaalt" | "tabbed" | "noanim" | "animation" | "animspeed" | "caption" | "nosnapshot")
}

#[repr(C)]
struct Margins {
    left: i32,
    right: i32,
    top: i32,
    bottom: i32,
}

type ExtendFrame = unsafe extern "system" fn(isize, *const Margins) -> i32;

/// dwmapi's DwmExtendFrameIntoClientArea (looked up at run time: the windows crate only has it with Win32_UI_Controls)
fn extend_frame(hwnd: isize, all: bool) {
    use windows::Win32::System::LibraryLoader::GetProcAddress;
    use windows::Win32::System::LibraryLoader::LoadLibraryW;
    static PROC: OnceLock<Option<ExtendFrame>> = OnceLock::new();
    let proc = PROC.get_or_init(|| unsafe {
        let module = LoadLibraryW(windows::core::w!("dwmapi.dll")).ok()?;
        let found = GetProcAddress(module, windows::core::s!("DwmExtendFrameIntoClientArea"))?;
        Some(std::mem::transmute::<unsafe extern "system" fn() -> isize, ExtendFrame>(found))
    });
    if let Some(extend) = proc {
        let m = if all { -1 } else { 0 };
        let margins = Margins { left: m, right: m, top: m, bottom: m };
        let _ = unsafe { extend(hwnd, &margins) };
    }
}

/// gives `hwnd` the backdrop (or takes ours off with None)
fn set_backdrop(hwnd: isize, backdrop: Option<(i32, bool, bool)>) {
    use windows::Win32::Foundation::HWND;
    use windows::Win32::Graphics::Dwm::DWMWINDOWATTRIBUTE;
    use windows::Win32::Graphics::Dwm::DwmGetWindowAttribute;
    use windows::Win32::Graphics::Dwm::DwmSetWindowAttribute;
    const DWMWA_USE_IMMERSIVE_DARK_MODE: i32 = 20;
    const DWMWA_SYSTEMBACKDROP_TYPE: i32 = 38;
    let set = |attribute: i32, value: i32| unsafe {
        DwmSetWindowAttribute(
            HWND(hwnd as *mut core::ffi::c_void),
            DWMWINDOWATTRIBUTE(attribute),
            std::ptr::addr_of!(value).cast(),
            4,
        )
    };
    let get = |attribute: i32| -> Option<i32> {
        let mut value: i32 = 0;
        let result = unsafe {
            DwmGetWindowAttribute(HWND(hwnd as *mut core::ffi::c_void), DWMWINDOWATTRIBUTE(attribute), std::ptr::addr_of_mut!(value).cast(), 4)
        };
        result.is_ok().then_some(value)
    };
    match backdrop {
        Some((kind, dark, fill)) => {
            // remember the window's own dark mode (a second rule keeps the first memory, not the forced value)
            let previous = GLASSED.lock().get(&hwnd).map(|g| g.dark).unwrap_or_else(|| get(DWMWA_USE_IMMERSIVE_DARK_MODE));
            // the acrylic's tint follows the window's dark mode
            let _ = set(DWMWA_USE_IMMERSIVE_DARK_MODE, i32::from(dark));
            if fill {
                extend_frame(hwnd, true);
            }
            let result = set(DWMWA_SYSTEMBACKDROP_TYPE, kind);
            tracing::info!("hypr: backdrop {kind} for {hwnd}: {result:?}");
            GLASSED.lock().insert(hwnd, GlassState { fill, dark: previous });
        }
        None => {
            if let Some(state) = GLASSED.lock().remove(&hwnd) {
                let _ = set(DWMWA_SYSTEMBACKDROP_TYPE, 0); // DWMSBT_AUTO: the app's own again
                if let Some(dark) = state.dark {
                    let _ = set(DWMWA_USE_IMMERSIVE_DARK_MODE, dark);
                }
                if state.fill {
                    extend_frame(hwnd, false);
                }
            }
        }
    }
}

/// a new window: its glass rule, straight away (before the open animation's first frames where possible)
fn glass_window(hwnd: isize) {
    if !WindowsApi::is_window(hwnd) {
        return;
    }
    let window = Window::from(hwnd);
    let effects = effects_for(&class_candidates(window), &window.title().unwrap_or_default());
    if let Some(backdrop) = backdrop_for(&effects) {
        set_backdrop(hwnd, Some(backdrop));
    }
    if let Some(colours) = caption_for(&effects) {
        set_caption(hwnd, Some(colours));
    }
}

extern "system" fn collect_window(
    hwnd: windows::Win32::Foundation::HWND,
    lparam: windows::Win32::Foundation::LPARAM,
) -> windows_core::BOOL {
    let list = unsafe { &mut *(lparam.0 as *mut Vec<isize>) };
    list.push(hwnd.0 as isize);
    true.into()
}

/// the config (re)loaded: every open top-level window gets its glass rule, or loses the one we gave it
fn reglass_open_windows() {
    let mut hwnds: Vec<isize> = Vec::new();
    let _ = WindowsApi::enum_windows(Some(collect_window), std::ptr::addr_of_mut!(hwnds) as isize);
    GLASSED.lock().retain(|h, _| WindowsApi::is_window(*h));
    for hwnd in hwnds {
        if !WindowsApi::is_window_visible(hwnd) {
            continue;
        }
        let window = Window::from(hwnd);
        let effects = effects_for(&class_candidates(window), &window.title().unwrap_or_default());
        match backdrop_for(&effects) {
            Some(backdrop) => set_backdrop(hwnd, Some(backdrop)),
            None => set_backdrop(hwnd, None),
        }
        set_caption(hwnd, caption_for(&effects));
    }
}

/// `workspace = 3, gapsin:2, gapsout:8, defaultName:web, on-created-empty:kitty, monitor:DP-1, default:true`
pub fn parse_workspace_rules(conf: &HyprConf) -> Vec<WorkspaceRule> {
    let mut out = Vec::new();
    for line in &conf.workspaces {
        let mut parts = line.split(',').map(str::trim);
        let Some(Ok(id)) = parts.next().map(|w| w.trim_start_matches("name:").parse::<i64>()) else { continue };
        let mut rule = WorkspaceRule { id, ..Default::default() };
        for part in parts {
            let Some((key, value)) = part.split_once(':') else { continue };
            match key.trim() {
                "gapsin" => rule.gaps_in = value.trim().split_whitespace().next().and_then(|v| v.parse().ok()),
                "gapsout" => rule.gaps_out = value.trim().split_whitespace().next().and_then(|v| v.parse().ok()),
                "defaultName" => rule.name = Some(value.trim().to_string()),
                "on-created-empty" => rule.on_created_empty = Some(value.trim().to_string()),
                _ => {}
            }
        }
        out.push(rule);
    }
    out
}

/// the effects of the rules that match a window, in order
pub fn effects_for(class_candidates: &[String], title: &str) -> Vec<String> {
    let rules = RULES.read();
    rules
        .iter()
        .filter(|rule| {
            !rule.matchers.is_empty()
                && rule.matchers.iter().all(|m| {
                    let hit = match m.field.as_str() {
                        "class" | "initialclass" => class_candidates.iter().any(|c| m.regex.is_match(c)),
                        _ => m.regex.is_match(title),
                    };
                    hit != m.negative
                })
        })
        .map(|rule| rule.effect.clone())
        .collect()
}

/// what a window's class may be called in a rule: exe name as written (Taskmgr), lower case (taskmgr), window class
fn class_candidates(window: Window) -> Vec<String> {
    let mut out = Vec::new();
    if let Ok(exe) = window.exe() {
        let stem = exe.strip_suffix(".exe").or_else(|| exe.strip_suffix(".EXE")).unwrap_or(&exe).to_string();
        out.push(stem.to_ascii_lowercase());
        out.push(stem);
    }
    if let Ok(class) = window.class() {
        out.push(class);
    }
    out
}

/// Aether: a window's own animation rules (Hyprland's `windowrule = noanim` / `animation <style>`, plus Aether's
/// `animspeed <x>`: x times faster opening / closing for that app, eg. 2 = twice as fast, 0.5 = half)
#[derive(Debug, Clone, Default, PartialEq)]
pub struct AnimRule {
    pub noanim: bool,
    pub style: Option<String>,
    pub speed: Option<f64>,
    /// Aether `nosnapshot`: drawn live while it resizes, never from a still picture (`aether:resize_snapshot`). A
    /// see-through window's picture has what was behind it baked in, so it warped and looked frozen while stretched.
    /// Windows given a backdrop (acrylic / glass / mica / tabbed) are see-through, so they get it too.
    pub nosnapshot: bool,
}

pub fn animation_rule(hwnd: isize) -> AnimRule {
    let mut out = AnimRule::default();
    if RULES.read().is_empty() {
        return out;
    }
    let window = Window::from(hwnd);
    let title = window.title().unwrap_or_default();
    for effect in effects_for(&class_candidates(window), &title) {
        let effect = effect.trim();
        let (name, arg) = effect.split_once(char::is_whitespace).unwrap_or((effect, ""));
        match name {
            "noanim" => out.noanim = !matches!(arg.trim(), "0" | "off" | "false"),
            "animation" if !arg.trim().is_empty() => out.style = Some(arg.trim().to_string()),
            "animspeed" => out.speed = arg.trim().parse::<f64>().ok().filter(|s| *s > 0.0),
            "nosnapshot" => out.nosnapshot = !matches!(arg.trim(), "0" | "off" | "false"),
            "acrylic" | "glass" | "mica" | "mica-alt" | "micaalt" | "tabbed"
                if !arg.split_whitespace().any(|w| matches!(w.to_ascii_lowercase().as_str(), "0" | "off" | "false" | "no")) =>
            {
                out.nosnapshot = true
            }
            _ => {}
        }
    }
    out
}
/// a window opened (ipc::on_state saw it): its rules run on the rules thread
pub fn window_opened(hwnd: isize) {
    if RULES.read().is_empty() && !super::actions::exec_rules_pending() {
        return;
    }
    if let Some(tx) = NEW_WINDOWS.get() {
        let _ = tx.send(hwnd);
    }
}

pub fn start(wm: Arc<Mutex<WindowManager>>) {
    if NEW_WINDOWS.get().is_some() {
        return;
    }
    let (tx, rx) = crossbeam_channel::unbounded::<isize>();
    let _ = NEW_WINDOWS.set(tx);
    std::thread::Builder::new()
        .name("hypr-rules".into())
        .spawn(move || {
            for hwnd in rx {
                glass_window(hwnd);
                // let komorebi finish placing it first
                std::thread::sleep(std::time::Duration::from_millis(120));
                apply(&wm, hwnd);
            }
        })
        .expect("could not start the window rules thread");
}

fn number(value: &str, whole: i32) -> Option<i32> {
    let value = value.trim();
    if let Some(percent) = value.strip_suffix('%') {
        return percent.trim().parse::<f32>().ok().map(|p| (whole as f32 * p / 100.0).round() as i32);
    }
    value.parse::<f32>().ok().map(|v| v.round() as i32)
}

fn apply(wm: &Arc<Mutex<WindowManager>>, hwnd: isize) {
    if !WindowsApi::is_window(hwnd) {
        return;
    }
    let window = Window::from(hwnd);
    let mut effects = effects_for(&class_candidates(window), &window.title().unwrap_or_default());
    effects.extend(super::actions::take_exec_rules(hwnd));
    if effects.is_empty() {
        return;
    }
    tracing::info!("hypr: rules for {hwnd} ({}): {effects:?}", window.exe().unwrap_or_default());
    // glass and animation rules are done elsewhere (glass_window, the animator): nothing to focus the window for
    let effects: Vec<String> = effects.into_iter().filter(|e| !is_passive(e)).collect();
    if effects.is_empty() {
        return;
    }

    // komorebi's commands act on the focused window: a new window normally is; make sure
    if WindowsApi::foreground_window().ok() != Some(hwnd) {
        let _ = WindowsApi::raise_and_focus_window(hwnd);
        std::thread::sleep(std::time::Duration::from_millis(60));
    }
    let floating_now = || {
        let wm = wm.lock();
        wm.focused_workspace().map(|w| w.floating_windows().iter().any(|f| f.hwnd == hwnd)).unwrap_or(false)
    };
    let work_area = || wm.lock().focused_monitor().map(|m| m.work_area_size).unwrap_or_default();

    let mut size: Option<(i32, i32)> = None;
    let mut position: Option<(i32, i32)> = None;
    let mut center = false;
    for effect in &effects {
        let mut words = effect.split_whitespace();
        let name = words.next().unwrap_or("");
        let rest: Vec<&str> = words.collect();
        match name {
            "float" | "setfloating" => {
                if !floating_now() {
                    let _ = crate::process_command::run_command(wm, SocketMessage::ToggleFloat);
                }
            }
            "tile" | "settiled" => {
                if floating_now() {
                    let _ = crate::process_command::run_command(wm, SocketMessage::ToggleFloat);
                }
            }
            "workspace" => {
                let target = rest.first().copied().unwrap_or("");
                let silent = rest.get(1) == Some(&"silent");
                let dispatcher = if silent { "movetoworkspacesilent" } else { "movetoworkspace" };
                super::ipc::run_dispatch(wm, dispatcher, target);
            }
            "monitor" => {
                if let Some(n) = rest.first().and_then(|n| n.parse::<usize>().ok()) {
                    let _ = crate::process_command::run_command(wm, SocketMessage::MoveContainerToMonitorNumber(n));
                }
            }
            "fullscreen" => super::toggle_true_fullscreen(wm),
            "maximize" => {
                let _ = crate::process_command::run_command(wm, SocketMessage::ToggleMonocle);
            }
            "size" => {
                let area = work_area();
                if let (Some(w), Some(h)) = (rest.first().and_then(|v| number(v, area.right)), rest.get(1).and_then(|v| number(v, area.bottom))) {
                    size = Some((w, h));
                }
            }
            "move" => {
                let area = work_area();
                if let (Some(x), Some(y)) = (rest.first().and_then(|v| number(v, area.right)), rest.get(1).and_then(|v| number(v, area.bottom))) {
                    position = Some((area.left + x, area.top + y));
                }
            }
            "center" => center = true,
            other => {
                if !super::actions::rule_effect(wm, hwnd, other, &rest) {
                    tracing::info!("hypr: window rule '{other}' is not done on Windows yet");
                }
            }
        }
    }

    // size / move / center: for floating windows (tiled ones get their place from the layout). komorebi places a
    // window it just floated itself, a moment later - so wait for that, then set ours
    if (size.is_some() || position.is_some() || center) && floating_now() {
        std::thread::sleep(std::time::Duration::from_millis(250));
        let area = work_area();
        let current = WindowsApi::window_rect(hwnd).unwrap_or_default();
        let (w, h) = size.unwrap_or((current.right, current.bottom));
        let (x, y) = if center {
            (area.left + (area.right - w) / 2, area.top + (area.bottom - h) / 2)
        } else {
            position.unwrap_or((current.left, current.top))
        };
        let _ = WindowsApi::position_window(hwnd, &Rect { left: x, top: y, right: w, bottom: h }, false, true);
    }
}

/// gaps and names of workspace rules, as komorebi operations (ids: 1-10 first monitor, 11-20 second, ...)
pub fn workspace_rule_messages() -> Vec<SocketMessage> {
    let mut out = Vec::new();
    for rule in WORKSPACE_RULES.read().iter() {
        let Some((m, w)) = super::ipc::workspace_of(rule.id) else { continue };
        if let Some(gap) = rule.gaps_in {
            out.push(SocketMessage::ContainerPadding(m, w, gap));
        }
        if let Some(gap) = rule.gaps_out {
            out.push(SocketMessage::WorkspacePadding(m, w, gap));
        }
        if let Some(name) = &rule.name {
            out.push(SocketMessage::WorkspaceName(m, w, name.clone()));
        }
    }
    out
}

/// the focused workspace changed (ipc::on_state): run on-created-empty when it is empty
pub fn workspace_shown(id: i64, empty: bool) {
    // leaving a workspace and coming back runs the command again, even if it stayed empty meanwhile: the old code
    // only cleared the mark when it filled up, so 3 -> 4 -> 3 never ran it a second time
    {
        let mut shown = LAST_SHOWN.lock();
        if *shown != Some(id) {
            *shown = Some(id);
            *LAST_EMPTY.lock() = None;
        }
    }
    let mut last = LAST_EMPTY.lock();
    if !empty {
        *last = None;
        return;
    }
    if *last == Some(id) {
        return;
    }
    let command = WORKSPACE_RULES.read().iter().find(|r| r.id == id).and_then(|r| r.on_created_empty.clone());
    if let Some(command) = command {
        *last = Some(id);
        super::binds::exec(&command);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn matching() {
        let conf = HyprConf::parse_str(
            "windowrule = float, class:^(Calculator|SnippingTool|Taskmgr)$\nwindowrulev2 = workspace 3 silent, class:^(discord)$\nwindowrulev2 = size 50% 50%, title:^(Picture-in-Picture)$, class:negative:^(firefox)$\nwindowrulev2 = center, floating:1, class:.*\n",
            std::path::Path::new("."),
        );
        assert_eq!(set_rules(&conf.window_rules, vec![]), 3); // floating:1 is skipped
        let taskmgr = vec!["taskmgr".to_string(), "Taskmgr".to_string(), "TaskManagerWindow".to_string()];
        assert_eq!(effects_for(&taskmgr, "Task Manager"), vec!["float".to_string()]);
        let discord = vec!["discord".to_string(), "Discord".to_string(), "Chrome_WidgetWin_1".to_string()];
        assert_eq!(effects_for(&discord, "#general"), vec!["workspace 3 silent".to_string()]);
        let zen = vec!["zen".to_string(), "Zen".to_string(), "MozillaWindowClass".to_string()];
        assert_eq!(effects_for(&zen, "Picture-in-Picture"), vec!["size 50% 50%".to_string()]);
        let firefox = vec!["firefox".to_string()];
        assert!(effects_for(&firefox, "Picture-in-Picture").is_empty());
    }

    #[test]
    fn glass_rules() {
        let e = |s: &[&str]| s.iter().map(|x| x.to_string()).collect::<Vec<_>>();
        assert_eq!(backdrop_for(&e(&["acrylic"])), Some((3, true, false)));
        assert_eq!(backdrop_for(&e(&["mica light"])), Some((2, false, false)));
        assert_eq!(backdrop_for(&e(&["mica-alt fill"])), Some((4, true, true)));
        assert_eq!(backdrop_for(&e(&["acrylic", "acrylic off"])), None);
        assert_eq!(backdrop_for(&e(&["float", "animation genie"])), None);
        assert!(is_passive("acrylic") && is_passive("animation genie") && !is_passive("float"));
    }

    #[test]
    fn workspace_rules_parse() {
        let conf = HyprConf::parse_str("workspace = 3, gapsin:2, gapsout:8 8 8 8, defaultName:web, on-created-empty:wt.exe\nworkspace = special:magic, gapsout:50\n", std::path::Path::new("."));
        let rules = parse_workspace_rules(&conf);
        assert_eq!(rules.len(), 1);
        assert_eq!((rules[0].id, rules[0].gaps_in, rules[0].gaps_out), (3, Some(2), Some(8)));
        assert_eq!(rules[0].name.as_deref(), Some("web"));
        assert_eq!(rules[0].on_created_empty.as_deref(), Some("wt.exe"));
        assert_eq!(number("50%", 1000), Some(500));
    }
}

/// `hyprctl keyword windowrule(v2) ...`: adds rules at runtime (until the next reload)
pub fn add_rules(window_rules: &[WindowRule]) -> usize {
    let compiled: Vec<Compiled> = window_rules.iter().filter_map(compile).collect();
    let count = compiled.len();
    let has_glass = compiled.iter().any(|rule| backdrop_for(std::slice::from_ref(&rule.effect)).is_some() || caption_for(std::slice::from_ref(&rule.effect)).is_some());
    RULES.write().extend(compiled);
    if has_glass {
        let _ = std::thread::Builder::new().name("hypr-glass".into()).spawn(reglass_open_windows);
    }
    count
}

// ---- Aether: title-bar colours (`windowrule = caption 303030 ffffff 1e1e1e, class:.*`, `caption off`; no `#` - it starts a comment) ----
// The app's real title bar, recoloured by Windows itself (DWMWA_CAPTION_COLOR / TEXT_COLOR / BORDER_COLOR, set from
// outside like the backdrops above) with rounded corners and dark mode - a distro's header-bar colours (Debian:
// Adwaita's #303030 header, white title). Apps that draw their own title bar (Chrome, Electron, Store apps) keep it.

/// what a recoloured window had before the rule (dark mode and corner style, which the rule forces on)
#[derive(Clone, Copy)]
struct CaptionState {
    dark: Option<u32>,
    corners: Option<u32>,
}

/// windows this process recoloured
static CAPTIONED: LazyLock<Mutex<std::collections::HashMap<isize, CaptionState>>> =
    LazyLock::new(|| Mutex::new(std::collections::HashMap::new()));

fn colorref(hex: &str) -> Option<u32> {
    let hex = hex.trim().trim_start_matches('#').trim_start_matches("rgb(").trim_start_matches("rgba(").trim_end_matches(')');
    if hex.len() < 6 {
        return None;
    }
    let v = u32::from_str_radix(&hex[..6], 16).ok()?;
    let (r, g, b) = ((v >> 16) & 0xff, (v >> 8) & 0xff, v & 0xff);
    Some(r | (g << 8) | (b << 16)) // COLORREF is 0x00BBGGRR
}

/// the caption colours the effects ask for: (caption, text, border), the last one wins; `caption off` = none
fn caption_for(effects: &[String]) -> Option<(u32, u32, u32)> {
    let mut out = None;
    for effect in effects {
        let mut words = effect.split_whitespace();
        if !words.next().unwrap_or("").eq_ignore_ascii_case("caption") {
            continue;
        }
        let rest: Vec<&str> = words.collect();
        if rest.first().is_some_and(|w| matches!(w.to_ascii_lowercase().as_str(), "off" | "0" | "no" | "false")) {
            out = None;
            continue;
        }
        // Aether: a bare `caption` is what's left of `caption #303030 ..., class:...` once hyprland.conf's `#` comment
        // ate the colours AND the class matcher - it then painted every window (light apps too) dark. Colours are
        // written without `#` (or as `##303030`); no colour = ignore the rule.
        let Some(caption) = rest.first().and_then(|c| colorref(c)) else {
            tracing::warn!("windowrule caption without a colour ignored (write colours without '#', e.g. caption 303030 ffffff)");
            continue;
        };
        let text = rest.get(1).and_then(|c| colorref(c)).unwrap_or(0xffffff);
        let border = rest.get(2).and_then(|c| colorref(c)).unwrap_or(caption);
        out = Some((caption, text, border));
    }
    out
}

fn set_caption(hwnd: isize, colours: Option<(u32, u32, u32)>) {
    use windows::Win32::Foundation::HWND;
    use windows::Win32::Graphics::Dwm::DWMWINDOWATTRIBUTE;
    use windows::Win32::Graphics::Dwm::DwmGetWindowAttribute;
    use windows::Win32::Graphics::Dwm::DwmSetWindowAttribute;
    const DARK: i32 = 20;
    const CORNERS: i32 = 33;
    const BORDER: i32 = 34;
    const CAPTION: i32 = 35;
    const TEXT: i32 = 36;
    const DEFAULT: u32 = 0xFFFF_FFFF; // DWMWA_COLOR_DEFAULT
    let set = |attribute: i32, value: u32| unsafe {
        DwmSetWindowAttribute(
            HWND(hwnd as *mut core::ffi::c_void),
            DWMWINDOWATTRIBUTE(attribute),
            std::ptr::addr_of!(value).cast(),
            4,
        )
    };
    let get = |attribute: i32| -> Option<u32> {
        let mut value: u32 = 0;
        let result = unsafe {
            DwmGetWindowAttribute(HWND(hwnd as *mut core::ffi::c_void), DWMWINDOWATTRIBUTE(attribute), std::ptr::addr_of_mut!(value).cast(), 4)
        };
        result.is_ok().then_some(value)
    };
    match colours {
        Some((caption, text, border)) => {
            let previous = {
                let existing = CAPTIONED.lock().get(&hwnd).copied();
                existing.unwrap_or(CaptionState { dark: get(DARK), corners: get(CORNERS) })
            };
            let _ = set(DARK, 1);
            let _ = set(CORNERS, 2); // DWMWCP_ROUND
            let _ = set(CAPTION, caption);
            let _ = set(TEXT, text);
            let _ = set(BORDER, border);
            CAPTIONED.lock().insert(hwnd, previous);
        }
        None => {
            if let Some(state) = CAPTIONED.lock().remove(&hwnd) {
                let _ = set(CAPTION, DEFAULT);
                let _ = set(TEXT, DEFAULT);
                let _ = set(BORDER, DEFAULT);
                // a window that was neither dark nor rounded went back to its own look, not the rule's
                if let Some(dark) = state.dark {
                    let _ = set(DARK, dark);
                }
                if let Some(corners) = state.corners {
                    let _ = set(CORNERS, corners);
                }
            }
        }
    }
}

#[cfg(test)]
pub fn caption_for_test(effect: &str) -> Option<(u32, u32, u32)> {
    caption_for(&[effect.to_string()])
}
