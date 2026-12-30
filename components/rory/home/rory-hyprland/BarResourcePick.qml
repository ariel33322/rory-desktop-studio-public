pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import "BarEngine.js" as E

// Elegir un recurso de la biblioteca local para una propiedad (o importar uno nuevo).
ColumnLayout {
    id: pick
    required property var ctx
    required property var target
    required property string path
    property string label: "Imagen"
    readonly property var lib: ctx.store.library
    readonly property string current: target ? String(E.getPath(target, path) ?? "") : ""
    property bool open: false
    property string filter: ""
    Layout.fillWidth: true
    spacing: 6
    visible: !!target
    enabled: !ctx.barLocked

    RowLayout {
        Layout.fillWidth: true
        spacing: 8
        Rectangle {
            implicitWidth: 44; implicitHeight: 44; radius: 6
            color: "#20000000"; border.color: pick.ctx.ui.border
            Image {
                anchors.fill: parent; anchors.margins: 3
                source: pick.lib.url(pick.current); fillMode: Image.PreserveAspectFit
                sourceSize.width: 88; sourceSize.height: 88; asynchronous: true
            }
        }
        ColumnLayout {
            Layout.fillWidth: true; spacing: 0
            Label { text: pick.label; color: pick.ctx.ui.label }
            Label {
                Layout.fillWidth: true; elide: Text.ElideMiddle; color: pick.ctx.ui.muted
                text: pick.current === "" ? "Ninguna" : pick.lib.name(pick.current) + (pick.lib.isRef(pick.current) ? "" : " · ruta externa (cópiala a la biblioteca)")
            }
        }
        StudioButton { text: pick.open ? "Cerrar" : "Elegir…"; symbol: "image"; onClicked: pick.open = !pick.open }
    }
    StudioButton {
        visible: pick.current.startsWith("/")
        text: "Copiar a la biblioteca"; kind: "ghost"; symbol: "import"
        onClicked: pick.lib.importFiles([pick.current], (ok, map) => { if (map[pick.current]) pick.ctx.set(pick.target, pick.path, map[pick.current], "") })
    }
    ColumnLayout {
        Layout.fillWidth: true
        visible: pick.open
        spacing: 6
        RowLayout {
            Layout.fillWidth: true
            StudioField { Layout.fillWidth: true; placeholderText: "Buscar en la biblioteca"; onTextChanged: pick.filter = text.toLowerCase() }
            StudioButton { text: "Importar…"; symbol: "import"; onClicked: dialog.open() }
            StudioButton { text: "Ninguna"; kind: "ghost"; onClicked: { pick.ctx.set(pick.target, pick.path, "", ""); pick.open = false } }
        }
        GridLayout {
            Layout.fillWidth: true
            columns: 6; columnSpacing: 4; rowSpacing: 4
            Repeater {
                model: pick.lib.list.filter(i => pick.filter === "" || (i.name + " " + i.folder).toLowerCase().indexOf(pick.filter) >= 0)
                delegate: Rectangle {
                    id: cell
                    required property var modelData
                    Layout.fillWidth: true; implicitHeight: 52; radius: 6
                    color: pick.current === modelData.sha ? pick.ctx.ui.selected : "#18000000"
                    border.color: pick.current === modelData.sha ? pick.ctx.ui.accent : pick.ctx.ui.border
                    Image {
                        anchors.fill: parent; anchors.margins: 4
                        source: pick.lib.url(cell.modelData.sha); fillMode: Image.PreserveAspectFit
                        sourceSize.width: 96; sourceSize.height: 96; asynchronous: true
                    }
                    Label { visible: cell.modelData.animated; anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 2; text: "▶"; font.pixelSize: 10; color: "white"; style: Text.Outline }
                    ToolTip.visible: hover.containsMouse; ToolTip.text: cell.modelData.name + " · " + cell.modelData.width + "×" + cell.modelData.height
                    MouseArea { id: hover; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: { pick.ctx.set(pick.target, pick.path, cell.modelData.sha, ""); pick.open = false } }
                }
            }
        }
        Label { visible: pick.lib.list.length === 0; text: "La biblioteca está vacía: importa una imagen o arrástrala desde Dolphin a Recursos gráficos."; color: pick.ctx.ui.muted; wrapMode: Text.WordWrap; Layout.fillWidth: true }
    }
    FileDialog {
        id: dialog
        title: "Importar imagen a la biblioteca"
        nameFilters: ["Imágenes (*.png *.svg *.jpg *.jpeg *.webp *.gif *.apng)"]
        onAccepted: pick.lib.importFiles([selectedFile], ok => { if (ok.length) { pick.ctx.set(pick.target, pick.path, ok[0], ""); pick.open = false } })
    }
}
