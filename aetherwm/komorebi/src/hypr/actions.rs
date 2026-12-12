//! Hyprland dispatchers that need real per-window state on Windows: Lua function binds, dispatchers aimed at
//! another window (`onwindow`), pin / pseudo / setprop, state-aware float and fullscreen, exact and percent
//! resizes, key states, group locks, split ratios, exec rules and swallowing.
//! `binds::run` asks here first; `run` returns false for what it leaves to the other dispatchers.

use std::collections::HashMap;
use std::collections::HashSet;
use std::sync::Arc;
use std::sync::LazyLock;
use std::sync::atomic::AtomicBool;
use std::sync::atomic::Ordering;
use std::time::Duration;
use std::time::Instant;

use parking_lot::Mutex;
use windows::Win32::Foundation::COLORREF;
use windows::Win32::Foundation::HWND;
use windows::Win32::UI::Input::KeyboardAndMouse::INPUT;
use windows::Win32::UI::Input::KeyboardAndMouse::INPUT_0;
use windows::Win32::UI::Input::KeyboardAndMouse::INPUT_KEYBOARD;
use windows::Win32::UI::Input::KeyboardAndMouse::KEYBD_EVENT_FLAGS;
use windows::Win32::UI::Input::KeyboardAndMouse::KEYBDINPUT;
use windows::Win32::UI::Input::KeyboardAndMouse::KEYEVENTF_KEYUP;
use windows::Win32::UI::Input::KeyboardAndMouse::SendInput;
use windows::Win32::UI::Input::KeyboardAndMouse::VIRTUAL_KEY;
use windows::Win32::UI::WindowsAndMessaging::GWL_EXSTYLE;
use windows::Win32::UI::WindowsAndMessaging::GetWindowLongPtrW;
use windows::Win32::UI::WindowsAndMessaging::LWA_ALPHA;
use windows::Win32::UI::WindowsAndMessaging::SetLayeredWindowAttributes;
use windows::Win32::UI::WindowsAndMessaging::SetWindowLongPtrW;
use windows::Win32::UI::WindowsAndMessaging::WS_EX_LAYERED;

use super::ipc;
use crate::Window;
use crate::core::Rect;
use crate::core::SocketMessage;
use crate::window_manager::WindowManager;
use crate::window_manager_event::WindowManagerEvent;
use crate::windows_api::WindowsApi;
use crate::winevent_listener;

/// the dispatchers `run` takes (some only with certain arguments, see `run`)
pub const HANDLED: &[&str] = &[
    "luabind",
    "onwindow",
    "pin",
    "pseudo",
    "setprop",
    "setfloating",
    "settiled",
    "togglefloating",
    "fullscreen",
    "fullscreenstate",
    "resizeactive",
    "resizewindowpixel",
    "sendkeystate",
    "pass",
    "focuspinned",
    "forceidle",
    "execr",
    "reloadconfig",
    "forcerendererreload",
    "releaseinputcapture",
    "noop",
    "changeworkspaceid",
    "cyclenext",
    "swapwindow",
    "cleartags",
    "splitratio",
    "denywindowfromgroup",
    "setignoregrouplock",
    "lockgroups",
    "lockactivegroup",
    "togglegroup",
    "moveintogroup",
    "moveoutofgroup",
    "movewindoworgroup",
    "toggleswallow",
];

pub fn handles(dispatcher: &str) -> bool {
    HANDLED.contains(&dispatcher)
}

fn fg() -> isize {
    WindowsApi::foreground_window().unwrap_or(0)
}

fn run_message(wm: &Arc<Mutex<WindowManager>>, message: SocketMessage) {
    if let Err(error) = crate::process_command::run_command(wm, message) {
        tracing::warn!("hypr: {error}");
    }
}

/// a selector (`class:..`, `address:0x..`, empty = the active window) -> the window
fn target(selector: &str) -> Option<isize> {
    let selector = selector.trim();
    if selector.is_empty() || selector == "activewindow" {
        let h = fg();
        return (h != 0).then_some(h);
    }
    ipc::find_client(selector).map(|c| c.hwnd as isize)
}

fn client_of(h: isize) -> Option<ipc::Client> {
    ipc::find_client(&format!("address:0x{h:x}"))
}

fn is_floating(h: isize) -> bool {
    is_parked(h) || client_of(h).is_some_and(|c| c.floating)
}

/// `on` / `off` / `toggle` first (the Lua form), else the whole argument is a selector (the classic form)
fn split_toggle(arg: &str) -> (&'static str, &str) {
    let arg = arg.trim();
    let (first, rest) = arg.split_once(char::is_whitespace).map_or((arg, ""), |(a, b)| (a, b.trim()));
    match first.to_ascii_lowercase().as_str() {
        "on" | "enable" | "1" | "true" | "set" => ("on", rest),
        "off" | "disable" | "0" | "false" | "unset" => ("off", rest),
        "toggle" | "" => ("toggle", rest),
        _ => ("toggle", arg),
    }
}

fn want(op: &str, now: bool) -> bool {
    match op {
        "on" => true,
        "off" => false,
        _ => !now,
    }
}

/// runs `f` with `h` focused (komorebi's commands act on the focused window), then gives focus back
fn with_focus(wm: &Arc<Mutex<WindowManager>>, h: isize, f: impl FnOnce()) {
    let before = fg();
    if h != before {
        if let Some(c) = client_of(h) {
            ipc::focus_client(wm, &c);
        } else {
            let _ = Window::from(h).focus(false);
        }
        std::thread::sleep(Duration::from_millis(40));
    }
    f();
    if h != before && before != 0 && WindowsApi::is_window(before) && client_of(before).is_some() {
        std::thread::sleep(Duration::from_millis(40));
        let _ = Window::from(before).focus(false);
    }
}

// ------------------------------------------------------------------------------------- parked windows

/// windows komorebi must not hold while they are here: pinned (shown on every workspace) and swallowed terminals
pub fn is_parked(h: isize) -> bool {
    super::extra::is_pinned(h) || SWALLOWED.lock().contains(&h)
}

/// takes a window out of every workspace now (its should_manage is false from here on, see is_parked)
fn unmanage(wm: &Arc<Mutex<WindowManager>>, hwnd: isize) {
    let mut wm = wm.lock();
    let focused = (wm.focused_monitor_idx(), wm.focused_workspace_idx().unwrap_or(0));
    let mut on_focused = false;
    let mut m = 0;
    for monitor in wm.monitors_mut() {
        let mut w = 0;
        for workspace in monitor.workspaces_mut() {
            if workspace.contains_window(hwnd) {
                let _ = workspace.remove_window(hwnd);
                on_focused |= (m, w) == focused;
            }
            w += 1;
        }
        m += 1;
    }
    if on_focused {
        let _ = wm.update_focused_workspace(false, false);
    }
}

/// hands a parked window back to komorebi
fn manage(hwnd: isize) {
    let _ = winevent_listener::event_tx().send(WindowManagerEvent::Manage(Window::from(hwnd)));
}

// ----------------------------------------------------------------------------------------------- pin

fn pin(wm: &Arc<Mutex<WindowManager>>, arg: &str) {
    let (op, sel) = split_toggle(arg);
    let Some(h) = target(sel) else { return };
    let now = super::extra::is_pinned(h);
    let on = want(op, now);
    if on == now {
        return;
    }
    if on {
        // Hyprland pins floating windows only
        if !is_floating(h) {
            tracing::info!("hypr: pin {h:x}: only floating windows can be pinned");
            return;
        }
        super::extra::set_pin(h, true);
        unmanage(wm, h);
    } else {
        super::extra::set_pin(h, false);
        manage(h);
        // it was floating when it was pinned: it stays floating
        std::thread::sleep(Duration::from_millis(200));
        if client_of(h).is_some_and(|c| !c.floating) {
            with_focus(wm, h, || run_message(wm, SocketMessage::ToggleFloat));
        }
    }
}

// -------------------------------------------------------------------------------------------- pseudo

/// pseudotiled windows: the size they keep, centred in their tile
static PSEUDO: LazyLock<Mutex<HashMap<isize, (i32, i32)>>> = LazyLock::new(|| Mutex::new(HashMap::new()));

pub fn is_pseudo(h: isize) -> bool {
    PSEUDO.lock().contains_key(&h)
}

/// where a tiled window goes in its tile (workspace.rs): a pseudotiled one keeps its size, centred
pub fn pseudo_rect(h: isize, tile: Rect) -> Rect {
    match PSEUDO.lock().get(&h) {
        Some(&(w, ht)) => {
            let (w, ht) = (w.min(tile.right).max(1), ht.min(tile.bottom).max(1));
            Rect { left: tile.left + (tile.right - w) / 2, top: tile.top + (tile.bottom - ht) / 2, right: w, bottom: ht }
        }
        None => tile,
    }
}

fn pseudo(wm: &Arc<Mutex<WindowManager>>, arg: &str) {
    let (op, sel) = split_toggle(arg);
    let Some(h) = target(sel) else { return };
    let now = is_pseudo(h);
    let on = want(op, now);
    if on == now {
        return;
    }
    if on {
        let rect = WindowsApi::window_rect(h).unwrap_or_default();
        // a floating window keeps the size it has; a tiled one has no size of its own, so it gets two thirds of its tile
        let size = if is_floating(h) { (rect.right, rect.bottom) } else { (rect.right * 2 / 3, rect.bottom * 2 / 3) };
        PSEUDO.lock().insert(h, size);
    } else {
        PSEUDO.lock().remove(&h);
    }
    run_message(wm, SocketMessage::Retile);
}

// ------------------------------------------------------------------------------------------- setprop

static PROPS: LazyLock<Mutex<HashMap<isize, HashMap<String, String>>>> = LazyLock::new(|| Mutex::new(HashMap::new()));

/// a property set with setprop (getprop answers with it)
pub fn prop(h: isize, name: &str) -> Option<String> {
    PROPS.lock().get(&h).and_then(|p| p.get(name).cloned())
}

pub fn props(h: isize) -> HashMap<String, String> {
    PROPS.lock().get(&h).cloned().unwrap_or_default()
}

/// the window's whole-window opacity now, 0.0 - 1.0 (1 when it is not a layered window)
pub fn current_alpha(h: isize) -> f64 {
    let hwnd = HWND(h as *mut _);
    let ex = unsafe { GetWindowLongPtrW(hwnd, GWL_EXSTYLE) };
    if ex & WS_EX_LAYERED.0 as isize == 0 {
        return 1.0;
    }
    let mut alpha = 255u8;
    let mut flags = windows::Win32::UI::WindowsAndMessaging::LAYERED_WINDOW_ATTRIBUTES_FLAGS::default();
    let ok = unsafe { windows::Win32::UI::WindowsAndMessaging::GetLayeredWindowAttributes(hwnd, None, Some(&mut alpha), Some(&mut flags)) }.is_ok();
    if ok && flags.0 & LWA_ALPHA.0 != 0 { (f64::from(alpha) / 255.0 * 100.0).round() / 100.0 } else { 1.0 }
}

/// whole-window opacity, 0.0 - 1.0 (a layered window)
pub fn set_alpha(h: isize, alpha: f64) {
    let a = (alpha.clamp(0.0, 1.0) * 255.0).round() as u8;
    unsafe {
        let hwnd = HWND(h as *mut _);
        let ex = GetWindowLongPtrW(hwnd, GWL_EXSTYLE);
        if ex & WS_EX_LAYERED.0 as isize == 0 {
            SetWindowLongPtrW(hwnd, GWL_EXSTYLE, ex | WS_EX_LAYERED.0 as isize);
        }
        let _ = SetLayeredWindowAttributes(hwnd, COLORREF(0), a, LWA_ALPHA);
    }
}

fn clamp_size(h: isize, min: Option<(i32, i32)>, max: Option<(i32, i32)>) {
    let Ok(r) = WindowsApi::window_rect(h) else { return };
    let (mut w, mut ht) = (r.right, r.bottom);
    if let Some((a, b)) = min {
        w = w.max(a);
        ht = ht.max(b);
    }
    if let Some((a, b)) = max {
        w = w.min(a);
        ht = ht.min(b);
    }
    if (w, ht) != (r.right, r.bottom) {
        let _ = WindowsApi::position_window(h, &Rect { left: r.left, top: r.top, right: w, bottom: ht }, false, true);
    }
}

fn size_pair(v: &str) -> Option<(i32, i32)> {
    let mut it = v.split(|c: char| c.is_whitespace() || c == ',').filter(|s| !s.is_empty()).filter_map(|s| s.parse::<f64>().ok());
    Some((it.next()? as i32, it.next()? as i32))
}

/// `setprop <window> <prop> <value> [lock]`
fn setprop(wm: &Arc<Mutex<WindowManager>>, arg: &str) {
    let mut parts = arg.trim().splitn(3, char::is_whitespace);
    let (sel, name, value) = (parts.next().unwrap_or(""), parts.next().unwrap_or("").to_ascii_lowercase(), parts.next().unwrap_or("").trim());
    let value = value.strip_suffix(" lock").unwrap_or(value).trim().to_string();
    let Some(h) = target(sel) else { return };
    if name.is_empty() {
        return;
    }
    apply_prop(wm, h, &name, &value);
    PROPS.lock().entry(h).or_default().insert(name, value);
}

fn apply_prop(wm: &Arc<Mutex<WindowManager>>, h: isize, name: &str, value: &str) {
    let truthy = !matches!(value, "0" | "false" | "off" | "unset");
    match name {
        "alpha" | "alphaoverride" | "opacity" => {
            if let Some(a) = value.split_whitespace().next().and_then(|v| v.parse::<f64>().ok()) {
                set_alpha(h, a);
            }
        }
        "opaque" => set_alpha(h, if truthy { 1.0 } else { prop(h, "alpha").and_then(|v| v.parse().ok()).unwrap_or(1.0) }),
        "minsize" | "min_size" => clamp_size(h, size_pair(value), None),
        "maxsize" | "max_size" => clamp_size(h, None, size_pair(value)),
        "pseudo" => pseudo(wm, &format!("{} address:0x{h:x}", if truthy { "on" } else { "off" })),
        "pin" | "pinned" => pin(wm, &format!("{} address:0x{h:x}", if truthy { "on" } else { "off" })),
        "float" | "floating" => set_floating(wm, h, Some(truthy)),
        _ => {}
    }
}

// --------------------------------------------------------------------------------- float / fullscreen

fn set_floating(wm: &Arc<Mutex<WindowManager>>, h: isize, want: Option<bool>) {
    if is_parked(h) {
        return;
    }
    let Some(c) = client_of(h) else { return };
    if want.is_some_and(|w| w == c.floating) {
        return;
    }
    with_focus(wm, h, || run_message(wm, SocketMessage::ToggleFloat));
}

/// `fullscreen <mode> [set|unset]`, `fullscreenstate <internal> <client> [set|toggle]`: only changes what is not
/// already so. Mode 0 = the whole monitor, 1 = maximized (gaps and bars stay)
fn fullscreen(wm: &Arc<Mutex<WindowManager>>, mode: &str, action: &str) {
    let h = fg();
    let full = super::fullscreen_rect(h).is_some();
    let maxed = !full && client_of(h).is_some_and(|c| c.fullscreen);
    let now = if mode == "1" { maxed } else { full };
    let on = match action {
        "set" => true,
        "unset" => false,
        _ => !now,
    };
    if on == now {
        return;
    }
    // into the other mode: leave the current one first
    if on && mode == "1" && full {
        super::binds::run_plain(wm, "fullscreen", "0");
    }
    if on && mode != "1" && maxed {
        super::binds::run_plain(wm, "fullscreen", "1");
    }
    super::binds::run_plain(wm, "fullscreen", if mode == "1" { "1" } else { "0" });
}

// ------------------------------------------------------------------------------------------- resizing

/// `resizeactive exact 800 600` / `resizeactive 10% 0`: a floating window is sized directly, a tiled one's split
/// moves by the difference
fn resize(wm: &Arc<Mutex<WindowManager>>, h: isize, arg: &str) -> bool {
    let arg = arg.trim();
    let mut parts: Vec<&str> = arg.split(|c: char| c.is_whitespace() || c == ',').filter(|s| !s.is_empty()).collect();
    let exact = parts.first() == Some(&"exact");
    if exact {
        parts.remove(0);
    }
    if !exact && !arg.contains('%') {
        return false; // plain pixels: the existing resizeactive
    }
    let area = wm.lock().focused_monitor().map(|m| m.work_area_size).unwrap_or_default();
    let num = |s: &str, of: i32| -> Option<i32> {
        let s = s.trim_end_matches("px");
        match s.strip_suffix('%') {
            Some(p) => p.parse::<f64>().ok().map(|p| (p / 100.0 * of as f64).round() as i32),
            None => s.parse::<f64>().ok().map(|v| v.round() as i32),
        }
    };
    let (Some(x), Some(y)) = (parts.first().and_then(|v| num(v, area.right)), parts.get(1).and_then(|v| num(v, area.bottom))) else {
        return true;
    };
    if is_floating(h) {
        let r = WindowsApi::window_rect(h).unwrap_or_default();
        let (w, ht) = if exact { (x, y) } else { (r.right + x, r.bottom + y) };
        let _ = WindowsApi::position_window(h, &Rect { left: r.left, top: r.top, right: w.max(50), bottom: ht.max(50) }, false, true);
        return true;
    }
    let r = WindowsApi::window_rect(h).unwrap_or_default();
    let (dx, dy) = if exact { (if x > 0 { x - r.right } else { 0 }, if y > 0 { y - r.bottom } else { 0 }) } else { (x, y) };
    with_focus(wm, h, || super::binds::run_plain(wm, "resizeactive", &format!("{dx} {dy}")));
    true
}

// ---------------------------------------------------------------------------------------------- keys

fn key(vk: u16, up: bool) -> INPUT {
    INPUT {
        r#type: INPUT_KEYBOARD,
        Anonymous: INPUT_0 {
            ki: KEYBDINPUT { wVk: VIRTUAL_KEY(vk), wScan: 0, dwFlags: if up { KEYEVENTF_KEYUP } else { KEYBD_EVENT_FLAGS(0) }, time: 0, dwExtraInfo: 0 },
        },
    }
}

/// `sendkeystate MODS, key, down|up|repeat, [window]`
fn send_key_state(wm: &Arc<Mutex<WindowManager>>, arg: &str) {
    let parts: Vec<&str> = arg.split(',').map(str::trim).collect();
    let mods = super::conf::Mods::parse(parts.first().copied().unwrap_or(""));
    let Some(k) = parts.get(1).and_then(|k| super::binds::vk_for(k)) else { return };
    let state = parts.get(2).copied().unwrap_or("down").to_ascii_lowercase();
    let mut vks: Vec<u16> = Vec::new();
    if mods.ctrl {
        vks.push(0x11);
    }
    if mods.shift {
        vks.push(0x10);
    }
    if mods.alt {
        vks.push(0x12);
    }
    if mods.sup {
        vks.push(0x5B);
    }
    let send = || {
        let mut inputs: Vec<INPUT> = Vec::new();
        match state.as_str() {
            "up" => {
                inputs.push(key(k as u16, true));
                inputs.extend(vks.iter().rev().map(|&v| key(v, true)));
            }
            "repeat" => {
                inputs.extend(vks.iter().map(|&v| key(v, false)));
                inputs.push(key(k as u16, false));
                inputs.push(key(k as u16, false));
            }
            _ => {
                inputs.extend(vks.iter().map(|&v| key(v, false)));
                inputs.push(key(k as u16, false));
            }
        }
        unsafe {
            SendInput(&inputs, size_of::<INPUT>() as i32);
        }
    };
    match parts.get(3).filter(|s| !s.is_empty()).and_then(|s| target(s)) {
        Some(h) if h != fg() => {
            // the keys go to the window that has focus: bring the target forward for them (Hyprland sends them
            // to the surface directly), and leave it there - an `up` sent to another window would be lost
            if let Some(c) = client_of(h) {
                ipc::focus_client(wm, &c);
            } else {
                let _ = Window::from(h).focus(false);
            }
            std::thread::sleep(Duration::from_millis(40));
            send();
        }
        _ => send(),
    }
}

// ------------------------------------------------------------------------------------------- groups

static DENY_GROUP: LazyLock<Mutex<HashSet<isize>>> = LazyLock::new(|| Mutex::new(HashSet::new()));
static LOCKED_GROUPS: LazyLock<Mutex<HashSet<String>>> = LazyLock::new(|| Mutex::new(HashSet::new()));
static GROUPS_LOCKED: AtomicBool = AtomicBool::new(false);
static IGNORE_GROUP_LOCK: AtomicBool = AtomicBool::new(false);

pub fn denied_from_group(h: isize) -> bool {
    DENY_GROUP.lock().contains(&h)
}

pub fn groups_locked() -> bool {
    GROUPS_LOCKED.load(Ordering::SeqCst)
}

fn lock_op(arg: &str, now: bool) -> bool {
    match arg.split_whitespace().next().unwrap_or("toggle") {
        "lock" | "on" => true,
        "unlock" | "off" => false,
        _ => !now,
    }
}

/// the focused container's id, and the one `direction` points at
fn group_ids(wm: &Arc<Mutex<WindowManager>>, direction: Option<crate::core::OperationDirection>) -> (Option<String>, Option<String>) {
    let wm = wm.lock();
    let Ok(ws) = wm.focused_workspace() else { return (None, None) };
    let own = ws.focused_container().map(|c| c.id.clone());
    let other = direction.and_then(|d| ws.new_idx_for_direction(d)).and_then(|i| ws.containers().get(i)).map(|c| c.id.clone());
    (own, other)
}

fn locked(id: &Option<String>) -> bool {
    if IGNORE_GROUP_LOCK.load(Ordering::SeqCst) {
        return false;
    }
    groups_locked() || id.as_ref().is_some_and(|i| LOCKED_GROUPS.lock().contains(i))
}

/// false: the group dispatcher may go on (ipc::extra_dispatch does it)
fn group_guard(wm: &Arc<Mutex<WindowManager>>, dispatcher: &str, arg: &str) -> bool {
    let h = fg();
    match dispatcher {
        "denywindowfromgroup" => {
            let now = denied_from_group(h);
            if want(split_toggle(arg).0, now) { DENY_GROUP.lock().insert(h) } else { DENY_GROUP.lock().remove(&h) };
            true
        }
        "setignoregrouplock" => {
            let now = IGNORE_GROUP_LOCK.load(Ordering::SeqCst);
            IGNORE_GROUP_LOCK.store(want(split_toggle(arg).0, now), Ordering::SeqCst);
            true
        }
        "lockgroups" => {
            let on = lock_op(arg, groups_locked());
            GROUPS_LOCKED.store(on, Ordering::SeqCst);
            ipc::broadcast_events(&[format!("lockgroups>>{}", u8::from(on))]);
            true
        }
        "lockactivegroup" => {
            if let (Some(id), _) = group_ids(wm, None) {
                let now = LOCKED_GROUPS.lock().contains(&id);
                if lock_op(arg, now) { LOCKED_GROUPS.lock().insert(id) } else { LOCKED_GROUPS.lock().remove(&id) };
            }
            true
        }
        "togglegroup" => denied_from_group(h) && !wm.lock().focused_container().is_ok_and(|c| c.windows().len() > 1),
        "moveintogroup" => {
            let d = super::dispatch::direction_of(arg);
            let (own, other) = group_ids(wm, d);
            denied_from_group(h) || locked(&other) || locked(&own)
        }
        "moveoutofgroup" => {
            let (own, _) = group_ids(wm, None);
            locked(&own)
        }
        "movewindoworgroup" => {
            let d = super::dispatch::direction_of(arg);
            let (own, other) = group_ids(wm, d);
            if denied_from_group(h) || locked(&other) || locked(&own) {
                // Hyprland: a window that may not join moves like movewindow instead
                super::binds::run_plain(wm, "movewindow", arg);
                return true;
            }
            false
        }
        _ => false,
    }
}

// ------------------------------------------------------------------------------------------ swallowing

static SWALLOW: LazyLock<Mutex<Option<(regex::Regex, Option<regex::Regex>)>>> = LazyLock::new(|| Mutex::new(None));
/// child window -> (terminal it swallowed, swallowed now)
static SWALLOWS: LazyLock<Mutex<HashMap<isize, (isize, bool)>>> = LazyLock::new(|| Mutex::new(HashMap::new()));
static SWALLOWED: LazyLock<Mutex<HashSet<isize>>> = LazyLock::new(|| Mutex::new(HashSet::new()));
static WM: std::sync::OnceLock<Arc<Mutex<WindowManager>>> = std::sync::OnceLock::new();

pub fn start(wm: Arc<Mutex<WindowManager>>) {
    let _ = WM.set(wm);
}

/// misc:enable_swallow, misc:swallow_regex (terminal classes), misc:swallow_exception_regex (terminal titles)
pub fn configure(conf: &super::conf::HyprConf) {
    let get = |k: &str| conf.get(k).map(|v| v.trim().to_string());
    let Some(enabled) = get("misc:enable_swallow") else { return };
    if !matches!(enabled.as_str(), "1" | "true" | "yes" | "on") {
        *SWALLOW.lock() = None;
        return;
    }
    let class = get("misc:swallow_regex").filter(|r| !r.is_empty());
    let re = |r: &str| regex::RegexBuilder::new(r).case_insensitive(true).build().ok();
    *SWALLOW.lock() = class.and_then(|c| re(&c)).map(|c| (c, get("misc:swallow_exception_regex").filter(|r| !r.is_empty()).and_then(|r| re(&r))));
}

/// the swallowed terminal of a window (client_json "swallowing")
pub fn swallowing(child: isize) -> Option<isize> {
    SWALLOWS.lock().get(&child).filter(|(_, on)| *on).map(|(p, _)| *p)
}

fn parent_pids() -> HashMap<u32, u32> {
    use windows::Win32::System::Diagnostics::ToolHelp::CreateToolhelp32Snapshot;
    use windows::Win32::System::Diagnostics::ToolHelp::PROCESSENTRY32W;
    use windows::Win32::System::Diagnostics::ToolHelp::Process32FirstW;
    use windows::Win32::System::Diagnostics::ToolHelp::Process32NextW;
    use windows::Win32::System::Diagnostics::ToolHelp::TH32CS_SNAPPROCESS;
    let mut map = HashMap::new();
    unsafe {
        let Ok(snap) = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0) else { return map };
        let mut e = PROCESSENTRY32W { dwSize: size_of::<PROCESSENTRY32W>() as u32, ..Default::default() };
        if Process32FirstW(snap, &mut e).is_ok() {
            loop {
                map.insert(e.th32ProcessID, e.th32ParentProcessID);
                if Process32NextW(snap, &mut e).is_err() {
                    break;
                }
            }
        }
        let _ = windows::Win32::Foundation::CloseHandle(snap);
    }
    map
}

/// a process's parent, grandparent... (not itself), at most `depth`
fn ancestors(pid: u32, depth: usize) -> Vec<u32> {
    let parents = parent_pids();
    let mut out = Vec::new();
    let mut at = pid;
    for _ in 0..depth {
        match parents.get(&at) {
            Some(&p) if p != 0 && p != at && !out.contains(&p) => {
                out.push(p);
                at = p;
            }
            _ => break,
        }
    }
    out
}

fn pid_of(h: isize) -> u32 {
    WindowsApi::window_thread_process_id(h).0
}

fn swallow(wm: &Arc<Mutex<WindowManager>>, child: isize, parent: isize) {
    SWALLOWED.lock().insert(parent);
    unmanage(wm, parent);
    Window::from(parent).hide();
    SWALLOWS.lock().insert(child, (parent, true));
    tracing::info!("hypr: {child:x} swallowed its terminal {parent:x}");
    watch_swallows();
}

fn unswallow(parent: isize) {
    SWALLOWED.lock().remove(&parent);
    if WindowsApi::is_window(parent) {
        Window::from(parent).restore();
        manage(parent);
    }
}

static WATCHING: AtomicBool = AtomicBool::new(false);

/// a child that closes gives its terminal back
fn watch_swallows() {
    if WATCHING.swap(true, Ordering::SeqCst) {
        return;
    }
    std::thread::spawn(|| {
        loop {
            std::thread::sleep(Duration::from_millis(500));
            let gone: Vec<(isize, isize, bool)> =
                SWALLOWS.lock().iter().filter(|(c, _)| !WindowsApi::is_window(**c)).map(|(c, (p, on))| (*c, *p, *on)).collect();
            for (child, parent, on) in gone {
                SWALLOWS.lock().remove(&child);
                if on {
                    unswallow(parent);
                }
            }
            if SWALLOWS.lock().is_empty() {
                WATCHING.store(false, Ordering::SeqCst);
                if SWALLOWS.lock().is_empty() {
                    return;
                }
                WATCHING.store(true, Ordering::SeqCst);
            }
        }
    });
}

/// `toggleswallow`: the focused window gives its terminal back, or takes it again
fn toggle_swallow(wm: &Arc<Mutex<WindowManager>>) {
    let child = fg();
    let entry = SWALLOWS.lock().get(&child).copied();
    match entry {
        Some((parent, true)) => {
            SWALLOWS.lock().insert(child, (parent, false));
            unswallow(parent);
        }
        Some((parent, false)) if WindowsApi::is_window(parent) => swallow(wm, child, parent),
        _ => {}
    }
}

// -------------------------------------------------------------------------------------- exec rules

/// `exec [float; workspace 2 silent] app`: rules for the first window of what was started (cmd.exe's pid; the app is
/// its child or grandchild), for 20 seconds
static PENDING: LazyLock<Mutex<Vec<(u32, Instant, Vec<String>)>>> = LazyLock::new(|| Mutex::new(Vec::new()));

pub fn add_exec_rules(pid: u32, rules: Vec<String>) {
    let mut pending = PENDING.lock();
    pending.retain(|(_, at, _)| at.elapsed() < Duration::from_secs(20));
    pending.push((pid, Instant::now(), rules));
}

pub fn exec_rules_pending() -> bool {
    let mut pending = PENDING.lock();
    pending.retain(|(_, at, _)| at.elapsed() < Duration::from_secs(20));
    !pending.is_empty()
}

/// the exec rules for a new window (taken: they apply once)
pub fn take_exec_rules(hwnd: isize) -> Vec<String> {
    if !exec_rules_pending() {
        return Vec::new();
    }
    let pid = pid_of(hwnd);
    let mut chain = vec![pid];
    chain.extend(ancestors(pid, 4));
    let mut pending = PENDING.lock();
    match pending.iter().position(|(p, _, _)| chain.contains(p)) {
        Some(i) => pending.remove(i).2,
        None => Vec::new(),
    }
}

/// a rule effect rules.rs does not do itself (pin, pseudo, opacity, minsize...): true = done
pub fn rule_effect(wm: &Arc<Mutex<WindowManager>>, hwnd: isize, name: &str, rest: &[&str]) -> bool {
    let sel = format!("address:0x{hwnd:x}");
    let truthy = !matches!(rest.first().copied(), Some("0" | "off" | "false"));
    match name {
        "pin" => {
            if truthy {
                set_floating(wm, hwnd, Some(true));
                std::thread::sleep(Duration::from_millis(150));
                pin(wm, &format!("on {sel}"));
            }
        }
        "pseudo" => pseudo(wm, &format!("{} {sel}", if truthy { "on" } else { "off" })),
        "opacity" => {
            if let Some(a) = rest.first().and_then(|v| v.parse::<f64>().ok()) {
                set_alpha(hwnd, a);
                PROPS.lock().entry(hwnd).or_default().insert("alpha".into(), a.to_string());
            }
        }
        "minsize" | "min_size" | "maxsize" | "max_size" => {
            let value = rest.join(" ");
            let pair = size_pair(&value);
            if name.starts_with("min") { clamp_size(hwnd, pair, None) } else { clamp_size(hwnd, None, pair) }
            PROPS.lock().entry(hwnd).or_default().insert(name.replace('_', ""), value);
        }
        "tag" => {
            for t in rest {
                super::extra::tag(hwnd, t);
            }
        }
        "noinitialfocus" | "no_initial_focus" | "nofocus" | "no_focus" => {
            if truthy {
                let prev = super::extra::PREVIOUS.load(Ordering::SeqCst);
                if prev != 0 && prev != hwnd && WindowsApi::is_window(prev) {
                    let _ = Window::from(prev).focus(false);
                }
            }
        }
        "suppressevent" | "suppress_event" => {}
        _ => return false,
    }
    true
}

/// ipc::on_state saw a new window: swallowing
pub fn window_opened(hwnd: isize, clients: &[ipc::Client]) {
    let Some((class_re, title_re)) = SWALLOW.lock().clone() else { return };
    let Some(wm) = WM.get().cloned() else { return };
    let candidates: Vec<(isize, u32)> = clients
        .iter()
        .filter(|c| c.hwnd as isize != hwnd && class_re.is_match(&c.class) && !title_re.as_ref().is_some_and(|t| t.is_match(&c.title)))
        .map(|c| (c.hwnd as isize, pid_of(c.hwnd as isize)))
        .collect();
    if candidates.is_empty() {
        return;
    }
    // on_state runs under komorebi's notification: do the rest on a thread
    std::thread::spawn(move || {
        let pid = pid_of(hwnd);
        let chain = ancestors(pid, 6);
        if let Some(&(parent, _)) = candidates.iter().find(|(_, p)| *p != pid && chain.contains(p)) {
            std::thread::sleep(Duration::from_millis(100));
            swallow(&wm, hwnd, parent);
        }
    });
}

// ---------------------------------------------------------------------------------------- the rest

/// `onwindow dispatcher|arg|selector`: a Lua dispatcher aimed at another window than the focused one
fn on_window(wm: &Arc<Mutex<WindowManager>>, arg: &str) {
    let mut parts = arg.splitn(3, '|');
    let (d, a, sel) = (parts.next().unwrap_or(""), parts.next().unwrap_or(""), parts.next().unwrap_or(""));
    if d.is_empty() {
        return;
    }
    let Some(h) = target(sel) else { return };
    let keep_focus = matches!(d, "focuswindow" | "movecursortocorner");
    let before = fg();
    if h != before {
        if let Some(c) = client_of(h) {
            ipc::focus_client(wm, &c);
        } else {
            let _ = Window::from(h).focus(false);
        }
        std::thread::sleep(Duration::from_millis(40));
    }
    super::binds::run(wm, d, a);
    if !keep_focus && h != before && before != 0 && WindowsApi::is_window(before) && client_of(before).is_some() {
        std::thread::sleep(Duration::from_millis(40));
        if let Some(c) = client_of(before) {
            ipc::focus_client(wm, &c);
        }
    }
}

/// `luabind id|config.lua`: the bind's Lua function, with the live state for hl.get_*, then what it dispatched
fn lua_bind(wm: &Arc<Mutex<WindowManager>>, arg: &str) {
    let Some((id, path)) = arg.split_once('|') else { return };
    let (id, path) = (id.trim().to_string(), path.trim().to_string());
    let wm = wm.clone();
    std::thread::spawn(move || {
        let state = ipc::lua_state_json();
        // one file per press: the same bind pressed twice in a row runs two threads, and with a name keyed only by the
        // bind id one would read the file while the other removes or rewrites it
        static SEQ: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
        let seq = SEQ.fetch_add(1, Ordering::Relaxed);
        let state_path = std::env::temp_dir().join(format!("aetherwm-hlstate-{}-{id}-{seq}.json", std::process::id()));
        let _ = std::fs::write(&state_path, state.to_string());
        let calls = super::lua::run_bind_function(&path, &id, Some(&state_path));
        let _ = std::fs::remove_file(&state_path);
        for call in calls {
            let (d, a) = super::lua::translate_call(&call);
            ipc::run_dispatch(&wm, &d, &a);
        }
    });
}

/// `cyclenext [prev] [tiled|floating] [visible] [hist]` on the focused workspace
fn cycle_next(wm: &Arc<Mutex<WindowManager>>, arg: &str) -> bool {
    let words: Vec<&str> = arg.split_whitespace().collect();
    if !words.iter().any(|w| matches!(*w, "tiled" | "floating" | "visible" | "hist")) {
        return false;
    }
    let m = ipc::current_model();
    let Some(mon) = m.monitors.get(m.focused_monitor) else { return true };
    let visible = words.contains(&"visible");
    let list: Vec<&ipc::Client> = m
        .clients
        .iter()
        .filter(|c| if visible { m.monitors.get(c.monitor).is_some_and(|x| x.focused_workspace == c.workspace) } else { c.monitor == m.focused_monitor && c.workspace == mon.focused_workspace })
        .filter(|c| if words.contains(&"tiled") { !c.floating } else if words.contains(&"floating") { c.floating } else { true })
        .collect();
    if list.is_empty() {
        return true;
    }
    if words.contains(&"hist") {
        let prev = super::extra::PREVIOUS.load(Ordering::SeqCst) as i64;
        if let Some(c) = list.iter().find(|c| c.hwnd == prev) {
            ipc::focus_client(wm, c);
            return true;
        }
    }
    let at = m.active.and_then(|a| list.iter().position(|c| c.hwnd == a));
    let next = match (at, words.contains(&"prev") || words.contains(&"b")) {
        (Some(i), true) => (i + list.len() - 1) % list.len(),
        (Some(i), false) => (i + 1) % list.len(),
        (None, _) => 0,
    };
    ipc::focus_client(wm, list[next]);
    true
}

/// `swapwindow <selector>`: swap places with that window (a direction stays komorebi's)
fn swap_with(wm: &Arc<Mutex<WindowManager>>, arg: &str) -> bool {
    let arg = arg.trim();
    if arg.is_empty() || super::dispatch::direction_of(arg).is_some() {
        return false;
    }
    let (Some(other), a) = (target(arg), fg()) else { return true };
    let mut wm = wm.lock();
    let Ok(ws) = wm.focused_workspace_mut() else { return true };
    if let (Some(i), Some(j)) = (ws.container_idx_for_window(a), ws.container_idx_for_window(other))
        && i != j
    {
        ws.swap_containers(i, j);
        ws.focus_container(j);
        let follow = wm.mouse_follows_focus;
        let _ = wm.update_focused_workspace(follow, false);
    }
    true
}

/// `splitratio +0.1` / `-0.1` / `exact 1.2` (Hyprland's 0.1 - 1.9, 1 = even) on the focused dwindle split
fn split_ratio(wm: &Arc<Mutex<WindowManager>>, arg: &str) {
    let arg = arg.trim();
    let (exact, value) = match arg.strip_prefix("exact") {
        Some(v) => (true, v.trim()),
        None => (false, arg),
    };
    let Ok(v) = value.parse::<f32>() else { return };
    let mut guard = wm.lock();
    let Ok(ws) = guard.focused_workspace_mut() else { return };
    let len = ws.containers().len();
    if len < 2 {
        return;
    }
    let Some(mut options) = ws.layout_options else { return };
    let Some(mut dwindle) = options.dwindle else { return };
    let focused = ws.focused_container_idx();
    let split = if focused + 1 >= len { len - 2 } else { focused };
    if split >= dwindle.ratios.len() {
        return;
    }
    let current = match dwindle.ratios[split] {
        r if r > 0.0 => r,
        _ => dwindle.default_ratio.unwrap_or(0.5),
    };
    // ours is the share of the first window: Hyprland's ratio / 2
    let share = if exact { v / 2.0 } else { current + v / 2.0 };
    dwindle.ratios[split] = share.clamp(0.05, 0.95);
    options.dwindle = Some(dwindle);
    ws.layout_options = Some(options);
    let follow = guard.mouse_follows_focus;
    let _ = guard.update_focused_workspace(follow, false);
}

/// `changeworkspaceid <workspace> <id>`: its windows go to workspace id (ids are places here, so they move)
fn change_workspace_id(wm: &Arc<Mutex<WindowManager>>, arg: &str) {
    let mut it = arg.split_whitespace();
    let (Some(from), Some(to)) = (it.next().and_then(|v| v.parse::<i64>().ok()), it.next().and_then(|v| v.parse::<i64>().ok())) else { return };
    let m = ipc::current_model();
    let resolve = |id: i64| if id > ipc::IDS_PER_MONITOR as i64 { ipc::workspace_of(id) } else { (id >= 1).then(|| (m.focused_monitor, (id - 1) as usize)) };
    let (Some((fm, fw)), Some((tm, tw))) = (resolve(from), resolve(to)) else { return };
    let moving: Vec<ipc::Client> = m.clients.iter().filter(|c| c.monitor == fm && c.workspace == fw).cloned().collect();
    let was_shown = m.focused_monitor == fm && m.monitors.get(fm).is_some_and(|x| x.focused_workspace == fw);
    for c in &moving {
        ipc::focus_client(wm, c);
        std::thread::sleep(Duration::from_millis(30));
        run_message(wm, SocketMessage::SendContainerToMonitorWorkspaceNumber(tm, tw));
    }
    if was_shown {
        run_message(wm, SocketMessage::FocusMonitorWorkspaceNumber(tm, tw));
    }
}

/// true = done here; false = the other dispatchers take it
pub fn run(wm: &Arc<Mutex<WindowManager>>, dispatcher: &str, arg: &str) -> bool {
    let arg = arg.trim();
    match dispatcher {
        "luabind" => lua_bind(wm, arg),
        "onwindow" => on_window(wm, arg),
        "pin" => pin(wm, arg),
        "pseudo" => pseudo(wm, arg),
        "setprop" => setprop(wm, arg),
        "setfloating" | "settiled" => {
            if let Some(h) = target(arg) {
                set_floating(wm, h, Some(dispatcher == "setfloating"));
            }
        }
        "togglefloating" if !arg.is_empty() && arg != "active" => {
            if let Some(h) = target(arg) {
                set_floating(wm, h, None);
            }
        }
        "fullscreen" => {
            let mut words = arg.split_whitespace();
            let mode = words.next().unwrap_or("0");
            match words.next() {
                Some(action @ ("set" | "unset" | "toggle")) => fullscreen(wm, mode, action),
                _ => return false,
            }
        }
        "fullscreenstate" => {
            let mut words = arg.split_whitespace();
            let internal = words.next().unwrap_or("2");
            let _client = words.next();
            let action = words.next().unwrap_or("toggle");
            match internal {
                "-1" => {}
                "0" => {
                    fullscreen(wm, "0", "unset");
                    fullscreen(wm, "1", "unset");
                }
                "1" => fullscreen(wm, "1", if action == "set" { "set" } else { "toggle" }),
                _ => fullscreen(wm, "0", if action == "set" { "set" } else { "toggle" }),
            }
        }
        "resizeactive" => return resize(wm, fg(), arg),
        "resizewindowpixel" => {
            let (size, sel) = arg.split_once(',').map_or((arg, ""), |(a, b)| (a.trim(), b.trim()));
            let Some(h) = target(sel) else { return true };
            if is_floating(h) {
                return false; // extra::resize_by
            }
            let size = if size.starts_with("exact") || size.contains('%') { size.to_string() } else { size.to_string() };
            if !resize(wm, h, &size) {
                with_focus(wm, h, || super::binds::run_plain(wm, "resizeactive", &size));
            }
        }
        "sendkeystate" => send_key_state(wm, arg),
        // the bind's key already went to the focused window: binds marked pass do not eat it (see binds.rs)
        "pass" => {}
        "focuspinned" => {
            if let Some(h) = super::extra::pinned_list().into_iter().find(|h| WindowsApi::is_window(*h)) {
                let _ = Window::from(h).focus(false);
            }
        }
        "forceidle" => ipc::aether_event(&format!("forceidle {arg}")),
        "execr" => super::binds::exec(arg),
        "reloadconfig" => super::reload(wm),
        "forcerendererreload" => run_message(wm, SocketMessage::Retile),
        "releaseinputcapture" | "noop" => {}
        "changeworkspaceid" => change_workspace_id(wm, arg),
        "cyclenext" => return cycle_next(wm, arg),
        "swapwindow" => return swap_with(wm, arg),
        "cleartags" => {
            if let Some(h) = target(arg) {
                super::extra::clear_tags(h);
            }
        }
        "splitratio" => split_ratio(wm, arg),
        "toggleswallow" => toggle_swallow(wm),
        "denywindowfromgroup" | "setignoregrouplock" | "lockgroups" | "lockactivegroup" | "togglegroup" | "moveintogroup"
        | "moveoutofgroup" | "movewindoworgroup" => return group_guard(wm, dispatcher, arg),
        _ => return false,
    }
    true
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn toggles() {
        assert_eq!(split_toggle("on class:a"), ("on", "class:a"));
        assert_eq!(split_toggle("off"), ("off", ""));
        assert_eq!(split_toggle("toggle address:0x1"), ("toggle", "address:0x1"));
        assert_eq!(split_toggle("address:0x1"), ("toggle", "address:0x1"));
        assert_eq!(split_toggle(""), ("toggle", ""));
        assert!(want("toggle", false) && !want("toggle", true) && want("on", true) && !want("off", true));
    }

    #[test]
    fn pseudo_centres() {
        PSEUDO.lock().insert(42, (400, 300));
        let r = pseudo_rect(42, Rect { left: 0, top: 0, right: 1000, bottom: 1000 });
        assert_eq!(r, Rect { left: 300, top: 350, right: 400, bottom: 300 });
        let r = pseudo_rect(42, Rect { left: 10, top: 10, right: 200, bottom: 100 });
        assert_eq!(r, Rect { left: 10, top: 10, right: 200, bottom: 100 });
        assert_eq!(pseudo_rect(43, Rect { left: 1, top: 2, right: 3, bottom: 4 }), Rect { left: 1, top: 2, right: 3, bottom: 4 });
        PSEUDO.lock().remove(&42);
    }

    #[test]
    fn exec_rules_expire_and_match() {
        let me = std::process::id();
        add_exec_rules(me, vec!["float".into()]);
        assert!(exec_rules_pending());
        PENDING.lock().clear();
        assert!(!exec_rules_pending());
        assert!(!ancestors(me, 3).is_empty(), "the test runner has a parent process");
    }

    #[test]
    fn handled_list() {
        for d in ["luabind", "onwindow", "pin", "pseudo", "setprop", "sendkeystate", "splitratio", "toggleswallow", "lockgroups"] {
            assert!(handles(d), "{d}");
        }
        assert!(!handles("workspace"));
    }
}
