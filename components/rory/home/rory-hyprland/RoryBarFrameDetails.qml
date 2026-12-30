pragma ComponentBehavior: Bound
import QtQuick
import "RoryTheme.js" as Theme
import "RoryBarStyle.js" as Style
import "decor"

// Integración de RoryBar · detalles del marco original cuando la barra principal la
// dibuja el motor modular: borde interior, esquinas florales y las decoraciones
// universales de «rorybar» (Studio › Decoraciones). El fondo y el contorno son la
// apariencia editable de la barra; esto solo añade lo que RoryBar dibuja encima.
Item {
    id: details
    property var studio: null
    property real radius: 10
    readonly property var style: studio && studio.roryBarStyle ? studio.roryBarStyle : Style.defaults()
    readonly property string theme: studio && studio.roryBarTheme === "sakura" ? "sakura" : "crimson"
    readonly property var customColors: style.colors?.[theme] ?? ({})
    DecorHost { anchors.fill: parent; component: "rorybar"; placement: "back"; theme: details.theme; open: true; panelPulse: 0 }
    Rectangle {
        anchors.fill: parent
        anchors.margins: 3
        radius: Math.max(0, details.radius - 3)
        color: "transparent"
        visible: details.style.innerBorder
        border.color: details.customColors.innerBorder || Theme.tone(details.theme, "#810f25", "#F02F7E")
    }
    Image {
        visible: details.style.corners
        opacity: details.style.ornaments
        x: -12; y: -6
        height: parent.height + 12
        width: height * 86 / 108
        source: Theme.art(details.theme, "floral-corner")
        enabled: false
    }
    Image {
        anchors.right: parent.right
        anchors.rightMargin: -12
        y: -6
        height: parent.height + 12
        width: height * 86 / 108
        source: Theme.art(details.theme, "floral-corner")
        mirror: true
        visible: details.style.corners
        opacity: details.style.ornaments
        enabled: false
    }
    DecorHost { anchors.fill: parent; z: 10; component: "rorybar"; placement: "front"; theme: details.theme; open: true; panelPulse: 0 }
}
