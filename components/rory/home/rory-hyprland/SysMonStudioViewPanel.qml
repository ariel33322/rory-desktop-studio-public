pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "SysMonStudio.js" as M
import "StudioStyle.js" as S

// Rory System Monitor Studio › Representación: how a metric is drawn, its
// geometry, scale, marks, history and value texts.
ColumnLayout {
    id: panel
    required property var monitor
    readonly property var ui: S.of(palette)
    readonly property var e: monitor.primaryElement
    readonly property bool metric: !!e && e.kind === "metric"
    readonly property string view: metric ? e.view : ""
    readonly property bool round: ["ring", "arc", "segarc", "needle"].indexOf(view) >= 0
    readonly property bool bar: ["hbar", "vbar", "segments"].indexOf(view) >= 0
    readonly property bool history: M.isHistory(view)
    spacing: 10
    Label { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: panel.ui.muted; font.pixelSize: 12; visible: !panel.metric
        text: "Selecciona un indicador para elegir su representación." }

    StudioSection {
        objectName: "monitorView"
        visible: panel.metric
        title: "Representación"
        summary: panel.metric ? (M.find(M.VIEWS, panel.view) || {name: ""}).name : ""
        symbol: "shape"
        SysMonStudioKit.Pick { objectName: "monitorViewChoice"; monitor: panel.monitor; target: panel.metric ? panel.e : null; path: "view"; title: "Tipo"
            ids: M.VIEWS.map(v => v.id); labels: M.VIEWS.map(v => v.name) }
        StudioHint { text: "Para combinar representaciones de la misma métrica, usa «Añadir otra representación» en Indicadores: comparten la medición." }
    }

    StudioSection {
        objectName: "monitorGeometry"
        visible: panel.metric && panel.view !== "text"
        title: "Geometría"
        symbol: "sliders"
        SysMonStudioKit.Num { monitor: panel.monitor; target: panel.e; path: "thickness"; label: panel.history ? "Grosor de la línea" : "Grosor"; from: 0.5; to: 80; decimals: 1; suffix: " px" }
        SysMonStudioKit.Num { visible: panel.bar || panel.view === "color"; monitor: panel.monitor; target: panel.e; path: "corner"; label: "Radio de las esquinas"; from: 0; to: 200; suffix: " px" }
        SysMonStudioKit.Flag { visible: panel.bar || panel.round; monitor: panel.monitor; target: panel.e; path: "rounded"; text: "Esquinas y extremos redondeados" }
        SysMonStudioKit.Num { visible: panel.round || panel.view === "ring"; monitor: panel.monitor; target: panel.e; path: "start"; label: "Ángulo inicial (0° = arriba)"; from: -360; to: 360; suffix: "°" }
        SysMonStudioKit.Num { visible: panel.round && panel.view !== "ring"; monitor: panel.monitor; target: panel.e; path: "sweep"; label: "Apertura del arco"; from: 1; to: 360; suffix: "°" }
        SysMonStudioKit.Flag { visible: panel.bar || panel.round; monitor: panel.monitor; target: panel.e; path: "reverse"
            text: panel.round ? "Llenar en sentido antihorario" : panel.view === "vbar" ? "Llenar de arriba abajo" : "Llenar de derecha a izquierda" }
        SysMonStudioKit.Num { visible: panel.view === "segments" || panel.view === "segarc"; monitor: panel.monitor; target: panel.e; path: "segments"; label: "Cantidad de segmentos"; from: 1; to: 60 }
        SysMonStudioKit.Num { visible: panel.view === "segments" || panel.view === "segarc" || panel.view === "histogram"; monitor: panel.monitor; target: panel.e; path: "gap"; label: "Separación"; from: 0; to: 40; decimals: 1; suffix: " px" }
        SysMonStudioKit.Flag { visible: panel.view !== "color"; monitor: panel.monitor; target: panel.e; path: "track.enabled"; text: "Mostrar la pista (parte vacía)" }
        SysMonStudioKit.Paint { visible: panel.view !== "color" && !!panel.e && panel.e.track.enabled; monitor: panel.monitor; target: panel.e; path: "track.color"; label: "Color de la pista" }
    }

    StudioSection {
        objectName: "monitorRange"
        visible: panel.metric && panel.view !== "text"
        title: "Escala y marcas"
        symbol: "gauge"
        expanded: false
        SysMonStudioKit.Pick { monitor: panel.monitor; target: panel.e; path: "range"; title: "Valores mínimo y máximo"
            ids: ["metric", "fixed", "auto"]; labels: ["Los de la métrica", "Personalizados", "Automáticos (según el historial)"] }
        SysMonStudioKit.Num { visible: !!panel.e && panel.e.range !== "metric"; monitor: panel.monitor; target: panel.e; path: "min"; label: "Mínimo"; from: -1000; to: 100000 }
        SysMonStudioKit.Num { visible: !!panel.e && panel.e.range === "fixed"; monitor: panel.monitor; target: panel.e; path: "max"; label: "Máximo"; from: 1; to: 100000 }
        StudioCaption { text: "Marcas de referencia" }
        Repeater {
            model: panel.e ? panel.e.marks.length : 0
            delegate: RowLayout {
                id: mark
                required property int index
                Layout.fillWidth: true
                VisualizerSlider { Layout.fillWidth: true; controller: panel.monitor.studio ? panel.monitor.studio.roryCrimsonInputs : null; explanation: ""
                    label: "Marca " + (mark.index + 1); from: -100; to: 10000; decimals: 1; value: panel.e.marks[mark.index].value
                    onValueEdited: v => { const i = mark.index; panel.monitor.editStudio(d => { M.find(d.elements, panel.e.id).marks[i].value = v }, "mark" + i) } }
                StudioButton { text: "Quitar"; kind: "ghost"; onClicked: { const i = mark.index; panel.monitor.editStudio(d => { M.find(d.elements, panel.e.id).marks.splice(i, 1) }, "") } }
            }
        }
        StudioButton { text: "Añadir marca"; symbol: "plus"
            onClicked: panel.monitor.editStudio(d => { const x = M.find(d.elements, panel.e.id); x.marks.push({value: x.range === "fixed" ? (x.min + x.max) * 0.8 : 80, color: "#ffffff", width: 1.5}) }, "") }
    }

    StudioSection {
        objectName: "monitorHistory"
        visible: panel.history
        title: "Historial"
        symbol: "refresh"
        SysMonStudioKit.Num { monitor: panel.monitor; target: panel.e; path: "history.seconds"; label: "Duración del historial"; from: 10; to: 3600; suffix: " s" }
        SysMonStudioKit.Num { monitor: panel.monitor; target: panel.e; path: "history.sample"; label: "Intervalo de muestreo"; from: 0.25; to: 60; decimals: 2; suffix: " s" }
        SysMonStudioKit.Pick { monitor: panel.monitor; target: panel.e; path: "history.scale"; title: "Escala vertical"; ids: ["fixed", "auto"]; labels: ["Mínimo y máximo", "Automática"] }
        SysMonStudioKit.Flag { monitor: panel.monitor; target: panel.e; path: "history.grid"; text: "Cuadrícula" }
        SysMonStudioKit.Num { visible: !!panel.e && panel.e.history.grid; monitor: panel.monitor; target: panel.e; path: "history.gridLines"; label: "Divisiones"; from: 1; to: 12 }
        SysMonStudioKit.Paint { visible: !!panel.e && panel.e.history.grid; monitor: panel.monitor; target: panel.e; path: "history.gridColor"; label: "Color de la cuadrícula" }
        SysMonStudioKit.Flag { visible: panel.view !== "histogram"; monitor: panel.monitor; target: panel.e; path: "history.smooth"; text: "Suavizado visual de la línea" }
        StudioHint { text: "El suavizado solo cambia el trazo: la curva pasa por cada medición real, no recorta picos y nunca modifica los datos." }
        SysMonStudioKit.Num { visible: panel.view === "area"; monitor: panel.monitor; target: panel.e; path: "history.fillTop"; label: "Relleno arriba"; from: 0; to: 1; decimals: 2 }
        SysMonStudioKit.Num { visible: panel.view === "area"; monitor: panel.monitor; target: panel.e; path: "history.fillBottom"; label: "Relleno abajo"; from: 0; to: 1; decimals: 2 }
        StudioHint { text: "Se guardan como máximo " + panel.monitor.maxHistory + " puntos por gráfica (Rendimiento)." }
    }

    StudioSection {
        objectName: "monitorValueText"
        visible: panel.metric
        title: "Valor y unidades"
        symbol: "sliders"
        expanded: false
        SysMonStudioKit.Num { monitor: panel.monitor; target: panel.e; path: "decimals"; label: "Decimales"; from: 0; to: 4 }
        SysMonStudioKit.Flag { monitor: panel.monitor; target: panel.e; path: "compact"; text: "Formato compacto (2.4 GHz, 1.5k…)" }
        SysMonStudioKit.Pick { monitor: panel.monitor; target: panel.e; path: "unitMode"; title: "Unidad"; ids: ["inline", "separate", "none"]; labels: ["Junto al valor", "Texto aparte", "Sin unidad"] }
        SysMonStudioKit.Words { monitor: panel.monitor; target: panel.e; path: "unit"; label: "Unidad personalizada (vacío = automática)" }
        SysMonStudioKit.Pick { visible: !!panel.e && ["bytes", "rate"].indexOf((M.metric(panel.e.metric) || {}).unit) >= 0; monitor: panel.monitor; target: panel.e; path: "byteUnit"
            title: "Unidad de tamaño"; ids: M.BYTE_UNITS; labels: ["Automática"].concat(M.BYTE_UNITS.slice(1)) }
        SysMonStudioKit.Words { monitor: panel.monitor; target: panel.e; path: "naText"; label: "Texto si el sensor no está disponible" }
        SysMonStudioKit.Words { visible: !!panel.e && (M.metric(panel.e.metric) || {}).group === "GPU"; monitor: panel.monitor; target: panel.e; path: "suspendedText"; label: "Texto con la GPU en reposo" }
        SysMonStudioKit.Words { monitor: panel.monitor; target: panel.e; path: "waitingText"; label: "Texto antes de la primera medición" }
        SysMonStudioKit.Num { visible: panel.view !== "text"; monitor: panel.monitor; target: panel.e; path: "transition"; label: "Transición suave entre valores (0 = sin transición)"; from: 0; to: 3000; suffix: " ms" }
        StudioHint { visible: panel.view !== "text"; text: "Con transición, el indicador se redibuja unos instantes tras cada medición (más consumo). La transición de color está en Colores." }
        SysMonStudioKit.Flag { objectName: "monitorTooltip"; monitor: panel.monitor; target: panel.e; path: "tooltip"; text: "Información detallada al pasar el cursor" }
        StudioHint { text: "Con la información al pasar el cursor, ese indicador recibe el puntero: los clics sobre él ya no llegan al escritorio. El resto sigue dejando pasar los clics." }
    }
}
