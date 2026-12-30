pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "RoryTheme.js" as Theme

// Centro exclusivo de Rory: panel independiente del centro de notificaciones del sistema. Se abre desde el icono
// permanente de Rory en RoryBar y reutiliza RoryAssistantSection en modo dedicado (estado emocional con animaciones,
// mensajes pendientes, historial, acceso al chat y al panel emocional completo).
ColumnLayout {
    id: center
    required property var link              // RoryAssistantLink
    required property var options           // StudioController.roryAssistantOptions
    required property string theme
    signal dismissed()
    spacing: 10

    RowLayout {
        Layout.fillWidth: true
        Label {
            Layout.fillWidth: true
            text: "Centro de Rory"
            color: Theme.tone(center.theme, "#ffe9ee", "#F7C7DA")
            font.pixelSize: 21
            font.family: "Liberation Serif"
        }
        RoryButton { theme: center.theme; tooltipEnabled: false; text: "Cerrar"; onClicked: center.dismissed() }
    }
    RoryAssistantSection {
        objectName: "roryAssistantCenterSection"
        Layout.fillWidth: true
        link: center.link
        options: center.options
        theme: center.theme
        dedicated: true
    }
}
