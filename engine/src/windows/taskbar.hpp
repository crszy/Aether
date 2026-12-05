#pragma once

#include <qt_windows.h>

#include <qlist.h>
#include <qobject.h>
#include <qpoint.h>
#include <qqmlintegration.h>
#include <qrect.h>
#include <qtimer.h>
#include <qtmetamacros.h>
#include <qtypes.h>

namespace qs::windows {

enum class TaskbarEdge : quint8 { Left, Top, Right, Bottom };

class TaskbarManager: public QObject {
	Q_OBJECT;

public:
	static TaskbarManager* instance();
	~TaskbarManager() override;
	Q_DISABLE_COPY_MOVE(TaskbarManager);

	[[nodiscard]] bool hoverOnly() const { return this->mHoverOnly; }
	void setHoverOnly(bool hoverOnly);
	[[nodiscard]] bool peek() const { return this->mPeek; }
	void setPeek(bool peek);
	void turnOffAutoHide();

	static void restoreForCrash();

signals:
	void hoverOnlyChanged();
	void peekChanged();

private:
	explicit TaskbarManager(QObject* parent);

	struct Bar {
		HWND hwnd = nullptr;
		QRect monitor;
		TaskbarEdge edge = TaskbarEdge::Bottom;
		int thickness = 0;
	};

	void enable();
	void disable(bool restoreAutoHide);
	void releaseStaleAutoHide();
	void findBars();
	void onCursorMoved(QPoint position);
	void onCheck();
	void onDisplayChanged();
	void reveal();
	void conceal();
	[[nodiscard]] bool atTrigger(QPoint position) const;
	[[nodiscard]] bool overBar(QPoint position) const;
	[[nodiscard]] static bool taskbarPopupActive();
	void watchExplorer();
	void unwatchExplorer();
	void onBarShown(HWND hwnd);
	static void CALLBACK onWinEvent(
	    HWINEVENTHOOK hook,
	    DWORD event,
	    HWND hwnd,
	    LONG idObject,
	    LONG idChild,
	    DWORD thread,
	    DWORD time
	);

	bool mHoverOnly = false;
	bool mPeek = true; // false: the hidden taskbar never comes back on hover (Aether replaces it)
	bool enabled = false;
	bool revealed = false;
	qint64 leftAt = 0;
	QList<Bar> bars;
	QTimer checkTimer;
	QTimer displayTimer;
	HWINEVENTHOOK showHook = nullptr;
	DWORD watchedPid = 0;
	qint64 burstStart = 0;
	int burstHides = 0;
};

class Taskbar: public QObject {
	Q_OBJECT;
	QML_ELEMENT;
	QML_SINGLETON;
	// clang-format off
	Q_PROPERTY(bool hoverOnly READ hoverOnly WRITE setHoverOnly NOTIFY hoverOnlyChanged);
	/// With hoverOnly: whether the hidden taskbar slides back when the cursor reaches its edge (default true).
	/// false hides it for good, for when Aether's own bar, taskbar and launcher replace it.
	Q_PROPERTY(bool peek READ peek WRITE setPeek NOTIFY peekChanged);
	// clang-format on

public:
	explicit Taskbar(QObject* parent = nullptr);

	[[nodiscard]] bool hoverOnly() const;
	void setHoverOnly(bool hoverOnly);
	[[nodiscard]] bool peek() const;
	void setPeek(bool peek);
	Q_INVOKABLE void turnOffAutoHide();

signals:
	void hoverOnlyChanged();
	void peekChanged();
};

} // namespace qs::windows
