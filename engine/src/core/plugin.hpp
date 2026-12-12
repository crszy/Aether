#pragma once

#include <qcontainerfwd.h>
#include <qfunctionpointer.h>
#include <qlist.h>

class EngineGeneration;

class QsEnginePlugin {
public:
	QsEnginePlugin() = default;
	virtual ~QsEnginePlugin() = default;
	QsEnginePlugin(QsEnginePlugin&&) = delete;
	QsEnginePlugin(const QsEnginePlugin&) = delete;
	void operator=(QsEnginePlugin&&) = delete;
	void operator=(const QsEnginePlugin&) = delete;

	virtual QString name() { return QString(); }
	virtual QList<QString> dependencies() { return {}; }
	virtual bool applies() { return true; }
	virtual void preinit() {}
	virtual void init() {}
	virtual void registerTypes() {}
	virtual void constructGeneration(EngineGeneration& /*unused*/) {} // NOLINT
	virtual void onReload() {}

	static void registerPlugin(QsEnginePlugin& plugin);
	static void preinitPluginsOnly();
	static void initPlugins();
	static void runConstructGeneration(EngineGeneration& generation);
	static void runOnReload();
};

// NOLINTBEGIN
// MSVC knows no [[gnu::constructor]] (it ignores the attribute without a word), which left the plugin
// list empty in native builds: no PanelWindow, no desktop entries, nothing. A namespace-scope object
// with a constructor emits the same initializer and is kept by MSVC's linker (#88).
#ifdef _MSC_VER
#define QS_REGISTER_PLUGIN(clazz)                                                                        \
	namespace {                                                                                          \
	struct QsPluginRegistrar##clazz {                                                                    \
		QsPluginRegistrar##clazz() {                                                                     \
			static clazz plugin;                                                                         \
			QsEnginePlugin::registerPlugin(plugin);                                                      \
		}                                                                                                \
	};                                                                                                   \
	[[maybe_unused]] static QsPluginRegistrar##clazz qsPluginRegistrar##clazz;                            \
	}
#else
#define QS_REGISTER_PLUGIN(clazz)                                                                  \
	[[gnu::constructor]] void qsInitPlugin() {                                                       \
		static clazz plugin;                                                                           \
		QsEnginePlugin::registerPlugin(plugin);                                                        \
	}
#endif
// NOLINTEND
