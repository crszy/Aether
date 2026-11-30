// Aether shell (AGPL-3.0-or-later). Text in the shell's font for the notch, rail and card pieces.
import QtQuick
import Caelestia.Config
import qs.services

Text {
    font.family: Tokens.font.body.small.family
    font.pixelSize: 13
    color: AetherStyle.textMain
    elide: Text.ElideRight
    verticalAlignment: Text.AlignVCenter
}
