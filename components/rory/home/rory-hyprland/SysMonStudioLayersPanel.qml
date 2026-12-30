pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "SysMonStudio.js" as M
import "StudioStyle.js" as S

// Rory System Monitor Studio › Capas: stacking order, locking, alignment,
// grid, guides and magnetic snapping.
ColumnLayout {
    id: panel
    required property var monitor
    readonly property var ui: S.of(palette)
    readonly property var doc: monitor.view
    readonly property var sel: monitor.selection
    spacing: 10
    function reorder(where) {
        const ids = sel
        monitor.editStudio(d => {
            const chosen = d.elements.filter(e => ids.indexOf(e.id) >= 0), rest = d.elements.filter(e => ids.indexOf(e.id) < 0)
            if (!chosen.length) return false
            if (where === "top") d.elements = rest.concat(chosen)
            else if (where === "bottom") d.elements = chosen.concat(rest)
            else {
                const list = d.elements.slice(), step = where === "up" ? 1 : -1
                const order = where === "up" ? list.map((e, i) => i).reverse() : list.map((e, i) => i)
                for (const i of order) {
                    const j = i + step
                    if (ids.indexOf(list[i].id) < 0 || j < 0 || j >= list.length || ids.indexOf(list[j].id) >= 0) continue
                    const t = list[i]; list[i] = list[j]; list[j] = t
                }
                d.elements = list
            }
        }, "")
    }
    // Visual box of an element in design coordinates (scale and rotation ignored for the anchor).
    function box(e) { return {x: e.x, y: e.y, w: e.width * e.scale, h: e.height * e.scale} }
    function align(mode) {
        const ids = sel
        monitor.editStudio(d => {
            const list = d.elements.filter(e => ids.indexOf(e.id) >= 0 && !e.locked)
            if (!list.length) return false
            const screen = monitor.editorScreen || {width: 1920, height: 1080}
            const boxes = list.map(box)
            const single = list.length === 1
            const L = single ? 0 : Math.min(...boxes.map(b => b.x)), T = single ? 0 : Math.min(...boxes.map(b => b.y))
            const R = single ? screen.width : Math.max(...boxes.map(b => b.x + b.w)), B = single ? screen.height : Math.max(...boxes.map(b => b.y + b.h))
            list.forEach((e, i) => {
                const b = boxes[i]
                if (mode === "left") e.x = L
                if (mode === "right") e.x = Math.round(R - b.w)
                if (mode === "hcenter") e.x = Math.round((L + R - b.w) / 2)
                if (mode === "top") e.y = T
                if (mode === "bottom") e.y = Math.round(B - b.h)
                if (mode === "vcenter") e.y = Math.round((T + B - b.h) / 2)
            })
        }, "")
    }

    StudioSection {
        objectName: "monitorOrder"
        title: "Orden de las capas"
        summary: "El último de la lista queda delante"
        symbol: "layers"
        Flow {
            Layout.fillWidth: true; spacing: 6
            StudioButton { objectName: "monitorToTop"; text: "Al frente"; enabled: panel.sel.length > 0; onClicked: panel.reorder("top") }
            StudioButton { objectName: "monitorUp"; text: "Subir"; enabled: panel.sel.length > 0; onClicked: panel.reorder("up") }
            StudioButton { objectName: "monitorDown"; text: "Bajar"; enabled: panel.sel.length > 0; onClicked: panel.reorder("down") }
            StudioButton { objectName: "monitorToBottom"; text: "Al fondo"; enabled: panel.sel.length > 0; onClicked: panel.reorder("bottom") }
            StudioButton { text: "Bloquear"; enabled: panel.sel.length > 0; onClicked: panel.monitor.setElements(panel.sel, "locked", true, "") }
            StudioButton { text: "Desbloquear"; enabled: panel.sel.length > 0; onClicked: panel.monitor.setElements(panel.sel, "locked", false, "") }
        }
        Repeater {
            model: panel.doc ? panel.doc.elements.length : 0
            delegate: Rectangle {
                id: row
                required property int index
                readonly property var item: panel.doc.elements[panel.doc.elements.length - 1 - index]
                readonly property bool chosen: !!item && panel.sel.indexOf(item.id) >= 0
                Layout.fillWidth: true; implicitHeight: 28; radius: 6
                color: chosen ? Qt.rgba(1, 0.31, 0.49, 0.18) : "transparent"
                MouseArea { anchors.fill: parent; onClicked: mouse => panel.monitor.select(row.item.id, (mouse.modifiers & Qt.ShiftModifier) !== 0) }
                Label { anchors.verticalCenter: parent.verticalCenter; x: 8; width: parent.width - 16; elide: Text.ElideRight; color: row.item && row.item.visible ? panel.ui.label : panel.ui.faint; font.pixelSize: 12
                    text: row.item ? (row.item.locked ? "🔒 " : "") + row.item.name + (row.item.group ? "  · grupo" : "") : "" }
            }
        }
    }

    StudioSection {
        objectName: "monitorAlign"
        title: "Alinear"
        summary: panel.sel.length > 1 ? "Entre los elementos seleccionados" : "Respecto a la pantalla"
        symbol: "pointer"
        Flow {
            Layout.fillWidth: true; spacing: 6
            Repeater {
                model: [["left", "Izquierda"], ["hcenter", "Centro horizontal"], ["right", "Derecha"], ["top", "Arriba"], ["vcenter", "Centro vertical"], ["bottom", "Abajo"]]
                delegate: StudioButton { required property var modelData; objectName: "monitorAlign_" + modelData[0]; text: modelData[1]; enabled: panel.sel.length > 0; onClicked: panel.align(modelData[0]) }
            }
        }
    }

    StudioSection {
        objectName: "monitorGrid"
        title: "Cuadrícula, guías y ajuste magnético"
        symbol: "grid"
        StudioHint { text: "Comunes a todos los editores de Studio (también en la barra de herramientas)." }
        StudioEditPrefsPanel { Layout.fillWidth: true }
        StudioHint { text: "Mantén Alt al arrastrar para mover sin ajuste. La cuadrícula y las guías solo se ven mientras editas." }
    }

    StudioSection {
        objectName: "monitorInteraction"
        title: "Interacción fuera del editor"
        symbol: "pointer"
        expanded: false
        StudioToggle { objectName: "monitorRightClick"; text: "Abrir este editor con clic derecho sobre un indicador"; checked: !!panel.doc && panel.doc.rightClick
            onToggled: panel.monitor.editStudio(d => { d.rightClick = checked }, "") }
        StudioHint { text: "Desactivado, todos los clics atraviesan el monitor hacia el escritorio. Activado, los indicadores reciben los clics (el izquierdo no hace nada). El acceso habitual sigue en Monitor del sistema › Ajustes." }
    }
}
