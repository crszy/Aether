//! `hyprctl hyprsunset ...`: hyprsunset's IPC (night light), which Linux rices drive through hyprctl - SekaiPop's
//! night light runs `hyprctl hyprsunset temperature 4500` and reads `hyprctl hyprsunset temperature` back. Here the
//! WM is hyprsunset: it tints every monitor through its gamma ramp, with the same colour-temperature curve as Aether's
//! engine (engine/src/windows/system/gamma.cpp), and puts each monitor's own ramp back for `identity`.
//!   temperature [K | +K | -K]   set or (no value) print the temperature; 6000 K or more is no tint
//!   gamma [% | +% | -%]         brightness, 0 - 100 (hyprsunset's default --max-gamma), printed with no value
//!   identity                    no tint, gamma 100

use std::collections::BTreeMap;
use std::sync::Mutex;

use windows::Win32::Graphics::Gdi::CreateDCW;
use windows::Win32::Graphics::Gdi::DISPLAY_DEVICE_ATTACHED_TO_DESKTOP;
use windows::Win32::Graphics::Gdi::DISPLAY_DEVICEW;
use windows::Win32::Graphics::Gdi::DeleteDC;
use windows::Win32::Graphics::Gdi::EnumDisplayDevicesW;
use windows::Win32::Graphics::Gdi::HDC;
use windows::core::PCWSTR;

/// hyprsunset's identity temperature: no tint at or above it
const IDENTITY_KELVIN: i64 = 6000;

type Ramp = [[u16; 256]; 3];

#[link(name = "gdi32")]
unsafe extern "system" {
    fn GetDeviceGammaRamp(hdc: HDC, ramp: *mut Ramp) -> i32;
    fn SetDeviceGammaRamp(hdc: HDC, ramp: *const Ramp) -> i32;
}

struct State {
    kelvin: i64,
    gamma: f64,
    /// each monitor's ramp before the first tint (\\.\DISPLAY1 -> ramp), put back for identity
    originals: BTreeMap<String, Ramp>,
}

static STATE: Mutex<State> = Mutex::new(State { kelvin: IDENTITY_KELVIN, gamma: 100.0, originals: BTreeMap::new() });

/// the same curve as gamma.cpp's factorsForTemperature (Tanner Helland's approximation)
fn factors(kelvin: i64) -> [f64; 3] {
    let t = kelvin.clamp(1000, 40000) as f64 / 100.0;
    let red = if t > 66.0 { 329.698727446 * (t - 60.0).powf(-0.1332047592) } else { 255.0 };
    let green = if t <= 66.0 { 99.4708025861 * t.ln() - 161.1195681661 } else { 288.1221695283 * (t - 60.0).powf(-0.0755148492) };
    let blue = if t >= 66.0 {
        255.0
    } else if t <= 19.0 {
        0.0
    } else {
        138.5177312231 * (t - 10.0).ln() - 305.0447927307
    };
    [red, green, blue].map(|c| c.clamp(0.0, 255.0) / 255.0)
}

/// the monitors on the desktop (\\.\DISPLAY1, ...)
fn displays() -> Vec<String> {
    let mut out = Vec::new();
    for i in 0u32.. {
        let mut device = DISPLAY_DEVICEW { cb: std::mem::size_of::<DISPLAY_DEVICEW>() as u32, ..Default::default() };
        if !unsafe { EnumDisplayDevicesW(PCWSTR::null(), i, &mut device, 0) }.as_bool() {
            break;
        }
        if device.StateFlags.contains(DISPLAY_DEVICE_ATTACHED_TO_DESKTOP) {
            let len = device.DeviceName.iter().position(|&c| c == 0).unwrap_or(device.DeviceName.len());
            out.push(String::from_utf16_lossy(&device.DeviceName[..len]));
        }
    }
    out
}

fn apply(state: &mut State) -> bool {
    let neutral = state.kelvin >= IDENTITY_KELVIN && state.gamma >= 100.0;
    let f = if state.kelvin >= IDENTITY_KELVIN { [1.0; 3] } else { factors(state.kelvin) };
    let brightness = (state.gamma / 100.0).clamp(0.0, 1.0);
    let mut all = true;
    for name in displays() {
        let wide: Vec<u16> = name.encode_utf16().chain(Some(0)).collect();
        let hdc = unsafe { CreateDCW(windows::core::w!("DISPLAY"), PCWSTR(wide.as_ptr()), PCWSTR::null(), None) };
        if hdc.is_invalid() {
            all = false;
            continue;
        }
        let ok = if neutral {
            // back to the monitor's own ramp (its calibration), when this ever changed it
            state.originals.remove(&name).is_none_or(|ramp| unsafe { SetDeviceGammaRamp(hdc, &ramp) } != 0)
        } else {
            if !state.originals.contains_key(&name) {
                let mut original: Ramp = [[0; 256]; 3];
                if unsafe { GetDeviceGammaRamp(hdc, &mut original) } != 0 {
                    state.originals.insert(name.clone(), original);
                }
            }
            let mut ramp: Ramp = [[0; 256]; 3];
            for (channel, values) in ramp.iter_mut().enumerate() {
                for (i, v) in values.iter_mut().enumerate() {
                    *v = (i as f64 * 257.0 * f[channel] * brightness).clamp(0.0, 65535.0) as u16;
                }
            }
            // Windows refuses ramps that are too far from linear (very dark gamma): say so rather than pretend
            unsafe { SetDeviceGammaRamp(hdc, &ramp) != 0 }
        };
        unsafe {
            let _ = DeleteDC(hdc);
        }
        all &= ok;
    }
    all
}

/// `+500` / `-500` relative to `current`, `4500` exact; None when it is not a number
fn value(arg: &str, current: f64) -> Option<f64> {
    let arg = arg.trim().trim_end_matches('%');
    let n: f64 = arg.parse().ok()?;
    Some(if arg.starts_with('+') || arg.starts_with('-') { current + n } else { n })
}

pub fn request(args: &str) -> String {
    let mut parts = args.split_whitespace();
    let command = parts.next().unwrap_or("");
    let arg = parts.next();
    let mut state = STATE.lock().unwrap_or_else(|e| e.into_inner());
    match (command, arg) {
        ("temperature", None) => state.kelvin.to_string(),
        ("gamma", None) => format!("{}", state.gamma.round() as i64),
        ("identity", _) => {
            state.kelvin = IDENTITY_KELVIN;
            state.gamma = 100.0;
            if apply(&mut state) { "ok".into() } else { "couldn't reset the gamma ramp".into() }
        }
        ("temperature", Some(arg)) => match value(arg, state.kelvin as f64) {
            Some(k) => {
                state.kelvin = (k.round() as i64).clamp(1000, 20000);
                if apply(&mut state) { "ok".into() } else { "Windows refused the gamma ramp".into() }
            }
            None => format!("invalid temperature: {arg}"),
        },
        ("gamma", Some(arg)) => match value(arg, state.gamma) {
            Some(g) => {
                state.gamma = g.clamp(0.0, 100.0);
                if apply(&mut state) { "ok".into() } else { "Windows refused the gamma ramp (too dark)".into() }
            }
            None => format!("invalid gamma: {arg}"),
        },
        _ => "usage: hyprsunset temperature [K|+K|-K] | gamma [%|+%|-%] | identity".into(),
    }
}

/// puts every monitor's own ramp back (the WM stopping)
pub fn restore() {
    let mut state = STATE.lock().unwrap_or_else(|e| e.into_inner());
    if state.originals.is_empty() {
        return;
    }
    state.kelvin = IDENTITY_KELVIN;
    state.gamma = 100.0;
    apply(&mut state);
}

#[cfg(test)]
mod tests {
    #[test]
    fn curve() {
        let f = super::factors(6600);
        assert!(f.iter().all(|c| *c > 0.97), "{f:?}");
        let warm = super::factors(3000);
        assert!(warm[0] > 0.99 && warm[2] < warm[1] && warm[1] < warm[0], "{warm:?}");
        assert_eq!(super::value("+500", 4000.0), Some(4500.0));
        assert_eq!(super::value("80%", 100.0), Some(80.0));
        assert_eq!(super::value("x", 1.0), None);
    }
}
