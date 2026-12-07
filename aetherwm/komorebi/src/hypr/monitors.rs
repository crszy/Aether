//! Hyprland's `monitor =` lines on Windows: each monitor's display mode (size and refresh rate), plus the
//! refresh rate animations run at.
//!
//!   monitor = NAME, MODE, POSITION, SCALE
//!   NAME      DISPLAY5, desc:<part of the monitor's id, e.g. HGC2400>, or empty for every monitor
//!   MODE      preferred  leave it as Windows has it
//!             highrr     the fastest refresh rate at the size it has now
//!             highres    the biggest size (at its fastest refresh rate)
//!             1920x1080@100 / 1920x1080 (the refresh rate it has now, or the fastest)
//!   POSITION and SCALE stay Windows' (Settings > Display); "disable" is not done.
//! A line naming the monitor wins over an empty-name line, whatever the order (like Hyprland).
//!
//!   aether:animation_fps = 0    animations run at the fastest monitor's refresh rate (the default)
//!   aether:animation_fps = 144  a fixed rate instead

use std::sync::atomic::Ordering;

use windows::core::PCWSTR;
use windows::Win32::Graphics::Gdi::ChangeDisplaySettingsExW;
use windows::Win32::Graphics::Gdi::EnumDisplayDevicesW;
use windows::Win32::Graphics::Gdi::EnumDisplaySettingsW;
use windows::Win32::Graphics::Gdi::CDS_UPDATEREGISTRY;
use windows::Win32::Graphics::Gdi::DEVMODEW;
use windows::Win32::Graphics::Gdi::DISPLAY_DEVICEW;
use windows::Win32::Graphics::Gdi::DISPLAY_DEVICE_ATTACHED_TO_DESKTOP;
use windows::Win32::Graphics::Gdi::DISP_CHANGE_SUCCESSFUL;
use windows::Win32::Graphics::Gdi::DM_DISPLAYFREQUENCY;
use windows::Win32::Graphics::Gdi::DM_PELSHEIGHT;
use windows::Win32::Graphics::Gdi::DM_PELSWIDTH;
use windows::Win32::Graphics::Gdi::ENUM_CURRENT_SETTINGS;
use windows::Win32::Graphics::Gdi::ENUM_DISPLAY_SETTINGS_MODE;

use super::conf::HyprConf;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Mode {
    pub width: u32,
    pub height: u32,
    pub hz: u32,
}

impl Mode {
    fn area(&self) -> u64 {
        self.width as u64 * self.height as u64
    }
}

#[derive(Debug, Clone)]
pub struct Display {
    /// \\.\DISPLAY5
    pub device: String,
    /// DISPLAY5 (the name Aether gives the monitor)
    pub name: String,
    /// MONITOR\HGC2400\{...} - what desc: matches
    pub id: String,
    pub current: Mode,
}

fn wide(s: &str) -> Vec<u16> {
    s.encode_utf16().chain(std::iter::once(0)).collect()
}

fn text(buf: &[u16]) -> String {
    let len = buf.iter().position(|&c| c == 0).unwrap_or(buf.len());
    String::from_utf16_lossy(&buf[..len])
}

fn mode_at(device: &str, index: ENUM_DISPLAY_SETTINGS_MODE) -> Option<Mode> {
    let name = wide(device);
    let mut dm = DEVMODEW { dmSize: size_of::<DEVMODEW>() as u16, ..Default::default() };
    let ok = unsafe { EnumDisplaySettingsW(PCWSTR(name.as_ptr()), index, &mut dm) }.as_bool();
    ok.then_some(Mode { width: dm.dmPelsWidth, height: dm.dmPelsHeight, hz: dm.dmDisplayFrequency })
}

/// every mode the monitor offers (32-bit colour ones; sizes and rates without duplicates)
pub fn modes(device: &str) -> Vec<Mode> {
    let mut out: Vec<Mode> = vec![];
    let name = wide(device);
    let mut i = 0;
    loop {
        let mut dm = DEVMODEW { dmSize: size_of::<DEVMODEW>() as u16, ..Default::default() };
        if !unsafe { EnumDisplaySettingsW(PCWSTR(name.as_ptr()), ENUM_DISPLAY_SETTINGS_MODE(i), &mut dm) }.as_bool() {
            break;
        }
        i += 1;
        let mode = Mode { width: dm.dmPelsWidth, height: dm.dmPelsHeight, hz: dm.dmDisplayFrequency };
        if dm.dmBitsPerPel >= 24 && mode.hz > 1 && !out.contains(&mode) {
            out.push(mode);
        }
    }
    out.sort_by(|a, b| b.area().cmp(&a.area()).then(b.hz.cmp(&a.hz)));
    out
}

/// the monitors on the desktop now
pub fn displays() -> Vec<Display> {
    let mut out = vec![];
    for i in 0.. {
        let mut adapter = DISPLAY_DEVICEW { cb: size_of::<DISPLAY_DEVICEW>() as u32, ..Default::default() };
        if !unsafe { EnumDisplayDevicesW(PCWSTR::null(), i, &mut adapter, 0) }.as_bool() {
            break;
        }
        if adapter.StateFlags.0 & DISPLAY_DEVICE_ATTACHED_TO_DESKTOP.0 == 0 {
            continue;
        }
        let device = text(&adapter.DeviceName);
        let mut monitor = DISPLAY_DEVICEW { cb: size_of::<DISPLAY_DEVICEW>() as u32, ..Default::default() };
        let device_w = wide(&device);
        let id = if unsafe { EnumDisplayDevicesW(PCWSTR(device_w.as_ptr()), 0, &mut monitor, 0) }.as_bool() {
            text(&monitor.DeviceID)
        } else {
            String::new()
        };
        let Some(current) = mode_at(&device, ENUM_CURRENT_SETTINGS) else { continue };
        let name = device.trim_start_matches(r"\\.\").to_string();
        out.push(Display { device, name, id, current });
    }
    out
}

/// the refresh rate a monitor runs at now (60 when Windows does not say)
pub fn refresh_rate(name: &str) -> u32 {
    mode_at(&format!(r"\\.\{name}"), ENUM_CURRENT_SETTINGS).map_or(60, |m| m.hz.max(1))
}

/// "1920x1080@100.00Hz" for each mode (hyprctl monitors' availableModes)
pub fn mode_strings(name: &str) -> Vec<String> {
    modes(&format!(r"\\.\{name}"))
        .iter()
        .map(|m| format!("{}x{}@{}.00Hz", m.width, m.height, m.hz))
        .collect()
}

/// one `monitor =` line: (name, mode)
fn parse_line(line: &str) -> Option<(String, String)> {
    let mut parts = line.split(',').map(str::trim);
    let name = parts.next()?.to_string();
    let mode = parts.next().unwrap_or("").to_string();
    Some((name, mode))
}

fn matches(name: &str, display: &Display) -> bool {
    if name.is_empty() {
        return true;
    }
    if let Some(desc) = name.strip_prefix("desc:") {
        let desc = desc.trim().to_lowercase();
        return !desc.is_empty() && display.id.to_lowercase().contains(&desc);
    }
    name.eq_ignore_ascii_case(&display.name)
}

/// the mode a MODE word asks for, from what the monitor offers; None = leave it
pub fn pick(mode: &str, current: Mode, offered: &[Mode]) -> Option<Mode> {
    let mode = mode.trim().to_lowercase();
    match mode.as_str() {
        "" | "preferred" | "auto" | "disable" => None,
        // at the size it has now: a faster rate at a smaller size would make everything blurry
        "highrr" => offered
            .iter()
            .copied()
            .filter(|m| m.width == current.width && m.height == current.height)
            .max_by_key(|m| m.hz)
            .or_else(|| offered.iter().copied().max_by(|a, b| a.hz.cmp(&b.hz).then(a.area().cmp(&b.area())))),
        "highres" => offered.iter().copied().max_by(|a, b| a.area().cmp(&b.area()).then(a.hz.cmp(&b.hz))),
        _ => {
            let (size, hz) = match mode.split_once('@') {
                Some((size, hz)) => (size, hz.trim_end_matches("hz").trim().parse::<f64>().ok().map(|h| h.round() as u32)),
                None => (mode.as_str(), None),
            };
            let (w, h) = size.split_once('x')?;
            let (w, h) = (w.trim().parse::<u32>().ok()?, h.trim().parse::<u32>().ok()?);
            let same_size: Vec<Mode> = offered.iter().copied().filter(|m| m.width == w && m.height == h).collect();
            match hz {
                // the nearest rate it has (59.94 / 60, 99.9 / 100...)
                Some(hz) => same_size.into_iter().min_by_key(|m| m.hz.abs_diff(hz)),
                None => same_size
                    .iter()
                    .copied()
                    .find(|m| m.hz == current.hz)
                    .or_else(|| same_size.iter().copied().max_by_key(|m| m.hz)),
            }
        }
    }
}

fn set_mode(device: &str, mode: Mode) -> bool {
    let name = wide(device);
    let dm = DEVMODEW {
        dmSize: size_of::<DEVMODEW>() as u16,
        dmFields: DM_PELSWIDTH | DM_PELSHEIGHT | DM_DISPLAYFREQUENCY,
        dmPelsWidth: mode.width,
        dmPelsHeight: mode.height,
        dmDisplayFrequency: mode.hz,
        ..Default::default()
    };
    (unsafe { ChangeDisplaySettingsExW(PCWSTR(name.as_ptr()), Some(&dm), None, CDS_UPDATEREGISTRY, None) }) == DISP_CHANGE_SUCCESSFUL
}

/// Applies the `monitor =` lines (start and reload), then sets the animation frame rate
pub fn apply(conf: &HyprConf) {
    let lines: Vec<(String, String)> = conf.monitors.iter().filter_map(|l| parse_line(l)).collect();
    // a fullscreen game must not get a mode change under it: the lines wait for the next reload
    let game = super::game_mode::active();
    if !lines.is_empty() && !game {
        for mon in displays() {
            // the last line naming this monitor, else the last empty-name one
            let line = lines
                .iter()
                .rev()
                .find(|(n, _)| !n.is_empty() && matches(n, &mon))
                .or_else(|| lines.iter().rev().find(|(n, _)| n.is_empty()));
            let Some((_, mode)) = line else { continue };
            let offered = modes(&mon.device);
            let Some(want) = pick(mode, mon.current, &offered) else { continue };
            if want == mon.current {
                continue;
            }
            if set_mode(&mon.device, want) {
                tracing::info!(
                    "hypr monitor: {} {}x{}@{} -> {}x{}@{} (\"{mode}\")",
                    mon.name, mon.current.width, mon.current.height, mon.current.hz,
                    want.width, want.height, want.hz
                );
            } else {
                tracing::warn!("hypr monitor: {} would not take {}x{}@{}", mon.name, want.width, want.height, want.hz);
            }
        }
    }
    apply_fps(conf);
}

/// Animations step once per frame of the fastest monitor (a 60 cap made 100/144 Hz screens choppy), or at
/// aether:animation_fps when it is set above 0
pub fn apply_fps(conf: &HyprConf) {
    let fps = match conf.get_i64("aether:animation_fps") {
        Some(fps) if fps > 0 => fps as u64,
        _ => displays().iter().map(|d| d.current.hz as u64).max().unwrap_or(60),
    }
    .clamp(30, 500);
    crate::animation::ANIMATION_FPS.store(fps, Ordering::SeqCst);
    tracing::info!("hypr: animations at {fps} fps");
}

#[cfg(test)]
mod tests {
    use super::*;

    const OFFERED: [Mode; 5] = [
        Mode { width: 1920, height: 1080, hz: 100 },
        Mode { width: 1920, height: 1080, hz: 75 },
        Mode { width: 1920, height: 1080, hz: 60 },
        Mode { width: 1280, height: 720, hz: 120 },
        Mode { width: 2560, height: 1440, hz: 60 },
    ];
    const NOW: Mode = Mode { width: 1920, height: 1080, hz: 60 };

    #[test]
    fn picks_modes() {
        assert_eq!(pick("preferred", NOW, &OFFERED), None);
        assert_eq!(pick("highrr", NOW, &OFFERED), Some(Mode { width: 1920, height: 1080, hz: 100 }));
        assert_eq!(pick("highres", NOW, &OFFERED), Some(Mode { width: 2560, height: 1440, hz: 60 }));
        assert_eq!(pick("1920x1080@100", NOW, &OFFERED), Some(Mode { width: 1920, height: 1080, hz: 100 }));
        assert_eq!(pick("1920x1080@99.94", NOW, &OFFERED), Some(Mode { width: 1920, height: 1080, hz: 100 }));
        assert_eq!(pick("1920x1080", NOW, &OFFERED), Some(NOW));
        assert_eq!(pick("800x600", NOW, &OFFERED), None);
    }
}
