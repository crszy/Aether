// Big text for the lock clocks: drawn as curves (sharp at any size, also while it turns), with a soft edge so it
// stays readable on a bright wallpaper.
import QtQuick
import qs.components
import qs.services

StyledText {
    property real px: 40

    renderType: Text.CurveRendering
    font.pixelSize: Math.max(1, px)
    style: Text.Raised
    styleColor: Qt.alpha(Colours.palette.m3shadow, 0.25)
}
