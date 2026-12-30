pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import "BarEngine.js" as E
import "BarGraphics.js" as G
import "BarData.js" as D
import "BarModules.js" as M
import "StudioStyle.js" as S

// Rory Bar Studio · fase 3 · biblioteca de módulos: catálogo por categorías,
// búsqueda, vista previa, añadir (o arrastrar a un contenedor de «Contenido»)
// y «Mis módulos» (plantillas propias: duplicar, renombrar, eliminar,
// importar y exportar con sus recursos). Los módulos incluidos están
// protegidos: se usan como punto de partida y nunca se modifican.
// Las vistas previas usan datos de ejemplo: no consultan nada del sistema.
ColumnLayout {
    id: lib
    required property var ed
    readonly property var store: ed.store
    readonly property var ui: ed.ui
    property string query: ""
    property string group: "all"
    property string renaming: ""
    property string confirmRemove: ""
    property string exportId: ""
    Layout.fillWidth: true
    spacing: 8
    readonly property var groups: [{id: "all", name: "Todos"}].concat(M.templateGroups, [{id: "mine", name: "Mis módulos (" + store.moduleTemplates.length + ")"}])
    readonly property var entries: {
        const q = query.trim().toLowerCase()
        const own = store.moduleTemplates.map(t => ({id: t.id, own: true, group: "mine", name: t.name, description: t.description || "Módulo propio", widget: t.widget}))
        const base = M.templates.map(t => ({id: t.id, own: false, group: t.group, name: t.name, description: t.description, widget: null}))
        return own.concat(base).filter(e => (group === "all" || e.group === group) && (!q || (e.name + " " + e.description).toLowerCase().indexOf(q) >= 0))
    }
    // Datos de ejemplo para las vistas previas (sin coste: no hay consumidores reales).
    readonly property var sampleData: D.sample()
    readonly property QtObject sampleHub: QtObject {
        readonly property var rory: null
        readonly property var spectrum: lib.sampleData.spectrum
        readonly property int historyRevision: 0
        function acquire() {}
        function release() {}
        function sourceData(name) { return lib.sampleData[name] ?? null }
        function series(key) { const out = []; for (let i = 0; i < 40; i++) out.push(30 + 20 * Math.sin(i / 3) + 10 * Math.cos(i * 1.3)); return out }
    }
    readonly property QtObject previewHost: QtObject {
        readonly property var store: lib.store
        readonly property var hub: lib.sampleHub
        readonly property var colors: lib.ed.colors
        readonly property bool visible: true
        readonly property var monitor: null
        readonly property string barId: ""
        readonly property var resolveSource: ref => lib.store.library ? lib.store.library.url(ref) : ""
        function runAction() {}
        function queueInput() {}
    }
    function preview(e) { try { return e.own ? e.widget : M.make(e.id) } catch (x) { return null } }

    FileDialog {
        id: importer
        title: "Importar un módulo de Rory Bar Studio"
        fileMode: FileDialog.OpenFile
        nameFilters: ["Módulo portátil de Rory Bar Studio (*.rorymodule)"]
        onAccepted: lib.store.importTemplate(lib.ed.path(selectedFile))
    }
    FileDialog {
        id: exporter
        title: "Exportar el módulo con sus recursos"
        fileMode: FileDialog.SaveFile
        defaultSuffix: "rorymodule"
        nameFilters: ["Módulo portátil de Rory Bar Studio (*.rorymodule)"]
        onAccepted: lib.store.exportTemplate(lib.exportId, lib.ed.path(selectedFile))
    }

    StudioField {
        objectName: "barModuleSearch"
        Layout.fillWidth: true
        placeholderText: "Buscar módulos (batería, Wi-Fi, dock, música…)"
        onTextChanged: lib.query = text
    }
    Flow {
        Layout.fillWidth: true
        spacing: 6
        Repeater {
            model: visible ? (lib.groups) : []   // fase 6: oculto = sin delegados
            delegate: StudioButton {
                required property var modelData
                text: modelData.name
                kind: lib.group === modelData.id ? "primary" : "ghost"
                onClicked: lib.group = modelData.id
            }
        }
    }
    StudioHint {
        text: !lib.store.bar ? (lib.store.target === "menus" ? "Crea o elige un menú (categoría Menús) para añadir módulos." : "Crea o elige una barra (categoría Barras) para añadir módulos.")
            : "«Añadir» lo pone en " + (lib.ed.node && (lib.ed.node.type === "container" || lib.ed.node.type === "group") ? "«" + lib.ed.node.name + "»" : "el contenedor elegido (o el primero)") + ". También puedes arrastrar una tarjeta sobre un contenedor de la categoría Contenido. Cada módulo añadido es una copia independiente: edítalo libremente."
    }
    GridLayout {
        Layout.fillWidth: true
        columns: 2
        columnSpacing: 8
        rowSpacing: 8
        Repeater {
            model: visible ? (lib.entries) : []   // fase 6: oculto = sin delegados
            delegate: Rectangle {
                id: card
                required property var modelData
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                implicitHeight: col.implicitHeight + 16
                radius: 10
                color: hov.hovered ? lib.ui.hover : lib.ui.field
                border.color: card.modelData.own ? S.alpha(lib.ui.accent, .6) : lib.ui.border
                objectName: "barModuleCard_" + card.modelData.id
                HoverHandler { id: hov }
                // Arrastrar la tarjeta a un contenedor (lista de arriba o categoría Contenido).
                Rectangle {
                    id: ghost
                    z: 10
                    width: 120; height: 28; radius: 8; color: S.alpha(lib.ui.accent, .85)
                    visible: dragArea.drag.active
                    Drag.active: dragArea.drag.active
                    Drag.keys: ["rory-bar-module"]
                    Drag.hotSpot.x: 12; Drag.hotSpot.y: 14
                    property string moduleId: card.modelData.id
                    Label { anchors.centerIn: parent; width: parent.width - 12; text: card.modelData.name; color: "#ffffff"; elide: Text.ElideRight; horizontalAlignment: Text.AlignHCenter }
                }
                ColumnLayout {
                    id: col
                    anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 8
                    spacing: 6
                    Rectangle {   // vista previa
                        Layout.fillWidth: true
                        implicitHeight: 56
                        radius: 8
                        color: G.rgba("@background", .9, lib.ed.colors)
                        border.color: lib.ui.border
                        clip: true
                        Item {
                            anchors.centerIn: parent
                            width: pv.item ? pv.item.width : 0; height: pv.item ? pv.item.height : 0
                            scale: pv.item ? Math.min(1, (parent.width - 12) / Math.max(1, pv.item.width), 48 / Math.max(1, pv.item.height)) : 1
                            Loader {
                                id: pv
                                readonly property var w: lib.preview(card.modelData)
                                active: !!w
                                sourceComponent: BarWidget { node: pv.w; host: lib.previewHost }
                            }
                        }
                        MouseArea {
                            id: dragArea
                            anchors.fill: parent
                            drag.target: ghost
                            drag.threshold: 6
                            cursorShape: drag.active ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                            onPressed: m => { const p = mapToItem(card, m.x, m.y); ghost.x = p.x - 12; ghost.y = p.y - 14 }
                            onReleased: { if (ghost.Drag.target) ghost.Drag.drop() }
                        }
                    }
                    Label {
                        Layout.fillWidth: true
                        visible: lib.renaming !== card.modelData.id
                        text: card.modelData.name + (card.modelData.own ? "" : "")
                        color: lib.ui.strong; font.weight: Font.DemiBold; elide: Text.ElideRight
                    }
                    StudioField {
                        Layout.fillWidth: true
                        visible: lib.renaming === card.modelData.id
                        text: card.modelData.name
                        onEditingFinished: { if (lib.renaming === card.modelData.id) { lib.store.renameTemplate(card.modelData.id, text); lib.renaming = "" } }
                    }
                    Label { Layout.fillWidth: true; text: card.modelData.description; color: lib.ui.muted; wrapMode: Text.WordWrap; font.pixelSize: S.type.caption; maximumLineCount: 3; elide: Text.ElideRight }
                    Flow {
                        Layout.fillWidth: true; spacing: 4
                        StudioButton { objectName: "barModuleAdd_" + card.modelData.id; text: "Añadir"; symbol: "plus"; enabled: !!lib.store.bar && !lib.ed.barLocked; onClicked: lib.store.addWidget(card.modelData.id) }
                        StudioButton { visible: card.modelData.own; text: "Renombrar"; kind: "ghost"; onClicked: lib.renaming = card.modelData.id }
                        StudioButton { visible: card.modelData.own; text: "Duplicar"; kind: "ghost"; onClicked: lib.store.duplicateTemplate(card.modelData.id) }
                        StudioButton { visible: card.modelData.own; text: "Exportar…"; kind: "ghost"; onClicked: { lib.exportId = card.modelData.id; exporter.open() } }
                        StudioButton { visible: card.modelData.own; text: lib.confirmRemove === card.modelData.id ? "Confirmar" : "Eliminar"; kind: "danger"
                            onClicked: { if (lib.confirmRemove === card.modelData.id) { lib.store.removeTemplate(card.modelData.id); lib.confirmRemove = "" } else lib.confirmRemove = card.modelData.id } }
                    }
                    Label {
                        Layout.fillWidth: true; visible: lib.confirmRemove === card.modelData.id; wrapMode: Text.WordWrap; color: lib.ui.muted; font.pixelSize: S.type.caption
                        text: "Se elimina solo la plantilla: los módulos que ya están en tus barras no cambian."
                    }
                }
            }
        }
    }
    Label { visible: lib.entries.length === 0; text: "Ningún módulo coincide con la búsqueda."; color: lib.ui.muted }
    RowLayout {
        Layout.fillWidth: true; spacing: 6
        StudioButton { text: "Importar módulo…"; symbol: "import"; onClicked: importer.open() }
        Label { Layout.fillWidth: true; text: lib.store.moduleInfo; color: lib.ui.muted; wrapMode: Text.WordWrap }
    }
}
