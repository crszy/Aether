#pragma once

#ifdef _WIN32

class QQuickWindow;

namespace qs::window {

// If a screen is driven by another graphics adapter than the default one, windows on it draw with
// that adapter, so the compositor doesn't have to copy every frame through system memory.
// Decides once whether this PC needs that. Call before anything loads QtMultimedia.
void initScreenAdapters();

// A window has to be hidden and without graphics resources when its adapter changes.
bool adapterMatchesScreen(QQuickWindow* window);
void useScreenAdapter(QQuickWindow* window);

} // namespace qs::window

#endif
