pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "SysMonStudio.js" as M
import "StudioStyle.js" as S

// Rory System Monitor Studio › Indicadores: create, duplicate, delete, hide,
// group and distribute indicators and decorations freely on the desktop.
ColumnLayout {
    id: panel
    required property var monitor
    readonly property var ui: S.of(palette)
    readonly property var doc: monitor.view
    readonly property var e: monitor.primaryElement
    spacing: 10

    // New element near the centre of the screen (or next to the selection).
    function place(kind, view) {
        let made = ""
        const screen = monitor.editorScreen || {width: 1920, height: 1080}
        monitor.editStudio(d => {
            const n = M.elementDefaults(kind)
            n.id = M.newId(d, kind === "metric" ? "m" : "d")
            const ref = panel.e
            n.x = ref ? ref.x + 30 : Math.round(screen.width / 2 - 70)
            n.y = ref ? ref.y + 30 : Math.round(screen.height / 2 - 40)
            if (kind === "metric") panel.shape(n, view)
            made = n.id
            d.elements.push(n)
        }, "")
        if (made) monitor.select(made)
    }
    // Sensible geometry and texts for each representation.
    function shape(n, view) {
        M.applyView(n, view)
        n.name = (M.find(M.VIEWS, view) || {name: "Indicador"}).name.replace(/ \(.*\)/, "")
        n.labels.name.text = "CPU"
    }
    function duplicate(asView) {
        const ids = monitor.selection.slice()
        const made = []
        monitor.editStudio(d => {
            for (const id of ids) {
                const src = M.find(d.elements, id)
                if (!src) continue
                const n = M.copy(src)
                n.id = M.newId(d, src.kind === "metric" ? "m" : "d")
                n.name = src.name + (asView ? "" : " (copia)")
                n.x += asView ? 0 : 24; n.y += asView ? Math.round(src.height * src.scale) + 30 : 24
                n.locked = false
                if (asView && n.kind === "metric") { const keep = {metric: n.metric, arg: n.arg}; panel.shape(n, asView); n.metric = keep.metric; n.arg = keep.arg; n.labels.name.text = src.labels.name.text }
                d.elements.splice(d.elements.indexOf(src) + 1, 0, n)
                made.push(n.id)
            }
        }, "")
        if (made.length) monitor.selection = made
    }
    function remove() {
        const ids = monitor.selection
        monitor.editStudio(d => { d.elements = d.elements.filter(x => ids.indexOf(x.id) < 0); d.assignments.forEach(a => { a.targets = a.targets.filter(t => ids.indexOf(t) < 0) }) }, "")
        monitor.selection = []
    }
    function distribute(horizontal) {
        const ids = monitor.selection
        monitor.editStudio(d => {
            const list = d.elements.filter(x => ids.indexOf(x.id) >= 0).sort((a, b) => horizontal ? a.x - b.x : a.y - b.y)
            if (list.length < 3) return false
            const a = horizontal ? list[0].x : list[0].y, b = horizontal ? list[list.length - 1].x : list[list.length - 1].y
            list.forEach((x, i) => { const v = Math.round(a + (b - a) * i / (list.length - 1)); if (horizontal) x.x = v; else x.y = v })
        }, "")
    }

    StudioSection {
        objectName: "monitorElementList"
        title: "Elementos del monitor"
        summary: panel.doc ? panel.doc.elements.length + " elementos" : ""
        symbol: "list"
        StudioHint { text: "Haz clic para seleccionar (Mayús+clic añade a la selección). También puedes hacer clic en el propio indicador del escritorio." }
        Repeater {
            model: panel.doc ? panel.doc.elements.length : 0
            delegate: Rectangle {
                id: row
                required property int index
                readonly property var item: panel.doc.elements[index]
                readonly property bool chosen: !!item && panel.monitor.selection.indexOf(item.id) >= 0
                Layout.fillWidth: true
                implicitHeight: 34; radius: 8
                color: chosen ? Qt.rgba(1, 0.31, 0.49, 0.18) : Qt.rgba(1, 1, 1, 0.03)
                border.width: 1; border.color: chosen ? "#ff4f7d" : Qt.rgba(1, 1, 1, 0.06)
                visible: !!item
                MouseArea { anchors.fill: parent; onClicked: mouse => panel.monitor.select(row.item.id, (mouse.modifiers & Qt.ShiftModifier) !== 0) }
                RowLayout {
                    anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 6; spacing: 6
                    StudioToolButton { text: row.item && row.item.visible ? "◉" : "○"; Accessible.name: "Visible"
                        onClicked: panel.monitor.setElements([row.item.id], "visible", !row.item.visible, "") }
                    Label { Layout.fillWidth: true; elide: Text.ElideRight; color: panel.ui.label; text: row.item ? row.item.name : "" }
                    Label { color: panel.ui.faint; font.pixelSize: 11
                        text: row.item ? (row.item.kind === "metric" ? (M.find(M.VIEWS, row.item.view) || {name: ""}).name : M.NAMES[row.item.kind]) + (row.item.group ? " · grupo" : "") : "" }
                    StudioToolButton { text: row.item && row.item.locked ? "🔒" : "🔓"; Accessible.name: "Bloquear"
                        onClicked: panel.monitor.setElements([row.item.id], "locked", !row.item.locked, "") }
                }
            }
        }
    }

    StudioSection {
        objectName: "monitorSelected"
        visible: !!panel.e
        title: "Elemento seleccionado"
        summary: panel.e ? panel.e.name : ""
        symbol: "pointer"
        SysMonStudioKit.Words { monitor: panel.monitor; target: panel.e; path: "name"; label: "Nombre" }
        SysMonStudioKit.Words { visible: !!panel.e && panel.e.kind === "text"; monitor: panel.monitor; target: panel.e; path: "text"; label: "Texto"
            placeholder: "Admite valores: {cpu.total}, {mem.used}, {net.rx:wlp3s0}, {gpu.temp:card0|1}…" }
        StudioHint { visible: !!panel.e && panel.e.kind === "text"
            text: "Escribe {métrica} para mostrar valores (lista en Fuentes de datos). {métrica|1} fija los decimales; [ · {bat.power}] se oculta si el valor falta o es cero." }
        SysMonStudioKit.Words { visible: !!panel.e && panel.e.kind === "icon"; monitor: panel.monitor; target: panel.e; path: "glyph"; label: "Símbolo o emoji" }
        SysMonStudioKit.Words { visible: !!panel.e && panel.e.kind === "image"; monitor: panel.monitor; target: panel.e; path: "source"; label: "Imagen local"; placeholder: "file:///ruta/imagen.png" }
        Flow {
            Layout.fillWidth: true; spacing: 6
            StudioButton { objectName: "monitorDuplicate"; text: "Duplicar"; symbol: "copy"; onClicked: panel.duplicate("") }
            StudioButton { objectName: "monitorDelete"; text: "Eliminar"; symbol: "trash"; kind: "danger"; onClicked: panel.remove() }
            StudioButton { text: panel.e && panel.e.visible ? "Ocultar" : "Mostrar"; onClicked: panel.monitor.setElements(panel.monitor.selection, "visible", !panel.e.visible, "") }
        }
        StudioChoiceRow {
            visible: !!panel.e && panel.e.kind === "metric"
            objectName: "monitorDuplicateAs"
            title: "Añadir otra representación de esta métrica"
            ids: M.VIEWS.map(v => v.id); labels: M.VIEWS.map(v => v.name)
            current: ""
            onChosen: value => panel.duplicate(value)
        }
    }

    StudioSection {
        objectName: "monitorAdd"
        title: "Añadir"
        symbol: "plus"
        StudioCaption { text: "Indicadores" }
        Flow {
            Layout.fillWidth: true; spacing: 6
            Repeater {
                model: M.VIEWS
                delegate: StudioButton {
                    required property var modelData
                    objectName: "monitorAdd_" + modelData.id
                    text: modelData.name
                    onClicked: panel.place("metric", modelData.id)
                }
            }
        }
        StudioCaption { text: "Decoraciones" }
        Flow {
            Layout.fillWidth: true; spacing: 6
            Repeater {
                model: ["text", "icon", "image", "line", "rect", "ellipse", "panel"]
                delegate: StudioButton {
                    required property string modelData
                    objectName: "monitorAdd_" + modelData
                    text: M.NAMES[modelData]
                    onClicked: panel.place(modelData, "")
                }
            }
        }
        StudioHint { text: "Los fondos son opcionales: ningún indicador necesita un recuadro." }
    }

    StudioSection {
        objectName: "monitorGrouping"
        title: "Agrupar y distribuir"
        symbol: "layers"
        expanded: false
        Flow {
            Layout.fillWidth: true; spacing: 6
            StudioButton {
                objectName: "monitorGroup"; text: "Agrupar"; enabled: panel.monitor.selection.length > 1
                onClicked: { const ids = panel.monitor.selection; panel.monitor.editStudio(d => { const g = M.newId(d, "g"); d.elements.forEach(x => { if (ids.indexOf(x.id) >= 0) x.group = g }) }, "") }
            }
            StudioButton {
                objectName: "monitorUngroup"; text: "Desagrupar"; enabled: !!panel.e && panel.e.group !== ""
                onClicked: { const ids = panel.monitor.withGroups(panel.monitor.selection); panel.monitor.setElements(ids, "group", "", "") }
            }
            StudioButton { text: "Distribuir en horizontal"; enabled: panel.monitor.selection.length > 2; onClicked: panel.distribute(true) }
            StudioButton { text: "Distribuir en vertical"; enabled: panel.monitor.selection.length > 2; onClicked: panel.distribute(false) }
        }
        StudioHint { text: "Los elementos de un grupo se mueven juntos. Más alineaciones en Capas." }
    }
}
