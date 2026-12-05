pragma Singleton
// Adapted from DarkShadowShell (https://github.com/shadowww-dev/DarkShadowShell), quickshell/rice-settings.
// MIT License, Copyright (c) 2026 shadowww-dev - see LICENSE-DarkShadowShell in this folder.
// Windows: the key colour is Aether's own (AetherStyle: the Aether scheme or your wallpaper's), not waybar's colors.css.
import QtQuick
import Quickshell
import qs.services as Cae

Singleton {
    id: m
    // Atlas theme (default): AtlasSplash's greys and your accent; "wallpaper": the Aether / wallpaper scheme
    readonly property bool atlas: Prefs.theme !== "wallpaper"
    // the VS menu wears its own colour (by default the wallpaper's) all through the window, page controls included
    readonly property string seed: Prefs.vsMenu ? String(vsHot) : atlas ? Prefs.accent : String(Cae.AetherStyle.primary)
    readonly property color edge: atlas ? Qt.rgba(1, 1, 1, 0.07) : Qt.rgba(1, 1, 1, 0.05)
    function rgb(c) { const q = Qt.color(c); return [q.r, q.g, q.b] }
    function mix(a, b, k) { const x = rgb(a), y = rgb(b); return Qt.rgba(x[0] + (y[0] - x[0]) * k, x[1] + (y[1] - x[1]) * k, x[2] + (y[2] - x[2]) * k, 1) }
    function lum(c) { const x = rgb(c); return 0.299 * x[0] + 0.587 * x[1] + 0.114 * x[2] }
    function alpha(c, a) { const x = rgb(c); return Qt.rgba(x[0], x[1], x[2], a) }
    // the key color, light enough to read on the dark surfaces
    function lift(c, target) { let k = 0; while (k < 0.9 && lum(mix(c, "#ffffff", k)) < target) k += 0.05; return mix(c, "#ffffff", k) }

    readonly property color primary: atlas ? seed : lift(seed, 0.62)
    // the wallpaper's own colours (Caelestia's dynamic scheme), used as they are: a grey wallpaper gives a soft grey-beige
    // accent and warm dark surfaces, never a colour the wallpaper does not have. The VS menu's "auto" accent.
    readonly property var pal: Cae.Colours.palette
    readonly property bool wall: Prefs.vsMenu && (Prefs.vsAccent === "auto" || !/^#[0-9a-fA-F]{6}$/.test(Prefs.vsAccent))
    readonly property color wallHot: pal.m3primary
    readonly property color wallAlt: pal.m3tertiary
    readonly property color wallDeep: pal.m3surface
    readonly property color vsHot: wall ? wallHot : Prefs.vsAccent
    readonly property color inkPrimary: wall ? pal.m3onPrimary : mix(seed, "#000000", 0.82)
    readonly property color primaryContainer: wall ? pal.m3primaryContainer : atlas ? mix(primary, "#1E1F22", 0.75) : mix(primary, "#151718", 0.68)
    readonly property color inkPrimaryC: wall ? pal.m3onPrimaryContainer : mix(primary, "#ffffff", 0.55)
    readonly property color secondaryContainer: wall ? pal.m3secondaryContainer : atlas ? mix(primary, "#2B2D31", 0.78) : mix(primary, "#1b1d1e", 0.8)
    readonly property color inkSecondaryC: wall ? pal.m3onSecondaryContainer : mix(primary, "#ffffff", 0.7)
    readonly property color tertiary: lift(mix(seed, "#e8a87c", 0.55), 0.6)

    // surfaces: near black with a hint of the key color, each container a step lighter
    readonly property color surface: wall ? pal.m3surface : atlas ? "#1E1F22" : mix("#111213", seed, 0.035)
    readonly property color surfaceLow: wall ? pal.m3surfaceContainerLow : atlas ? "#232428" : mix("#17181a", seed, 0.04)
    readonly property color surfaceC: wall ? pal.m3surfaceContainer : atlas ? "#2B2D31" : mix("#1c1d20", seed, 0.05)
    readonly property color surfaceHigh: wall ? pal.m3surfaceContainerHigh : atlas ? "#313338" : mix("#25272a", seed, 0.06)
    readonly property color surfaceHighest: wall ? pal.m3surfaceContainerHighest : atlas ? "#383A40" : mix("#2f3134", seed, 0.07)
    readonly property color ink: wall ? pal.m3onSurface : atlas ? "#F2F3F5" : "#E5E3E3"
    readonly property color inkDim: wall ? pal.m3onSurfaceVariant : atlas ? "#949BA4" : "#B6B8BA"
    readonly property color outline: wall ? pal.m3outline : atlas ? "#80848E" : "#8C8F92"
    readonly property color outlineVariant: wall ? pal.m3outlineVariant : atlas ? "#3F4147" : "#3B3E42"
    readonly property color error: "#FFB4AB"
    // more roles for Appearance > Colors
    readonly property color secondary: mix(primary, "#c8c8c8", 0.45)
    readonly property color tertiaryContainer: mix(tertiary, "#151718", 0.68)
    readonly property color inkTertiaryC: mix(tertiary, "#ffffff", 0.6)
    readonly property color errorContainer: "#93000A"
    readonly property color inkErrorC: "#FFDAD6"
    readonly property color surfaceLowest: wall ? pal.m3surfaceContainerLowest : atlas ? "#111214" : mix("#0c0d0e", seed, 0.03)
    readonly property color surfaceBright: wall ? pal.m3surfaceBright : atlas ? "#404249" : mix("#38393c", seed, 0.08)
    readonly property color inverseSurface: "#E3E2E2"
    readonly property color inversePrimary: mix(seed, "#000000", 0.35)
    // the little stage behind live previews
    readonly property color stageTop: mix(surfaceHigh, primary, 0.14)
    readonly property color stageBottom: surfaceLow

    // shape: corner sizes
    readonly property real shapeK: Prefs.cornerScale
    readonly property int rS: Math.round(10 * shapeK)
    readonly property int rM: Math.round(16 * shapeK)
    readonly property int rL: Math.round(24 * shapeK)
    readonly property int rXL: Math.round(30 * shapeK)
    // motion: Material's emphasized curve, or a small spring (Settings > Motion)
    readonly property var emph: [0.2, 0, 0, 1, 1, 1]
    readonly property bool bouncy: Prefs.motion === "expressive"
    function d(ms) { return Math.round(ms / Prefs.motionSpeed) }
    readonly property int springy: bouncy ? Easing.OutBack : Easing.OutCubic
}
