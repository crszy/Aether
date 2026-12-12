#include "fs_utils.hpp"
#include <string>

#include <qt_windows.h>
#include <shellapi.h>
#include <tlhelp32.h>
#include <psapi.h>

#include <qcoreapplication.h>
#include <qdir.h>
#include <qfile.h>
#include <qfileinfo.h>
#include <qdatetime.h>
#include <qmimedatabase.h>
#include <qstandardpaths.h>

namespace qs::windows::sys {

QString FsUtils::classify(const QString& path) {
	auto wpath = path.toStdWString();
	auto attrs = GetFileAttributesW(wpath.c_str());
	if (attrs == INVALID_FILE_ATTRIBUTES) return QStringLiteral("invalid");
	return (attrs & FILE_ATTRIBUTE_DIRECTORY) ? QStringLiteral("dir") : QStringLiteral("file");
}

bool FsUtils::isAccessibleDir(const QString& path) {
	if (path.isEmpty()) return false;

	auto wpath = path.toStdWString();
	auto attrs = GetFileAttributesW(wpath.c_str());
	if (attrs == INVALID_FILE_ATTRIBUTES || (attrs & FILE_ATTRIBUTE_DIRECTORY) == 0) return false;

	auto pattern = wpath;
	if (!pattern.empty() && pattern.back() != L'\\' && pattern.back() != L'/') pattern += L'\\';
	pattern += L'*';

	WIN32_FIND_DATAW findData;
	auto handle = FindFirstFileExW(
	    pattern.c_str(),
	    FindExInfoBasic,
	    &findData,
	    FindExSearchNameMatch,
	    nullptr,
	    0
	);

	if (handle == INVALID_HANDLE_VALUE) return false;
	FindClose(handle);
	return true;
}

namespace {
QVariantMap entryMap(const QFileInfo& info) {
	static const QMimeDatabase mimes;
	const auto isDir = info.isDir();
	const auto mime = isDir ? QStringLiteral("inode/directory")
	                        : mimes.mimeTypeForFile(info, QMimeDatabase::MatchExtension).name();
	return {
	    {QStringLiteral("name"), info.fileName()},
	    {QStringLiteral("path"), QDir::fromNativeSeparators(info.absoluteFilePath())},
	    {QStringLiteral("isDir"), isDir},
	    {QStringLiteral("isLink"), info.isSymLink()},
	    {QStringLiteral("hidden"), info.isHidden()},
	    {QStringLiteral("size"), isDir ? 0 : info.size()},
	    {QStringLiteral("mtimeMs"), info.lastModified().toMSecsSinceEpoch()},
	    {QStringLiteral("mime"), mime},
	    {QStringLiteral("thumbnailable"), mime.startsWith(QStringLiteral("image/"))},
	};
}
} // namespace

QVariantList FsUtils::listDetailed(const QString& path, bool includeHidden) {
	QVariantList out;
	auto filters = QDir::AllEntries | QDir::NoDotAndDotDot | QDir::System;
	if (includeHidden) filters |= QDir::Hidden;
	const auto entries = QDir(path).entryInfoList(filters, QDir::DirsFirst | QDir::Name | QDir::IgnoreCase);
	out.reserve(entries.size());
	for (const auto& info: entries) out.push_back(entryMap(info));
	return out;
}

QVariantMap FsUtils::statPath(const QString& path) {
	const QFileInfo info(path);
	if (!info.exists()) return {};
	return entryMap(info);
}

bool FsUtils::renamePath(const QString& path, const QString& name) {
	if (name.isEmpty() || name.contains(QLatin1Char('/')) || name.contains(QLatin1Char('\\'))) return false;
	const QFileInfo info(path);
	const auto target = QDir::toNativeSeparators(info.dir().filePath(name)).toStdWString();
	const auto source = QDir::toNativeSeparators(info.absoluteFilePath()).toStdWString();
	return MoveFileExW(source.c_str(), target.c_str(), 0) != 0;
}

bool FsUtils::recycle(const QStringList& paths) {
	if (paths.isEmpty()) return false;
	std::wstring list;
	for (const auto& p: paths) {
		list += QDir::toNativeSeparators(QFileInfo(p).absoluteFilePath()).toStdWString();
		list.push_back(L'\0');
	}
	list.push_back(L'\0');
	SHFILEOPSTRUCTW op {};
	op.wFunc = FO_DELETE;
	op.pFrom = list.c_str();
	op.fFlags = FOF_ALLOWUNDO | FOF_NOCONFIRMATION | FOF_SILENT | FOF_NOERRORUI;
	return SHFileOperationW(&op) == 0 && !op.fAnyOperationsAborted;
}

QStringList FsUtils::listDir(const QString& path) {
	return QDir(path).entryList(QDir::Files, QDir::Name);
}

namespace {
void findIn(
    const QString& dir,
    const QStringList& filters,
    int depth,
    int minDepth,
    int maxDepth,
    bool dirs,
    QStringList& out
) {
	if (depth > maxDepth || out.size() > 100000) return;
	auto entries = QDir(dir).entryInfoList(QDir::AllEntries | QDir::NoDotAndDotDot, QDir::Name);
	for (const auto& info: entries) {
		auto isDir = info.isDir();
		if (isDir == dirs && depth >= minDepth
		    && (filters.isEmpty() || QDir::match(filters, info.fileName())))
		{
			out.push_back(QDir::fromNativeSeparators(info.absoluteFilePath()));
		}
		if (isDir) findIn(info.absoluteFilePath(), filters, depth + 1, minDepth, maxDepth, dirs, out);
	}
}
} // namespace

QStringList FsUtils::findFiles(
    const QStringList& roots,
    const QStringList& nameFilters,
    int minDepth,
    int maxDepth,
    bool dirs
) {
	QStringList out;
	for (const auto& root: roots) {
		if (root.isEmpty() || !QFileInfo(root).isDir()) continue;
		findIn(root, nameFilters, 1, minDepth, maxDepth, dirs, out);
	}
	return out;
}

QString FsUtils::findExecutable(const QString& name) {
	if (name.isEmpty()) return QString();

	auto local = QFileInfo(QDir(QCoreApplication::applicationDirPath()), name);
	if (local.isFile()) return local.absoluteFilePath();

	return QStandardPaths::findExecutable(name);
}

bool FsUtils::processRunning(const QStringList& exeNames) {
	if (exeNames.isEmpty()) return false;
	auto* snap = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
	if (snap == INVALID_HANDLE_VALUE) return false;
	DWORD session = 0;
	ProcessIdToSessionId(GetCurrentProcessId(), &session);
	PROCESSENTRY32W entry {};
	entry.dwSize = sizeof(entry);
	auto found = false;
	for (auto ok = Process32FirstW(snap, &entry); ok && !found; ok = Process32NextW(snap, &entry)) {
		auto name = QString::fromWCharArray(entry.szExeFile);
		if (!exeNames.contains(name, Qt::CaseInsensitive)) continue;
		DWORD theirs = 0;
		found = ProcessIdToSessionId(entry.th32ProcessID, &theirs) && theirs == session;
	}
	CloseHandle(snap);
	return found;
}

namespace {
qulonglong fileTime(const FILETIME& t) { return (qulonglong(t.dwHighDateTime) << 32) | t.dwLowDateTime; }
} // namespace

QVariantList FsUtils::processes() {
	QVariantList out;
	auto* snap = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
	if (snap == INVALID_HANDLE_VALUE) return out;
	PROCESSENTRY32W entry {};
	entry.dwSize = sizeof(entry);
	for (auto ok = Process32FirstW(snap, &entry); ok; ok = Process32NextW(snap, &entry)) {
		QVariantMap p;
		p[QStringLiteral("pid")] = int(entry.th32ProcessID);
		p[QStringLiteral("parent")] = int(entry.th32ParentProcessID);
		p[QStringLiteral("name")] = QString::fromWCharArray(entry.szExeFile);
		p[QStringLiteral("threads")] = int(entry.cntThreads);
		DWORD session = 0;
		ProcessIdToSessionId(entry.th32ProcessID, &session);
		p[QStringLiteral("session")] = int(session);
		qulonglong memory = 0, cpu = 0;
		QString path;
		if (auto* h = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, entry.th32ProcessID)) {
			PROCESS_MEMORY_COUNTERS_EX pmc {};
			if (K32GetProcessMemoryInfo(h, reinterpret_cast<PROCESS_MEMORY_COUNTERS*>(&pmc), sizeof(pmc)))
				memory = pmc.PrivateUsage;
			FILETIME created, exited, kernel, user;
			if (GetProcessTimes(h, &created, &exited, &kernel, &user)) cpu = fileTime(kernel) + fileTime(user);
			wchar_t buf[MAX_PATH * 2];
			DWORD len = MAX_PATH * 2;
			if (QueryFullProcessImageNameW(h, 0, buf, &len)) path = QString::fromWCharArray(buf, int(len)).replace('\\', '/');
			CloseHandle(h);
		}
		p[QStringLiteral("memory")] = memory;
		p[QStringLiteral("cpuTime")] = cpu;
		p[QStringLiteral("path")] = path;
		out << p;
	}
	CloseHandle(snap);
	return out;
}

QVariantMap FsUtils::systemStats() {
	QVariantMap out;
	FILETIME idle, kernel, user;
	if (GetSystemTimes(&idle, &kernel, &user)) {
		out[QStringLiteral("idle")] = fileTime(idle);
		out[QStringLiteral("kernel")] = fileTime(kernel);
		out[QStringLiteral("user")] = fileTime(user);
	}
	MEMORYSTATUSEX mem {};
	mem.dwLength = sizeof(mem);
	if (GlobalMemoryStatusEx(&mem)) {
		out[QStringLiteral("total")] = qulonglong(mem.ullTotalPhys);
		out[QStringLiteral("available")] = qulonglong(mem.ullAvailPhys);
		out[QStringLiteral("commitTotal")] = qulonglong(mem.ullTotalPageFile);
		out[QStringLiteral("commitAvailable")] = qulonglong(mem.ullAvailPageFile);
	}
	SYSTEM_INFO info;
	GetSystemInfo(&info);
	out[QStringLiteral("cpus")] = int(info.dwNumberOfProcessors);
	return out;
}

bool FsUtils::endProcess(int pid) {
	auto* h = OpenProcess(PROCESS_TERMINATE, FALSE, DWORD(pid));
	if (!h) return false;
	auto ok = TerminateProcess(h, 1);
	CloseHandle(h);
	return ok;
}

QVariantMap FsUtils::inputSettings() {
	QVariantMap out;
	int speed = 10;
	SystemParametersInfoW(SPI_GETMOUSESPEED, 0, &speed, 0);
	out[QStringLiteral("mouseSpeed")] = speed;
	out[QStringLiteral("swapButtons")] = GetSystemMetrics(SM_SWAPBUTTON) != 0;
	int accel[3] = {0, 0, 0};
	SystemParametersInfoW(SPI_GETMOUSE, 0, accel, 0);
	out[QStringLiteral("acceleration")] = accel[2] != 0;
	UINT lines = 3;
	SystemParametersInfoW(SPI_GETWHEELSCROLLLINES, 0, &lines, 0);
	out[QStringLiteral("wheelLines")] = int(lines);
	out[QStringLiteral("doubleClickMs")] = int(GetDoubleClickTime());
	int delay = 1, rate = 31;
	SystemParametersInfoW(SPI_GETKEYBOARDDELAY, 0, &delay, 0);
	SystemParametersInfoW(SPI_GETKEYBOARDSPEED, 0, &rate, 0);
	out[QStringLiteral("keyDelay")] = delay;
	out[QStringLiteral("keySpeed")] = rate;
	return out;
}

bool FsUtils::setInputSetting(const QString& name, int value) {
	// SPIF_UPDATEINIFILE only: SPIF_SENDCHANGE broadcasts and waits on every top-level window (memory: hang-spi-broadcast)
	constexpr UINT save = SPIF_UPDATEINIFILE;
	if (name == QStringLiteral("mouseSpeed"))
		return SystemParametersInfoW(SPI_SETMOUSESPEED, 0, reinterpret_cast<void*>(intptr_t(qBound(1, value, 20))), save);
	if (name == QStringLiteral("swapButtons")) return SystemParametersInfoW(SPI_SETMOUSEBUTTONSWAP, value ? 1 : 0, nullptr, save);
	if (name == QStringLiteral("acceleration")) {
		int accel[3] = {6, 10, value ? 1 : 0};
		return SystemParametersInfoW(SPI_SETMOUSE, 0, accel, save);
	}
	if (name == QStringLiteral("wheelLines")) return SystemParametersInfoW(SPI_SETWHEELSCROLLLINES, UINT(qBound(1, value, 20)), nullptr, save);
	if (name == QStringLiteral("doubleClickMs")) return SystemParametersInfoW(SPI_SETDOUBLECLICKTIME, UINT(qBound(200, value, 900)), nullptr, save);
	if (name == QStringLiteral("keyDelay")) return SystemParametersInfoW(SPI_SETKEYBOARDDELAY, UINT(qBound(0, value, 3)), nullptr, save);
	if (name == QStringLiteral("keySpeed")) return SystemParametersInfoW(SPI_SETKEYBOARDSPEED, UINT(qBound(0, value, 31)), nullptr, save);
	return false;
}

bool FsUtils::makePath(const QString& path) {
	if (path.isEmpty()) return false;
	return QDir().mkpath(path);
}

bool FsUtils::removeFile(const QString& path) {
	auto info = QFileInfo(path);
	if (!info.exists()) return true;
	if (!info.isFile()) return false;
	if (!info.isWritable()) QFile::setPermissions(path, info.permissions() | QFileDevice::WriteOwner | QFileDevice::WriteUser);
	return QFile::remove(path);
}

QString FsUtils::canonicalPath(const QString& path) {
	if (path.isEmpty()) return QString();
	auto native = QDir::toNativeSeparators(QFileInfo(path).absoluteFilePath());
	auto wide = native.toStdWString();
	auto size = GetLongPathNameW(wide.c_str(), nullptr, 0);
	if (size > 0) {
		auto buffer = std::wstring(size, L'\0');
		auto written = GetLongPathNameW(wide.c_str(), buffer.data(), size);
		if (written > 0 && written < size) native = QString::fromWCharArray(buffer.c_str(), static_cast<qsizetype>(written));
	}
	auto canonical = QFileInfo(native).canonicalFilePath();
	return canonical.isEmpty() ? QDir::fromNativeSeparators(native) : canonical;
}

} // namespace qs::windows::sys
