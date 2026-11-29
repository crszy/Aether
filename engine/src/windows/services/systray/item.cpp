#include "item.hpp"

#include <qcoreapplication.h>
#include <qimage.h>
#include <qlogging.h>
#include <qloggingcategory.h>
#include <qnamespace.h>
#include <qobject.h>
#include <qpixmap.h>
#include <qpointer.h>
#include <qsize.h>
#include <qstring.h>
#include <qt_windows.h>
#include <qthreadpool.h>
#include <qtimer.h>
#include <qtypes.h>
#include <quuid.h>
#include <shellapi.h>

#include "../../../core/logcat.hpp"
#include "../../appicon.hpp"
#include "../../focus_grab.hpp"
#include "../../util.hpp"
#include "hook.hpp"
#include "menu_capture.hpp"
#include "tray_menu.hpp"

namespace qs::windows::services::systray {

namespace {

QS_LOGGING_CATEGORY(logTrayItem, "quickshell.windows.systray", QtWarningMsg);

constexpr int FALLBACK_ICON_SIZE = 32;
constexpr ULONGLONG PENDING_MAX_MS = 4000;
constexpr int REPLAY_DELAY_MS = 150;
// time for the shell to close its menu before the app's opens again
constexpr int SELECT_DELAY_MS = 100;
// the same for a popup that closes with an animation
constexpr int RESHOW_DELAY_MS = 350;
// while an app's menu is read it takes the foreground, which mustn't close the shell's popups
constexpr DWORD CAPTURE_GRAB_GRACE_MS = 1500;
constexpr DWORD RESTORE_GRAB_GRACE_MS = 250;

// reads in a row that give nothing before an app's menu counts as its own to show; one can be bad luck
constexpr int UNREADABLE_AFTER = 2;

bool menuBusy = false; // one menu at a time; only used on the GUI thread

struct TrayTarget {
	HWND hwnd;
	UINT uid;
	UINT callbackMessage;
	UINT version;
};

void postTrayEvent(const TrayTarget& target, UINT event) {
	if (target.callbackMessage == 0 || IsWindow(target.hwnd) == 0) return;

	WPARAM wParam = 0;
	LPARAM lParam = 0;

	if (target.version >= NOTIFYICON_VERSION_4) {
		POINT cursor {};
		GetCursorPos(&cursor);
		wParam = MAKEWPARAM(static_cast<WORD>(cursor.x), static_cast<WORD>(cursor.y));
		lParam = MAKELPARAM(static_cast<WORD>(event), static_cast<WORD>(target.uid));
	} else {
		wParam = target.uid;
		lParam = event;
	}

	SendNotifyMessageW(target.hwnd, target.callbackMessage, wParam, lParam);
}

void postRightClick(const TrayTarget& target) {
	postTrayEvent(target, WM_RBUTTONDOWN);
	postTrayEvent(target, WM_RBUTTONUP);
	if (target.version >= NOTIFYICON_VERSION) postTrayEvent(target, WM_CONTEXTMENU);
}

DWORD processOf(HWND hwnd) {
	DWORD pid = 0;
	GetWindowThreadProcessId(hwnd, &pid);
	return pid;
}

} // namespace

QPixmap
TrayIconImage::requestPixmap(const QString& /*id*/, QSize* size, const QSize& requestedSize) {
	auto pixmap = QPixmap::fromImage(this->image);

	if (!pixmap.isNull() && requestedSize.width() > 0 && requestedSize.height() > 0
	    && pixmap.size() != requestedSize)
	{
		pixmap = pixmap.scaled(requestedSize, Qt::KeepAspectRatio, Qt::SmoothTransformation);
	}

	if (size != nullptr) *size = pixmap.size();
	return pixmap;
}

SystemTrayItem::SystemTrayItem(HWND hwnd, UINT uid, const QUuid& guid, QObject* parent)
    : QObject(parent)
    , hwnd(hwnd)
    , uid(uid)
    , guid(guid)
    , mMenu(new TrayMenuHandle(this)) {
	QObject::connect(this->mMenu, &TrayMenuHandle::selected, this, &SystemTrayItem::selectMenuEntry);
}

qs::menu::QsMenuHandle* SystemTrayItem::menu() const {
	return this->menuUnreadable ? nullptr : this->mMenu;
}

bool SystemTrayItem::matches(HWND hwnd, UINT uid, const QUuid& guid) const {
	if (!guid.isNull() && guid == this->guid) return true;
	return hwnd != nullptr && hwnd == this->hwnd && uid == this->uid;
}

bool SystemTrayItem::ownerAlive() const { return IsWindow(this->hwnd) != 0; }

void SystemTrayItem::update(const TrayIconMessage& message) {
	auto hadCallback = this->hasCallback();

	if (message.hwnd != nullptr) {
		this->hwnd = message.hwnd;
		this->uid = message.uid;
	}

	if ((message.flags & NIF_GUID) != 0) this->guid = message.guid;
	if ((message.flags & NIF_MESSAGE) != 0) {
		this->callbackMessage = message.callbackMessage;
	} else if (
	    !hadCallback && message.message == NIM_MODIFY && !message.seeded
	    && message.callbackMessage >= WM_USER && message.callbackMessage <= 0xffff
	)
	{
		this->callbackMessage = message.callbackMessage;
		auto version = message.version;
		if (version == NOTIFYICON_VERSION || version == NOTIFYICON_VERSION_4) this->version = version;
	}

	if (message.message == NIM_SETVERSION) this->version = message.version;

	if ((message.flags & NIF_ICON) != 0) {
		this->image.image = message.icon;
		this->updateIconSource();
	}

	if ((message.flags & NIF_TIP) != 0) this->setTip(message.tip);

	if ((message.flags & NIF_STATE) != 0 && (message.stateMask & NIS_HIDDEN) != 0) {
		this->bStatus = (message.state & NIS_HIDDEN) != 0 ? Status::Passive : Status::Active;
	}

	if (!hadCallback && this->hasCallback() && this->pending != Pending::None) {
		QTimer::singleShot(REPLAY_DELAY_MS, this, &SystemTrayItem::replayPending);
	}
}

void SystemTrayItem::applyExplorerData(UINT callbackMessage, UINT version) {
	this->version = version;

	TrayIconMessage message;
	message.message = NIM_MODIFY;
	message.flags = NIF_MESSAGE;
	message.callbackMessage = callbackMessage;
	this->update(message);
}

void SystemTrayItem::refreshFromExplorer(const TrayIconMessage& message) {
	if (!message.icon.isNull() && message.icon != this->image.image) {
		this->image.image = message.icon;
		this->updateIconSource();
	}

	if (message.tip != this->tip) this->setTip(message.tip);
}

void SystemTrayItem::setTip(const QString& tip) {
	this->tip = tip;

	auto text = tip;
	text.remove(u'\r');

	auto newline = text.indexOf(u'\n');
	this->bTooltipTitle = newline == -1 ? text : text.first(newline);
	this->bTooltipDescription = newline == -1 ? QString() : text.sliced(newline + 1);
}

void SystemTrayItem::setIdentity(const QString& id, const QString& title, const QString& exePath) {
	this->bId = id;
	this->bTitle = title;
	this->exePath = exePath;
	if (this->image.image.isNull()) this->updateIconSource();
}

void SystemTrayItem::updateIconSource() {
	if (this->image.image.isNull() && !this->exePath.isEmpty()) {
		this->image.image =
		    iconForKey(this->exePath, QSize(FALLBACK_ICON_SIZE, FALLBACK_ICON_SIZE)).toImage();
	}

	if (this->image.image.isNull()) {
		this->bIcon = QString();
		return;
	}

	this->image.imageChanged();
	this->bIcon = this->image.url();
}

void SystemTrayItem::allowForeground() const {
	DWORD pid = 0;
	GetWindowThreadProcessId(this->hwnd, &pid);
	if (pid != 0) AllowSetForegroundWindow(pid);
}

void SystemTrayItem::send(UINT event) const {
	postTrayEvent({this->hwnd, this->uid, this->callbackMessage, this->version}, event);
}

void SystemTrayItem::activate() {
	auto now = GetTickCount64();
	auto doubleClick = this->lastActivate != 0 && now - this->lastActivate <= GetDoubleClickTime();
	this->lastActivate = doubleClick ? 0 : now;

	if (!this->hasCallback()) {
		this->hold(
		    doubleClick && this->pending == Pending::Activate ? Pending::DoubleClick : Pending::Activate
		);
		return;
	}

	this->sendActivate(doubleClick);
}

void SystemTrayItem::secondaryActivate() {
	if (!this->hasCallback()) {
		this->hold(Pending::SecondaryActivate);
		return;
	}

	this->sendSecondaryActivate();
}

void SystemTrayItem::scroll(qint32 /*delta*/, bool /*horizontal*/) const {}

void SystemTrayItem::display(
    QObject* /*parentWindow*/,
    qint32 /*relativeX*/,
    qint32 /*relativeY*/
) {
	if (!this->hasCallback()) {
		this->hold(Pending::Display);
		return;
	}

	this->sendDisplay();
}

void SystemTrayItem::sendActivate(bool doubleClick) {
	this->allowForeground();
	this->send(doubleClick ? WM_LBUTTONDBLCLK : WM_LBUTTONDOWN);
	this->send(WM_LBUTTONUP);
	if (this->version >= NOTIFYICON_VERSION) this->send(NIN_SELECT);
}

void SystemTrayItem::sendSecondaryActivate() {
	this->allowForeground();
	this->send(WM_MBUTTONDOWN);
	this->send(WM_MBUTTONUP);
}

void SystemTrayItem::sendDisplay() {
	this->allowForeground();
	this->rightClicker()();
}

std::function<void()> SystemTrayItem::rightClicker() const {
	// by value: also called off the GUI thread
	auto target = TrayTarget {this->hwnd, this->uid, this->callbackMessage, this->version};
	return [target] { postRightClick(target); };
}

bool SystemTrayItem::openMenu() {
	if (menuBusy) return false;

	if (this->menuUnreadable || !this->hasCallback()) {
		this->display(nullptr, 0, 0);
		return false;
	}

	menuBusy = true;
	this->mMenu->clear();

	// once the shell has shown its popup, so that is what gets the foreground back
	QTimer::singleShot(0, QCoreApplication::instance(), [self = QPointer(this)] {
		if (self) self->captureMenuEntries();
		else menuBusy = false;
	});

	return true;
}

void SystemTrayItem::captureMenuEntries() {
	auto* previous = GetForegroundWindow();
	qs::windows::suppressFocusGrabClear(CAPTURE_GRAB_GRACE_MS);
	// no allowForeground(): the app's menu is invisible, so what the user types must not reach it
	qCInfo(logTrayItem) << "Reading the menu of tray icon" << this->bId.value();

	QThreadPool::globalInstance()->start(
	    [self = QPointer(this), pid = processOf(this->hwnd), open = this->rightClicker(), previous] {
		    auto entries = captureMenu(pid, open);

		    QMetaObject::invokeMethod(QCoreApplication::instance(), [self, entries, previous, pid] {
			    menuBusy = false;
			    if (!self) return;

			    if (!entries) {
				    qCInfo(logTrayItem) << "Tray icon" << self->bId.value() << "shows a menu of its own";
				    self->menuFailures++;
				    self->menuUnreadable = true;
				    emit self->hasMenuChanged(); // the shell closes its popup
				    // which dismisses the menu the app had shown, so ask for it again
				    QTimer::singleShot(RESHOW_DELAY_MS, self, [self] {
					    self->display(nullptr, 0, 0);

					    if (self->menuFailures < UNREADABLE_AFTER) {
						    self->menuUnreadable = false;
						    emit self->hasMenuChanged();
					    }
				    });
				    return;
			    }

			    qs::windows::suppressFocusGrabClear(RESTORE_GRAB_GRACE_MS);
			    // some apps can take the foreground regardless; hand it back only if one did
			    if (processOf(GetForegroundWindow()) == pid && IsWindow(previous)) {
				    qs::windows::forceForegroundWindow(previous);
			    }
			    self->menuFailures = 0;
			    self->mMenu->setEntries(*entries);
		    });
	    }
	);
}

void SystemTrayItem::selectMenuEntry(const QList<MenuStep>& path) {
	if (menuBusy) return;
	menuBusy = true;

	QTimer::singleShot(SELECT_DELAY_MS, QCoreApplication::instance(), [self = QPointer(this), path] {
		if (!self) {
			menuBusy = false;
			return;
		}

		// the app takes the foreground to show the menu being clicked
		qs::windows::suppressFocusGrabClear(CAPTURE_GRAB_GRACE_MS);
		QThreadPool::globalInstance()->start(
		    [pid = processOf(self->hwnd), open = self->rightClicker(), path] {
			    // the right to the foreground only once the entry is found, so the app can show what it opens
			    auto allow = [pid] { AllowSetForegroundWindow(pid); };
			    auto clicked = replayMenuSelection(pid, open, path, allow);

			    QMetaObject::invokeMethod(QCoreApplication::instance(), [clicked] {
				    menuBusy = false;
				    if (!clicked) qCWarning(logTrayItem) << "The tray menu entry couldn't be clicked";
			    });
		    }
		);
	});
}

void SystemTrayItem::hold(Pending action) {
	this->pending = action;
	this->pendingAt = GetTickCount64();
	if (this->onCallbackNeeded) this->onCallbackNeeded();

	QTimer::singleShot(static_cast<int>(PENDING_MAX_MS), this, [this, at = this->pendingAt]() {
		if (this->pending == Pending::None || this->pendingAt != at || this->hasCallback()) return;

		qCInfo(logTrayItem) << "Tray icon" << this->bId.value()
		                    << "can't be clicked yet: its app didn't add it again when asked";
		this->pending = Pending::None;
	});
}

void SystemTrayItem::replayPending() {
	auto action = this->pending;
	this->pending = Pending::None;
	if (action == Pending::None || GetTickCount64() - this->pendingAt > PENDING_MAX_MS) return;

	switch (action) {
	case Pending::Activate: this->sendActivate(false); break;
	case Pending::DoubleClick:
		this->sendActivate(false);
		this->sendActivate(true);
		break;
	case Pending::SecondaryActivate: this->sendSecondaryActivate(); break;
	case Pending::Display: this->sendDisplay(); break;
	case Pending::None: break;
	}
}

} // namespace qs::windows::services::systray
