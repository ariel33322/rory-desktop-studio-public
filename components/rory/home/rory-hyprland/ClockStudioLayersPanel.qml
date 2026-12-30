pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "ClockStudio.js" as Studio
import "StudioStyle.js" as S

// Rory Clock Studio › Capas: stacking order, groups, locks, duplication,
// alignment, grid, guides, magnetic snapping and the clock background.
ColumnLayout {
    id: panel
    required property ClockSettings settings
    required property var manager
    readonly property var ui: S.of(palette)
    readonly property var doc: settings.studioView
    readonly property var ids: settings.selection
    readonly property var controller: manager.controller
    readonly property var blank: Object.assign(Studio.elementDefaults("text"), {id: "", visible: false})
    spacing: 10

    function reorder(mode) {
        const chosen = ids
        settings.editStudio(d => {
            const picked = d.elements.filter(e => chosen.indexOf(e.id) >= 0)
            if (!picked.length) return false
            if (mode === "front" || mode === "back") {
                const rest = d.elements.filter(e => chosen.indexOf(e.id) < 0)
                d.elements = mode === "front" ? rest.concat(picked) : picked.concat(rest)
                return
            }
            const list = d.elements.slice(), step = mode === "up" ? 1 : -1
            const order = mode === "up" ? list.map((e, i) => i).reverse() : list.map((e, i) => i)
            for (const i of order) {
                if (chosen.indexOf(list[i].id) < 0) continue
                const j = i + step
                if (j < 0 || j >= list.length || chosen.indexOf(list[j].id) >= 0) continue
                const t = list[i]; list[i] = list[j]; list[j] = t
            }
            d.elements = list
        }, "")
    }
    function group() {
        const chosen = ids
        settings.editStudio(d => { const g = Studio.newId(d, "g"); for (const e of d.elements) if (chosen.indexOf(e.id) >= 0) e.group = g }, "")
    }
    function ungroup() {
        const chosen = ids
        settings.editStudio(d => {
            const groups = d.elements.filter(e => chosen.indexOf(e.id) >= 0 && e.group).map(e => e.group)
            if (!groups.length) return false
            for (const e of d.elements) if (groups.indexOf(e.group) >= 0) e.group = ""
        }, "")
    }
    function duplicate() {
        const chosen = ids, made = []
        settings.editStudio(d => {
            const copies = []
            for (const e of d.elements) if (chosen.indexOf(e.id) >= 0) {
                const c = Studio.copy(e); c.id = Studio.newId(d, "e"); c.name = e.name + " (copia)"; c.x += 12; c.y += 12; c.locked = false; c.follows = ""
                copies.push(c); made.push(c.id)
            }
            if (!copies.length) return false
            d.elements = d.elements.concat(copies)
        }, "")
        if (made.length) settings.selection = made
    }
    function remove() {
        const chosen = ids
        settings.editStudio(d => Studio.removeElements(d, chosen), "")
        settings.selection = []
    }
    // Aligns the selection to its own bounds (2+ elements) or to the clock frame.
    function align(mode) {
        const boxes = settings.studioBoxes, chosen = ids.filter(id => boxes[id])
        if (!chosen.length) return
        let x0 = 0, y0 = 0, x1 = settings.widgetWidth, y1 = settings.widgetHeight
        if (chosen.length > 1) {
            x0 = Math.min(...chosen.map(id => boxes[id].x)); y0 = Math.min(...chosen.map(id => boxes[id].y))
            x1 = Math.max(...chosen.map(id => boxes[id].x + boxes[id].w)); y1 = Math.max(...chosen.map(id => boxes[id].y + boxes[id].h))
        }
        settings.editStudio(d => {
            for (const e of d.elements) {
                const b = boxes[e.id]
                if (chosen.indexOf(e.id) < 0 || e.locked) continue
                const f = e.align === 1 ? 0.5 : e.align === 2 ? 1 : 0
                if (mode === "left") e.x = x0 + b.w * f
                else if (mode === "hcenter") e.x = (x0 + x1) / 2 - b.w / 2 + b.w * f
                else if (mode === "right") e.x = x1 - b.w + b.w * f
                else if (mode === "top") e.y = y0
                else if (mode === "vcenter") e.y = (y0 + y1) / 2 - b.h / 2
                else if (mode === "bottom") e.y = y1 - b.h
                e.x = Math.round(e.x); e.y = Math.round(e.y)
            }
        }, "")
    }

    StudioCaption { text: "Capas (arriba, las que se dibujan delante)" }
    Repeater {
        model: panel.doc ? panel.doc.elements.length : 0
        delegate: Rectangle {
            id: row
            required property int index
            readonly property var item: panel.doc && index < panel.doc.elements.length ? panel.doc.elements[panel.doc.elements.length - 1 - index] : panel.blank
            readonly property bool chosen: panel.settings.selection.indexOf(item.id) >= 0
            Layout.fillWidth: true
            implicitHeight: 30; radius: 6
            color: chosen ? Qt.rgba(1, 0.31, 0.49, 0.18) : "transparent"
            objectName: "studioLayerRow_" + item.id
            MouseArea {
                anchors.fill: parent
                onClicked: mouse => {
                    const id = row.item.id, s = panel.settings
                    if (mouse.modifiers & Qt.ShiftModifier) s.selection = s.selection.indexOf(id) >= 0 ? s.selection.filter(x => x !== id) : s.selection.concat([id])
                    else s.selection = [id]
                }
            }
            RowLayout {
                anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 6; spacing: 6
                Label { Layout.fillWidth: true; elide: Text.ElideRight; color: row.item.visible ? panel.ui.label : panel.ui.faint
                    text: row.item.name + (row.item.group ? "  ⧉ " + row.item.group : "") }
                Label { text: (row.item.locked ? "🔒 " : "") + (row.item.visible ? "" : "oculto"); color: panel.ui.faint; font.pixelSize: 11 }
            }
        }
    }
    Label { Layout.fillWidth: true; color: panel.ui.muted; font.pixelSize: 12; wrapMode: Text.WordWrap
        text: panel.ids.length ? panel.ids.length + " seleccionado(s). Mayús + clic añade a la selección." : "Selecciona una o varias capas (Mayús + clic)." }
    Flow {
        Layout.fillWidth: true; spacing: 6
        enabled: panel.ids.length > 0
        StudioButton { objectName: "studioLayerUp"; text: "Subir"; symbol: "up"; onClicked: panel.reorder("up") }
        StudioButton { objectName: "studioLayerDown"; text: "Bajar"; symbol: "down"; onClicked: panel.reorder("down") }
        StudioButton { text: "Al frente"; onClicked: panel.reorder("front") }
        StudioButton { text: "Al fondo"; onClicked: panel.reorder("back") }
        StudioButton { objectName: "studioGroup"; text: "Agrupar"; enabled: panel.ids.length > 1; onClicked: panel.group() }
        StudioButton { objectName: "studioUngroup"; text: "Desagrupar"; onClicked: panel.ungroup() }
        StudioButton { objectName: "studioLock"; text: "Bloquear / desbloquear"; onClicked: { const first = Studio.find(panel.doc.elements, panel.ids[0]); panel.settings.setElements(panel.ids, "locked", !(first && first.locked)) } }
        StudioButton { objectName: "studioDuplicate"; text: "Duplicar"; symbol: "copy"; onClicked: panel.duplicate() }
        StudioButton { objectName: "studioDelete"; text: "Eliminar"; symbol: "trash"; kind: "danger"; onClicked: panel.remove() }
    }

    StudioSection {
        objectName: "studioAlignTools"
        title: "Alinear"
        summary: panel.ids.length > 1 ? "Entre los elementos seleccionados" : "Respecto al marco del reloj"
        symbol: "grid"
        Flow {
            Layout.fillWidth: true; spacing: 6
            enabled: panel.ids.length > 0
            StudioButton { objectName: "studioAlignLeft"; text: "Izquierda"; onClicked: panel.align("left") }
            StudioButton { objectName: "studioAlignHCenter"; text: "Centro horizontal"; onClicked: panel.align("hcenter") }
            StudioButton { text: "Derecha"; onClicked: panel.align("right") }
            StudioButton { text: "Arriba"; onClicked: panel.align("top") }
            StudioButton { text: "Centro vertical"; onClicked: panel.align("vcenter") }
            StudioButton { text: "Abajo"; onClicked: panel.align("bottom") }
        }
    }
    StudioSection {
        objectName: "studioGridTools"
        title: "Cuadrícula, guías y ajuste magnético"
        summary: "Comunes a todos los editores de Studio"
        symbol: "grid"
        StudioHint { text: "La cuadrícula, las guías y el ajuste magnético son los mismos en el reloj, el visualizador, el monitor, las barras y los menús (también en la barra de herramientas)." }
        StudioEditPrefsPanel { Layout.fillWidth: true }
    }
    StudioSection {
        objectName: "studioBackground"
        title: "Fondo del reloj"
        summary: panel.settings.backgroundEnabled ? "Activado" : "Desactivado"
        symbol: "image"
        expanded: false
        Label { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: panel.ui.muted; font.pixelSize: 12; text: "Un fondo propio detrás del reloj: un color sólido o una imagen." }
        ClockBackgroundPanel { Layout.fillWidth: true; settings: panel.settings; manager: panel.manager }
    }
}
