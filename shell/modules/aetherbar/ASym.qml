// Aether shell (AGPL-3.0-or-later). A Material Symbols icon for the notch, rail and card pieces.
import QtQuick
import qs.services

Text {
    property real size: 20
    property real fill: 0
    font.family: "Material Symbols Rounded"
    font.pixelSize: size
    font.variableAxes: ({ FILL: fill })
    color: AetherStyle.textMain
    verticalAlignment: Text.AlignVCenter
    horizontalAlignment: Text.AlignHCenter
}
