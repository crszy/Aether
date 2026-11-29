#pragma once

// A tray icon's captured menu, in the shape QsMenuOpener reads.

#include <qlist.h>
#include <qobject.h>
#include <qstring.h>
#include <qtclasshelpermacros.h>
#include <qtmetamacros.h>

#include "../../../core/model.hpp"
#include "../../../core/qsmenu.hpp"
#include "menu_capture.hpp"

namespace qs::windows::services::systray {

class TrayMenuEntry: public qs::menu::QsMenuEntry {
	Q_OBJECT;

public:
	explicit TrayMenuEntry(CapturedEntry data, QObject* parent);

	[[nodiscard]] bool isSeparator() const override { return this->data.separator; }
	[[nodiscard]] bool enabled() const override { return this->data.enabled; }
	[[nodiscard]] QString text() const override { return this->data.text; }
	[[nodiscard]] qs::menu::QsMenuButtonType::Enum buttonType() const override;
	[[nodiscard]] Qt::CheckState checkState() const override;
	[[nodiscard]] bool hasChildren() const override { return !this->data.children.isEmpty(); }
	[[nodiscard]] ObjectModel<QsMenuEntry>* children() override { return &this->mChildren; }

	void addChild(TrayMenuEntry* child) { this->mChildren.insertObject(child); }
	void removeChildren();

private:
	CapturedEntry data;
	ObjectModel<QsMenuEntry> mChildren {this};
};

class TrayMenuHandle: public qs::menu::QsMenuHandle {
	Q_OBJECT;

public:
	explicit TrayMenuHandle(QObject* parent);

	[[nodiscard]] qs::menu::QsMenuEntry* menu() override { return &this->root; }

	void setEntries(const QList<CapturedEntry>& entries);
	void clear() { this->root.removeChildren(); }

signals:
	// An entry the shell triggered, as the way to it from the top of the menu.
	void selected(const QList<qs::windows::services::systray::MenuStep>& path);

private:
	void addEntries(
	    TrayMenuEntry* parent,
	    const QList<CapturedEntry>& entries,
	    const QList<MenuStep>& path
	);

	TrayMenuEntry root {CapturedEntry(), this};
};

} // namespace qs::windows::services::systray
