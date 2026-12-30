pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import Quickshell.Io
import "StudioStyle.js" as S

// Rory Clock Studio › Perfiles: the existing clock profiles now store the whole
// design (elements, colours, animations). Import, export and wallpaper links.
ColumnLayout {
    id: panel
    required property ClockSettings settings
    required property var manager
    property var associations: null
    property var studio: null
    property string message: ""
    property bool failed: false
    readonly property var ui: S.of(palette)
    readonly property string wallpaper: associations ? String(associations.wallpaperSettings.activeWallpaper || "") : ""
    spacing: 10
    function path(url) { return decodeURIComponent(String(url).replace(/^file:\/\//, "")) }
    function report(text, error) { message = text; failed = !!error }

    FileView { id: file; blockLoading: true; printErrors: false; atomicWrites: true }
    FileDialog {
        id: exporter
        title: "Exportar perfil del reloj"
        fileMode: FileDialog.SaveFile
        defaultSuffix: "json"
        nameFilters: ["Perfil de Rory Clock Studio (*.json)"]
        onAccepted: {
            try { file.path = panel.path(selectedFile); file.setText(panel.manager.exportText(panel.manager.activeId)); panel.report("Perfil exportado.") }
            catch (e) { panel.report("No se pudo exportar: " + e.message, true) }
        }
    }
    FileDialog {
        id: importer
        title: "Importar perfil del reloj"
        nameFilters: ["Perfil de Rory Clock Studio (*.json)"]
        onAccepted: {
            try {
                file.path = panel.path(selectedFile)
                const id = panel.manager.importText(file.text())
                if (id) panel.report("Perfil importado como «" + panel.manager.profileName(id) + "». Ábrelo desde la barra de perfiles.")
                else panel.report(panel.manager.error || "No se pudo importar el perfil.", true)
            } catch (e) { panel.report("No se pudo importar: " + e.message, true) }
        }
    }

    Label { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: panel.ui.muted; font.pixelSize: 12
        text: "Los perfiles guardan el diseño completo: elementos, tipografías, colores, capas y animaciones. Usa la barra de perfiles (arriba, ⋯) para guardar, duplicar, renombrar o eliminar." }
    Flow {
        Layout.fillWidth: true; spacing: 6
        StudioButton { objectName: "studioExportProfile"; text: "Exportar perfil…"; symbol: "save"; onClicked: exporter.open() }
        StudioButton { objectName: "studioImportProfile"; text: "Importar perfil…"; symbol: "import"; onClicked: importer.open() }
    }
    StudioHint { text: "Las imágenes de un perfil se guardan como rutas: al importarlo en otro equipo, copia también esas imágenes." }

    StudioCaption { text: "Fondo de pantalla" }
    Label { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: panel.ui.label; font.pixelSize: 12
        text: panel.wallpaper ? "Fondo actual: " + decodeURIComponent(panel.wallpaper.split("/").pop()) : "No hay un fondo activo." }
    StudioButton {
        objectName: "studioAssociate"
        enabled: !!panel.associations && panel.wallpaper !== "" && panel.manager.activeId !== ""
        text: "Asociar este perfil al fondo actual"; symbol: "link"; kind: "primary"
        onClicked: {
            const rule = Object.assign(panel.associations.associationRule(panel.wallpaper), {clockProfile: panel.manager.activeId, clockVisible: true})
            if (rule.audioVisible === undefined) rule.audioVisible = !!rule.audioProfile
            if (panel.associations.saveAssociation(panel.wallpaper, rule)) panel.report("Al aplicar este fondo se cargará «" + panel.manager.profileName(panel.manager.activeId) + "».")
            else panel.report(panel.associations.error, true)
        }
    }
    StudioHint { visible: panel.manager.activeId === ""; text: "Guarda primero el diseño como perfil (⋯ → Guardar como nuevo)." }
    StudioButton { visible: panel.studio !== null; text: "Abrir asociaciones de perfiles"; onClicked: panel.studio.open("associations", null) }
    Label { Layout.fillWidth: true; visible: panel.message !== ""; text: panel.message; wrapMode: Text.WordWrap; color: panel.failed ? panel.ui.danger : panel.ui.label }

    StudioCaption { text: "Diseño" }
    StudioButton {
        objectName: "studioRestoreOriginal"
        enabled: panel.settings.studioData !== ""
        text: "Volver al reloj original"; symbol: "history"
        onClicked: {
            const s = panel.settings
            s.undoStack = s.undoStack.concat([s.studioData]); s.redoStack = []; s.lastMergeKey = ""
            s.selection = []
            s.studioData = ""
        }
    }
    StudioHint { text: "Quita el diseño de Rory Clock Studio de los ajustes actuales y vuelve a la disposición clásica. Se puede deshacer." }
}
