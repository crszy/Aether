#include "screen_adapter.hpp"

#ifdef _WIN32

#include <optional>

#include <qt_windows.h>

#include <dxgi.h>

#include <qguiapplication_platform.h>
#include <qhash.h>
#include <qlogging.h>
#include <qloggingcategory.h>
#include <qquickgraphicsdevice.h>
#include <qquickwindow.h>
#include <qscreen.h>
#include <qscreen_platform.h>
#include <qtenvironmentvariables.h>
#include <qtypes.h>
#include <qvariant.h>

namespace qs::window {

namespace {
Q_LOGGING_CATEGORY(logAdapter, "quickshell.window.adapter", QtWarningMsg);

constexpr UINT MICROSOFT_VENDOR_ID = 0x1414;
constexpr const char* ADAPTER_PROPERTY = "_qs_screenAdapter";

// 0 stands for Qt's own choice, which is the first adapter.
qint64 packLuid(const LUID& luid) {
	return (static_cast<qint64>(luid.HighPart) << 32) | static_cast<qint64>(luid.LowPart);
}

// Only used from the gui thread.
class AdapterMap {
public:
	qint64 adapterFor(HMONITOR monitor) {
		if (this->factory == nullptr || !this->factory->IsCurrent()) this->rebuild();
		return this->adapters.value(monitor, 0);
	}

	bool empty() {
		if (this->factory == nullptr) this->rebuild();
		return this->adapters.isEmpty();
	}

private:
	void rebuild() {
		this->adapters.clear();
		if (this->factory != nullptr) this->factory->Release();
		this->factory = nullptr;

		if (FAILED(CreateDXGIFactory1(IID_PPV_ARGS(&this->factory)))) {
			this->factory = nullptr;
			return;
		}

		IDXGIAdapter1* adapter = nullptr;
		for (UINT i = 0; this->factory->EnumAdapters1(i, &adapter) != DXGI_ERROR_NOT_FOUND; i++) {
			if (adapter == nullptr) break;

			DXGI_ADAPTER_DESC1 desc {};
			auto usable = SUCCEEDED(adapter->GetDesc1(&desc))
			           && (desc.Flags & DXGI_ADAPTER_FLAG_SOFTWARE) == 0
			           && desc.VendorId != MICROSOFT_VENDOR_ID;

			IDXGIOutput* output = nullptr;
			for (UINT o = 0; i != 0 && usable && SUCCEEDED(adapter->EnumOutputs(o, &output)); o++) {
				DXGI_OUTPUT_DESC outputDesc {};
				if (SUCCEEDED(output->GetDesc(&outputDesc))) {
					this->adapters.insert(outputDesc.Monitor, packLuid(desc.AdapterLuid));
				}
				output->Release();
				output = nullptr;
			}

			adapter->Release();
			adapter = nullptr;
		}
	}

	IDXGIFactory1* factory = nullptr;
	QHash<HMONITOR, qint64> adapters;
};

AdapterMap& adapterMap() {
	static AdapterMap map;
	return map;
}

bool enabled = false;

qint64 wantedAdapter(QQuickWindow* window) {
	if (!enabled) return 0;

	auto* parent = window->transientParent();
	auto* screen = parent != nullptr ? parent->screen() : window->screen();
	if (screen == nullptr) return 0;

	auto* native = screen->nativeInterface<QNativeInterface::QWindowsScreen>();
	if (native == nullptr) return 0;

	return adapterMap().adapterFor(native->handle());
}

} // namespace

void initScreenAdapters() {
	if (qEnvironmentVariable("QS_SCREEN_ADAPTER") == QLatin1String("0")) return;
	if (adapterMap().empty()) return;
	enabled = true;

	// QtMultimedia decodes on the default adapter and hangs when the window draws with another one.
	if (!qEnvironmentVariableIsSet("QT_FFMPEG_DECODING_HW_DEVICE_TYPES")) {
		qputenv("QT_FFMPEG_DECODING_HW_DEVICE_TYPES", ",");
	}
}

bool adapterMatchesScreen(QQuickWindow* window) {
	return window->property(ADAPTER_PROPERTY).toLongLong() == wantedAdapter(window);
}

void useScreenAdapter(QQuickWindow* window) {
	auto wanted = wantedAdapter(window);

	if (wanted == 0) {
		window->setGraphicsDevice(QQuickGraphicsDevice());
	} else {
		window->setGraphicsDevice(
		    QQuickGraphicsDevice::fromAdapter(
		        static_cast<quint32>(wanted & 0xffffffff),
		        static_cast<qint32>(wanted >> 32)
		    )
		);
	}

	window->setProperty(ADAPTER_PROPERTY, wanted);
	qCDebug(logAdapter) << window << "draws with adapter" << Qt::hex << wanted;
}

} // namespace qs::window

#endif
