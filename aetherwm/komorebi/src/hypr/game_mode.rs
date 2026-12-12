//! Game mode: while a game is the foreground window, AetherWM's key and mouse binds step aside so the game gets
//! every key (Overwatch uses Alt+T, Alt+number and more). Binds that hold the Windows key keep working, so there
//! is always a way out of the game.
//!
//! A window counts as a game when any of these is true:
//! - `hypr::is_game` knows it (engine window class, or an exe in a game library folder);
//! - its exe or folder is in the user's list, `%USERPROFILE%\.config\aether\games.txt` (one per line, `#` comments);
//! - Windows reports an exclusive fullscreen Direct3D app.
//!
//! The check runs on its own thread, a few times a second, never on the hook thread: reading a process's path can
//! stall, and a slow hook makes Windows remove it.

use std::path::PathBuf;
use std::sync::atomic::AtomicBool;
use std::sync::atomic::Ordering;
use std::time::Duration;
use std::time::SystemTime;

use windows::Win32::UI::Shell::QUNS_RUNNING_D3D_FULL_SCREEN;
use windows::Win32::UI::Shell::SHQueryUserNotificationState;
use windows::Win32::UI::WindowsAndMessaging::GetForegroundWindow;

use crate::Window;

static ACTIVE: AtomicBool = AtomicBool::new(false);

/// A game window seen in front, and the workspace it belongs to. A game is never tiled, so a workspace switch used
/// to leave it covering every workspace; now it is minimized when its workspace is left and comes back with it
/// (2026-12-07). Switch with Super+number in a game - binds without SUPER go to the game.
struct Game {
    path: String,
    home: Option<(usize, usize)>,
    minimized_by_us: bool,
}

static GAMES: std::sync::LazyLock<parking_lot::Mutex<std::collections::HashMap<isize, Game>>> =
    std::sync::LazyLock::new(|| parking_lot::Mutex::new(std::collections::HashMap::new()));

/// the shell reads this: the path of a running game, empty when there is none (Settings > Game mode turns on by it)
fn running_path() -> Option<PathBuf> {
    let home = std::env::var_os("USERPROFILE")?;
    Some(PathBuf::from(home).join(".config").join("aether").join("game-running.txt"))
}

fn write_running(path: &str) {
    if let Some(file) = running_path() {
        if let Some(dir) = file.parent() {
            let _ = std::fs::create_dir_all(dir);
        }
        let _ = std::fs::write(file, path);
    }
}

/// after a workspace switch: games on the workspace that was left are minimized, games on the one shown come back.
/// `before` is the (monitor, workspace) that was focused before the switch.
pub fn follow_workspace(wm: &mut crate::window_manager::WindowManager, before: (usize, usize)) {
    use windows::Win32::Foundation::HWND;
    use windows::Win32::UI::WindowsAndMessaging::{IsIconic, IsWindow, ShowWindowAsync, SW_MINIMIZE, SW_RESTORE};
    let hwnds: Vec<isize> = GAMES.lock().keys().copied().collect();
    for hwnd in hwnds {
        let h = HWND(hwnd as _);
        if !unsafe { IsWindow(Some(h)) }.as_bool() {
            GAMES.lock().remove(&hwnd);
            continue;
        }
        let iconic = unsafe { IsIconic(h) }.as_bool();
        let monitor = wm.monitor_idx_from_window(Window::from(hwnd));
        let mut games = GAMES.lock();
        let Some(game) = games.get_mut(&hwnd) else { continue };
        // restored by hand somewhere else (taskbar, Alt+Tab): it lives where it was restored
        if game.minimized_by_us && !iconic {
            game.minimized_by_us = false;
            game.home = None;
        }
        if game.home.is_none() {
            if iconic {
                continue; // minimized by the user: leave it alone
            }
            let Some(m) = monitor else { continue };
            let ws = if m == before.0 {
                before.1
            } else {
                wm.monitors().get(m).map(|x| x.focused_workspace_idx()).unwrap_or(0)
            };
            game.home = Some((m, ws));
        }
        let Some((m, ws)) = game.home else { continue };
        let Some(shown) = wm.monitors().get(m).map(|x| x.focused_workspace_idx()) else { continue };
        if shown != ws && !iconic {
            tracing::info!("hypr: game {} stays on workspace {} - minimizing it", game.path, ws + 1);
            game.minimized_by_us = true;
            unsafe {
                let _ = ShowWindowAsync(h, SW_MINIMIZE);
            }
        } else if shown == ws && game.minimized_by_us {
            tracing::info!("hypr: back on workspace {} - restoring game {}", ws + 1, game.path);
            game.minimized_by_us = false;
            unsafe {
                let _ = ShowWindowAsync(h, SW_RESTORE);
            }
            // a bare SetForegroundWindow from this background thread is refused while the user is
            // clicking something else, and the restored game then stayed behind every window (only
            // Task Manager got it back). The WM's own helper passes the foreground lock first.
            if let Err(error) = crate::windows_api::WindowsApi::raise_and_focus_window(hwnd) {
                tracing::warn!("hypr: could not bring game {} back to the front: {error}", game.path);
            }
        }
    }
}

/// a game is in front: binds without the Windows key must let keys through
pub fn active() -> bool {
    ACTIVE.load(Ordering::Relaxed)
}

/// the user's list file, shared with the shell
pub fn list_path() -> Option<PathBuf> {
    let home = std::env::var_os("USERPROFILE")?;
    Some(PathBuf::from(home).join(".config").join("aether").join("games.txt"))
}

/// lower-case entries of the list: an exe name ("overwatch.exe") or a piece of a folder path ("\\games\\")
fn read_list(path: &PathBuf) -> Vec<String> {
    std::fs::read_to_string(path)
        .unwrap_or_default()
        .lines()
        .map(|l| l.split('#').next().unwrap_or("").trim().to_ascii_lowercase().replace('/', "\\"))
        .filter(|l| !l.is_empty())
        .collect()
}

fn in_list(list: &[String], path: &str) -> bool {
    let p = path.to_ascii_lowercase().replace('/', "\\");
    let exe = p.rsplit('\\').next().unwrap_or("");
    list.iter().any(|entry| if entry.contains('\\') { p.contains(entry.as_str()) } else { exe == entry })
}

fn exclusive_fullscreen() -> bool {
    unsafe { SHQueryUserNotificationState() }.is_ok_and(|state| state == QUNS_RUNNING_D3D_FULL_SCREEN)
}

pub fn start() {
    let _ = std::thread::Builder::new().name("hypr-game-mode".into()).spawn(|| {
        let list_file = list_path();
        let mut list: Vec<String> = Vec::new();
        let mut list_stamp: Option<SystemTime> = None;
        let mut last_hwnd = 0isize;
        let mut last_game = false;
        let mut ticks = 0u32;
        let mut running = String::from("?");
        loop {
            // pick up edits to the list without a restart
            if let Some(file) = &list_file {
                let stamp = std::fs::metadata(file).and_then(|m| m.modified()).ok();
                if stamp != list_stamp {
                    list_stamp = stamp;
                    list = read_list(file);
                    last_hwnd = 0;
                }
            }

            let hwnd = unsafe { GetForegroundWindow() }.0 as isize;
            // the window's identity only needs reading when the foreground changes (or every few seconds,
            // since a game can swap its window); fullscreen is cheap and can change any time
            if hwnd != last_hwnd || ticks % 10 == 0 {
                last_hwnd = hwnd;
                last_game = hwnd != 0 && {
                    let window = Window::from(hwnd);
                    match (window.class(), window.path()) {
                        (Ok(class), Ok(path)) => super::is_game(&class, &path) || in_list(&list, &path),
                        _ => false,
                    }
                };
            }
            if last_game && hwnd != 0 {
                GAMES.lock().entry(hwnd).or_insert_with(|| Game {
                    path: Window::from(hwnd).path().unwrap_or_default(),
                    home: None,
                    minimized_by_us: false,
                });
            }
            // a game counts as running until its window closes, in front or not
            let now_running = {
                use windows::Win32::Foundation::HWND;
                use windows::Win32::UI::WindowsAndMessaging::IsWindow;
                let mut games = GAMES.lock();
                games.retain(|h, _| unsafe { IsWindow(Some(HWND(*h as _))) }.as_bool());
                games.values().next().map(|g| g.path.clone()).unwrap_or_default()
            };
            if now_running != running {
                tracing::info!("hypr: running game: {}", if now_running.is_empty() { "none" } else { now_running.as_str() });
                write_running(&now_running);
                running = now_running;
            }
            let game = last_game || exclusive_fullscreen();
            if ACTIVE.swap(game, Ordering::Relaxed) != game {
                tracing::info!("hypr: game mode {}", if game { "on (binds without SUPER pass to the game)" } else { "off" });
            }
            ticks = ticks.wrapping_add(1);
            std::thread::sleep(Duration::from_millis(300));
        }
    });
}

#[cfg(test)]
mod tests {
    use super::in_list;

    #[test]
    fn list_matches_exe_or_folder() {
        let list = vec!["overwatch.exe".to_string(), "\\my games\\".to_string()];
        assert!(in_list(&list, r"C:\Program Files (x86)\Overwatch\_retail_\Overwatch.exe"));
        assert!(in_list(&list, "D:/My Games/thing/run.exe"));
        assert!(!in_list(&list, r"C:\Windows\explorer.exe"));
    }
}
