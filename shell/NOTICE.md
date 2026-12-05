# Aether shell: licence and credits

The Aether shell as a whole is licensed under the **GNU Affero General Public License,
version 3 or (at your option) any later version** (AGPL-3.0-or-later); the full text is in
`LICENSE`. If you run a changed version for others over a network, you must offer them its source.

It contains work from these projects, each under its own licence:

## caelestia-shell (GPL-3.0)
Aether's shell started as a fork of caelestia-shell (<https://github.com/caelestia-dots/shell>).
Those files stay under the GNU GPL v3 (text in `LICENSE-GPL-3.0`). GPLv3 section 13 lets them be
combined with AGPL-3.0 work; the combined shell is distributed under the AGPL. The end-4 (`end4/`)
and ryoku (`ryoku/`) parts are GPL-3.0 as well, on the same terms.

## serpantinum (AGPL-3.0) — `serp/`
<https://github.com/ilyamiro/serpantinum>
Copyright (C) 2026 Illia Miroshnichenko. Ported to Windows for Aether; the AI chat (ToolChat) is
not included. Licensed under the AGPL-3.0; each file keeps its original notice.

## DarkShadowShell (MIT) — `dss/`, `modules/aethersettings/DssPage.qml`
<https://github.com/shadowww-dev/DarkShadowShell>
Ported to Windows for Aether, including its settings panel design. Thanks to shadowww-dev.

```
MIT License

Copyright (c) 2026 shadowww-dev

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## Settings card headers and logos — `modules/aethersettings/headers/`, `logos/`
Each Looks card shows that project's own published screenshot, used to identify it and credited to its authors:
Caelestia (caelestia-dots/shell README), DankMaterialShell (AvengeMedia/DankMaterialShell README), end-4
(end-4/dots-hyprland README), Noctalia (noctalia.dev), Ryoku (ryoku.dev showroom), serpantinum
(ilyamiro/serpantinum docs/assets/previews), DarkShadowShell (shadowww-dev/DarkShadowShell assets, also `logos/dss.png`),
Zenith (its own `assets/screenshots/main.png`). Aether's banner and icon are by fora.

## Kando (MIT) — `modules/radial/`
<https://github.com/kando-menu/kando>
Aether's radial menu follows Kando's ideas (pie menus opened around the mouse, marking-mode strokes through
submenus, angle layout with fixed and free items) and reads Kando's `menus.json` format so menus made in Kando
work in Aether. No Kando code is included: the menu, its parser and the shatter effect are written for Aether.
Kando is by Simon Schneegans and contributors. Thanks to them.

### Kando's menu themes — `modules/radial/RadialThemes.js`
Kando's bundled menu themes (`assets/menu-themes`) are redrawn in QML for Aether: their sizes, shapes, pointer
"wave" and colour names, and the colours of their presets are taken as Kando ships them, so a Kando
`config.json` (`menuTheme`, `menuThemeColors`, zoom, dead zone, fade times) looks the same in Aether. Kando's CSS
itself is not included.
- Default, Clean Circle, Neon Lights, Rainbow Labels: by Simon Schneegans, CC0-1.0 (public domain).
- Purity: by Luctarie, licensed CC-BY-4.0 (<https://creativecommons.org/licenses/by/4.0/>). Aether's version
  is changed from the original: it is redrawn in QML, and its ring, sectors and vignette are approximations of the
  original CSS.
