#include "tray_menu.hpp"
#include <utility>

#include <qlist.h>
#include <qnamespace.h>
#include <qobject.h>

#include "../../../core/qsmenu.hpp"
#include "menu_capture.hpp"

using qs::menu::QsMenuButtonType;

namespace qs::windows::services::systray {

TrayMenuEntry::TrayMenuEntry(CapturedEntry data, QObject* parent)
    : QsMenuEntry(parent)
    , data(std::move(data)) {}

// Win32 doesn't say whether an unchecked item can be checked, so only checked ones get a button.
QsMenuButtonType::Enum TrayMenuEntry::buttonType() const {
	if (!this->data.checked) return QsMenuButtonType::None;
	return this->data.radio ? QsMenuButtonType::RadioButton : QsMenuButtonType::CheckBox;
}

Qt::CheckState TrayMenuEntry::checkState() const {
	return this->data.checked ? Qt::Checked : Qt::Unchecked;
}

void TrayMenuEntry::removeChildren() {
	while (!this->mChildren.valueList().isEmpty()) {
		auto* child = this->mChildren.valueList().last();
		this->mChildren.removeAt(this->mChildren.valueList().size() - 1);
		child->deleteLater();
	}
}

TrayMenuHandle::TrayMenuHandle(QObject* parent): QsMenuHandle(parent) {}

void TrayMenuHandle::setEntries(const QList<CapturedEntry>& entries) {
	this->clear();
	this->addEntries(&this->root, entries, {});
}

void TrayMenuHandle::addEntries(
    TrayMenuEntry* parent,
    const QList<CapturedEntry>& entries,
    const QList<MenuStep>& path
) {
	for (qsizetype i = 0; i < entries.size(); i++) {
		const auto& data = entries.at(i);
		auto* entry = new TrayMenuEntry(data, parent);

		auto entryPath = path;
		entryPath.append({.index = static_cast<int>(i), .text = data.text});

		if (!data.children.isEmpty()) {
			this->addEntries(entry, data.children, entryPath);
		} else if (!data.separator && data.enabled) {
			QObject::connect(entry, &qs::menu::QsMenuEntry::triggered, this, [this, entryPath] {
				emit this->selected(entryPath);
			});
		}

		parent->addChild(entry);
	}
}

} // namespace qs::windows::services::systray
