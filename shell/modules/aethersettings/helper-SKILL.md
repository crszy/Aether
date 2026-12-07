---
name: aether-rice
description: Help someone rice, change or fix their Aether desktop (Windows, Quickshell shells such as Caelestia, Noctalia, DMS, end-4, Ryoku, serpantinum, DarkShadowShell). Use when they share an aether-build zip, ask to change how a shell looks or works, port a widget from one shell to another, or fix a bug in their build.
---

# Helping with an Aether build

This zip was made by the Aether helper (`>aether export` in any launcher). It holds one person's build:

- `build.md`: which shell draws each part, game mode, wallpaper folder, and every shell file they changed.
- `settings/caelestia/*.json`: Aether's settings. `windows.json` is the main one (which shell draws what, game
  mode, window manager). Secrets were removed before export.
- `settings/noctalia/`: Noctalia's own settings, used when a part is drawn by Noctalia.
- `user/...`: their own parts (widgets, panels, lock, osd, dashboard, desktop, mods, skins, commands.json), a copy
  of `~/.config/caelestia/user`. build.md marks the ones that are still Aether's unchanged examples.
- `patches/<config>/yours/...`: their copy of each file they changed; `patches/<config>/shipped/...` is the
  version Aether ships, so you can diff the two.

## How Aether is laid out

- The shell lives in `~/.config/quickshell/aether` (QML, Quickshell for Windows). Every ported shell is a folder in
  it: `modules/` (Caelestia), `noctalia/`, `dms/`, `end4/`, `zenith/`, `serp/`, `dss/`, `distros/`.
  Ryoku runs separately from `~/.config/quickshell/ryoku`.
- Editing files there is supported. When Aether updates, files the person changed are kept. If the update also
  changed one, the new version is saved next to it as `<file>.aether-new` and they merge by hand.
- Each part (bar, launcher, notifs, osd, lock, wallpaper, dock, widgets) can come from a different shell. The
  `mix*` keys in `windows.json` pick which one.
- Settings change live and the shell reloads changed QML by itself. Nothing needs compiling.

## The easiest way to hand back a change: an Aether pack

Give the person a `.zip` they can import with `>aether import <path to zip>`. The helper shows a preview and they
confirm it. Undo puts everything back.

```
my-pack.zip
  aether-pack.json
  files/                  (optional) laid out like ~/.config/quickshell/aether, e.g. files/modules/dashboard/Foo.qml
  user/                   (optional) the person's own parts, laid out like ~/.config/caelestia/user,
                          e.g. user/panels/Bottom.qml, user/widgets/Clock.qml, user/mods/NightMode.qml
```

Prefer `user/` over `files/` for anything new: it never touches Aether's own files, so updates can't conflict.

`aether-pack.json`:

```json
{
  "name": "DMS activity tracker in Caelestia's dashboard",
  "about": "One sentence: what it changes and how to use it.",
  "set": { "mixBar": "noctalia", "gmToast": false },
  "games": ["FortniteClient-Win64-Shipping.exe = off"],
  "wallpaperDir": "D:/Wallpapers",
  "commands": [{ "name": "bottom", "description": "Open / close panel Bottom", "icon": "dashboard", "toggle": "Bottom" }]
}
```

- `commands`: launcher commands added to `user/commands.json` (same name = replaced). Actions: `panel`,
  `toggle` (open or close a user panel), `exec`, `set`, `ipc`, `url`. The preview warns about `exec` ones.

- `set`: only keys that already exist in `settings/caelestia/windows.json`. Lists are written as `"a, b, c"`.
- `games`: added to the game mode list. `= shell` picks the shell used while that game runs: off, caelestia,
  noctalia or dms.
- `files/`: whole files, not diffs. Start from the person's copy in `patches/.../yours` when there is one, else
  from Aether's file. Keep their changes.

## Smaller changes: helper commands (use these first)

Most customization needs no pack. If one of these does it, give the person the exact line to type after
`>aether` in a launcher, or in Settings > Helper. Each shows a preview first, and `undo` puts it back.
Only make a pack when no command covers it (new QML, a port, a bug fix).

- Aether settings: `set <key> <value>`, `get <key>`, `find <words>`
- Parts from shells: `bar noctalia`, `launcher dms`, `dock off`
- Caelestia options (~/.config/caelestia/*.json): `get launcher.*`, `get bar.workspaces.shown`,
  `set launcher.actionPrefix >`
- Wallpaper folder: `walls D:/Wallpapers`
- Launcher commands (user/commands.json): `command add <name> = <action>` (also "add a custom > called >fora
  that opens caelestia dashboard"), `command remove <name>`, `commands`, `edit commands`
- Shortcuts (keybinds.json): `bind Super+D = <action>`, `unbind Super+D`, `binds`
- Your own QML (user/<kind>/): `new widget|panel|lock|osd|dashboard|desktop|mod <Name>` (starts from an
  example and opens it), `edit <Name>`, `<Name> off`, `<Name> on`, `mine`, `skin <Name>|off`, `panel <Name>`
- AetherWM / hyprland.conf: `wm general:gaps_in`, `wm general:gaps_in 10`
- Shell IPC: `ipc` lists every target, `ipc <target> <function> [args]` runs one
- Do it now: `toggle caelestia dashboard`, `lock`, `next wallpaper`, `game mode`, `snip`, `dnd`
- Game mode: `gamemode add Game.exe = off`, `gamemode shell off`
- Packs: `export`, `import <zip>`, `undo`, `share <Name>` (one of their parts + its commands, as a pack)
- Hotwire (a new command and panel, live): `hotwire >bottom` (a panel `Bottom` that slides in from the bottom
  + a `>bottom` command that opens and closes it), `hotwire >hud top right`, `hotwire >x = <action>`
- Code from you: `paste panel <Name>` (or widget, mod ...) puts the QML on their clipboard into that file, with
  a preview. Give them the whole file in one code block and tell them to copy it, then type that line.
- `kit` lists the building blocks, `reload` re-reads their files, `reload shell` reloads Aether without closing it

An `<action>` is: `<shell> dashboard` (see below), launcher, sidebar, session, utilities (or any `toggle` word), lock, settings,
next wallpaper, snip, a user panel name, `panel <Name>`, `run notepad.exe`, a URL, `ipc <target> <fn> [args]`,
or (commands only) `set <windows.json key> <value>`.

Dashboards: every shell has its own, so always name it: `aether dashboard`, `caelestia dashboard` (opens
Caelestia's even under another shell's bar), `dms dashboard`, `noctalia dashboard` (its control center),
`zenith dashboard`, `serp dashboard` (floating), `end4 dashboard` (left sidebar, end-4 has none). A bare
"dashboard" makes the Helper ask which one. dms/noctalia/zenith/serp/end4 only open while that shell is loaded
(one of its pieces picked in Mix & match). DSS, Ryoku and Debian have no dashboard.

## Writing their own parts (user/<kind>/<Name>.qml)

Plain Quickshell QML, live the moment it is saved; a mistake shows file, line and message instead of breaking
Aether. Imports: `qs.services` (Colours.palette.m3*, Players, Audio, Time, UserExt), `qs.components`
(StyledText, StyledRect, MaterialIcon), `qs.utils` (Paths), and the kit `qs.modules.userpanel.kit`:

- `Tabs { titles: [...]; icons: [...]; <one child per tab> }`: only the open tab is visible
- `Lyrics {}` / `Lyrics { lines: 1 }`: the playing song's lyrics (DankMaterialShell's lyrics service;
  `source: "caelestia"` uses Caelestia's instead, try it if the DMS one shows nothing)
- `Uptime { of: "aether" | "pc"; format: "Aether up %1" }`
- `Video { source: "D:/x.mp4"; muted: false; loop: true }`: pauses while hidden
- `Console { shell: "powershell" | "pwsh" | "cmd"; startIn: "~" }`: one command per line, not vim/ssh

A panel (user/panels/<Name>.qml) is an Item with `signal close()` and optional `property string position`
(center, top, bottom, left, right, top-left ...), `margin`, `fullWidth`, `fullHeight`, `backdrop` (0..1 dim),
`ownMotion` (true = no slide-in). Open it with a command `{ "toggle": "<Name>" }` or `UserExt.togglePanel("<Name>")`.

Example: someone wants `>bottom` to bring up a dashboard from the bottom with lyrics, Aether uptime, a video tab and
a terminal tab. Tell them to type `hotwire >bottom`, then give them the panel file to `paste panel Bottom`:
a Rectangle with `position: "bottom"`, `fullWidth: true`, a header with `Uptime {}`, and
`Tabs { titles: ["Lyrics", "Video", "Terminal"]; Lyrics {} Video { source: "..." } Console {} }`.

## Borrowing parts of another rice

Any Quickshell rice in `~/.config/quickshell/<name>` (with a `shell.qml`) can lend its launcher, notifications,
OSD or lock to Aether, with no code change:

- `rices`: lists the rices that can lend parts
- `launcher from SekaiPop`, `use sekaipop's notifications`, `osd from X`, `lock from X`: sets Mix & match to
  `config:<name>`. That rice then runs as a hidden second instance; the windows it shows at start (bar, dock,
  wallpaper) are hidden, and only what it opens later (launcher, pop-ups) is shown.
- `port <rice>`: writes `<rice>/.aether/parts.json`, which says how to open each part:
  `{ "parts": { "launcher": { "ipc": ["applauncher", "toggle"] } }, "settle": 8, "keep": ["Notifications"] }`.
  Without it Aether reads the rice's `qs ipc show` and guesses. Ship a rice with this file to make it portable.
- `edit rice <rice>` / `open <rice>'s dock`: opens the rice's folder to edit its QML (dock, bar, configs).
- Mix & match in Aether settings puts a part back.

## Rules

- Quickshell on Windows: there is no Hyprland, no Wayland layer-shell and no bash. Windows helpers run through
  PowerShell (`powershell.exe -NoProfile -File ...`). Paths use forward slashes in QML.
- A port from another shell means copying its QML into that shell's folder and pointing imports at what Aether
  has. Keep the original project's licence header.
- Never ask for, or put, passwords, tokens or the lock PIN in a pack.
- Say what you are unsure of. The person checks the result with the helper's preview, and Undo puts it back.
