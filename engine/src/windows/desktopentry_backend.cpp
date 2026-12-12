#include "desktopentry_backend.hpp"

#include <utility>

#include <qdebug.h>
#include <qdir.h>
#include <qdiriterator.h>
#include <qfileinfo.h>
#include <qloggingcategory.h>
#include <qmutex.h>
#include <qset.h>
#include <qstring.h>
#include <qstringlist.h>
#include <qthreadpool.h>

#include <qt_windows.h>

#include <objbase.h>
#include <propkey.h>
#include <shellapi.h>
#include <shlobj.h>
#include <shobjidl.h>
#include <wrl/client.h>

#include "../core/desktopentry.hpp"

using Microsoft::WRL::ComPtr;

namespace qs::windows {

namespace {
Q_LOGGING_CATEGORY(logAppsFolder, "quickshell.windows.appsfolder", QtWarningMsg);

struct ComApartment {
	explicit ComApartment(DWORD coinit): hr(CoInitializeEx(nullptr, coinit)) {}

	ComApartment(const ComApartment&) = delete;
	ComApartment(ComApartment&&) = delete;
	ComApartment& operator=(const ComApartment&) = delete;
	ComApartment& operator=(ComApartment&&) = delete;

	~ComApartment() {
		if (SUCCEEDED(this->hr)) CoUninitialize();
	}

	HRESULT hr;
};

QString takeComString(PWSTR raw) {
	if (raw == nullptr) return QString();
	auto str = QString::fromWCharArray(raw);
	CoTaskMemFree(raw);
	return str;
}

const auto APPS_FOLDER_PREFIX = QStringLiteral("shell:AppsFolder\\");

QString normalizedExe(const QString& path) { return QDir::toNativeSeparators(path).toLower(); }

QString exeNameOf(const QString& path) {
	if (!path.endsWith(QStringLiteral(".exe"), Qt::CaseInsensitive)) return QString();
	return QFileInfo(QDir::fromNativeSeparators(path)).completeBaseName().toLower();
}

QString linkTarget(const ComPtr<IShellItem>& item) {
	ComPtr<IShellItem2> item2;
	if (FAILED(item.As(&item2))) return QString();

	PWSTR raw = nullptr;
	if (FAILED(item2->GetString(PKEY_Link_TargetParsingPath, &raw))) return QString();
	return takeComString(raw);
}

} // namespace

// a launch token that is a shortcut's own path (a Start Menu .lnk the Apps folder had not listed yet)
static bool isPathToken(const QString& token) {
	return token.size() > 2 && token[1] == u':' && token.endsWith(QStringLiteral(".lnk"), Qt::CaseInsensitive);
}

QMutex WindowsDesktopEntryBackend::sRegistryMutex;
QHash<QString, QString> WindowsDesktopEntryBackend::sRegistry;    // NOLINT
QHash<QString, QString> WindowsDesktopEntryBackend::sTargets;     // NOLINT
QHash<QString, QString> WindowsDesktopEntryBackend::sLinkTargets; // NOLINT
QHash<QString, QString> WindowsDesktopEntryBackend::sExeNames;    // NOLINT
QMutex WindowsDesktopEntryBackend::sWindowExeMutex;
QHash<QString, QString> WindowsDesktopEntryBackend::sWindowExes; // NOLINT

void WindowsDesktopEntryBackend::noteWindowExe(const QString& appId, const QString& exePath) {
	if (appId.isEmpty() || exePath.isEmpty()) return;
	QMutexLocker locker(&WindowsDesktopEntryBackend::sWindowExeMutex);
	WindowsDesktopEntryBackend::sWindowExes.insert(appId.toLower(), exePath);
}

QString WindowsDesktopEntryBackend::exeForAppId(const QString& appId) {
	if (appId.isEmpty()) return QString();
	QMutexLocker locker(&WindowsDesktopEntryBackend::sWindowExeMutex);
	return WindowsDesktopEntryBackend::sWindowExes.value(appId.toLower());
}

QString WindowsDesktopEntryBackend::aliasFor(const QString& name) {
	static const QHash<QString, QString> shellAliases = {
	    {QStringLiteral("explorer"), QStringLiteral("microsoft.windows.explorer")},
	};

	auto key = name.toLower();
	auto exe = WindowsDesktopEntryBackend::exeForAppId(key);

	QMutexLocker locker(&WindowsDesktopEntryBackend::sRegistryMutex);

	if (!exe.isEmpty()) {
		auto id = WindowsDesktopEntryBackend::sTargets.value(normalizedExe(exe));
		if (!id.isEmpty()) return id;
	}

	auto id = WindowsDesktopEntryBackend::sExeNames.value(key);
	if (!id.isEmpty()) return id;

	id = shellAliases.value(key);
	return WindowsDesktopEntryBackend::sRegistry.contains(id) ? id : QString();
}

QString WindowsDesktopEntryBackend::parsingNameForId(const QString& id) {
	QMutexLocker locker(&WindowsDesktopEntryBackend::sRegistryMutex);
	return WindowsDesktopEntryBackend::sRegistry.value(id);
}

QString WindowsDesktopEntryBackend::idForParsingName(const QString& token) {
	QMutexLocker locker(&WindowsDesktopEntryBackend::sRegistryMutex);
	const auto& registry = WindowsDesktopEntryBackend::sRegistry;

	for (auto it = registry.constBegin(); it != registry.constEnd(); ++it) {
		if (it.value().compare(token, Qt::CaseInsensitive) == 0) return it.key();
	}

	return QString();
}

QString WindowsDesktopEntryBackend::linkTargetForId(const QString& id) {
	QMutexLocker locker(&WindowsDesktopEntryBackend::sRegistryMutex);
	return WindowsDesktopEntryBackend::sLinkTargets.value(id);
}

void WindowsDesktopEntryBackend::install() {
	static WindowsDesktopEntryBackend backend; // NOLINT
	DesktopEntryManager::installBackend(&backend);
	// scan the Apps folder now (in the background): the manager is otherwise made the first time a shell asks for
	// DesktopEntries - a launcher opened that moment showed no apps (Linux shells fill their list once, on open)
	DesktopEntryManager::instance();
}

QStringList WindowsDesktopEntryBackend::watchPaths() {
	auto paths = QStringList();

	auto programData = qEnvironmentVariable("ProgramData");
	if (!programData.isEmpty()) {
		paths << programData + QStringLiteral("/Microsoft/Windows/Start Menu/Programs");
	}

	auto appData = qEnvironmentVariable("AppData");
	if (!appData.isEmpty()) {
		paths << appData + QStringLiteral("/Microsoft/Windows/Start Menu/Programs");
	}

	return paths;
}

// Store / packaged apps make no Start Menu shortcut, so installing one while Aether runs changed nothing watched
// above and the launcher only listed it after a restart (#6). Each package gets its own folder here for this user
// as it is installed, and loses it when removed. Only the folder itself is watched: its subfolders hold the apps'
// own data, which changes all the time.
QStringList WindowsDesktopEntryBackend::shallowWatchPaths() {
	auto paths = QStringList();
	auto localAppData = qEnvironmentVariable("LocalAppData");
	if (!localAppData.isEmpty()) paths << localAppData + QStringLiteral("/Packages");
	return paths;
}

QList<ParsedDesktopEntryData> WindowsDesktopEntryBackend::scan() {
	auto results = QList<ParsedDesktopEntryData>();

	// STA, not MTA: Qt's Windows file engine resolves every .lnk it stats with a QComHelper, which
	// initializes COM as an apartment-threaded (OLE) apartment on this thread and warns when that
	// fails. On an MTA scan thread each of the ~200 Start Menu shortcuts logged "Failed to initialize
	// COM library" and resolved to nothing, on every rescan (#85). The shell namespace APIs want an
	// STA anyway, so take the apartment Qt expects on this thread.
	auto com = ComApartment(COINIT_APARTMENTTHREADED);
	if (FAILED(com.hr) && com.hr != RPC_E_CHANGED_MODE) {
		qCWarning(logAppsFolder) << "CoInitializeEx failed:" << Qt::hex << com.hr;
		return results;
	}

	ComPtr<IShellItem> appsFolder;
	auto hr = SHGetKnownFolderItem(
	    FOLDERID_AppsFolder,
	    KF_FLAG_DONT_VERIFY,
	    nullptr,
	    IID_PPV_ARGS(&appsFolder)
	);

	if (FAILED(hr)) {
		qCWarning(logAppsFolder) << "SHGetKnownFolderItem(FOLDERID_AppsFolder) failed:" << Qt::hex
		                         << hr;
		return results;
	}

	ComPtr<IEnumShellItems> enumItems;
	hr = appsFolder->BindToHandler(nullptr, BHID_EnumItems, IID_PPV_ARGS(&enumItems));

	if (FAILED(hr)) {
		qCWarning(logAppsFolder) << "BindToHandler(BHID_EnumItems) failed:" << Qt::hex << hr;
		return results;
	}

	auto registry = QHash<QString, QString>();
	auto targets = QHash<QString, QString>();
	auto linkTargets = QHash<QString, QString>();
	auto exeNames = QHash<QString, QString>();

	ComPtr<IShellItem> item;
	while (enumItems->Next(1, item.GetAddressOf(), nullptr) == S_OK) {
		auto current = item;
		item.Reset();

		PWSTR rawParsing = nullptr;
		if (FAILED(current->GetDisplayName(SIGDN_DESKTOPABSOLUTEPARSING, &rawParsing))) continue;
		auto parsingName = takeComString(rawParsing);

		auto token = parsingName;
		if (token.startsWith(APPS_FOLDER_PREFIX, Qt::CaseInsensitive)) {
			token = token.sliced(APPS_FOLDER_PREFIX.length());
		}

		if (token.isEmpty()) continue;

		PWSTR rawDisplay = nullptr;
		auto displayHr = current->GetDisplayName(SIGDN_NORMALDISPLAY, &rawDisplay);
		auto displayName = SUCCEEDED(displayHr) ? takeComString(rawDisplay) : token;

		PWSTR rawFsPath = nullptr;
		auto fsHr = current->GetDisplayName(SIGDN_FILESYSPATH, &rawFsPath);
		auto fsPath = SUCCEEDED(fsHr) ? takeComString(rawFsPath) : QString();

		auto packaged = fsPath.isEmpty();

		QString id;
		QString workingDirectory;
		QVector<QString> keywords;

		if (packaged) {
			id = token.toLower();
			keywords = {token};
		} else {
			auto info = QFileInfo(fsPath);
			id = info.completeBaseName().toLower();
			workingDirectory = info.absolutePath();
			keywords = {info.completeBaseName(), info.fileName()};
		}

		if (id.isEmpty() || registry.contains(id)) continue;

		ParsedDesktopEntryData data;
		data.id = id;
		data.name = displayName;
		data.comment = packaged ? QString() : fsPath;
		data.icon = QStringLiteral("appicon:") + id;
		data.execString = token;
		data.command = {token};
		data.workingDirectory = workingDirectory;
		data.categories = {packaged ? QStringLiteral("PackagedApp") : QStringLiteral("Application")
		};
		data.keywords = keywords;

		registry.insert(id, token);
		results.append(std::move(data));

		auto target = linkTarget(current);
		if (!target.isEmpty()) linkTargets.insert(id, target);
		if (!exeNameOf(target).isEmpty() && !targets.contains(normalizedExe(target))) {
			targets.insert(normalizedExe(target), id);
		}

		for (const auto& path: {target, token}) {
			auto exeName = exeNameOf(path);
			if (!exeName.isEmpty() && !exeNames.contains(exeName)) exeNames.insert(exeName, id);
		}
	}

	// The Apps folder is a shell view that only refreshes with Explorer: without explorer.exe (Aether's own shell)
	// a program installed while Aether runs stayed missing from it, so the launcher could not find it until a
	// restart. List the Start Menu shortcuts it has not got yet straight from the folders.
	{
		auto knownTargets = QSet<QString>();
		for (const auto& t: std::as_const(linkTargets)) knownTargets.insert(normalizedExe(t));

		for (const auto& root: WindowsDesktopEntryBackend::watchPaths()) {
			QDirIterator it(root, {QStringLiteral("*.lnk")}, QDir::Files, QDirIterator::Subdirectories);
			while (it.hasNext()) {
				auto info = QFileInfo(it.next());
				auto base = info.completeBaseName();
				auto id = base.toLower();
				if (id.isEmpty() || registry.contains(id) || id.contains(QStringLiteral("uninstall"))) continue;

				auto path = QDir::toNativeSeparators(info.absoluteFilePath());
				ComPtr<IShellItem> link;
				auto wpath = path.toStdWString();
				if (FAILED(SHCreateItemFromParsingName(wpath.c_str(), nullptr, IID_PPV_ARGS(&link)))) continue;

				auto target = linkTarget(link);
				// the Apps folder merges shortcuts to one program; do the same
				if (!target.isEmpty() && knownTargets.contains(normalizedExe(target))) continue;

				ParsedDesktopEntryData data;
				data.id = id;
				data.name = base;
				data.comment = path;
				data.icon = QStringLiteral("appicon:") + id;
				data.execString = path;
				data.command = {path};
				data.workingDirectory = info.absolutePath();
				data.categories = {QStringLiteral("Application")};
				data.keywords = {base, info.fileName()};

				registry.insert(id, path);
				results.append(std::move(data));

				if (!target.isEmpty()) {
					knownTargets.insert(normalizedExe(target));
					linkTargets.insert(id, target);
					if (!exeNameOf(target).isEmpty() && !targets.contains(normalizedExe(target))) {
						targets.insert(normalizedExe(target), id);
					}
					auto exeName = exeNameOf(target);
					if (!exeName.isEmpty() && !exeNames.contains(exeName)) exeNames.insert(exeName, id);
				}
			}
		}
	}

	{
		QMutexLocker locker(&WindowsDesktopEntryBackend::sRegistryMutex);
		WindowsDesktopEntryBackend::sRegistry = registry;
		WindowsDesktopEntryBackend::sTargets = targets;
		WindowsDesktopEntryBackend::sLinkTargets = linkTargets;
		WindowsDesktopEntryBackend::sExeNames = exeNames;
	}

	qCDebug(logAppsFolder) << "Scanned" << results.size() << "apps from the Windows Apps folder";
	return results;
}

namespace {

void launchToken(const QString& token, const QString& workingDirectory) {
	auto com = ComApartment(COINIT_APARTMENTTHREADED);

	if (isPathToken(token)) {
		auto wpath = token.toStdWString();
		auto wdir = workingDirectory.toStdWString();
		auto info = SHELLEXECUTEINFOW {};
		info.cbSize = sizeof(info);
		info.fMask = SEE_MASK_NOASYNC;
		info.lpVerb = L"open";
		info.lpFile = wpath.c_str();
		info.lpDirectory = wdir.empty() ? nullptr : wdir.c_str();
		info.nShow = SW_SHOWNORMAL;
		if (!ShellExecuteExW(&info)) {
			qCWarning(logAppsFolder) << "ShellExecuteExW failed for" << token << ":" << GetLastError();
		}
		return;
	}

	ComPtr<IApplicationActivationManager> activationManager;
	auto hr = CoCreateInstance(
	    CLSID_ApplicationActivationManager,
	    nullptr,
	    CLSCTX_INPROC_SERVER,
	    IID_PPV_ARGS(&activationManager)
	);

	if (SUCCEEDED(hr)) {
		DWORD pid = 0;
		auto wtoken = token.toStdWString();
		hr = activationManager->ActivateApplication(wtoken.c_str(), nullptr, AO_NONE, &pid);
		if (SUCCEEDED(hr)) return;

		qCDebug(logAppsFolder) << "ActivateApplication failed for" << token << ":" << Qt::hex << hr
		                       << "- falling back to ShellExecuteExW";
	} else {
		qCDebug(logAppsFolder) << "CoCreateInstance(ApplicationActivationManager) failed:"
		                       << Qt::hex << hr;
	}

	auto shellPath = APPS_FOLDER_PREFIX + token;
	auto wpath = shellPath.toStdWString();
	auto wdir = workingDirectory.toStdWString();

	auto info = SHELLEXECUTEINFOW {};
	info.cbSize = sizeof(info);
	info.fMask = SEE_MASK_NOASYNC;
	info.lpVerb = L"open";
	info.lpFile = wpath.c_str();
	info.lpDirectory = wdir.empty() ? nullptr : wdir.c_str();
	info.nShow = SW_SHOWNORMAL;

	if (!ShellExecuteExW(&info)) {
		qCWarning(logAppsFolder) << "ShellExecuteExW failed for" << shellPath << ":"
		                         << GetLastError();
	}
}

class LaunchTask: public QRunnable {
public:
	LaunchTask(QString token, QString workingDirectory)
	    : token(std::move(token))
	    , workingDirectory(std::move(workingDirectory)) {}

	void run() override { launchToken(this->token, this->workingDirectory); }

private:
	QString token;
	QString workingDirectory;
};

} // namespace

void WindowsDesktopEntryBackend::execute(
    const QVector<QString>& command,
    const QString& workingDirectory
) {
	if (command.isEmpty()) {
		qCWarning(logAppsFolder) << "Cannot launch: empty command";
		return;
	}

	WindowsDesktopEntryBackend::launch(command.first(), workingDirectory);
}

void WindowsDesktopEntryBackend::launch(const QString& token, const QString& workingDirectory) {
	if (token.isEmpty()) return;

	auto* task = new LaunchTask(token, workingDirectory);
	task->setAutoDelete(true);
	QThreadPool::globalInstance()->start(task);
}

} // namespace qs::windows
