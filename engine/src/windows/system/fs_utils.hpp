#pragma once

#include <qvariant.h>

#include <qobject.h>
#include <qqmlintegration.h>
#include <qstring.h>
#include <qstringlist.h>
#include <qtmetamacros.h>

namespace qs::windows::sys {

class FsUtils: public QObject {
	Q_OBJECT;
	QML_ELEMENT;
	QML_SINGLETON;

public:
	explicit FsUtils(QObject* parent = nullptr): QObject(parent) {}

	Q_INVOKABLE static QString classify(const QString& path);

	Q_INVOKABLE static bool isAccessibleDir(const QString& path);

	Q_INVOKABLE static QStringList listDir(const QString& path);

	/// Like `find <roots> -mindepth N -maxdepth M -name <filter>...`: absolute paths (forward slashes) of the
	/// files (or, with dirs, the folders) under roots whose names match one of nameFilters ("*.json"; empty =
	/// all), between minDepth and maxDepth levels below each root (1 = directly inside it). Follows links.
	Q_INVOKABLE static QStringList findFiles(
	    const QStringList& roots,
	    const QStringList& nameFilters,
	    int minDepth = 1,
	    int maxDepth = 16,
	    bool dirs = false
	);

	Q_INVOKABLE static QString findExecutable(const QString& name);

	/// True when a process with one of these exe names ("wallpaper64.exe", case-insensitive) runs in this session.
	Q_INVOKABLE static bool processRunning(const QStringList& exeNames);

	/// Every process for a system monitor: {pid, parent, name, threads, memory (private bytes), cpuTime (100 ns
	/// units, kernel + user; diff two calls for CPU %), path, session}. Processes it may not open have memory 0.
	Q_INVOKABLE static QVariantList processes();
	/// {idle, kernel, user} system times in 100 ns units (kernel includes idle), {total, available} memory in bytes,
	/// the logical CPU count. The shell's CPU / memory widgets sample this once a second.
	Q_INVOKABLE static QVariantMap systemStats();
	/// TerminateProcess; false when not allowed.
	Q_INVOKABLE static bool endProcess(int pid);

	/// Mouse and keyboard settings for a settings app: {mouseSpeed 1-20, swapButtons, acceleration, wheelLines,
	/// doubleClickMs, keyDelay 0-3, keySpeed 0-31}
	Q_INVOKABLE static QVariantMap inputSettings();
	/// Sets one of those (saved for the user; no broadcast, so a hung app can't stall the caller).
	Q_INVOKABLE static bool setInputSetting(const QString& name, int value);

	Q_INVOKABLE static bool makePath(const QString& path);

	Q_INVOKABLE static bool removeFile(const QString& path);

	Q_INVOKABLE static QString canonicalPath(const QString& path);

	/// Entries of a folder for file browsers: {name, path, isDir, isLink, hidden, size, mtimeMs, mime,
	/// thumbnailable}, folders first, by name.
	Q_INVOKABLE static QVariantList listDetailed(const QString& path, bool includeHidden);
	/// The same map for one path (empty when it does not exist).
	Q_INVOKABLE static QVariantMap statPath(const QString& path);
	/// Renames a file or folder inside its folder.
	Q_INVOKABLE static bool renamePath(const QString& path, const QString& name);
	/// Moves files / folders to the Recycle Bin (recoverable), never deletes them for good.
	Q_INVOKABLE static bool recycle(const QStringList& paths);
};

} // namespace qs::windows::sys
