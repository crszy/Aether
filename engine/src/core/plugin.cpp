#include "plugin.hpp"
#include <algorithm>

#include <qelapsedtimer.h>
#include <qvector.h> // NOLINT (what??)

#include "generation.hpp"
#include "logcat.hpp"

namespace {
QS_LOGGING_CATEGORY(logStartup, "quickshell.startup", QtWarningMsg);

// Function-local so a plugin's registrar (which runs during static initialization, before any of this
// file's globals would be constructed) can never reach the list before it exists (#88).
QVector<QsEnginePlugin*>& pluginList() {
	static auto* list = new QVector<QsEnginePlugin*>(); // NOLINT
	return *list;
}
} // namespace

void QsEnginePlugin::registerPlugin(QsEnginePlugin& plugin) { pluginList().push_back(&plugin); }

void QsEnginePlugin::preinitPluginsOnly() {
	auto& plugins = pluginList();
	plugins.removeIf([](QsEnginePlugin* plugin) { return !plugin->applies(); });

	std::ranges::sort(plugins, [](QsEnginePlugin* a, QsEnginePlugin* b) {
		return b->dependencies().contains(a->name());
	});

	for (QsEnginePlugin* plugin: plugins) {
		plugin->preinit();
	}
}

void QsEnginePlugin::initPlugins() {
	auto& plugins = pluginList();
	plugins.removeIf([](QsEnginePlugin* plugin) { return !plugin->applies(); });

	std::ranges::sort(plugins, [](QsEnginePlugin* a, QsEnginePlugin* b) {
		return b->dependencies().contains(a->name());
	});

	for (QsEnginePlugin* plugin: plugins) {
		plugin->preinit();
	}

	auto timer = QElapsedTimer();
	timer.start();

	for (QsEnginePlugin* plugin: plugins) {
		plugin->init();
		qCDebug(logStartup) << "Initialized plugin" << plugin->name() << "in" << timer.restart() << "ms";
	}

	for (QsEnginePlugin* plugin: plugins) {
		plugin->registerTypes();
	}

	qCDebug(logStartup) << "Registered plugin types in" << timer.restart() << "ms";
}

void QsEnginePlugin::runConstructGeneration(EngineGeneration& generation) {
	auto timer = QElapsedTimer();
	timer.start();

	for (QsEnginePlugin* plugin: pluginList()) {
		plugin->constructGeneration(generation);
		qCDebug(logStartup) << "Constructed generation for plugin" << plugin->name() << "in" << timer.restart() << "ms";
	}
}

void QsEnginePlugin::runOnReload() {
	for (QsEnginePlugin* plugin: pluginList()) {
		plugin->onReload();
	}
}
