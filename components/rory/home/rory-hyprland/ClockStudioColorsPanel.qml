pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "ClockStudio.js" as Studio
import "StudioStyle.js" as S

// Rory Clock Studio › Colores: colour modes, per element or per character,
// when they change and how (instant or smooth). Reuses the visualizer's
// colour list editor (ColorStopsEditor) without changing it.
ColumnLayout {
    id: panel
    required property ClockSettings settings
    required property var manager
    readonly property var ui: S.of(palette)
    readonly property var doc: settings.studioView
    readonly property bool all: settings.primaryId === "clock"
    readonly property var e: settings.primaryElement || (doc ? doc.elements.find(x => Studio.isText(x.kind)) || null : null)
    readonly property var c: e ? e.color : Studio.elementDefaults("text").color
    readonly property var ids: all ? ["clock"] : settings.selection
    readonly property var controller: manager.controller
    readonly property string key: manager.activeId + "/" + (e ? e.id : "")
    spacing: 10
    function set(path, value) { settings.setElements(ids, "color." + path, value, undefined, all ? Studio.TEXT_KINDS : null) }

    Label { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: panel.ui.muted; font.pixelSize: 12
        text: panel.all ? "Reloj completo: el modo se aplica a todos los textos." : panel.e ? "Elemento: " + panel.e.name : "" }
    StudioChoiceRow {
        objectName: "studioColorMode"
        title: "Modo de color"
        ids: Studio.COLOR_MODES.map(m => m.id); labels: Studio.COLOR_MODES.map(m => m.name)
        current: panel.c.mode
        onChosen: value => panel.set("mode", value)
    }
    StudioChoiceRow {
        objectName: "studioColorScope"
        visible: panel.c.mode !== "uniform" && !!panel.e && Studio.isText(panel.e.kind)
        title: "Aplicar"
        ids: ["element", "char"]; labels: ["Por elemento", "Por carácter"]
        current: panel.c.scope
        onChosen: value => panel.set("scope", value)
    }
    StudioHint {
        text: ({uniform: "Un solo color: el del relleno (Apariencia).",
            alternate: "Alterna el color del relleno con el primer color de la paleta.",
            random: "Colores aleatorios; cambian solo cuando lo indica «Cambio de color».",
            palette: "Recorre los colores de la paleta en orden.",
            gradient: "Degradado con paradas y ángulo; por carácter, cada letra toma un punto del degradado.",
            rainbow: "Recorre el círculo de color con la saturación y el brillo elegidos."})[panel.c.mode] || ""
    }

    StudioSection {
        objectName: "studioPalette"
        visible: ["alternate", "palette", "random"].indexOf(panel.c.mode) >= 0
        title: "Paleta"
        summary: panel.c.palette.length + " colores"
        symbol: "palette"
        ColorStopsEditor {
            Layout.fillWidth: true
            controller: panel.controller
            contextKey: panel.key + "/palette"
            stops: panel.c.palette.map(color => ({color: color, pos: 0}))
            onStopsEdited: list => panel.set("palette", list.map(s => s.color))
        }
        StudioToggle { visible: panel.c.mode === "random"; text: "Usar solo los colores de la paleta"; checked: panel.c.fromPalette; onToggled: panel.set("fromPalette", checked) }
    }
    StudioSection {
        objectName: "studioGradient"
        visible: panel.c.mode === "gradient"
        title: "Degradado"
        summary: panel.c.gradient.length + " paradas · " + Math.round(panel.c.angle) + "°"
        symbol: "palette"
        ColorStopsEditor {
            Layout.fillWidth: true
            controller: panel.controller
            positions: true
            contextKey: panel.key + "/gradient"
            stops: panel.c.gradient
            onStopsEdited: list => panel.set("gradient", list)
        }
        VisualizerSlider { Layout.fillWidth: true; controller: panel.controller; label: "Ángulo"; explanation: ""; from: -180; to: 180; decimals: 0; suffix: "°"; value: panel.c.angle; onValueEdited: v => panel.set("angle", v) }
    }
    StudioSection {
        objectName: "studioHue"
        visible: panel.c.mode === "rainbow" || (panel.c.mode === "random" && !panel.c.fromPalette)
        title: panel.c.mode === "rainbow" ? "Arcoíris" : "Colores aleatorios"
        summary: "Saturación y brillo"
        symbol: "sparkle"
        VisualizerSlider { Layout.fillWidth: true; controller: panel.controller; label: "Saturación"; explanation: ""; from: 0; to: 100; decimals: 0; suffix: " %"; value: panel.c.saturation * 100; onValueEdited: v => panel.set("saturation", v / 100) }
        VisualizerSlider { Layout.fillWidth: true; controller: panel.controller; label: "Brillo"; explanation: ""; from: 0; to: 100; decimals: 0; suffix: " %"; value: panel.c.lightness * 100; onValueEdited: v => panel.set("lightness", v / 100) }
        VisualizerSlider { visible: panel.c.mode === "rainbow"; Layout.fillWidth: true; controller: panel.controller; label: "Tono inicial"; explanation: ""; from: -180; to: 180; decimals: 0; suffix: "°"; value: panel.c.angle; onValueEdited: v => panel.set("angle", v) }
    }
    StudioButton {
        objectName: "studioReshuffle"
        visible: panel.c.mode === "random"
        text: "Generar nueva distribución"; symbol: "refresh"
        onClicked: panel.set("seed", (panel.c.seed + 1) % 1000000)
    }

    StudioSection {
        objectName: "studioColorChange"
        visible: panel.c.mode !== "uniform"
        title: "Cambio de color"
        summary: (Studio.find(Studio.CHANGES, panel.c.change) || {name: ""}).name + " · " + (panel.c.transition === "smooth" ? "suave" : "instantáneo")
        symbol: "motion"
        StudioChoiceRow {
            objectName: "studioColorChangeMode"
            title: "Cuándo cambia"
            ids: Studio.CHANGES.map(m => m.id); labels: Studio.CHANGES.map(m => m.name)
            current: panel.c.change
            onChosen: value => panel.set("change", value)
        }
        VisualizerSlider { visible: panel.c.change === "interval"; Layout.fillWidth: true; controller: panel.controller; label: "Intervalo"; explanation: ""; from: 1; to: 3600; decimals: 0; suffix: " s"; value: panel.c.interval; onValueEdited: v => panel.set("interval", v) }
        StudioHint { visible: panel.c.change === "beat"; text: "Usa el audio que ya captura el visualizador: solo cambia mientras el visualizador está activo." }
        StudioChoiceRow {
            title: "Transición"
            ids: ["instant", "smooth"]; labels: ["Instantánea", "Suave"]
            current: panel.c.transition
            onChosen: value => panel.set("transition", value)
        }
        VisualizerSlider { visible: panel.c.transition === "smooth"; Layout.fillWidth: true; controller: panel.controller; label: "Duración de la transición"; explanation: ""; from: 0; to: 5000; decimals: 0; suffix: " ms"; value: panel.c.duration; onValueEdited: v => panel.set("duration", v) }
    }
}
