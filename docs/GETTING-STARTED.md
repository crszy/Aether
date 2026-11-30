# Getting started with Aether

New to Linux-style desktops? This page covers the first ten minutes.

## 1. Install

1. Download **AetherSetup.exe** from the [latest release](https://github.com/crszy/aether/releases/latest).
2. Run it and click through. Anything Aether replaces is backed up, and uninstalling puts it back.
3. When it finishes, click **Open Aether**. The first time, a setup panel asks which look you want.
   Pick one; you can change everything later.

## 2. The keys you need

`Super` is the Windows key.

| Keys | What it does |
| --- | --- |
| `Super` (tap) | Launcher: type to find apps, files and commands |
| `Super+I` or type `>aether` in the launcher | Aether Settings |
| `Super+Comma` | The look/rice panel (pick shells, bars, docks) |
| `Super+A` | Dashboard |
| `Super+W` | Wallpaper picker (press again for the next one, `Enter` to use, `Esc` to cancel) |
| `Super+Escape` | Power menu |
| `Alt+Tab` / `Super+Tab` | Window switcher / every open window in a grid |
| `Super+Return` | Terminal |

Change or add shortcuts in **Settings > Shortcuts**. Windows keeps `Super+L` for locking the PC, so a
Hyprland `SUPER, L` bind works as `Alt+L` instead.

## 3. Change how it looks

- **Whole look:** `Super+Comma`, then pick a preset. Every piece (bar, dock, launcher, lock screen...) can come
  from a different shell.
- **Wallpaper:** `Super+W`. If you use Wallpaper Engine, its wallpapers show up in the picker too.
- **Colours:** type `>scheme` in the launcher to switch colour schemes.

## 4. Tiling windows (optional)

AetherWM arranges windows for you, like Hyprland on Linux. It is off until you turn it on:

```
aetherwm start --hyprland
aetherwm stop
```

It reads `%USERPROFILE%\.config\hypr\hyprland.conf`. After editing that file, run `aetherwm reload`.
If you have never used a tiling window manager, try it for a few minutes, then `aetherwm stop` if it is not for you.

## 5. If something goes wrong

- **The bar or panels vanished:** open the launcher (`Super`) and type `>aether`, or run Aether again from the
  Start menu. It restarts the shell.
- **Games:** Aether does not hook into games. If a game misbehaves, close Aether from the tray and tell us.
- **Bugs and help:** [Discord](https://discord.gg/hGdR8GHPEM) or GitHub issues. Say what you did, what you
  expected and what happened. A screenshot helps.

## 6. Uninstall

Settings > Apps > Aether > Uninstall, like any other program. Your backed-up Windows settings are restored.
