//! The rest of Hyprland that is not tiling: pin, z-order, exact moves, the cursor, dpms, keyboard layouts,
//! window tags, `hyprctl kill`, `hyprctl notify` / `seterror` (a small overlay), `sendshortcut`.
//! Plain Win32: no injection anywhere (nothing here touches another process' memory).

use std::collections::HashMap;
use std::collections::HashSet;
use std::sync::LazyLock;
use std::sync::atomic::AtomicBool;
use std::sync::atomic::AtomicIsize;
use std::sync::atomic::AtomicU32;
use std::sync::atomic::Ordering;

use parking_lot::Mutex;
use windows::Win32::Foundation::HWND;
use windows::Win32::Foundation::LPARAM;
use windows::Win32::Foundation::LRESULT;
use windows::Win32::Foundation::POINT;
use windows::Win32::Foundation::RECT;
use windows::Win32::Foundation::WPARAM;
use windows::Win32::Graphics::Gdi::BeginPaint;
use windows::Win32::Graphics::Gdi::CreateFontW;
use windows::Win32::Graphics::Gdi::CreateSolidBrush;
use windows::Win32::Graphics::Gdi::DT_SINGLELINE;
use windows::Win32::Graphics::Gdi::DT_VCENTER;
use windows::Win32::Graphics::Gdi::DT_END_ELLIPSIS;
use windows::Win32::Graphics::Gdi::DeleteObject;
use windows::Win32::Graphics::Gdi::DrawTextW;
use windows::Win32::Graphics::Gdi::EndPaint;
use windows::Win32::Graphics::Gdi::FillRect;
use windows::Win32::Graphics::Gdi::GetMonitorInfoW;
use windows::Win32::Graphics::Gdi::MONITOR_DEFAULTTONEAREST;
use windows::Win32::Graphics::Gdi::MONITORINFO;
use windows::Win32::Graphics::Gdi::MonitorFromPoint;
use windows::Win32::Graphics::Gdi::MonitorFromWindow;
use windows::Win32::Graphics::Gdi::PAINTSTRUCT;
use windows::Win32::Graphics::Gdi::SelectObject;
use windows::Win32::Graphics::Gdi::SetBkMode;
use windows::Win32::Graphics::Gdi::SetTextColor;
use windows::Win32::Graphics::Gdi::TRANSPARENT;
use windows::Win32::Foundation::COLORREF;
use windows::Win32::System::LibraryLoader::GetModuleHandleW;
use windows::Win32::System::LibraryLoader::GetProcAddress;
use windows::Win32::System::Threading::OpenProcess;
use windows::Win32::System::Threading::PROCESS_TERMINATE;
use windows::Win32::System::Threading::TerminateProcess;
use windows::Win32::UI::Input::KeyboardAndMouse::GetAsyncKeyState;
use windows::Win32::UI::Input::KeyboardAndMouse::GetKeyboardLayoutList;
use windows::Win32::UI::Input::KeyboardAndMouse::HKL;
use windows::Win32::UI::Input::KeyboardAndMouse::INPUT;
use windows::Win32::UI::Input::KeyboardAndMouse::INPUT_0;
use windows::Win32::UI::Input::KeyboardAndMouse::INPUT_KEYBOARD;
use windows::Win32::UI::Input::KeyboardAndMouse::KEYBD_EVENT_FLAGS;
use windows::Win32::UI::Input::KeyboardAndMouse::KEYBDINPUT;
use windows::Win32::UI::Input::KeyboardAndMouse::KEYEVENTF_KEYUP;
use windows::Win32::UI::Input::KeyboardAndMouse::SendInput;
use windows::Win32::UI::Input::KeyboardAndMouse::VIRTUAL_KEY;
use windows::Win32::UI::Input::KeyboardAndMouse::VK_ESCAPE;
use windows::Win32::UI::Input::KeyboardAndMouse::VK_LBUTTON;
use windows::Win32::UI::WindowsAndMessaging::*;
use windows::core::PCWSTR;
use windows::core::s;
use windows::core::w;

fn fg() -> isize {
    unsafe { GetForegroundWindow().0 as isize }
}

fn hwnd(h: isize) -> HWND {
    HWND(h as *mut _)
}

fn rect_of(h: isize) -> Option<RECT> {
    let mut r = RECT::default();
    unsafe { GetWindowRect(hwnd(h), &mut r).ok().map(|_| r) }
}

fn work_area(h: isize) -> RECT {
    unsafe {
        let mon = MonitorFromWindow(hwnd(h), MONITOR_DEFAULTTONEAREST);
        let mut info = MONITORINFO { cbSize: size_of::<MONITORINFO>() as u32, ..Default::default() };
        let _ = GetMonitorInfoW(mon, &mut info);
        info.rcWork
    }
}

fn set_pos(h: isize, x: i32, y: i32, w: i32, ht: i32, flags: SET_WINDOW_POS_FLAGS) {
    unsafe {
        let _ = SetWindowPos(hwnd(h), None, x, y, w, ht, flags | SWP_NOZORDER | SWP_NOACTIVATE);
    }
}

// ------------------------------------------------------------------------------------------- pin / tags

static PINNED: LazyLock<Mutex<HashSet<isize>>> = LazyLock::new(|| Mutex::new(HashSet::new()));
static TAGS: LazyLock<Mutex<HashMap<isize, Vec<String>>>> = LazyLock::new(|| Mutex::new(HashMap::new()));
/// the window that had focus before the current one (focuscurrentorlast)
pub static PREVIOUS: AtomicIsize = AtomicIsize::new(0);

pub fn is_pinned(h: isize) -> bool {
    PINNED.lock().contains(&h)
}

/// `pin`: Hyprland shows a pinned floating window above everything on every workspace; here it stays on top
pub fn toggle_pin(h: isize) {
    let h = if h == 0 { fg() } else { h };
    let on = !is_pinned(h);
    set_pin(h, on);
}

/// the pinned windows (focuspinned)
pub fn pinned_list() -> Vec<isize> {
    PINNED.lock().iter().copied().collect()
}

/// pins or unpins (topmost, the pin event); actions.rs also takes a pinned window off its workspace
pub fn set_pin(h: isize, pinned: bool) {
    {
        let mut set = PINNED.lock();
        if pinned { set.insert(h) } else { set.remove(&h) };
    }
    unsafe {
        let after = if pinned { HWND_TOPMOST } else { HWND_NOTOPMOST };
        let _ = SetWindowPos(hwnd(h), Some(after), 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
    }
    super::ipc::broadcast_events(&[format!("pin>>{:x},{}", h, u8::from(pinned))]);
}

pub fn tags(h: isize) -> Vec<String> {
    TAGS.lock().get(&h).cloned().unwrap_or_default()
}

/// `tagwindow +tag` / `-tag` / `tag` (toggle) on the active window (or `tagwindow tag address:0x..`)
pub fn tag(h: isize, tag: &str) {
    let h = if h == 0 { fg() } else { h };
    let mut map = TAGS.lock();
    let list = map.entry(h).or_default();
    let (op, name) = match tag.chars().next() {
        Some('+') => ('+', &tag[1..]),
        Some('-') => ('-', &tag[1..]),
        _ => ('t', tag),
    };
    let has = list.iter().any(|t| t == name);
    match (op, has) {
        ('+', false) | ('t', false) => list.push(name.to_string()),
        ('-', true) | ('t', true) => list.retain(|t| t != name),
        _ => {}
    }
}

pub fn clear_tags(h: isize) {
    TAGS.lock().remove(&if h == 0 { fg() } else { h });
}

// ------------------------------------------------------------------------------------------ geometry

pub fn center(h: isize) {
    let h = if h == 0 { fg() } else { h };
    let (Some(r), wa) = (rect_of(h), work_area(h)) else { return };
    let (w, ht) = (r.right - r.left, r.bottom - r.top);
    set_pos(h, wa.left + (wa.right - wa.left - w) / 2, wa.top + (wa.bottom - wa.top - ht) / 2, 0, 0, SWP_NOSIZE);
}

/// `x y` (relative) or `exact x y` (absolute); values may be `50%`
fn pair(arg: &str, base: (i32, i32)) -> Option<(bool, i32, i32)> {
    let mut parts: Vec<&str> = arg.split(|c: char| c.is_whitespace() || c == ',').filter(|s| !s.is_empty()).collect();
    let exact = parts.first() == Some(&"exact");
    if exact {
        parts.remove(0);
    }
    let num = |s: &str, of: i32| -> Option<i32> {
        match s.strip_suffix('%') {
            Some(p) => p.parse::<f64>().ok().map(|p| (p / 100.0 * of as f64) as i32),
            None => s.parse::<f64>().ok().map(|v| v as i32),
        }
    };
    Some((exact, num(parts.first()?, base.0)?, num(parts.get(1)?, base.1)?))
}

/// `moveactive` / `movewindowpixel`
pub fn move_by(h: isize, arg: &str) {
    let h = if h == 0 { fg() } else { h };
    let (Some(r), wa) = (rect_of(h), work_area(h)) else { return };
    let Some((exact, x, y)) = pair(arg, (wa.right - wa.left, wa.bottom - wa.top)) else { return };
    let (nx, ny) = if exact { (wa.left + x, wa.top + y) } else { (r.left + x, r.top + y) };
    set_pos(h, nx, ny, 0, 0, SWP_NOSIZE);
}

/// `resizewindowpixel`: `x y` (grow by) or `exact w h`
pub fn resize_by(h: isize, arg: &str) {
    let h = if h == 0 { fg() } else { h };
    let (Some(r), wa) = (rect_of(h), work_area(h)) else { return };
    let Some((exact, x, y)) = pair(arg, (wa.right - wa.left, wa.bottom - wa.top)) else { return };
    let (w, ht) = if exact { (x, y) } else { (r.right - r.left + x, r.bottom - r.top + y) };
    set_pos(h, 0, 0, w.max(50), ht.max(50), SWP_NOMOVE);
}

/// `bringactivetotop` / `alterzorder top|bottom`
pub fn zorder(h: isize, top: bool) {
    let h = if h == 0 { fg() } else { h };
    unsafe {
        let _ = SetWindowPos(hwnd(h), Some(if top { HWND_TOP } else { HWND_BOTTOM }), 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
    }
}

// --------------------------------------------------------------------------------------------- cursor

/// `movecursortocorner 0-3` (0 bottom-left, 1 bottom-right, 2 top-right, 3 top-left of the active window)
pub fn cursor_to_corner(arg: &str) {
    let Some(r) = rect_of(fg()) else { return };
    let (x, y) = match arg.trim() {
        "0" => (r.left, r.bottom - 1),
        "1" => (r.right - 1, r.bottom - 1),
        "2" => (r.right - 1, r.top),
        _ => (r.left, r.top),
    };
    unsafe {
        let _ = SetCursorPos(x, y);
    }
}

/// `movecursor x y` (desktop coordinates)
pub fn cursor_to(arg: &str) {
    let mut it = arg.split(|c: char| c.is_whitespace() || c == ',').filter_map(|s| s.parse::<i32>().ok());
    if let (Some(x), Some(y)) = (it.next(), it.next()) {
        unsafe {
            let _ = SetCursorPos(x, y);
        }
    }
}

// ----------------------------------------------------------------------------------------------- dpms

static DPMS_OFF: AtomicBool = AtomicBool::new(false);

/// `dpms off|on|toggle` (all monitors: Windows has no per-monitor power message)
pub fn dpms(arg: &str) {
    let off = match arg.split_whitespace().next().unwrap_or("toggle") {
        "off" => true,
        "on" => false,
        _ => !DPMS_OFF.load(Ordering::SeqCst),
    };
    DPMS_OFF.store(off, Ordering::SeqCst);
    unsafe {
        if off {
            let _ = PostMessageW(Some(HWND_BROADCAST), WM_SYSCOMMAND, WPARAM(SC_MONITORPOWER as usize), LPARAM(2));
        } else {
            let _ = PostMessageW(Some(HWND_BROADCAST), WM_SYSCOMMAND, WPARAM(SC_MONITORPOWER as usize), LPARAM(-1));
            // a 0-pixel mouse move wakes displays the message alone leaves asleep
            let mut p = POINT::default();
            let _ = GetCursorPos(&mut p);
            let _ = SetCursorPos(p.x, p.y);
        }
    }
}

// --------------------------------------------------------------------------------------------- input

/// `switchxkblayout <device> next|prev|<index>`: the foreground window's input language
pub fn switch_layout(cmd: &str) -> String {
    // size the buffer from the actual layout count: a fixed 32 truncated above 32 and `list[next]` panicked
    let count = unsafe { GetKeyboardLayoutList(None) };
    if count <= 0 {
        return "no keyboard layouts".into();
    }
    let mut list = vec![HKL::default(); count as usize];
    let n = unsafe { GetKeyboardLayoutList(Some(&mut list)) } as usize;
    if n == 0 {
        return "no keyboard layouts".into();
    }
    list.truncate(n);
    let n = list.len();
    let target = hwnd(fg());
    let current = unsafe {
        let tid = GetWindowThreadProcessId(target, None);
        windows::Win32::UI::Input::KeyboardAndMouse::GetKeyboardLayout(tid)
    };
    let at = list.iter().position(|h| *h == current).unwrap_or(0);
    let next = match cmd.trim() {
        "next" => (at + 1) % n,
        "prev" => (at + n - 1) % n,
        i => match i.parse::<usize>() {
            Ok(i) if i < n => i,
            _ => return "invalid layout index".into(),
        },
    };
    unsafe {
        let _ = PostMessageW(Some(target), WM_INPUTLANGCHANGEREQUEST, WPARAM(0), LPARAM(list[next].0 as isize));
    }
    // Hyprland: activelayout>>KEYBOARD,LAYOUT (the language id, eg. 0409, stands in for the layout name)
    super::ipc::broadcast_events(&[format!("activelayout>>keyboard,{:04X}", (list[next].0 as usize) & 0xFFFF)]);
    "ok".into()
}

fn key_input(vk: u16, up: bool) -> INPUT {
    INPUT {
        r#type: INPUT_KEYBOARD,
        Anonymous: INPUT_0 {
            ki: KEYBDINPUT { wVk: VIRTUAL_KEY(vk), wScan: 0, dwFlags: if up { KEYEVENTF_KEYUP } else { KEYBD_EVENT_FLAGS(0) }, time: 0, dwExtraInfo: 0 },
        },
    }
}

/// `sendshortcut MODS, key, [window]`: to the target (brought forward first) or the active window
pub fn send_shortcut(arg: &str) {
    let parts: Vec<&str> = arg.split(',').map(str::trim).collect();
    let (mods, key) = (parts.first().copied().unwrap_or(""), parts.get(1).copied().unwrap_or(""));
    if let Some(target) = parts.get(2).filter(|t| !t.is_empty())
        && let Some(c) = super::ipc::find_client(target)
    {
        unsafe {
            let _ = SetForegroundWindow(hwnd(c.hwnd as isize));
        }
    }
    let m = super::conf::Mods::parse(mods);
    let mut vks: Vec<u16> = Vec::new();
    if m.ctrl { vks.push(0x11) }
    if m.shift { vks.push(0x10) }
    if m.alt { vks.push(0x12) }
    if m.sup { vks.push(0x5B) }
    let Some(k) = super::binds::vk_for(key) else { return };
    let mut inputs: Vec<INPUT> = vks.iter().map(|&v| key_input(v, false)).collect();
    inputs.push(key_input(k as u16, false));
    inputs.push(key_input(k as u16, true));
    inputs.extend(vks.iter().rev().map(|&v| key_input(v, true)));
    unsafe {
        SendInput(&inputs, size_of::<INPUT>() as i32);
    }
}

// ------------------------------------------------------------------------------------- close / kill

pub fn terminate(h: isize) {
    let (pid, _) = crate::windows_api::WindowsApi::window_thread_process_id(h);
    if pid == 0 || pid == std::process::id() {
        return;
    }
    unsafe {
        if let Ok(p) = OpenProcess(PROCESS_TERMINATE, false, pid) {
            let _ = TerminateProcess(p, 1);
            let _ = windows::Win32::Foundation::CloseHandle(p);
        }
    }
    super::ipc::broadcast_events(&[format!("kill>>{h:x}")]);
}

pub fn close(h: isize) {
    unsafe {
        let _ = PostMessageW(Some(hwnd(h)), WM_CLOSE, WPARAM(0), LPARAM(0));
    }
}

/// `signal 9` kills, anything else asks the window to close
pub fn signal(h: isize, sig: &str) {
    let h = if h == 0 { fg() } else { h };
    if sig.trim() == "9" { terminate(h) } else { close(h) }
}

static KILL_MODE: AtomicBool = AtomicBool::new(false);

/// `hyprctl kill`: the next left click kills the window under it (Esc leaves)
pub fn kill_mode() -> String {
    if KILL_MODE.swap(true, Ordering::SeqCst) {
        return "ok".into();
    }
    std::thread::spawn(|| {
        unsafe {
            let cross = LoadCursorW(None, IDC_CROSS).ok();
            let previous = GetCursor();
            // let go of whatever is held now first
            while GetAsyncKeyState(VK_LBUTTON.0 as i32) < 0 {
                std::thread::sleep(std::time::Duration::from_millis(15));
            }
            for _ in 0..(60_000 / 15) {
                if let Some(c) = cross {
                    SetCursor(Some(c));
                }
                if GetAsyncKeyState(VK_ESCAPE.0 as i32) < 0 {
                    break;
                }
                if GetAsyncKeyState(VK_LBUTTON.0 as i32) < 0 {
                    let mut p = POINT::default();
                    let _ = GetCursorPos(&mut p);
                    let h = WindowFromPoint(p);
                    let root = GetAncestor(h, GA_ROOT);
                    let target = if root.0.is_null() { h.0 as isize } else { root.0 as isize };
                    if target != 0 && target != GetShellWindow().0 as isize {
                        terminate(target);
                    }
                    break;
                }
                std::thread::sleep(std::time::Duration::from_millis(15));
            }
            // every way out (Esc, the click, the 60 s timeout) puts the old cursor back: it used to stay a crosshair
            let _ = SetCursor(if previous.0.is_null() { None } else { Some(previous) });
        }
        KILL_MODE.store(false, Ordering::SeqCst);
    });
    "ok".into()
}

// ------------------------------------------------------------------------------------- notifications

struct Note {
    text: Vec<u16>,
    color: u32, // 0xBBGGRR
    error: bool,
    slot: i32, // stacking place 0..6, -1 for the error bar
}

static NOTES: LazyLock<Mutex<HashMap<isize, Note>>> = LazyLock::new(|| Mutex::new(HashMap::new()));
static ERROR_WINDOW: AtomicIsize = AtomicIsize::new(0);

/// Hyprland colours: `rgb(ff0000)`, `rgba(ff0000ff)`, `0xffff0000`; `0` = the icon's default
fn bgr(color: &str, icon: i32) -> u32 {
    let hex: String = color.trim().trim_start_matches("rgba(").trim_start_matches("rgb(").trim_start_matches("0x").trim_end_matches(')').to_string();
    let rgb = match hex.len() {
        6 => u32::from_str_radix(&hex, 16).ok(),
        8 if color.starts_with("0x") => u32::from_str_radix(&hex[2..], 16).ok(),
        8 => u32::from_str_radix(&hex[..6], 16).ok(),
        _ => None,
    };
    let rgb = rgb.filter(|&c| c != 0).unwrap_or(match icon {
        0 => 0xF2C94C, // warning
        1 => 0x56CCF2, // info
        2 => 0x6FCF97, // hint
        3 => 0xEB5757, // error
        4 => 0xBB86FC, // confused
        5 => 0x6FCF97, // ok
        _ => 0xBB86FC,
    });
    ((rgb & 0xFF) << 16) | (rgb & 0xFF00) | ((rgb >> 16) & 0xFF)
}

unsafe extern "system" fn note_proc(h: HWND, msg: u32, wparam: WPARAM, lparam: LPARAM) -> LRESULT {
    unsafe {
        match msg {
            WM_PAINT => {
                let mut ps = PAINTSTRUCT::default();
                let dc = BeginPaint(h, &mut ps);
                let mut rc = RECT::default();
                let _ = GetClientRect(h, &mut rc);
                let (text, color, error) = NOTES.lock().get(&(h.0 as isize)).map(|n| (n.text.clone(), n.color, n.error)).unwrap_or_default();
                let bg = CreateSolidBrush(COLORREF(if error { 0x00202060 } else { 0x00241B1E }));
                FillRect(dc, &rc, bg);
                let bar = CreateSolidBrush(COLORREF(color));
                FillRect(dc, &RECT { left: 0, top: 0, right: 6, bottom: rc.bottom }, bar);
                let font = CreateFontW(-15, 0, 0, 0, 500, 0, 0, 0, Default::default(), Default::default(), Default::default(), Default::default(), 0, w!("Segoe UI"));
                let old = SelectObject(dc, font.into());
                SetBkMode(dc, TRANSPARENT);
                SetTextColor(dc, COLORREF(0x00F0F0F0));
                let mut text = text;
                let mut tr = RECT { left: 18, top: 0, right: rc.right - 12, bottom: rc.bottom };
                DrawTextW(dc, &mut text, &mut tr, DT_SINGLELINE | DT_VCENTER | DT_END_ELLIPSIS);
                SelectObject(dc, old);
                let _ = DeleteObject(font.into());
                let _ = DeleteObject(bg.into());
                let _ = DeleteObject(bar.into());
                let _ = EndPaint(h, &ps);
                LRESULT(0)
            }
            WM_LBUTTONUP if !NOTES.lock().get(&(h.0 as isize)).is_some_and(|n| n.error) => {
                let _ = DestroyWindow(h);
                LRESULT(0)
            }
            WM_TIMER => {
                let _ = DestroyWindow(h);
                LRESULT(0)
            }
            WM_DESTROY => {
                if let Some(note) = NOTES.lock().remove(&(h.0 as isize))
                    && note.slot >= 0
                {
                    NOTE_SLOTS.fetch_and(!(1 << note.slot), Ordering::SeqCst);
                }
                if ERROR_WINDOW.load(Ordering::SeqCst) == h.0 as isize {
                    ERROR_WINDOW.store(0, Ordering::SeqCst);
                }
                PostQuitMessage(0);
                LRESULT(0)
            }
            _ => DefWindowProcW(h, msg, wparam, lparam),
        }
    }
}

// ------------------------------------------------------------------------------------------- urgent

/// the last window that flashed its taskbar button (Hyprland's urgent window), 0 = none
pub static URGENT: AtomicIsize = AtomicIsize::new(0);
static SHELLHOOK: std::sync::atomic::AtomicU32 = std::sync::atomic::AtomicU32::new(0);
const HSHELL_FLASH: usize = 0x8006;

unsafe extern "system" fn urgent_proc(h: HWND, msg: u32, wparam: WPARAM, lparam: LPARAM) -> LRESULT {
    let hook = SHELLHOOK.load(Ordering::SeqCst);
    if hook != 0 && msg == hook {
        // a flash sends several messages, and apps like Discord flash on a timer: like Hyprland (urgency is set
        // once until the window is focused), report a window once, then again only after it was activated
        static REPORTED: AtomicIsize = AtomicIsize::new(0);
        let w = lparam.0;
        match wparam.0 & 0xFFFF {
            HSHELL_FLASH => {
                if w != 0 && w != fg() && REPORTED.swap(w, Ordering::SeqCst) != w {
                    URGENT.store(w, Ordering::SeqCst);
                    super::ipc::broadcast_events(&[format!("urgent>>{w:x}")]);
                }
            }
            // HSHELL_WINDOWACTIVATED / HSHELL_RUDEAPPACTIVATED: the reported window got focus, it can be urgent again
            0x4 | 0x8004 => {
                let _ = REPORTED.compare_exchange(w, 0, Ordering::SeqCst, Ordering::SeqCst);
                let _ = URGENT.compare_exchange(w, 0, Ordering::SeqCst, Ordering::SeqCst);
            }
            _ => {}
        }
        return LRESULT(0);
    }
    unsafe { DefWindowProcW(h, msg, wparam, lparam) }
}

/// `urgent>>ADDRESS` when a window asks for attention (FlashWindowEx), from a hidden shell-hook window
pub fn watch_urgent() {
    std::thread::spawn(|| unsafe {
        let name = w!("AetherWMUrgent");
        let class = WNDCLASSW { lpfnWndProc: Some(urgent_proc), lpszClassName: name, ..Default::default() };
        RegisterClassW(&class);
        // a real (never shown) top-level window: message-only windows get no shell hook messages
        let Ok(win) = CreateWindowExW(WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE, name, w!("AetherWM urgent"), WS_POPUP, 0, 0, 0, 0, None, None, None, None)
        else {
            return;
        };
        // without Explorer nobody is the "task manager" window and Windows sends no shell hook messages at all:
        // take that role only while it is free (Explorer, when it runs, keeps it). GetTaskmanWindow / SetTaskmanWindow
        // are undocumented user32 exports that some SDK import libraries do not ship, so resolving them at run time
        // keeps the link working instead of failing with LNK2019.
        type TaskmanWindowFn = unsafe extern "system" fn() -> HWND;
        type SetTaskmanWindowFn = unsafe extern "system" fn(HWND) -> i32;
        let user32 = GetModuleHandleW(w!("user32.dll")).unwrap_or_default();
        let taskman = GetProcAddress(user32, s!("GetTaskmanWindow")).map(|f| std::mem::transmute::<_, TaskmanWindowFn>(f));
        let set_taskman = GetProcAddress(user32, s!("SetTaskmanWindow")).map(|f| std::mem::transmute::<_, SetTaskmanWindowFn>(f));
        if let (Some(taskman), Some(set_taskman)) = (taskman, set_taskman) {
            if taskman().0.is_null() {
                let _ = set_taskman(win);
            }
        }
        SHELLHOOK.store(RegisterWindowMessageW(w!("SHELLHOOK")), Ordering::SeqCst);
        if !RegisterShellHookWindow(win).as_bool() {
            tracing::warn!("hypr: no shell hook, urgent events are off");
            return;
        }
        let mut msg = MSG::default();
        while GetMessageW(&mut msg, None, 0, 0).as_bool() {
            let _ = TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }
    });
}

fn register_class() -> PCWSTR {
    static DONE: std::sync::Once = std::sync::Once::new();
    let name = w!("AetherWMNotify");
    DONE.call_once(|| unsafe {
        let class = WNDCLASSW {
            lpfnWndProc: Some(note_proc),
            lpszClassName: name,
            hCursor: LoadCursorW(None, IDC_ARROW).unwrap_or_default(),
            ..Default::default()
        };
        RegisterClassW(&class);
    });
    name
}

/// the six stacking places of the top-right notes, one bit each
static NOTE_SLOTS: AtomicU32 = AtomicU32::new(0);

/// a free place for a new note (0 when all six are taken), so two open notes never sit on top of each other
fn take_slot() -> i32 {
    loop {
        let used = NOTE_SLOTS.load(Ordering::SeqCst);
        let free = (0..6).find(|i| used & (1 << i) == 0).unwrap_or(0);
        if NOTE_SLOTS.compare_exchange(used, used | (1 << free), Ordering::SeqCst, Ordering::SeqCst).is_ok() {
            return free;
        }
    }
}

/// a note in the top-right corner of the monitor under the cursor (time_ms 0 = until clicked / dismissed)
fn show(text: String, color: u32, time_ms: u32, error: bool) {
    std::thread::spawn(move || unsafe {
        let class = register_class();
        let mut p = POINT::default();
        let _ = GetCursorPos(&mut p);
        let mut info = MONITORINFO { cbSize: size_of::<MONITORINFO>() as u32, ..Default::default() };
        let _ = GetMonitorInfoW(MonitorFromPoint(p, MONITOR_DEFAULTTONEAREST), &mut info);
        let wa = info.rcWork;
        let (w, h) = if error { (wa.right - wa.left, 34) } else { ((text.chars().count() as i32 * 8 + 60).clamp(260, 640), 44) };
        let slot = if error { 0 } else { take_slot() };
        let (x, y) = if error { (wa.left, wa.top) } else { (wa.right - w - 16, wa.top + 16 + slot * (h + 8)) };
        let Ok(win) = CreateWindowExW(
            WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE,
            class,
            w!("AetherWM"),
            WS_POPUP,
            x, y, w, h,
            None, None, None, None,
        ) else {
            return;
        };
        let wide: Vec<u16> = text.encode_utf16().collect();
        NOTES.lock().insert(win.0 as isize, Note { text: wide, color, error, slot: if error { -1 } else { slot } });
        if error {
            let old = ERROR_WINDOW.swap(win.0 as isize, Ordering::SeqCst);
            if old != 0 {
                let _ = PostMessageW(Some(hwnd(old)), WM_TIMER, WPARAM(0), LPARAM(0));
            }
        }
        let _ = ShowWindow(win, SW_SHOWNOACTIVATE);
        if time_ms > 0 {
            SetTimer(Some(win), 1, time_ms, None);
        }
        let mut msg = MSG::default();
        while GetMessageW(&mut msg, None, 0, 0).as_bool() {
            let _ = TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }
    });
}

/// `hyprctl notify <icon> <time_ms> <color> [fontsize:N] <message>`
pub fn notify(args: &str) -> String {
    let mut it = args.splitn(4, ' ');
    let icon = it.next().and_then(|s| s.parse::<i32>().ok()).unwrap_or(-1);
    let Some(time) = it.next().and_then(|s| s.parse::<u32>().ok()) else { return "invalid time".into() };
    let color = it.next().unwrap_or("0");
    let mut message = it.next().unwrap_or("").trim();
    if let Some(rest) = message.strip_prefix("fontsize:") {
        message = rest.split_once(' ').map_or("", |(_, m)| m.trim());
    }
    show(message.to_string(), bgr(color, icon), time, false);
    "ok".into()
}

/// `hyprctl dismissnotify [n]`: the oldest n (all when n is -1 or missing)
pub fn dismiss(args: &str) -> String {
    let n = args.trim().parse::<i64>().unwrap_or(-1);
    let mut list: Vec<isize> = NOTES.lock().iter().filter(|(_, v)| !v.error).map(|(k, _)| *k).collect();
    list.sort_unstable();
    let take = if n < 0 { list.len() } else { (n as usize).min(list.len()) };
    for h in list.into_iter().take(take) {
        unsafe {
            let _ = PostMessageW(Some(hwnd(h)), WM_TIMER, WPARAM(0), LPARAM(0));
        }
    }
    "ok".into()
}

/// `hyprctl seterror <color> <message>` / `seterror disable`: a bar along the top until disabled
pub fn set_error(args: &str) -> String {
    let args = args.trim();
    if args == "disable" || args.is_empty() {
        let old = ERROR_WINDOW.swap(0, Ordering::SeqCst);
        if old != 0 {
            unsafe {
                let _ = PostMessageW(Some(hwnd(old)), WM_TIMER, WPARAM(0), LPARAM(0));
            }
        }
        return "ok".into();
    }
    let (color, message) = args.split_once(' ').unwrap_or((args, ""));
    show(message.to_string(), bgr(color, 3), 0, true);
    "ok".into()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn colours() {
        assert_eq!(bgr("rgb(ff0000)", 0), 0x0000FF);
        assert_eq!(bgr("rgba(00ff00ff)", 0), 0x00FF00);
        assert_eq!(bgr("0xff0000ff", 0), 0xFF0000);
        assert_eq!(bgr("0", 3), 0x5757EB);
    }

    #[test]
    fn pairs() {
        assert_eq!(pair("10 -20", (100, 100)), Some((false, 10, -20)));
        assert_eq!(pair("exact 50% 25%", (200, 400)), Some((true, 100, 100)));
        assert_eq!(pair("nope", (1, 1)), None);
    }

    #[test]
    fn tagging() {
        tag(42, "+a");
        tag(42, "b");
        tag(42, "b");
        tag(42, "+a");
        assert_eq!(tags(42), vec!["a".to_string()]);
        tag(42, "-a");
        assert!(tags(42).is_empty());
    }
}
