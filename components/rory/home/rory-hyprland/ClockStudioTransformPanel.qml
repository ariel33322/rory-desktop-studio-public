pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "ClockStudio.js" as Studio
import "StudioStyle.js" as S

// Rory Clock Studio › Transformación: position, size, rotation, scale and opacity
// of the whole clock or of the selected elements.
ColumnLayout {
    id: panel
    required property ClockSettings settings
    required property var manager
    property var associations: null
    readonly property var ui: S.of(palette)
    readonly property var doc: settings.studioView
    readonly property var e: settings.primaryElement
    readonly property var ids: settings.selection
    readonly property var controller: manager.controller
    spacing: 10
    function set(path, value) { settings.setElements(ids, path, value) }
    // Changing the alignment keeps the element where it is on screen.
    function setAlign(value) {
        const box = settings.studioBoxes[e.id]
        const width = box ? box.w : 0
        const from = e.align === 1 ? 0.5 : e.align === 2 ? 1 : 0, to = value === 1 ? 0.5 : value === 2 ? 1 : 0
        const id = e.id
        settings.editStudio(d => { const x = Studio.find(d.elements, id); x.x = x.x + width * (to - from); x.align = value }, "")
    }

    Label { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: panel.ui.muted; font.pixelSize: 12
        text: panel.e ? "Elemento: " + panel.e.name + (panel.ids.length > 1 ? " (y " + (panel.ids.length - 1) + " más)" : "") : "Reloj completo: mueve el conjunto sin cambiar la posición relativa de sus elementos." }

    // ---- whole clock
    ColumnLayout {
        Layout.fillWidth: true; spacing: 10
        visible: !panel.e
        StudioToggle {
            objectName: "clockVisibility"
            visible: panel.associations !== null
            text: "Reloj visible en este fondo"
            checked: panel.associations?.clockVisible ?? false
            onToggled: panel.associations.setClockVisibility(checked)
        }
        VisualizerSlider { Layout.fillWidth: true; controller: panel.controller; label: "Posición horizontal (%)"; explanation: ""; from: 0; to: 100; step: 0.1; decimals: 1; value: panel.settings.leftPercent * 100; onValueEdited: v => panel.settings.leftPercent = v / 100 }
        VisualizerSlider { Layout.fillWidth: true; controller: panel.controller; label: "Posición vertical (%)"; explanation: ""; from: 0; to: 100; step: 0.1; decimals: 1; value: panel.settings.topPercent * 100; onValueEdited: v => panel.settings.topPercent = v / 100 }
        VisualizerSlider { Layout.fillWidth: true; controller: panel.controller; label: "Anchura del marco (px)"; explanation: ""; from: 40; to: 4096; decimals: 0; value: panel.settings.widgetWidth; onValueEdited: v => panel.settings.customWidth = v }
        VisualizerSlider { Layout.fillWidth: true; controller: panel.controller; label: "Altura del marco (px)"; explanation: ""; from: 40; to: 4096; decimals: 0; value: panel.settings.widgetHeight; onValueEdited: v => panel.settings.customHeight = v }
        VisualizerSlider { Layout.fillWidth: true; controller: panel.controller; label: "Rotación (°)"; explanation: ""; from: -180; to: 180; decimals: 0; value: panel.settings.clockRotation; onValueEdited: v => panel.settings.clockRotation = v }
        VisualizerSlider { Layout.fillWidth: true; controller: panel.controller; label: "Opacidad"; explanation: ""; from: 0; to: 1; decimals: 2; value: panel.settings.widgetOpacity; onValueEdited: v => panel.settings.widgetOpacity = v }
        StudioToggle {
            objectName: "studioClip"
            text: "Recortar al marco del reloj"
            checked: !panel.doc || panel.doc.clip
            onToggled: panel.settings.editStudio(d => { d.clip = checked }, "")
        }
        StudioHint { text: "Sin recorte, los elementos pueden salir del marco y colocarse en cualquier parte del escritorio." }
    }

    // ---- selected elements
    ColumnLayout {
        Layout.fillWidth: true; spacing: 10
        visible: !!panel.e
        StudioHint { visible: !!panel.e && panel.e.locked; text: "Elemento bloqueado: desbloquéalo en Elementos o Capas para moverlo con el puntero." }
        VisualizerSlider { objectName: "studioX"; Layout.fillWidth: true; controller: panel.controller; label: "Posición X (px)"; explanation: ""; from: -2000; to: 4000; decimals: 0; value: panel.e ? panel.e.x : 0
            onValueEdited: v => panel.settings.setElements([panel.e.id], "x", v) }
        VisualizerSlider { objectName: "studioY"; Layout.fillWidth: true; controller: panel.controller; label: "Posición Y (px)"; explanation: ""; from: -2000; to: 4000; decimals: 0; value: panel.e ? panel.e.y : 0
            onValueEdited: v => panel.settings.setElements([panel.e.id], "y", v) }
        StudioChoiceRow {
            objectName: "studioAlign"
            title: "Alineación (punto de anclaje)"
            ids: ["0", "1", "2"]; labels: ["Izquierda", "Centro", "Derecha"]
            current: panel.e ? String(panel.e.align) : "0"
            onChosen: value => panel.setAlign(Number(value))
        }
        StudioHint { text: "El anclaje queda fijo: si cambian los dígitos, el texto crece desde ese punto sin mover los demás elementos." }
        VisualizerSlider { Layout.fillWidth: true; controller: panel.controller; label: "Rotación (°)"; explanation: ""; from: -360; to: 360; decimals: 0; value: panel.e ? panel.e.rotation : 0; onValueEdited: v => panel.set("rotation", v) }
        VisualizerSlider { objectName: "studioScale"; Layout.fillWidth: true; controller: panel.controller; label: "Escala"; explanation: ""; from: 0.05; to: 8; decimals: 2; value: panel.e ? panel.e.scale : 1; onValueEdited: v => panel.set("scale", v) }
        VisualizerSlider { objectName: "studioOpacity"; Layout.fillWidth: true; controller: panel.controller; label: "Opacidad"; explanation: ""; from: 0; to: 1; decimals: 2; value: panel.e ? panel.e.opacity : 1; onValueEdited: v => panel.set("opacity", v) }
        VisualizerSlider { visible: !!panel.e && Studio.isText(panel.e.kind); Layout.fillWidth: true; controller: panel.controller; label: "Ancho de la caja de texto (0 = automático)"; explanation: ""; from: 0; to: 4096; decimals: 0; value: panel.e ? panel.e.box : 0; onValueEdited: v => panel.set("box", v) }
        ColumnLayout {
            Layout.fillWidth: true
            visible: !!panel.e && !Studio.isText(panel.e.kind)
            VisualizerSlider { Layout.fillWidth: true; controller: panel.controller; label: "Ancho (px)"; explanation: ""; from: 0; to: 4096; decimals: 0; value: panel.e ? panel.e.width : 0; onValueEdited: v => panel.set("width", v) }
            VisualizerSlider { Layout.fillWidth: true; controller: panel.controller; label: panel.e && panel.e.kind === "line" ? "Grosor (px)" : "Alto (px)"; explanation: ""; from: 0; to: 4096; decimals: 0; value: panel.e ? panel.e.height : 0; onValueEdited: v => panel.set("height", v) }
            VisualizerSlider { visible: !!panel.e && (panel.e.kind === "rect" || panel.e.kind === "line"); Layout.fillWidth: true; controller: panel.controller; label: "Radio de las esquinas (px)"; explanation: ""; from: 0; to: 500; decimals: 0; value: panel.e ? panel.e.radius : 0; onValueEdited: v => panel.set("radius", v) }
            StudioChoiceRow {
                visible: !!panel.e && panel.e.kind === "image"
                title: "Encuadre de la imagen"
                ids: ["contain", "cover", "stretch", "original"]; labels: ["Contener", "Cubrir", "Estirar", "Tamaño original"]
                current: panel.e ? panel.e.fit : "contain"
                onChosen: value => panel.set("fit", value)
            }
        }
    }
}
