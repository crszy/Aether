// Aether shell (AGPL-3.0-or-later). One part of a panel coming in (`barMotion`): after its turn (`order`), the item
// fades in and rises into place. The item needs `property real enter: 1`, with its opacity and a Translate bound to it.
import QtQuick

SequentialAnimation {
    id: rise

    property Item item
    property int order: 0

    function play() {
        if (!item)
            return;
        item.enter = 0;
        restart();
    }

    PauseAnimation { duration: rise.order * 45 }
    NumberAnimation { target: rise.item; property: "enter"; from: 0; to: 1; duration: 420; easing.type: Easing.OutCubic }
}
