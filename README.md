<p align="center">
  <img src="docs/header.jpg" alt="Aether" width="100%">
</p>

<p align="center">
  <img src="docs/logo.png" alt="Aether logo" width="112"><br><br>
  <b>Linux rices on Windows, yeah</b><br>
  <sub>Real Quickshell desktop shells and a Hyprland-style tiling window manager, running natively on Windows.</sub>
</p>

<p align="center">
  <a href="https://github.com/crszy/aether/releases/latest"><img src="https://img.shields.io/github/v/release/crszy/aether?style=for-the-badge&label=download&labelColor=1e1b2e&color=c4b5fd" alt="Download"></a>
  <a href="https://discord.gg/hGdR8GHPEM"><img src="https://img.shields.io/badge/discord-join-a5f3fc?style=for-the-badge&labelColor=1e1b2e&logo=discord&logoColor=a5f3fc" alt="Discord"></a>
  <img src="https://img.shields.io/badge/windows-10%20%2F%2011-e9d5ff?style=for-the-badge&labelColor=1e1b2e&logo=windows&logoColor=e9d5ff" alt="Windows 10/11">
  <a href="https://github.com/crszy/aether/stargazers"><img src="https://img.shields.io/github/stars/crszy/aether?style=for-the-badge&labelColor=1e1b2e&color=f5d0fe" alt="Stars"></a>
</p>

<p align="center">
  <a href="#-install">Install</a> ·
  <a href="#-the-shells">The shells</a> ·
  <a href="#-whats-new-in-24">What's new</a> ·
  <a href="#-what-you-get">What you get</a> ·
  <a href="#credits">Credits</a>
</p>

<br>

<p align="center">
  <img src="docs/media/shells.gif" alt="The shells Aether runs, one after another" width="88%">
</p>

## ✦ Install

1. Download **AetherSetup.exe** from the [latest release](https://github.com/crszy/aether/releases/latest)
   (or `Aether-portable.zip` if you don't want an installer).
2. Run it. Everything Aether replaces is backed up, and uninstalling puts it back.
3. Open the launcher (`Super`, then type) and type `>aether` for Settings.

New to this? Read **[Getting started](docs/GETTING-STARTED.md)**. Questions, rices to share, bugs:
**[join the Discord](https://discord.gg/hGdR8GHPEM)**.

## ✦ The shells

Pick one in Settings, or take each part from a different one. These pictures are each shell's own look, from its
project; on Windows they come with your wallpaper and colours.

<table>
  <tr>
    <td align="center"><img src="installer/setup-ui/media/caelestia/desk.jpg" width="240"><br><b>Caelestia</b><br><sub>Aether's own shell</sub></td>
    <td align="center"><img src="installer/setup-ui/media/end4/desk.jpg" width="240"><br><b>end-4</b><br><sub>illogical-impulse</sub></td>
    <td align="center"><img src="installer/setup-ui/media/dms/desk.jpg" width="240"><br><b>DankMaterialShell</b><br><sub>Material 3, widgets</sub></td>
    <td align="center"><img src="installer/setup-ui/media/noctalia/desk.jpg" width="240"><br><b>Noctalia</b><br><sub>soft and quiet</sub></td>
  </tr>
  <tr>
    <td align="center"><img src="installer/setup-ui/media/zenith/desk.jpg" width="240"><br><b>Zenith</b><br><sub>dashboard + panels</sub></td>
    <td align="center"><img src="installer/setup-ui/media/ryoku/1.jpg" width="240"><br><b>Ryoku</b><br><sub>clean, big clock</sub></td>
    <td align="center"><img src="installer/setup-ui/media/serp/1.jpg" width="240"><br><b>Serpantinum</b><br><sub>wallpaper carousel</sub></td>
    <td align="center"><img src="installer/setup-ui/media/dss/1.jpg" width="240"><br><b>DarkShadowShell</b><br><sub>audio-reactive</sub></td>
  </tr>
</table>

**Port your own.** Aether settings › Quickshell configs › *Port a Linux shell*: paste a GitHub link (or pick a
folder) of any Quickshell shell. Aether gets it, applies the Windows fixes every Linux shell needs, compiles every QML
file and lists anything that still needs a hand. It runs as its own config; Super+Escape comes back to Aether. By hand:
`shell\assets\port-shell.ps1 -Url <link> [-Name <name>]`.

## ✦ What's new in 2.4

- **Radial menu** (opt-in, `Ctrl+Alt+Space`): a pie menu around the mouse in the spirit of
  [Kando](https://github.com/kando-menu/kando). It reads Kando's `menus.json` and themes as they are, opens with a
  shatter-into-depth effect, and has its own Tasks, Wallpapers, Media and Power panels that grow out of the menu.
- **New Aether Settings**: a splash opening, Aether colours taken from your wallpaper, a working preview, and live
  liquid glass that bends and softens what is behind the window.
- **AetherWM**: `Alt+1..9` land on desktop 1..9 of the monitor you are on; games are never tiled; the hotkey
  watchdog keeps `Alt+number` working; `Super+S` is free again.
- **Snipping tool** rebuilt: fast, no overlapping loops, Aether's milky animation.
- **Fixes**: Wi-Fi icon showing "no Wi-Fi" while connected, a file dragged from Explorer leaving its picture stuck on
  screen, the top notch now matches the bar, the desktop toast shows only on the active monitor, and
  #10 #13 #15 #17 #19 #21 #23 #25 #27.

## ✦ What you get

- **Real Linux shells.** Caelestia (Aether's own shell), end-4's illogical-impulse, DankMaterialShell, Noctalia, Ryoku,
  Zenith, Serpantinum and DarkShadowShell: their bars, docks, launchers, lock screens, OSDs, notifications and desktop
  widgets, ported to Windows.
- **Mix & match.** Take each part from a different shell: a DMS bar, a Noctalia dock, a Caelestia launcher, a Ryoku
  lock screen...
- **AetherWM.** Tiling that reads Hyprland's own config (`~/.config/hypr/hyprland.conf`): keybinds, gaps, borders,
  workspaces, window rules and animations (`windowsIn`, `windowsOut`, `windowsMove`, popin/slide/fade/genie). New
  windows open where your mouse is. There is also a niri-style scrolling mode (`aetherwm mode niri`). It comes
  ready to run: tick it in the installer, no Rust or build tools needed.
- **AetherStore.** Paste any Linux dotfiles repo and Aether picks out what works on Windows: Hyprland configs,
  kitty/foot/Alacritty themes as Windows Terminal profiles, fastfetch, Starship, Zen/Firefox themes, Hyprlock lock
  screens, wallpapers and whole Quickshell shells.
- **One settings center.** `>aether` opens Aether Settings from any shell.
- **Your own pieces.** Drop a QML file into `~/.config/caelestia/user` and it becomes a widget, panel, lock screen,
  dashboard tab or mod, reloaded live. Any `~/.config/quickshell/<name>` config runs like `qs -c <name>` on Linux.

## ✦ AetherWM from a terminal

```
aetherwm status
aetherwm start --hyprland      # or --niri, --infinitedesk
aetherwm reload                # after editing hyprland.conf
aetherwm stop
```

## ✦ In this repo

| Folder | What it is |
| --- | --- |
| `shell/` | Aether's Quickshell config: Caelestia for Windows, the ported shells, Aether Settings, the store engine |
| `engine/` | The Windows build of Quickshell that runs it all (fork of quickshell-windows) |
| `aetherwm/` | AetherWM, the tiling window manager (Rust) |
| `launcher/` | Starts, syncs and watches the shell |
| `cli/` | The command-line tool |
| `ryoku/` | The Ryoku port |
| `ports/` | Scripts and overrides that port each Linux shell |
| `store/` | AetherStore lists and previews |
| `installer/` | The installer |
| `tools/` | Small helpers |

Building needs Visual Studio 2022 (C++), Qt 6, Rust (GNU toolchain) and Go; the scripts in `ports/`, `installer/`
and `engine/` show the steps.

## Credits

Aether stands on these projects, go support them:
[Quickshell](https://github.com/outfoxxed/quickshell) ·
[quickshell-windows](https://github.com/nunreasonable/quickshell-windows) ·
[Caelestia](https://github.com/caelestia-dots/shell) ·
[end-4 / dots-hyprland](https://github.com/end-4/dots-hyprland) ·
[DankMaterialShell](https://github.com/AvengeMedia/DankMaterialShell) ·
[Noctalia](https://github.com/noctalia-dev/noctalia-shell) ·
[Ryoku](https://github.com/Ryoku-dev/ryoku) ·
[Zenith](https://github.com/zaeemali272/zenith-shell) ·
[Hyprland](https://github.com/hyprwm/Hyprland) ·
[Kando](https://github.com/kando-menu/kando) (the radial menu's ideas and menu format) ·
[komorebi](https://github.com/LGUG2Z/komorebi) by LGUG2Z, which AetherWM began as a fork of
(via [cipheroute's fork](https://github.com/cipheroute/komorebi)).

Licences: see [THIRD-PARTY.md](THIRD-PARTY.md).

## Licence

AGPL-3.0-or-later (`LICENSE`; the GPL-3.0 text it builds on is kept as `LICENSE-GPL-3.0`), except `aetherwm/` (Komorebi License 2.0.0, personal non-commercial use, see
`aetherwm/LICENSE.md`; LGUG2Z allows Aether to ship it ready-built, see `aetherwm/PERMISSION.md`), `engine/` (LGPL-3.0, like Quickshell), and ported code, which keeps its own licence (DMS and
Noctalia MIT, DarkShadowShell MIT, serpantinum AGPL-3.0, Zenith public domain, `tools/m3shapes` Apache-2.0).

The old native ImGui Aether (v1.x) is on the [`native-v1`](https://github.com/crszy/aether/tree/native-v1) branch.
