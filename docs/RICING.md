# Ricing Aether

A rice is a look: where the bar sits, how tall it is, which shell draws what, what colours everything takes.
On Hyprland that is one `hyprland.conf`; on YASB it is one `config.yaml`; on Aether it is one file:

```
%USERPROFILE%\.config\caelestia\rice.conf
```

Edit it, save it, and the desktop changes at once. You can also edit it in **Aether Settings → Rice**, which lists
every key with what it does, in plain English, and can copy the desktop you have now into the file.

If you have never opened a config file before: Settings → Rice → pick a **recipe** (Minimal, Gruvbox, Catppuccin
islands, Frosted glass). It fills the file, applies it, and then you change one line at a time. Nothing there can
break Windows, and every recipe can be replaced by another.

---

## The format

```
# a line starting with # is a comment
bar.style = floating
bar.barHeight = 34
bar.barOpacity = 0.8
bar.center = clock
bar.end = music, tray, volume, notifs, power
windows.mixBar = aether
colours.scheme = gruvbox
```

* `key = value`, one per line. Spaces around `=` do not matter.
* A comment must be a **whole line** starting with `#` (or `;`). There are no end-of-line comments, so
  `windows.barColour = #ff8800` is safe.
* Lists are comma separated: `bar.end = tray, volume, power`. `[]` or nothing means empty.
* Booleans are `true` / `false` (`on` / `off` / `yes` / `no` work too).
* Numbers are bare: `34`, `0.8`.
* An unknown key, a wrong value or a typo is reported with its line number and **that line only** is skipped -
  a broken rice never half-applies. The errors appear at the top of Settings → Rice.

The first word of a key says which file it belongs to, so you never have to know where anything is stored:

| Prefix | What it is | File it writes |
| --- | --- | --- |
| `bar.` `dock.` `dash.` | The Aether bar, dock and dashboard (the look you see by default) | `~/.config/caelestia/aether-bar.json` |
| `windows.` | Which shell draws each part, title bars, glass, lock, picker | `~/.config/caelestia/windows.json` |
| `caelestia.<part>.` | Caelestia's own options, when Caelestia draws that part | `~/.config/caelestia/<part>.json` |
| `colours.` | The colour scheme | `caelestia scheme set` |

Everything is applied live. There is no reload command and no restart.

---

## What you can write

`Settings → Rice → What you can write` is the authoritative list, with the current value of every key next to it and
an **Add** button that puts the line in the file for you. The short version:

### The bar you see (`bar.`)

| Key | What it does |
| --- | --- |
| `bar.style` | `floating`, `full`, `islands`, `notch`, `minimal` |
| `bar.position` | `top`, `left`, `right` |
| `bar.barHeight` | height in pixels |
| `bar.barOpacity` | `0.4` see-through … `1` solid |
| `bar.gap` | space to the screen edge, for a floating bar |
| `bar.radius` | corner roundness in pixels |
| `bar.reserve` | keep windows from sliding under the bar |
| `bar.autoHide` | hide until the pointer touches the edge |
| `bar.barMenu` | right-click menu on the bar |
| `bar.islandEach`, `bar.islandGap` | `islands` style: a pill per widget, and the space between them |
| `bar.notchColor`, `bar.notchBanner` | `notch` style: `black` / `bar` / `accent`, banners out of the notch |
| `bar.rail`, `bar.railRight`, `bar.railWidth`, `bar.railStyle` | the side rail |
| `bar.start`, `bar.center`, `bar.end` | the widgets, in order: `clock, music, sysmon, tray, volume, network, notifs, power` |
| `bar.clock24h`, `bar.clockDate`, `bar.workspaces`, `bar.wsNumbers` | the clock and the workspace dots |
| `bar.trayCompact` | only a tray arrow, icons in a small panel |

### The dock (`dock.`)

| Key | What it does |
| --- | --- |
| `dock.dock` | a dock of your apps |
| `dock.dockPos` | `bottom` or `left` |
| `dock.dockIcon` | icon size in pixels |
| `dock.dockMagnify` | icons grow under the pointer |
| `dock.dockRunning` | show running, unpinned apps |
| `dock.dockKeep` | stay out instead of hiding at the edge |
| `dock.dockHere` | stay on the current workspace |
| `dock.dockApps` | pinned app ids, comma separated |

### Which shell draws what (`windows.`)

`windows.mixBar`, `windows.mixLauncher`, `windows.mixNotifs`, `windows.mixOsd`, `windows.mixLock`,
`windows.mixWallpaper`, `windows.mixDock`, `windows.mixDesktopWidgets`

Each takes one of `aether, caelestia, noctalia, dms, zenith, end4, ryoku, serp, dss, off` (the widget one also
takes a comma list). This is the *whole* reason a rice can look like several shells at once:

```
windows.mixBar = aether
windows.mixLauncher = dms
windows.mixNotifs = end4
windows.mixLock = caelestia
windows.mixDock = aether
```

Also here: `windows.titleBars` (`system`, `themed`, `strip`, …), `windows.glass` (`off` or `liquid`),
`windows.barColour` (`#rrggbb` or `""`), `windows.aetherColours` (`aether` or `scheme`),
`windows.nexusOpacity`, `windows.nexusBackdrop`, `windows.lockStyle`, `windows.lockBlur`,
`windows.pickerStyle`, `windows.distro`.

### Colours (`colours.`)

```
colours.scheme = gruvbox
colours.flavour = hard
```

Schemes: `aether, caelestia, catppuccin, darkgreen, dracula, everblush, everforest, gruvbox, nord, oldworld,
onedark, rosepine, shadotheme, solarized, tokyonight, dynamic`. Flavours: catppuccin `frappe|latte|macchiato|mocha`,
gruvbox and everforest `hard|medium|soft`, rosepine `dawn|main|moon`, darkgreen `hard|medium`.

### Caelestia's own parts (`caelestia.`)

Used when Caelestia draws that part. Examples:

```
caelestia.appearance.font.scale = 1.1
caelestia.appearance.rounding.scale = 1.4
caelestia.bar.persistent = true
```

The rule is `caelestia.<part>.<option>`, where `<part>` is the file name without `.json` (`bar`, `appearance`,
`general`, `launcher`, `notifs`, `dashboard`, `lock`, `osd`, `session`, `sidebar`, `utilities`, `border`,
`background`, `taskbar`, `paths`). Every option of every part is in that part's own JSON file, so
`~/.config/caelestia/bar.json` is the list of what `caelestia.bar.` can take.

---

## Sharing a rice

```
# on your PC
Settings → Rice → Copy (share it)

# on theirs
paste it into Settings → Rice → Edit it here, press Save
```

`Capture my desktop` writes the values you have right now into the file, so "share what I have" does not depend on
remembering what you changed. It is plain text: a gist, a Discord code block, a paste in a forum all work.

Things that are *not* a line in the file stay where they are: wallpapers are files (`~/.config/caelestia/paths.json`
holds the folder), and lists of objects - Caelestia's bar widget entries, desktop-widget sets - live in their own
part files, because a line holds one value. The Rice page says so, and links to the pages that own them.

---

## When it does not do what you meant

* **A line is listed as an error.** The number tells you which one. Usually a typo in the key
  (`bar.barHieght`), a value the option does not take (`bar.style = floatingg`), or a key from another part
  (`dock.barHeight`). The rest of the file still applied.
* **Nothing changed.** Check `windows.mixBar`: if it is not `aether`, the bar on screen belongs to another shell,
  and `bar.*` lines configure Aether's bar, which is not shown. Settings → Rice → the bar's own page says which
  shell is in use.
* **It changed but looks wrong.** `bar.barOpacity = 1` with `windows.glass = liquid` is a solid bar over glass
  panels; those two are independent. Recipes are a good way back to something known.
* **Going back.** Settings → Rice → `Undo my edits` reloads the file from disk. A recipe can always be replaced by
  another; `Minimal` is the closest to stock.

The same file is listed at the top of the "Your config files" window on first start, and under
**Store → Quickshell configs** you can install a whole Quickshell config from a link - a different thing: that
replaces the shell, while a rice dresses the shell you have.

## Doing it without typing

Settings > Rice is the same file with controls instead of text. Nothing here needs a keyboard:

- **Wallpaper** - the folder, a grid of every picture and video in it (click one to use it), and a row per
  surface: **Desktop**, **Launcher**, **Lock screen**. Pick a picture, then "Use the picked one" on the surface
  that should show it. A video (mp4, webm, mkv, mov) plays as a **live wallpaper**; the lock screen plays it too.
- **Your bar and dock** - the widgets are chips. Drag one from the palette into Start, Middle or End; drag it
  out again to remove it; the order you leave them in is the order on screen. A click does the same thing without
  dragging (a palette chip joins the end, a bar chip leaves). Under the widgets is **your apps**: drag any app of
  the machine onto a bar zone and it becomes an icon button there, or onto the dock card and it is pinned to the
  dock. An app dragged off the bar into the dock moves there, and one dragged out of the dock lands on the bar -
  the same app, either surface.
- **Everything else** - each option is the control it deserves: a picker for the ones with a fixed set of
  answers (`bar.style`, `colours.scheme`, `windows.mixBar` ...), a switch for on/off, a slider for numbers, colour
  swatches for colours, a field for free text. Every click writes its line in the file and is live at once - there
  is no Save button because there is nothing to save.

"Show the file" at the bottom is the raw text, for people who would rather type. Both edit the same file, so a
rice made with clicks is still a rice you can copy, share and hand-edit.

### The wallpaper keys

| key | what it does |
| --- | --- |
| `wall.folder` | the folder the picker reads (pictures and videos, subfolders included) |
| `wall.desktop` | the wallpaper behind everything - a picture, or a video for a live wallpaper |
| `wall.launcher` | the wallpaper while the launcher is open (empty = the desktop's own) |
| `wall.lock` | the lock screen's wallpaper (empty = the desktop's own) |

```conf
wall.folder = D:/wallpapers
wall.desktop = D:/wallpapers/forest.jpg
wall.launcher = D:/wallpapers/launcher.mp4     # a different, moving backdrop for the launcher
wall.lock = D:/wallpapers/lock.png
```

## The studio

Walking into **Settings > Rice** grows the window to the whole screen, plays a short opening pass (a ring, the
option count, a bar filling), then hands the page all of the room. **Done** in the top-right corner - or Esc, or
walking to another section - folds it back to the size and place it had.

Down the left is the **rail**: a menu of sections, the way serpantinum's guide and DMS's hub put theirs, drawn as
Material 3's navigation drawer (the active row is a pill of `secondaryContainer`, the icons are the same Material
Symbols the rest of the shell uses). It names Overview, Start here, How it looks, Wallpaper, Bar and dock and
Recipes, then *every part* of the file with the number of options it holds (Aether's bar and dock 48, Windows mixing
111, Appearance 54, ...). Click one and the page keeps only that; click Overview for the whole page again. It is a
table of contents, not a set of submenus - every part is named on screen, and no option is more than one click away.
One line per row: the name, then its count on the right before the chevron, so a list of twenty-odd parts scans
as a menu instead of a wall of two-line entries.

The page header carries the page's own name and one line under it, with the search on the right - the rail
says "Rice studio", the header says where you are. The content column stops at 1260 px and sits against the rail,
so a full-screen window does not stretch a settings page into a dashboard.

With Overview picked, the page reads top to bottom:

- **Your desktop** - one picture, not four cards: your wallpaper, the real bar across its edge and the real dock on
  its edge. The bar is the bar's own `BarWidget` component for every id in `aether-bar.json` (its height, spacing,
  look and glass), so every icon, number and badge is the one the bar itself renders - the workspace pill and dots,
  the clock and date, the playing cover and title, CPU and memory, the tray, the unread badge, the volume. The dock
  is the shelf the shell drops apps into, on the edge `dock.dockPos` names, reading `windows.mixDock` (Aether's own,
  DarkShadowShell's, or the one switch that turns Aether's on plus a line saying why). Both are `bare` inside the
  stage - no card, no second wallpaper, no labels - so what you see is the two things you actually see. Nothing in
  it is clickable: a preview must not open a panel. Below it, the launcher and the lock screen sit side by side:
  `LauncherPreview.qml` draws the launcher panel at the numbers the launcher itself uses (620 px wide, 18 px
  corners, a 50 px search field, 48 px rows, five of its eight lines) with your own desktop entries in it - their
  names, their icons, the row it would have picked in white - and follows `windows.mixLauncher`, so DarkShadowShell's
  Rofi card (search at the top, near-black, one white row) is drawn as that card and Caelestia's list (search at the
  bottom, M3 surface) as that one. The lock card shows its wallpaper, the clock and the date.
- **Three choices** - three rows, not three cards: the colours, the wallpaper, the bar and dock, each with its
  current value and one button that opens that page. Nothing below it is needed to get a desktop you like.
- **Every part** - the 22 parts as a two-column list with their live counts, plus All options. One click each: the
  rows are the navigation, so the overview never opens as a wall of 365 options.

The option wall is a page of its own - a part, All options, or a search. Every part is open when you arrive, because
the page is the list of what the shell can do; click a card's header to fold that one part, or **Fold every part** at
the right of the wall to fold the lot back to names and counts. A search opens whatever it matches by itself.
- **Every option** - *every* option every store holds, one row each, grouped under the part that owns it
  (Aether's bar and dock, the window mixing, Caelestia's appearance / launcher / lock / notifications / taskbar,
  DarkShadowShell's bar, the colour scheme). The grouping wears serpantinum's shape: one rounded card per part on
  a faint wash, a header with the part's icon, name, file and count, then a row per option with a hairline
  between them - no boxes inside boxes. A part with more than a dozen options is split into named sections
  (Aether's bar: The bar, Rail, Notch, Island, Clock, Workspaces and desks, Tray and lyrics, Wallpapers, Dock;
  the window mixing: Which shell draws what, Game mode, Lock screen, Launcher and pickers, Radial menu, Control
  centre, Splash, Title bars, Distro mode, Window managers, Wallpaper and glass; appearance: Fonts, Animation,
  Rounding and spacing, Transparency, Scale), each a small caps label with the hairline above it - a short part
  stays one list, because a header over three rows is noise. A row reads like a setting in serpantinum's own guide: name and what it
  does on the left, the control on the right edge, so a column of rows scans straight down. Chips for a fixed set
  of answers (right-aligned, the active one tinted with your accent rather than filled), a switch for on/off, a
  slider for a number, swatches for a colour, a field for text. Nothing is a key you have to type.
  The list is generated from the config files themselves (`tools/gen-rice-all.ps1` -> `services/riceAll.js`), so a
  key added to any of them shows up here without anybody writing it down twice.
- **Wallpaper** - the folder, the grid of pictures and videos, and one row per surface.
- **Your bar and dock** - the chips you drag between Start, Middle and End and onto the dock, plus every app on
  the machine as a chip to drag in.

The small window (not the studio) also carries **Rice** - the file itself: where it is, what the last read did, and
Undo / Open in an editor / Copy / Capture - and **Start from a recipe**, four whole looks to start from. The studio
leaves both out: the same file card and recipes sit in the window, and the page has room instead for the list.

The search box at the top of the studio filters the rows: type `font`, `islandgap`, `lock` and only the matching
rows stay, under their part's banner and their section, with counts. The search box in the window's header does the same from
anywhere in Settings - its results include the options themselves, and picking one walks to the Rice tab and
scrolls that tile into view with a highlight.

### Apps on the bar

An app can sit on the bar with the widgets: its id with `app:` in front, in any of the three zones.

```conf
bar.start = logo, workspaces, app:firefox
bar.end = music, tray, app:code, volume, power
```

The id is the one the launcher and the dock use (Settings > Rice lists every app as a chip, and dragging one into a
zone writes this line for you). An app on the bar draws its own icon and opens with a click; an icon Windows will
not give us draws a generic apps glyph instead of a blank. Dragging a bar chip onto the dock card moves it there
(`dock.dockApps`), and dragging one out of the dock onto a zone does the reverse.

### Borrowing another shell's bar

`dss.` writes into DarkShadowShell's own bar file (`~/.config/rice/bar.json`), so a DSS bar plugged in with
`windows.mixBar = dss` can be tuned from the same page:

```conf
windows.mixBar = dss
dss.height = 37
dss.opacity = 0.42
dss.island_weather = true
```

### The four pages that explain themselves

A control is a name and a line saying what it changes, not a bare switch. The bar page is the clearest case:

- **Bar and dock** - shape (`floating`, `full`, `islands`, `notch`, `minimal`), edge, thickness, distance from the
  edge, corner rounding, solidity, keep-windows-out, fullscreen hide, auto-hide, right-click menu; clock (24 h,
  date), numbered desktops, desktop-name toast, tray (compact or hidden); dock on/off, edge, icon size, magnify,
  running dots, pinned, every desktop. The values are the live ones (`aether-bar.json` via `AetherBarConfig`), and
  the drag chips are underneath for arranging what the bar holds.
- **Dashboard** - Aether's dashboard opens from its card. Caelestia's five tabs are switches; tabs of your own are
  files in `~/.config/caelestia/user/dashboard`, and three presets write them for you: a terminal running
  `fastfetch`, a plain terminal, and a picture or looping video card.
- **Lock screen** - Caelestia's lock or any file in `~/.config/caelestia/user/lock` (`AetherLock`, `Hyprlock`,
  yours), each with what it looks like, a preview and one button to use it; blur, clock, media, lock-on-start and
  lock-with-Windows; its own wallpaper (`wall.lock`, empty = the desktop's).
- **Keyboard** - every shortcut of yours from `keybinds.json` in words, with Remove; adding is pick the modifiers,
  press one key, pick what it opens. Windows reloads the file on save.

### Video wallpapers

A video in the wallpaper folder plays on the desktop, muted and looping, on every monitor that shares the
wallpaper. There are no colours to sample from it, so the scheme you have stays; a picture brings dynamic colours
back. `wall.desktop`, `wall.launcher` and `wall.lock` all take a video path, and `Alt+W` / `Alt+Shift+W` step
through videos like pictures.
