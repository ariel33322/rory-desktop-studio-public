pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import "StudioStyle.js" as S

// Rory Bar Studio · fase 6 · biblioteca de diseños preestablecidos (Barras › Perfiles).
// Buscar, filtrar, ver la miniatura REAL (captura de la composición implementada),
// previsualizar sus menús, instalar como copia independiente y gestionar las copias
// instaladas (editar, duplicar, exportar, eliminar). Nada se activa solo.
StudioSection {
    id: lib
    required property var ed
    readonly property var pm: ed.store.profileManager
    readonly property var ui: ed.ui
    property string search: ""
    property string tag: ""
    property string previewId: ""
    property string exportId: ""
    objectName: "barsDesignLibrary"
    title: "Diseños preestablecidos"
    summary: pm.designCatalog.length + " diseños completos"
    symbol: "star"
    readonly property var tags: { const out = []; for (const d of pm.designCatalog) for (const t of d.tags) if (out.indexOf(t) < 0) out.push(t); return out.sort() }
    readonly property var shown: pm.designCatalog.filter(d => (!tag || d.tags.indexOf(tag) >= 0)
        && (!search || (d.name + " " + d.description + " " + d.tags.join(" ") + " " + d.tools.join(" ")).toLowerCase().indexOf(search.toLowerCase()) >= 0))

    StudioHint { text: "Perfiles completos (barras, menús y comportamientos), editables por completo. «Instalar» añade una copia independiente al catálogo: no se activa, no cambia el fondo ni sus asociaciones, ni tus aplicaciones favoritas ni ningún servicio real; tus perfiles no se tocan. Para usarlo, elígelo en «Cambiar a…» o pulsa «Editar». Esta edición no incluye miniaturas: instala una copia y ábrela con «Editar» para verla." }
    RowLayout {
        Layout.fillWidth: true
        StudioField { objectName: "designSearch"; Layout.fillWidth: true; placeholderText: "Buscar por nombre, estilo o herramienta…"; text: lib.search; onTextEdited: lib.search = text }
        StudioCombo {
            objectName: "designTag"
            Layout.preferredWidth: 160
            model: ["Todos los estilos"].concat(lib.tags)
            onActivated: i => lib.tag = i === 0 ? "" : lib.tags[i - 1]
        }
    }
    Label { visible: lib.shown.length === 0; text: "Ningún diseño coincide con la búsqueda."; color: lib.ui.faint }
    Repeater {
        model: lib.visible ? lib.shown : []
        delegate: Rectangle {
            id: card
            required property var modelData
            readonly property var copies: lib.pm.designCopies(modelData.id)
            readonly property bool previewing: lib.previewId === modelData.id
            objectName: "design_" + modelData.id
            Layout.fillWidth: true
            implicitHeight: col.implicitHeight + 20
            radius: 10
            color: Qt.rgba(1, 1, 1, .03)
            border.width: 1; border.color: Qt.rgba(1, 1, 1, .08)
            ColumnLayout {
                id: col
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 }
                spacing: 6
                Image {
                    id: thumb
                    visible: status === Image.Ready
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.min(150, width * implicitHeight / Math.max(1, implicitWidth))
                    source: Qt.resolvedUrl("assets/bar-designs/" + card.modelData.id + ".png")
                    fillMode: Image.PreserveAspectFit
                    asynchronous: true; cache: true
                    sourceSize.width: 640
                }
                // Previsualizar: la miniatura de cada menú del diseño (también capturas reales).
                Flow {
                    Layout.fillWidth: true; spacing: 6
                    visible: card.previewing
                    Repeater {
                        model: card.previewing ? 3 : 0
                        delegate: Image {
                            required property int index
                            source: Qt.resolvedUrl("assets/bar-designs/" + card.modelData.id + "-menu" + (index + 1) + ".png")
                            visible: status === Image.Ready
                            width: Math.min(implicitWidth, 200); height: width * implicitHeight / Math.max(1, implicitWidth)
                            fillMode: Image.PreserveAspectFit; asynchronous: true
                        }
                    }
                }
                Label { text: card.modelData.name; color: lib.ui.text; font.bold: true; font.pixelSize: S.type.body + 1 }
                Label { Layout.fillWidth: true; text: card.modelData.description; color: lib.ui.muted; wrapMode: Text.WordWrap }
                Label { Layout.fillWidth: true; text: "Usa: " + card.modelData.tools.join(" · "); color: lib.ui.faint; wrapMode: Text.WordWrap; font.pixelSize: S.type.caption }
                Label { Layout.fillWidth: true; text: "Estilos: " + card.modelData.tags.join(", "); color: lib.ui.faint; font.pixelSize: S.type.caption }
                Flow {
                    Layout.fillWidth: true; spacing: 6
                    StudioButton { visible: thumb.status === Image.Ready; objectName: "designPreview_" + card.modelData.id; text: card.previewing ? "Ocultar menús" : "Ver sus menús"; symbol: "eye"; onClicked: lib.previewId = card.previewing ? "" : card.modelData.id }
                    StudioButton { objectName: "designInstall_" + card.modelData.id; text: card.copies.length ? "Instalar otra copia" : "Instalar"; symbol: "plus"; kind: "primary"; enabled: !lib.ed.store.library.busy; onClicked: lib.pm.installDesign(card.modelData.id) }
                }
                // Copias instaladas: cada una es un perfil normal e independiente.
                Repeater {
                    model: card.copies
                    delegate: RowLayout {
                        id: cp
                        required property var modelData
                        Layout.fillWidth: true; spacing: 4
                        Label { Layout.fillWidth: true; text: "Instalado: «" + cp.modelData.name + "»" + (lib.pm.activeId === cp.modelData.id ? " · en pantalla" : ""); color: lib.ui.text; elide: Text.ElideRight }
                        StudioToolButton { text: "✎"; Accessible.name: "Editar (lo muestra en pantalla; si hay cambios sin guardar, pregunta antes)"; ToolTip.visible: hovered; ToolTip.text: Accessible.name; enabled: lib.pm.activeId !== cp.modelData.id; onClicked: lib.pm.activateProfile(cp.modelData.id) }
                        StudioToolButton { text: "⧉"; Accessible.name: "Duplicar (copia independiente)"; ToolTip.visible: hovered; ToolTip.text: Accessible.name; onClicked: lib.pm.duplicateProfile(cp.modelData.id) }
                        StudioToolButton { text: "⇪"; Accessible.name: "Exportar (.rorybar con sus recursos)"; ToolTip.visible: hovered; ToolTip.text: Accessible.name; onClicked: { lib.exportId = cp.modelData.id; designExporter.open() } }
                        StudioToolButton { text: "🗑"; Accessible.name: "Eliminar esta copia (pide confirmación)"; ToolTip.visible: hovered; ToolTip.text: Accessible.name; enabled: lib.pm.canDeleteProfile(cp.modelData.id); onClicked: lib.pm.requestDelete(cp.modelData.id) }
                    }
                }
            }
        }
    }
    Label { Layout.fillWidth: true; visible: lib.pm.transferInfo !== ""; text: lib.pm.transferInfo; color: lib.ui.muted; wrapMode: Text.WordWrap }
    FileDialog {
        id: designExporter
        title: "Exportar diseño con sus recursos"
        fileMode: FileDialog.SaveFile
        defaultSuffix: "rorybar"
        nameFilters: ["Perfil portátil de Rory Bar Studio (*.rorybar)"]
        onAccepted: lib.pm.exportFile(lib.exportId, lib.ed.path(selectedFile))
    }
}
