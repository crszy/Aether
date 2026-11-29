// Reads and drives a real Win32 popup menu that this process shows with TrackPopupMenu.
#include <atomic>
#include <chrono>
#include <future>
#include <thread>

#include <qlist.h>
#include <qobject.h>
#include <qstring.h>
#include <qt_windows.h>
#include <qtest.h>
#include <qtestcase.h>

#include "menu_capture.hpp"

using namespace qs::windows::services::systray;

namespace {

constexpr UINT WM_SHOW_MENU = WM_APP + 1;
constexpr UINT WM_SHOW_OWNERDRAW = WM_APP + 2;

// An "app" with a tray-style popup menu, on its own thread like a real one.
class PopupApp {
public:
	PopupApp() {
		std::promise<HWND> ready;
		auto window = ready.get_future();
		this->thread = std::thread([this, &ready] { this->run(ready); });
		this->hwnd = window.get();
	}

	~PopupApp() {
		this->closeMenu();
		PostMessageW(this->hwnd, WM_CLOSE, 0, 0);
		this->thread.join();
	}

	void open() { this->post(WM_SHOW_MENU); }
	void openOwnerDraw() { this->post(WM_SHOW_OWNERDRAW); }

	// Waits for the menu to close; the chosen command id, 0 when dismissed.
	int lastCommand() {
		for (auto i = 0; i < 200 && this->showing; i++) Sleep(10);
		return this->showing ? -1 : this->command.load();
	}

	void closeMenu() {
		for (auto i = 0; i < 100 && this->showing; i++) {
			PostMessageW(this->hwnd, WM_CANCELMODE, 0, 0);
			Sleep(10);
		}
	}

	void setToggleText(const wchar_t* text) { this->toggleText = text; }

	[[nodiscard]] static HWND menuWindow() {
		HWND found = nullptr;
		while ((found = FindWindowExW(nullptr, found, L"#32768", nullptr)) != nullptr) {
			DWORD pid = 0;
			GetWindowThreadProcessId(found, &pid);
			if (pid == GetCurrentProcessId() && IsWindowVisible(found)) return found;
		}
		return nullptr;
	}

	[[nodiscard]] static bool waitForMenu() {
		for (auto i = 0; i < 200 && menuWindow() == nullptr; i++) Sleep(10);
		return menuWindow() != nullptr;
	}

	// Opacity and position of the menu on screen.
	[[nodiscard]] static int menuAlpha() {
		auto* menu = menuWindow();
		if ((GetWindowLongPtrW(menu, GWL_EXSTYLE) & WS_EX_LAYERED) == 0) return 255;
		BYTE alpha = 255;
		DWORD flags = 0;
		if (!GetLayeredWindowAttributes(menu, nullptr, &alpha, &flags)) return 255;
		return (flags & LWA_ALPHA) != 0 ? alpha : 255;
	}

	[[nodiscard]] static bool menuOnScreen() {
		RECT rect {};
		GetWindowRect(menuWindow(), &rect);
		return MonitorFromRect(&rect, MONITOR_DEFAULTTONULL) != nullptr;
	}

private:
	void post(UINT message) {
		this->command = -1;
		this->showing = true;
		PostMessageW(this->hwnd, message, 0, 0);
	}

	HMENU buildMenu() const {
		auto* menu = CreatePopupMenu();
		AppendMenuW(menu, MF_STRING, 1, L"&Open\tCtrl+O");
		AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
		AppendMenuW(menu, MF_STRING | MF_GRAYED, 2, L"Disabled");
		AppendMenuW(menu, MF_STRING | MF_CHECKED, 3, L"Check");
		AppendMenuW(menu, MF_STRING, 4, L"Radio");
		CheckMenuRadioItem(menu, 4, 4, 4, MF_BYCOMMAND);
		auto* more = CreatePopupMenu();
		AppendMenuW(more, MF_STRING, 5, L"Same");
		AppendMenuW(more, MF_STRING, 6, L"Same");
		AppendMenuW(menu, MF_POPUP, reinterpret_cast<UINT_PTR>(more), L"More");
		AppendMenuW(menu, MF_STRING, 7, this->toggleText.load());
		AppendMenuW(menu, MF_STRING, 8, L"Quit");
		return menu;
	}

	static LRESULT CALLBACK proc(HWND hwnd, UINT message, WPARAM wParam, LPARAM lParam) {
		auto* self = reinterpret_cast<PopupApp*>(GetWindowLongPtrW(hwnd, GWLP_USERDATA));

		if (message == WM_SHOW_MENU || message == WM_SHOW_OWNERDRAW) {
			HMENU menu = nullptr;
			if (message == WM_SHOW_MENU) {
				menu = self->buildMenu();
			} else {
				menu = CreatePopupMenu();
				AppendMenuW(menu, MF_OWNERDRAW, 20, nullptr);
				AppendMenuW(menu, MF_OWNERDRAW, 21, nullptr);
			}
			SetForegroundWindow(hwnd);
			self->command =
			    TrackPopupMenu(menu, TPM_RETURNCMD | TPM_NONOTIFY, 200, 200, 0, hwnd, nullptr);
			DestroyMenu(menu);
			self->showing = false;
			return 0;
		}

		if (message == WM_MEASUREITEM) {
			auto* measure = reinterpret_cast<MEASUREITEMSTRUCT*>(lParam);
			measure->itemWidth = 120;
			measure->itemHeight = 24;
			return TRUE;
		}

		if (message == WM_DRAWITEM) return TRUE;
		if (message == WM_DESTROY) PostQuitMessage(0);
		return DefWindowProcW(hwnd, message, wParam, lParam);
	}

	void run(std::promise<HWND>& ready) {
		WNDCLASSW windowClass {};
		windowClass.lpfnWndProc = &PopupApp::proc;
		windowClass.hInstance = GetModuleHandleW(nullptr);
		windowClass.lpszClassName = L"QsTrayMenuTest";
		RegisterClassW(&windowClass);
		auto* window = CreateWindowExW(
		    0,
		    windowClass.lpszClassName,
		    L"",
		    WS_POPUP,
		    0,
		    0,
		    0,
		    0,
		    nullptr,
		    nullptr,
		    windowClass.hInstance,
		    nullptr
		);
		SetWindowLongPtrW(window, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(this));
		ready.set_value(window);

		MSG message;
		while (GetMessageW(&message, nullptr, 0, 0) > 0) {
			TranslateMessage(&message);
			DispatchMessageW(&message);
		}
	}

	std::thread thread;
	HWND hwnd = nullptr;
	std::atomic<bool> showing = false;
	std::atomic<int> command = -1;
	std::atomic<const wchar_t*> toggleText = L"Toggle";
};

DWORD ownPid() { return GetCurrentProcessId(); }

bool replay(PopupApp& app, const QList<MenuStep>& path) {
	return replayMenuSelection(ownPid(), [&] { app.open(); }, path);
}

} // namespace

class TestTrayMenu: public QObject {
	Q_OBJECT;

private slots:
	void cleansText() {
		QCOMPARE(cleanMenuText("&Open\tCtrl+O"), QString("Open"));
		QCOMPARE(cleanMenuText("A && B"), QString("A & B"));
		QCOMPARE(cleanMenuText("    Indented"), QString("    Indented"));
	}

	void readsStates() {
		PopupApp app;
		auto menu = captureMenu(ownPid(), [&] { app.open(); });
		QVERIFY(menu.has_value());
		QCOMPARE(menu->size(), 8);
		QCOMPARE(menu->at(0).text, QString("Open"));
		QVERIFY(menu->at(0).enabled);
		QVERIFY(menu->at(1).separator);
		QVERIFY(!menu->at(2).enabled);
		QVERIFY(menu->at(3).checked && !menu->at(3).radio);
		QVERIFY(menu->at(4).checked && menu->at(4).radio);
		QCOMPARE(menu->at(5).children.size(), 2);
		QCOMPARE(menu->at(5).children.at(1).text, QString("Same"));
		QCOMPARE(menu->at(7).text, QString("Quit"));
		QCOMPARE(app.lastCommand(), 0);
		QVERIFY(PopupApp::menuWindow() == nullptr);
	}

	// Windows may reuse the menu window: the app's next menu must be visible again.
	void nextMenuIsVisible() {
		PopupApp app;
		QVERIFY(captureMenu(ownPid(), [&] { app.open(); }).has_value());
		QCOMPARE(app.lastCommand(), 0);
		app.open();
		QVERIFY(PopupApp::waitForMenu());
		Sleep(300); // past Windows' menu fade
		QCOMPARE(PopupApp::menuAlpha(), 255);
		QVERIFY(PopupApp::menuOnScreen());
	}

	void noMenuTimesOut() {
		QVERIFY(!captureMenu(ownPid(), [] {}, 100).has_value());
	}

	void unreadableStaysVisible() {
		PopupApp app;
		QVERIFY(!captureMenu(ownPid(), [&] { app.openOwnerDraw(); }).has_value());
		QVERIFY(PopupApp::menuWindow() != nullptr);
		QCOMPARE(PopupApp::menuAlpha(), 255);
		QVERIFY(PopupApp::menuOnScreen());
	}

	void busyDoesNotSend() {
		std::thread first([] { captureMenu(ownPid(), [] {}, 600); });
		Sleep(150);
		auto sent = false;
		auto second = captureMenu(ownPid(), [&] { sent = true; }, 100);
		first.join();
		QVERIFY(!second.has_value());
		QVERIFY(!sent);
	}

	void deadProcess() {
		QVERIFY(!captureMenu(0xFFFFFFF0, [] {}, 100).has_value());
	}

	void selectsFirst() {
		PopupApp app;
		QVERIFY(replay(app, {{0, "Open"}}));
		QCOMPARE(app.lastCommand(), 1);
	}

	void selectsItem() {
		PopupApp app;
		QVERIFY(replay(app, {{7, "Quit"}}));
		QCOMPARE(app.lastCommand(), 8);
	}

	void selectsDuplicateByPosition() {
		PopupApp app;
		QVERIFY(replay(app, {{5, "More"}, {1, "Same"}}));
		QCOMPARE(app.lastCommand(), 6);
	}

	void abortsOnNewText() {
		PopupApp app;
		app.setToggleText(L"Resume");
		QVERIFY(!replay(app, {{6, "Toggle"}}));
		QCOMPARE(app.lastCommand(), 0);
		QVERIFY(PopupApp::menuWindow() == nullptr);
	}

	void abortsOnNewTextInSubmenu() {
		PopupApp app;
		QVERIFY(!replay(app, {{5, "More"}, {1, "Other"}}));
		QCOMPARE(app.lastCommand(), 0);
		QVERIFY(PopupApp::menuWindow() == nullptr);
	}

	void abortsOnDisabled() {
		PopupApp app;
		QVERIFY(!replay(app, {{2, "Disabled"}}));
		QCOMPARE(app.lastCommand(), 0);
	}

	void abortsOutOfRange() {
		PopupApp app;
		QVERIFY(!replay(app, {{40, "Quit"}}));
		QCOMPARE(app.lastCommand(), 0);
	}
};

QTEST_APPLESS_MAIN(TestTrayMenu)

#include "tray_menu_test.moc"
