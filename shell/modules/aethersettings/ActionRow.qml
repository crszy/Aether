import QtQuick

// A setting card like SettingRow, but the line under the name wraps (store statuses, file paths, long hints) and
// the controls (buttons, fields, a switch) sit in a row on the right; the card grows to fit.
Rectangle {
    id: row
    property string label: ""
    property string desc: ""
    default property alias controls: ctl.data
    readonly property real textW: Math.max(120, width - 36 - (ctl.width > 0 ? ctl.width + 16 : 0))
    width: parent ? parent.width : 400
    height: Math.max(56, txt.implicitHeight + 24, ctl.height + 24)
    radius: M3.rM
    color: hov.hovered ? M3.surfaceHigh : M3.surfaceC
    Behavior on color { ColorAnimation { duration: 160 } }
    HoverHandler { id: hov }

    Column {
        id: txt
        anchors.left: parent.left
        anchors.leftMargin: 18
        anchors.verticalCenter: parent.verticalCenter
        width: row.textW
        spacing: 3
        T { text: row.label; font.pixelSize: 14; font.weight: Font.Medium; width: parent.width; elide: Text.ElideRight }
        T { kind: "reading"; text: row.desc; visible: row.desc.length > 0; color: M3.inkDim; font.pixelSize: 12; width: parent.width; wrapMode: Text.WordWrap }
    }
    Row {
        id: ctl
        anchors.right: parent.right
        anchors.rightMargin: 14
        anchors.verticalCenter: parent.verticalCenter
        spacing: 8
    }
}
