//! Workspace switch animations
//!
//! Real windows are never moved during a workspace switch animation. Instead, a
//! topmost overlay window is placed over the work area of the monitor, and live DWM
//! thumbnails of the desktop wallpaper, the outgoing windows and the incoming windows
//! are composited onto it by DWM on the GPU. Thumbnails keep rendering even for cloaked
//! windows, so the real workspace switch happens instantly underneath the overlay, and
//! the overlay is removed once the thumbnails have reached the real window positions.
//!
//! Window moves and resizes within a workspace use the same overlay: the real windows are
//! placed at their new positions once, underneath it, and their thumbnails are stretched
//! from the old rects to the new ones, so that applications don't have to redraw at every
//! intermediate size.

use crate::animation::ANIMATION_FPS;
use crate::animation::ANIMATION_DURATION_GLOBAL;
use crate::animation::ANIMATION_DURATION_PER_ANIMATION;
use crate::animation::ANIMATION_ENABLED_GLOBAL;
use crate::animation::ANIMATION_ENABLED_PER_ANIMATION;
use crate::animation::ANIMATION_STYLE_GLOBAL;
use crate::animation::ANIMATION_STYLE_PER_ANIMATION;
use crate::animation::prefix::AnimationPrefix;
use crate::animation::style::apply_ease_func;
use crate::core::Rect;
use crate::windows_api::WindowsApi;
use crate::workspace::Workspace;

use crossbeam_channel::Receiver;
use crossbeam_channel::Sender;
use crossbeam_utils::atomic::AtomicCell;
use lazy_static::lazy_static;
use parking_lot::Mutex;
use serde::Deserialize;
use serde::Serialize;
use std::collections::HashMap;
use std::collections::HashSet;
use std::collections::VecDeque;
use std::sync::OnceLock;
use std::sync::atomic::AtomicBool;
use std::sync::atomic::Ordering;
use std::time::Duration;
use std::time::Instant;
use windows::Win32::Foundation::COLORREF;
use windows::Win32::Foundation::HWND;
use windows::Win32::Foundation::POINT;
use windows::Win32::Foundation::SIZE;
use windows::Win32::Graphics::Gdi::AC_SRC_ALPHA;
use windows::Win32::Graphics::Gdi::AC_SRC_OVER;
use windows::Win32::Graphics::Gdi::BI_RGB;
use windows::Win32::Graphics::Gdi::BITMAPINFO;
use windows::Win32::Graphics::Gdi::BITMAPINFOHEADER;
use windows::Win32::Graphics::Gdi::BLENDFUNCTION;
use windows::Win32::Graphics::Gdi::BitBlt;
use windows::Win32::Graphics::Gdi::GdiFlush;
use windows::Win32::Graphics::Gdi::CreateCompatibleDC;
use windows::Win32::Graphics::Gdi::CreateDIBSection;
use windows::Win32::Graphics::Gdi::DIB_RGB_COLORS;
use windows::Win32::Graphics::Gdi::DeleteDC;
use windows::Win32::Graphics::Gdi::DeleteObject;
use windows::Win32::Graphics::Gdi::GetDC;
use windows::Win32::Graphics::Gdi::HALFTONE;
use windows::Win32::Graphics::Gdi::HDC;
use windows::Win32::Graphics::Gdi::HMONITOR;
use windows::Win32::Graphics::Gdi::ReleaseDC;
use windows::Win32::Graphics::Gdi::SRCCOPY;
use windows::Win32::Graphics::Gdi::SelectObject;
use windows::Win32::Graphics::Gdi::SetBrushOrgEx;
use windows::Win32::Graphics::Gdi::SetStretchBltMode;
use windows::Win32::Graphics::Gdi::StretchBlt;
use windows::Win32::Foundation::LPARAM;
use windows::Win32::Foundation::LRESULT;
use windows::Win32::Foundation::RECT;
use windows::Win32::Foundation::WPARAM;
use windows::Win32::Graphics::Dwm::DWM_THUMBNAIL_PROPERTIES;
use windows::Win32::Graphics::Dwm::DWM_TNP_OPACITY;
use windows::Win32::Graphics::Dwm::DWM_TNP_RECTDESTINATION;
use windows::Win32::Graphics::Dwm::DWM_TNP_RECTSOURCE;
use windows::Win32::Graphics::Dwm::DWM_TNP_SOURCECLIENTAREAONLY;
use windows::Win32::Graphics::Dwm::DWM_TNP_VISIBLE;
use windows::Win32::Graphics::Dwm::DWMWA_EXTENDED_FRAME_BOUNDS;
use windows::Win32::Graphics::Dwm::DwmFlush;
use windows::Win32::Graphics::Dwm::DwmGetWindowAttribute;
use windows::Win32::Graphics::Dwm::DwmQueryThumbnailSourceSize;
use windows::Win32::Graphics::Dwm::DwmRegisterThumbnail;
use windows::Win32::Graphics::Dwm::DwmUnregisterThumbnail;
use windows::Win32::Graphics::Dwm::DwmUpdateThumbnailProperties;
use windows::Win32::UI::WindowsAndMessaging::CreateWindowExW;
use windows::Win32::UI::WindowsAndMessaging::DefWindowProcW;
use windows::Win32::UI::WindowsAndMessaging::DestroyWindow;
use windows::Win32::UI::WindowsAndMessaging::DispatchMessageW;
use windows::Win32::UI::WindowsAndMessaging::FindWindowW;
use windows::Win32::UI::WindowsAndMessaging::GW_HWNDNEXT;
use windows::Win32::UI::WindowsAndMessaging::GWL_EXSTYLE;
use windows::Win32::UI::WindowsAndMessaging::GWL_STYLE;
use windows::Win32::UI::WindowsAndMessaging::WS_CAPTION;
use windows::Win32::UI::WindowsAndMessaging::WS_THICKFRAME;
use windows::Win32::UI::WindowsAndMessaging::GetClassNameW;
use windows::Win32::UI::WindowsAndMessaging::GetWindowLongPtrW;
use windows::Win32::UI::WindowsAndMessaging::GetTopWindow;
use windows::Win32::UI::WindowsAndMessaging::GetWindow;
use windows::Win32::UI::WindowsAndMessaging::GetWindowRect;
use windows::Win32::UI::WindowsAndMessaging::HWND_TOPMOST;
use windows::Win32::UI::WindowsAndMessaging::IsIconic;
use windows::Win32::UI::WindowsAndMessaging::SC_MINIMIZE;
use windows::Win32::UI::WindowsAndMessaging::SWP_NOMOVE;
use windows::Win32::UI::WindowsAndMessaging::SWP_NOSIZE;
use windows::Win32::UI::WindowsAndMessaging::WINDOWPOS;
use windows::Win32::UI::WindowsAndMessaging::WM_SYSCOMMAND;
use windows::Win32::UI::WindowsAndMessaging::WM_WINDOWPOSCHANGING;
use windows::Win32::UI::WindowsAndMessaging::MSG;
use windows::Win32::UI::WindowsAndMessaging::PM_REMOVE;
use windows::Win32::UI::WindowsAndMessaging::PeekMessageW;
use windows::Win32::UI::WindowsAndMessaging::SW_HIDE;
use windows::Win32::UI::WindowsAndMessaging::SW_SHOWNOACTIVATE;
use windows::Win32::UI::WindowsAndMessaging::ULW_ALPHA;
use windows::Win32::UI::WindowsAndMessaging::UpdateLayeredWindow;
use windows::Win32::UI::WindowsAndMessaging::WS_EX_LAYERED;
use windows::Win32::UI::WindowsAndMessaging::SWP_NOACTIVATE;
use windows::Win32::UI::WindowsAndMessaging::SWP_SHOWWINDOW;
use windows::Win32::UI::WindowsAndMessaging::SetWindowPos;
use windows::Win32::UI::WindowsAndMessaging::ShowWindow;
use windows::Win32::UI::WindowsAndMessaging::SetLayeredWindowAttributes;
use windows::Win32::UI::WindowsAndMessaging::LWA_ALPHA;
use windows::Win32::UI::WindowsAndMessaging::TranslateMessage;
use windows::Win32::UI::WindowsAndMessaging::WNDCLASSW;
use windows::Win32::UI::WindowsAndMessaging::WS_EX_NOACTIVATE;
use windows::Win32::UI::WindowsAndMessaging::WS_EX_TOOLWINDOW;
use windows::Win32::UI::WindowsAndMessaging::WS_EX_TOPMOST;
use windows::Win32::UI::WindowsAndMessaging::WS_POPUP;
use windows::core::PCWSTR;
use windows::core::w;

/// How long the main thread waits for the overlay to be on screen before switching
const OVERLAY_READY_TIMEOUT: Duration = Duration::from_millis(60);
/// The wallpaper snapshot is shrunk by this factor before being blurred; DWM upscales
/// thumbnails with a coarse filter, so larger factors make the blur visibly blocky
const BLUR_DOWNSCALE: i32 = 2;
/// The system acrylic (as used by Zed's "blurred" background, ACCENT_ENABLE_ACRYLICBLURBEHIND
/// with a transparent tint) measured against the plain wallpaper on 2026-10-20: a gaussian
/// blur of ~30px, then per channel `0.83 * blurred + 7`, ie. ~17% of a dark grey mixed in.
/// Applications with other backdrops get a `backdrop_profiles` entry.
const ACRYLIC_GAIN: [f64; 3] = [0.829, 0.828, 0.839];
const ACRYLIC_OFFSET: [f64; 3] = [6.8, 7.3, 6.2];

/// Distance the drop shadow extends beyond the window frame on every side
const SHADOW_MARGIN: i32 = 96;
/// The shadow bitmap is that of a square frame of this size; any frame size is drawn from it
/// in nine slices: fixed corners and edges stretched along the frame. The frame has to be large
/// enough for the middle of its edges to be out of reach of the corners.
const SHADOW_FRAME: i32 = 192;
/// Shadows fade out over this first part of an animation (by progress)...
const SHADOW_FADE_OUT_UNTIL: f64 = 0.15;
/// ...and back in from this point on, reaching the real shadows as the overlay goes away
const SHADOW_FADE_IN_FROM: f64 = 0.6;

/// Parameters of a blurred rectangle making up part of a drop shadow
struct ShadowLayer {
    sigma: f64,
    offset_y: f64,
    opacity: f64,
    /// Opacity factor for unfocused windows
    unfocused: f64,
}

/// Approximates the Windows 11 drop shadow, fitted on 2026-10-22 to the darkening of the
/// wallpaper around a focused and an unfocused window (1.3% rms error): an ambient shadow on
/// every side and a key shadow shifted downwards, which unfocused windows have lighter
const SHADOW_LAYERS: [ShadowLayer; 2] = [
    ShadowLayer {
        sigma: 14.9,
        offset_y: 0.0,
        opacity: 0.475,
        unfocused: 0.51,
    },
    ShadowLayer {
        sigma: 13.9,
        offset_y: 37.6,
        opacity: 0.369,
        unfocused: 0.64,
    },
];

/// How often the blurred wallpaper snapshot is retaken. Taking it makes live wallpaper
/// engines render, so it is kept rare; the blur hides how old the snapshot is.
const BLUR_MAX_AGE: Duration = Duration::from_secs(600);
/// Window animations place the real windows once this much of the animation has passed. With
/// the usual ease-out curves the thumbnails are nearly at their targets by then, so swapping
/// the stretched old content for the redrawn window is barely visible, and apps get the rest
/// of the animation to redraw behind the overlay.
/// Aether: 0 - windows are placed as the animation starts; their thumbnails are cropped / zoomed evenly into the
/// moving rect (`crop_source`) instead of stretched, so resizes and Alt+T no longer squash the app's picture.
const WINDOWS_PLACED_AT: f64 = 0.0;
/// The least time placed windows get to redraw before the overlay is removed
const WINDOWS_REDRAW_TIME: Duration = Duration::from_millis(50);
/// Aether: window jobs this close to the previous one on a monitor are the same key press (one command re-tiles a
/// workspace several times, eg. a move across monitors), not a second press: they retarget without hurrying
const SAME_GESTURE: Duration = Duration::from_millis(120);
/// Source windows for thumbnails of our own content live far outside of any monitor
const OFFSCREEN: i32 = -20000;

#[link(name = "user32")]
unsafe extern "system" {
    fn PrintWindow(hwnd: HWND, hdc: HDC, flags: u32) -> windows::core::BOOL;
}

const PW_RENDERFULLCONTENT: u32 = 2;

#[derive(Copy, Clone, Debug, Default, Serialize, Deserialize, PartialEq, Eq)]
#[cfg_attr(feature = "schemars", derive(schemars::JsonSchema))]
/// The kind of animation played when switching workspaces
pub enum WorkspaceAnimationKind {
    /// Workspaces slide horizontally, like on a horizontal strip
    #[default]
    Slide,
    /// Workspaces slide vertically, like on a vertical strip
    SlideVertical,
    /// Workspaces cross-fade in place
    Fade,
    /// Workspaces slide a short distance horizontally while cross-fading
    SlideFade,
    /// Workspaces slide a short distance vertically while cross-fading
    SlideFadeVertical,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize, PartialEq)]
#[cfg_attr(feature = "schemars", derive(schemars::JsonSchema))]
/// Workspace switch animation configuration
pub struct WorkspaceAnimationConfig {
    /// Enable or disable workspace switch animations (default: follows `animation.enabled`)
    #[serde(skip_serializing_if = "Option::is_none")]
    pub enabled: Option<bool>,
    /// The kind of animation (default: Slide)
    #[serde(skip_serializing_if = "Option::is_none")]
    pub kind: Option<WorkspaceAnimationKind>,
    /// Animation duration in ms (default: follows `animation.duration`)
    #[serde(skip_serializing_if = "Option::is_none")]
    pub duration: Option<u64>,
    /// A CSS-style cubic bezier curve `[x1, y1, x2, y2]` which overrides the animation style,
    /// eg. `[0.05, 0.9, 0.1, 1.05]` for a slight overshoot
    #[serde(skip_serializing_if = "Option::is_none")]
    pub bezier: Option<[f64; 4]>,
    /// Distance travelled by the SlideFade kinds, as a fraction of the work area (default: 0.2)
    #[serde(skip_serializing_if = "Option::is_none")]
    pub slide_fade_distance: Option<f64>,
    /// Show the blurred wallpaper behind windows during the animation, so that windows with
    /// acrylic or mica backdrops don't turn see-through while they move (default: true)
    #[serde(skip_serializing_if = "Option::is_none")]
    pub backdrop_blur: Option<bool>,
    /// Blur strength (gaussian sigma) in pixels of the backdrop (default: 30, like system acrylic)
    #[serde(skip_serializing_if = "Option::is_none")]
    pub backdrop_blur_radius: Option<u32>,
    /// Acrylic backdrops of specific applications, which differ from the default one (Zed's);
    /// measured with the thumbnail of the window over black and white against the real window
    #[serde(skip_serializing_if = "Option::is_none")]
    pub backdrop_profiles: Option<Vec<BackdropProfile>>,
    /// Fade the Windows 11 drop shadows of windows out as an animation starts and back in as it
    /// ends, instead of them vanishing and popping back in with the overlay (Aether default: false)
    #[serde(skip_serializing_if = "Option::is_none")]
    pub shadow: Option<bool>,
    /// Focus border drawn around the focused window during the animation (default: none)
    #[serde(skip_serializing_if = "Option::is_none")]
    pub border: Option<WorkspaceAnimationBorder>,
}

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq)]
#[cfg_attr(feature = "schemars", derive(schemars::JsonSchema))]
/// The acrylic backdrop of an application: per channel `gain * blurred wallpaper + offset`
pub struct BackdropProfile {
    /// Executable name, eg. WindowsTerminal.exe (case insensitive)
    pub exe: String,
    pub gain: [f64; 3],
    pub offset: [f64; 3],
}

#[derive(Clone, Debug, Default, Serialize, Deserialize, PartialEq)]
#[cfg_attr(feature = "schemars", derive(schemars::JsonSchema))]
/// Window move and resize animation configuration. When enabled, windows are moved and resized
/// with stretched thumbnails on an overlay instead of the per-frame movement animation.
pub struct WindowAnimationConfig {
    /// Enable or disable overlay window animations (default: true when this section is present)
    #[serde(skip_serializing_if = "Option::is_none")]
    pub enabled: Option<bool>,
    /// Animation duration in ms (default: follows the movement animation duration)
    #[serde(skip_serializing_if = "Option::is_none")]
    pub duration: Option<u64>,
    /// A CSS-style cubic bezier curve `[x1, y1, x2, y2]` which overrides the animation style
    #[serde(skip_serializing_if = "Option::is_none")]
    pub bezier: Option<[f64; 4]>,
    /// Aether: how a new window arrives (Hyprland's windowsIn): "popin 85%" (grows in from behind, the
    /// default), "slide" / "slide left|right|top|bottom", "gnomed" (unfolds from a line), "fade" or "none"
    #[serde(skip_serializing_if = "Option::is_none")]
    pub open_style: Option<String>,
    /// Opening animation duration in ms (default: 1.2 times the move duration)
    #[serde(skip_serializing_if = "Option::is_none")]
    pub open_duration: Option<u64>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub open_bezier: Option<[f64; 4]>,
    /// Aether: how a window closed through komorebi leaves (Hyprland's windowsOut): same styles; the default
    /// "popin 85%" zooms it out and fades it
    #[serde(skip_serializing_if = "Option::is_none")]
    pub close_style: Option<String>,
    /// Closing animation duration in ms (default: the move duration)
    #[serde(skip_serializing_if = "Option::is_none")]
    pub close_duration: Option<u64>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub close_bezier: Option<[f64; 4]>,
}

/// Aether: a Hyprland window animation style for opening / closing windows
#[derive(Clone, Copy, Debug, PartialEq)]
enum PopStyle {
    None,
    Fade,
    /// grow from / shrink to this fraction of the size, around the centre (with a fade)
    Popin(f64),
    /// slide in from / out to the nearest (or the given) work area edge
    Slide(Option<Edge>),
    /// unfold from / fold to a horizontal line through the centre
    Gnomed,
    /// Aether: macOS-like genie - rises out of / is sucked into the bottom centre of the work area (where a dock
    /// sits) as a narrow column, widening only once it is up (closing: narrows first, then drops in)
    Genie,
}

#[derive(Clone, Copy, Debug, PartialEq)]
enum Edge {
    Left,
    Right,
    Top,
    Bottom,
}

impl PopStyle {
    fn parse(style: Option<&str>) -> Self {
        let style = style.unwrap_or("popin 80%").trim().to_ascii_lowercase();
        let mut words = style.split_whitespace();
        match words.next().unwrap_or("") {
            "none" | "off" => Self::None,
            "fade" => Self::Fade,
            "slide" | "slidevert" => Self::Slide(match words.next() {
                Some("left") => Some(Edge::Left),
                Some("right") => Some(Edge::Right),
                Some("top") => Some(Edge::Top),
                Some("bottom") => Some(Edge::Bottom),
                _ => None,
            }),
            "gnomed" => Self::Gnomed,
            "genie" | "magiclamp" | "macos" => Self::Genie,
            // "popin", "popin 80%" and anything unknown (eg. a workspace-only style on the windows leaf)
            _ => {
                let pct = words
                    .next()
                    .and_then(|w| w.trim_end_matches('%').parse::<f64>().ok())
                    .unwrap_or(80.0);
                Self::Popin((pct / 100.0).clamp(0.05, 1.0))
            }
        }
    }

    /// Where the window is drawn at `t` = 0 (fully away) .. 1 (in place), and how opaque. `rect` is the window's
    /// place, `area` the work area (screen coordinates).
    fn at(self, rect: RECT, area: RECT, t: f64) -> (RECT, f64) {
        let lerp = |a: i32, b: i32| (f64::from(a) + f64::from(b - a) * t).round() as i32;
        let (w, h) = (rect.right - rect.left, rect.bottom - rect.top);
        match self {
            Self::None => (rect, 1.0),
            Self::Fade => (rect, t),
            Self::Popin(scale) => {
                let s = scale + (1.0 - scale) * t;
                let (cx, cy) = (f64::from(rect.left + rect.right) / 2.0, f64::from(rect.top + rect.bottom) / 2.0);
                let (hw, hh) = (f64::from(w) * s / 2.0, f64::from(h) * s / 2.0);
                (
                    RECT {
                        left: (cx - hw).round() as i32,
                        top: (cy - hh).round() as i32,
                        right: (cx + hw).round() as i32,
                        bottom: (cy + hh).round() as i32,
                    },
                    (t * 1.6).min(1.0),
                )
            }
            Self::Gnomed => {
                let cy = (rect.top + rect.bottom) / 2;
                let away = RECT { left: rect.left + w / 4, top: cy, right: rect.right - w / 4, bottom: cy + 1 };
                (
                    RECT {
                        left: lerp(away.left, rect.left),
                        top: lerp(away.top, rect.top),
                        right: lerp(away.right, rect.right),
                        bottom: lerp(away.bottom, rect.bottom),
                    },
                    (t * 2.0).min(1.0),
                )
            }
            Self::Genie => {
                // the "dock": a small slot at the bottom centre of the work area
                let cx = (area.left + area.right) / 2;
                let (dw, dh) = ((w / 10).max(40), (h / 14).max(24));
                let away = RECT { left: cx - dw / 2, top: area.bottom - dh, right: cx + dw / 2, bottom: area.bottom };
                // up first, as a column; the width follows over the last 70% (so closing narrows before it drops)
                let tv = (t / 0.85).min(1.0);
                let th = ((t - 0.3) / 0.7).clamp(0.0, 1.0);
                let th = th * th * (3.0 - 2.0 * th);
                let mix = |a: i32, b: i32, k: f64| (f64::from(a) + f64::from(b - a) * k).round() as i32;
                (
                    RECT {
                        left: mix(away.left, rect.left, th),
                        top: mix(away.top, rect.top, tv),
                        right: mix(away.right, rect.right, th),
                        bottom: mix(away.bottom, rect.bottom, tv),
                    },
                    (t * 3.0).min(1.0),
                )
            }
            Self::Slide(edge) => {
                let edge = edge.unwrap_or_else(|| {
                    // the nearest edge of the work area
                    let d = [
                        (rect.left - area.left, Edge::Left),
                        (area.right - rect.right, Edge::Right),
                        (rect.top - area.top, Edge::Top),
                        (area.bottom - rect.bottom, Edge::Bottom),
                    ];
                    d.iter().min_by_key(|(d, _)| *d).map_or(Edge::Bottom, |(_, e)| *e)
                });
                let (dx, dy) = match edge {
                    Edge::Left => (area.left - rect.right, 0),
                    Edge::Right => (area.right - rect.left, 0),
                    Edge::Top => (0, area.top - rect.bottom),
                    Edge::Bottom => (0, area.bottom - rect.top),
                };
                let (ox, oy) = (lerp(dx, 0), lerp(dy, 0));
                (RECT { left: rect.left + ox, top: rect.top + oy, right: rect.right + ox, bottom: rect.bottom + oy }, 1.0)
            }
        }
    }
}

/// A window snapshot shrinking away after the window was closed through komorebi
struct GhostThumb {
    id: isize,
    surface: isize,
    rect: RECT,
    started: Instant,
    /// under the windows of a re-tile: shrinks on that animation's own clock and curve, no fade (the neighbours
    /// growing over it cover it); on top (nothing re-tiles - the last window): zooms out and fades on its own
    under: bool,
    /// Aether: where its neighbours squeeze it to (the edges they take its space from), in step with them
    end: Option<RECT>,
}

/// gaps and invisible borders between neighbours
const DOOR_SLACK: i32 = 48;

fn rect_of(layout: &Rect) -> RECT {
    RECT { left: layout.left, top: layout.top, right: layout.left + layout.right, bottom: layout.top + layout.bottom }
}

fn overlaps(a: &RECT, b: &RECT) -> bool {
    a.left.max(b.left) < a.right.min(b.right) - 4 && a.top.max(b.top) < a.bottom.min(b.bottom) - 4
}

/// a collapsed rect turned inside out by neighbours pushing from both sides closes on its middle line
fn mend(mut r: RECT) -> RECT {
    if r.left > r.right {
        let mid = (r.left + r.right) / 2;
        (r.left, r.right) = (mid, mid);
    }
    if r.top > r.bottom {
        let mid = (r.top + r.bottom) / 2;
        (r.top, r.bottom) = (mid, mid);
    }
    r
}

/// Aether: where a new window starts so its edges move with the neighbours making room for it. Each neighbour that
/// sits in its space now and moves out to one side pushes the matching edge: a window opening next to one neighbour
/// grows out of the edge that neighbour pulls back from, one opening between two opens like double doors. None when
/// nothing makes room (an empty workspace: the open style is used).
fn doors_open(target: RECT, others: &[(RECT, RECT)]) -> Option<RECT> {
    let mut s = target;
    let mut pushed = false;
    for (old, new) in others {
        if !overlaps(old, &target) {
            continue;
        }
        if new.right <= target.left + DOOR_SLACK {
            s.left = s.left.max(old.right.min(target.right));
        } else if new.left >= target.right - DOOR_SLACK {
            s.right = s.right.min(old.left.max(target.left));
        } else if new.bottom <= target.top + DOOR_SLACK {
            s.top = s.top.max(old.bottom.min(target.bottom));
        } else if new.top >= target.bottom - DOOR_SLACK {
            s.bottom = s.bottom.min(old.top.max(target.top));
        } else {
            continue;
        }
        pushed = true;
    }
    pushed.then(|| mend(s))
}

/// Aether: the mirror of doors_open for a closed window: squeezed shut by the neighbours moving into its space,
/// each from its own side, edge to edge with them
fn doors_close(closed: RECT, others: &[(RECT, RECT)]) -> Option<RECT> {
    let mut e = closed;
    let mut pushed = false;
    for (old, new) in others {
        if !overlaps(new, &closed) {
            continue;
        }
        if old.right <= closed.left + DOOR_SLACK {
            e.left = e.left.max(new.right.min(closed.right));
        } else if old.left >= closed.right - DOOR_SLACK {
            e.right = e.right.min(new.left.max(closed.left));
        } else if old.bottom <= closed.top + DOOR_SLACK {
            e.top = e.top.max(new.bottom.min(closed.bottom));
        } else if old.top >= closed.bottom - DOOR_SLACK {
            e.bottom = e.bottom.min(new.top.max(closed.top));
        } else {
            continue;
        }
        pushed = true;
    }
    pushed.then(|| mend(e))
}

/// Aether: a closed window's last picture, uploaded to an off-screen surface by the animator
struct GhostCommand {
    hmonitor: isize,
    work_area: Rect,
    rect: RECT,
    width: i32,
    height: i32,
    pixels: Vec<u32>,
    /// answered once the snapshot is on screen, so the real window only closes underneath it
    ack: Sender<()>,
    /// Aether: the app's own close animation (windowrule = animation <style>) and speed (animspeed)
    style: Option<PopStyle>,
    speed: f64,
}

/// Aether: per-app animation rules - opening windows by hwnd, closing snapshots by their surface
static OPEN_RULES: std::sync::LazyLock<Mutex<HashMap<isize, (Option<PopStyle>, f64)>>> =
    std::sync::LazyLock::new(|| Mutex::new(HashMap::new()));
static GHOST_RULES: std::sync::LazyLock<Mutex<HashMap<isize, (Option<PopStyle>, f64)>>> =
    std::sync::LazyLock::new(|| Mutex::new(HashMap::new()));

fn open_rule(hwnd: isize) -> (Option<PopStyle>, f64) {
    OPEN_RULES.lock().get(&hwnd).copied().unwrap_or((None, 1.0))
}

fn ghost_rule(surface: isize) -> (Option<PopStyle>, f64) {
    GHOST_RULES.lock().get(&surface).copied().unwrap_or((None, 1.0))
}

fn rule_of(hwnd: isize) -> Option<(Option<PopStyle>, f64)> {
    let rule = crate::hypr::rules::animation_rule(hwnd);
    if rule.noanim {
        return None;
    }
    Some((rule.style.as_deref().map(|s| PopStyle::parse(Some(s))), rule.speed.unwrap_or(1.0).clamp(0.1, 10.0)))
}

lazy_static! {
    /// Aether: windows komorebi has just started managing (for the opening animation), and when
    static ref NEW_WINDOWS: Mutex<HashMap<isize, Instant>> = Mutex::new(HashMap::new());
    /// Aether: windows being closed through komorebi whose snapshot shrinks away instead of them
    static ref CLOSING: Mutex<HashMap<isize, Instant>> = Mutex::new(HashMap::new());
}

lazy_static! {
    static ref CONFIG: Mutex<WorkspaceAnimationConfig> =
        Mutex::new(WorkspaceAnimationConfig::default());
    static ref WINDOW_CONFIG: Mutex<Option<WindowAnimationConfig>> = Mutex::new(None);
    /// Monitors (by hmonitor) on which a workspace switch is currently animating
    static ref SWITCHING_MONITORS: Mutex<HashSet<isize>> = Mutex::new(HashSet::new());
    /// Aether: thumbnails of windows left out of screen capture (WDA_EXCLUDEFROMCAPTURE / WDA_MONITOR): DWM
    /// draws them black, so they are kept invisible and only their blurred backdrop shows while they animate
    static ref CAPTURE_EXCLUDED_IDS: Mutex<HashSet<isize>> = Mutex::new(HashSet::new());
    /// Aether: window moves asked for while a workspace switch animates on that monitor (eg. Alt+T right after
    /// switching). They start, from where the windows are, the moment the switch ends, on the same overlay - they
    /// used to be placed at once behind the sliding overlay, so the window snapped. Locked only with
    /// SWITCHING_MONITORS held, so a move is never left behind by a switch ending at the same time.
    static ref DEFERRED_MOVES: Mutex<HashMap<isize, WindowsCommand>> = Mutex::new(HashMap::new());
    /// Monitors (by hmonitor) whose overlay is currently on screen
    static ref COVERED_MONITORS: Mutex<HashSet<isize>> = Mutex::new(HashSet::new());
    /// The workspace index currently on screen for each monitor (by hmonitor)
    static ref SHOWN_WORKSPACES: Mutex<HashMap<isize, usize>> = Mutex::new(HashMap::new());
}

static ANIMATOR: OnceLock<Sender<Job>> = OnceLock::new();
static ANIMATION_RUNNING: AtomicCell<bool> = AtomicCell::new(false);

pub fn set_config(config: Option<WorkspaceAnimationConfig>) {
    *CONFIG.lock() = config.unwrap_or_default();

    // start the animator now, so that the blurred backdrop is ready for the first animation
    animator();
}

pub fn set_window_config(config: Option<WindowAnimationConfig>) {
    *WINDOW_CONFIG.lock() = config;
}

/// the workspace animation settings in use (Hyprland's animations {} merge into them: hypr/looks.rs)
pub fn config() -> WorkspaceAnimationConfig {
    CONFIG.lock().clone()
}

pub fn window_config() -> Option<WindowAnimationConfig> {
    WINDOW_CONFIG.lock().clone()
}

fn open_style() -> PopStyle {
    PopStyle::parse(WINDOW_CONFIG.lock().as_ref().and_then(|c| c.open_style.as_deref()))
}

fn close_style() -> PopStyle {
    PopStyle::parse(WINDOW_CONFIG.lock().as_ref().and_then(|c| c.close_style.as_deref()))
}

fn move_duration() -> u64 {
    WINDOW_CONFIG.lock().as_ref().and_then(|c| c.duration).unwrap_or_else(|| {
        ANIMATION_DURATION_PER_ANIMATION
            .lock()
            .get(&AnimationPrefix::Movement)
            .copied()
            .unwrap_or_else(|| ANIMATION_DURATION_GLOBAL.load(Ordering::SeqCst))
    })
}

fn open_duration() -> Duration {
    let ms = WINDOW_CONFIG.lock().as_ref().and_then(|c| c.open_duration);
    Duration::from_millis(ms.unwrap_or_else(|| move_duration() * 3 / 2).max(1))
}

fn close_duration() -> Duration {
    let ms = WINDOW_CONFIG.lock().as_ref().and_then(|c| c.close_duration);
    Duration::from_millis(ms.unwrap_or_else(move_duration).max(1))
}

fn open_eased(t: f64) -> f64 {
    match WINDOW_CONFIG.lock().as_ref().and_then(|c| c.open_bezier.or(c.bezier)) {
        Some(curve) => cubic_bezier(curve, t),
        // an overshooting ease-out: the window lands with a little give, like a spring
        // a gentle ease-out with a little overshoot: the growth stays visible instead of being done in the first frames
        None => cubic_bezier([0.25, 0.9, 0.3, 1.06], t),
    }
}

fn close_eased(t: f64) -> f64 {
    match WINDOW_CONFIG.lock().as_ref().and_then(|c| c.close_bezier) {
        Some(curve) => cubic_bezier(curve, t),
        // moving right away, then settling: an ease-in start barely shrank it until the end (2026-11-21)
        None => cubic_bezier([0.2, 0.6, 0.35, 1.0], t),
    }
}

/// Aether: komorebi is starting to manage a window it has never seen: its first placement grows it in
/// (Hyprland's windowsIn) instead of stretching it from wherever the app opened it
pub fn note_new_window(hwnd: isize) {
    if !window_animations_enabled() {
        return;
    }
    // Aether: windowrule = noanim -> placed at once; animation <style> / animspeed <x> -> its own opening
    let Some((own_style, speed)) = rule_of(hwnd) else {
        return;
    };
    if own_style.unwrap_or_else(open_style) == PopStyle::None {
        return;
    }
    {
        let mut rules = OPEN_RULES.lock();
        rules.retain(|h, _| WindowsApi::is_window(*h));
        if own_style.is_some() || (speed - 1.0).abs() > f64::EPSILON {
            rules.insert(hwnd, (own_style, speed));
        }
    }
    {
        let mut new = NEW_WINDOWS.lock();
        new.retain(|_, at| at.elapsed() < Duration::from_secs(3));
        new.insert(hwnd, Instant::now());
    }
    // Aether: hidden (cloaked) until the opening animation's overlay covers it, so the app's own first frame at
    // its own size and place never flashes up before it is tiled. Marked as hidden by the WM itself, so the cloak
    // is not taken for the app hiding its window. Shown again by the animation, or after 0.7 s whatever happens.
    if crate::com::cloak_available() && !crate::HIDDEN_HWNDS.lock().contains(&hwnd) {
        crate::HIDDEN_HWNDS.lock().push(hwnd);
        crate::com::SetCloak(HWND(hwnd as _), 1, 2);
        PRE_CLOAKED.lock().insert(hwnd);
        std::thread::spawn(move || {
            std::thread::sleep(Duration::from_millis(700));
            reveal_new_window(hwnd);
        });
    }
}

static PRE_CLOAKED: std::sync::LazyLock<Mutex<HashSet<isize>>> = std::sync::LazyLock::new(|| Mutex::new(HashSet::new()));

/// shows a new window hidden by note_new_window (once)
fn reveal_new_window(hwnd: isize) {
    if PRE_CLOAKED.lock().remove(&hwnd) {
        crate::HIDDEN_HWNDS.lock().retain(|h| *h != hwnd);
        crate::com::SetCloak(HWND(hwnd as _), 1, 0);
    }
}

/// Aether: komorebi is about to close `hwnd` (killactive, Alt+F4 / Alt+Q through AetherWM). Its last picture
/// is kept and shrinks away on the overlay while the other windows take its space (Hyprland's windowsOut).
pub fn window_closing(hwnd: isize) {
    // Aether: windowrule = noanim -> it just closes; animation <style> / animspeed <x> -> its own close
    let Some((own_style, speed)) = rule_of(hwnd) else {
        return;
    };
    if !window_animations_enabled()
        || crate::animation::movement_animations_suppressed()
        || own_style.unwrap_or_else(close_style) == PopStyle::None
        || !WindowsApi::is_window_visible(hwnd)
        || WindowsApi::is_iconic(hwnd)
    {
        return;
    }
    let Some((rect, width, height, pixels)) = snapshot(hwnd) else {
        return;
    };
    let hmonitor = WindowsApi::monitor_from_point(POINT {
        x: (rect.left + rect.right) / 2,
        y: (rect.top + rect.bottom) / 2,
    });
    let Ok(info) = WindowsApi::monitor_info_w(HMONITOR(hmonitor as _)) else {
        return;
    };
    let work = info.monitorInfo.rcWork;
    CLOSING.lock().insert(hwnd, Instant::now());
    let (ack, shown) = crossbeam_channel::bounded(1);
    let _ = animator().send(Job::Ghost(GhostCommand {
        hmonitor,
        work_area: Rect { left: work.left, top: work.top, right: work.right - work.left, bottom: work.bottom - work.top },
        rect,
        width,
        height,
        pixels,
        ack,
        style: own_style,
        speed,
    }));
    // the window closes the moment it gets WM_CLOSE: wait (briefly) until its snapshot covers it
    let _ = shown.recv_timeout(Duration::from_millis(150));
}

/// Whether `hwnd` is being closed with a close animation (its live picture is not drawn any more)
pub fn is_closing(hwnd: isize) -> bool {
    let mut closing = CLOSING.lock();
    closing.retain(|h, at| at.elapsed() < Duration::from_secs(3) && WindowsApi::is_window(*h));
    closing.contains_key(&hwnd)
}

/// The window's visible frame (screen coordinates) and its pixels (opaque BGRA), drawn by the window itself
fn snapshot(hwnd: isize) -> Option<(RECT, i32, i32, Vec<u32>)> {
    let window = raw_window_rect(hwnd)?;
    let frame = frame_rect(hwnd).unwrap_or(window);
    let (ww, wh) = (window.right - window.left, window.bottom - window.top);
    let (fw, fh) = (frame.right - frame.left, frame.bottom - frame.top);
    if ww <= 0 || wh <= 0 || fw <= 0 || fh <= 0 || ww > 16384 || wh > 16384 {
        return None;
    }
    let (ox, oy) = ((frame.left - window.left).clamp(0, ww), (frame.top - window.top).clamp(0, wh));
    let (fw, fh) = (fw.min(ww - ox), fh.min(wh - oy));

    // Aether: what is on screen at the window first - the window closed with Alt+F4 is the focused one, in plain
    // view, and the screen shows it exactly; asking the app (PrintWindow) gives GPU-drawn apps a black body under a
    // normal title bar, which is not black enough to be caught (2026-11-21)
    if let Some(pixels) = screen_copy(frame.left, frame.top, fw, fh)
        && !mostly_black(&pixels)
    {
        return Some((RECT { left: frame.left, top: frame.top, right: frame.left + fw, bottom: frame.top + fh }, fw, fh, pixels));
    }

    let mut out = vec![0u32; (fw * fh) as usize];
    unsafe {
        let screen = GetDC(None);
        let memory = CreateCompatibleDC(Some(screen));
        let mut bits = std::ptr::null_mut();
        let ok = if let Ok(bitmap) = CreateDIBSection(Some(memory), &bitmap_info(ww, wh), DIB_RGB_COLORS, &mut bits, None, 0) {
            let previous = SelectObject(memory, bitmap.into());
            // PW_RENDERFULLCONTENT: GPU-drawn windows (browsers, terminals) too
            let ok = PrintWindow(HWND(hwnd as _), memory, PW_RENDERFULLCONTENT).as_bool();
            if ok {
                let src = std::slice::from_raw_parts(bits.cast::<u32>(), (ww * wh) as usize);
                for y in 0..fh {
                    let row = ((oy + y) * ww + ox) as usize;
                    for x in 0..fw as usize {
                        out[(y * fw) as usize + x] = src[row + x] | 0xFF00_0000;
                    }
                }
            }
            SelectObject(memory, previous);
            let _ = DeleteObject(bitmap.into());
            ok
        } else {
            false
        };
        // GPU-drawn windows (Chromium / Electron apps, games, some terminals) often print as plain black: then take
        // what is on screen at the window instead (it is normally the focused, topmost window when it closes)
        let mut ok = ok;
        if !ok || mostly_black(&out) {
            ok = false;
            let copy = CreateCompatibleDC(Some(screen));
            let mut bits = std::ptr::null_mut();
            if let Ok(bitmap) = CreateDIBSection(Some(copy), &bitmap_info(fw, fh), DIB_RGB_COLORS, &mut bits, None, 0) {
                let previous = SelectObject(copy, bitmap.into());
                if BitBlt(copy, 0, 0, fw, fh, Some(screen), frame.left, frame.top, SRCCOPY).is_ok() {
                    let src = std::slice::from_raw_parts(bits.cast::<u32>(), (fw * fh) as usize);
                    for (o, s) in out.iter_mut().zip(src) {
                        *o = *s | 0xFF00_0000;
                    }
                    ok = !mostly_black(&out);
                }
                SelectObject(copy, previous);
                let _ = DeleteObject(bitmap.into());
            }
            let _ = DeleteDC(copy);
        }
        let _ = DeleteDC(memory);
        ReleaseDC(None, screen);
        if !ok {
            // still nothing to show: no ghost, the window just closes (better than a black box zooming out)
            return None;
        }
    }
    Some((RECT { left: frame.left, top: frame.top, right: frame.left + fw, bottom: frame.top + fh }, fw, fh, out))
}

/// the screen's pixels in a rectangle (desktop coordinates), opaque BGRA
fn screen_copy(left: i32, top: i32, width: i32, height: i32) -> Option<Vec<u32>> {
    if width <= 0 || height <= 0 {
        return None;
    }
    let mut out = None;
    unsafe {
        let screen = GetDC(None);
        let copy = CreateCompatibleDC(Some(screen));
        let mut bits = std::ptr::null_mut();
        if let Ok(bitmap) = CreateDIBSection(Some(copy), &bitmap_info(width, height), DIB_RGB_COLORS, &mut bits, None, 0) {
            let previous = SelectObject(copy, bitmap.into());
            if BitBlt(copy, 0, 0, width, height, Some(screen), left, top, SRCCOPY).is_ok() {
                let src = std::slice::from_raw_parts(bits.cast::<u32>(), (width * height) as usize);
                out = Some(src.iter().map(|p| p | 0xFF00_0000).collect());
            }
            SelectObject(copy, previous);
            let _ = DeleteObject(bitmap.into());
        }
        let _ = DeleteDC(copy);
        ReleaseDC(None, screen);
    }
    out
}

/// a snapshot that came out (almost) all black: sampled on a grid, 97% or more pixels near black
fn mostly_black(pixels: &[u32]) -> bool {
    let step = (pixels.len() / 4000).max(1);
    let (mut dark, mut total) = (0usize, 0usize);
    for p in pixels.iter().step_by(step) {
        let (r, g, b) = ((p >> 16) & 0xff, (p >> 8) & 0xff, p & 0xff);
        if r + g + b < 24 {
            dark += 1;
        }
        total += 1;
    }
    total == 0 || dark * 100 >= total * 97
}

pub fn window_animations_enabled() -> bool {
    let Some(enabled) = WINDOW_CONFIG.lock().as_ref().map(|c| c.enabled.unwrap_or(true)) else {
        return false;
    };

    enabled
        && ANIMATION_ENABLED_PER_ANIMATION
            .lock()
            .get(&AnimationPrefix::Movement)
            .copied()
            .unwrap_or_else(|| ANIMATION_ENABLED_GLOBAL.load(Ordering::SeqCst))
}

/// Called by a workspace instead of moving its windows to `moves` (window, layout rect, raise).
/// Returns true when an overlay animation now covers the work area; the animation then places
/// the windows itself. Returns false when the caller has to place the windows.
pub fn windows_moving(workspace: &Workspace, moves: &[(isize, Rect, bool)]) -> bool {
    // Aether: Alt+T - the window just floated moves to its floating rect on the overlay, with the tiles
    let pending = std::mem::take(&mut *crate::animation::PENDING_FLOATS.lock());
    if pending.is_empty() {
        return windows_moving_inner(workspace, moves);
    }
    let mut all = moves.to_vec();
    for (hwnd, rect) in &pending {
        all.retain(|(h, _, _)| h != hwnd);
        all.push((*hwnd, *rect, true));
    }
    let animated = windows_moving_inner(workspace, &all);
    if !animated {
        for (hwnd, rect) in pending {
            let _ = WindowsApi::position_window(hwnd, &rect, true, true);
        }
    }
    animated
}

fn windows_moving_inner(workspace: &Workspace, moves: &[(isize, Rect, bool)]) -> bool {
    if !window_animations_enabled() || crate::animation::movement_animations_suppressed() {
        tracing::info!(
            "overlay skipped: window config {:?}, movement on {}, suppressed {}",
            WINDOW_CONFIG.lock().as_ref().map(|c| c.enabled),
            ANIMATION_ENABLED_PER_ANIMATION
                .lock()
                .get(&AnimationPrefix::Movement)
                .copied()
                .unwrap_or_else(|| ANIMATION_ENABLED_GLOBAL.load(Ordering::SeqCst)),
            crate::animation::movement_animations_suppressed()
        );
        return false;
    }

    // minimized windows are not on screen: Windows parks them at -32000, so their rect never matches the
    // layout and every layout update (even a focus change) started a full-screen overlay (Aether, 2026-11-15)
    let shown = |hwnd: isize| {
        WindowsApi::is_window(hwnd)
            && !WindowsApi::is_iconic(hwnd)
            && !WindowsApi::is_window_cloaked(hwnd).unwrap_or(true)
    };

    let wa = workspace.globals.work_area;
    let hmonitor = WindowsApi::monitor_from_point(POINT {
        x: wa.left + wa.right / 2,
        y: wa.top + wa.bottom / 2,
    });

    // hidden workspaces are laid out too; only the one on screen is animated. While an
    // animation is running, its windows haven't been placed yet, so any change (even back to
    // where the windows really are) has to go through it.
    let changed = moves.iter().any(|(hwnd, target, _)| {
        shown(*hwnd) && WindowsApi::window_rect(*hwnd).is_ok_and(|rect| rect != *target)
    });
    if !changed && !COVERED_MONITORS.lock().contains(&hmonitor) {
        tracing::info!("overlay skipped: nothing on screen changed");
        return false;
    }

    let managed = visible_windows(workspace)
        .into_iter()
        .filter(|hwnd| shown(*hwnd))
        .collect::<Vec<_>>();

    // windows which are not on the overlay (eg. the hidden windows of a stack) are placed now
    for (hwnd, layout, top) in moves {
        if !managed.contains(hwnd)
            && !WindowsApi::is_iconic(*hwnd)
            && WindowsApi::window_rect(*hwnd).is_ok_and(|rect| rect != *layout)
        {
            let _ = WindowsApi::position_window_without_waiting(*hwnd, layout, *top);
        }
    }

    // unmanaged windows on the monitor (eg. desktop pets, apps komorebi ignores) are put on
    // the overlay too, as they would otherwise vanish while it covers the work area
    let windows = managed
        .iter()
        .map(|hwnd| (*hwnd, true))
        .chain(unmanaged_windows(wa, &managed).into_iter().map(|hwnd| (hwnd, false)))
        .filter_map(|(hwnd, managed)| {
            let layout = moves
                .iter()
                .find(|(h, _, _)| *h == hwnd)
                .map(|(_, layout, top)| (*layout, *top));

            Some(WindowMove {
                hwnd,
                frame: frame_rect(hwnd).or_else(|| raw_window_rect(hwnd))?,
                layout,
                managed,
            })
        })
        .collect::<Vec<_>>();

    let focused = workspace
        .monocle_container
        .as_ref()
        .and_then(|c| c.focused_window())
        .or_else(|| workspace.focused_container().and_then(|c| c.focused_window()))
        .map(|window| window.hwnd);

    let (ack_sender, ack_receiver) = crossbeam_channel::bounded(1);
    let command = WindowsCommand {
        hmonitor,
        work_area: wa,
        windows,
        focused,
        ack: ack_sender,
    };

    // Aether: a workspace switch is sliding on this monitor - the move waits for it and then animates from where
    // the windows are (they stay put until then); the newest move replaces an older waiting one
    let command = {
        let switching = SWITCHING_MONITORS.lock();
        if switching.contains(&hmonitor) {
            // a window still parked off-screen (the workspace coming in) is the switch's own business: placed at
            // once, as before, or it would fly in from far away once the switch ended
            let on_screen = |frame: &RECT| {
                frame.right > wa.left
                    && frame.left < wa.left + wa.right
                    && frame.bottom > wa.top
                    && frame.top < wa.top + wa.bottom
            };
            if command.windows.iter().any(|w| w.layout.is_some() && !on_screen(&w.frame)) {
                tracing::info!("overlay skipped: a workspace switch is animating");
                return false;
            }
            DEFERRED_MOVES.lock().insert(hmonitor, command);
            tracing::info!("overlay: {} window moves wait for the workspace switch", moves.len());
            return true;
        }
        command
    };
    let job = Job::Windows(command);

    tracing::info!("overlay: animating {} windows", moves.len());
    if animator().send(job).is_err() {
        return false;
    }

    // when the overlay is already up from the previous change, there is nothing to wait for;
    // even if the overlay is late, the thumbnails track the live window positions, so the
    // windows still have to be placed directly
    if !COVERED_MONITORS.lock().contains(&hmonitor) {
        let _ = ack_receiver.recv_timeout(OVERLAY_READY_TIMEOUT);
    }
    true
}

pub fn enabled() -> bool {
    if let Some(enabled) = CONFIG.lock().enabled {
        return enabled;
    }

    ANIMATION_ENABLED_PER_ANIMATION
        .lock()
        .get(&AnimationPrefix::Workspace)
        .copied()
        .unwrap_or_else(|| ANIMATION_ENABLED_GLOBAL.load(Ordering::SeqCst))
}

pub fn is_running() -> bool {
    ANIMATION_RUNNING.load()
}

/// Called whenever a monitor shows one of its workspaces. Starts an animation when the
/// shown workspace changes, and blocks until the overlay covers the work area (or a short
/// timeout elapses) so that the real workspace switch can safely happen underneath it.
pub fn workspace_shown(
    hmonitor: isize,
    work_area: Rect,
    workspaces: &VecDeque<Workspace>,
    shown_idx: usize,
) {
    let previous_idx = SHOWN_WORKSPACES.lock().insert(hmonitor, shown_idx);

    let Some(previous_idx) = previous_idx else {
        return;
    };

    if previous_idx == shown_idx || !enabled() {
        return;
    }

    let outgoing = workspaces
        .get(previous_idx)
        .map(visible_windows)
        .unwrap_or_default();
    let incoming = workspaces
        .get(shown_idx)
        .map(visible_windows)
        .unwrap_or_default();
    let focused = [previous_idx, shown_idx].map(|idx| {
        workspaces.get(idx).and_then(|workspace| {
            workspace
                .monocle_container
                .as_ref()
                .and_then(|c| c.focused_window())
                .or(workspace.maximized_window.as_ref())
                .or_else(|| workspace.focused_container().and_then(|c| c.focused_window()))
                .map(|window| window.hwnd)
        })
    });

    if outgoing.is_empty() && incoming.is_empty() {
        return;
    }

    let (ack_sender, ack_receiver) = crossbeam_channel::bounded(1);
    let command = Command {
        hmonitor,
        work_area,
        outgoing,
        incoming,
        forward: shown_idx > previous_idx,
        focused,
        ack: ack_sender,
    };

    SWITCHING_MONITORS.lock().insert(hmonitor);
    // when the overlay is already up from the previous switch, the real windows change
    // underneath it anyway, so rapid switches don't wait for the next animation to start
    let covered = COVERED_MONITORS.lock().contains(&hmonitor);
    if animator().send(Job::Workspace(command)).is_ok() {
        if !covered {
            let _ = ack_receiver.recv_timeout(OVERLAY_READY_TIMEOUT);
        }
    } else {
        SWITCHING_MONITORS.lock().remove(&hmonitor);
    }
}

/// The windows of a workspace which are visible when it is on screen
fn visible_windows(workspace: &Workspace) -> Vec<isize> {
    let mut hwnds = vec![];

    if let Some(window) = workspace
        .monocle_container
        .as_ref()
        .and_then(|c| c.focused_window())
    {
        hwnds.push(window.hwnd);
    } else if let Some(window) = workspace.maximized_window {
        hwnds.push(window.hwnd);
    } else {
        for container in workspace.containers() {
            if let Some(window) = container.focused_window() {
                hwnds.push(window.hwnd);
            }
        }
    }

    for window in workspace.floating_windows() {
        hwnds.push(window.hwnd);
    }

    hwnds.retain(|hwnd| WindowsApi::is_window(*hwnd));
    hwnds
}

struct Command {
    hmonitor: isize,
    work_area: Rect,
    outgoing: Vec<isize>,
    incoming: Vec<isize>,
    forward: bool,
    /// The focused windows of the outgoing and the incoming workspace
    focused: [Option<isize>; 2],
    ack: Sender<()>,
}

struct WindowMove {
    hwnd: isize,
    /// The visible frame before the move
    frame: RECT,
    /// Where komorebi lays the window out, and whether it is raised, if it is being placed
    layout: Option<(Rect, bool)>,
    /// Managed by the workspace, as opposed to some other window over the work area
    managed: bool,
}

/// Windows of the workspace on screen are about to be moved or resized
struct WindowsCommand {
    hmonitor: isize,
    work_area: Rect,
    /// Every visible window over the work area
    windows: Vec<WindowMove>,
    focused: Option<isize>,
    ack: Sender<()>,
}

enum Job {
    Workspace(Command),
    Windows(WindowsCommand),
    /// Aether: a window closed through komorebi - its snapshot shrinks away on the overlay
    Ghost(GhostCommand),
}

struct Thumbnail {
    id: isize,
    hwnd: isize,
    /// Blurred wallpaper drawn right underneath the window, standing in for its backdrop
    blur_patch: Option<isize>,
    incoming: bool,
    /// Rect of an outgoing window when the animation started, or of any window when a window
    /// animation started (screen coordinates)
    start_rect: RECT,
    /// Where the thumbnail was last drawn (screen coordinates)
    current: RECT,
    /// Window animations: the frame of the window before it was placed, and where komorebi
    /// placed it. Some windows report their new frame a few frames late, so the layout target
    /// is used until the window has visibly moved, and the live frame (which is where windows
    /// with a minimum size really end up) after that.
    placed_from: RECT,
    target: Option<RECT>,
    /// Window animations: where the real window still has to be placed (layout, raise)
    layout: Option<(Rect, bool)>,
    /// The eight slices of the window's drop shadow, drawn right underneath its backdrop
    shadow: Vec<isize>,
    /// Aether: a new window's opening animation (style, start time): it grows in on its own clock
    open: Option<(PopStyle, Instant)>,
    /// Aether: a resized window is drawn from this frozen picture (an off-screen surface; `id` is its thumbnail) while
    /// the real window takes its new size behind the overlay, so an app slow to redraw never shows black or gray
    frozen: Option<isize>,
}

/// A copy of a thumbnail's fields, so that rendering can update borders while iterating
struct ThumbnailView {
    id: isize,
    hwnd: isize,
    incoming: bool,
    blur_patch: Option<isize>,
    start_rect: RECT,
}

struct Animation {
    overlay: isize,
    work_area: Rect,
    /// Aether: the desktop layers (thumbnail, desktop rect it is cut from), bottom first. Resolved once at the
    /// start: finding them walks the whole top-level z-order.
    wallpaper: Vec<(isize, RECT)>,
    thumbnails: Vec<Thumbnail>,
    /// Desktop rect and pixel size of the blur snapshot the patches are cut from
    blur: Option<(RECT, i32, i32)>,
    /// Focus borders: the slices, and whether the border belongs to the incoming workspace
    borders: Vec<(Vec<isize>, bool)>,
    /// Inner reach and expansion of the border slices
    border_geometry: (i32, i32),
    forward: bool,
    kind: WorkspaceAnimationKind,
    started: Instant,
    duration: Duration,
    focused: [Option<isize>; 2],
    /// Moves and resizes windows in place instead of switching workspaces
    windows: bool,
    /// When the real windows of a window animation were placed
    placed: Option<Instant>,
    /// Shadow strength when the animation started (below 1 when it replaced another animation)
    shadow_from: f64,
    /// Shadow strength last drawn
    shadow_level: f64,
    /// Aether: closed windows' snapshots shrinking away, drawn over everything
    ghosts: Vec<GhostThumb>,
}

fn animator() -> &'static Sender<Job> {
    ANIMATOR.get_or_init(|| {
        let (sender, receiver) = crossbeam_channel::unbounded();
        std::thread::spawn(move || run(receiver));
        sender
    })
}

extern "system" fn overlay_callback(
    hwnd: HWND,
    message: u32,
    wparam: WPARAM,
    lparam: LPARAM,
) -> LRESULT {
    unsafe { DefWindowProcW(hwnd, message, wparam, lparam) }
}

/// Off-screen thumbnail sources must stay off-screen: "minimise all" (Win+D, Win+M)
/// otherwise parks them in the minimised row above the taskbar where they are visible
extern "system" fn surface_callback(
    hwnd: HWND,
    message: u32,
    wparam: WPARAM,
    lparam: LPARAM,
) -> LRESULT {
    match message {
        WM_SYSCOMMAND if (wparam.0 & 0xFFF0) as u32 == SC_MINIMIZE => LRESULT(0),
        WM_WINDOWPOSCHANGING => {
            if let Some(pos) = unsafe { (lparam.0 as *mut WINDOWPOS).as_mut() }
                && !pos.flags.contains(SWP_NOMOVE)
            {
                pos.x = OFFSCREEN;
                pos.y = OFFSCREEN;
            }
            LRESULT(0)
        }
        _ => unsafe { DefWindowProcW(hwnd, message, wparam, lparam) },
    }
}

fn create_overlay() -> Option<isize> {
    let class_name = w!("komorebi-workspace-animation");
    let h_module = WindowsApi::module_handle_w().ok()?;

    let window_class = WNDCLASSW {
        hInstance: h_module.into(),
        lpszClassName: class_name,
        lpfnWndProc: Some(overlay_callback),
        hbrBackground: WindowsApi::create_solid_brush(0),
        ..Default::default()
    };

    let _ = WindowsApi::register_class_w(&window_class);

    let hwnd = unsafe {
        CreateWindowExW(
            WS_EX_TOOLWINDOW | WS_EX_TOPMOST | WS_EX_NOACTIVATE | WS_EX_LAYERED,
            class_name,
            class_name,
            WS_POPUP,
            0,
            0,
            0,
            0,
            None,
            None,
            Some(h_module.into()),
            None,
        )
    }
    .ok()?;

    // Aether black-flash: the overlay is layered and stays fully transparent until DWM has composited its thumbnails
    let _ = unsafe { SetLayeredWindowAttributes(hwnd, COLORREF(0), 0, LWA_ALPHA) };
    Some(hwnd.0 as isize)
}

/// Shows the overlay once its thumbnails are in place; shown any earlier, it can be
/// composited for a frame or two as a plain black window
/// Aether: the overlay goes right under the shell's own always-on-top windows (bar, screen frame, panels) instead
/// of over everything: over the tiled windows it animates, under Aether's rounded frame and bar, so those never go
/// square or get covered while windows / workspaces animate. Topmost windows come first in the z-order.
/// Whether a window belongs to a Quickshell process (Aether, Ryoku and the other shells it hosts)
fn is_shell_window(raw: isize) -> bool {
    static SHELL_PIDS: std::sync::LazyLock<Mutex<HashMap<u32, bool>>> = std::sync::LazyLock::new(|| Mutex::new(HashMap::new()));
    let (pid, _) = WindowsApi::window_thread_process_id(raw);
    *SHELL_PIDS.lock().entry(pid).or_insert_with(|| {
        // the name up to the first dot: a running exe renamed for a backup ("qsw.exe.before-focushold") still
        // reports its new name, and an exact "qsw.exe" match lost the shell's wallpaper, so every animation slid
        // over the black stand-in desktop (2026-12-06)
        crate::window::Window::from(raw).exe().is_ok_and(|exe| {
            let stem = exe.split('.').next().unwrap_or_default().to_ascii_lowercase();
            matches!(stem.as_str(), "qsw" | "qs")
        })
    })
}

fn overlay_insert_after(overlay: isize) -> HWND {
    let mut lowest = None;
    let mut current = unsafe { GetTopWindow(None) }.ok();
    while let Some(hwnd) = current {
        current = unsafe { GetWindow(hwnd, GW_HWNDNEXT) }.ok();
        let raw = hwnd.0 as isize;
        let ex_style = unsafe { GetWindowLongPtrW(hwnd, GWL_EXSTYLE) } as u32;
        if ex_style & WS_EX_TOPMOST.0 == 0 {
            break;
        }
        if raw == overlay || !WindowsApi::is_window_visible(raw) {
            continue;
        }
        if is_shell_window(raw) {
            lowest = Some(hwnd);
        }
    }
    lowest.unwrap_or(HWND_TOPMOST)
}

/// The overlay is visible and opaque (254): it is covering a running animation
fn overlay_shown(overlay: isize) -> bool {
    use windows::Win32::UI::WindowsAndMessaging::GetLayeredWindowAttributes;
    use windows::Win32::UI::WindowsAndMessaging::LAYERED_WINDOW_ATTRIBUTES_FLAGS;
    if !WindowsApi::is_window_visible(overlay) {
        return false;
    }
    let mut alpha = 0u8;
    let mut flags = LAYERED_WINDOW_ATTRIBUTES_FLAGS(0);
    unsafe { GetLayeredWindowAttributes(HWND(overlay as _), None, Some(&raw mut alpha), Some(&raw mut flags)) }.is_ok()
        && alpha >= 254
}

fn show_overlay(overlay: isize) {
    // Aether black-flash: DWM does not compose thumbnails into a hidden window, so the first visible frame was only
    // the black brush. Show it fully transparent, let two compositions land, then make it opaque.
    let hwnd = HWND(overlay as _);
    // Aether choppy-spam fix: already on screen (a new animation replacing a running one) - it only has to stay on
    // top. The transparent-then-opaque dance cost two compositions (~20 ms) per switch and showed the real windows
    // through it for a frame.
    if overlay_shown(overlay) {
        unsafe {
            let _ = SetWindowPos(
                hwnd,
                Some(overlay_insert_after(overlay)),
                0,
                0,
                0,
                0,
                SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE,
            );
        }
        return;
    }
    unsafe {
        let _ = SetLayeredWindowAttributes(hwnd, COLORREF(0), 0, LWA_ALPHA);
    }
    unsafe {
        let _ = SetWindowPos(
            HWND(overlay as _),
            Some(overlay_insert_after(overlay)),
            0,
            0,
            0,
            0,
            SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_SHOWWINDOW,
        );
        let _ = DwmFlush();
        let _ = DwmFlush();
        // 254, not 255: Chromium and Firefox (zen, Discord...) treat a fully opaque window over them as occluding
        // and stop painting, so on the overlay hiding they showed a black frame. Below 255 they keep drawing.
        let _ = SetLayeredWindowAttributes(hwnd, COLORREF(0), 254, LWA_ALPHA);
    }
}

fn pump_messages() {
    let mut msg = MSG::default();
    unsafe {
        while PeekMessageW(&mut msg, None, 0, 0, PM_REMOVE).as_bool() {
            let _ = TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }
    }
}

/// The visible bounds of a window, without the invisible resize borders. Window thumbnails
/// only contain this part of the window, so they have to be placed on it to render 1:1.
/// Aether: the rect a thumbnail is drawn from, asked once when an animation is built. A window of a workspace
/// which is not on screen is parked far off-screen (park.rs); DWM still draws its thumbnail, but at
/// (-24000, -24000) every frame of it lands outside the overlay, so the arriving half of the slide was invisible
/// and the monitor stayed bare wallpaper. Such a window is anchored where it really lives.
/// Aether: which way workspaces travel on a switch, picked in `~/.config/aetherwm/workspace-direction`:
/// `vertical` (also `slidevert`, `v`, `up`, `down`) slides them up and down, `horizontal` (also `slide`, `h`,
/// `left`, `right`) slides them left and right. Read when a switch starts, so changing the file takes effect on
/// the next switch - no restart. Without the file the configured style decides (this is what `Some`/`None` is for:
/// the config already says `Slide`, so the file has to be able to override it).
fn workspace_direction() -> Option<WorkspaceAnimationKind> {
    let home = std::env::var_os("USERPROFILE")
        .or_else(|| std::env::var_os("HOME"))
        .map(std::path::PathBuf::from)
        .unwrap_or_default();
    let value = std::fs::read_to_string(home.join(".config").join("aetherwm").join("workspace-direction")).ok()?;

    match value.trim().to_ascii_lowercase().as_str() {
        "vertical" | "slidevert" | "v" | "up" | "down" => Some(WorkspaceAnimationKind::SlideVertical),
        "horizontal" | "slide" | "h" | "left" | "right" => Some(WorkspaceAnimationKind::Slide),
        _ => None,
    }
}

fn drawn_rect(hwnd: isize) -> Option<RECT> {
    use windows::Win32::UI::WindowsAndMessaging::GetSystemMetrics;
    use windows::Win32::UI::WindowsAndMessaging::SM_CXVIRTUALSCREEN;
    use windows::Win32::UI::WindowsAndMessaging::SM_CYVIRTUALSCREEN;
    use windows::Win32::UI::WindowsAndMessaging::SM_XVIRTUALSCREEN;
    use windows::Win32::UI::WindowsAndMessaging::SM_YVIRTUALSCREEN;

    let rect = frame_rect(hwnd).or_else(|| raw_window_rect(hwnd))?;
    let (centre_x, centre_y) = ((rect.left + rect.right) / 2, (rect.top + rect.bottom) / 2);
    let (left, top, width, height) = unsafe {
        (
            GetSystemMetrics(SM_XVIRTUALSCREEN),
            GetSystemMetrics(SM_YVIRTUALSCREEN),
            GetSystemMetrics(SM_CXVIRTUALSCREEN),
            GetSystemMetrics(SM_CYVIRTUALSCREEN),
        )
    };
    if centre_x >= left && centre_x < left + width && centre_y >= top && centre_y < top + height {
        return Some(rect);
    }

    let (x, y) = crate::park::original(hwnd).unwrap_or((rect.left, rect.top));
    Some(RECT {
        left: x,
        top: y,
        right: x + (rect.right - rect.left),
        bottom: y + (rect.bottom - rect.top),
    })
}

fn frame_rect(hwnd: isize) -> Option<RECT> {
    let mut rect = RECT::default();
    unsafe {
        DwmGetWindowAttribute(
            HWND(hwnd as _),
            DWMWA_EXTENDED_FRAME_BOUNDS,
            (&raw mut rect).cast(),
            std::mem::size_of::<RECT>() as u32,
        )
    }
    .ok()?;
    Some(rect)
}

fn raw_window_rect(hwnd: isize) -> Option<RECT> {
    let mut rect = RECT::default();
    unsafe { GetWindowRect(HWND(hwnd as _), &mut rect) }.ok()?;
    Some(rect)
}

/// Sorts window handles from the bottom of the z-order to the top, so that thumbnails
/// registered in this order are drawn with the same stacking as the real windows
fn sort_bottom_to_top(hwnds: &mut [isize]) {
    let mut z_order = HashMap::new();
    let mut current = unsafe { GetTopWindow(None) }.ok();
    let mut idx = 0usize;

    while let Some(hwnd) = current {
        z_order.insert(hwnd.0 as isize, idx);
        idx += 1;
        current = unsafe { GetWindow(hwnd, GW_HWNDNEXT) }.ok();
    }

    hwnds.sort_by_key(|hwnd| std::cmp::Reverse(z_order.get(hwnd).copied().unwrap_or(0)));
}

/// Visible top-level windows over the work area which are not in `managed`, skipping tool
/// windows (which includes full screen overlays like the NVIDIA one), the desktop and borders
fn unmanaged_windows(work_area: Rect, managed: &[isize]) -> Vec<isize> {
    let mut hwnds = vec![];
    let mut current = unsafe { GetTopWindow(None) }.ok();

    while let Some(hwnd) = current {
        current = unsafe { GetWindow(hwnd, GW_HWNDNEXT) }.ok();
        let raw = hwnd.0 as isize;

        if managed.contains(&raw)
            || !WindowsApi::is_window_visible(raw)
            || WindowsApi::is_iconic(raw)
            || WindowsApi::is_window_cloaked(raw).unwrap_or(true)
        {
            continue;
        }

        let ex_style = unsafe { GetWindowLongPtrW(hwnd, GWL_EXSTYLE) } as u32;
        if ex_style & WS_EX_TOOLWINDOW.0 != 0 {
            continue;
        }

        let mut class = [0u16; 64];
        let len = unsafe { GetClassNameW(hwnd, &mut class) } as usize;
        let class = String::from_utf16_lossy(&class[..len]);
        if matches!(
            class.as_str(),
            "Progman" | "WorkerW" | "border" | "Shell_TrayWnd" | "Windows.UI.Core.CoreWindow"
        )
            || class.starts_with("komorebi")
        {
            continue;
        }

        let Some(rect) = raw_window_rect(raw) else {
            continue;
        };
        let overlaps = rect.left < work_area.left + work_area.right
            && rect.right > work_area.left
            && rect.top < work_area.top + work_area.bottom
            && rect.bottom > work_area.top;
        if overlaps && rect.right > rect.left && rect.bottom > rect.top {
            hwnds.push(raw);
        }
    }

    hwnds
}

/// Whether DWM draws a frame for the window, and with it a drop shadow and possibly a backdrop.
/// Frameless or layered windows (eg. a desktop pet) are drawn as they are, see-through parts
/// included, so they get neither.
fn has_system_frame(hwnd: isize) -> bool {
    let style = unsafe { GetWindowLongPtrW(HWND(hwnd as _), GWL_STYLE) } as u32;
    let ex_style = unsafe { GetWindowLongPtrW(HWND(hwnd as _), GWL_EXSTYLE) } as u32;
    style & (WS_CAPTION.0 | WS_THICKFRAME.0) != 0 && ex_style & WS_EX_LAYERED.0 == 0
}

/// Aether: whether the window keeps itself out of screen capture; its DWM thumbnail is then all black
fn capture_excluded(hwnd: isize) -> bool {
    let mut affinity = 0u32;
    unsafe {
        windows::Win32::UI::WindowsAndMessaging::GetWindowDisplayAffinity(HWND(hwnd as _), &mut affinity)
    }
    .is_ok()
        && affinity != 0
}

fn register(overlay: isize, source: isize) -> Option<isize> {
    unsafe { DwmRegisterThumbnail(HWND(overlay as _), HWND(source as _)) }.ok()
}

fn update(id: isize, destination: RECT, source: Option<RECT>, opacity: u8) {
    let mut flags = DWM_TNP_RECTDESTINATION
        | DWM_TNP_OPACITY
        | DWM_TNP_VISIBLE
        | DWM_TNP_SOURCECLIENTAREAONLY;

    if source.is_some() {
        flags |= DWM_TNP_RECTSOURCE;
    }
    let opacity = if CAPTURE_EXCLUDED_IDS.lock().contains(&id) { 0 } else { opacity };

    let properties = DWM_THUMBNAIL_PROPERTIES {
        dwFlags: flags,
        rcDestination: destination,
        rcSource: source.unwrap_or_default(),
        opacity,
        fVisible: true.into(),
        fSourceClientAreaOnly: false.into(),
    };

    let _ = unsafe { DwmUpdateThumbnailProperties(id, &properties) };
}

fn hide(id: isize) {
    let properties = DWM_THUMBNAIL_PROPERTIES {
        dwFlags: DWM_TNP_VISIBLE,
        fVisible: false.into(),
        ..Default::default()
    };

    let _ = unsafe { DwmUpdateThumbnailProperties(id, &properties) };
}

/// Aether: the part of a window thumbnail to draw into `destination` without distorting it: 1:1 from the top
/// left while the rect is smaller than the window (the rest is revealed as it grows), scaled up evenly when the
/// rect is bigger in either direction. None when it already fits (the whole window, as before).
fn crop_source(id: isize, destination: RECT) -> Option<RECT> {
    let size = unsafe { DwmQueryThumbnailSourceSize(id) }.ok()?;
    let (sw, sh) = (f64::from(size.cx), f64::from(size.cy));
    let (dw, dh) = (
        f64::from(destination.right - destination.left),
        f64::from(destination.bottom - destination.top),
    );
    if sw < 1.0 || sh < 1.0 || dw < 1.0 || dh < 1.0 {
        return None;
    }
    let scale = (dw / sw).max(dh / sh).max(1.0);
    #[allow(clippy::cast_possible_truncation)]
    let (w, h) = (
        (dw / scale).round().min(sw) as i32,
        (dh / scale).round().min(sh) as i32,
    );
    if w >= size.cx && h >= size.cy {
        return None;
    }
    Some(RECT { left: 0, top: 0, right: w.max(1), bottom: h.max(1) })
}

/// Smooth 0 to 1 ramp
fn smoothstep(x: f64) -> f64 {
    let x = x.clamp(0.0, 1.0);
    x * x * (3.0 - 2.0 * x)
}

fn desktop_window() -> Option<isize> {
    unsafe { FindWindowW(w!("Progman"), PCWSTR::null()) }
        .ok()
        .map(|hwnd| hwnd.0 as isize)
}

/// Aether: the window that draws the wallpaper behind `work_area`. That is Explorer's desktop
/// when Explorer runs; a shell which replaces Explorer (Caelestia) draws its own wallpaper
/// windows, one per monitor, at the very bottom of the z-order. Without this the overlay showed
/// its plain black background behind the sliding windows.
pub fn wallpaper_for(work_area: Rect) -> Option<isize> {
    wallpaper_window(work_area)
}

fn wallpaper_window(work_area: Rect) -> Option<isize> {
    // the bottom-most visible window covering the work area first: Aether keeps Explorer's desktop (Progman)
    // running but hidden and draws the wallpaper itself, so Progman gave a black picture; Explorer's desktop
    // is found by the same scan when it is the one showing the wallpaper
    if let Some(found) = bottom_covering_window(work_area) {
        return Some(found);
    }
    desktop_window().filter(|d| WindowsApi::is_window_visible(*d))
}

/// The blurred backdrop is a snapshot of Explorer's desktop: only right where that desktop is the wallpaper on
/// screen (under Aether's own wallpaper it showed the Windows wallpaper behind every window)
fn explorer_wallpaper_shown(wallpaper: Option<isize>) -> bool {
    wallpaper.is_some_and(|hwnd| {
        let mut class = [0u16; 64];
        let len = unsafe { GetClassNameW(HWND(hwnd as _), &mut class) } as usize;
        matches!(String::from_utf16_lossy(&class[..len]).as_str(), "Progman" | "WorkerW")
    })
}

/// Aether: every layer of the desktop behind `work_area`, bottom to top - the wallpaper and the see-through
/// desktop-widget surfaces over it (Aether's own, Ryoku's...), which are all normal-band Quickshell windows covering
/// the work area, plus Explorer's desktop when it shows. The slide used only the bottom-most one: with Ryoku's
/// widget layer at the bottom that was a see-through window over the overlay's black background - a black screen
/// with only the widgets on it (2026-11-29). Falls back to `wallpaper_window` when no such window exists.
fn desktop_layers(work_area: Rect) -> Vec<isize> {
    let mut layers = vec![];
    let mut current = unsafe { GetTopWindow(None) }.ok();
    while let Some(hwnd) = current {
        current = unsafe { GetWindow(hwnd, GW_HWNDNEXT) }.ok();
        let raw = hwnd.0 as isize;
        if !WindowsApi::is_window_visible(raw)
            || WindowsApi::is_iconic(raw)
            || WindowsApi::is_window_cloaked(raw).unwrap_or(false)
        {
            continue;
        }
        let ex_style = unsafe { GetWindowLongPtrW(hwnd, GWL_EXSTYLE) } as u32;
        if ex_style & WS_EX_TOPMOST.0 != 0 {
            continue;
        }
        let Some(rect) = raw_window_rect(raw) else {
            continue;
        };
        let covers = rect.left <= work_area.left
            && rect.top <= work_area.top
            && rect.right >= work_area.left + work_area.right
            && rect.bottom >= work_area.top + work_area.bottom;
        let overlaps = rect.left < work_area.left + work_area.right
            && rect.right > work_area.left
            && rect.top < work_area.top + work_area.bottom
            && rect.bottom > work_area.top;
        if !overlaps {
            continue;
        }
        let mut class = [0u16; 64];
        let len = unsafe { GetClassNameW(hwnd, &mut class) } as usize;
        let class = String::from_utf16_lossy(&class[..len]);
        if class.starts_with("komorebi") {
            continue;
        }
        // Aether: the shell's desktop widgets and dock are windows of their own, smaller than the screen; only
        // full-screen layers were drawn, so every animation hid them (SekaiPop's clock, cards and dock, 2026-12-07).
        // Each one is drawn cut to its own rect (see `render`).
        if (covers && (class == "Progman" || class == "WorkerW")) || is_shell_window(raw) {
            layers.push(raw);
        }
    }
    layers.reverse();
    if layers.is_empty() {
        layers.extend(wallpaper_window(work_area));
    }
    layers
}

/// Registers the desktop layers on the overlay, bottom first, with the desktop rect each is cut from
fn register_desktop(overlay: isize, work_area: Rect) -> Vec<(isize, RECT)> {
    let layers = desktop_layers(work_area);
    let out: Vec<(isize, RECT)> = layers
        .iter()
        .filter_map(|&hwnd| {
            let rect = raw_window_rect(hwnd)?;
            register(overlay, hwnd).map(|id| (id, rect))
        })
        .collect();
    tracing::info!(
        "aether slide: work area {:?}, desktop layers {:?}, registered {}",
        work_area,
        layers.iter().map(|h| format!("{h:X}")).collect::<Vec<_>>(),
        out.len()
    );
    out
}

fn bottom_covering_window(work_area: Rect) -> Option<isize> {
    // Explorer's desktop (Progman / WorkerW) is always the bottom-most, under Aether's own wallpaper window when
    // both run: the overlay then showed the Windows wallpaper on every tile. It is only the answer when nothing
    // else covers the work area (Aether, 2026-11-15).
    let mut found = None;
    let mut explorer_desktop = None;
    let mut current = unsafe { GetTopWindow(None) }.ok();
    while let Some(hwnd) = current {
        current = unsafe { GetWindow(hwnd, GW_HWNDNEXT) }.ok();
        let raw = hwnd.0 as isize;
        // cloaked windows still count as visible: the touch keyboard's hidden full-screen one
        // sits under Aether's wallpaper and was drawn as the wallpaper
        if !WindowsApi::is_window_visible(raw)
            || WindowsApi::is_iconic(raw)
            || WindowsApi::is_window_cloaked(raw).unwrap_or_default()
        {
            continue;
        }

        let mut class = [0u16; 64];
        let len = unsafe { GetClassNameW(hwnd, &mut class) } as usize;
        let class = String::from_utf16_lossy(&class[..len]);
        if class.starts_with("komorebi") {
            continue;
        }

        let Some(rect) = raw_window_rect(raw) else {
            continue;
        };
        let covers = rect.left <= work_area.left
            && rect.top <= work_area.top
            && rect.right >= work_area.left + work_area.right
            && rect.bottom >= work_area.top + work_area.bottom;
        if covers {
            if class == "Progman" || class == "WorkerW" {
                explorer_desktop = Some(raw);
            } else {
                // keep going: the bottom-most one is the wallpaper
                found = Some(raw);
            }
        }
    }

    found.or(explorer_desktop)
}

/// Solves a CSS-style cubic bezier for y at a given x
fn cubic_bezier(curve: [f64; 4], x: f64) -> f64 {
    let [x1, y1, x2, y2] = curve;
    let sample = |a: f64, b: f64, t: f64| {
        3.0 * a * t * (1.0 - t).powi(2) + 3.0 * b * t.powi(2) * (1.0 - t) + t.powi(3)
    };

    // bisection is plenty fast and stable for a handful of thumbnails per frame
    let (mut low, mut high) = (0.0, 1.0);
    let mut t = x;
    for _ in 0..30 {
        let current = sample(x1, x2, t);
        if (current - x).abs() < 1e-5 {
            break;
        }

        if current < x {
            low = t;
        } else {
            high = t;
        }

        t = (low + high) / 2.0;
    }

    sample(y1, y2, t)
}

fn bitmap_info(width: i32, height: i32) -> BITMAPINFO {
    BITMAPINFO {
        bmiHeader: BITMAPINFOHEADER {
            biSize: std::mem::size_of::<BITMAPINFOHEADER>() as u32,
            biWidth: width,
            // top-down
            biHeight: -height,
            biPlanes: 1,
            biBitCount: 32,
            biCompression: BI_RGB.0,
            ..Default::default()
        },
        ..Default::default()
    }
}

/// Box blurs BGRX pixels in place, three passes approximate a gaussian blur
fn box_blur(pixels: &mut [u32], width: usize, height: usize, radius: usize) {
    if radius == 0 || width == 0 || height == 0 {
        return;
    }

    let mut scratch = pixels.to_vec();
    for _ in 0..3 {
        blur_pass(pixels, &mut scratch, width, height, radius, true);
        blur_pass(&scratch, pixels, width, height, radius, false);
    }
}

fn blur_pass(
    source: &[u32],
    target: &mut [u32],
    width: usize,
    height: usize,
    radius: usize,
    horizontal: bool,
) {
    let (lines, length) = if horizontal {
        (height, width)
    } else {
        (width, height)
    };
    let index = |line: usize, i: usize| {
        if horizontal {
            line * width + i
        } else {
            i * width + line
        }
    };

    let window = (radius * 2 + 1) as u32;
    for line in 0..lines {
        let channel = |pixel: u32, shift: u32| (pixel >> shift) & 0xff;
        let mut sums = [0u32; 3];
        for offset in 0..window as usize {
            let i = offset.saturating_sub(radius).min(length - 1);
            let pixel = source[index(line, i)];
            for (c, shift) in [16, 8, 0].into_iter().enumerate() {
                sums[c] += channel(pixel, shift);
            }
        }

        for i in 0..length {
            target[index(line, i)] = 0xff00_0000
                | (sums[0] / window) << 16
                | (sums[1] / window) << 8
                | (sums[2] / window);

            let leaving = source[index(line, i.saturating_sub(radius))];
            let entering = source[index(line, (i + radius + 1).min(length - 1))];
            for (c, shift) in [16, 8, 0].into_iter().enumerate() {
                sums[c] = sums[c] + channel(entering, shift) - channel(leaving, shift);
            }
        }
    }
}

/// Aether: whether the blur snapshot came from Aether's own wallpaper (retaken more often, see `BLUR_MAX_AGE_AETHER`)
static AETHER_WALL_BLUR: AtomicBool = AtomicBool::new(false);

/// Aether: resized windows are drawn from a frozen picture during the animation (`aether:resize_snapshot`)
pub static FREEZE_RESIZE: AtomicBool = AtomicBool::new(true);

/// Aether: the picture of a window about to be resized, cut from one screen copy of the work area (taken on first use),
/// on an off-screen surface. None (the live window is drawn) when it reaches outside the work area or came out black.
fn freeze_window(frame: RECT, wa: Rect, screen: &mut Option<Option<Vec<u32>>>) -> Option<isize> {
    let (w, h) = (frame.right - frame.left, frame.bottom - frame.top);
    let (x0, y0) = (frame.left - wa.left, frame.top - wa.top);
    if w <= 0 || h <= 0 || x0 < 0 || y0 < 0 || x0 + w > wa.right || y0 + h > wa.bottom {
        return None;
    }
    // Aether: only the window's own rect is copied (copying the whole work area cost 40-50 ms before Alt+T /
    // unfloat started); a work area copy already taken for another window is still cut from
    let pixels = match screen.as_ref() {
        Some(Some(all)) => {
            let mut pixels = Vec::with_capacity((w * h) as usize);
            for y in 0..h {
                let row = ((y0 + y) * wa.right + x0) as usize;
                pixels.extend_from_slice(all.get(row..row + w as usize)?);
            }
            pixels
        }
        _ => screen_copy(frame.left, frame.top, w, h)?,
    };
    if mostly_black(&pixels) {
        return None;
    }
    let mut surface = BlurSurface::new()?;
    surface.upload_pixels(w, h, &pixels);
    Some(surface.hwnd)
}
/// Aether's wallpaper is cheap to snapshot (no wallpaper engine has to render), so a changed wallpaper shows up soon
const BLUR_MAX_AGE_AETHER: Duration = Duration::from_secs(60);

/// The virtual screen (all monitors) in desktop coordinates
fn virtual_screen() -> RECT {
    use windows::Win32::UI::WindowsAndMessaging::GetSystemMetrics;
    use windows::Win32::UI::WindowsAndMessaging::SM_CXVIRTUALSCREEN;
    use windows::Win32::UI::WindowsAndMessaging::SM_CYVIRTUALSCREEN;
    use windows::Win32::UI::WindowsAndMessaging::SM_XVIRTUALSCREEN;
    use windows::Win32::UI::WindowsAndMessaging::SM_YVIRTUALSCREEN;
    let (left, top, width, height) = unsafe {
        (
            GetSystemMetrics(SM_XVIRTUALSCREEN),
            GetSystemMetrics(SM_YVIRTUALSCREEN),
            GetSystemMetrics(SM_CXVIRTUALSCREEN),
            GetSystemMetrics(SM_CYVIRTUALSCREEN),
        )
    };
    RECT { left, top, right: left + width, bottom: top + height }
}

/// Aether: the window showing the wallpaper on each monitor and its rect, each window once
fn wallpaper_layers() -> Vec<(isize, RECT)> {
    let mut layers: Vec<(isize, RECT)> = vec![];
    for display in win32_display_data::connected_displays_all().flatten() {
        let area = Rect {
            left: display.size.left,
            top: display.size.top,
            right: display.size.right - display.size.left,
            bottom: display.size.bottom - display.size.top,
        };
        if let Some(hwnd) = wallpaper_window(area)
            && !layers.iter().any(|(h, _)| *h == hwnd)
            && let Some(rect) = raw_window_rect(hwnd)
        {
            layers.push((hwnd, rect));
        }
    }
    layers
}

/// Aether: `walls` plus the shell's own layers over them (desktop widgets, a dock on the bottom layer), bottom to top
/// on each monitor - what a see-through window really has behind it
fn with_shell_layers(walls: &[(isize, RECT)]) -> Vec<(isize, RECT)> {
    if walls.is_empty() {
        return vec![];
    }
    let mut layers: Vec<(isize, RECT)> = walls.to_vec();
    for display in win32_display_data::connected_displays_all().flatten() {
        let area = Rect {
            left: display.size.left,
            top: display.size.top,
            right: display.size.right - display.size.left,
            bottom: display.size.bottom - display.size.top,
        };
        for hwnd in desktop_layers(area) {
            if is_shell_window(hwnd)
                && !layers.iter().any(|(h, _)| *h == hwnd)
                && let Some(rect) = raw_window_rect(hwnd)
            {
                layers.push((hwnd, rect));
            }
        }
    }
    layers
}

/// Draws a see-through layer's picture (premultiplied BGRA) over `dst` at (x, y). A picture with no transparency
/// information (every pixel fully opaque, or fully clear) is left out: drawing it would black out the wallpaper.
#[allow(clippy::too_many_arguments)]
fn blend_layer(dst: &mut [u32], dw: i32, dh: i32, src: &[u32], sw: i32, sh: i32, x: i32, y: i32) -> bool {
    let (mut clear, mut opaque) = (0usize, 0usize);
    for p in src {
        match p >> 24 {
            0 => clear += 1,
            255 => opaque += 1,
            _ => {}
        }
    }
    if clear == src.len() {
        return false;
    }
    // PrintWindow hands back quickshell's layers (DirectComposition) with the alpha forced to 255: their
    // transparent area is premultiplied black. Rebuild an alpha from the colour then (premultiplied colour is
    // never above its alpha, so max(r, g, b) is the least it can be): black is see-through, the dock and
    // clock keep soft edges, and the patch is blurred afterwards anyway. A layer with no black at all really
    // is opaque.
    let keyed = opaque == src.len() && src.iter().any(|p| p & 0x00ff_ffff == 0);
    if opaque == src.len() && !keyed {
        return false;
    }
    for row in 0..sh {
        let ty = y + row;
        if ty < 0 || ty >= dh {
            continue;
        }
        for col in 0..sw {
            let tx = x + col;
            if tx < 0 || tx >= dw {
                continue;
            }
            let s = src[(row * sw + col) as usize];
            let a = if keyed { ((s >> 16) & 0xff).max((s >> 8) & 0xff).max(s & 0xff) } else { s >> 24 };
            if a == 0 {
                continue;
            }
            let d = &mut dst[(ty * dw + tx) as usize];
            if a == 255 {
                *d = s | 0xff00_0000;
                continue;
            }
            let inv = 255 - a;
            let ch = |shift: u32| (((s >> shift) & 0xff) + (((*d >> shift) & 0xff) * inv + 127) / 255).min(255);
            *d = 0xff00_0000 | ch(16) << 16 | ch(8) << 8 | ch(0);
        }
    }
    true
}

/// A blurred, shrunk snapshot of the desktop window, taken on a thread of its own since
/// PrintWindow waits on explorer
struct BlurSnapshot {
    desktop: RECT,
    /// Aether: the wallpaper windows it was taken from, and its mean brightness - a snapshot taken while a rice
    /// was switching (old wallpaper gone, new one not drawn yet) came out black and stayed for a minute (2026-12-07)
    walls: Vec<isize>,
    mean: u64,
    width: i32,
    height: i32,
    pixels: Vec<u32>,
}

impl BlurSnapshot {
    fn capture(radius: u32) -> Option<Self> {
        // Aether: the wallpaper really on screen per monitor - Aether's own wallpaper window when it draws one,
        // Explorer's desktop otherwise. Only Explorer's desktop was used, so under Aether's wallpaper the backdrop
        // was turned off and glass windows (alacritty's blur) went see-through while moving (2026-11-29).
        let walls = wallpaper_layers();
        let aether_wall = walls.iter().any(|(hwnd, _)| !explorer_wallpaper_shown(Some(*hwnd)));
        AETHER_WALL_BLUR.store(aether_wall, Ordering::SeqCst);
        // Aether: the shell's widget and dock layers over the wallpaper too, as see-through windows show them once
        // live - a backdrop of the bare wallpaper made the dock and clock blink out behind glass windows for every
        // window animation (SekaiPop, 2026-12-07)
        let layers = with_shell_layers(&walls);
        let desktop = if layers.is_empty() {
            raw_window_rect(desktop_window()?)?
        } else {
            virtual_screen()
        };
        let (width, height) = (desktop.right - desktop.left, desktop.bottom - desktop.top);
        let (small_w, small_h) = (
            (width / BLUR_DOWNSCALE).max(1),
            (height / BLUR_DOWNSCALE).max(1),
        );

        let mut pixels = vec![0u32; (small_w * small_h) as usize];

        unsafe {
            let screen = GetDC(None);
            let full_dc = CreateCompatibleDC(Some(screen));
            let small_dc = CreateCompatibleDC(Some(screen));
            let mut full_bits = std::ptr::null_mut();
            let mut small_bits = std::ptr::null_mut();

            let full = CreateDIBSection(
                Some(full_dc),
                &bitmap_info(width, height),
                DIB_RGB_COLORS,
                &mut full_bits,
                None,
                0,
            );
            let small = CreateDIBSection(
                Some(small_dc),
                &bitmap_info(small_w, small_h),
                DIB_RGB_COLORS,
                &mut small_bits,
                None,
                0,
            );

            if let (Ok(full), Ok(small)) = (&full, &small) {
                let previous_full = SelectObject(full_dc, (*full).into());
                let previous_small = SelectObject(small_dc, (*small).into());

                if layers.is_empty() {
                    if let Some(desktop_hwnd) = desktop_window() {
                        let _ = PrintWindow(HWND(desktop_hwnd as _), full_dc, PW_RENDERFULLCONTENT);
                    }
                }
                for (hwnd, rect) in &layers {
                    let (w, h) = (rect.right - rect.left, rect.bottom - rect.top);
                    if w <= 0 || h <= 0 {
                        continue;
                    }
                    let layer_dc = CreateCompatibleDC(Some(screen));
                    let mut layer_bits = std::ptr::null_mut();
                    if let Ok(bitmap) = CreateDIBSection(Some(layer_dc), &bitmap_info(w, h), DIB_RGB_COLORS, &mut layer_bits, None, 0) {
                        let previous = SelectObject(layer_dc, bitmap.into());
                        if PrintWindow(HWND(*hwnd as _), layer_dc, PW_RENDERFULLCONTENT).as_bool() {
                            if walls.iter().any(|(h, _)| h == hwnd) {
                                let _ = BitBlt(full_dc, rect.left - desktop.left, rect.top - desktop.top, w, h, Some(layer_dc), 0, 0, SRCCOPY);
                            } else {
                                let _ = GdiFlush();
                                let src = std::slice::from_raw_parts(layer_bits.cast::<u32>(), (w * h) as usize);
                                let dst = std::slice::from_raw_parts_mut(full_bits.cast::<u32>(), (width * height) as usize);
                                blend_layer(dst, width, height, src, w, h, rect.left - desktop.left, rect.top - desktop.top);
                            }
                        }
                        SelectObject(layer_dc, previous);
                        let _ = DeleteObject(bitmap.into());
                    }
                    let _ = DeleteDC(layer_dc);
                }
                SetStretchBltMode(small_dc, HALFTONE);
                let _ = SetBrushOrgEx(small_dc, 0, 0, None);
                let _ = StretchBlt(
                    small_dc,
                    0,
                    0,
                    small_w,
                    small_h,
                    Some(full_dc),
                    0,
                    0,
                    width,
                    height,
                    SRCCOPY,
                );

                std::ptr::copy_nonoverlapping(
                    small_bits.cast::<u32>(),
                    pixels.as_mut_ptr(),
                    pixels.len(),
                );

                SelectObject(full_dc, previous_full);
                SelectObject(small_dc, previous_small);
            }

            if let Ok(full) = full {
                let _ = DeleteObject(full.into());
            }
            if let Ok(small) = small {
                let _ = DeleteObject(small.into());
            }
            let _ = DeleteDC(full_dc);
            let _ = DeleteDC(small_dc);
            ReleaseDC(None, screen);
        }

        let snapshot_mean = {
            let n = pixels.len().max(1) as u64;
            let mean: u64 = pixels.iter().map(|p| u64::from(((p >> 16) & 0xff) + ((p >> 8) & 0xff) + (p & 0xff)) / 3).sum::<u64>() / n;
            let ids: Vec<String> = layers.iter().map(|(h, r)| format!("{h:X}@{},{},{},{}", r.left, r.top, r.right, r.bottom)).collect();
            tracing::debug!("aether blur snapshot: layers {ids:?}, desktop {},{},{},{}, mean {mean}", desktop.left, desktop.top, desktop.right, desktop.bottom);
            mean
        };

        // three box blur passes of radius r make a gaussian with sigma^2 = ((2r+1)^2 - 1) / 4
        let sigma = f64::from(radius) / f64::from(BLUR_DOWNSCALE);
        let box_radius = (((4.0 * sigma * sigma + 1.0).sqrt() - 1.0) / 2.0).round().max(1.0);
        box_blur(
            &mut pixels,
            small_w as usize,
            small_h as usize,
            box_radius as usize,
        );

        Some(Self {
            desktop,
            walls: walls.iter().map(|(h, _)| *h).collect(),
            mean: snapshot_mean,
            width: small_w,
            height: small_h,
            pixels,
        })
    }

    /// The blurred wallpaper as seen through an acrylic backdrop (its luminosity and tint)
    fn tinted(&self, gain: [f64; 3], offset: [f64; 3]) -> Vec<u32> {
        self.pixels
            .iter()
            .map(|pixel| {
                let channel = |shift: u32, c: usize| {
                    let value = f64::from((*pixel >> shift) & 0xff);
                    ((value * gain[c] + offset[c]).round().clamp(0.0, 255.0)) as u32
                };
                0xff00_0000 | channel(16, 0) << 16 | channel(8, 1) << 8 | channel(0, 2)
            })
            .collect()
    }
}

/// The blur surfaces standing in for acrylic backdrops: the default one and one per profile
#[derive(Default)]
struct Backdrops {
    default: Option<BlurSurface>,
    profiles: Vec<(String, BlurSurface)>,
    /// The profiles the surfaces were made with, to remake them when the config changes
    made_with: Vec<BackdropProfile>,
}

impl Backdrops {
    fn remake(&mut self, snapshot: &BlurSnapshot, profiles: &[BackdropProfile]) {
        let mut surfaces = std::mem::take(&mut self.profiles)
            .into_iter()
            .map(|(_, surface)| surface)
            .collect::<Vec<_>>();

        if self.default.is_none() {
            self.default = BlurSurface::new();
        }
        if let Some(surface) = &mut self.default {
            surface.upload(snapshot, &snapshot.tinted(ACRYLIC_GAIN, ACRYLIC_OFFSET));
        }

        for profile in profiles {
            if let Some(mut surface) = surfaces.pop().or_else(BlurSurface::new) {
                surface.upload(snapshot, &snapshot.tinted(profile.gain, profile.offset));
                self.profiles.push((profile.exe.to_lowercase(), surface));
            }
        }

        for surface in surfaces {
            unsafe {
                let _ = DestroyWindow(HWND(surface.hwnd as _));
            }
        }

        self.made_with = profiles.to_vec();
    }

    fn ready(&self) -> Option<&BlurSurface> {
        self.default.as_ref().filter(|blur| blur.width > 0)
    }

    /// The backdrop surface for a window, by its executable
    fn for_window(&self, hwnd: isize) -> Option<&BlurSurface> {
        let default = self.ready()?;
        if self.profiles.is_empty() {
            return Some(default);
        }

        let exe = crate::window::Window::from(hwnd).exe().unwrap_or_default().to_lowercase();
        Some(
            self.profiles
                .iter()
                .find(|(profile, _)| *profile == exe)
                .map_or(default, |(_, surface)| surface),
        )
    }

    fn ensure_restored(&self) {
        for surface in self.default.iter().chain(self.profiles.iter().map(|(_, s)| s)) {
            surface.ensure_restored();
        }
    }
}

/// An off-screen layered window holding a bitmap (the blur snapshot or a focus border),
/// used as a thumbnail source
struct BlurSurface {
    hwnd: isize,
    desktop: RECT,
    width: i32,
    height: i32,
    taken: Instant,
}

impl BlurSurface {
    fn new() -> Option<Self> {
        let class_name = w!("komorebi-workspace-animation-blur");
        let h_module = WindowsApi::module_handle_w().ok()?;
        let window_class = WNDCLASSW {
            hInstance: h_module.into(),
            lpszClassName: class_name,
            lpfnWndProc: Some(surface_callback),
            ..Default::default()
        };
        let _ = WindowsApi::register_class_w(&window_class);

        let hwnd = unsafe {
            CreateWindowExW(
                WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE | WS_EX_LAYERED,
                class_name,
                class_name,
                WS_POPUP,
                OFFSCREEN,
                OFFSCREEN,
                1,
                1,
                None,
                None,
                Some(h_module.into()),
                None,
            )
        }
        .ok()?;

        Some(Self {
            hwnd: hwnd.0 as isize,
            desktop: RECT::default(),
            width: 0,
            height: 0,
            taken: Instant::now(),
        })
    }

    /// A minimised source gives an empty thumbnail, so restore it if something minimised it
    fn ensure_restored(&self) {
        unsafe {
            if IsIconic(HWND(self.hwnd as _)).as_bool() {
                let _ = ShowWindow(HWND(self.hwnd as _), SW_SHOWNOACTIVATE);
            }
        }
    }

    fn upload(&mut self, snapshot: &BlurSnapshot, pixels: &[u32]) {
        self.upload_pixels(snapshot.width, snapshot.height, pixels);
        self.desktop = snapshot.desktop;
        self.taken = Instant::now();
    }

    /// Uploads premultiplied BGRA pixels
    fn upload_pixels(&mut self, width: i32, height: i32, pixels: &[u32]) {
        if width <= 0 || height <= 0 || pixels.len() != (width * height) as usize {
            return;
        }

        unsafe {
            let screen = GetDC(None);
            let memory = CreateCompatibleDC(Some(screen));
            let mut bits = std::ptr::null_mut();
            if let Ok(bitmap) = CreateDIBSection(
                Some(memory),
                &bitmap_info(width, height),
                DIB_RGB_COLORS,
                &mut bits,
                None,
                0,
            ) {
                std::ptr::copy_nonoverlapping(pixels.as_ptr(), bits.cast::<u32>(), pixels.len());
                let previous = SelectObject(memory, bitmap.into());
                let blend = BLENDFUNCTION {
                    BlendOp: AC_SRC_OVER as u8,
                    BlendFlags: 0,
                    SourceConstantAlpha: 255,
                    AlphaFormat: AC_SRC_ALPHA as u8,
                };

                let _ = UpdateLayeredWindow(
                    HWND(self.hwnd as _),
                    Some(screen),
                    Some(&POINT {
                        x: OFFSCREEN,
                        y: OFFSCREEN,
                    }),
                    Some(&SIZE {
                        cx: width,
                        cy: height,
                    }),
                    Some(memory),
                    Some(&POINT { x: 0, y: 0 }),
                    COLORREF(0),
                    Some(&blend),
                    ULW_ALPHA,
                );

                SelectObject(memory, previous);
                let _ = DeleteObject(bitmap.into());
                let _ = ShowWindow(HWND(self.hwnd as _), SW_SHOWNOACTIVATE);
            }
            let _ = DeleteDC(memory);
            ReleaseDC(None, screen);
        }

        self.width = width;
        self.height = height;
    }
}

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq)]
#[cfg_attr(feature = "schemars", derive(schemars::JsonSchema))]
/// A focus border drawn around the focused window while a workspace switch animates, so that
/// the focus highlight (eg. from komorebi or tacky-borders) doesn't disappear and pop back in
pub struct WorkspaceAnimationBorder {
    /// Border width in pixels (default: 3)
    #[serde(skip_serializing_if = "Option::is_none")]
    pub width: Option<f64>,
    /// Border offset from the window edge in pixels, negative values move it inwards (default: -1)
    #[serde(skip_serializing_if = "Option::is_none")]
    pub offset: Option<f64>,
    /// Corner radius of the window in pixels (default: 8)
    #[serde(skip_serializing_if = "Option::is_none")]
    pub radius: Option<f64>,
    /// Border colour as #RRGGBB or #RRGGBBAA (default: #FFFFFFFF)
    #[serde(skip_serializing_if = "Option::is_none")]
    pub colour: Option<String>,
}

fn parse_colour(colour: &str) -> (u8, u8, u8, u8) {
    let hex = colour.trim_start_matches('#');
    let channel = |idx: usize| {
        hex.get(idx..idx + 2)
            .and_then(|c| u8::from_str_radix(c, 16).ok())
    };

    match hex.len() {
        6 | 8 => (
            channel(0).unwrap_or(255),
            channel(2).unwrap_or(255),
            channel(4).unwrap_or(255),
            channel(6).unwrap_or(255),
        ),
        _ => (255, 255, 255, 255),
    }
}

/// Like tacky-borders, the outer edge of the border sits (width + offset) pixels outside of
/// the visible frame of the window
fn border_expansion(border: &WorkspaceAnimationBorder) -> i32 {
    (border.width.unwrap_or(3.0) + border.offset.unwrap_or(-1.0)).round().max(0.0) as i32
}

/// The border bitmap is drawn for a square frame of this size and sliced like the shadows
const BORDER_FRAME: i32 = 96;

/// The focus border bitmap and the config it was drawn for
struct BorderSurface {
    surface: BlurSurface,
    config: WorkspaceAnimationBorder,
}

impl BorderSurface {
    fn new(config: &WorkspaceAnimationBorder) -> Option<Self> {
        let mut surface = BlurSurface::new()?;
        let size = BORDER_FRAME + border_expansion(config) * 2;
        surface.upload_pixels(size, size, &render_border(size, size, config));
        Some(Self {
            surface,
            config: config.clone(),
        })
    }

    /// How far the stroke reaches into the window frame
    fn inner(&self) -> i32 {
        (self.config.width.unwrap_or(3.0).ceil() as i32 + 1 - border_expansion(&self.config)).max(0)
    }

    fn register(&self, overlay: isize) -> Vec<isize> {
        self.surface.ensure_restored();
        (0..8).filter_map(|_| register(overlay, self.surface.hwnd)).collect()
    }

    fn destroy(self) {
        unsafe {
            let _ = DestroyWindow(HWND(self.surface.hwnd as _));
        }
    }
}

/// Rasterises an anti-aliased rounded rectangle outline, whose outer edge is the edge of
/// the bitmap, into premultiplied BGRA pixels
fn render_border(width: i32, height: i32, border: &WorkspaceAnimationBorder) -> Vec<u32> {
    let stroke = border.width.unwrap_or(3.0).max(0.5);
    let radius = (border.radius.unwrap_or(8.0) + f64::from(border_expansion(border))).max(0.0);
    let (r, g, b, a) = parse_colour(border.colour.as_deref().unwrap_or("#FFFFFFFF"));

    let (w, h) = (f64::from(width), f64::from(height));
    let (half_w, half_h) = (w / 2.0, h / 2.0);
    let mut pixels = vec![0u32; (width * height) as usize];

    // pixels further than this from every edge can't be touched by the stroke
    let reach = (stroke + radius + 1.0).ceil() as i32;

    for y in 0..height {
        let near_y = y < reach || y >= height - reach;
        for x in 0..width {
            if !near_y && x >= reach && x < width - reach {
                continue;
            }

            let px = (f64::from(x) + 0.5 - half_w).abs() - (half_w - radius);
            let py = (f64::from(y) + 0.5 - half_h).abs() - (half_h - radius);
            let distance = px.max(0.0).hypot(py.max(0.0)) + px.max(py).min(0.0) - radius;

            let coverage =
                (0.5 - distance).clamp(0.0, 1.0) * (0.5 + distance + stroke).clamp(0.0, 1.0);

            if coverage > 0.0 {
                let alpha = coverage * f64::from(a) / 255.0;
                let premultiply = |c: u8| (f64::from(c) * alpha).round() as u32;
                pixels[(y * width + x) as usize] = ((alpha * 255.0).round() as u32) << 24
                    | premultiply(r) << 16
                    | premultiply(g) << 8
                    | premultiply(b);
            }
        }
    }

    pixels
}

/// Normal cumulative distribution function (Abramowitz & Stegun 7.1.26 for erf)
fn normal_cdf(x: f64) -> f64 {
    let z = x.abs() / std::f64::consts::SQRT_2;
    let t = 1.0 / (1.0 + 0.327_591_1 * z);
    let poly = t
        * (0.254_829_592
            + t * (-0.284_496_736 + t * (1.421_413_741 + t * (-1.453_152_027 + t * 1.061_405_429))));
    let erf = 1.0 - poly * (-z * z).exp();
    if x >= 0.0 {
        0.5 * (1.0 + erf)
    } else {
        0.5 * (1.0 - erf)
    }
}

/// Rasterises the drop shadow of a `SHADOW_FRAME` square window frame into premultiplied BGRA
/// pixels, with the frame `SHADOW_MARGIN` pixels in from every edge. A gaussian-blurred
/// rectangle is separable, so each layer is the product of two 1D profiles. Like DWM, nothing
/// is drawn underneath the window itself.
fn render_shadow(radius: f64, focused: bool) -> Vec<u32> {
    let size = SHADOW_FRAME + SHADOW_MARGIN * 2;
    let (margin, frame) = (f64::from(SHADOW_MARGIN), f64::from(SHADOW_FRAME));

    let profile = |start: f64, end: f64, sigma: f64| -> Vec<f64> {
        (0..size)
            .map(|i| {
                let p = f64::from(i) + 0.5;
                normal_cdf((p - start) / sigma) - normal_cdf((p - end) / sigma)
            })
            .collect()
    };

    let layers = SHADOW_LAYERS
        .iter()
        .map(|layer| {
            (
                profile(margin, margin + frame, layer.sigma),
                profile(margin + layer.offset_y, margin + layer.offset_y + frame, layer.sigma),
                layer.opacity * if focused { 1.0 } else { layer.unfocused },
            )
        })
        .collect::<Vec<_>>();

    let half = frame / 2.0;
    let centre = margin + half;
    let mut pixels = vec![0u32; (size * size) as usize];

    for y in 0..size {
        for x in 0..size {
            // signed distance to the rounded window frame; the shadow fades out at its edge
            let px = (f64::from(x) + 0.5 - centre).abs() - (half - radius);
            let py = (f64::from(y) + 0.5 - centre).abs() - (half - radius);
            let distance = px.max(0.0).hypot(py.max(0.0)) + px.max(py).min(0.0) - radius;
            let outside = (distance + 0.5).clamp(0.0, 1.0);
            if outside == 0.0 {
                continue;
            }

            let alpha = layers
                .iter()
                .map(|(xs, ys, opacity)| opacity * xs[x as usize] * ys[y as usize])
                .sum::<f64>()
                .min(1.0)
                * outside;
            pixels[(y * size + x) as usize] = ((alpha * 255.0 + 0.5) as u32) << 24;
        }
    }

    pixels
}

/// The eight slices (source in the bitmap, destination) which draw a bitmap made for a square
/// frame of `size` with `margin` pixels around it (a shadow or a border) around a window frame
/// of any size at `frame`. Edges are stretched from a strip in the middle of the bitmap's edges
/// and reach `inner` pixels into the frame; the middle slice is never drawn.
fn nine_slices(frame: RECT, margin: i32, size: i32, inner: i32) -> [(RECT, RECT); 8] {
    let (m, f) = (margin, size);
    let half = f / 2;
    let inner = inner.clamp(0, half);
    let (width, height) = (frame.right - frame.left, frame.bottom - frame.top);
    // how far the corners reach into the frame; small frames get cut down corners
    let cx = half.min(width / 2).max(0);
    let cy = half.min(height / 2).max(0);
    let (l, t, r, b) = (frame.left, frame.top, frame.right, frame.bottom);
    let rect = |left, top, right, bottom| RECT {
        left,
        top,
        right,
        bottom,
    };

    [
        // corners
        (rect(0, 0, m + cx, m + cy), rect(l - m, t - m, l + cx, t + cy)),
        (rect(m + f - cx, 0, 2 * m + f, m + cy), rect(r - cx, t - m, r + m, t + cy)),
        (rect(0, m + f - cy, m + cx, 2 * m + f), rect(l - m, b - cy, l + cx, b + m)),
        (
            rect(m + f - cx, m + f - cy, 2 * m + f, 2 * m + f),
            rect(r - cx, b - cy, r + m, b + m),
        ),
        // edges
        (
            rect(m + half - 1, 0, m + half + 1, m + inner),
            rect(l + cx, t - m, r - cx, t + inner),
        ),
        (
            rect(m + half - 1, m + f - inner, m + half + 1, 2 * m + f),
            rect(l + cx, b - inner, r - cx, b + m),
        ),
        (
            rect(0, m + half - 1, m + inner, m + half + 1),
            rect(l - m, t + cy, l + inner, b - cy),
        ),
        (
            rect(m + f - inner, m + half - 1, 2 * m + f, m + half + 1),
            rect(r - inner, t + cy, r + m, b - cy),
        ),
    ]
}

/// How strong the shadows are at some progress of an animation which started with them at `from`
fn shadow_level(from: f64, progress: f64) -> f64 {
    // The drawn shadow only fades out. Fading it back in made the screen darken over the last
    // frames and then snap brighter when the overlay went away, because the real windows'
    // shadows are much lighter than the drawn one (user-visible "dimming" at the end of a slide).
    let _ = SHADOW_FADE_IN_FROM;
    from * (1.0 - smoothstep(progress / SHADOW_FADE_OUT_UNTIL))
}

fn unregister_all(shadow: &[isize], blur_patch: Option<isize>) {
    for id in shadow.iter().copied().chain(blur_patch) {
        let _ = unsafe { DwmUnregisterThumbnail(id) };
    }
}

/// Registers the eight slices of a window's drop shadow
fn register_shadow(overlay: isize, shadow: Option<&ShadowSurfaces>, focused: bool) -> Vec<isize> {
    shadow
        .map(|shadow| {
            let surface = if focused { &shadow.focused } else { &shadow.unfocused };
            (0..8).filter_map(|_| register(overlay, surface.hwnd)).collect()
        })
        .unwrap_or_default()
}

/// The shadow bitmaps of focused and unfocused windows, and the corner radius they were drawn for
struct ShadowSurfaces {
    focused: BlurSurface,
    unfocused: BlurSurface,
    radius: f64,
}

impl ShadowSurfaces {
    fn new(radius: f64) -> Option<Self> {
        let size = SHADOW_FRAME + SHADOW_MARGIN * 2;
        let mut focused = BlurSurface::new()?;
        let mut unfocused = BlurSurface::new()?;
        focused.upload_pixels(size, size, &render_shadow(radius, true));
        unfocused.upload_pixels(size, size, &render_shadow(radius, false));
        Some(Self {
            focused,
            unfocused,
            radius,
        })
    }

    fn ensure_restored(&self) {
        self.focused.ensure_restored();
        self.unfocused.ensure_restored();
    }

    fn destroy(self) {
        for surface in [self.focused, self.unfocused] {
            unsafe {
                let _ = DestroyWindow(HWND(surface.hwnd as _));
            }
        }
    }
}

impl Animation {
    fn start(
        command: &Command,
        overlay: isize,
        backdrops: &Backdrops,
        shadow: Option<&ShadowSurfaces>,
        shadow_from: f64,
        border: Option<&BorderSurface>,
    ) -> Self {
        let c0 = Instant::now();
        let config = CONFIG.lock().clone();
        let duration = config.duration.unwrap_or_else(|| {
            ANIMATION_DURATION_PER_ANIMATION
                .lock()
                .get(&AnimationPrefix::Workspace)
                .copied()
                .unwrap_or_else(|| ANIMATION_DURATION_GLOBAL.load(Ordering::SeqCst))
        });

        let wa = command.work_area;
        unsafe {
            let _ = SetWindowPos(
                HWND(overlay as _),
                Some(overlay_insert_after(overlay)),
                wa.left,
                wa.top,
                wa.right,
                wa.bottom,
                SWP_NOACTIVATE,
            );
        }

        let wallpaper_hwnd = wallpaper_window(wa);
        let _explorer_wall = explorer_wallpaper_shown(wallpaper_hwnd);
        let wallpaper = register_desktop(overlay, wa);
        let c1 = Instant::now();

        let mut outgoing = command.outgoing.clone();
        let mut incoming = command.incoming.clone();
        sort_bottom_to_top(&mut outgoing);
        sort_bottom_to_top(&mut incoming);

        let fades = !matches!(
            config.kind.unwrap_or_default(),
            WorkspaceAnimationKind::Slide | WorkspaceAnimationKind::SlideVertical
        );
        let blur = backdrops
            .ready()
            .filter(|_| config.backdrop_blur.unwrap_or(true) && !fades && wallpaper_hwnd.is_some());
        if blur.is_some() {
            backdrops.ensure_restored();
        }
        let shadow = shadow.filter(|_| !fades);
        if let Some(shadow) = shadow {
            shadow.ensure_restored();
        }

        let mut thumbnails = vec![];
        for (hwnds, is_incoming) in [(outgoing, false), (incoming, true)] {
            for hwnd in hwnds {
                // registration order is drawing order, so each window's shadow and blur patch
                // go right underneath it
                let framed = has_system_frame(hwnd);
                let excluded = capture_excluded(hwnd);
                let focused = command.focused[usize::from(is_incoming)] == Some(hwnd);
                let shadow_ids = register_shadow(overlay, shadow.filter(|_| framed), focused);
                let blur_patch = blur
                    .filter(|_| framed || excluded)
                    .and_then(|_| backdrops.for_window(hwnd))
                    .and_then(|blur| register(overlay, blur.hwnd));
                if let Some(id) = register(overlay, hwnd) {
                    if excluded {
                        CAPTURE_EXCLUDED_IDS.lock().insert(id);
                    }
                    // Aether: anchored where the window really lives when it is parked off-screen (see
                    // `drawn_rect`); asking for its live rect on every frame of the slide cost a stall of
                    // 100-500 ms whenever a window was slow to answer, so it is asked exactly once here.
                    let start_rect = drawn_rect(hwnd).unwrap_or_default();
                    thumbnails.push(Thumbnail {
                        id,
                        hwnd,
                        blur_patch,
                        incoming: is_incoming,
                        start_rect,
                        current: start_rect,
                        placed_from: start_rect,
                        target: None,
                        layout: None,
                        shadow: shadow_ids,
                        open: None,
                        frozen: None,
                    });
                } else {
                    unregister_all(&shadow_ids, blur_patch);
                }
            }
        }

        // borders are registered last so that they are drawn on top of every window
        let mut borders = vec![];
        if let Some(border) = border {
            for (incoming, focused) in [(false, command.focused[0]), (true, command.focused[1])] {
                if focused.is_some_and(|f| thumbnails.iter().any(|t| t.hwnd == f)) {
                    borders.push((border.register(overlay), incoming));
                }
            }
        }

        let mut animation = Self {
            overlay,
            work_area: wa,
            wallpaper,
            thumbnails,
            borders,
            border_geometry: border.map_or((0, 0), |b| (b.inner(), border_expansion(&b.config))),
            blur: blur.map(|blur| (blur.desktop, blur.width, blur.height)),
            forward: command.forward,
            kind: workspace_direction().unwrap_or_else(|| config.kind.unwrap_or_default()),
            started: Instant::now(),
            duration: Duration::from_millis(duration.max(1)),
            focused: command.focused,
            windows: false,
            placed: None,
            shadow_from,
            shadow_level: shadow_from,
            ghosts: vec![],
        };

        let c2 = Instant::now();
        animation.render(0.0);
        let c3 = Instant::now();
        // Aether black-frame: the overlay paints its own background black, and DWM can composite it for a frame
        // or two before the thumbnails it was just handed, which shows up as a black rectangle over the desktop.
        // The thumbnails are registered by now, so wait for that composition to land before the overlay is made
        // visible - and never show an overlay that would only be its black background.
        if animation.thumbnails.is_empty() {
            return animation;
        }
        if !overlay_shown(overlay) {
            let _ = unsafe { DwmFlush() };
        }
        animation.started = Instant::now();
        let c4 = Instant::now();
        show_overlay(overlay);
        tracing::info!("anim stats: start detail: overlay+wallpaper {} ms, thumbnails {} ms, render {} ms, flush {} ms, show {} ms", (c1 - c0).as_millis(), (c2 - c1).as_millis(), (c3 - c2).as_millis(), (c4 - c3).as_millis(), c4.elapsed().as_millis());
        animation
    }

    /// Starts moving and resizing windows in place. Windows which were still animating on
    /// `previous` continue from where they are drawn, so rapid changes chain smoothly.
    fn start_windows(
        command: &WindowsCommand,
        overlay: isize,
        backdrops: &Backdrops,
        shadow: Option<&ShadowSurfaces>,
        border: Option<&BorderSurface>,
        previous: Option<&Animation>,
    ) -> Self {
        let config = WINDOW_CONFIG.lock().clone().unwrap_or_default();
        let duration = config.duration.unwrap_or_else(|| {
            ANIMATION_DURATION_PER_ANIMATION
                .lock()
                .get(&AnimationPrefix::Movement)
                .copied()
                .unwrap_or_else(|| ANIMATION_DURATION_GLOBAL.load(Ordering::SeqCst))
        });

        let wa = command.work_area;
        unsafe {
            let _ = SetWindowPos(
                HWND(overlay as _),
                Some(overlay_insert_after(overlay)),
                wa.left,
                wa.top,
                wa.right,
                wa.bottom,
                SWP_NOACTIVATE,
            );
        }

        let wallpaper_hwnd = wallpaper_window(wa);
        let _explorer_wall = explorer_wallpaper_shown(wallpaper_hwnd);
        let wallpaper = register_desktop(overlay, wa);

        // Aether: snapshots of closed windows carried over from the previous animation go right above the wallpaper,
        // under every window: the neighbours stretch over the space while it shrinks away underneath them (the
        // opening animation played backwards). Thumbnails stack in the order they are registered.
        let neighbours: Vec<(isize, RECT, RECT)> = command
            .windows
            .iter()
            .filter(|w| !is_closing(w.hwnd))
            .filter_map(|w| {
                let (layout, _) = w.layout?;
                let start = previous
                    .and_then(|p| p.thumbnails.iter().find(|t| t.hwnd == w.hwnd))
                    .map_or(w.frame, |t| t.current);
                Some((w.hwnd, start, rect_of(&layout)))
            })
            .collect();
        let all_moves: Vec<(RECT, RECT)> = neighbours.iter().map(|(_, a, b)| (*a, *b)).collect();
        let close = close_duration();
        // Aether: a genie goes into the dock over everything (registered after the windows, below), not under them
        let genie = |g: &GhostThumb| ghost_rule(g.surface).0 == Some(PopStyle::Genie);
        let mut ghosts: Vec<GhostThumb> = previous
            .map(|p| {
                p.ghosts
                    .iter()
                    .filter(|g| g.started.elapsed() < close)
                    .filter(|g| !genie(g))
                    .filter_map(|g| {
                        register(overlay, g.surface).map(|id| GhostThumb {
                            id,
                            surface: g.surface,
                            rect: g.rect,
                            started: g.started,
                            under: true,
                            end: if ghost_rule(g.surface).0.is_some() {
                                None
                            } else {
                                g.end.or_else(|| doors_close(g.rect, &all_moves))
                            },
                        })
                    })
                    .collect()
            })
            .unwrap_or_default();

        // Aether: a window being closed with a close animation is drawn by its snapshot, not live
        let mut hwnds = command
            .windows
            .iter()
            .map(|window| window.hwnd)
            .filter(|hwnd| !is_closing(*hwnd))
            .collect::<Vec<_>>();
        sort_bottom_to_top(&mut hwnds);

        // Aether: windows komorebi just started managing open with their own animation, underneath the others,
        // so the windows making room for them slide over them while they grow in (the niri / Hyprland look)
        let area = RECT { left: wa.left, top: wa.top, right: wa.left + wa.right, bottom: wa.top + wa.bottom };
        let opening = {
            let mut new = NEW_WINDOWS.lock();
            new.retain(|_, at| at.elapsed() < Duration::from_secs(3));
            let style = open_style();
            hwnds
                .iter()
                .filter_map(|hwnd| {
                    let carried = previous
                        .and_then(|p| p.thumbnails.iter().find(|t| t.hwnd == *hwnd))
                        .and_then(|t| t.open);
                    if carried.is_some() {
                        return carried.map(|open| (*hwnd, open));
                    }
                    let placed = command.windows.iter().any(|w| w.hwnd == *hwnd && w.layout.is_some());
                    let style = open_rule(*hwnd).0.unwrap_or(style);
                    (placed && style != PopStyle::None && new.remove(hwnd).is_some())
                        .then(|| (*hwnd, (style, Instant::now())))
                })
                .collect::<HashMap<isize, (PopStyle, Instant)>>()
        };
        hwnds.sort_by_key(|hwnd| !opening.contains_key(hwnd));

        let blur = backdrops
            .ready()
            .filter(|_| CONFIG.lock().backdrop_blur.unwrap_or(true) && wallpaper_hwnd.is_some());
        if blur.is_some() {
            backdrops.ensure_restored();
        }
        if let Some(shadow) = shadow {
            shadow.ensure_restored();
        }

        // one copy of the screen under the work area, cut into the pictures of the windows being resized
        let mut screen: Option<Option<Vec<u32>>> = None;
        let mut thumbnails = vec![];
        for hwnd in hwnds {
            let Some(window) = command.windows.iter().find(|window| window.hwnd == hwnd) else {
                continue;
            };
            let mut open = opening.get(&hwnd).copied();
            let doors = open.filter(|_| open_rule(hwnd).0.is_none() && previous.is_none_or(|p| !p.thumbnails.iter().any(|t| t.hwnd == hwnd))).and_then(|_| {
                let (layout, _) = window.layout?;
                let moves: Vec<(RECT, RECT)> = neighbours
                    .iter()
                    .filter(|(h, _, _)| *h != hwnd && !opening.contains_key(h))
                    .map(|(_, a, b)| (*a, *b))
                    .collect();
                doors_open(rect_of(&layout), &moves)
            });
            if doors.is_some() {
                open = None;
            }
            let start_rect = doors.unwrap_or_else(|| previous
                .and_then(|previous| previous.thumbnails.iter().find(|t| t.hwnd == hwnd))
                .map(|thumbnail| thumbnail.current)
                .or_else(|| {
                    // a new window starts away (eg. shrunk to 85% for popin) from where it is laid out
                    let (style, _) = open?;
                    let (layout, _) = window.layout?;
                    let target = RECT {
                        left: layout.left,
                        top: layout.top,
                        right: layout.left + layout.right,
                        bottom: layout.top + layout.bottom,
                    };
                    Some(style.at(target, area, 0.0).0)
                })
                .unwrap_or(window.frame));

            // unmanaged windows can be any shape, so they get no backdrop and no shadow
            let framed = window.managed && has_system_frame(hwnd);
            let excluded = capture_excluded(hwnd);
            let shadow_ids =
                register_shadow(overlay, shadow.filter(|_| framed), command.focused == Some(hwnd));
            let blur_patch = blur
                .filter(|_| framed || excluded)
                .and_then(|_| backdrops.for_window(hwnd))
                .and_then(|blur| register(overlay, blur.hwnd));
            // Aether: a window whose size changes is drawn from a picture taken now, before it is resized (carried
            // over when the previous animation already froze it)
            let carried = previous
                .and_then(|p| p.thumbnails.iter().find(|t| t.hwnd == hwnd))
                .and_then(|t| t.frozen);
            let resized = window.managed
                && open.is_none()
                && window.layout.is_some_and(|(layout, _)| {
                    WindowsApi::window_rect(hwnd).is_ok_and(|r| r.right != layout.right || r.bottom != layout.bottom)
                });
            let frozen = if !FREEZE_RESIZE.load(Ordering::Relaxed) {
                None
            } else if carried.is_some() {
                // a picture the previous animation already holds is kept even for `nosnapshot` (the rule was
                // read when it was taken), so a chained resize does not switch to the live window midway
                carried
            } else if resized && crate::hypr::rules::animation_rule(hwnd).nosnapshot {
                // Aether: see-through windows (`windowrule = nosnapshot`, or a backdrop rule) are drawn live: a
                // still picture of them has the wallpaper behind baked in, which stretched and looked frozen
                None
            } else if let Some(from) = resized
                .then(|| match previous {
                    // Aether gray-on-resize: right after another animation (the workspace slide a float / unfloat
                    // waited for) the window was drawn live, so it showed gray while it repainted at its new size.
                    // The overlay is still up, showing this window's thumbnail where it is: freeze that instead.
                    None => Some(window.frame),
                    Some(p) => p.thumbnails.iter().find(|t| t.hwnd == hwnd).map(|t| t.current),
                })
                .flatten()
            {
                let t = Instant::now();
                let surface = freeze_window(from, wa, &mut screen);
                tracing::info!("anim stats: freeze {} ms", t.elapsed().as_millis());
                surface
            } else {
                None
            };
            let (registered, frozen) = match frozen.and_then(|surface| register(overlay, surface).map(|id| (id, surface))) {
                Some((id, surface)) => (Some(id), Some(surface)),
                None => {
                    // not drawn from it after all: a picture of its own is not needed any more
                    if let Some(surface) = frozen.filter(|s| carried != Some(*s)) {
                        unsafe {
                            let _ = DestroyWindow(HWND(surface as _));
                        }
                    }
                    (register(overlay, hwnd), None)
                }
            };
            if let Some(id) = registered.filter(|_| excluded && frozen.is_none()) {
                CAPTURE_EXCLUDED_IDS.lock().insert(id);
            }
            if let Some(id) = registered {
                thumbnails.push(Thumbnail {
                    id,
                    hwnd,
                    blur_patch,
                    incoming: true,
                    start_rect,
                    current: start_rect,
                    placed_from: window.frame,
                    target: window.layout.map(|(layout, _)| RECT {
                        left: layout.left,
                        top: layout.top,
                        right: layout.left + layout.right,
                        bottom: layout.top + layout.bottom,
                    }),
                    layout: window.layout,
                    shadow: shadow_ids,
                    open,
                    frozen,
                });
            } else {
                unregister_all(&shadow_ids, blur_patch);
                if let Some((layout, top)) = window.layout {
                    let _ = WindowsApi::position_window_without_waiting(hwnd, &layout, top);
                }
            }
        }

        if let Some(p) = previous {
            for g in p.ghosts.iter().filter(|g| genie(g) && g.started.elapsed() < close.div_f64(ghost_rule(g.surface).1)) {
                if let Some(id) = register(overlay, g.surface) {
                    ghosts.push(GhostThumb { id, surface: g.surface, rect: g.rect, started: g.started, under: false, end: None });
                }
            }
        }

        let mut borders = vec![];
        if let Some(border) = border
            && command.focused.is_some_and(|f| thumbnails.iter().any(|t| t.hwnd == f))
        {
            borders.push((border.register(overlay), true));
        }

        let mut animation = Self {
            overlay,
            work_area: wa,
            wallpaper,
            thumbnails,
            borders,
            border_geometry: border.map_or((0, 0), |b| (b.inner(), border_expansion(&b.config))),
            blur: blur.map(|blur| (blur.desktop, blur.width, blur.height)),
            forward: true,
            kind: WorkspaceAnimationKind::Slide,
            started: Instant::now(),
            duration: Duration::from_millis(duration.max(1)),
            focused: [None, command.focused],
            windows: true,
            placed: None,
            shadow_from: previous.map_or(1.0, |previous| previous.shadow_level),
            shadow_level: previous.map_or(1.0, |previous| previous.shadow_level),
            ghosts,
        };

        animation.render(0.0);
        // Aether black-frame: as in Animation::start - flush the thumbnail composition into place before the
        // black-backed overlay is shown, and skip the overlay entirely when there is nothing to draw on it.
        if !animation.thumbnails.is_empty() {
            if !overlay_shown(overlay) {
                let _ = unsafe { DwmFlush() };
            }
            animation.started = Instant::now();
            show_overlay(overlay);
        }
        // new windows hidden until now: the overlay covers them from here on
        for thumbnail in &animation.thumbnails {
            reveal_new_window(thumbnail.hwnd);
        }
        animation
    }

    /// Places the real windows where the thumbnails are heading. Done once, near the end of
    /// the animation, so that apps only redraw at their final size, behind the overlay.
    fn place(&mut self) {
        if self.placed.is_some() {
            return;
        }

        for thumbnail in &mut self.thumbnails {
            if let Some((layout, top)) = thumbnail.layout.take()
                && WindowsApi::window_rect(thumbnail.hwnd).is_ok_and(|rect| rect != layout)
            {
                let _ = WindowsApi::position_window_without_waiting(thumbnail.hwnd, &layout, top);
            }
        }

        self.placed = Some(Instant::now());
    }

    /// Aether: frozen pictures `next` carried over are its own now: this animation must not destroy them
    fn release_frozen_to(&mut self, next: &Animation) {
        for thumbnail in &mut self.thumbnails {
            if thumbnail.frozen.is_some_and(|s| next.thumbnails.iter().any(|n| n.frozen == Some(s))) {
                thumbnail.frozen = None;
            }
        }
    }

    /// Places the windows of this animation which `next` doesn't place itself
    fn place_unless_in(&mut self, next: &WindowsCommand) {
        for thumbnail in &mut self.thumbnails {
            if next.windows.iter().any(|w| w.hwnd == thumbnail.hwnd && w.layout.is_some()) {
                thumbnail.layout = None;
            }
        }

        self.place();
    }

    /// Whether a new window command would only repeat the placements of this animation
    fn has_same_targets(&self, command: &WindowsCommand) -> bool {
        self.windows
            && self.placed.is_none()
            && command.windows.iter().all(|window| match window.layout {
                Some((layout, _)) => self
                    .thumbnails
                    .iter()
                    .any(|t| t.hwnd == window.hwnd && t.layout.is_some_and(|(l, _)| l == layout)),
                None => self.thumbnails.iter().any(|t| t.hwnd == window.hwnd),
            })
    }

    /// Aether burst: a command for exactly the windows already on this animation (the focus event that follows a
    /// window opening, a quick second relayout) heads them to their new places from where they are drawn, instead
    /// of tearing the overlay down and registering everything again (60 - 150 ms a time, per opened terminal twice).
    /// False when something new has to be set up: a window that came or went, a resize needing a fresh picture, a
    /// focus border not on the overlay yet.
    fn retarget(&mut self, command: &WindowsCommand) -> bool {
        if !self.windows || self.placed.is_some() {
            return false;
        }
        let hwnds: Vec<isize> = command.windows.iter().map(|w| w.hwnd).filter(|h| !is_closing(*h)).collect();
        if hwnds.len() != self.thumbnails.len() || !self.thumbnails.iter().all(|t| hwnds.contains(&t.hwnd)) {
            return false;
        }
        if command.focused != self.focused[1] && command.focused.is_some() && self.borders.is_empty() {
            return false;
        }
        for t in &self.thumbnails {
            let Some(window) = command.windows.iter().find(|w| w.hwnd == t.hwnd) else {
                return false;
            };
            let needs_picture = FREEZE_RESIZE.load(Ordering::Relaxed)
                && t.frozen.is_none()
                && t.open.is_none()
                && window.managed
                && window.layout.is_some_and(|(layout, _)| {
                    WindowsApi::window_rect(t.hwnd).is_ok_and(|r| r.right != layout.right || r.bottom != layout.bottom)
                })
                && !crate::hypr::rules::animation_rule(t.hwnd).nosnapshot;
            if needs_picture {
                return false;
            }
        }
        for t in &mut self.thumbnails {
            let Some(window) = command.windows.iter().find(|w| w.hwnd == t.hwnd) else {
                continue;
            };
            t.start_rect = t.current;
            t.placed_from = window.frame;
            t.layout = window.layout;
            t.target = window.layout.map(|(l, _)| RECT { left: l.left, top: l.top, right: l.left + l.right, bottom: l.top + l.bottom });
        }
        self.focused[1] = command.focused;
        self.started = Instant::now();
        true
    }

    fn progress(&self) -> f64 {
        (self.started.elapsed().as_secs_f64() / self.duration.as_secs_f64()).min(1.0)
    }

    fn eased(&self, progress: f64) -> f64 {
        let (curve, prefix) = if self.windows {
            (
                WINDOW_CONFIG.lock().as_ref().and_then(|c| c.bezier),
                AnimationPrefix::Movement,
            )
        } else {
            (CONFIG.lock().bezier, AnimationPrefix::Workspace)
        };

        if let Some(curve) = curve {
            return cubic_bezier(curve, progress);
        }

        let style = ANIMATION_STYLE_PER_ANIMATION
            .lock()
            .get(&prefix)
            .copied()
            .unwrap_or_else(|| *ANIMATION_STYLE_GLOBAL.lock());

        apply_ease_func(progress, style)
    }

    fn render(&mut self, progress: f64) {
        let wa = self.work_area;
        let eased = self.eased(progress);
        let slide_fade_distance = CONFIG.lock().slide_fade_distance.unwrap_or(0.2);
        let shadow = shadow_level(self.shadow_from, progress);
        // shadows are drawn while they are visible, hidden once when they fade out, and left
        // alone in between, so they cost nothing for most of the animation
        let draw_shadow = shadow > 0.002;
        let hide_shadow = !draw_shadow && (self.shadow_level > 0.002 || progress == 0.0);

        // the wallpaper part of the desktop window which sits behind the work area
        // Aether: each layer cut to where it overlaps the work area (a widget or the dock is smaller than it)
        for &(wallpaper, desktop) in &self.wallpaper {
            let (left, top) = (desktop.left.max(wa.left), desktop.top.max(wa.top));
            let (right, bottom) = (desktop.right.min(wa.left + wa.right), desktop.bottom.min(wa.top + wa.bottom));
            if right <= left || bottom <= top {
                hide(wallpaper);
                continue;
            }
            let source = RECT {
                left: left - desktop.left,
                top: top - desktop.top,
                right: right - desktop.left,
                bottom: bottom - desktop.top,
            };

            update(
                wallpaper,
                RECT {
                    left: left - wa.left,
                    top: top - wa.top,
                    right: right - wa.left,
                    bottom: bottom - wa.top,
                },
                Some(source),
                255,
            );
        }

        let (vertical, distance, fade) = match self.kind {
            WorkspaceAnimationKind::Slide => (false, 1.0, false),
            WorkspaceAnimationKind::SlideVertical => (true, 1.0, false),
            WorkspaceAnimationKind::Fade => (false, 0.0, true),
            WorkspaceAnimationKind::SlideFade => (false, slide_fade_distance, true),
            WorkspaceAnimationKind::SlideFadeVertical => (true, slide_fade_distance, true),
        };

        let extent = f64::from(if vertical { wa.bottom } else { wa.right }) * distance;
        let direction = if self.forward { -1.0 } else { 1.0 };

        for idx in 0..self.thumbnails.len() {
            let thumbnail = &self.thumbnails[idx];
            let (thumbnail_id, thumbnail_hwnd, thumbnail_incoming, thumbnail_patch, start_rect) = (
                thumbnail.id,
                thumbnail.hwnd,
                thumbnail.incoming,
                thumbnail.blur_patch,
                thumbnail.start_rect,
            );
            let thumbnail = ThumbnailView {
                id: thumbnail_id,
                hwnd: thumbnail_hwnd,
                incoming: thumbnail_incoming,
                blur_patch: thumbnail_patch,
                start_rect,
            };
            // incoming windows track their live position, so that the thumbnails always
            // land exactly where the real windows have been laid out
            // Aether: resolved once when the animation was built, never per frame (a window slow to answer
            // stalled the animator for hundreds of milliseconds)
            let rect = thumbnail.start_rect;

            // window animations stretch each thumbnail from where the window was to where it
            // is now laid out
            let mut open_opacity: Option<f64> = None;
            let rect = if self.windows {
                let start = thumbnail.start_rect;
                let (placed_from, target) = (
                    self.thumbnails[idx].placed_from,
                    self.thumbnails[idx].target,
                );
                // Aether spam fix: a window laid out somewhere always heads there. Only following the target when the
                // animation started where the real window is froze every animation that took over a running one (it
                // starts from the old one's current spot): spammed Alt+T sat still for a second, then jumped.
                let _ = placed_from;
                let rect = target.unwrap_or(rect);
                #[allow(clippy::cast_possible_truncation)]
                let lerp = |from: i32, to: i32| {
                    (f64::from(from) + f64::from(to - from) * eased).round() as i32
                };
                if let Some((style, started)) = self.thumbnails[idx].open {
                    // Aether: an opening window grows in on its own clock towards where it is laid out
                    let t = (started.elapsed().as_secs_f64()
                        / open_duration().div_f64(open_rule(self.thumbnails[idx].hwnd).1).as_secs_f64())
                    .min(1.0);
                    let area = RECT { left: wa.left, top: wa.top, right: wa.left + wa.right, bottom: wa.top + wa.bottom };
                    let (r, _) = style.at(rect, area, open_eased(t));
                    // the fade follows real time (the curve front-loads it), so the window visibly comes up from behind
                    let (_, o) = style.at(rect, area, t);
                    open_opacity = Some(if t >= 1.0 { 1.0 } else { o });
                    r
                } else {
                    RECT {
                        left: lerp(start.left, rect.left),
                        top: lerp(start.top, rect.top),
                        right: lerp(start.right, rect.right),
                        bottom: lerp(start.bottom, rect.bottom),
                    }
                }
            } else {
                rect
            };

            // outgoing windows travel one extent in the direction of travel, while incoming
            // windows start one extent away on the opposite side and arrive in place
            let (offset, opacity) = if self.windows {
                (0.0, open_opacity.unwrap_or(1.0))
            } else if thumbnail.incoming {
                (-direction * extent * (1.0 - eased), eased.clamp(0.0, 1.0))
            } else {
                (direction * extent * eased, (1.0 - eased).clamp(0.0, 1.0))
            };

            #[allow(clippy::cast_possible_truncation)]
            let offset = offset.round() as i32;
            let (dx, dy) = if vertical { (0, offset) } else { (offset, 0) };

            let destination = RECT {
                left: rect.left - wa.left + dx,
                top: rect.top - wa.top + dy,
                right: rect.right - wa.left + dx,
                bottom: rect.bottom - wa.top + dy,
            };

            let shadow_opacity = shadow * if fade || open_opacity.is_some() { opacity.clamp(0.0, 1.0) } else { 1.0 };

            #[allow(clippy::cast_possible_truncation, clippy::cast_sign_loss)]
            let opacity = if fade || open_opacity.is_some() {
                (opacity.clamp(0.0, 1.0) * 255.0).round() as u8
            } else {
                255
            };

            if draw_shadow {
                #[allow(clippy::cast_possible_truncation, clippy::cast_sign_loss)]
                let shadow_opacity = (shadow_opacity * 255.0).round() as u8;
                for (id, (source, slice)) in self.thumbnails[idx]
                    .shadow
                    .iter()
                    .zip(nine_slices(destination, SHADOW_MARGIN, SHADOW_FRAME, 0))
                {
                    update(*id, slice, Some(source), shadow_opacity);
                }
            } else if hide_shadow {
                for id in &self.thumbnails[idx].shadow {
                    hide(*id);
                }
            }

            // Aether: a moving / resizing window keeps its proportions: its picture is cropped (growing) or zoomed
            // evenly (shrinking) into the rect, never stretched. Opening windows still scale as their style says.
            let source = if self.windows && open_opacity.is_none() {
                crop_source(thumbnail.id, destination)
            } else {
                None
            };
            update(thumbnail.id, destination, source, opacity);
            self.thumbnails[idx].current = RECT {
                left: destination.left + wa.left,
                top: destination.top + wa.top,
                right: destination.right + wa.left,
                bottom: destination.bottom + wa.top,
            };

            let side = usize::from(thumbnail.incoming);
            if self.focused[side] == Some(thumbnail.hwnd)
                && let Some((ids, _)) =
                    self.borders.iter().find(|(_, incoming)| *incoming == thumbnail.incoming)
            {
                let (inner, expand) = self.border_geometry;
                let slices = nine_slices(destination, expand, BORDER_FRAME, inner);
                for (id, (source, slice)) in ids.iter().zip(slices) {
                    update(*id, slice, Some(source), opacity);
                }
            }

            // the blurred wallpaper which is behind the window at its current position
            if let (Some(patch), Some((desktop, width, height))) = (thumbnail.blur_patch, self.blur)
            {
                let scale = f64::from(BLUR_DOWNSCALE);
                let to_snapshot = |value: i32, origin: i32, limit: i32| {
                    ((f64::from(value - origin) / scale).round() as i32).clamp(0, limit)
                };
                let source = RECT {
                    left: to_snapshot(destination.left + wa.left, desktop.left, width),
                    top: to_snapshot(destination.top + wa.top, desktop.top, height),
                    right: to_snapshot(destination.right + wa.left, desktop.left, width),
                    bottom: to_snapshot(destination.bottom + wa.top, desktop.top, height),
                };
                update(patch, destination, Some(source), opacity);
            }
        }

        // Aether: closed windows' snapshots shrink away (windowsOut) over everything else
        if !self.ghosts.is_empty() {
            let area = RECT { left: wa.left, top: wa.top, right: wa.left + wa.right, bottom: wa.top + wa.bottom };
            let (style, duration) = (close_style(), close_duration());
            let moved = self.eased(progress);
            for ghost in &self.ghosts {
                let (own, speed) = ghost_rule(ghost.surface);
                let (style, duration) = (own.unwrap_or(style), duration.div_f64(speed));
                if ghost.under {
                    // in step with the windows stretching over it: same clock, same curve, fully opaque
                    if progress >= 1.0 {
                        hide(ghost.id);
                        continue;
                    }
                    #[allow(clippy::cast_possible_truncation)]
                    let lerp = |a: i32, b: i32| (f64::from(a) + f64::from(b - a) * moved).round() as i32;
                    let r = match ghost.end {
                        Some(end) => RECT {
                            left: lerp(ghost.rect.left, end.left),
                            top: lerp(ghost.rect.top, end.top),
                            right: lerp(ghost.rect.right, end.right),
                            bottom: lerp(ghost.rect.bottom, end.bottom),
                        },
                        None => style.at(ghost.rect, area, 1.0 - moved).0,
                    };
                    update(
                        ghost.id,
                        RECT { left: r.left - wa.left, top: r.top - wa.top, right: r.right - wa.left, bottom: r.bottom - wa.top },
                        None,
                        255,
                    );
                    continue;
                }
                let t = (ghost.started.elapsed().as_secs_f64() / duration.as_secs_f64()).min(1.0);
                if t >= 1.0 {
                    hide(ghost.id);
                    continue;
                }
                let away = close_eased(t);
                let (r, _) = style.at(ghost.rect, area, 1.0 - away);
                // stays solid (and on top) while it shrinks, so the neighbours growing into its space never show
                // through it; fades out over the last 40% of the real time only
                let fade = ((1.0 - t) / 0.4).clamp(0.0, 1.0);
                let o = fade * fade * (3.0 - 2.0 * fade);
                #[allow(clippy::cast_possible_truncation, clippy::cast_sign_loss)]
                update(
                    ghost.id,
                    RECT { left: r.left - wa.left, top: r.top - wa.top, right: r.right - wa.left, bottom: r.bottom - wa.top },
                    None,
                    (o * 255.0).round() as u8,
                );
            }
        }

        self.shadow_level = shadow;
    }

    /// Aether: a closed window's snapshot (an off-screen surface) shrinks away on this overlay, on top
    fn add_ghost(&mut self, surface: isize, rect: RECT, started: Instant) {
        if let Some(id) = register(self.overlay, surface) {
            // drawn right away where the window is: until the next frame a new thumbnail is invisible, and the real
            // window is already closing underneath (a one-frame gap, 2026-11-21)
            let wa = self.work_area;
            update(
                id,
                RECT { left: rect.left - wa.left, top: rect.top - wa.top, right: rect.right - wa.left, bottom: rect.bottom - wa.top },
                None,
                255,
            );
            let _ = unsafe { DwmFlush() };
            self.ghosts.push(GhostThumb { id, surface, rect, started, under: false, end: None });
        }
    }

    /// Opening windows or closing snapshots still animating: the overlay has to stay up for them
    fn effects_running(&self) -> bool {
        let (open, close) = (open_duration(), close_duration());
        self.ghosts.iter().any(|g| !g.under && g.started.elapsed() < close.div_f64(ghost_rule(g.surface).1))
            || self.thumbnails.iter().any(|t| t.open.is_some_and(|(_, started)| started.elapsed() < open))
    }

    fn finish(self, hide_overlay: bool) {
        // hide the overlay before its thumbnails go, or it can be composited empty (black)
        if hide_overlay {
            unsafe {
                let _ = ShowWindow(HWND(self.overlay as _), SW_HIDE);
            }
        }

        for (ids, _) in &self.borders {
            unregister_all(ids, None);
        }

        for thumbnail in &self.thumbnails {
            CAPTURE_EXCLUDED_IDS.lock().remove(&thumbnail.id);
            let _ = unsafe { DwmUnregisterThumbnail(thumbnail.id) };
            unregister_all(&thumbnail.shadow, thumbnail.blur_patch);
        }

        // Aether: frozen pictures go as soon as their animation does (the RAM they hold)
        for surface in self.thumbnails.iter().filter_map(|t| t.frozen) {
            unsafe {
                let _ = DestroyWindow(HWND(surface as _));
            }
        }

        for &(wallpaper, _) in &self.wallpaper {
            let _ = unsafe { DwmUnregisterThumbnail(wallpaper) };
        }

        for ghost in &self.ghosts {
            let _ = unsafe { DwmUnregisterThumbnail(ghost.id) };
        }
    }
}

/// Aether: a closed window's snapshot surface owned by the animator, waiting for (or used by) an animation
struct GhostEntry {
    surface: isize,
    hmonitor: isize,
    work_area: Rect,
    rect: RECT,
    created: Instant,
    started: Option<Instant>,
    ack: Option<Sender<()>>,
}

/// How long a closed window's snapshot waits for a running animation before it gets an overlay of its own: none - the
/// real window is gone a moment later and a gap showed (2026-11-21); the re-tile that follows takes the snapshot over
const GHOST_WAIT: Duration = Duration::from_millis(0);

/// Aether: puts waiting closed-window snapshots on the window animation of their monitor (the re-tile that their
/// closing caused), or on an overlay of their own when nothing re-tiles (a floating window, the last window), and
/// destroys the surfaces whose animation is over
fn attach_ghosts(
    entries: &mut Vec<GhostEntry>,
    animations: &mut HashMap<isize, Animation>,
    overlays: &mut HashMap<isize, isize>,
    backdrops: &Backdrops,
    shadow: Option<&ShadowSurfaces>,
    border: Option<&BorderSurface>,
) {
    if entries.is_empty() {
        return;
    }

    for entry in entries.iter_mut().filter(|e| e.started.is_none()) {
        if let Some(animation) = animations.get_mut(&entry.hmonitor).filter(|a| a.windows) {
            let now = Instant::now();
            animation.add_ghost(entry.surface, entry.rect, now);
            entry.started = Some(now);
            if let Some(ack) = entry.ack.take() {
                let _ = ack.send(());
            }
        } else if entry.created.elapsed() >= GHOST_WAIT && !animations.contains_key(&entry.hmonitor) {
            let overlay = match overlays.get(&entry.hmonitor) {
                Some(overlay) => Some(*overlay),
                None => create_overlay().inspect(|overlay| {
                    overlays.insert(entry.hmonitor, *overlay);
                }),
            };
            let Some(overlay) = overlay else {
                continue;
            };
            let wa = entry.work_area;
            let windows = unmanaged_windows(wa, &[])
                .into_iter()
                .filter(|hwnd| !is_closing(*hwnd))
                .filter_map(|hwnd| {
                    Some(WindowMove {
                        hwnd,
                        frame: frame_rect(hwnd).or_else(|| raw_window_rect(hwnd))?,
                        layout: None,
                        managed: false,
                    })
                })
                .collect();
            let (ack, _) = crossbeam_channel::bounded(1);
            let command = WindowsCommand { hmonitor: entry.hmonitor, work_area: wa, windows, focused: None, ack };
            let mut animation = Animation::start_windows(&command, overlay, backdrops, shadow, border, None);
            let now = Instant::now();
            animation.add_ghost(entry.surface, entry.rect, now);
            entry.started = Some(now);
            let _ = unsafe { DwmFlush() };
            animations.insert(entry.hmonitor, animation);
            COVERED_MONITORS.lock().insert(entry.hmonitor);
            ANIMATION_RUNNING.store(true);
            if let Some(ack) = entry.ack.take() {
                let _ = ack.send(());
            }
        }
    }

    let close = close_duration();
    entries.retain(|entry| {
        let done = match entry.started {
            Some(started) => started.elapsed() > close + Duration::from_millis(400),
            None => entry.created.elapsed() > Duration::from_secs(3),
        };
        let used = animations.values().any(|a| a.ghosts.iter().any(|g| g.surface == entry.surface));
        if done && !used {
            GHOST_RULES.lock().remove(&entry.surface);
            unsafe {
                let _ = DestroyWindow(HWND(entry.surface as _));
            }
            false
        } else {
            true
        }
    });
}

struct FrameStats {
    kind: &'static str,
    planned: Duration,
    started: Instant,
    last: Instant,
    frames: u32,
    worst: Duration,
    first: Option<Duration>,
    // frames that took longer than 1.5 refresh intervals (a visibly skipped frame)
    slow: u32,
    setup: String,
}

impl FrameStats {
    fn new(kind: &'static str, planned: Duration) -> Self {
        let now = Instant::now();
        Self { kind, planned, started: now, last: now, frames: 0, worst: Duration::ZERO, first: None, slow: 0, setup: String::new() }
    }

    fn frame(&mut self, now: Instant) {
        let gap = now - self.last;
        if self.first.is_none() {
            self.first = Some(gap);
        } else {
            self.worst = self.worst.max(gap);
            let budget = 1.5 / (ANIMATION_FPS.load(Ordering::Relaxed).max(30) as f64);
            if gap.as_secs_f64() > budget {
                self.slow += 1;
            }
        }
        self.last = now;
        self.frames += 1;
    }

    fn log(&self, hmonitor: isize, how: &str) {
        let total = self.started.elapsed();
        let fps = if total.as_secs_f64() > 0.0 { self.frames as f64 / total.as_secs_f64() } else { 0.0 };
        tracing::info!(
            "anim stats: {} {how} mon {hmonitor:x}: {} frames in {} ms (planned {} ms) = {fps:.0} fps, first {} ms, worst gap {} ms, {} slow, {}",
            self.kind,
            self.frames,
            total.as_millis(),
            self.planned.as_millis(),
            self.first.unwrap_or_default().as_millis(),
            self.worst.as_millis(),
            self.slow,
            self.setup
        );
    }
}

/// Aether: places the windows of a move that cannot animate any more (see DEFERRED_MOVES) straight at their layout -
/// only windows still on the work area: parked ones belong to a workspace that is not shown
fn place_deferred_directly(command: &WindowsCommand) {
    let wa = command.work_area;
    for window in &command.windows {
        let Some((layout, top)) = window.layout else {
            continue;
        };
        let Ok(rect) = WindowsApi::window_rect(window.hwnd) else {
            continue;
        };
        let on_screen = rect.left < wa.left + wa.right
            && rect.left + rect.right > wa.left
            && rect.top < wa.top + wa.bottom
            && rect.top + rect.bottom > wa.top;
        if on_screen && rect != layout {
            let _ = WindowsApi::position_window_without_waiting(window.hwnd, &layout, top);
        }
    }
}

fn run(receiver: Receiver<Job>) {
    let mut overlays: HashMap<isize, isize> = HashMap::new();
    let mut animations: HashMap<isize, Animation> = HashMap::new();
    let mut backdrops = Backdrops::default();
    let mut snapshot: Option<BlurSnapshot> = None;
    // the shadow bitmap and the window corner radius it was drawn for
    let mut shadow: Option<ShadowSurfaces> = None;
    let mut border: Option<BorderSurface> = None;
    let mut blur_job: Option<Receiver<Option<BlurSnapshot>>> = None;
    let mut ghost_entries: Vec<GhostEntry> = vec![];
    // Aether: frame timing per running animation, logged when it ends (choppiness shows up as a big worst gap)
    let mut stats: HashMap<isize, FrameStats> = HashMap::new();
    // Aether: a window move that waited for a workspace switch (DEFERRED_MOVES), started as the switch ends
    let mut injected: Option<Job> = None;

    loop {
        attach_ghosts(&mut ghost_entries, &mut animations, &mut overlays, &backdrops, shadow.as_ref(), border.as_ref());

        let command = if let Some(job) = injected.take() {
            Some(job)
        } else if animations.is_empty() {
            ANIMATION_RUNNING.store(false);
            let config = CONFIG.lock().clone();
            let profiles = config.backdrop_profiles.clone().unwrap_or_default();

            // the blur snapshot is taken on its own thread and the backdrops are made from it
            // here while idle, so no animation is using the surfaces while they change
            if let Some(job) = &blur_job
                && let Ok(taken) = job.try_recv()
            {
                blur_job = None;
                if let Some(taken) = taken {
                    backdrops.remake(&taken, &profiles);
                    snapshot = Some(taken);
                }
            } else if backdrops.made_with != profiles
                && let Some(snapshot) = &snapshot
            {
                backdrops.remake(snapshot, &profiles);
            }

            if border.as_ref().map(|b| &b.config) != config.border.as_ref() {
                if let Some(old) = border.take() {
                    old.destroy();
                }
                border = config.border.as_ref().and_then(BorderSurface::new);
            }

            let radius = config.border.as_ref().and_then(|b| b.radius).unwrap_or(8.0);
            // Aether: the drawn shadow is off unless `shadow: true` is set (it is darker than the real ones)
            if config.shadow.unwrap_or(false) {
                if shadow.as_ref().is_none_or(|shadow| shadow.radius != radius) {
                    if let Some(old) = shadow.take() {
                        old.destroy();
                    }
                    shadow = ShadowSurfaces::new(radius);
                }
            } else if let Some(old) = shadow.take() {
                old.destroy();
            }

            // Aether: retaken at once when its wallpaper window is gone (a rice switch) and soon when it came out black
            let stale = snapshot.as_ref().is_some_and(|s| {
                s.walls.iter().any(|h| !unsafe { windows::Win32::UI::WindowsAndMessaging::IsWindow(Some(HWND(*h as _))) }.as_bool())
                    || (s.mean < 4 && backdrops.ready().is_none_or(|b| b.taken.elapsed() > Duration::from_secs(3)))
            });
            let blur_due = stale || backdrops
                .ready()
                .is_none_or(|blur| {
                    let max_age = if AETHER_WALL_BLUR.load(Ordering::SeqCst) { BLUR_MAX_AGE_AETHER } else { BLUR_MAX_AGE };
                    blur.taken.elapsed() > max_age
                });
            if config.backdrop_blur.unwrap_or(true) && blur_due && blur_job.is_none() {
                let radius = config.backdrop_blur_radius.unwrap_or(30);
                let (sender, receiver) = crossbeam_channel::bounded(1);
                std::thread::spawn(move || {
                    let _ = sender.send(BlurSnapshot::capture(radius));
                });
                blur_job = Some(receiver);
            }

            let wait = if ghost_entries.iter().any(|g| g.started.is_none()) { 10 } else { 100 };
            match receiver.recv_timeout(Duration::from_millis(wait)) {
                Ok(command) => Some(command),
                Err(crossbeam_channel::RecvTimeoutError::Timeout) => None,
                Err(crossbeam_channel::RecvTimeoutError::Disconnected) => return,
            }
        } else {
            receiver.try_recv().ok()
        };

        let command = match command {
            Some(Job::Ghost(ghost)) => {
                if let Some(mut surface) = BlurSurface::new() {
                    surface.upload_pixels(ghost.width, ghost.height, &ghost.pixels);
                    if ghost.style.is_some() || (ghost.speed - 1.0).abs() > f64::EPSILON {
                        GHOST_RULES.lock().insert(surface.hwnd, (ghost.style, ghost.speed));
                    }
                    ghost_entries.push(GhostEntry {
                        surface: surface.hwnd,
                        hmonitor: ghost.hmonitor,
                        work_area: ghost.work_area,
                        rect: ghost.rect,
                        created: Instant::now(),
                        started: None,
                        ack: Some(ghost.ack),
                    });
                }
                pump_messages();
                continue;
            }
            other => other,
        };

        if let Some(job) = command {
            let t_job = Instant::now();
            ANIMATION_RUNNING.store(true);

            let hmonitor = match &job {
                Job::Workspace(command) => command.hmonitor,
                Job::Windows(command) => command.hmonitor,
                Job::Ghost(command) => command.hmonitor,
            };

            // Aether: a new workspace switch makes moves still waiting for the last one stale: their windows are on
            // the workspace going away (parked, left alone) - only ones still on screen are placed now
            if matches!(job, Job::Workspace(_)) {
                let stale = {
                    let _switching = SWITCHING_MONITORS.lock();
                    DEFERRED_MOVES.lock().remove(&hmonitor)
                };
                if let Some(stale) = stale {
                    place_deferred_directly(&stale);
                }
            }

            // a new animation on a monitor which is still animating replaces that animation;
            // the overlay stays up so there is no flash of the real windows in between
            let mut previous = animations.remove(&hmonitor);
            // Aether: going fast - a new move while one still runs: the first finishes quickly from where it
            // is (retargeted, never cut off) and the next follows at once
            let hurried = matches!(job, Job::Windows(_)) && previous.as_ref().is_some_and(|p| p.windows && p.progress() < 1.0 && p.started.elapsed() >= SAME_GESTURE);

            let overlay = match overlays.get(&hmonitor) {
                Some(overlay) => Some(*overlay),
                None => create_overlay().inspect(|overlay| {
                    overlays.insert(hmonitor, *overlay);
                }),
            };

            // layout updates which only repeat the targets of the running animation (eg. from
            // the focus events that follow a layout change) leave it running undisturbed
            if let (Job::Windows(command), Some(running)) = (&job, &previous)
                && running.has_same_targets(command)
            {
                if let Some(running) = previous.take() {
                    animations.insert(hmonitor, running);
                }
                let _ = command.ack.send(());
                pump_messages();
                continue;
            }

            // Aether burst: the same windows heading somewhere else are retargeted where they are drawn, no new setup
            if let (Job::Windows(command), Some(running)) = (&job, previous.as_mut())
                && running.retarget(command)
            {
                tracing::info!("anim stats: windows retargeted in place, {} ms", t_job.elapsed().as_millis());
                if let Some(running) = previous.take() {
                    animations.insert(hmonitor, running);
                }
                let _ = command.ack.send(());
                pump_messages();
                continue;
            }

            let shadow_surface = shadow.as_ref();
            // Aether: a workspace animation which this one replaces is torn down only AFTER the new one has its
            // thumbnails registered, rendered and flushed. Unregistering first left the overlay (still shown, black
            // brush) with nothing on it for as long as `Animation::start` took - the black flash in rapid switching.
            let mut retired: Option<Animation> = None;
            let animation = overlay.map(|overlay| match &job {
                Job::Workspace(command) => {
                    let mut shadow_from = 1.0;
                    if let Some(mut previous) = previous.take() {
                        shadow_from = previous.shadow_level;
                        previous.place();
                        retired = Some(previous);
                    }
                    Animation::start(
                        command,
                        overlay,
                        &backdrops,
                        shadow_surface,
                        shadow_from,
                        border.as_ref(),
                    )
                }
                Job::Windows(command) => Animation::start_windows(
                    command,
                    overlay,
                    &backdrops,
                    shadow_surface,
                    border.as_ref(),
                    previous.as_ref(),
                ),
                // ghosts are taken by attach_ghosts before a job gets here
                Job::Ghost(_) => unreachable!("ghost jobs never start an animation"),
            });

            let animation = animation; let t_start = Instant::now();
            if let Some(mut previous) = previous {
                if let Some(next) = &animation {
                    previous.release_frozen_to(next);
                }
                // (a windows animation took the previous one's ghosts over in start_windows, under its windows)
                match &job {
                    Job::Windows(command) => previous.place_unless_in(command),
                    Job::Workspace(_) | Job::Ghost(_) => previous.place(),
                }
                previous.finish(false);
            }
            let t_prev = Instant::now();

            if let Some(mut animation) = animation {
                if hurried {
                    animation.duration = animation.duration.mul_f64(0.5).max(Duration::from_millis(80));
                }
                // make sure the overlay has been composited before the real windows change
                let _ = unsafe { DwmFlush() };
                // Aether: the clock starts once the overlay is really on screen. Started before this flush (and the
                // ack / placing that follow), the first moving frame came ~2 vsyncs late and showed the window
                // already ~45% of the way there: the swap looked like a jump followed by a crawl.
                animation.started = Instant::now();
                if let Some(old) = stats.remove(&hmonitor) {
                    old.log(hmonitor, "replaced");
                }
                let mut s = FrameStats::new(if animation.windows { "windows" } else { "workspace" }, animation.duration); s.setup = format!("setup {} ms (start {}, previous {}, flush {})", t_job.elapsed().as_millis(), (t_start - t_job).as_millis(), (t_prev - t_start).as_millis(), t_prev.elapsed().as_millis()); stats.insert(hmonitor, s);
                animations.insert(hmonitor, animation);
                COVERED_MONITORS.lock().insert(hmonitor);
            } else if matches!(job, Job::Workspace(_)) {
                let waiting = {
                    let mut switching = SWITCHING_MONITORS.lock();
                    switching.remove(&hmonitor);
                    DEFERRED_MOVES.lock().remove(&hmonitor)
                };
                if let Some(waiting) = waiting {
                    place_deferred_directly(&waiting);
                }
            } else if let Job::Windows(command) = &job {
                // no overlay: nothing else places these windows
                place_deferred_directly(command);
            }
            // Aether: the replaced workspace animation is torn down only now - after the new one registered its
            // thumbnails, rendered a frame and flushed, so the overlay is never left showing its black brush.
            if let Some(old) = retired.take() {
                let t = Instant::now(); old.finish(false); if t.elapsed() > Duration::from_millis(5) { tracing::info!("anim stats: retired finish {} ms", t.elapsed().as_millis()); }
            }

            let _ = match &job {
                Job::Workspace(command) => command.ack.send(()),
                Job::Windows(command) => command.ack.send(()),
                Job::Ghost(_) => Ok(()),
            };
            pump_messages();
            continue;
        }

        let mut finished = vec![];
        for (hmonitor, animation) in &mut animations {
            let progress = animation.progress();
            animation.render(progress);

            if animation.windows && progress >= WINDOWS_PLACED_AT {
                animation.place();
            }

            // placed windows get a moment to redraw at their new size before the overlay goes
            let settled = animation
                .placed
                .is_none_or(|placed| placed.elapsed() >= WINDOWS_REDRAW_TIME);
            // safety cap: no overlay ever stays up longer than a few seconds, whatever got stuck
            let overdue = animation.started.elapsed() > animation.duration + Duration::from_secs(3);
            if (progress >= 1.0 && settled && !animation.effects_running()) || overdue {
                finished.push(*hmonitor);
            }
        }

        if !animations.is_empty() {
            if unsafe { DwmFlush() }.is_err() {
                std::thread::sleep(Duration::from_millis(4));
            }
            let now = Instant::now();
            for hmonitor in animations.keys() {
                if let Some(s) = stats.get_mut(hmonitor) {
                    s.frame(now);
                }
            }
        }

        for hmonitor in finished {
            if let Some(s) = stats.remove(&hmonitor) {
                s.log(hmonitor, "done");
            }
            // Aether: a workspace switch with window moves waiting for it is not torn down: the moves start now and
            // replace it on the same overlay (as any new animation does), so the windows glide instead of snapping
            if animations.get(&hmonitor).is_some_and(|a| !a.windows) {
                let waiting = {
                    let mut switching = SWITCHING_MONITORS.lock();
                    let waiting = DEFERRED_MOVES.lock().remove(&hmonitor);
                    switching.remove(&hmonitor);
                    waiting
                };
                if let Some(waiting) = waiting {
                    if injected.is_none() {
                        tracing::info!("overlay: the moves that waited for the workspace switch start now");
                        injected = Some(Job::Windows(waiting));
                        continue;
                    }
                    place_deferred_directly(&waiting);
                }
            }
            if let Some(animation) = animations.remove(&hmonitor) {
                if !animation.windows {
                    SWITCHING_MONITORS.lock().remove(&hmonitor);
                }
                COVERED_MONITORS.lock().remove(&hmonitor);
                animation.finish(true);
            }
        }

        pump_messages();
    }
}
