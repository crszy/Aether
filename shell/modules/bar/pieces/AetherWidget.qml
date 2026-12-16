// Mix & match bar piece: one of the Aether bar's own widgets ("aether:<id>", ids in aetherbar/AetherWidgets.js:
// "aether:rings", "aether:openapps", "aether:clock" ...) for any other bar.
import QtQuick
import qs.modules.aetherbar

BarWidget {
    id: root

    property string widgetId: ""

    wid: widgetId
    vertical: true       // false = a horizontal bar; filled in by MixPiece
    barH: 34
    edge: vertical ? "left" : "top"
}
