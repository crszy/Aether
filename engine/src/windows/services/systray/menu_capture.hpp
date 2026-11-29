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
	QList<CapturedEntry> children;
};

// Menu item text without its mnemonic markers and accelerator column.
QString cleanMenuText(const QString& raw);

// Calls `open`, waits for the popup menu process `pid` shows, reads it and closes it. Blocks, so run it off
// the GUI thread. Empty if no Win32 menu with readable text appeared (whatever the app showed is left
// visible), or if another menu operation is running, in which case `open` isn't called.
std::optional<QList<CapturedEntry>>
captureMenu(DWORD pid, const std::function<void()>& open, int timeoutMs = 800);

} // namespace qs::windows::services::systray
