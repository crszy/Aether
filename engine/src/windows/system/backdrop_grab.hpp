#pragma once

#include <atomic>
#include <condition_variable>
#include <mutex>
#include <thread>

#include <qimage.h>
#include <qqmlintegration.h>
#include <qquickitem.h>
#include <qtmetamacros.h>

namespace qs::windows::sys {

/// What is on screen behind the window this item is in, live, drawn as a picture filling the item: a backdrop for
/// glass. It grabs with the Magnification API with its own window left out of the grab, so unlike
/// WindowFrame.excludeFromCapture + ScreenCapture the window stays in screenshots, recordings and screen sharing.
/// It grabs about 30 times a second while the picture changes, slows to a few a second while it does not, and
/// stops while the window is hidden. Put it at the window's top-left, the size of the window.
class BackdropGrab: public QQuickItem {
	Q_OBJECT;
	QML_ELEMENT;
	/// Grab while true (default true).
	Q_PROPERTY(bool active READ active WRITE setActive NOTIFY activeChanged);
	/// True once a picture has arrived (until then the item draws nothing: put a stand-in under it).
	Q_PROPERTY(bool ready READ ready NOTIFY readyChanged);
	/// True when the Magnification API could not be used (nothing will arrive).
	Q_PROPERTY(bool failed READ failed NOTIFY failedChanged);

public:
	explicit BackdropGrab(QQuickItem* parent = nullptr);
	~BackdropGrab() override;
	Q_DISABLE_COPY_MOVE(BackdropGrab);

	[[nodiscard]] bool active() const { return this->mActive; }
	void setActive(bool active);
	[[nodiscard]] bool ready() const { return this->mReady; }
	[[nodiscard]] bool failed() const { return this->mFailed; }

signals:
	void activeChanged();
	void readyChanged();
	void failedChanged();

protected:
	QSGNode* updatePaintNode(QSGNode* old, UpdatePaintNodeData* data) override;
	void itemChange(ItemChange change, const ItemChangeData& value) override;
	void geometryChange(const QRectF& now, const QRectF& before) override;

private slots:
	void onFrame();
	void onFailed();

private:
	void run();
	void startOrStop();
	void stopThread();
	void updateTarget();

	bool mActive = true;
	bool mReady = false;
	bool mFailed = false;

	std::thread mThread;
	std::atomic<bool> mStop {false};
	std::mutex mWaitMutex;
	std::condition_variable mWait; // wakes the grab thread early to stop
	std::atomic<quintptr> mHwnd {0};
	// the item's top-left inside its window's client area, physical px, and the window's device pixel ratio
	std::atomic<int> mOffsetX {0};
	std::atomic<int> mOffsetY {0};
	std::atomic<int> mWidth {0};
	std::atomic<int> mHeight {0};
	std::atomic<double> mDpr {1.0};

	std::mutex mMutex;
	QImage mFrame;      // guarded by mMutex
	QRectF mFrameRect;  // where the frame goes in the item, logical px; guarded by mMutex
	bool mFresh = false; // guarded by mMutex
	QRectF mShownRect;
};

} // namespace qs::windows::sys
