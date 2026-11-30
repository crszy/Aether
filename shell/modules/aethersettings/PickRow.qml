// Aether shell (AGPL-3.0-or-later). Pick which of a few things show, kept in their usual order (the notch
// island's tabs, the side rail's buttons). At least one stays on.
import QtQuick

Column {
    id: pr
    property string label: ""
    property var all: []        // [{ id, name }]
    property var chosen: []
    signal picked(var list)
    width: parent ? parent.width : 0
    spacing: 6
    T { text: pr.label; font.pixelSize: 13; font.weight: Font.Medium }
    Flow {
        width: parent.width
        spacing: 8
        Repeater {
            model: pr.all
            Btn {
                id: pb
                required property var modelData
                readonly property bool on: pr.chosen.indexOf(modelData.id) >= 0
                variant: on ? "filled" : "outlined"
                sym: on ? "check" : "add"
                text: modelData.name
                onClicked: {
                    const id = pb.modelData.id;
                    const keep = pr.all.map(x => x.id).filter(x => x === id ? !pb.on : pr.chosen.indexOf(x) >= 0);
                    if (keep.length > 0)
                        pr.picked(keep);
                }
            }
        }
    }
}
