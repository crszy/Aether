#pragma once

// A tray icon on Windows has no menu to read: its app shows one when the icon is right clicked. These
// functions let that menu open invisibly, so the shell can draw its entries itself.

#include <functional>
#include <optional>

#include <qlist.h>
#include <qstring.h>
#include <qt_windows.h>

namespace qs::windows::services::systray {

struct CapturedEntry {
	QString text;
	bool separator = false;
	bool enabled = true;
	bool checked = false;
	bool radio = false;
	bool submenu = false;
	QList<CapturedEntry> children;
};

// Menu item text without its mnemonic markers and accelerator column.
QString cleanMenuText(const QString& raw);

// Calls `open`, waits for the popup menu process `pid` shows, reads it and closes it. Blocks, so run it off
// the GUI thread. Empty if no Win32 menu with readable text appeared (whatever the app showed is left
// visible), or if another menu operation is running, in which case `open` isn't called.
std::optional<QList<CapturedEntry>>
captureMenu(DWORD pid, const std::function<void()>& open, int timeoutMs = 800);

// One level of the way to an entry: its position in the menu, separators included, and its text.
struct MenuStep {
	int index = 0;
	QString text;
};

// Opens the menu again and clicks the entry at `path`, submenus first. An entry is only clicked while it is
// enabled and still reads as it did; otherwise the menu is closed and nothing happens. `beforeClick` runs
// once the entry is found, just before it is clicked. Blocks.
bool replayMenuSelection(
    DWORD pid,
    const std::function<void()>& open,
    const QList<MenuStep>& path,
    const std::function<void()>& beforeClick = {},
    int timeoutMs = 800
);

} // namespace qs::windows::services::systray
