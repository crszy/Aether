import QtQuick

// A named block on a Rice page: one small heading, one line saying what the block is about, then its rows.
// Every row under it says what it changes, so nobody has to guess from a bare label.
Column {
    id: sect

    property string title: ""
    property string sub: ""
    default property alias content: rows.data

    width: parent ? parent.width : 800
    spacing: 6

    T {
        text: sect.title
        font.pixelSize: 11
        font.weight: Font.DemiBold
        font.letterSpacing: 0.7
        color: M3.inkDim
        visible: text.length > 0
    }
    T {
        width: parent.width
        visible: sect.sub.length > 0
        wrapMode: Text.WordWrap
        text: sect.sub
        font.pixelSize: 12
        color: M3.inkDim
    }
    Column {
        id: rows
        width: parent.width
        spacing: 6
        topPadding: 4
    }
    Item { width: 1; height: 6 }
}
