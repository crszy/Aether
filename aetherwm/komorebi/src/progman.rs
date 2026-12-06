//! Aether: a stand-in for Explorer's desktop window, so Wallpaper Engine (and anything else that draws on the
//! desktop) works while Aether is the shell and Explorer isn't running.
//!
//! Wallpaper Engine finds the window of class "Progman", sends it 0x052C ("make a WorkerW") and draws its
//! wallpaper into the WorkerW that appears. On Windows 11 24H2+ that WorkerW is a child of Progman, under the
//! icons (SHELLDLL_DefView). We make the same: a Progman at the very bottom of the z-order covering every screen,
//! a hidden SHELLDLL_DefView child (hidden so Aether's own desktop layer doesn't treat it as the icons), and the
//! WorkerW child on 0x052C. Nothing is made while a real Progman exists (Explorer is the shell); a watcher makes it
//! when Explorer quits mid-session and removes it when Explorer comes back.
//! `aether { desktop_window = false }` turns it off. com/mod.rs ignores this window when it checks for Explorer (it
//! used to crash on it).

use std::sync::Once;
use std::sync::atomic::AtomicIsize;
use std::sync::atomic::Ordering;
use windows::Win32::Foundation::HWND;
use windows::Win32::Foundation::LPARAM;
use windows::Win32::Foundation::LRESULT;
use windows::Win32::Foundation::WPARAM;
use windows::Win32::UI::WindowsAndMessaging::CreateWindowExW;
use windows::Win32::UI::WindowsAndMessaging::DefWindowProcW;
use windows::Win32::UI::WindowsAndMessaging::DispatchMessageW;
use windows::Win32::UI::WindowsAndMessaging::FindWindowExW;
use windows::Win32::UI::WindowsAndMessaging::FindWindowW;
use windows::Win32::UI::WindowsAndMessaging::GetMessageW;
use windows::Win32::UI::WindowsAndMessaging::GetWindow;
use windows::Win32::UI::WindowsAndMessaging::GetWindowThreadProcessId;
use windows::Win32::UI::WindowsAndMessaging::IsIconic;
use windows::Win32::UI::WindowsAndMessaging::IsWindowVisible;
use windows::Win32::UI::WindowsAndMessaging::GW_HWNDNEXT;
use windows::Win32::UI::WindowsAndMessaging::SWP_NOMOVE;
use windows::Win32::UI::WindowsAndMessaging::SWP_NOSIZE;
use windows::Win32::Graphics::Dwm::DwmGetWindowAttribute;
use windows::Win32::Graphics::Dwm::DWMWA_CLOAKED;
use windows::Win32::UI::WindowsAndMessaging::PostMessageW;
use windows::Win32::UI::WindowsAndMessaging::PostQuitMessage;
use windows::Win32::UI::WindowsAndMessaging::RegisterWindowMessageW;
use windows::Win32::UI::WindowsAndMessaging::HWND_BROADCAST;
use windows::Win32::UI::WindowsAndMessaging::WM_CLOSE;
use windows::Win32::UI::WindowsAndMessaging::WM_DESTROY;
use windows::Win32::UI::WindowsAndMessaging::GetSystemMetrics;
use windows::Win32::UI::WindowsAndMessaging::SetWindowPos;
use windows::Win32::UI::WindowsAndMessaging::TranslateMessage;
use windows::Win32::UI::WindowsAndMessaging::HWND_BOTTOM;
use windows::Win32::UI::WindowsAndMessaging::MA_NOACTIVATE;
use windows::Win32::UI::WindowsAndMessaging::MSG;
use windows::Win32::UI::WindowsAndMessaging::SM_CXVIRTUALSCREEN;
use windows::Win32::UI::WindowsAndMessaging::SM_CYVIRTUALSCREEN;
use windows::Win32::UI::WindowsAndMessaging::SM_XVIRTUALSCREEN;
use windows::Win32::UI::WindowsAndMessaging::SM_YVIRTUALSCREEN;
use windows::Win32::UI::WindowsAndMessaging::SWP_NOACTIVATE;
use windows::Win32::UI::WindowsAndMessaging::SWP_NOZORDER;
use windows::Win32::UI::WindowsAndMessaging::WINDOWPOS;
use windows::Win32::UI::WindowsAndMessaging::WM_DISPLAYCHANGE;
use windows::Win32::UI::WindowsAndMessaging::WM_MOUSEACTIVATE;
use windows::Win32::UI::WindowsAndMessaging::WM_WINDOWPOSCHANGING;
use windows::Win32::UI::WindowsAndMessaging::WNDCLASSW;
use windows::Win32::UI::WindowsAndMessaging::WS_CHILD;
use windows::Win32::UI::WindowsAndMessaging::WS_CLIPCHILDREN;
use windows::Win32::UI::WindowsAndMessaging::WS_CLIPSIBLINGS;
use windows::Win32::UI::WindowsAndMessaging::WS_EX_NOACTIVATE;
use windows::Win32::UI::WindowsAndMessaging::WS_EX_TOOLWINDOW;
use windows::Win32::UI::WindowsAndMessaging::WS_POPUP;
use windows::Win32::UI::WindowsAndMessaging::WS_VISIBLE;
use windows::core::w;
use windows::core::PCWSTR;

use crate::windows_api::WindowsApi;

const SPAWN_WORKERW: u32 = 0x052C;
static START: Once = Once::new();

fn screen() -> (i32, i32, i32, i32) {
    unsafe {
        (
            GetSystemMetrics(SM_XVIRTUALSCREEN),
            GetSystemMetrics(SM_YVIRTUALSCREEN),
            GetSystemMetrics(SM_CXVIRTUALSCREEN),
            GetSystemMetrics(SM_CYVIRTUALSCREEN),
        )
    }
}

fn fit_children(progman: HWND) {
    let (_, _, w, h) = screen();
    unsafe {
        if let Ok(worker) = FindWindowExW(Some(progman), None, w!("WorkerW"), PCWSTR::null()) {
            let _ = SetWindowPos(worker, None, 0, 0, w, h, SWP_NOZORDER | SWP_NOACTIVATE);
        }
    }
}

extern "system" fn progman_proc(hwnd: HWND, message: u32, wparam: WPARAM, lparam: LPARAM) -> LRESULT {
    match message {
        SPAWN_WORKERW => {
            unsafe {
                if FindWindowExW(Some(hwnd), None, w!("WorkerW"), PCWSTR::null()).is_err() {
                    let (_, _, w, h) = screen();
                    let h_module = WindowsApi::module_handle_w().ok();
                    let _ = CreateWindowExW(
                        Default::default(),
                        w!("WorkerW"),
                        w!(""),
                        WS_CHILD | WS_VISIBLE | WS_CLIPSIBLINGS | WS_CLIPCHILDREN,
                        0,
                        0,
                        w,
                        h,
                        Some(hwnd),
                        None,
                        h_module.map(|m| m.into()),
                        None,
                    );
                    tracing::info!("progman: made the desktop WorkerW (asked by another program)");
                }
            }
            LRESULT(0)
        }
        // always the bottom window, never activated
        WM_WINDOWPOSCHANGING => {
            if lparam.0 != 0 {
                let pos = unsafe { &mut *(lparam.0 as *mut WINDOWPOS) };
                pos.hwndInsertAfter = HWND_BOTTOM;
            }
            LRESULT(0)
        }
        WM_MOUSEACTIVATE => LRESULT(MA_NOACTIVATE as isize),
        WM_DESTROY => {
            OURS.store(0, Ordering::SeqCst);
            unsafe { PostQuitMessage(0) };
            LRESULT(0)
        }
        WM_DISPLAYCHANGE => {
            let (x, y, w, h) = screen();
            unsafe {
                let _ = SetWindowPos(hwnd, Some(HWND_BOTTOM), x, y, w, h, SWP_NOACTIVATE);
            }
            fit_children(hwnd);
            LRESULT(0)
        }
        _ => unsafe { DefWindowProcW(hwnd, message, wparam, lparam) },
    }
}

extern "system" fn child_proc(hwnd: HWND, message: u32, wparam: WPARAM, lparam: LPARAM) -> LRESULT {
    unsafe { DefWindowProcW(hwnd, message, wparam, lparam) }
}

/// Our stand-in Progman (0 = none). Set by its own thread, cleared on WM_DESTROY.
static OURS: AtomicIsize = AtomicIsize::new(0);

/// a Progman made by another process (Explorer) exists
fn foreign_progman() -> bool {
    let mut after: Option<HWND> = None;
    loop {
        let Ok(h) = (unsafe { FindWindowExW(None, after, w!("Progman"), PCWSTR::null()) }) else { return false };
        let mut pid = 0u32;
        unsafe { GetWindowThreadProcessId(h, Some(&mut pid)) };
        if pid != std::process::id() {
            return true;
        }
        after = Some(h);
    }
}

fn register_classes() {
    static CLASSES: Once = Once::new();
    CLASSES.call_once(|| unsafe {
        let Ok(h_module) = WindowsApi::module_handle_w() else { return };
        let progman_class = WNDCLASSW {
            hInstance: h_module.into(),
            lpszClassName: w!("Progman"),
            lpfnWndProc: Some(progman_proc),
            hbrBackground: WindowsApi::create_solid_brush(0),
            ..Default::default()
        };
        let _ = WindowsApi::register_class_w(&progman_class);
        for class in [w!("WorkerW"), w!("SHELLDLL_DefView")] {
            let c = WNDCLASSW {
                hInstance: h_module.into(),
                lpszClassName: class,
                lpfnWndProc: Some(child_proc),
                hbrBackground: WindowsApi::create_solid_brush(0),
                ..Default::default()
            };
            let _ = WindowsApi::register_class_w(&c);
        }
    });
}

/// Makes the stand-in on its own thread (which runs its message loop until it is closed). Returns once it exists
/// (true) or failed (false). `announce`: Explorer went away during this session, so programs that drew on its
/// desktop (Wallpaper Engine) lost their window - send "TaskbarCreated" like a starting Explorer does, so they look
/// for the desktop again.
fn make(announce: bool) -> bool {
    let (tx, rx) = std::sync::mpsc::channel::<bool>();
    std::thread::spawn(move || unsafe {
        register_classes();
        let Ok(h_module) = WindowsApi::module_handle_w() else {
            let _ = tx.send(false);
            return;
        };
        let (x, y, w, h) = screen();
        let Ok(progman) = CreateWindowExW(
            WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE,
            w!("Progman"),
            w!("Program Manager"),
            WS_POPUP | WS_VISIBLE | WS_CLIPCHILDREN,
            x,
            y,
            w,
            h,
            None,
            None,
            Some(h_module.into()),
            None,
        ) else {
            tracing::warn!("progman: could not make the desktop window");
            let _ = tx.send(false);
            return;
        };
        // hidden: Wallpaper Engine looks for it, Aether's desktop layer only uses visible icons
        let _ = CreateWindowExW(
            Default::default(),
            w!("SHELLDLL_DefView"),
            w!(""),
            WS_CHILD,
            0,
            0,
            0,
            0,
            Some(progman),
            None,
            Some(h_module.into()),
            None,
        );
        let _ = SetWindowPos(progman, Some(HWND_BOTTOM), x, y, w, h, SWP_NOACTIVATE);
        OURS.store(progman.0 as isize, Ordering::SeqCst);
        tracing::info!("progman: made a desktop window for Wallpaper Engine");
        let _ = tx.send(true);
        if announce {
            let msg = RegisterWindowMessageW(w!("TaskbarCreated"));
            if msg != 0 {
                let _ = PostMessageW(Some(HWND_BROADCAST), msg, WPARAM(0), LPARAM(0));
                tracing::info!("progman: Explorer had quit - sent TaskbarCreated so desktop programs reattach");
            }
        }
        let mut m = MSG::default();
        while GetMessageW(&mut m, None, 0, 0).as_bool() {
            let _ = TranslateMessage(&m);
            DispatchMessageW(&m);
        }
    });
    rx.recv().unwrap_or(false)
}

/// Some window on screen sits under the stand-in. It paints black over every monitor, so that window (an app sent
/// "to the bottom", a shell's wallpaper) is hidden behind it: apps and SekaiPop's wallpaper vanished into black
/// after its dock pin lowered windows (2026-12-06).
fn something_below(progman: HWND) -> bool {
    let mut w = unsafe { GetWindow(progman, GW_HWNDNEXT) };
    while let Ok(h) = w {
        if h.0.is_null() {
            break;
        }
        unsafe {
            if IsWindowVisible(h).as_bool() && !IsIconic(h).as_bool() {
                let mut cloaked = 0u32;
                let got = DwmGetWindowAttribute(
                    h,
                    DWMWA_CLOAKED,
                    (&mut cloaked as *mut u32).cast(),
                    std::mem::size_of::<u32>() as u32,
                );
                if got.is_err() || cloaked == 0 {
                    return true;
                }
            }
        }
        w = unsafe { GetWindow(h, GW_HWNDNEXT) };
    }
    false
}

/// Starts (once) a watcher that keeps the stand-in desktop window in step with Explorer: made whenever no
/// Explorer Progman exists - also when Explorer quits after AetherWM started (it used to be checked only once at
/// start, so closing Explorer later left Wallpaper Engine with nowhere to draw) - and removed when Explorer's
/// comes back.
pub fn ensure() {
    START.call_once(|| {
        std::thread::spawn(|| {
            let mut explorer_seen = false;
            let mut failed = false;
            loop {
                let ours = OURS.load(Ordering::SeqCst);
                if foreign_progman() {
                    if !explorer_seen {
                        tracing::info!("progman: Explorer's desktop window is there, not making one");
                    }
                    explorer_seen = true;
                    if ours != 0 {
                        tracing::info!("progman: Explorer's desktop window is back, removing ours");
                        unsafe {
                            let _ = PostMessageW(Some(HWND(ours as _)), WM_CLOSE, WPARAM(0), LPARAM(0));
                        }
                    }
                } else if ours == 0 && !failed {
                    failed = !make(explorer_seen);
                }
                // keep ours at the very bottom, checked every half second between the 2 s Explorer checks
                for _ in 0..4 {
                    let ours = OURS.load(Ordering::SeqCst);
                    if ours != 0 && something_below(HWND(ours as _)) {
                        unsafe {
                            let _ = SetWindowPos(
                                HWND(ours as _),
                                Some(HWND_BOTTOM),
                                0,
                                0,
                                0,
                                0,
                                SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE,
                            );
                        }
                    }
                    std::thread::sleep(std::time::Duration::from_millis(500));
                }
            }
        });
    });
}