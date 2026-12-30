pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "StudioStyle.js" as S

// Rory System Monitor Studio › Transformación: numeric position, size, scale,
// rotation and opacity (dragging on the desktop edits the same values).
ColumnLayout {
    id: panel
    required property var monitor
    readonly property var ui: S.of(palette)
    readonly property var e: monitor.primaryElement
    spacing: 10
    Label { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: panel.ui.muted; font.pixelSize: 12; visible: !panel.e
        text: "Selecciona un elemento (en la lista o en el escritorio) para editar su posición y tamaño." }
    StudioSection {
        objectName: "monitorTransform"
        visible: !!panel.e
        title: "Posición y tamaño"
        summary: panel.e ? Math.round(panel.e.x) + ", " + Math.round(panel.e.y) + " · " + Math.round(panel.e.width) + "×" + Math.round(panel.e.height) : ""
        symbol: "pointer"
        SysMonStudioKit.Num { objectName: "monitorX"; monitor: panel.monitor; target: panel.e; path: "x"; label: "Posición X"; from: -400; to: 4000; suffix: " px" }
        SysMonStudioKit.Num { objectName: "monitorY"; monitor: panel.monitor; target: panel.e; path: "y"; label: "Posición Y"; from: -400; to: 2400; suffix: " px" }
        SysMonStudioKit.Num { visible: !!panel.e && !(panel.e.kind === "metric" && panel.e.view === "text") && panel.e.kind !== "text" && panel.e.kind !== "icon"
            monitor: panel.monitor; target: panel.e; path: "width"; label: "Ancho"; from: 1; to: 2000; suffix: " px" }
        SysMonStudioKit.Num { visible: !!panel.e && !(panel.e.kind === "metric" && panel.e.view === "text") && panel.e.kind !== "text" && panel.e.kind !== "icon"
            monitor: panel.monitor; target: panel.e; path: "height"; label: "Alto"; from: 1; to: 2000; suffix: " px" }
        SysMonStudioKit.Num { objectName: "monitorScale"; monitor: panel.monitor; target: panel.e; path: "scale"; label: "Escala"; from: 0.1; to: 6; decimals: 2; suffix: " ×" }
        SysMonStudioKit.Num { monitor: panel.monitor; target: panel.e; path: "rotation"; label: "Rotación"; from: -180; to: 180; suffix: "°" }
        SysMonStudioKit.Num { monitor: panel.monitor; target: panel.e; path: "opacity"; label: "Opacidad"; from: 0; to: 1; decimals: 2 }
        StudioHint { text: "La escala y la rotación parten de la esquina superior izquierda del elemento. Con varios elementos seleccionados, los cambios se aplican a todos." }
    }
}
