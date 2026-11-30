// Aether shell (AGPL-3.0-or-later). A small line graph (values 0-100) with a soft fill under it.
import QtQuick
import qs.services

Canvas {
    id: c
    property var values: []
    property color colour: AetherStyle.primary
    property int slots: 30
    onValuesChanged: requestPaint()
    onColourChanged: requestPaint()
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()
    onPaint: {
        const g = getContext("2d");
        g.reset();
        const v = values || [];
        if (v.length < 2)
            return;
        const step = width / Math.max(1, slots - 1);
        const x0 = width - (v.length - 1) * step;
        const y = val => height - 2 - (Math.max(0, Math.min(100, val)) / 100) * (height - 4);
        g.beginPath();
        g.moveTo(x0, y(v[0]));
        for (let i = 1; i < v.length; i++)
            g.lineTo(x0 + i * step, y(v[i]));
        g.lineWidth = 2;
        g.strokeStyle = colour;
        g.lineJoin = "round";
        g.stroke();
        g.lineTo(x0 + (v.length - 1) * step, height);
        g.lineTo(x0, height);
        g.closePath();
        g.fillStyle = Qt.rgba(colour.r, colour.g, colour.b, 0.18);
        g.fill();
    }
}
