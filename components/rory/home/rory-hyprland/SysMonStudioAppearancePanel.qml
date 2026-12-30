pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "StudioStyle.js" as S

// Rory System Monitor Studio › Apariencia: fill, outline, background, shadow and
// neon of the graphic, plus every option of the name, value, unit and icon texts.
ColumnLayout {
    id: panel
    required property var monitor
    readonly property var ui: S.of(palette)
    readonly property var e: monitor.primaryElement
    readonly property bool metric: !!e && e.kind === "metric"
    readonly property bool shape: !!e && (["rect", "panel", "ellipse", "line"].indexOf(e.kind) >= 0 || metric && e.view !== "text")
    readonly property bool textual: !!e && (e.kind === "text" || e.kind === "icon")
    spacing: 10
    Label { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: panel.ui.muted; font.pixelSize: 12; visible: !panel.e
        text: "Selecciona un elemento para cambiar su aspecto." }

    StudioSection {
        objectName: "monitorFill"
        visible: panel.shape
        title: "Relleno y contorno"
        symbol: "fill"
        SysMonStudioKit.Flag { monitor: panel.monitor; target: panel.e; path: "fill.enabled"; text: "Relleno" }
        SysMonStudioKit.Paint { monitor: panel.monitor; target: panel.e; path: "fill.color"; label: "Color de relleno (los modos de color y los umbrales están en Colores)" }
        SysMonStudioKit.Flag { monitor: panel.monitor; target: panel.e; path: "stroke.enabled"; text: "Contorno" }
        SysMonStudioKit.Num { monitor: panel.monitor; target: panel.e; path: "stroke.width"; label: "Grosor del contorno"; from: 0; to: 20; decimals: 1; suffix: " px" }
        SysMonStudioKit.Paint { monitor: panel.monitor; target: panel.e; path: "stroke.color"; label: "Color del contorno" }
        SysMonStudioKit.Num { visible: !!panel.e && (panel.e.kind === "rect" || panel.e.kind === "panel"); monitor: panel.monitor; target: panel.e; path: "corner"; label: "Radio de las esquinas"; from: 0; to: 400; suffix: " px" }
    }

    StudioSection {
        objectName: "monitorBackground"
        visible: !!panel.e && panel.e.kind !== "panel" && panel.e.kind !== "rect"
        title: "Fondo propio (opcional)"
        summary: panel.e && panel.e.bg.enabled ? "Activado" : "Sin fondo"
        symbol: "fill"
        expanded: false
        SysMonStudioKit.Flag { monitor: panel.monitor; target: panel.e; path: "bg.enabled"; text: "Fondo detrás de este elemento" }
        SysMonStudioKit.Paint { monitor: panel.monitor; target: panel.e; path: "bg.color"; label: "Color del fondo" }
        SysMonStudioKit.Num { monitor: panel.monitor; target: panel.e; path: "bg.radius"; label: "Radio de las esquinas"; from: 0; to: 200; suffix: " px" }
        SysMonStudioKit.Num { monitor: panel.monitor; target: panel.e; path: "bg.padding"; label: "Margen interior"; from: 0; to: 100; suffix: " px" }
        SysMonStudioKit.Num { monitor: panel.monitor; target: panel.e; path: "bg.borderWidth"; label: "Borde"; from: 0; to: 12; decimals: 1; suffix: " px" }
        SysMonStudioKit.Paint { monitor: panel.monitor; target: panel.e; path: "bg.borderColor"; label: "Color del borde" }
    }

    StudioSection {
        objectName: "monitorEffects"
        visible: panel.shape
        title: "Sombra y neón del gráfico"
        symbol: "sparkle"
        expanded: false
        SysMonStudioKit.Flag { monitor: panel.monitor; target: panel.e; path: "shadow.enabled"; text: "Sombra" }
        SysMonStudioKit.Num { monitor: panel.monitor; target: panel.e; path: "shadow.dx"; label: "Desplazamiento X"; from: -60; to: 60; suffix: " px" }
        SysMonStudioKit.Num { monitor: panel.monitor; target: panel.e; path: "shadow.dy"; label: "Desplazamiento Y"; from: -60; to: 60; suffix: " px" }
        SysMonStudioKit.Num { monitor: panel.monitor; target: panel.e; path: "shadow.blur"; label: "Desenfoque"; from: 0; to: 1; decimals: 2 }
        SysMonStudioKit.Num { monitor: panel.monitor; target: panel.e; path: "shadow.opacity"; label: "Opacidad de la sombra"; from: 0; to: 1; decimals: 2 }
        SysMonStudioKit.Paint { monitor: panel.monitor; target: panel.e; path: "shadow.color"; label: "Color de la sombra" }
        SysMonStudioKit.Flag { monitor: panel.monitor; target: panel.e; path: "neon.enabled"; text: "Neón" }
        SysMonStudioKit.Num { monitor: panel.monitor; target: panel.e; path: "neon.intensity"; label: "Intensidad"; from: 0; to: 2; decimals: 2 }
        SysMonStudioKit.Num { monitor: panel.monitor; target: panel.e; path: "neon.radius"; label: "Radio"; from: 0; to: 1; decimals: 2 }
        SysMonStudioKit.Paint { monitor: panel.monitor; target: panel.e; path: "neon.color"; label: "Color del neón (automático: el del gráfico)"; allowEmpty: true }
        StudioHint { text: "Sombra y neón solo se calculan en los elementos que los usan; sin animaciones, no se redibujan." }
    }

    StudioSection {
        objectName: "monitorImage"
        visible: !!panel.e && panel.e.kind === "image"
        title: "Imagen"
        symbol: "image"
        SysMonStudioKit.Words { monitor: panel.monitor; target: panel.e; path: "source"; label: "Archivo local"; placeholder: "file:///ruta/imagen.png" }
        SysMonStudioKit.Pick { monitor: panel.monitor; target: panel.e; path: "fit"; title: "Ajuste"; ids: ["contain", "cover", "stretch", "original"]; labels: ["Contener", "Cubrir", "Estirar", "Tamaño original"] }
    }

    StudioCaption { visible: panel.metric || panel.textual; text: "Textos" }
    SysMonStudioKit.TextStyle { visible: panel.textual; monitor: panel.monitor; target: panel.textual ? panel.e : null; key: panel.e && panel.e.kind === "icon" ? "icon" : "name"; title: panel.e && panel.e.kind === "icon" ? "Símbolo" : "Texto"; expanded: true }
    SysMonStudioKit.TextStyle { visible: panel.metric; monitor: panel.monitor; target: panel.metric ? panel.e : null; key: "value"; title: "Valor"; expanded: true }
    SysMonStudioKit.TextStyle { visible: panel.metric; monitor: panel.monitor; target: panel.metric ? panel.e : null; key: "name"; title: "Nombre"; showContent: true; contentHint: "CPU" }
    SysMonStudioKit.TextStyle { visible: panel.metric; monitor: panel.monitor; target: panel.metric ? panel.e : null; key: "unit"; title: "Unidad (en modo «Texto aparte»)" }
    SysMonStudioKit.TextStyle { visible: panel.metric; monitor: panel.monitor; target: panel.metric ? panel.e : null; key: "icon"; title: "Icono"; showContent: true; contentHint: "Símbolo o emoji, p. ej. ⚙" }
}
