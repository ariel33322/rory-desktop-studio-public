pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import Quickshell.Io
import "StudioStyle.js" as S

// Rory System Monitor Studio › Perfiles: named profiles with the same profile
// bar as the clock and the visualizer, the link with the wallpaper on screen,
// import/export (validated data only) and the original monitor.
ColumnLayout {
    id: panel
    required property var monitor
    readonly property var ui: S.of(palette)
    readonly property var manager: monitor.profileManager
    readonly property string linked: { const l = monitor.links; return monitor.linkOf(monitor.currentKey) }
    property string fileError: ""
    property string fileInfo: ""
    spacing: 10
    function path(url) { return decodeURIComponent(String(url).replace(/^file:\/\//, "")) }

    FileView { id: file; blockLoading: true; printErrors: false; atomicWrites: true }
    FileDialog {
        id: exporter
        title: "Exportar perfil del monitor"
        fileMode: FileDialog.SaveFile
        defaultSuffix: "json"
        nameFilters: ["Perfil de Rory System Monitor Studio (*.json)"]
        onAccepted: {
            try { file.path = panel.path(selectedFile); file.setText(panel.manager.exportText(panel.manager.activeId)); panel.fileError = ""; panel.fileInfo = "Perfil exportado." }
            catch (err) { panel.fileError = "No se pudo exportar: " + err.message }
        }
    }
    FileDialog {
        id: importer
        title: "Importar perfil del monitor"
        nameFilters: ["Perfil de Rory System Monitor Studio (*.json)"]
        onAccepted: {
            try {
                file.path = panel.path(selectedFile)
                const id = panel.manager.importText(file.text())
                if (!id) throw new Error(panel.manager.error)
                panel.fileError = ""; panel.fileInfo = "Perfil «" + panel.manager.profileName(id) + "» importado y validado. Elígelo en la lista para cargarlo."
            }
            catch (err) { panel.fileError = "No se pudo importar: " + err.message; panel.fileInfo = "" }
        }
    }

    StudioSection {
        objectName: "monitorProfiles"
        title: "Importar y exportar"
        summary: panel.manager.activeProfile ? "Activo: " + panel.manager.activeProfile.name + (panel.manager.dirty ? " · modificado" : "") : panel.manager.count + " guardados"
        symbol: "save"
        StudioHint { text: "Guardar, cargar, renombrar, duplicar y eliminar perfiles: con la barra de perfiles de arriba (lista y botón ⋯), visible en todas las secciones." }
        Flow {
            Layout.fillWidth: true; spacing: 6
            StudioButton { objectName: "monitorImport"; text: "Importar…"; symbol: "import"; onClicked: importer.open() }
            StudioButton { objectName: "monitorExport"; text: panel.manager.activeProfile ? "Exportar el perfil…" : "Exportar el diseño actual…"; symbol: "save"; onClicked: exporter.open() }
        }
        StudioHint { text: "Los perfiles existen por sí mismos y se pueden usar en cualquier fondo desde Studio › Fondos y perfiles. Los importados se comprueban campo por campo: solo se aceptan datos del monitor (nunca código ni órdenes) y las imágenes deben ser archivos locales." }
        Label { Layout.fillWidth: true; visible: panel.fileError !== ""; text: panel.fileError; color: panel.ui.danger; wrapMode: Text.WordWrap }
        Label { Layout.fillWidth: true; visible: panel.fileInfo !== "" && panel.fileError === ""; text: panel.fileInfo; color: panel.ui.muted; wrapMode: Text.WordWrap }
    }

    StudioSection {
        objectName: "monitorWallpaperLink"
        title: "Este fondo de pantalla"
        summary: !panel.monitor.currentKey ? "Sin fondo detectado" : panel.linked ? "Usa «" + panel.monitor.profileName(panel.linked) + "»" : "Usa la composición predeterminada"
        symbol: "image"
        Label { objectName: "monitorWallpaperLabel"; Layout.fillWidth: true; wrapMode: Text.WordWrap; color: panel.ui.label; text: "Fondo actual: " + panel.monitor.wallpaperLabel(panel.monitor.currentKey) + (panel.monitor.shownHere ? "" : " · monitor oculto") }
        StudioHint { text: "Cargar un perfil lo usa en este fondo. Al cambiar de fondo, los cambios sin guardar se guardan en el perfil de este fondo; si el fondo usa la composición predeterminada, se guardan como un perfil nuevo vinculado a él." }
        Flow {
            Layout.fillWidth: true; spacing: 6
            StudioButton { objectName: "monitorLinkActive"; text: "Usar el perfil activo en este fondo"; symbol: "link"; enabled: !!panel.manager.activeProfile && panel.monitor.currentKey !== "" && panel.linked !== panel.manager.activeId; onClicked: panel.monitor.linkWallpaper(panel.monitor.currentKey, panel.manager.activeId) }
            StudioButton { objectName: "monitorUnlinkHere"; text: "Quitar vínculo"; symbol: "close"; enabled: panel.linked !== ""; onClicked: panel.monitor.unlinkWallpaper(panel.monitor.currentKey) }
        }
        StudioToggle {
            objectName: "monitorShownHere"
            text: "Mostrar el monitor en este fondo"
            checked: panel.monitor.shownHere
            enabled: panel.monitor.currentKey !== ""
            onToggled: panel.monitor.setShownHere(checked)
        }
    }

    StudioSection {
        objectName: "monitorWallpaperDefault"
        title: "Fondos sin perfil vinculado"
        summary: panel.monitor.defaultMode === "hidden" ? "Monitor oculto"
            : panel.monitor.defaultMode === "profile" && panel.monitor.profileName(panel.monitor.defaultProfile) ? "Perfil «" + panel.monitor.profileName(panel.monitor.defaultProfile) + "»" : "Monitor original"
        symbol: "link"
        StudioHint { text: "Lo que se muestra en los fondos sin perfil vinculado, igual que el perfil predeterminado del reloj y del visualizador. Si editas el monitor en uno de esos fondos, al cambiar de fondo los cambios se guardan como un perfil nuevo y el predeterminado no cambia." }
        StudioButton { objectName: "monitorDefaultOriginal"; Layout.fillWidth: true; alignLeft: true; text: "Monitor original"; kind: panel.monitor.defaultMode === "original" ? "primary" : "normal"; onClicked: panel.monitor.setDefault("original", "") }
        StudioButton { objectName: "monitorDefaultHidden"; Layout.fillWidth: true; alignLeft: true; text: "Ocultar el monitor"; kind: panel.monitor.defaultMode === "hidden" ? "primary" : "normal"; onClicked: panel.monitor.setDefault("hidden", "") }
        Repeater {
            model: panel.monitor.profiles
            delegate: StudioButton {
                required property var modelData
                Layout.fillWidth: true; alignLeft: true
                text: "Perfil «" + modelData.name + "»"
                kind: panel.monitor.defaultMode === "profile" && panel.monitor.defaultProfile === modelData.id ? "primary" : "normal"
                onClicked: panel.monitor.setDefault("profile", modelData.id)
            }
        }
    }

    StudioSection {
        objectName: "monitorRestore"
        title: "Restaurar el monitor original"
        summary: panel.monitor.active ? "Diseño propio activo" : "En uso"
        symbol: "refresh"
        StudioHint { text: "Vuelve a dibujar el monitor original en este fondo (quita su vínculo; los perfiles guardados se conservan). Se puede deshacer." }
        StudioButton { objectName: "monitorRestoreOriginal"; text: "Restaurar monitor original"; symbol: "refresh"; kind: "danger"; enabled: panel.monitor.active; onClicked: panel.monitor.restoreOriginal() }
    }
}
