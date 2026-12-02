pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "StudioStyle.js" as S
Item {
    id:panel
    required property WallpaperSettings settings
    readonly property var ui:S.of(palette)
    implicitHeight:content.implicitHeight
    Column {
        id:content;width:parent.width;spacing:12
        Text { width: parent.width; visible: !panel.ui.legacy; wrapMode: Text.WordWrap; text: "Cómo se ajusta la imagen a la pantalla y cuánto se oscurece para que el reloj y el visualizador destaquen."; color: panel.ui.muted; font.pixelSize: 12 }
        RowLayout {
            width: parent.width
            spacing: 10
            Text { Layout.preferredWidth: panel.ui.legacy ? -1 : 90; text: "Encuadre"; color: panel.ui.legacy ? "#d5c3cb" : panel.ui.label; font.pixelSize: panel.ui.legacy ? 12 : 13 }
            StudioCombo {
                id: fitPicker;objectName:"wallpaperFitMode"
                Layout.fillWidth: true
                model: ["Rellenar", "Ajustar", "Centrar"]
                currentIndex: ({fill: 0, fit: 1, center: 2})[panel.settings.fitMode] ?? 0
                onActivated: index => panel.settings.fitMode = ["fill", "fit", "center"][index]
            }
        }
        RowLayout {
            width: parent.width
            spacing: 10
            Text { Layout.preferredWidth: panel.ui.legacy ? -1 : 90; text: "Oscurecer"; color: panel.ui.legacy ? "#d5c3cb" : panel.ui.label; font.pixelSize: panel.ui.legacy ? 12 : 13 }
            Slider {
                id: dimSlider
                objectName:"wallpaperDim"; Layout.fillWidth: true; from: 0; to: 0.55; value: panel.settings.dim; onMoved: panel.settings.dim = value
                hoverEnabled: true
                background: Rectangle {
                    x: dimSlider.leftPadding; y: dimSlider.topPadding + (dimSlider.availableHeight - height) / 2
                    implicitWidth: 120; implicitHeight: 4; width: dimSlider.availableWidth; height: 4; radius: 2; color: panel.ui.track
                    Rectangle { width: dimSlider.visualPosition * parent.width; height: parent.height; radius: 2; color: panel.ui.trackFill }
                }
                handle: Rectangle {
                    x: dimSlider.leftPadding + dimSlider.visualPosition * (dimSlider.availableWidth - width)
                    y: dimSlider.topPadding + (dimSlider.availableHeight - height) / 2
                    implicitWidth: 14; implicitHeight: 14; radius: 7
                    color: dimSlider.pressed ? panel.ui.handlePressed : panel.ui.handle; border.color: panel.ui.handleBorder; border.width: panel.ui.legacy ? 1 : 2
                    scale: !panel.ui.legacy && (dimSlider.pressed || dimSlider.hovered) ? 1.18 : 1
                    Behavior on scale { enabled: !panel.ui.legacy; NumberAnimation { duration: S.fast } }
                }
            }
            Text { Layout.preferredWidth: 38; horizontalAlignment: Text.AlignRight; text: Math.round(panel.settings.dim * 100) + "%"; color: panel.ui.legacy ? "#b99da8" : panel.ui.muted; font.pixelSize: 11 }
        }
    }
}
