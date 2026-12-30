pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "SysMonStudio.js" as M
import "StudioStyle.js" as S

// Rory System Monitor Studio › Colores: colour modes of the graphic, value
// thresholds (unlimited, with hysteresis) and where the threshold colour applies.
ColumnLayout {
    id: panel
    required property var monitor
    readonly property var ui: S.of(palette)
    readonly property var e: monitor.primaryElement
    readonly property bool metric: !!e && e.kind === "metric"
    readonly property var c: e ? e.color : null
    readonly property var inputs: monitor.studio ? monitor.studio.roryCrimsonInputs : null
    spacing: 10
    function editThresholds(mutator, key) {
        const ids = monitor.selection
        monitor.editStudio(d => { let any = false; for (const x of d.elements) if (ids.indexOf(x.id) >= 0 && x.kind === "metric") { if (mutator(x) !== false) any = true } return any }, key || "")
    }
    function editColor(mutator, key) {
        const ids = monitor.selection
        monitor.editStudio(d => { for (const x of d.elements) if (ids.indexOf(x.id) >= 0) mutator(x.color) }, key || "")
    }
    Label { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: panel.ui.muted; font.pixelSize: 12; visible: !panel.e
        text: "Selecciona un elemento para elegir sus colores." }

    StudioSection {
        objectName: "monitorColorMode"
        visible: !!panel.e
        title: "Modo de color del gráfico"
        summary: panel.c ? (M.find(M.COLOR_MODES, panel.c.mode) || {name: ""}).name : ""
        symbol: "palette"
        SysMonStudioKit.Pick { objectName: "monitorColorModeChoice"; monitor: panel.monitor; target: panel.e; path: "color.mode"; title: "Modo"
            ids: M.COLOR_MODES.filter(m => m.id !== "value" || panel.metric).map(m => m.id); labels: M.COLOR_MODES.filter(m => m.id !== "value" || panel.metric).map(m => m.name) }
        SysMonStudioKit.Pick { visible: !!panel.e && panel.metric && ["segments", "segarc", "histogram"].indexOf(panel.e.view) >= 0 && panel.c.mode !== "uniform"
            monitor: panel.monitor; target: panel.e; path: "color.scope"; title: "Aplicar a"; ids: ["element", "segment"]; labels: ["Todo el indicador", "Cada segmento"] }
        StudioHint { visible: !!panel.c && panel.c.mode === "uniform"; text: "Usa el color de relleno (Apariencia)." }
        StudioHint { visible: !!panel.c && panel.c.mode === "value"; text: "Toma el color del umbral en el que está la medición (lista de umbrales, abajo)." }

        ColumnLayout {
            Layout.fillWidth: true
            visible: !!panel.c && (panel.c.mode === "alternate" || panel.c.mode === "palette" || panel.c.mode === "random" && panel.c.fromPalette)
            StudioCaption { text: "Paleta" }
            Repeater {
                model: panel.c ? panel.c.palette.length : 0
                delegate: RowLayout {
                    id: swatch
                    required property int index
                    Layout.fillWidth: true
                    StudioColorEditor { Layout.fillWidth: true; controller: panel.inputs; contextKey: "monitor/palette/" + swatch.index
                        value: panel.c.palette[swatch.index] || "#ffffff"; onColorEdited: col => { const i = swatch.index; panel.editColor(x => { x.palette[i] = col }, "pal" + i) } }
                    StudioButton { text: "Quitar"; kind: "ghost"; enabled: panel.c.palette.length > 1
                        onClicked: { const i = swatch.index; panel.editColor(x => { x.palette.splice(i, 1) }) } }
                }
            }
            StudioButton { text: "Añadir color"; symbol: "plus"; onClicked: panel.editColor(x => { x.palette.push("#ffffff") }) }
        }
        ColumnLayout {
            Layout.fillWidth: true
            visible: !!panel.c && panel.c.mode === "gradient"
            StudioCaption { text: "Degradado" }
            Repeater {
                model: panel.c ? panel.c.gradient.length : 0
                delegate: ColumnLayout {
                    id: stop
                    required property int index
                    Layout.fillWidth: true
                    VisualizerSlider { Layout.fillWidth: true; controller: panel.inputs; explanation: ""; label: "Parada " + (stop.index + 1); from: 0; to: 100; decimals: 0; suffix: " %"
                        value: panel.c.gradient[stop.index].pos * 100; onValueEdited: v => { const i = stop.index; panel.editColor(x => { x.gradient[i].pos = v / 100 }, "gpos" + i) } }
                    RowLayout {
                        StudioColorEditor { Layout.fillWidth: true; controller: panel.inputs; contextKey: "monitor/gradient/" + stop.index
                            value: panel.c.gradient[stop.index].color; onColorEdited: col => { const i = stop.index; panel.editColor(x => { x.gradient[i].color = col }, "gcol" + i) } }
                        StudioButton { text: "Quitar"; kind: "ghost"; enabled: panel.c.gradient.length > 2
                            onClicked: { const i = stop.index; panel.editColor(x => { x.gradient.splice(i, 1) }) } }
                    }
                }
            }
            StudioButton { text: "Añadir parada"; symbol: "plus"; onClicked: panel.editColor(x => { x.gradient.push({pos: 1, color: "#ffffff"}) }) }
            SysMonStudioKit.Num { monitor: panel.monitor; target: panel.e; path: "color.angle"; label: "Ángulo"; from: -180; to: 180; suffix: "°" }
        }
        ColumnLayout {
            Layout.fillWidth: true
            visible: !!panel.c && (panel.c.mode === "random" || panel.c.mode === "rainbow")
            SysMonStudioKit.Flag { visible: !!panel.c && panel.c.mode === "random"; monitor: panel.monitor; target: panel.e; path: "color.fromPalette"; text: "Elegir solo colores de la paleta" }
            SysMonStudioKit.Num { monitor: panel.monitor; target: panel.e; path: "color.saturation"; label: "Saturación"; from: 0; to: 1; decimals: 2 }
            SysMonStudioKit.Num { monitor: panel.monitor; target: panel.e; path: "color.lightness"; label: "Luminosidad"; from: 0; to: 1; decimals: 2 }
            SysMonStudioKit.Num { visible: !!panel.c && panel.c.mode === "random"; monitor: panel.monitor; target: panel.e; path: "color.seed"; label: "Semilla"; from: 0; to: 9999 }
        }
        ColumnLayout {
            Layout.fillWidth: true
            visible: !!panel.c && panel.c.mode !== "uniform" && panel.c.mode !== "value"
            SysMonStudioKit.Pick { monitor: panel.monitor; target: panel.e; path: "color.change"; title: "Cambio de colores"
                ids: M.CHANGES.map(x => x.id); labels: M.CHANGES.map(x => x.name) }
            SysMonStudioKit.Num { visible: !!panel.c && panel.c.change === "interval"; monitor: panel.monitor; target: panel.e; path: "color.interval"; label: "Cada"; from: 1; to: 3600; suffix: " s" }
        }
        SysMonStudioKit.Pick { monitor: panel.monitor; target: panel.e; path: "color.transition"; title: "Transición de color"; ids: ["smooth", "instant"]; labels: ["Gradual", "Inmediata"] }
        SysMonStudioKit.Num { visible: !!panel.c && panel.c.transition === "smooth"; monitor: panel.monitor; target: panel.e; path: "color.duration"; label: "Duración de la transición"; from: 0; to: 5000; suffix: " ms" }
    }

    StudioSection {
        objectName: "monitorThresholds"
        visible: panel.metric
        title: "Umbrales"
        summary: panel.metric ? panel.e.thresholds.length + " tramos" : ""
        symbol: "gauge"
        StudioHint { text: "Cada tramo empieza en su valor y llega hasta el siguiente. Ejemplo: 0 blanco, 40 amarillo, 70 carmesí, 90 rojo intenso. Los valores usan la unidad de la métrica (%, °C, MHz, B/s…)." }
        Repeater {
            model: panel.metric ? panel.e.thresholds.length : 0
            delegate: ColumnLayout {
                id: band
                required property int index
                readonly property var t: panel.e.thresholds[index]
                Layout.fillWidth: true
                objectName: "monitorThreshold_" + index
                RowLayout {
                    Layout.fillWidth: true
                    VisualizerSlider { Layout.fillWidth: true; controller: panel.inputs; explanation: ""; label: "Desde"; from: -50; to: 10000; decimals: 1
                        value: band.t.from > -1e14 ? band.t.from : -50
                        onValueEdited: v => { const i = band.index; panel.editThresholds(x => { x.thresholds[i].from = v; x.thresholds.sort((a, b) => a.from - b.from) }, "thr" + i) } }
                    StudioButton { text: "Quitar"; kind: "ghost"; enabled: panel.e.thresholds.length > 1
                        onClicked: { const i = band.index; panel.editThresholds(x => { x.thresholds.splice(i, 1) }) } }
                }
                StudioColorEditor { Layout.fillWidth: true; controller: panel.inputs; contextKey: "monitor/threshold/" + band.index
                    value: band.t.color; onColorEdited: col => { const i = band.index; panel.editThresholds(x => { x.thresholds[i].color = col }, "thc" + i) } }
            }
        }
        StudioButton { objectName: "monitorAddThreshold"; text: "Añadir umbral"; symbol: "plus"
            onClicked: panel.editThresholds(x => { const last = x.thresholds[x.thresholds.length - 1]; x.thresholds.push({from: (last && last.from > -1e14 ? last.from : 0) + 10, color: "#ffffff"}) }) }
        SysMonStudioKit.Num { objectName: "monitorHysteresis"; monitor: panel.monitor; target: panel.e; path: "hysteresis"; label: "Histéresis"; from: 0; to: 50; decimals: 1 }
        StudioHint { text: "Al bajar, el color cambia solo cuando la medición queda por debajo del umbral menos la histéresis: evita parpadeos cuando el valor oscila junto al límite." }
        SysMonStudioKit.Flag { monitor: panel.monitor; target: panel.e; path: "color.blend"; text: "Mezclar gradualmente entre tramos (en lugar de saltos)" }
        SysMonStudioKit.Paint { monitor: panel.monitor; target: panel.e; path: "naColor"; label: "Color cuando el sensor no está disponible" }
        SysMonStudioKit.Paint { monitor: panel.monitor; target: panel.e; path: "suspendedColor"; label: "Color con la GPU en reposo (automático: el del primer tramo)"; allowEmpty: true }
    }

    StudioSection {
        objectName: "monitorRules"
        visible: panel.metric
        title: "Dónde se aplica el color de los umbrales"
        symbol: "fill"
        StudioHint { text: "El relleno usa los umbrales con el modo «Según el valor de la métrica». Cada texto se activa en Apariencia › su texto › «Usar el color de los umbrales»." }
        SysMonStudioKit.Flag { monitor: panel.monitor; target: panel.e; path: "rules.stroke"; text: "Contorno" }
        SysMonStudioKit.Flag { monitor: panel.monitor; target: panel.e; path: "rules.bg"; text: "Fondo" }
        SysMonStudioKit.Flag { monitor: panel.monitor; target: panel.e; path: "rules.neon"; text: "Neón" }
        SysMonStudioKit.Flag { monitor: panel.monitor; target: panel.e; path: "rules.track"; text: "Pista" }
    }
}
