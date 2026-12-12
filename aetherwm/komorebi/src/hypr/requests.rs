//! hyprctl requests that read Windows itself: rollinglog, layers, devices, workspacerules, animations,
//! configerrors, descriptions, decorations. (ipc::handle_request answers the rest.)

use serde_json::Value;
use serde_json::json;
use windows::Win32::Foundation::HWND;
use windows::Win32::Foundation::LPARAM;
use windows::Win32::UI::Input::GetRawInputDeviceInfoW;
use windows::Win32::UI::Input::GetRawInputDeviceList;
use windows::Win32::UI::Input::RAWINPUTDEVICELIST;
use windows::Win32::UI::Input::RIDI_DEVICENAME;
use windows::Win32::UI::Input::RIM_TYPEKEYBOARD;
use windows::Win32::UI::Input::RIM_TYPEMOUSE;
use windows::Win32::UI::Input::KeyboardAndMouse::GetKeyboardLayout;
use windows::Win32::UI::Input::KeyboardAndMouse::GetKeyboardLayoutList;
use windows::Win32::UI::Input::KeyboardAndMouse::HKL;
use windows::Win32::UI::WindowsAndMessaging::EnumWindows;
use windows::Win32::UI::WindowsAndMessaging::GWL_EXSTYLE;
use windows::Win32::UI::WindowsAndMessaging::GetWindowLongPtrW;
use windows::Win32::UI::WindowsAndMessaging::IsWindowVisible;
use windows::Win32::UI::WindowsAndMessaging::WS_EX_TOPMOST;
use windows::core::BOOL;

use super::ipc::Model;
use crate::windows_api::WindowsApi;

/// `rollinglog [-n N]`: the last lines of today's log (komorebi_plaintext.log.<date> in %TEMP%)
pub fn rolling_log(args: &str) -> String {
    let n = args.split_whitespace().skip_while(|a| *a != "-n").nth(1).and_then(|v| v.parse().ok()).unwrap_or(60usize);
    let dir = std::env::temp_dir();
    let newest = std::fs::read_dir(&dir).ok().and_then(|it| {
        it.flatten()
            .filter(|e| e.file_name().to_string_lossy().starts_with("komorebi_plaintext.log"))
            .max_by_key(|e| e.metadata().and_then(|m| m.modified()).ok())
    });
    let Some(entry) = newest else { return "no log yet\n".into() };
    let text = std::fs::read(entry.path()).map(|b| String::from_utf8_lossy(&b).to_string()).unwrap_or_default();
    let lines: Vec<&str> = text.lines().collect();
    let mut out = lines[lines.len().saturating_sub(n)..].join("\n");
    out.push('\n');
    out
}

struct Layer {
    hwnd: isize,
    rect: crate::core::Rect,
    class: String,
    pid: u32,
}

unsafe extern "system" fn collect(hwnd: HWND, data: LPARAM) -> BOOL {
    let list = unsafe { &mut *(data.0 as *mut Vec<isize>) };
    list.push(hwnd.0 as isize);
    BOOL(1)
}

/// visible always-on-top windows nothing tiles (bars, docks, overlays, pinned tools): Hyprland's layer surfaces
fn layer_windows(model: &Model) -> Vec<Layer> {
    let mut all: Vec<isize> = Vec::new();
    unsafe {
        let _ = EnumWindows(Some(collect), LPARAM(&mut all as *mut Vec<isize> as isize));
    }
    all.into_iter()
        .filter(|&h| unsafe { IsWindowVisible(HWND(h as _)) }.as_bool())
        .filter(|&h| {
            // always-on-top, as the doc comment says: the old test's tool-window half repeated this same check, so it
            // never changed the result
            let ex = unsafe { GetWindowLongPtrW(HWND(h as _), GWL_EXSTYLE) } as u32;
            ex & WS_EX_TOPMOST.0 != 0
        })
        .filter(|&h| model.client(h as i64).is_none())
        .filter_map(|h| {
            let rect = WindowsApi::window_rect(h).ok()?;
            if rect.right <= 1 || rect.bottom <= 1 {
                return None;
            }
            // namespace: the window's title (Quickshell panels: "quickshell"), else the exe's name without
            // extensions (a renamed copy like "qsw.exe.bak" still reads "qsw")
            let window = crate::Window::from(h);
            let title = window.title().unwrap_or_default();
            let exe = window.exe().unwrap_or_default();
            let stem = exe.rsplit(['\\', '/']).next().unwrap_or(&exe).split('.').next().unwrap_or("").to_ascii_lowercase();
            let class = if !title.trim().is_empty() { title.trim().to_string() } else { stem };
            Some(Layer { hwnd: h, rect, class, pid: WindowsApi::window_thread_process_id(h).0 })
        })
        .collect()
}

fn monitor_of(model: &Model, r: &crate::core::Rect) -> usize {
    let (cx, cy) = ((r.left + r.right / 2) as i64, (r.top + r.bottom / 2) as i64);
    model.monitors.iter().position(|m| cx >= m.x && cx < m.x + m.width && cy >= m.y && cy < m.y + m.height).unwrap_or(0)
}

/// the layer surfaces now: (address, namespace) for openlayer / closelayer
pub fn layer_set(model: &Model) -> Vec<(isize, String)> {
    layer_windows(model).into_iter().map(|l| (l.hwnd, l.class)).collect()
}

/// `layers`: per monitor, level 3 (overlay / top) holds the topmost windows
pub fn layers(model: &Model, json: bool) -> String {
    let layers = layer_windows(model);
    let mut out = serde_json::Map::new();
    let mut text = String::new();
    for (i, mon) in model.monitors.iter().enumerate() {
        let mine: Vec<Value> = layers
            .iter()
            .filter(|l| monitor_of(model, &l.rect) == i)
            .map(|l| json!({ "address": format!("0x{:x}", l.hwnd), "x": l.rect.left, "y": l.rect.top, "w": l.rect.right, "h": l.rect.bottom, "namespace": l.class, "pid": l.pid }))
            .collect();
        text.push_str(&format!("Monitor {}:\n", mon.name));
        for l in &mine {
            // Hyprland prints the level (3, the top one) here, not the surface address; every entry above is filed under 3
            text.push_str(&format!("\tLayer 3: xywh: {} {} {} {}, namespace: {}, pid: {}\n", l["x"], l["y"], l["w"], l["h"], l["namespace"].as_str().unwrap_or(""), l["pid"]));
        }
        out.insert(mon.name.clone(), json!({ "levels": { "0": [], "1": [], "2": [], "3": mine } }));
    }
    if json { serde_json::to_string_pretty(&Value::Object(out)).unwrap_or_default() } else { text }
}

fn device_name(handle: windows::Win32::Foundation::HANDLE) -> String {
    unsafe {
        let mut size = 0u32;
        GetRawInputDeviceInfoW(Some(handle), RIDI_DEVICENAME, None, &mut size);
        if size == 0 {
            return String::new();
        }
        let mut buf = vec![0u16; size as usize];
        let got = GetRawInputDeviceInfoW(Some(handle), RIDI_DEVICENAME, Some(buf.as_mut_ptr().cast()), &mut size);
        if got == u32::MAX {
            return String::new();
        }
        let end = buf.iter().position(|&c| c == 0).unwrap_or(buf.len());
        // \\?\HID#VID_046D&PID_C52B&MI_00#... -> hid-vid_046d-pid_c52b (Hyprland names are lower-case, dashed)
        let raw = String::from_utf16_lossy(&buf[..end]);
        let id = raw.trim_start_matches(r"\\?\").split('#').take(2).collect::<Vec<_>>().join("-");
        id.to_ascii_lowercase().replace(['&', '_'], "-")
    }
}

fn layout_name(hkl: HKL) -> String {
    let lang = (hkl.0 as usize & 0xffff) as u32;
    let mut buf = [0u16; 85];
    let n = unsafe { windows::Win32::Globalization::LCIDToLocaleName(lang, Some(&mut buf), 0) };
    if n > 1 { String::from_utf16_lossy(&buf[..n as usize - 1]) } else { format!("{lang:04x}") }
}

/// `devices`: mice and keyboards from raw input, keyboard layouts from Windows
pub fn devices(json: bool) -> String {
    let mut count = 0u32;
    let size = size_of::<RAWINPUTDEVICELIST>() as u32;
    unsafe { GetRawInputDeviceList(None, &mut count, size) };
    let mut list = vec![RAWINPUTDEVICELIST::default(); count as usize];
    let got = unsafe { GetRawInputDeviceList(Some(list.as_mut_ptr()), &mut count, size) };
    list.truncate(if got == u32::MAX { 0 } else { got as usize });
    let layouts: Vec<String> = {
        let n = unsafe { GetKeyboardLayoutList(None) };
        let mut hkls = vec![HKL::default(); n.max(0) as usize];
        let n = unsafe { GetKeyboardLayoutList(Some(&mut hkls)) };
        hkls.truncate(n.max(0) as usize);
        hkls.into_iter().map(layout_name).collect()
    };
    let active = layout_name(unsafe { GetKeyboardLayout(0) });
    let mut mice = Vec::new();
    let mut keyboards = Vec::new();
    for d in &list {
        let name = device_name(d.hDevice);
        if name.is_empty() {
            continue;
        }
        let address = format!("0x{:x}", d.hDevice.0 as usize);
        if d.dwType == RIM_TYPEMOUSE {
            mice.push(json!({ "address": address, "name": name, "defaultSpeed": 0.0 }));
        } else if d.dwType == RIM_TYPEKEYBOARD {
            keyboards.push(json!({ "address": address, "name": name, "rules": "", "model": "", "layout": layouts.join(","), "variant": "", "options": "",
                                   "active_keymap": active, "capsLock": false, "numLock": false, "main": keyboards.is_empty() }));
        }
    }
    if json {
        let v = json!({ "mice": mice, "keyboards": keyboards, "tablets": [], "touch": [], "switches": [] });
        return serde_json::to_string_pretty(&v).unwrap_or_default();
    }
    let mut text = String::from("mice:\n");
    for m in &mice {
        text.push_str(&format!("\tMouse at {}:\n\t\t{}\n", m["address"].as_str().unwrap_or(""), m["name"].as_str().unwrap_or("")));
    }
    text.push_str("\nKeyboards:\n");
    for k in &keyboards {
        text.push_str(&format!("\tKeyboard at {}:\n\t\t{}\n\t\tactive keymap: {}\n", k["address"].as_str().unwrap_or(""), k["name"].as_str().unwrap_or(""), active));
    }
    text
}

/// `workspacerules`: the config's `workspace = ...` lines
pub fn workspace_rules(conf: &super::conf::HyprConf, json: bool) -> String {
    let rules: Vec<Value> = conf
        .workspaces
        .iter()
        .map(|line| {
            let mut parts = line.split(',').map(str::trim);
            let mut rule = serde_json::Map::new();
            rule.insert("workspaceString".into(), json!(parts.next().unwrap_or("")));
            for p in parts {
                let (k, v) = p.split_once(':').map_or((p, ""), |(k, v)| (k.trim(), v.trim()));
                let value = match v {
                    "true" | "1" | "yes" | "on" => json!(true),
                    "false" | "0" | "no" | "off" => json!(false),
                    v => v.parse::<i64>().map_or_else(|_| json!(v), |n| json!(n)),
                };
                let key = match k {
                    "gapsin" => "gapsIn",
                    "gapsout" => "gapsOut",
                    "bordersize" => "borderSize",
                    "defaultName" | "defaultname" => "defaultName",
                    "on-created-empty" => "onCreatedEmpty",
                    other => other,
                };
                rule.insert(key.to_string(), value);
            }
            Value::Object(rule)
        })
        .collect();
    if json {
        return serde_json::to_string_pretty(&rules).unwrap_or_default();
    }
    conf.workspaces.iter().map(|l| format!("Workspace rule {l}\n")).collect()
}

/// `animations`: [animations, beziers] like Hyprland
pub fn animations(conf: &super::conf::HyprConf, json: bool) -> String {
    let anims: Vec<Value> = conf
        .animations
        .iter()
        .map(|a| json!({ "name": a.name, "overridden": true, "bezier": a.curve, "enabled": a.enabled, "speed": a.speed, "style": a.style }))
        .collect();
    let beziers: Vec<Value> = conf.beziers.iter().map(|b| json!({ "name": b.name, "X0": b.points[0], "Y0": b.points[1], "X1": b.points[2], "Y1": b.points[3] })).collect();
    if json {
        return serde_json::to_string_pretty(&json!([anims, beziers])).unwrap_or_default();
    }
    let mut text = String::from("animations:\n");
    for a in &conf.animations {
        text.push_str(&format!("\n\tname: {}\n\t\toverriden: 1\n\t\tbezier: {}\n\t\tenabled: {}\n\t\tspeed: {:.2}\n\t\tstyle: {}\n", a.name, a.curve, u8::from(a.enabled), a.speed, a.style));
    }
    text.push_str("\nbeziers:\n");
    for b in &conf.beziers {
        text.push_str(&format!("\n\tname: {}\n\t\tX0: {:.2}\n\t\tY0: {:.2}\n\t\tX1: {:.2}\n\t\tY1: {:.2}\n", b.name, b.points[0], b.points[1], b.points[2], b.points[3]));
    }
    text
}

pub fn config_errors(conf: &super::conf::HyprConf, json: bool) -> String {
    if json {
        return serde_json::to_string_pretty(&conf.errors).unwrap_or_default();
    }
    if conf.errors.is_empty() { "\n".into() } else { conf.errors.join("\n") + "\n" }
}

/// `descriptions`: every option the config sets, with its value and type
pub fn descriptions(conf: &super::conf::HyprConf, json: bool) -> String {
    let list: Vec<Value> = conf
        .options
        .iter()
        .map(|(k, v)| {
            let (kind, value) = if let Ok(i) = v.trim().parse::<i64>() {
                ("INT", json!(i))
            } else if let Ok(f) = v.trim().parse::<f64>() {
                ("FLOAT", json!(f))
            } else if matches!(v.trim(), "true" | "false" | "yes" | "no" | "on" | "off") {
                ("BOOL", json!(matches!(v.trim(), "true" | "yes" | "on")))
            } else {
                ("STRING", json!(v))
            };
            json!({ "value": k, "description": "", "type": kind, "flags": 0, "data": { "value": value, "current": value, "explicit": true } })
        })
        .collect();
    if json {
        return serde_json::to_string_pretty(&list).unwrap_or_default();
    }
    conf.options.iter().map(|(k, v)| format!("{k}: {v}\n")).collect()
}

/// `decorations <window>`: the border AetherWM draws (and the shadow, when on)
pub fn decorations(conf: &super::conf::HyprConf, found: bool, json: bool) -> String {
    if !found {
        return "none found".into();
    }
    let mut list = vec![json!({ "decorationName": "Border", "priority": 10000 })];
    if conf.get_bool("decoration:shadow:enabled").unwrap_or(false) {
        list.push(json!({ "decorationName": "Shadow", "priority": 0 }));
    }
    if json {
        return serde_json::to_string_pretty(&list).unwrap_or_default();
    }
    list.iter().map(|d| format!("Decoration {}, priority {}\n", d["decorationName"].as_str().unwrap_or(""), d["priority"])).collect()
}
