pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import "StudioStyle.js" as S
import "RoryTheme.js" as Theme
import "WallpaperIdentity.js" as Wallpaper
import "decor"
import "decor/DecorKit.js" as Kit

// Visual home of Super+P: what is active right now and one card per section.
ColumnLayout {
    id: home
    required property var studio
    property var associations: null
    property var taskbars: null
    property var targetScreen: null
    readonly property var ui: S.of(palette)
    spacing: 14

    readonly property string wallpaperUrl: studio.wallpaperSettings.activeWallpaper || ""
    readonly property string wallpaperName: wallpaperUrl ? (Wallpaper.label(wallpaperUrl).split("/").pop() || wallpaperUrl) : "Sin fondo elegido"
    readonly property string themeName: Theme.names[Theme.ids.indexOf(studio.roryBarTheme)] || studio.roryBarTheme
    readonly property var clockProfile: studio.clockManager ? studio.clockManager.activeProfile : null
    readonly property var audioProfile: studio.audioManager ? studio.audioManager.activeProfile : null
    readonly property bool clockVisible: associations ? associations.clockVisible : true
    readonly property bool audioVisible: associations ? associations.audioVisible : true
    readonly property int linkedWallpapers: associations && associations.ready && associations.document ? associations.allKeys().length : 0
    readonly property string phoneStatus: {
        const phone = studio.phone
        if (!phone) return ""
        const names = {crimson: "Crimson Original", sakura: "Sakura Pink"}
        return (names[phone.phoneTheme] || phone.phoneTheme) + " · Super abre el teléfono"
    }
    readonly property int visibleBars: taskbars && taskbars.bars ? taskbars.bars.filter(bar => bar.enabled).length : 0

    function open(id) { studio.open(id, targetScreen) }
    function profileText(profile, manager) {
        if (!profile) return manager && manager.dirty ? "Borrador sin guardar" : "Sin perfil"
        return profile.name + (manager && manager.dirty ? " · con cambios" : "")
    }
    function play() {
        for (const card of [wallpapersCard, clockCard, audioCard, associationsCard, taskbarCard, phoneCard, decorationsCard, performanceCard, aiCard, updatesCard, monitorCard, settingsCard]) card.play()
        if (ui.theme === "sakura" && (studio.sakuraDecoration?.animation ?? true)) petal.fall()
    }

    // Greeting.
    ColumnLayout {
        Layout.fillWidth: true
        spacing: 3
        Text {
            Layout.fillWidth: true
            text: "Personaliza tu escritorio"
            color: home.ui.strong
            font.pixelSize: 22
            font.weight: Font.DemiBold
            wrapMode: Text.WordWrap
        }
        Text {
            Layout.fillWidth: true
            text: "Elige qué quieres cambiar. Verás cada ajuste al momento sobre el escritorio."
            color: home.ui.muted
            font.pixelSize: S.type.body
            wrapMode: Text.WordWrap
        }
    }

    // What is active right now.
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: statusGrid.implicitHeight + 20
        radius: 14
        color: S.alpha(home.ui.surface, .8)
        border.color: home.ui.border
        GridLayout {
            id: statusGrid
            x: 10; y: 10
            width: parent.width - 20
            columns: width >= 640 ? 4 : 2
            columnSpacing: 8
            rowSpacing: 8
            StatusItem {
                objectName: "homeStatusWallpaper"
                caption: "Fondo activo"
                value: home.wallpaperName
                image: home.wallpaperUrl ? Wallpaper.normalize(home.wallpaperUrl, true) : ""
                symbol: "image"
                onClicked: home.open("wallpapers")
            }
            StatusItem {
                objectName: "homeStatusTheme"
                caption: "Tema"
                value: home.themeName
                symbol: home.ui.theme === "sakura" ? "petal" : "leaf"
                onClicked: { home.studio.barsTarget = "rory"; S.remember("bars.category", "general"); home.open("taskbars") }
            }
            StatusItem {
                objectName: "homeStatusClock"
                caption: "Perfil del reloj"
                value: home.profileText(home.clockProfile, home.studio.clockManager)
                symbol: "clock"
                onClicked: home.open("clock")
            }
            StatusItem {
                objectName: "homeStatusAudio"
                caption: "Perfil del visualizador"
                value: home.profileText(home.audioProfile, home.studio.audioManager)
                symbol: "wave"
                onClicked: home.open("audio")
            }
        }
    }

    StudioCaption { text: "Herramientas principales" }
    GridLayout {
        Layout.fillWidth: true
        columns: width >= 600 ? 3 : width >= 400 ? 2 : 1
        columnSpacing: 12
        rowSpacing: 12
        StudioCard {
            id: wallpapersCard
            objectName: "homeCard_wallpapers"
            Layout.fillWidth: true
            featured: true
            appearDelay: 0
            title: S.section("wallpapers").label
            description: S.section("wallpapers").description
            symbol: "image"
            status: home.wallpaperUrl ? home.wallpaperName : "Ningún fondo elegido"
            statusTone: home.wallpaperUrl ? "ok" : "off"
            onClicked: home.open("wallpapers")
        }
        StudioCard {
            id: clockCard
            objectName: "homeCard_clock"
            Layout.fillWidth: true
            featured: true
            appearDelay: 35
            title: S.section("clock").label
            description: S.section("clock").description
            symbol: "clock"
            status: home.clockVisible ? "Visible en este fondo" : "Oculto en este fondo"
            statusTone: home.clockVisible ? "ok" : "off"
            onClicked: home.open("clock")
        }
        StudioCard {
            id: audioCard
            objectName: "homeCard_audio"
            Layout.fillWidth: true
            featured: true
            appearDelay: 70
            title: S.section("audio").label
            description: S.section("audio").description
            symbol: "wave"
            status: home.audioVisible ? "Visible en este fondo" : "Oculto en este fondo"
            statusTone: home.audioVisible ? "ok" : "off"
            onClicked: home.open("audio")
        }
    }

    StudioCaption { text: "Más opciones" }
    GridLayout {
        Layout.fillWidth: true
        columns: width >= 600 ? 3 : width >= 400 ? 2 : 1
        columnSpacing: 12
        rowSpacing: 12
        StudioCard {
            id: associationsCard
            objectName: "homeCard_associations"
            Layout.fillWidth: true
            appearDelay: 105
            title: S.section("associations").label
            description: S.section("associations").description
            symbol: "link"
            status: home.linkedWallpapers === 1 ? "1 fondo vinculado" : home.linkedWallpapers + " fondos vinculados"
            onClicked: home.open("associations")
        }
        StudioCard {
            id: taskbarCard
            objectName: "homeCard_taskbars"
            Layout.fillWidth: true
            appearDelay: 140
            title: S.section("taskbars").label
            description: S.section("taskbars").description
            symbol: "topbar"
            status: !home.taskbars ? "RoryBar" : home.visibleBars === 0 ? "RoryBar · sin barra modular"
                : home.visibleBars === 1 ? "RoryBar y 1 barra modular" : "RoryBar y " + home.visibleBars + " barras modulares"
            statusTone: "ok"
            onClicked: home.open("taskbars")
        }
        StudioCard {
            id: phoneCard
            objectName: "homeCard_phone"
            Layout.fillWidth: true
            appearDelay: 158
            title: S.section("phone").label
            description: S.section("phone").description
            symbol: "phone"
            status: home.phoneStatus
            onClicked: home.open("phone")
        }
        StudioCard {
            id: decorationsCard
            objectName: "homeCard_decorations"
            Layout.fillWidth: true
            appearDelay: 166
            title: S.section("decorations").label
            description: S.section("decorations").description
            symbol: "flower"
            readonly property int layerCount: Object.values(DecorBus.document.components).reduce((n, c) => n + c.layers.length, 0)
            status: layerCount === 0 ? "Aspecto original" : layerCount === 1 ? "1 capa decorativa" : layerCount + " capas decorativas"
            statusTone: layerCount > 0 ? "ok" : "info"
            onClicked: home.open("decorations")
        }
        StudioCard {
            id: performanceCard
            objectName: "homeCard_performance"
            Layout.fillWidth: true
            appearDelay: 170
            title: S.section("performance").label
            description: S.section("performance").description
            symbol: "gauge"
            status: "Perfil " + Kit.profileLabels[Kit.profileIds.indexOf(DecorBus.perf.profile)] + (DecorBus.perf.reasons.length ? " · " + DecorBus.perf.reasons.join(", ") : "")
            onClicked: home.open("performance")
        }
        StudioCard {
            id: aiCard
            objectName: "homeCard_aiMonitor"
            Layout.fillWidth: true
            appearDelay: 168
            title: S.section("aiMonitor").label
            description: S.section("aiMonitor").description
            symbol: "sparkle"
            readonly property var svc: home.studio ? home.studio.aiMonitor : null
            status: svc ? svc.combined.label : "No disponible"
            statusTone: svc && svc.failure ? "warn" : "info"
            onClicked: home.open("aiMonitor")
        }
        StudioCard {
            id: updatesCard
            objectName: "homeCard_updates"
            Layout.fillWidth: true
            appearDelay: 171
            title: S.section("updates").label
            description: S.section("updates").description
            symbol: "download"
            readonly property var svc: home.studio ? home.studio.updates : null
            status: svc ? svc.statusLabel : "No disponible"
            statusTone: svc && (svc.status === "error") ? "warn" : "info"
            onClicked: home.open("updates")
        }
        StudioCard {
            id: monitorCard
            objectName: "homeCard_monitor"
            Layout.fillWidth: true
            appearDelay: 172
            title: S.section("monitor").label
            description: S.section("monitor").description
            symbol: "chart"
            status: home.studio.monitorOpen ? "Abierto" : "Procesador, GPU, memoria y Rory"
            onClicked: home.studio.openMonitor(home.targetScreen)
        }
        StudioCard {
            id: settingsCard
            objectName: "homeCard_settings"
            Layout.fillWidth: true
            appearDelay: 175
            title: S.section("settings").label
            description: S.section("settings").description
            symbol: "settings"
            status: home.studio.centralShortcut ? home.studio.shortcutLabel + " abre este menú" : home.studio.shortcutLabel + " abre el visualizador"
            onClicked: home.open("settings")
        }
    }

    // Short explanation for people new to Studio.
    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: 2
        spacing: 10
        StudioIcon { Layout.alignment: Qt.AlignTop; name: "info"; size: 16; color: home.ui.accent }
        Text {
            Layout.fillWidth: true
            text: "Un perfil es una configuración guardada del reloj o del visualizador. Puedes crear varios y elegir cuál aparece con cada fondo en «Fondos y perfiles»."
            color: home.ui.muted
            font.pixelSize: S.type.small
            wrapMode: Text.WordWrap
        }
    }

    // One petal crosses the header when the Sakura home opens. It is not a loop.
    Item {
        id: petal
        Layout.preferredHeight: 0
        Layout.fillWidth: true
        z: 5
        property real t: 1
        function fall() { t = 0; drift.restart() }
        NumberAnimation { id: drift; target: petal; property: "t"; from: 0; to: 1; duration: 1700; easing.type: Easing.InOutSine }
        Image {
            visible: petal.t < 1
            source: "assets/sakura-petal-fall.svg"
            width: 11; height: 16
            sourceSize: Qt.size(22, 32)
            x: home.width * (.62 + .3 * petal.t) + Math.sin(petal.t * 6.2) * 14
            y: -petal.y - 24 + petal.t * 140
            rotation: petal.t * 210 + Math.sin(petal.t * 9) * 18
            opacity: Math.min(1, petal.t * 8, (1 - petal.t) * 3) * .9
        }
    }

    component StatusItem: Rectangle {
        id: item
        property string caption: ""
        property string value: ""
        property string symbol: ""
        property string image: ""
        signal clicked()
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        implicitHeight: 54
        radius: 10
        color: itemMouse.containsMouse ? home.ui.hover : "transparent"
        border.color: itemMouse.containsMouse ? home.ui.borderStrong : "transparent"
        Accessible.role: Accessible.Button
        Accessible.name: caption + ": " + value
        Behavior on color { ColorAnimation { duration: S.fast } }
        RowLayout {
            anchors.fill: parent
            anchors.margins: 8
            spacing: 9
            Rectangle {
                implicitWidth: 38; implicitHeight: 38
                radius: 9
                color: home.ui.accentSoft
                border.color: S.alpha(home.ui.accent, .3)
                clip: true
                Image {
                    anchors.fill: parent
                    anchors.margins: 1
                    visible: item.image !== "" && status === Image.Ready
                    source: item.image
                    sourceSize: Qt.size(96, 96)
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                }
                StudioIcon {
                    anchors.centerIn: parent
                    visible: item.image === ""
                    name: item.symbol
                    size: 19
                    color: home.ui.accent
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                spacing: 1
                Text {
                    Layout.fillWidth: true
                    text: item.caption
                    color: home.ui.faint
                    font.pixelSize: 11
                    elide: Text.ElideRight
                }
                Text {
                    Layout.fillWidth: true
                    text: item.value
                    color: home.ui.strong
                    font.pixelSize: S.type.body
                    font.weight: Font.Medium
                    elide: Text.ElideMiddle
                }
            }
        }
        MouseArea {
            id: itemMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: item.clicked()
        }
    }
}
