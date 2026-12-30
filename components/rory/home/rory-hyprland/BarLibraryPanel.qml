pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs

// Rory Bar Studio · biblioteca local de recursos gráficos.
// Copias validadas por contenido (SHA-256): sin duplicados, independientes de
// dónde estaba el archivo original, que nunca se modifica ni se borra.
ColumnLayout {
    id: panel
    required property var ctx
    readonly property var lib: ctx.store.library
    property string filter: ""
    property string folder: "*"
    property bool unusedOnly: false
    property string chosen: ""
    property string confirmDelete: ""
    readonly property var uses: lib.usage()
    readonly property var item: chosen && lib.items[chosen] ? Object.assign({sha: chosen}, lib.items[chosen]) : null
    readonly property var shown: lib.list.filter(i => (filter === "" || (i.name + " " + i.folder).toLowerCase().indexOf(filter) >= 0)
        && (folder === "*" || i.folder === folder) && (!unusedOnly || !uses[i.sha]))
    Layout.fillWidth: true
    spacing: 10
    function kb(n) { return n > 1048576 ? (n / 1048576).toFixed(1) + " MiB" : Math.max(1, Math.round(n / 1024)) + " KiB" }

    StudioSection {
        objectName: "barsLibrary"
        title: "Biblioteca de recursos"
        summary: panel.lib.list.length + (panel.lib.list.length === 1 ? " recurso" : " recursos")
        symbol: "image"
        StudioHint { text: "PNG, JPG, SVG, WebP (fijo o animado) y GIF animado, con transparencia. APNG: solo se muestra su primer fotograma (Qt no lo anima en este sistema). Los SVG se limpian al importarlos: se quitan scripts, contenido incrustado y enlaces externos. Arrastra archivos desde Dolphin a este recuadro." }
        Rectangle {
            objectName: "barsLibraryDrop"
            Layout.fillWidth: true
            implicitHeight: 64
            radius: 8
            color: drop.containsDrag ? panel.ctx.ui.selected : "transparent"
            border.color: drop.containsDrag ? panel.ctx.ui.accent : panel.ctx.ui.border
            border.width: drop.containsDrag ? 2 : 1
            Label {
                anchors.centerIn: parent
                width: parent.width - 24
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                color: panel.ctx.ui.muted
                text: panel.lib.busy ? panel.lib.info : drop.containsDrag ? "Suelta para importar" : "Arrastra aquí imágenes desde Dolphin · o pulsa Importar"
            }
            DropArea {
                id: drop
                anchors.fill: parent
                keys: ["text/uri-list"]
                onDropped: d => { if (d.hasUrls) { panel.lib.importFiles(d.urls.map(u => u.toString())); d.acceptProposedAction() } }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            StudioButton { objectName: "barsLibraryImport"; text: "Importar…"; symbol: "import"; onClicked: dialog.open() }
            StudioField { Layout.fillWidth: true; placeholderText: "Buscar"; onTextChanged: panel.filter = text.toLowerCase() }
        }
        RowLayout {
            Layout.fillWidth: true
            StudioCombo {
                id: folderChoice
                Layout.fillWidth: true
                model: ["Todas las carpetas"].concat(panel.lib.folders).concat(["Sin carpeta"])
                onActivated: i => panel.folder = i === 0 ? "*" : i === count - 1 ? "" : panel.lib.folders[i - 1]
            }
            StudioToggle { text: "Solo sin usar"; checked: panel.unusedOnly; onToggled: panel.unusedOnly = checked }
        }
        Label { Layout.fillWidth: true; visible: panel.lib.error !== ""; text: panel.lib.error; color: panel.ctx.ui.danger; wrapMode: Text.WordWrap }
        Label { Layout.fillWidth: true; visible: panel.lib.info !== "" && !panel.lib.busy; text: panel.lib.info; color: panel.ctx.ui.muted; wrapMode: Text.WordWrap }
        GridLayout {
            Layout.fillWidth: true
            columns: 5; columnSpacing: 6; rowSpacing: 6
            Repeater {
                model: panel.shown
                delegate: Rectangle {
                    id: cell
                    required property var modelData
                    objectName: "barsLibraryItem"
                    Layout.fillWidth: true; implicitHeight: 76; radius: 8
                    color: panel.chosen === modelData.sha ? panel.ctx.ui.selected : "#18000000"
                    border.color: panel.chosen === modelData.sha ? panel.ctx.ui.accent : panel.ctx.ui.border
                    Image {
                        anchors.fill: parent; anchors.margins: 6; anchors.bottomMargin: 18
                        source: panel.lib.url(cell.modelData.sha); fillMode: Image.PreserveAspectFit
                        sourceSize.width: 128; sourceSize.height: 128; asynchronous: true
                    }
                    Label {
                        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 3
                        text: cell.modelData.name; elide: Text.ElideRight; horizontalAlignment: Text.AlignHCenter; font.pixelSize: 10
                        color: panel.uses[cell.modelData.sha] ? panel.ctx.ui.text : panel.ctx.ui.muted
                    }
                    Label { visible: cell.modelData.animated; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 3; text: "GIF"; font.pixelSize: 9; color: "white"; style: Text.Outline }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { panel.chosen = cell.modelData.sha; panel.confirmDelete = "" } }
                }
            }
        }
        Label { visible: panel.shown.length === 0; Layout.fillWidth: true; text: panel.lib.list.length ? "Ningún recurso coincide." : "Todavía no hay recursos."; color: panel.ctx.ui.muted }
    }
    StudioSection {
        objectName: "barsLibraryItem"
        visible: !!panel.item
        title: panel.item ? panel.item.name : ""
        summary: panel.item ? panel.item.width + " × " + panel.item.height + " · " + panel.item.kind.toUpperCase() + (panel.item.animated ? " animado (" + panel.item.frames + " fotogramas)" : "") + " · " + panel.kb(panel.item.size) : ""
        symbol: "image"
        StudioField {
            Layout.fillWidth: true; placeholderText: "Nombre"
            text: panel.item ? panel.item.name : ""
            onEditingFinished: if (panel.item && text !== panel.item.name) panel.lib.rename(panel.item.sha, text)
        }
        StudioField {
            Layout.fillWidth: true; placeholderText: "Carpeta (para organizar)"
            text: panel.item ? panel.item.folder : ""
            onEditingFinished: if (panel.item && text !== panel.item.folder) panel.lib.setFolder(panel.item.sha, text)
        }
        Label {
            Layout.fillWidth: true; wrapMode: Text.WordWrap; color: panel.ctx.ui.muted
            text: panel.item ? (panel.uses[panel.item.sha] ? "En uso en: " + panel.uses[panel.item.sha].join(", ") : "No se usa en ningún perfil.") : ""
        }
        Flow {
            Layout.fillWidth: true; spacing: 6
            StudioButton { text: "Añadir como capa"; symbol: "plus"; enabled: !!panel.ctx.bar && !panel.ctx.barLocked
                onClicked: { const it = panel.item; const id = panel.ctx.store.addLayer("image", {name: it.name, width: Math.min(160, it.width), height: Math.round(Math.min(160, it.width) * it.height / it.width)}); if (id) panel.ctx.store.setPath(id, "image.resource", it.sha, "") } }
            StudioButton { text: "Usar como fondo de la barra"; enabled: !!panel.ctx.bar && !panel.ctx.barLocked
                onClicked: { const b = panel.ctx.bar; panel.ctx.store.setPath(b.id, "appearance.fill.image", panel.item.sha, ""); panel.ctx.store.setPath(b.id, "appearance.fill.type", "image", "") } }
            StudioButton { text: "Eliminar de la biblioteca"; symbol: "trash"; kind: "danger"; onClicked: panel.confirmDelete = panel.item.sha }
        }
        StudioNotice {
            visible: !!panel.item && panel.confirmDelete === panel.item.sha
            symbol: "trash"
            title: "Eliminar recurso"
            text: (panel.item && panel.uses[panel.item.sha] ? "⚠ Este recurso está en uso (" + panel.uses[panel.item.sha].join(", ") + "): esos diseños lo mostrarán vacío. " : "")
                + "Se borra solo la copia de la biblioteca; el archivo original que importaste no se toca. Esto no se puede deshacer."
            StudioButton { text: "Eliminar"; kind: "danger"; onClicked: { panel.lib.remove(panel.confirmDelete); panel.confirmDelete = ""; panel.chosen = "" } }
            StudioButton { text: "Cancelar"; kind: "ghost"; onClicked: panel.confirmDelete = "" }
        }
    }
    FileDialog {
        id: dialog
        title: "Importar imágenes a la biblioteca"
        fileMode: FileDialog.OpenFiles
        nameFilters: ["Imágenes (*.png *.svg *.jpg *.jpeg *.webp *.gif *.apng)"]
        onAccepted: panel.lib.importFiles(Array.from(selectedFiles).map(u => u.toString()))
    }
}
