pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls

// Panel de Monitoreo de IA (clic en el indicador): una tarjeta compacta por proveedor, del mismo tamaño, una al lado
// de otra (o apiladas), con los colores del tema activo de Rory o los propios. Solo datos verificables.
ColumnLayout {
    id: panel
    required property var service
    property string theme: "crimson"
    property bool settingsButton: true
    signal settingsRequested()
    spacing: 10
    Component.onCompleted: if (service) { service.panelOpen = true; service.now = Date.now() / 1000 }
    Component.onDestruction: if (service) service.panelOpen = false
    readonly property var lk: service ? service.look : ({})
    readonly property bool sakura: theme === "sakura"
    readonly property var pal: lk.panelColors === "custom"
        ? ({card: lk.panelCard || "#1b1015", text: lk.panelText || "#f4e8eb", muted: Qt.alpha(lk.panelText || "#f4e8eb", .62),
            track: Qt.alpha(lk.panelText || "#f4e8eb", .14), border: Qt.alpha(lk.panelAccent || "#e32b4a", .38), accent: lk.panelAccent || "#e32b4a",
            good: lk.low || "#8fd18b", warn: lk.mid || "#f0b56e", bad: lk.high || "#ff5b6e"})
        : sakura
        ? ({card: "#22111d", text: "#F7C7DA", muted: "#c99bb3", track: "#4E263F", border: "#64314c", accent: "#FF5B9A",
            good: "#9ad99a", warn: "#ffc27a", bad: "#ff6f8f"})
        : ({card: "#1a1014", text: "#f4e8eb", muted: "#b8949e", track: "#492a34", border: "#4f2130", accent: "#e32b4a",
            good: "#8fd18b", warn: "#f0b56e", bad: "#ff5b6e"})
    readonly property bool side: lk.panelLayout !== "stack"

    component Info: Text {
        Layout.fillWidth: true
        color: "#ddd6ed"; font.pixelSize: 13
        wrapMode: Text.Wrap; textFormat: Text.PlainText
    }
    // Archivo nuevo (antes AiMonitorPanel.qml): Quickshell no admite en recarga en caliente componentes internos
    // nuevos en un archivo ya cargado («Dim is not a type»); un archivo nuevo se compila desde cero.
    component Dim: Text {
        Layout.fillWidth: true
        color: "#b5aac8"; font.pixelSize: 12
        wrapMode: Text.Wrap; textFormat: Text.PlainText
    }

    Info {
        visible: !panel.service.active || !!panel.service.failure
        text: panel.service.failure || "El monitor está desactivado. Actívalo en Studio › Monitoreo de IA."
        color: panel.service.failure ? panel.pal.bad : panel.pal.muted
    }
    GridLayout {
        id: grid
        objectName: "aiPanelGrid"
        Layout.fillWidth: true
        columns: panel.side ? Math.max(1, Math.min(panel.service.providers.length, panel.width >= 920 ? 3 : panel.width >= 560 ? 2 : 1)) : 1
        columnSpacing: 10; rowSpacing: 10
        uniformCellWidths: true; uniformCellHeights: true
        Repeater {
            model: panel.service.active ? panel.service.providers : []
            AiProviderCard {
                required property string modelData
                Layout.columnSpan: grid.columns === 2 && panel.service.providers.length === 3 && modelData === "antigravity" ? 2 : 1
                provider: modelData; service: panel.service; pal: panel.pal
                Layout.fillWidth: true; Layout.fillHeight: true
                Layout.preferredWidth: 1; Layout.minimumWidth: 0
            }
        }
    }
    RowLayout {
        Layout.fillWidth: true; spacing: 8
        Layout.rightMargin: panel.settingsButton ? 30 : 0        // deja libre la rosa decorativa de la esquina
        Dim {
            Layout.fillWidth: true
            text: "Cuotas de suscripción publicadas por cada servicio (no son tokens ni consumo de API)."
            color: panel.pal.muted; font.pixelSize: 11
        }
        Text {
            visible: panel.settingsButton
            objectName: "aiPanelSettings"
            text: "Configurar ›"; font.pixelSize: 12; font.bold: true
            color: setMouse.containsMouse ? panel.pal.text : panel.pal.accent
            MouseArea { id: setMouse; anchors.fill: parent; anchors.margins: -4; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: panel.settingsRequested() }
        }
    }
}
