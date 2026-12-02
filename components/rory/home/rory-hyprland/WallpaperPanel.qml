pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Dialogs
import Quickshell
import Quickshell.Io
import "WallpaperIdentity.js" as WallpaperIdentity
import "StudioStyle.js" as S

Item {
    id: panel
    required property WallpaperSettings settings
    property bool selectionOnly:false
    property bool showStudioActions:true
    property bool showConfiguration:false
    // Studio presentation: larger gallery and themed controls. RoryBar keeps the original look.
    property bool studioLayout:false
    readonly property var ui:S.of(palette)
    function isActive(path) { return !!settings.activeWallpaper && localUrl(settings.activeWallpaper) === localUrl(path) }
    signal imageSelected(string url)
    implicitWidth: 302
    implicitHeight: content.implicitHeight
    readonly property string defaultFolder: Quickshell.env("HOME") + "/Imágenes/Wallpaper"
    readonly property string folderUrl: settings.galleryFolder || localUrl(defaultFolder)
    readonly property string wallpaperFolder: localPath(folderUrl)
    property string folderAtOpen: ""
    property string folderMessage: ""
    readonly property var supportedExtensions: [
        "3fr", "apng", "arw", "avif", "bmp", "cr2", "cr3", "dcr", "dds", "dib", "dng", "erf", "exr", "fff", "gif", "hdr", "heic", "heif", "icns", "ico", "iff", "iiq", "j2c", "j2k", "jfif", "jng", "jp2", "jpe", "jpeg", "jpf", "jpg", "jpm", "jpx", "jxl", "k25", "kdc", "kra", "lbm", "mef", "mng", "mos", "mrw", "nef", "nrw", "orf", "pbm", "pcx", "pef", "pfm", "pgm", "pic", "png", "ppm", "psd", "pxr", "qoi", "raf", "ras", "raw", "rgb", "rgba", "rw2", "rwl", "sct", "sr2", "srf", "srw", "svg", "svgz", "tga", "tif", "tiff", "tim", "wbmp", "webp", "xbm", "xcf", "xpm", "x3f"
    ]
    property string selectionMessage: ""
    property var gallery: []
    readonly property var visualizerColors: [
        { name: "Carmesí", value: "#e73858" },
        { name: "Rosa pálido", value: "#ff9eb2" },
        { name: "Blanco lunar", value: "#fff4f6" },
        { name: "Violeta", value: "#bb78ff" },
        { name: "Azul hielo", value: "#73dfff" }
    ]
    function localUrl(path) { return WallpaperIdentity.normalize(path,true) }
    function localPath(url) {
        const value = url.toString()
        return value.startsWith("file://") ? decodeURIComponent(value.replace(/^file:\/\//, "")) : value
    }
    function sameFolder(first, second) {
        const firstPath = localPath(first).replace(/\/+$/, "") || "/"
        const secondPath = localPath(second).replace(/\/+$/, "") || "/"
        return firstPath === secondPath
    }
    function refreshGallery() {
        gallery = []
        if (galleryScanner.running) galleryScanner.running = false
        Qt.callLater(() => galleryScanner.running = true)
    }
    function openFolderPicker() {
        folderAtOpen = folderUrl
        folderMessage = ""
        folderPicker.currentFolder = folderAtOpen
        folderPicker.selectedFolder = folderAtOpen
        folderPicker.open()
    }
    function choose(url) {
        if (settings.externalWallpaper && !selectionOnly) return false
        const suffix = url.toString().split("/").pop().split(".").pop().split(/[?#]/)[0].toLowerCase()
        if (!supportedExtensions.includes(suffix)) {
            selectionMessage = "Ese archivo no tiene un formato de imagen compatible."
            return false
        }
        selectionMessage = ""
        try {
            const normalized=WallpaperIdentity.normalize(url)
            if(selectionOnly){imageSelected(normalized);return true}
            if(settings.profileManager) {
                const applied=settings.profileManager.requestWallpaper(normalized)
                if(!applied) {
                    const associations=settings.profileManager.associationManager
                    selectionMessage=associations && associations.pending ? "" : associations ? associations.error : settings.profileManager.error
                }
                return applied
            }
            settings.imageUrl=normalized
            return true
        }catch(e){selectionMessage=String(e.message || e);return false}
    }
    function currentName() {
        const path = WallpaperIdentity.label(settings.activeWallpaper).split("/").pop() || ""
        return path || "Ningún fondo seleccionado"
    }

    FileDialog {
        id: picker
        title: "Elige un fondo de pantalla"
        currentFolder: panel.localUrl(panel.wallpaperFolder)
        nameFilters: ["Imágenes compatibles (*.png *.apng *.jpg *.jpeg *.jpe *.jfif *.bmp *.dib *.gif *.webp *.tif *.tiff *.svg *.svgz *.ico *.icns *.avif *.heic *.heif *.jxl *.jp2 *.j2k *.j2c *.jpf *.jpx *.jpm *.jng *.mng *.dds *.exr *.hdr *.iff *.lbm *.pcx *.pfm *.pic *.pxr *.ras *.rgb *.rgba *.sct *.tga *.tim *.qoi *.psd *.kra *.xcf *.wbmp *.pbm *.pgm *.ppm *.xbm *.xpm *.3fr *.arw *.cr2 *.cr3 *.dcr *.dng *.erf *.fff *.iiq *.k25 *.kdc *.mef *.mos *.mrw *.nef *.nrw *.orf *.pef *.raf *.raw *.rw2 *.rwl *.sr2 *.srf *.srw *.x3f)", "Todos los archivos (*)"]
        onAccepted: panel.choose(selectedFile.toString())
    }

    FolderDialog {
        id: folderPicker
        title: "Elige la carpeta de fondos"
        onAccepted: {
            const selected = selectedFolder.toString()
            const current = currentFolder.toString()
            const chosen = selected && !panel.sameFolder(selected, panel.folderAtOpen) ? selected
                : current && !panel.sameFolder(current, panel.folderAtOpen) ? current
                : selected || current
            if (!chosen) {
                panel.folderMessage = "No se recibió una carpeta del selector. Inténtalo otra vez."
                return
            }
            panel.settings.galleryFolder = chosen
            panel.refreshGallery()
        }
    }

    Process {
        id: galleryScanner
        command: ["python3", Quickshell.shellPath("scripts/wallpaper-gallery.py"), panel.wallpaperFolder]
        stdout: StdioCollector {
            id: galleryOutput
            onStreamFinished: {
                try { panel.gallery = JSON.parse(text) }
                catch (error) { console.warn("No se pudo leer la galería de fondos:", error) }
            }
        }
        Component.onCompleted: panel.refreshGallery()
    }

    Column {
        id: content
        width: parent.width
        spacing: 10
        Text {visible:!panel.studioLayout || panel.selectionOnly;width:parent.width;wrapMode:Text.WordWrap; text: panel.selectionOnly ? "VINCULAR FONDO · NO CAMBIA EL ESCRITORIO" : "JARDÍN CARMESÍ"; color: "#ed9baa"; font.pixelSize: 11; font.letterSpacing: 2.2; font.weight: Font.DemiBold }
        Rectangle {
            width: parent.width; height: panel.studioLayout ? Math.round(width * 9 / 16) : 150; radius: panel.studioLayout ? 12 : 8
            color: panel.studioLayout ? panel.ui.field : "#1d1318"; border.color: panel.studioLayout ? panel.ui.borderStrong : "#743044"; clip: true
            Image {
                anchors.fill: parent; source: panel.settings.activeWallpaper ? panel.localUrl(panel.settings.activeWallpaper) : ""
                fillMode: panel.settings.fitMode === "fit" ? Image.PreserveAspectFit
                    : panel.settings.fitMode === "center" ? Image.Pad : Image.PreserveAspectCrop
                horizontalAlignment: Image.AlignHCenter; verticalAlignment: Image.AlignVCenter
                asynchronous: true; cache: false
            }
            Rectangle { anchors.fill: parent; color: "black"; opacity: panel.settings.dim }
            Image {
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: 7
                width: 32
                height: 32
                visible: !panel.studioLayout
                source: "assets/panel-rose.svg"
                opacity: 0.82
            }
            Rectangle {
                visible: panel.studioLayout
                anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                height: 44
                gradient: Gradient {
                    GradientStop { position: 0; color: "transparent" }
                    GradientStop { position: 1; color: "#cc000000" }
                }
            }
            Rectangle {
                visible: panel.studioLayout
                x: 10; y: 10
                implicitWidth: activeTag.implicitWidth + 18; implicitHeight: 22; radius: 11
                color: S.alpha(panel.ui.bg, .82); border.color: S.alpha(panel.ui.accent, .6)
                Text { id: activeTag; anchors.centerIn: parent; text: "Fondo activo"; color: panel.ui.strong; font.pixelSize: 11 }
            }
            Text {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: 8
                text: panel.currentName(); color: "white"; font.pixelSize: panel.studioLayout ? 13 : 11; font.weight: panel.studioLayout ? Font.Medium : Font.Normal; elide: Text.ElideMiddle
            }
        }
        StudioButton { width: parent.width; objectName:"chooseWallpaperFile"; visible: panel.studioLayout && !panel.selectionOnly && !panel.settings.externalWallpaper; text: "Elegir otra imagen del equipo…"; symbol: "folder"; onClicked: picker.open() }
        Text { visible: panel.studioLayout && panel.settings.externalWallpaper && !panel.selectionOnly; width: parent.width; wrapMode: Text.WordWrap; color: panel.ui.muted; font.pixelSize: 12; text: "Otro programa gestiona el fondo de pantalla; aquí se muestra el fondo detectado." }
        RoryButton { width: parent.width; objectName:"chooseAndApplyWallpaper"; visible: (panel.selectionOnly || !panel.settings.externalWallpaper) && (!panel.studioLayout || panel.selectionOnly);text: panel.selectionOnly ? "Elegir imagen para vincular" : "Seleccionar y aplicar wallpaper"; hint: "Abrir selector de archivos"; onClicked: picker.open() }
        Text { visible: !!panel.selectionMessage; width: parent.width; text: panel.selectionMessage; color: "#ff9aab"; font.pixelSize: 11; wrapMode: Text.WordWrap }
        RowLayout {
            width: parent.width
            visible: !panel.studioLayout
            Text { Layout.fillWidth: true; text: "Carpeta de fondos"; color: "#eadde1"; font.pixelSize: 14; font.family: "Liberation Serif"; elide: Text.ElideMiddle }
            RoryButton { text: "Elegir"; hint: "Seleccionar carpeta de fondos"; onClicked: panel.openFolderPicker() }
            RoryButton { text: "↻"; hint: "Volver a explorar esta carpeta"; onClicked: panel.refreshGallery() }
        }
        Text {
            visible: !!panel.folderMessage
            width: parent.width
            text: panel.folderMessage
            color: "#ff9aab"
            font.pixelSize: 11
            wrapMode: Text.WordWrap
        }
        Text {
            width: parent.width
            visible: !panel.studioLayout
            text: panel.wallpaperFolder
            color: "#9e8791"
            font.pixelSize: 10
            elide: Text.ElideMiddle
        }
        RowLayout {
            width: parent.width
            visible: panel.studioLayout && !panel.selectionOnly
            spacing: 8
            StudioIcon { name: "image"; size: 16; color: panel.ui.accent }
            Text { Layout.fillWidth: true; text: "Tu galería"; color: panel.ui.strong; font.pixelSize: 14; font.weight: Font.DemiBold }
            Text { text: panel.gallery.length === 1 ? "1 imagen" : panel.gallery.length + " imágenes"; color: panel.ui.faint; font.pixelSize: 11 }
        }
        GridLayout {
            width: parent.width; columns: panel.studioLayout ? (width >= 520 ? 3 : 2) : 3
            rowSpacing: panel.studioLayout ? 10 : 7; columnSpacing: panel.studioLayout ? 10 : 7
            Repeater {
                model: panel.gallery
                delegate: Item {
                    id: wallpaperThumb
                    required property string modelData
                    readonly property string imagePath: modelData
                    readonly property bool active: panel.isActive(imagePath)
                    Layout.fillWidth: true; Layout.preferredHeight: panel.studioLayout ? Math.round(width * 9 / 16) : 61
                    Rectangle {
                        anchors.fill: parent; radius: panel.studioLayout ? 10 : 6; color: panel.studioLayout ? panel.ui.field : "#21151b"
                        border.width: wallpaperThumb.active ? 2 : 1
                        border.color: panel.studioLayout ? (wallpaperThumb.active ? panel.ui.accent : thumbMouse.containsMouse ? panel.ui.borderStrong : panel.ui.border)
                            : wallpaperThumb.active ? "#f05b78" : "#693044"
                        clip: true
                        Behavior on border.color { enabled: panel.studioLayout; ColorAnimation { duration: S.fast } }
                        Image {
                            anchors.fill: parent; anchors.margins: 2
                            source: panel.localUrl(wallpaperThumb.imagePath); fillMode: Image.PreserveAspectCrop
                            sourceSize.width: panel.studioLayout ? 360 : 0
                            asynchronous: true; cache: true
                            scale: panel.studioLayout && thumbMouse.containsMouse ? 1.05 : 1
                            Behavior on scale { enabled: panel.studioLayout; NumberAnimation { duration: S.normal; easing.type: Easing.OutCubic } }
                        }
                        Rectangle {
                            visible: panel.studioLayout && wallpaperThumb.active
                            anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 6
                            width: 22; height: 22; radius: 11
                            color: panel.ui.accent; border.color: panel.ui.bg
                            StudioIcon { anchors.centerIn: parent; name: "check"; size: 14; weight: 2.2; color: panel.ui.onAccent }
                        }
                        MouseArea {
                            id: thumbMouse
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            hoverEnabled: panel.studioLayout
                            enabled: panel.selectionOnly || !panel.settings.externalWallpaper
                            objectName:"applyWallpaperThumbnail";onClicked: panel.choose(panel.localUrl(wallpaperThumb.imagePath))
                        }
                    }
                }
            }
        }
        Text {
            visible: panel.gallery.length === 0
            width: parent.width
            text: "No hay imágenes compatibles directamente en esta carpeta."
            color: panel.studioLayout ? panel.ui.muted : "#b99da8"
            font.pixelSize: 11
            wrapMode: Text.WordWrap
        }
        StudioSection {
            objectName: "wallpaperFolderSection"
            visible: panel.studioLayout && !panel.selectionOnly
            width: parent.width
            title: "Carpeta de imágenes"
            summary: panel.wallpaperFolder
            symbol: "folder"
            advanced: true
            expanded: false
            Text { Layout.fillWidth: true; text: panel.wallpaperFolder; color: panel.ui.text; font.pixelSize: 12; wrapMode: Text.WrapAnywhere }
            Flow {
                Layout.fillWidth: true; spacing: 6
                StudioButton { text: "Elegir carpeta…"; symbol: "folder"; onClicked: panel.openFolderPicker() }
                StudioButton { text: "Volver a explorar"; symbol: "refresh"; onClicked: panel.refreshGallery() }
            }
        }
        Column {width:parent.width;spacing:10;visible:!panel.selectionOnly
        StudioButton {objectName:"configureWallpaper";visible:panel.showStudioActions;width:parent.width;text:"Configurar wallpaper";onClicked:panel.showConfiguration=!panel.showConfiguration}
        Loader {width:parent.width;active:panel.showConfiguration;visible:active;sourceComponent:WallpaperConfigurationPanel {settings:panel.settings}}
        StudioButton {objectName:"linkWallpaperProfiles";width:parent.width;visible:panel.showStudioActions && panel.settings.studioController!==null;text:"Vincular perfiles al wallpaper";onClicked:panel.settings.studioController.open("associations",null)}
        PanelRule {visible:panel.showStudioActions}
        Text {visible:panel.showStudioActions; text: "Composición del escritorio"; color: "#eddae4"; font.pixelSize:16 }
        Text {visible:panel.showStudioActions;width:parent.width;wrapMode:Text.WordWrap;color:"#b99da8";font.pixelSize:11;text:panel.settings.visualizerStatus || "El visualizador funciona con cualquier fondo. Color, estilos y efectos se ajustan por capa en el editor."}
        Text {
            width: parent.width
            text: "El fondo se aplica al elegirlo y se conserva al reiniciar Rory."
            color: "#9e8791"; font.pixelSize: 10; wrapMode: Text.WordWrap
        }
        }
    }
}
