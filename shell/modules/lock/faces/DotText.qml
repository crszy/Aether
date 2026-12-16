// Digits drawn from small squares or dots. glyphs: { "0": ["111", "101", ...], ":": [...] }, one string per row.
import QtQuick

Item {
    id: root

    property string text: ""
    property var glyphs: ({})
    property real cell: 10
    property real gap: 2
    property real rad: 0
    property color lit: "white"
    property color unlit: "transparent"

    readonly property int rows: (glyphs["0"] ?? []).length
    // every row of the whole text as one string of 0 and 1, one empty column between letters
    readonly property var lines: {
        const out = [];
        for (let r = 0; r < rows; r++)
            out.push(text.split("").map(c => (glyphs[c] ?? glyphs["0"])[r]).join("0"));
        return out;
    }
    readonly property int cols: lines[0]?.length ?? 0

    implicitWidth: Math.max(0, cols * (cell + gap) - gap)
    implicitHeight: Math.max(0, rows * (cell + gap) - gap)

    Repeater {
        model: root.rows * root.cols

        Rectangle {
            required property int index
            readonly property int col: index % Math.max(1, root.cols)
            readonly property int row: Math.floor(index / Math.max(1, root.cols))

            x: col * (root.cell + root.gap)
            y: row * (root.cell + root.gap)
            width: root.cell
            height: root.cell
            radius: root.rad
            antialiasing: root.rad > 0
            color: root.lines[row]?.charAt(col) === "1" ? root.lit : root.unlit

            Behavior on color { ColorAnimation { duration: 180 } }
        }
    }
}
