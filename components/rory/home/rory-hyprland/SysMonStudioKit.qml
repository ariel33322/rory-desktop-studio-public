import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "SysMonStudio.js" as M
import "StudioStyle.js" as S

// Controls of Rory System Monitor Studio bound to a path of the selected
// elements; every change goes through the design history (undo/redo).
// Used from the panels as SysMonStudioKit.Num, .Flag, .Pick, .Paint, .Words, .TextStyle.
QtObject {
    component Num: VisualizerSlider {
        id: num
        required property var monitor
        required property var target
        required property string path
        property var targetIds: monitor.selection
        Layout.fillWidth: true
        controller: monitor.studio ? monitor.studio.roryCrimsonInputs : null
        explanation: ""
        visible: !!target
        value: { const v = target ? M.getPath(target, path) : undefined; return typeof v === "number" ? v : from }
        onValueEdited: v => monitor.setElements(targetIds, path, decimals > 0 ? v : Math.round(v))
    }
    component Flag: StudioToggle {
        id: flag
        required property var monitor
        required property var target
        required property string path
        property var targetIds: monitor.selection
        visible: !!target
        checked: !!target && M.getPath(target, path) === true
        onToggled: monitor.setElements(targetIds, path, checked)
    }
    component Pick: StudioChoiceRow {
        id: pick
        required property var monitor
        required property var target
        required property string path
        property var targetIds: monitor.selection
        visible: !!target
        current: target ? String(M.getPath(target, path)) : ""
        onChosen: value => {
            const old = M.getPath(pick.target, pick.path)
            pick.monitor.setElements(pick.targetIds, pick.path, typeof old === "number" ? Number(value) : typeof old === "boolean" ? value === "true" : value, "")
        }
    }
    component Paint: ColumnLayout {
        id: paint
        required property var monitor
        required property var target
        required property string path
        property var targetIds: monitor.selection
        property string label: ""
        property bool allowEmpty: false
        Layout.fillWidth: true
        visible: !!target
        spacing: 4
        RowLayout {
            Layout.fillWidth: true
            visible: paint.label !== ""
            Label { Layout.fillWidth: true; text: paint.label; color: S.of(palette).label; wrapMode: Text.WordWrap }
            StudioButton { visible: paint.allowEmpty && !!paint.target && M.getPath(paint.target, paint.path) !== ""; text: "Automático"; kind: "ghost"
                onClicked: paint.monitor.setElements(paint.targetIds, paint.path, "", "") }
        }
        StudioColorEditor {
            Layout.fillWidth: true
            controller: paint.monitor.studio ? paint.monitor.studio.roryCrimsonInputs : null
            showRgb: true
            contextKey: "monitor/" + (paint.target ? paint.target.id : "") + "/" + paint.path
            value: { const v = paint.target ? M.getPath(paint.target, paint.path) : ""; return M.isColor(v) ? v : "#ffffff" }
            onColorEdited: c => paint.monitor.setElements(paint.targetIds, paint.path, c)
        }
    }
    component Words: ColumnLayout {
        id: words
        required property var monitor
        required property var target
        required property string path
        property var targetIds: monitor.selection
        property string label: ""
        property string placeholder: ""
        Layout.fillWidth: true
        visible: !!target
        spacing: 4
        Label { visible: words.label !== ""; Layout.fillWidth: true; text: words.label; color: S.of(palette).label; wrapMode: Text.WordWrap }
        StudioField {
            Layout.fillWidth: true
            placeholderText: words.placeholder
            text: words.target ? String(M.getPath(words.target, words.path)) : ""
            onEditingFinished: if (words.target && text !== String(M.getPath(words.target, words.path))) words.monitor.setElements(words.targetIds, words.path, text, "")
        }
    }
    // Every option of one text (name, value, unit, icon or a text decoration).
    component TextStyle: StudioSection {
        id: ts
        required property var monitor
        required property var target
        required property string key
        property bool showContent: false
        property string contentHint: ""
        readonly property string base: "labels." + key
        readonly property var st: target ? M.getPath(target, base) : null
        readonly property var fonts: Qt.fontFamilies()
        visible: !!st
        expanded: false
        summary: st ? (st.visible ? (st.family || "Fuente del sistema") + " · " + st.size + " px" : "Oculto") : ""
        symbol: "sliders"
        Flag { monitor: ts.monitor; target: ts.target; path: ts.base + ".visible"; text: "Visible" }
        Words { visible: ts.showContent; monitor: ts.monitor; target: ts.target; path: ts.base + ".text"; label: "Contenido"; placeholder: ts.contentHint }
        Label { text: "Fuente instalada"; color: S.of(palette).label }
        StudioCombo {
            Layout.fillWidth: true
            model: ["Fuente del sistema"].concat(ts.fonts)
            currentIndex: ts.st ? (ts.st.family === "" ? 0 : ts.fonts.indexOf(ts.st.family) + 1) : -1
            onActivated: index => ts.monitor.setElements(ts.monitor.selection, ts.base + ".family", index === 0 ? "" : ts.fonts[index - 1], "")
        }
        Num { monitor: ts.monitor; target: ts.target; path: ts.base + ".size"; label: "Tamaño"; from: 4; to: 300; suffix: " px" }
        Pick { monitor: ts.monitor; target: ts.target; path: ts.base + ".weight"; title: "Peso"
            ids: ["300", "400", "500", "600", "700", "800", "900"]; labels: ["Ligera", "Normal", "Media", "Seminegrita", "Negrita", "Extranegrita", "Negra"] }
        Flag { monitor: ts.monitor; target: ts.target; path: ts.base + ".italic"; text: "Cursiva" }
        Num { monitor: ts.monitor; target: ts.target; path: ts.base + ".spacing"; label: "Espaciado entre letras"; from: -20; to: 60; decimals: 1; suffix: " px" }
        Num { monitor: ts.monitor; target: ts.target; path: ts.base + ".dx"; label: "Posición relativa X"; from: -600; to: 600; suffix: " px" }
        Num { monitor: ts.monitor; target: ts.target; path: ts.base + ".dy"; label: "Posición relativa Y"; from: -600; to: 600; suffix: " px" }
        Pick { monitor: ts.monitor; target: ts.target; path: ts.base + ".align"; title: "Anclaje"; ids: ["left", "center", "right"]; labels: ["Izquierda", "Centro", "Derecha"] }
        Num { monitor: ts.monitor; target: ts.target; path: ts.base + ".rotation"; label: "Rotación"; from: -180; to: 180; suffix: "°" }
        Paint { monitor: ts.monitor; target: ts.target; path: ts.base + ".color"; label: "Color" }
        Flag { visible: ts.target && ts.target.kind === "metric"; monitor: ts.monitor; target: ts.target; path: ts.base + ".rule"; text: "Usar el color de los umbrales (sección Colores)" }
        StudioCaption { text: "Contorno" }
        Flag { monitor: ts.monitor; target: ts.target; path: ts.base + ".stroke.enabled"; text: "Contorno" }
        Num { monitor: ts.monitor; target: ts.target; path: ts.base + ".stroke.width"; label: "Grosor"; from: 0; to: 12; decimals: 1; suffix: " px" }
        Paint { monitor: ts.monitor; target: ts.target; path: ts.base + ".stroke.color"; label: "Color del contorno" }
        StudioCaption { text: "Sombra" }
        Flag { monitor: ts.monitor; target: ts.target; path: ts.base + ".shadow.enabled"; text: "Sombra" }
        Num { monitor: ts.monitor; target: ts.target; path: ts.base + ".shadow.dx"; label: "Desplazamiento X"; from: -40; to: 40; suffix: " px" }
        Num { monitor: ts.monitor; target: ts.target; path: ts.base + ".shadow.dy"; label: "Desplazamiento Y"; from: -40; to: 40; suffix: " px" }
        Num { monitor: ts.monitor; target: ts.target; path: ts.base + ".shadow.blur"; label: "Desenfoque"; from: 0; to: 1; decimals: 2 }
        Num { monitor: ts.monitor; target: ts.target; path: ts.base + ".shadow.opacity"; label: "Opacidad"; from: 0; to: 1; decimals: 2 }
        Paint { monitor: ts.monitor; target: ts.target; path: ts.base + ".shadow.color"; label: "Color de la sombra" }
        StudioCaption { text: "Neón" }
        Flag { monitor: ts.monitor; target: ts.target; path: ts.base + ".neon.enabled"; text: "Neón" }
        Num { monitor: ts.monitor; target: ts.target; path: ts.base + ".neon.intensity"; label: "Intensidad"; from: 0; to: 2; decimals: 2 }
        Num { monitor: ts.monitor; target: ts.target; path: ts.base + ".neon.radius"; label: "Radio"; from: 0; to: 1; decimals: 2 }
        Paint { monitor: ts.monitor; target: ts.target; path: ts.base + ".neon.color"; label: "Color del neón (automático: el del texto)"; allowEmpty: true }
    }
}
