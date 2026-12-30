pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "BarEngine.js" as E
import "BarGraphics.js" as G

// Rory Bar Studio · panel de capas. Arriba en la lista = delante en pantalla
// (el orden visual es el orden de las capas). Arrastra por ⠿ para reordenar;
// suéltala en el centro de un grupo para meterla dentro. Ctrl+clic: varias.
StudioSection {
    id: panel
    required property var ctx
    readonly property var bar: ctx.bar
    readonly property var store: ctx.store
    property string renaming: ""
    property string dragId: ""
    objectName: "barsLayersPanel"
    title: "Capas de «" + (bar ? bar.name : "") + "»"
    summary: rows.length + " capas"
    symbol: "layers"
    // Árbol aplanado (de delante hacia atrás) con los recortes de cada elemento.
    readonly property var rows: {
        const out = []
        if (!bar) return out
        const visit = (list, depth, group) => {
            for (let i = list.length - 1; i >= 0; --i) {
                const l = list[i]
                out.push({kind: "layer", item: l, depth: depth, group: group, index: i})
                if (l.kind === "group" && !l.collapsed) visit(l.children, depth + 1, l.id)
                const cuts = l.kind === "background" ? bar.appearance.cuts : l.appearance ? l.appearance.cuts : []
                for (const c of cuts) out.push({kind: "cut", item: c, depth: depth + 1, group: group, index: -1})
            }
        }
        visit(bar.layers, 0, "")
        return out
    }
    function icon(l) {
        if (l.type === "cut") return "✂"
        return ({background: "▭", content: "▦", shape: "◆", image: "🖼", text: "T", group: "▤"})[l.kind] || "•"
    }
    function kindName(l) {
        if (l.type === "cut") return "Recorte · " + G.opNames[l.op].split(" (")[0].toLowerCase()
        if (l.kind === "background") return "Fondo de la barra"
        if (l.kind === "content") return "Contenido: contenedores y módulos funcionales"
        if (l.kind === "image") { const i = store.library.infoOf(l.image.resource); return i && i.animated ? "Recurso animado" : "Imagen" + (l.interactive ? "" : " · decoración") }
        if (l.kind === "shape") return (G.shapeNames[l.appearance.shape.kind] || "Forma") + (l.appearance.stroke.enabled && l.appearance.fill.type === "none" ? " · contorno" : "")
        if (l.kind === "text") return "Texto"
        if (l.kind === "group") return "Grupo · " + l.children.length + " capas"
        return ""
    }
    function special(l) { return l.type === "layer" && (l.kind === "background" || l.kind === "content") }
    function click(id, mouse) {
        ctx.finish()
        if (mouse.modifiers & (Qt.ControlModifier | Qt.ShiftModifier)) store.toggleSelected(bar.id, id)
        else store.select(bar.id, [id])
    }

    StudioHint { text: "Arriba = delante. Arrastra por ⠿ para cambiar el orden o soltar dentro de un grupo. Ctrl+clic selecciona varias. «Recortar» encierra la capa en la silueta de la barra; sin marcar, puede sobresalir (stickers)." }
    Repeater {
        model: visible ? (panel.rows) : []   // fase 6: oculto = sin delegados
        delegate: Rectangle {
            id: row
            required property var modelData
            required property int index
            readonly property var it: modelData.item
            readonly property bool isCut: modelData.kind === "cut"
            readonly property bool chosen: panel.store.selection.indexOf(it.id) >= 0
            objectName: "barLayerRow_" + it.id
            Layout.fillWidth: true
            implicitHeight: 34
            radius: 6
            color: chosen ? panel.ctx.ui.selected : hover.containsMouse ? panel.ctx.ui.hover : "transparent"
            border.color: drop.containsDrag ? panel.ctx.ui.accent : "transparent"
            border.width: 2
            opacity: panel.dragId === it.id ? .4 : 1
            MouseArea { id: hover; anchors.fill: parent; hoverEnabled: true; onClicked: m => panel.click(row.it.id, m); onDoubleClicked: if (!panel.special(row.it)) panel.renaming = row.it.id }
            Rectangle { visible: drop.containsDrag && drop.zone === "above"; x: 0; y: 0; width: parent.width; height: 2; color: panel.ctx.ui.accent }
            Rectangle { visible: drop.containsDrag && drop.zone === "below"; x: 0; y: parent.height - 2; width: parent.width; height: 2; color: panel.ctx.ui.accent }
            DropArea {
                id: drop
                anchors.fill: parent
                enabled: !row.isCut
                property string zone: ""
                onPositionChanged: d => zone = row.it.kind === "group" && d.y > height * .3 && d.y < height * .7 ? "into" : d.y < height / 2 ? "above" : "below"
                onDropped: {
                    const id = panel.dragId
                    if (!id || id === row.it.id) return
                    if (zone === "into") panel.store.moveLayer(id, row.it.id, row.it.children.length)
                    else panel.store.moveLayer(id, row.modelData.group, row.modelData.index + (zone === "above" ? 1 : 0))
                }
            }
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 4 + row.modelData.depth * 16
                anchors.rightMargin: 4
                spacing: 4
                Label {
                    id: grip
                    text: "⠿"; color: panel.ctx.ui.muted
                    visible: !row.isCut && !panel.ctx.barLocked
                    Layout.preferredWidth: 14
                    MouseArea {
                        id: gripArea
                        anchors.fill: parent; anchors.margins: -4
                        cursorShape: Qt.SizeAllCursor
                        drag.target: ghost
                        onPressed: { const at = row.mapToItem(ghost.parent, 0, 0); ghost.x = at.x; ghost.y = at.y; ghost.text = row.it.name; panel.dragId = row.it.id }
                        onReleased: { ghost.Drag.drop(); panel.dragId = "" }
                    }
                }
                Label {
                    text: row.it.kind === "group" ? (row.it.collapsed ? "▸" : "▾") : ""
                    Layout.preferredWidth: 12; color: panel.ctx.ui.muted
                    MouseArea { anchors.fill: parent; enabled: row.it.kind === "group"; onClicked: panel.store.setPath(row.it.id, "collapsed", !row.it.collapsed, "") }
                }
                Label { text: panel.icon(row.it); Layout.preferredWidth: 18; horizontalAlignment: Text.AlignHCenter; color: row.isCut ? "#36d6ff" : panel.ctx.ui.text }
                ColumnLayout {
                    Layout.fillWidth: true; spacing: 0
                    Label {
                        Layout.fillWidth: true; visible: panel.renaming !== row.it.id; elide: Text.ElideRight
                        text: row.it.name; color: row.it.enabled ? panel.ctx.ui.text : panel.ctx.ui.muted; font.strikeout: !row.it.enabled
                    }
                    StudioField {
                        Layout.fillWidth: true; visible: panel.renaming === row.it.id; text: row.it.name
                        onVisibleChanged: if (visible) { forceActiveFocus(); selectAll() }
                        onEditingFinished: { if (panel.renaming === row.it.id && text.trim() !== "") panel.store.setPath(row.it.id, "name", text.trim().slice(0, 60), ""); panel.renaming = "" }
                    }
                    Label { Layout.fillWidth: true; text: panel.kindName(row.it); color: panel.ctx.ui.muted; font.pixelSize: 10; elide: Text.ElideRight }
                }
                StudioToolButton {
                    visible: row.it.type === "layer" && !panel.special(row.it)
                    text: row.it.clip ? "⬚" : "⇱"
                    Accessible.name: row.it.clip ? "Recortada por la barra (pulsa para dejarla sobresalir)" : "Sobresale de la barra (pulsa para recortarla)"
                    ToolTip.visible: hovered; ToolTip.text: Accessible.name
                    onClicked: panel.store.setPath(row.it.id, "clip", !row.it.clip, "")
                }
                StudioToolButton {
                    text: row.it.enabled ? "👁" : "◌"
                    Accessible.name: row.it.enabled ? "Ocultar" : "Mostrar"
                    ToolTip.visible: hovered; ToolTip.text: Accessible.name
                    onClicked: panel.store.setPath(row.it.id, "enabled", !row.it.enabled, "")
                }
                StudioToolButton {
                    text: row.it.locked ? "🔒" : "🔓"
                    Accessible.name: row.it.locked ? "Desbloquear" : "Bloquear"
                    ToolTip.visible: hovered; ToolTip.text: Accessible.name
                    onClicked: panel.store.setPath(row.it.id, "locked", !row.it.locked, "")
                }
            }
        }
    }
    Item {
        Layout.fillWidth: true
        implicitHeight: 0
        Label {
            id: ghost
            visible: panel.dragId !== ""
            z: 100
            color: panel.ctx.ui.text
            padding: 6
            background: Rectangle { color: panel.ctx.ui.raised; radius: 6; border.color: panel.ctx.ui.accent }
            Drag.active: panel.dragId !== ""
            Drag.hotSpot.x: 10; Drag.hotSpot.y: 10
        }
    }
    Flow {
        Layout.fillWidth: true; spacing: 6
        StudioButton { objectName: "barAddShapeLayer"; text: "Forma"; symbol: "plus"; enabled: !panel.ctx.barLocked; onClicked: panel.store.addShape("rect") }
        StudioButton { objectName: "barAddImageLayer"; text: "Imagen"; symbol: "plus"; enabled: !panel.ctx.barLocked; onClicked: panel.store.addLayer("image") }
        StudioButton { objectName: "barAddTextLayer"; text: "Texto"; symbol: "plus"; enabled: !panel.ctx.barLocked; onClicked: panel.store.addLayer("text") }
        StudioButton { text: "Grupo vacío"; symbol: "plus"; enabled: !panel.ctx.barLocked; onClicked: panel.store.addLayer("group", {width: 120, height: 40}) }
    }
    Flow {
        Layout.fillWidth: true; spacing: 6
        readonly property var layerIds: panel.store.selection.filter(id => { const t = panel.bar ? E.find(panel.bar, id) : null; return t && t.type === "layer" && !panel.special(t) })
        StudioButton { objectName: "barGroupLayers"; text: "Agrupar (" + parent.layerIds.length + ")"; symbol: "layers"; enabled: parent.layerIds.length > 0 && !panel.ctx.barLocked; onClicked: panel.store.groupLayers(parent.layerIds) }
        StudioButton { text: "Desagrupar"; enabled: !!panel.ctx.node && panel.ctx.node.kind === "group" && !panel.ctx.barLocked; onClicked: panel.store.ungroupLayer(panel.ctx.node.id) }
        StudioButton { text: "Delante"; symbol: "up"; enabled: !!panel.ctx.node && (panel.ctx.node.type === "layer" || panel.ctx.node.type === "cut") && !panel.ctx.barLocked; onClicked: panel.store.moveNode(panel.ctx.node.id, panel.ctx.node.type === "layer" ? 1 : -1) }
        StudioButton { text: "Detrás"; symbol: "down"; enabled: !!panel.ctx.node && (panel.ctx.node.type === "layer" || panel.ctx.node.type === "cut") && !panel.ctx.barLocked; onClicked: panel.store.moveNode(panel.ctx.node.id, panel.ctx.node.type === "layer" ? -1 : 1) }
        StudioButton { text: "Duplicar"; symbol: "copy"; enabled: !!panel.ctx.node && !panel.special(panel.ctx.node) && !panel.ctx.barLocked; onClicked: panel.store.duplicateNode(panel.ctx.node.id) }
        StudioButton { text: "Eliminar"; symbol: "trash"; kind: "danger"; enabled: panel.store.selection.length > 0 && !panel.ctx.barLocked; onClicked: panel.store.removeSelection() }
    }
}
