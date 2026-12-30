pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import "BarGraphics.js" as G
import "StudioStyle.js" as S

// Rory Bar Studio · campo de color. Reutiliza StudioColorEditor (tono/saturación,
// HEX, RGB, brillo) y añade: vínculo con la paleta del sistema, opacidad,
// recientes, favoritos, paletas propias y copiar/pegar.
// Un color independiente (#RRGGBB) no cambia al cambiar el tema; uno vinculado
// (@accent, @text…) toma el color de la paleta de la barra.
ColumnLayout {
    id: field
    required property var store
    property var controller: null
    property string value: ""
    property string label: "Color"
    property bool allowEmpty: false
    property bool showOpacity: false
    property real opacityValue: 1
    property string contextKey: ""
    property var colors: G.palette()
    property bool open: false
    readonly property bool linked: G.tokens.indexOf(value) >= 0
    readonly property string shown: G.hex(value || "#000000", colors)
    readonly property var ui: S.of(palette)
    signal picked(string color)
    signal opacityPicked(real opacity)
    spacing: 4
    Layout.fillWidth: true
    function choose(c) { if (G.isHex(c)) store.noteColor(c); picked(c) }

    RowLayout {
        Layout.fillWidth: true
        spacing: 6
        Label { Layout.fillWidth: true; text: field.label; color: field.ui.label; wrapMode: Text.WordWrap }
        Rectangle {
            objectName: "colorSwatch"
            implicitWidth: 34; implicitHeight: 22; radius: 5
            color: field.value === "" ? "transparent" : field.shown
            opacity: field.value === "" ? 1 : Math.max(.25, field.opacityValue)
            border.color: field.ui.border; border.width: 1
            Label { anchors.centerIn: parent; visible: field.value === ""; text: "∅"; color: field.ui.muted }
            Label { anchors.centerIn: parent; visible: field.linked; text: "⛓"; font.pixelSize: 11; color: "white"; style: Text.Outline; styleColor: "black" }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: field.open = !field.open }
            ToolTip.visible: tipArea.containsMouse
            ToolTip.text: field.value === "" ? "Sin color" : field.linked ? G.tokenNames[field.value] + " (" + field.shown + ")" : field.value
            MouseArea { id: tipArea; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
        }
        StudioToolButton { text: field.open ? "▴" : "▾"; Accessible.name: field.open ? "Cerrar el selector" : "Abrir el selector"; onClicked: field.open = !field.open }
    }
    ColumnLayout {
        Layout.fillWidth: true
        visible: field.open
        spacing: 6
        StudioChoiceRow {
            title: "Origen del color"
            ids: ["own"].concat(G.tokens).concat(field.allowEmpty ? ["none"] : [])
            labels: ["Independiente"].concat(G.tokens.map(t => "Vinculado: " + G.tokenNames[t])).concat(field.allowEmpty ? ["Sin color"] : [])
            current: field.value === "" ? "none" : field.linked ? field.value : "own"
            onChosen: v => field.picked(v === "own" ? field.shown : v === "none" ? "" : v)
        }
        StudioHint {
            visible: field.linked
            text: "Vinculado a la paleta del sistema: cambia si cambias el tema o los colores de la barra. Pasa a «Independiente» para fijarlo."
        }
        StudioColorEditor {
            Layout.fillWidth: true
            visible: field.value !== "" && !field.linked
            controller: field.controller
            showRgb: true
            contextKey: field.contextKey
            value: G.isHex(field.value) ? field.value : "#ffffff"
            onColorEdited: c => field.choose(c)
        }
        VisualizerSlider {
            Layout.fillWidth: true
            visible: field.showOpacity && field.value !== ""
            controller: field.controller
            explanation: ""
            label: "Opacidad"
            from: 0; to: 1; decimals: 2
            value: field.opacityValue
            onValueEdited: v => field.opacityPicked(v)
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 4
            StudioButton { text: "Copiar"; symbol: "copy"; kind: "ghost"; enabled: field.value !== ""; onClicked: Quickshell.clipboardText = field.linked ? field.value : field.shown }
            StudioButton {
                text: "Pegar"; kind: "ghost"
                onClicked: {
                    const t = String(Quickshell.clipboardText || "").trim()
                    const c = /^#?[0-9a-f]{6}$/i.test(t) ? (t[0] === "#" ? t : "#" + t).toLowerCase() : G.tokens.indexOf(t) >= 0 ? t : ""
                    if (c) field.choose(c)
                }
            }
            StudioButton {
                text: field.store.colorFavorites.indexOf(field.shown.toLowerCase()) >= 0 ? "★ Favorito" : "☆ Favorito"; kind: "ghost"
                enabled: field.value !== "" && !field.linked
                onClicked: field.store.toggleFavorite(field.shown)
            }
            Item { Layout.fillWidth: true }
        }
        component Swatches: ColumnLayout {
            id: sw
            property string title: ""
            property var list: []
            visible: list.length > 0
            spacing: 2
            Label { text: sw.title; color: field.ui.muted; font.pixelSize: 11 }
            Flow {
                Layout.fillWidth: true; spacing: 4
                Repeater {
                    model: sw.list
                    delegate: Rectangle {
                        required property string modelData
                        width: 20; height: 20; radius: 4; color: modelData
                        border.color: modelData === field.shown.toLowerCase() ? "white" : "#40ffffff"; border.width: modelData === field.shown.toLowerCase() ? 2 : 1
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: field.choose(parent.modelData) }
                    }
                }
            }
        }
        Swatches { title: "Paleta del tema (como color independiente)"; list: G.tokens.map(t => G.hex(t, field.colors).toLowerCase()) }
        Swatches { title: "Recientes"; list: field.store.colorRecents }
        Swatches { title: "Favoritos"; list: field.store.colorFavorites }
        Repeater {
            model: field.store.colorPalettes
            delegate: RowLayout {
                id: pal
                required property var modelData
                required property int index
                Layout.fillWidth: true
                Swatches { Layout.fillWidth: true; title: pal.modelData.name; list: pal.modelData.colors }
                StudioToolButton { text: "+"; Accessible.name: "Añadir el color actual a «" + pal.modelData.name + "»"; enabled: field.value !== "" && !field.linked
                    onClicked: field.store.editPalette(pal.index, pal.modelData.colors.concat([field.shown.toLowerCase()])) }
                StudioToolButton { text: "−"; Accessible.name: "Quitar el color actual de «" + pal.modelData.name + "»"
                    onClicked: field.store.editPalette(pal.index, pal.modelData.colors.filter(c => c !== field.shown.toLowerCase())) }
                StudioToolButton { text: "✕"; Accessible.name: "Eliminar la paleta «" + pal.modelData.name + "»"; onClicked: field.store.removePalette(pal.index) }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            StudioField { id: paletteName; Layout.fillWidth: true; placeholderText: "Nombre de una paleta nueva" }
            StudioButton { text: "Crear paleta"; symbol: "plus"; kind: "ghost"
                onClicked: { field.store.addPalette(paletteName.text, field.value !== "" && !field.linked ? [field.shown] : []); paletteName.text = "" } }
        }
    }
}
