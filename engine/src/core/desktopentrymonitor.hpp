#pragma once

#include <qfilesystemwatcher.h>
#include <qobject.h>
#include <qstringlist.h>
#include <qtimer.h>

class DesktopEntryMonitor: public QObject {
	Q_OBJECT

public:
	explicit DesktopEntryMonitor(QObject* parent = nullptr);
	~DesktopEntryMonitor() override = default;
	DesktopEntryMonitor(const DesktopEntryMonitor&) = delete;
	DesktopEntryMonitor& operator=(const DesktopEntryMonitor&) = delete;
	DesktopEntryMonitor(DesktopEntryMonitor&&) = delete;
	DesktopEntryMonitor& operator=(DesktopEntryMonitor&&) = delete;

signals:
	void desktopEntriesChanged();

private slots:
	void onDirectoryChanged(const QString& path);
	void processChanges();
	void processFollowup();

private:
	void startMonitoring();
	static void scanAndWatch(QStringList& paths, const QString& dirPath, int depth = 0);

	QFileSystemWatcher watcher;
	QTimer debounceTimer;
	// Windows: the Apps folder lists a new shortcut a few seconds after the file appears, and installers add
	// their shortcuts after creating the folder: scan again a little later, twice, after any change
	QTimer followupTimer;
	int followups = 0;
	// and every few minutes, for apps whose shortcuts land somewhere not watched
	QTimer periodicTimer;
};
