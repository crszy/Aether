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
