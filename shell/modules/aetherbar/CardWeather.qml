// Aether shell (AGPL-3.0-or-later). The weather as a card (the notch's Weather tab, the side rail's weather):
// big temperature and sky, feels like, where, today's low / high, chance of rain, wind and humidity, then the
// next hours in a row. From the shell's Weather service (open-meteo; Settings > Services sets the place).
pragma ComponentBehavior: Bound

import QtQuick
import qs.services

Item {
    id: card
    property bool dark: false
    readonly property color fg: dark ? "#ffffff" : AetherStyle.textMain
    readonly property color sub: dark ? Qt.rgba(1, 1, 1, 0.6) : AetherStyle.textSub
    readonly property color tile: dark ? Qt.rgba(1, 1, 1, 0.07) : Qt.alpha(AetherStyle.palette.m3surfaceContainerHigh, 0.8)
    readonly property var today: Weather.forecast.length > 0 ? Weather.forecast[0] : null
    readonly property var hours: Weather.hourlyForecast.slice(0, Math.max(1, Math.floor(width / 64)))
    readonly property int rain: Weather.hourlyForecast.length > 0 ? Weather.hourlyForecast[0].precipChance : 0

    Component.onCompleted: if (!Weather.cc) Weather.reload()

    Column {
        anchors.centerIn: parent
        visible: !Weather.cc
        spacing: 6
        ASym { anchors.horizontalCenter: parent.horizontalCenter; text: "cloud_off"; size: 36; color: card.sub }
        ATxt { anchors.horizontalCenter: parent.horizontalCenter; text: "No weather yet"; color: card.sub }
        ABtn { anchors.horizontalCenter: parent.horizontalCenter; size: 28; icon: "refresh"; label: "Try again"; base: card.fg; onClicked: Weather.reload() }
    }

    Column {
        visible: !!Weather.cc
        width: parent.width
        spacing: 12

        Item {
            width: parent.width
            height: 96
            ASym {
                id: bigIcon
                anchors.verticalCenter: parent.verticalCenter
                text: Weather.icon
                size: 72
                fill: 1
                color: AetherStyle.primary
            }
            Column {
                x: bigIcon.width + 16
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - x - side.width - 10
                spacing: 2
                ATxt { text: Weather.temp; font.pixelSize: 40; font.weight: Font.Bold; color: card.fg }
                ATxt { width: parent.width; text: Weather.description; font.pixelSize: 14; color: card.fg }
                ATxt { width: parent.width; text: "Feels like " + Weather.feelsLike; font.pixelSize: 12; color: card.sub }
            }
            Column {
                id: side
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4
                Row {
                    anchors.right: parent.right
                    spacing: 4
                    ASym { text: "location_on"; size: 14; color: card.sub }
                    ATxt { text: Weather.city || "Here"; font.pixelSize: 12; color: card.sub; width: Math.min(implicitWidth, 150) }
                }
                ATxt {
                    anchors.right: parent.right
                    visible: !!card.today
                    text: card.today ? "L " + Weather.formatTemp(card.today.minTempC, true) + "   H " + Weather.formatTemp(card.today.maxTempC, true) : ""
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                    color: card.fg
                }
            }
        }

        // rain / wind / humidity
        Row {
            width: parent.width
            spacing: 8
            Repeater {
                model: [
                    { icon: "umbrella", label: "Rain", value: card.rain + "%" },
                    { icon: "air", label: "Wind", value: Math.round(Weather.windSpeed) + " km/h" },
                    { icon: "humidity_percentage", label: "Humidity", value: Weather.humidity + "%" }
                ]
                Rectangle {
                    required property var modelData
                    width: (parent.width - 16) / 3
                    height: 54
                    radius: 14
                    color: card.tile
                    Row {
                        anchors.centerIn: parent
                        spacing: 8
                        ASym { text: parent.parent.modelData.icon; size: 20; color: AetherStyle.primary; anchors.verticalCenter: parent.verticalCenter }
                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            ATxt { text: parent.parent.parent.modelData.value; font.pixelSize: 14; font.weight: Font.Bold; color: card.fg }
                            ATxt { text: parent.parent.parent.modelData.label; font.pixelSize: 11; color: card.sub }
                        }
                    }
                }
            }
        }

        // the next hours
        Row {
            width: parent.width
            spacing: 6
            Repeater {
                model: card.hours
                Rectangle {
                    id: hc
                    required property var modelData
                    required property int index
                    width: card.hours.length > 0 ? (parent.width - 6 * (card.hours.length - 1)) / card.hours.length : 0
                    height: 92
                    radius: 14
                    color: index === 0 ? Qt.alpha(AetherStyle.primary, 0.22) : card.tile
                    Column {
                        anchors.centerIn: parent
                        spacing: 4
                        ATxt {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: hc.index === 0 ? "Now" : (hc.modelData.hour < 10 ? "0" : "") + hc.modelData.hour + ":00"
                            font.pixelSize: 11
                            color: card.sub
                        }
                        ASym { anchors.horizontalCenter: parent.horizontalCenter; text: hc.modelData.icon; size: 22; color: card.fg }
                        ATxt {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: Weather.formatTemp(hc.modelData.tempC, true)
                            font.pixelSize: 13
                            font.weight: Font.Bold
                            color: card.fg
                        }
                        ATxt {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: hc.modelData.precipChance + "%"
                            font.pixelSize: 10
                            color: AetherStyle.primary
                            visible: hc.modelData.precipChance > 0
                        }
                    }
                }
            }
        }
    }
}
