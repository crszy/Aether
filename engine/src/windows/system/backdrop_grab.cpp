#include "backdrop_grab.hpp"

#include <chrono>
#include <cstring>

#include <objbase.h>
#include <qlogging.h>
#include <qloggingcategory.h>
#include <qquickwindow.h>
#include <qsgsimpletexturenode.h>
#include <qsgtexture.h>
#include <qt_windows.h>

#include <dwmapi.h>

namespace qs::windows::sys {

namespace {

Q_LOGGING_CATEGORY(logBackdrop, "quickshell.windows.backdropgrab", QtInfoMsg);

using namespace std::chrono_literals;

// grab pace while the picture changes; after STILL_GRABS identical grabs it slows to IDLE_TICK
constexpr auto TICK = 33ms;
constexpr auto IDLE_TICK = 200ms;
constexpr auto HIDDEN_TICK = 250ms;
constexpr int STILL_GRABS = 20;
// the rim left out when deciding whether the picture changed (animated borders sit around windows)
constexpr int CHANGE_INSET = 8;

// magnification.h, declared here so the DLL can be loaded only when used
struct MagImageHeader {
	UINT width;
	UINT height;
	GUID format;
	UINT stride;
	UINT offset;
	SIZE_T cbSize;
};
using MagCallback = BOOL(CALLBACK*)(
    HWND, void* src, MagImageHeader srcHeader, void* dst, MagImageHeader dstHeader, RECT unclipped, RECT clipped,
    HRGN dirty
);
using MagInitializeFn = BOOL(WINAPI*)();
using MagSetWindowSourceFn = BOOL(WINAPI*)(HWND, RECT);
using MagSetWindowFilterListFn = BOOL(WINAPI*)(HWND, DWORD, int, HWND*);
using MagSetImageScalingCallbackFn = BOOL(WINAPI*)(HWND, MagCallback);
constexpr DWORD MW_FILTERMODE_EXCLUDE = 0;

// the grab arrives in the callback, synchronously inside MagSetWindowSource on the grab thread
thread_local QImage* grabTarget = nullptr; // NOLINT

BOOL CALLBACK onScaled(
    HWND /*hwnd*/,
    void* src,
    MagImageHeader header,
    void* /*dst*/,
    MagImageHeader /*dstHeader*/,
    RECT /*unclipped*/,
    RECT /*clipped*/,
    HRGN /*dirty*/
) {
	if (!grabTarget || !src || header.width == 0 || header.height == 0) return TRUE;
	auto w = static_cast<int>(header.width);
	auto h = static_cast<int>(header.height);
	auto stride = static_cast<qsizetype>(header.stride);
	if (stride < static_cast<qsizetype>(w) * 4 || header.cbSize < static_cast<SIZE_T>(stride) * h) return TRUE;
	QImage image(w, h, QImage::Format_RGB32); // BGRA in memory, as the magnifier hands it over
	const auto* bytes = static_cast<const uchar*>(src) + header.offset;
	for (int y = 0; y < h; y++) {
		// opaque: GDI-drawn windows come with alpha 0, which a texture would keep (they would vanish)
		const auto* from = reinterpret_cast<const quint32*>(bytes + y * stride);
		auto* to = reinterpret_cast<quint32*>(image.scanLine(y));
		for (int x = 0; x < w; x++) to[x] = from[x] | 0xff000000u;
	}
	*grabTarget = std::move(image);
	return TRUE;
}

LRESULT CALLBACK hostProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
	return DefWindowProcW(hwnd, msg, wp, lp);
}

/// A hidden magnifier window that grabs the screen with one window left out.
class Magnifier {
public:
	Magnifier() = default;
	~Magnifier() {
		if (this->host) DestroyWindow(this->host);
	}
	Q_DISABLE_COPY_MOVE(Magnifier);

	bool init() {
		auto* dll = LoadLibraryW(L"magnification.dll");
		if (!dll) return false;
		auto initialize = reinterpret_cast<MagInitializeFn>(GetProcAddress(dll, "MagInitialize"));
		this->setSource = reinterpret_cast<MagSetWindowSourceFn>(GetProcAddress(dll, "MagSetWindowSource"));
		this->setFilter = reinterpret_cast<MagSetWindowFilterListFn>(GetProcAddress(dll, "MagSetWindowFilterList"));
		auto setCallback =
		    reinterpret_cast<MagSetImageScalingCallbackFn>(GetProcAddress(dll, "MagSetImageScalingCallback"));
		if (!initialize || !this->setSource || !this->setFilter || !setCallback || !initialize()) return false;

		auto* instance = GetModuleHandleW(nullptr);
		WNDCLASSEXW wc {};
		wc.cbSize = sizeof(wc);
		wc.lpfnWndProc = hostProc;
		wc.hInstance = instance;
		wc.lpszClassName = L"QsBackdropGrabHost";
		RegisterClassExW(&wc); // fails harmlessly when already registered

		// never shown: layered, click-through, no activation, no taskbar button
		this->host = CreateWindowExW(
		    WS_EX_LAYERED | WS_EX_TOOLWINDOW | WS_EX_TRANSPARENT | WS_EX_NOACTIVATE,
		    L"QsBackdropGrabHost",
		    L"",
		    WS_POPUP,
		    0,
		    0,
		    64,
		    64,
		    nullptr,
		    nullptr,
		    instance,
		    nullptr
		);
		if (!this->host) return false;
		SetLayeredWindowAttributes(this->host, 0, 255, LWA_ALPHA);
		this->view = CreateWindowExW(
		    0,
		    L"Magnifier",
		    L"",
		    WS_CHILD | WS_VISIBLE,
		    0,
		    0,
		    64,
		    64,
		    this->host,
		    nullptr,
		    instance,
		    nullptr
		);
		if (!this->view || !setCallback(this->view, onScaled)) return false;
		this->size = QSize(64, 64);
		return true;
	}

	void exclude(HWND window) {
		if (window == this->excluded) return;
		this->excluded = window;
		HWND list[] = {window};
		this->setFilter(this->view, MW_FILTERMODE_EXCLUDE, 1, list);
	}

	/// The screen at `rect` (physical px, at most one monitor), 1:1.
	QImage grab(const QRect& rect) {
		if (rect.size() != this->size) {
			// the view as big as the area, so the picture comes 1:1 (it would be magnified otherwise)
			SetWindowPos(this->host, nullptr, 0, 0, rect.width(), rect.height(), SWP_NOACTIVATE | SWP_NOZORDER);
			SetWindowPos(this->view, nullptr, 0, 0, rect.width(), rect.height(), SWP_NOACTIVATE | SWP_NOZORDER);
			this->size = rect.size();
		}
		QImage image;
		grabTarget = &image;
		RECT source {rect.left(), rect.top(), rect.left() + rect.width(), rect.top() + rect.height()};
		this->setSource(this->view, source);
		grabTarget = nullptr;
		if (image.size() != rect.size()) return {};
		return image;
	}

private:
	HWND host = nullptr;
	HWND view = nullptr;
	HWND excluded = nullptr;
	QSize size;
	MagSetWindowSourceFn setSource = nullptr;
	MagSetWindowFilterListFn setFilter = nullptr;
};

void pumpMessages() {
	MSG msg;
	while (PeekMessageW(&msg, nullptr, 0, 0, PM_REMOVE)) {
		TranslateMessage(&msg);
		DispatchMessageW(&msg);
	}
}

/// Nobody can see the window: minimised, not shown, or cloaked (another virtual desktop / parked workspace).
bool isHidden(HWND hwnd) {
	if (!IsWindow(hwnd) || IsIconic(hwnd) || !IsWindowVisible(hwnd)) return true;
	DWORD cloaked = 0;
	return SUCCEEDED(DwmGetWindowAttribute(hwnd, DWMWA_CLOAKED, &cloaked, sizeof(cloaked))) && cloaked != 0;
}

bool sameInside(const QImage& a, const QImage& b) {
	if (a.size() != b.size()) return false;
	auto inset = (a.width() > 4 * CHANGE_INSET && a.height() > 4 * CHANGE_INSET) ? CHANGE_INSET : 0;
	auto bytes = static_cast<size_t>(a.width() - 2 * inset) * 4;
	for (int y = inset; y < a.height() - inset; y++) {
		if (std::memcmp(a.constScanLine(y) + inset * 4, b.constScanLine(y) + inset * 4, bytes) != 0) return false;
	}
	return true;
}

} // namespace

BackdropGrab::BackdropGrab(QQuickItem* parent): QQuickItem(parent) {
	this->setFlag(QQuickItem::ItemHasContents);
}

BackdropGrab::~BackdropGrab() { this->stopThread(); }

void BackdropGrab::setActive(bool active) {
	if (active == this->mActive) return;
	this->mActive = active;
	emit this->activeChanged();
	this->startOrStop();
}

void BackdropGrab::itemChange(ItemChange change, const ItemChangeData& value) {
	QQuickItem::itemChange(change, value);
	if (change == ItemSceneChange || change == ItemVisibleHasChanged || change == ItemDevicePixelRatioHasChanged) {
		this->updateTarget();
		this->startOrStop();
	}
}

void BackdropGrab::geometryChange(const QRectF& now, const QRectF& before) {
	QQuickItem::geometryChange(now, before);
	this->updateTarget();
}

void BackdropGrab::updateTarget() {
	auto* window = this->window();
	if (!window) {
		this->mHwnd = 0;
		return;
	}
	auto dpr = window->devicePixelRatio();
	auto topLeft = this->mapToScene(QPointF(0, 0));
	this->mDpr = dpr;
	this->mOffsetX = qRound(topLeft.x() * dpr);
	this->mOffsetY = qRound(topLeft.y() * dpr);
	this->mWidth = qRound(this->width() * dpr);
	this->mHeight = qRound(this->height() * dpr);
	this->mHwnd = static_cast<quintptr>(window->winId());
}

void BackdropGrab::startOrStop() {
	auto want = this->mActive && this->isVisible() && this->window() && !this->mFailed;
	if (want && !this->mThread.joinable()) {
		this->updateTarget();
		this->mStop = false;
		this->mThread = std::thread([this] { this->run(); });
	} else if (!want && this->mThread.joinable()) {
		this->stopThread();
	}
}

void BackdropGrab::stopThread() {
	if (!this->mThread.joinable()) return;
	{
		std::lock_guard lock(this->mWaitMutex);
		this->mStop = true;
	}
	this->mWait.notify_all();
	this->mThread.join();
}

void BackdropGrab::run() {
	CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
	{
		Magnifier magnifier;
		if (!magnifier.init()) {
			qCWarning(logBackdrop) << "Magnification API unavailable: no live backdrop";
			QMetaObject::invokeMethod(this, &BackdropGrab::onFailed, Qt::QueuedConnection);
			CoUninitialize();
			return;
		}

		QImage last;
		QRect lastRect;
		auto still = 0;
		auto wait = [this](auto duration) {
			std::unique_lock lock(this->mWaitMutex);
			this->mWait.wait_for(lock, duration, [this] { return this->mStop.load(); });
		};

		while (!this->mStop) {
			pumpMessages();
			auto* hwnd = reinterpret_cast<HWND>(this->mHwnd.load()); // NOLINT(performance-no-int-to-ptr)
			auto w = this->mWidth.load();
			auto h = this->mHeight.load();
			if (!hwnd || w < 8 || h < 8 || isHidden(hwnd)) {
				still = STILL_GRABS;
				wait(HIDDEN_TICK);
				continue;
			}

			POINT origin {0, 0};
			ClientToScreen(hwnd, &origin);
			auto itemLeft = origin.x + this->mOffsetX.load();
			auto itemTop = origin.y + this->mOffsetY.load();
			auto want = QRect(itemLeft, itemTop, w, h);

			// one monitor at most: the magnifier cannot grab across more (it crashes in MagSetWindowSource)
			MONITORINFO info {};
			info.cbSize = sizeof(info);
			if (GetMonitorInfoW(MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST), &info)) {
				auto mon = QRect(
				    info.rcMonitor.left,
				    info.rcMonitor.top,
				    info.rcMonitor.right - info.rcMonitor.left,
				    info.rcMonitor.bottom - info.rcMonitor.top
				);
				want = want.intersected(mon);
			}
			if (want.width() < 8 || want.height() < 8) {
				wait(HIDDEN_TICK);
				continue;
			}

			magnifier.exclude(hwnd);
			auto image = magnifier.grab(want);
			if (!image.isNull()) {
				auto changed = want != lastRect || !sameInside(image, last);
				still = changed ? 0 : still + 1;
				if (changed) {
					auto dpr = this->mDpr.load();
					auto local = QRectF(
					    (want.left() - itemLeft) / dpr,
					    (want.top() - itemTop) / dpr,
					    want.width() / dpr,
					    want.height() / dpr
					);
					{
						std::lock_guard lock(this->mMutex);
						this->mFrame = image;
						this->mFrameRect = local;
						this->mFresh = true;
					}
					last = std::move(image);
					lastRect = want;
					QMetaObject::invokeMethod(this, &BackdropGrab::onFrame, Qt::QueuedConnection);
				}
			}
			wait(still < STILL_GRABS ? TICK : IDLE_TICK);
		}
	}
	CoUninitialize();
}

void BackdropGrab::onFrame() {
	if (!this->mReady) {
		this->mReady = true;
		emit this->readyChanged();
	}
	this->update();
}

void BackdropGrab::onFailed() {
	if (this->mThread.joinable()) this->mThread.join();
	if (!this->mFailed) {
		this->mFailed = true;
		emit this->failedChanged();
	}
}

QSGNode* BackdropGrab::updatePaintNode(QSGNode* old, UpdatePaintNodeData* /*data*/) {
	auto* node = static_cast<QSGSimpleTextureNode*>(old);
	QImage image;
	{
		std::lock_guard lock(this->mMutex);
		if (this->mFresh) {
			image = std::move(this->mFrame);
			this->mShownRect = this->mFrameRect;
			this->mFresh = false;
		}
	}
	if (!node && image.isNull()) return nullptr;
	if (!node) {
		node = new QSGSimpleTextureNode();
		node->setOwnsTexture(true);
		node->setFiltering(QSGTexture::Linear);
	}
	if (!image.isNull()) {
		auto* texture = this->window()->createTextureFromImage(image);
		if (texture) node->setTexture(texture);
	}
	if (!node->texture()) {
		delete node;
		return nullptr;
	}
	node->setRect(this->mShownRect);
	return node;
}

} // namespace qs::windows::sys
