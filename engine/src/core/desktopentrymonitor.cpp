#include "desktopentrymonitor.hpp"

#include <qcoreapplication.h>
#include <qdir.h>
#include <qfileinfo.h>
#include <qfilesystemwatcher.h>
#include <qmetaobject.h>
#include <qobject.h>
#include <qpointer.h>
#include <qrunnable.h>
#include <qstring.h>
#include <qstringlist.h>
#include <qthreadpool.h>
#include <qtmetamacros.h>

#include <iterator>

#include "backgroundpool.hpp"
#include "desktopentry.hpp"

namespace {
void addPathAndParents(QStringList& paths, const QString& path) {
	paths.append(path);

	auto p = QFileInfo(path).absolutePath();
	while (!p.isEmpty()) {
		paths.append(p);
		const auto parent = QFileInfo(p).dir().absolutePath();
		if (parent == p) break;
		p = parent;
	}
}

constexpr int DEBOUNCE_MS = 100;
constexpr int BACKEND_DEBOUNCE_MS = 1000;
constexpr int FOLLOWUP_MS[] = {5000, 20000};
constexpr int PERIODIC_MS = 300000;
// Start Menu/Programs/<Vendor>/<App>/x.lnk is common; deeper is rare
constexpr int WATCH_DEPTH = 3;
} // namespace

DesktopEntryMonitor::DesktopEntryMonitor(QObject* parent): QObject(parent) {
	this->debounceTimer.setSingleShot(true);
	this->debounceTimer.setInterval(
	    DesktopEntryManager::backend() != nullptr ? BACKEND_DEBOUNCE_MS : DEBOUNCE_MS
	);

	QObject::connect(
	    &this->watcher,
	    &QFileSystemWatcher::directoryChanged,
	    this,
	    &DesktopEntryMonitor::onDirectoryChanged
	);
	QObject::connect(
	    &this->debounceTimer,
	    &QTimer::timeout,
	    this,
	    &DesktopEntryMonitor::processChanges
	);

	if (DesktopEntryManager::backend() != nullptr) {
		this->followupTimer.setSingleShot(true);
		QObject::connect(
		    &this->followupTimer,
		    &QTimer::timeout,
		    this,
		    &DesktopEntryMonitor::processFollowup
		);
		this->periodicTimer.setInterval(PERIODIC_MS);
		QObject::connect(&this->periodicTimer, &QTimer::timeout, this, [this] {
			emit this->desktopEntriesChanged();
		});
		this->periodicTimer.start();
	}

	this->startMonitoring();
}

void DesktopEntryMonitor::startMonitoring() {
	auto guard = QPointer(this);

	auto watchParents = DesktopEntryManager::backend() == nullptr;

	BackgroundThreadPool::instance()->start(QRunnable::create([guard, watchParents] {
		QStringList paths;
		for (const auto& path: DesktopEntryManager::desktopPaths()) {
			if (!QDir(path).exists()) continue;
			if (watchParents) addPathAndParents(paths, path);
			DesktopEntryMonitor::scanAndWatch(paths, path);
		}
		if (auto* backend = DesktopEntryManager::backend()) {
			for (const auto& path: backend->shallowWatchPaths()) {
				if (QDir(path).exists()) paths.append(path);
			}
		}
		paths.removeDuplicates();

		QMetaObject::invokeMethod(
		    QCoreApplication::instance(),
		    [guard, paths] {
			    if (guard == nullptr) return;
			    // only folders not watched yet (this runs again after every change, for folders made since)
			    auto fresh = QStringList();
			    const auto watched = guard->watcher.directories();
			    for (const auto& p: paths)
				    if (!watched.contains(p)) fresh.append(p);
			    if (!fresh.isEmpty()) guard->watcher.addPaths(fresh);
		    },
		    Qt::QueuedConnection
		);
	}));
}

void DesktopEntryMonitor::scanAndWatch(QStringList& paths, const QString& dirPath, int depth) {
	auto dir = QDir(dirPath);
	if (!dir.exists()) return;

	paths.append(dirPath);
	if (depth >= WATCH_DEPTH) return;

	auto subdirs = dir.entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot | QDir::NoSymLinks);
	for (const auto& subdir: subdirs) DesktopEntryMonitor::scanAndWatch(paths, subdir.absoluteFilePath(), depth + 1);
}

void DesktopEntryMonitor::onDirectoryChanged(const QString& /*path*/) {
	this->debounceTimer.start();
}

void DesktopEntryMonitor::processChanges() {
	emit this->desktopEntriesChanged();
	if (DesktopEntryManager::backend() == nullptr) return;
	// a folder made by an installer is watched from now on, so its shortcuts are seen when they land
	this->startMonitoring();
	this->followups = 0;
	this->followupTimer.start(FOLLOWUP_MS[0]);
}

void DesktopEntryMonitor::processFollowup() {
	emit this->desktopEntriesChanged();
	this->followups++;
	if (this->followups < static_cast<int>(std::size(FOLLOWUP_MS)))
		this->followupTimer.start(FOLLOWUP_MS[this->followups] - FOLLOWUP_MS[this->followups - 1]);
}