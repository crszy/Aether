import QtQuick
import Quickshell.Windows as Win

// The live screen behind the VS menu's window, for its liquid glass. Its own file so an older qs without
// BackdropGrab only fails this Loader (the wallpaper stays as the backdrop) instead of the whole window.
Win.BackdropGrab {}
