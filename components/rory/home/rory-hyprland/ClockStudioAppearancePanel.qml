pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "ClockStudio.js" as Studio
import "StudioStyle.js" as S

// Rory Clock Studio › Apariencia: typography, fill, outline, shadow and neon.
// With «Reloj completo» selected, changes apply to every text element.
ColumnLayout {
    id: panel
    required property ClockSettings settings
    required property var manager
    readonly property var ui: S.of(palette)
    readonly property var doc: settings.studioView
    readonly property bool all: settings.primaryId === "clock"
    readonly property var e: settings.primaryElement || (doc ? doc.elements.find(x => Studio.isText(x.kind)) || null : null)
    readonly property var ids: all ? ["clock"] : settings.selection
    readonly property bool text: !!e && Studio.isText(e.kind)
    readonly property var controller: manager.controller
    readonly property string key: manager.activeId + "/" + (e ? e.id : "")
    readonly property var fonts: Qt.fontFamilies()
    spacing: 10
    function set(path, value) { settings.setElements(ids, path, value, undefined, all ? Studio.TEXT_KINDS : null) }

    Label { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: panel.ui.muted; font.pixelSize: 12
        text: panel.all ? "Reloj completo: los cambios se aplican a todos los textos." : panel.e ? "Elemento: " + panel.e.name : "" }

    StudioSection {
        objectName: "studioTypography"
        visible: panel.text
        title: "Tipografía"
        summary: panel.e ? panel.e.family + " · " + panel.e.size + " px" : ""
        symbol: "sliders"
        Label { text: "Fuente instalada"; color: panel.ui.label }
        StudioCombo {
            objectName: "studioFont"
            Layout.fillWidth: true
            model: panel.fonts
            currentIndex: panel.e ? panel.fonts.indexOf(panel.e.family) : -1
            onActivated: index => panel.set("family", panel.fonts[index])
        }
        StudioField { Layout.fillWidth: true; placeholderText: "Buscar o escribir el nombre de la fuente"; text: panel.e ? panel.e.family : ""
            onEditingFinished: if (text.trim() && panel.e && text !== panel.e.family) panel.set("family", text.trim()) }
        VisualizerSlider { objectName: "studioSize"; Layout.fillWidth: true; controller: panel.controller; label: "Tamaño de fuente (px)"; explanation: ""; from: 4; to: 600; decimals: 0; value: panel.e ? panel.e.size : 16; onValueEdited: v => panel.set("size", v) }
        StudioChoiceRow {
            objectName: "studioWeight"
            title: "Peso tipográfico"
            ids: ["100", "200", "300", "400", "500", "600", "700", "800", "900"]
            labels: ["Fina", "Extraligera", "Ligera", "Normal", "Media", "Seminegrita", "Negrita", "Extranegrita", "Negra"]
            current: panel.e ? String(panel.e.weight) : "400"
            onChosen: value => panel.set("weight", Number(value))
        }
        StudioToggle { objectName: "studioItalic"; text: "Cursiva"; checked: !!panel.e && panel.e.italic; onToggled: panel.set("italic", checked) }
        VisualizerSlider { objectName: "studioSpacing"; Layout.fillWidth: true; controller: panel.controller; label: "Espaciado entre caracteres (px)"; explanation: ""; from: -60; to: 200; decimals: 1; value: panel.e ? panel.e.spacing : 0; onValueEdited: v => panel.set("spacing", v) }
        StudioToggle { objectName: "studioTabular"; text: "Dígitos de ancho fijo"; checked: !!panel.e && panel.e.tabular; onToggled: panel.set("tabular", checked) }
        StudioHint { text: "Con dígitos de ancho fijo, la hora ocupa siempre lo mismo aunque cambien los números (si la fuente lo admite)." }
    }

    StudioSection {
        objectName: "studioFill"
        visible: !!panel.e && panel.e.kind !== "image"
        title: "Relleno"
        summary: panel.e && panel.e.fill.enabled ? panel.e.fill.color : "Sin relleno"
        symbol: "fill"
        StudioToggle { objectName: "studioFillEnabled"; text: "Relleno"; checked: !!panel.e && panel.e.fill.enabled; onToggled: panel.set("fill.enabled", checked) }
        StudioColorEditor { Layout.fillWidth: true; controller: panel.controller; showRgb: true; contextKey: panel.key + "/fill"
            value: panel.e ? panel.e.fill.color : "#ffffff"; onColorEdited: c => panel.set("fill.color", c) }
        StudioHint { text: "Es el color base. Los modos de la sección Colores (paleta, degradado, arcoíris…) parten de él." }
    }

    StudioSection {
        objectName: "studioStroke"
        visible: !!panel.e && panel.e.kind !== "image"
        title: "Contorno"
        summary: panel.e && panel.e.stroke.enabled ? panel.e.stroke.width + " px · " + panel.e.stroke.color : "Sin contorno"
        symbol: "shape"
        expanded: false
        StudioToggle { objectName: "studioStrokeEnabled"; text: "Contorno"; checked: !!panel.e && panel.e.stroke.enabled; onToggled: panel.set("stroke.enabled", checked) }
        StudioColorEditor { Layout.fillWidth: true; controller: panel.controller; showRgb: true; contextKey: panel.key + "/stroke"
            value: panel.e ? panel.e.stroke.color : "#000000"; onColorEdited: c => panel.set("stroke.color", c) }
        VisualizerSlider { objectName: "studioStrokeWidth"; Layout.fillWidth: true; controller: panel.controller; label: "Grosor del contorno"; explanation: ""; from: 0; to: 24; decimals: 1; suffix: " px"; value: panel.e ? panel.e.stroke.width : 1; onValueEdited: v => panel.set("stroke.width", v) }
    }

    StudioSection {
        objectName: "studioShadow"
        visible: !!panel.e
        title: "Sombra"
        summary: panel.e && panel.e.shadow.enabled ? "Activada" : "Desactivada"
        symbol: "peek"
        expanded: false
        StudioToggle { objectName: "studioShadowEnabled"; text: "Sombra"; checked: !!panel.e && panel.e.shadow.enabled; onToggled: panel.set("shadow.enabled", checked) }
        StudioColorEditor { Layout.fillWidth: true; controller: panel.controller; contextKey: panel.key + "/shadow"
            value: panel.e ? panel.e.shadow.color : "#000000"; onColorEdited: c => panel.set("shadow.color", c) }
        VisualizerSlider { Layout.fillWidth: true; controller: panel.controller; label: "Desplazamiento X"; explanation: ""; from: -200; to: 200; decimals: 0; suffix: " px"; value: panel.e ? panel.e.shadow.dx : 0; onValueEdited: v => panel.set("shadow.dx", v) }
        VisualizerSlider { Layout.fillWidth: true; controller: panel.controller; label: "Desplazamiento Y"; explanation: ""; from: -200; to: 200; decimals: 0; suffix: " px"; value: panel.e ? panel.e.shadow.dy : 0; onValueEdited: v => panel.set("shadow.dy", v) }
        VisualizerSlider { Layout.fillWidth: true; controller: panel.controller; label: "Desenfoque"; explanation: ""; from: 0; to: 100; decimals: 0; suffix: " %"; value: panel.e ? panel.e.shadow.blur * 100 : 0; onValueEdited: v => panel.set("shadow.blur", v / 100) }
        VisualizerSlider { Layout.fillWidth: true; controller: panel.controller; label: "Opacidad de la sombra"; explanation: ""; from: 0; to: 100; decimals: 0; suffix: " %"; value: panel.e ? panel.e.shadow.opacity * 100 : 0; onValueEdited: v => panel.set("shadow.opacity", v / 100) }
    }

    StudioSection {
        objectName: "studioNeon"
        visible: !!panel.e
        title: "Neón"
        summary: panel.e && panel.e.neon.enabled ? "Activado · intensidad " + Math.round(panel.e.neon.intensity * 100) + " %" : "Desactivado"
        symbol: "sparkle"
        expanded: false
        StudioToggle { objectName: "studioNeonEnabled"; text: "Neón"; checked: !!panel.e && panel.e.neon.enabled; onToggled: panel.set("neon.enabled", checked) }
        StudioToggle { text: "Color automático (el del relleno)"; checked: !!panel.e && panel.e.neon.color === ""
            onToggled: panel.set("neon.color", checked ? "" : (panel.e.fill.color.length === 9 ? "#" + panel.e.fill.color.slice(3) : panel.e.fill.color)) }
        StudioColorEditor { visible: !!panel.e && panel.e.neon.color !== ""; Layout.fillWidth: true; controller: panel.controller; contextKey: panel.key + "/neon"
            value: panel.e && panel.e.neon.color ? panel.e.neon.color : "#ffffff"; onColorEdited: c => panel.set("neon.color", c) }
        VisualizerSlider { objectName: "studioNeonIntensity"; Layout.fillWidth: true; controller: panel.controller; label: "Intensidad"; explanation: ""; from: 0; to: 200; decimals: 0; suffix: " %"; value: panel.e ? panel.e.neon.intensity * 100 : 0; onValueEdited: v => panel.set("neon.intensity", v / 100) }
        VisualizerSlider { Layout.fillWidth: true; controller: panel.controller; label: "Radio"; explanation: ""; from: 0; to: 100; decimals: 0; suffix: " %"; value: panel.e ? panel.e.neon.radius * 100 : 0; onValueEdited: v => panel.set("neon.radius", v / 100) }
    }
}
