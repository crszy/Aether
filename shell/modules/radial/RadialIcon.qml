// Aether radial menu - one item's icon (AGPL-3.0-or-later, part of the Aether shell). Kando's icon themes:
//   material-symbols-rounded / -outlined / -sharp  a Material Symbols glyph (Aether ships the Rounded font)
//   emoji                                          the emoji as text
//   base64                                         a data: URI (or bare base64 PNG)
//   a path or file URL in icon                     that picture
// anything else (simple-icons, a user theme Aether cannot read): the item's first letter
import QtQuick

Item {
    id: ic

    property var node: null
    property real size: 24
    property color tint: "white"

    readonly property string icon: node ? node.icon : ""
    readonly property string theme: node ? node.iconTheme : ""
    readonly property string kind: {
        if (!icon) return "letter";
        if (theme.indexOf("material-symbols") === 0) return "glyph";
        if (theme === "emoji") return "emoji";
        if (theme === "base64" || icon.indexOf("data:") === 0) return "image";
        if (/^(file:|[a-zA-Z]:[\\/]|\/|\\\\)/.test(icon) || /\.(png|svg|jpe?g|ico|webp)$/i.test(icon)) return "image";
        return "letter";
    }
    readonly property string imageUrl: {
        if (kind !== "image") return "";
        if (icon.indexOf("data:") === 0 || icon.indexOf("file:") === 0) return icon;
        if (theme === "base64") return "data:image/png;base64," + icon;
        return "file:///" + icon.replace(/\\/g, "/").replace(/^\/+/, "");
    }

    implicitWidth: size
    implicitHeight: size
    width: size
    height: size

    Text {
        anchors.centerIn: parent
        visible: ic.kind !== "image"
        text: ic.kind === "letter" ? (ic.node && ic.node.name ? ic.node.name.charAt(0).toUpperCase() : "") : ic.icon
        font.family: ic.kind === "glyph" ? "Material Symbols Rounded" : ""
        font.pixelSize: ic.kind === "letter" ? ic.size * 0.8 : ic.size
        font.weight: ic.kind === "letter" ? Font.Bold : Font.Normal
        color: ic.tint
    }
    Image {
        anchors.fill: parent
        visible: ic.kind === "image"
        source: ic.imageUrl
        sourceSize: Qt.size(ic.size * 2, ic.size * 2)
        fillMode: Image.PreserveAspectFit
        asynchronous: true
    }
}
