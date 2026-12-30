pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Networking
import "RoryTheme.js" as Theme
import "RoryBarStyle.js" as Style

// Integración de RoryBar en Rory Bar Studio · una parte nativa de la barra
// principal (módulo «rory» del motor modular). Dibuja exactamente lo que dibuja
// RoryBar.qml (RoryButton, SakuraIcon, RoryAssistantBarIcon, ornamento floral) con
// sus mismos colores y medidas (ajustes del diseño original) y usa los mismos
// servicios compartidos: SystemState, notificaciones, enlace de Rory, centro de
// control carmesí y paneles ControlCard (a través de BarMenuHost). No crea procesos
// propios: sirve igual dentro de la barra principal o de cualquier barra modular.
Item {
    id: rp
    required property string part
    required property var host                    // BarSurface
    readonly property var studio: host.studio ?? null
    readonly property var baseStyle: studio && studio.roryBarStyle ? studio.roryBarStyle : Style.defaults()
    // Escala (Studio › Barras › Dock): todas las medidas de la parte crecen o encogen juntas.
    readonly property real k: Style.scaleOf(baseStyle)
    readonly property var style: Style.scaled(baseStyle, k)
    readonly property string theme: studio && studio.roryBarTheme === "sakura" ? "sakura" : "crimson"
    readonly property var customColors: style.colors?.[theme] ?? ({})
    function paint(key, original, pink) { return customColors[key] || Theme.tone(theme, original, pink) }
    function tone(original, pink) { return Theme.tone(theme, original, pink) }
    readonly property var services: host.services ?? null
    readonly property var notificationOptions: studio ? studio.notificationOptions : null
    readonly property var notificationSource: host.store ? host.store.notifications : null
    readonly property real outputWidth: host.output ? host.output.width : 1920
    readonly property bool narrow: outputWidth < 850
    readonly property var monitor: host.monitor ?? null
    readonly property bool crimsonOnOutput: !!host.crimson && !!host.crimson.visible && host.crimson.output === host.output
    readonly property bool quietUi: !!host.editing || !!host.picking
    // Qué página de panel abre (los indicadores con panel propio).
    readonly property string page: ({network: "network", bluetooth: "bluetooth", audio: "audio", battery: "battery",
        notifications: "notifications", assistant: "rory", clock: "clock", power: "power", updates: "updates", aiMonitor: "aiMonitor"})[part] ?? ""
    readonly property bool panelOpen: page !== "" && !!host.menuHost && host.menuHost.page === page && host.menuHost.anchorItem === loader.item
    // Una parte sin nada que mostrar no ocupa sitio (como en RoryBar).
    readonly property bool available: part === "notifications" ? !!notificationOptions && notificationOptions.showIcon
        : part === "assistant" ? !!notificationSource && !!notificationSource.rory && (notificationSource.roryOptions?.show ?? true)
        : part === "separator" ? workspaces.length > 0 && outputWidth >= 560
        : part === "windowIcon" ? !!activeWindow && outputWidth >= 560
        : part === "ornament" ? ornamentWidth >= 54
        : part === "updates" ? !!services && !!services.updates
        : part === "aiMonitor" ? !!services && !!services.aiMonitor && services.aiMonitor.active && !!services.aiMonitor.config.show
        : true
    implicitWidth: loader.item ? loader.item.implicitWidth : 0
    implicitHeight: loader.item ? loader.item.implicitHeight : 0

    // ------------------------------------------------------------ datos (como RoryBar)
    readonly property var workspaces: Hyprland.workspaces.values
        .filter(w => w.id > 0 && monitor && w.monitor?.id === monitor.id).sort((a, b) => a.id - b.id)
    readonly property var activeWindow: monitor && monitor === Hyprland.focusedMonitor ? Hyprland.activeToplevel : null
    readonly property bool networkConnected: !!services && services.interfaces.some(d => d.connected)
    readonly property bool wiredConnection: !!services && services.interfaces.some(d => d.connected && d.type === DeviceType.Wired)
    readonly property string windowIcon: {
        const info = activeWindow?.lastIpcObject
        const appId = activeWindow?.wayland?.appId || info?.class || info?.initialClass
        const icon = appId ? DesktopEntries.heuristicLookup(appId)?.icon || appId : ""
        if (icon.startsWith("/")) return "file://" + icon.split("/").map(encodeURIComponent).join("/")
        return Quickshell.iconPath(icon, true) || Quickshell.iconPath("application-x-executable", true)
    }
    readonly property var locale: Qt.locale("es_MX")
    // Ornamento central: el ancho de RoryBar (hasta 600 px, 40 % del contenido y sin pisar los indicadores).
    property real statusWidth: 0
    function measureStatus() {
        if (part !== "ornament") return
        const it = host.nodeItems ? host.nodeItems["rorybar-end"] : null
        statusWidth = it && it.visible ? it.width : 0
    }
    Connections { target: rp.part === "ornament" ? rp.host : null; ignoreUnknownSignals: true; function onInputRectsChanged() { rp.measureStatus() } }
    Component.onCompleted: measureStatus()
    readonly property real contentWidth: Math.max(0, (host.barW ?? 0) - 2 * style.padding)
    readonly property real ornamentWidth: Math.max(0, Math.min(600, contentWidth * .40, contentWidth - 2 * (statusWidth + 12)))

    // ------------------------------------------------------------ acciones (las de RoryBar)
    function activate(item) {
        if (quietUi) return
        if (part === "assistant") { host.openMenu("rory", item); return }
        if (part === "updates") { host.openMenu("updates", item); return }
        if (part === "aiMonitor") { host.openMenu("aiMonitor", item); return }
        const action = style.actions[page] ?? "auto"
        const centerReady = !!host.crimsonConfig && !!host.crimsonConfig.enabled && !!host.crimson
        if (action === "none") return
        if (action === "monitor") { if (studio && studio.toggleMonitor) studio.toggleMonitor(host.output); return }
        if (action === "mute") { if (services && services.audio) services.audio.muted = !services.audio.muted; return }
        if (action === "center" || (action === "auto" && centerReady)) {
            if (centerReady) { if (crimsonOnOutput) host.crimson.close(); else host.toggleCenter(true) }
            else if (page !== "clock") host.openMenu(page, item)
            return
        }
        if (page !== "clock") host.openMenu(page, item)
    }

    Loader {
        id: loader
        anchors.centerIn: parent
        sourceComponent: ({workspaces: workspacesView, separator: separatorView, windowIcon: iconView, title: titleView, ornament: ornamentView,
            network: statusView, bluetooth: statusView, audio: statusView, battery: statusView, power: statusView,
            notifications: notificationsView, assistant: assistantView, updates: updatesView, aiMonitor: aiView, statusSeparator: statusSeparatorView, clock: clockView})[rp.part] ?? null
    }

    component StatusButton: RoryButton {
        theme: rp.theme
        flat: true
        implicitWidth: rp.style.buttonSize
        implicitHeight: Math.max(Math.round(32 * rp.k), rp.style.iconSize + 11)
        glyphSize: rp.style.iconSize
        glyphInk: glyphOff ? rp.tone("#88606b", "#97637F") : rp.paint("icon", "#ff6676", "#FF9DC3")
        hoverFill: rp.paint("hover", "#34212a", "#422238")
        selectedFill: rp.paint("selected", "#421725", "#5A2142")
        accentBorder: rp.paint("selectedBorder", "#ba4255", "#FF5B9A")
        colorMs: rp.style.hoverAnimation ? rp.style.hoverMs : 0
        hoverScale: rp.style.hoverScale
        selected: rp.panelOpen
        onClicked: rp.activate(loader.item)
    }
    Component {
        id: statusView
        StatusButton {
            id: status
            readonly property bool system: ["network", "bluetooth", "audio"].indexOf(rp.part) >= 0
            opacity: system && rp.crimsonOnOutput ? 0 : 1
            enabled: !(system && rp.crimsonOnOutput)
            objectName: "roryPart-" + rp.part
            glyph: rp.part === "network" ? (rp.wiredConnection ? "ethernet" : "network") : rp.part
            glyphLevel: rp.part === "audio" ? (rp.services?.audio?.volume ?? 0) : rp.part === "battery" ? (rp.services ? rp.services.charge / 100 : 0) : 1
            glyphOff: rp.part === "network" ? !rp.networkConnected : rp.part === "bluetooth" ? !rp.services?.adapter?.enabled
                : rp.part === "audio" ? (!rp.services?.audio || rp.services.audio.muted) : rp.part === "battery" ? (!rp.services || rp.services.charge < 0) : false
            glyphCharging: rp.part === "battery" && rp.services?.batteryState === "Cargando"
            glyphInk: rp.part === "bluetooth" ? (glyphOff ? rp.tone("#88606b", "#97637F") : rp.customColors.icon ? rp.customColors.icon
                    : (rp.services?.bluetoothConnections.length ?? 0) ? rp.tone("#f0788b", "#FF5B9A") : rp.tone("#e44e62", "#F02F7E"))
                : rp.part === "battery" ? (glyphOff ? rp.tone("#88606b", "#97637F") : (rp.services?.charge ?? 100) <= 20 ? rp.tone("#f68e9e", "#FFC3DD") : rp.paint("icon", "#ff6676", "#FF9DC3"))
                : rp.part === "power" ? (rp.customColors.icon || rp.tone("#ff566b", "#FF5B9A"))
                : glyphOff ? rp.tone("#88606b", "#97637F") : rp.paint("icon", "#ff6676", "#FF9DC3")
            readonly property bool centerHint: system && !!rp.host.crimsonConfig?.enabled
            hint: rp.part === "network" ? "Red: " + (rp.services?.networkLabel ?? "") + (centerHint ? " · Clic: Centro de control" : "")
                : rp.part === "bluetooth" ? (rp.services?.bluetoothLabel ?? "Bluetooth") + (centerHint ? " · Clic: Centro de control" : "")
                : rp.part === "audio" ? (!rp.services?.audio ? "Audio no disponible" : rp.services.audio.muted ? "Volumen silenciado" : "Volumen " + Math.round(glyphLevel * 100) + " %") + (centerHint ? " · Clic: Centro de control" : "")
                : rp.part === "battery" ? (rp.services ? rp.services.batteryState + (rp.services.charge >= 0 ? ", " + rp.services.charge + " %" : "") : "Batería")
                : "Menú de energía"
            WheelHandler {
                enabled: rp.part === "audio" && rp.style.audioWheel && !!rp.services?.audio && !rp.quietUi
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                onWheel: event => {
                    const audio = rp.services.audio
                    if (audio && event.angleDelta.y !== 0) audio.volume = Math.max(0, Math.min(1, audio.volume + Math.sign(event.angleDelta.y) * .05))
                }
            }
        }
    }
    Component {
        id: notificationsView
        StatusButton {
            id: bell
            objectName: "roryPart-notifications"
            tooltipEnabled: false
            hint: rp.notificationOptions?.quiet ? "Notificaciones, No molestar activo" : "Notificaciones"
            contentItem: Item {
                SakuraIcon {
                    anchors.centerIn: parent
                    width: rp.style.iconSize; height: rp.style.iconSize
                    kind: "dnd"
                    usable: !rp.notificationOptions?.quiet
                    selected: bell.selected
                }
                Rectangle {
                    width: 6; height: 6; radius: 3
                    x: parent.width / 2 + 6; y: parent.height / 2 - 10
                    color: rp.tone("#ff6676", "#FF5B9A")
                    visible: !rp.notificationOptions?.quiet && (rp.notificationSource?.notifications.length ?? 0) > 0
                }
            }
        }
    }
    Component {
        id: assistantView
        StatusButton {
            id: rory
            objectName: "roryPart-assistant"
            readonly property var link: rp.notificationSource?.rory ?? null
            readonly property var opts: rp.notificationSource?.roryOptions ?? null
            tooltipEnabled: false
            hint: "Rory" + ((link?.unread ?? 0) > 0 ? ", " + link.unread + " sin leer" : "")
            contentItem: RoryAssistantBarIcon {
                link: rory.link
                options: rory.opts
                size: rp.style.iconSize
                barQuiet: rp.notificationOptions?.quiet ?? false
                fullscreen: rp.monitor?.activeWorkspace?.hasFullscreen ?? false
                idleInk: rp.paint("icon", "#ff6676", "#FF9DC3")
                badgeColor: rp.tone("#ff6676", "#FF5B9A")
            }
        }
    }
    Component {
        id: aiView
        StatusButton {
            id: ai
            objectName: "roryPart-aiMonitor"
            readonly property var svc: rp.services ? rp.services.aiMonitor : null
            hint: ""   // sin textos hasta el clic
            Accessible.name: "Monitoreo de IA"
            implicitWidth: Math.max(rp.style.buttonSize, aiBadge.implicitWidth + 10)
            contentItem: Item { AiMonitorBadge { id: aiBadge; anchors.centerIn: parent; service: ai.svc } }
        }
    }
    Component {
        id: updatesView
        StatusButton {
            id: upd
            objectName: "roryPart-updates"
            readonly property var svc: rp.services ? rp.services.updates : null
            hint: svc ? svc.statusLabel : "Actualizaciones"
            contentItem: Item {
                UpdateIcon {
                    anchors.centerIn: parent
                    size: rp.style.iconSize
                    status: upd.svc ? upd.svc.status : "unknown"
                    count: upd.svc ? upd.svc.count : 0
                    ink: rp.paint("icon", "#ff6676", "#FF9DC3")
                    badgeColor: rp.tone("#ff6676", "#FF5B9A")
                    animate: rp.style.icons !== "none"
                }
            }
        }
    }
    Component {
        id: statusSeparatorView
        Rectangle { implicitWidth: 1; implicitHeight: Math.round(27 * rp.k); color: rp.paint("innerBorder", "#a01a30", "#F02F7E") }
    }
    Component {
        id: clockView
        Item {
            id: clock
            implicitWidth: clockColumn.width
            implicitHeight: clockColumn.height
            Column {
                id: clockColumn
                width: Math.max(dateLabel.visible ? dateLabel.implicitWidth : 0, timeLabel.implicitWidth) + (rp.narrow ? 6 : 25)
                Text {
                    id: timeLabel
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: Qt.formatTime(rp.services ? rp.services.now : new Date(), "h:mm AP")
                    color: rp.paint("text", "#f4e8eb", "#F7C7DA")
                    font.pixelSize: rp.style.clockSize
                    font.weight: Font.Medium
                }
                Text {
                    id: dateLabel
                    visible: rp.style.showDate
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: rp.locale.toString(rp.services ? rp.services.now : new Date(), "ddd d MMM")
                    color: rp.tone("#c5aeb8", "#E8A9C6")
                    font.pixelSize: rp.style.dateSize
                }
            }
            MouseArea {
                anchors.fill: parent
                enabled: rp.style.actions.clock !== "none" && !rp.quietUi
                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: rp.activate(clock)
            }
        }
    }
    Component {
        id: workspacesView
        Flickable {
            id: strip
            implicitWidth: Math.max(Math.min(workspaceRow.width, 44), Math.min(workspaceRow.width, Math.max(50, Math.min(280, rp.outputWidth * .24))))
            implicitHeight: rp.style.workspaceSize
            contentWidth: workspaceRow.width
            contentHeight: height
            flickableDirection: Flickable.HorizontalFlick
            boundsBehavior: Flickable.StopAtBounds
            interactive: contentWidth > width && !rp.quietUi
            clip: true
            Row {
                id: workspaceRow
                spacing: rp.style.workspaceSpacing
                Repeater {
                    model: rp.workspaces
                    RoryButton {
                        required property var modelData
                        theme: rp.theme
                        text: modelData.name
                        workspaceStyle: true
                        height: rp.style.workspaceSize
                        width: Math.max(implicitWidth, rp.style.workspaceSize + 8)
                        textSize: rp.style.workspaceText
                        hoverFill: rp.paint("hover", "#34212a", "#422238")
                        workspaceSelectedFill: rp.paint("selected", "#a4142a", "#9D215B")
                        accentBorder: rp.paint("selectedBorder", "#ba4255", "#FF5B9A")
                        colorMs: rp.style.hoverAnimation ? rp.style.hoverMs : 0
                        hoverScale: rp.style.hoverScale
                        selected: modelData.active
                        hint: "Espacio " + modelData.name
                        ink: modelData.urgent ? rp.tone("#ff94ab", "#FF9DC3") : rp.paint("text", "#f4e8eb", "#F7C7DA")
                        onClicked: if (!rp.quietUi) modelData.activate()
                    }
                }
            }
        }
    }
    Component {
        id: separatorView
        Rectangle { implicitWidth: 1; implicitHeight: Math.round(18 * rp.k); color: rp.tone("#532332", "#873556") }
    }
    Component {
        id: iconView
        Item {
            implicitWidth: Math.round(18 * rp.k); implicitHeight: Math.round(18 * rp.k)
            Image {
                anchors.fill: parent
                visible: status === Image.Ready
                source: rp.activeWindow ? rp.windowIcon : ""
                sourceSize.width: Math.max(24, Math.round(24 * rp.k)); sourceSize.height: Math.max(24, Math.round(24 * rp.k))
                fillMode: Image.PreserveAspectFit
            }
        }
    }
    Component {
        id: titleView
        Item {
            implicitWidth: Math.min(titleMetrics.advanceWidth + 2, Math.max(60, (rp.host.barW ?? 600) * .3))
            implicitHeight: titleMetrics.height
            Text {
                id: titleText
                anchors.fill: parent
                verticalAlignment: Text.AlignVCenter
                text: !rp.monitor?.activeWorkspace && !rp.workspaces.length ? "Espacios no disponibles" : rp.activeWindow?.title || "Escritorio"
                color: rp.activeWindow ? rp.paint("text", "#f4edef", "#F7C7DA") : rp.tone("#a9949c", "#C694AF")
                textFormat: Text.PlainText
                font.pixelSize: rp.style.titleSize
                elide: Text.ElideRight
            }
            TextMetrics { id: titleMetrics; font.pixelSize: rp.style.titleSize; text: titleText.text }
        }
    }
    Component {
        id: ornamentView
        Item {
            objectName: "roryPart-ornament"
            implicitWidth: rp.ornamentWidth
            implicitHeight: implicitWidth * 126 / 1000
            enabled: false
            Image {
                anchors.fill: parent
                transform: Translate { y: rp.narrow ? 3 : 7 }
                source: Theme.art(rp.theme, "floral-center")
                fillMode: Image.PreserveAspectFit
                sourceSize.width: Math.max(1, Math.ceil(parent.width))
                opacity: rp.style.ornaments
            }
        }
    }
}
