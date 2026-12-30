pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland

// Rory Bar Studio · fase 3 · menús que abren los módulos de una barra.
// Reutiliza los paneles existentes SIN cambiarlos (ControlCard: Wi-Fi,
// Bluetooth, audio, batería, energía, notificaciones y centro de Rory), más
// el calendario, un lanzador de aplicaciones (archivos .desktop) y la
// confirmación de las acciones de sesión. Una ventana pequeña junto al
// módulo, solo mientras está abierta; se cierra al hacer clic fuera o con Esc.
// Comparte la exclusión de paneles con RoryBar (services.panelOwner).
PanelWindow {
    id: menu
    required property var surface
    property string page: ""
    property Item anchorItem: null
    property string pendingAction: ""
    readonly property var services: surface.services
    readonly property var sourceSurface: surface
    readonly property var sourceOutput: surface.output
    readonly property bool sourceMainBar: surface.bar.main === true
    readonly property var store: surface.store
    readonly property string theme: surface.bar.theme === "sakura" ? "sakura" : "crimson"
    readonly property bool dryRun: Quickshell.env("RORY_BAR_SESSION_DRYRUN") === "1"
    readonly property var cardPages: ["aiMonitor", "network", "bluetooth", "audio", "battery", "power", "notifications", "rory", "updates"]
    visible: page !== ""
    screen: surface.output
    color: "transparent"
    WlrLayershell.namespace: "rory-bar-menu"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: page === "launcher" ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.OnDemand
    exclusionMode: ExclusionMode.Ignore
    anchors { top: true; left: true }
    implicitWidth: Math.max(1, frame.implicitWidth)
    implicitHeight: Math.max(1, frame.implicitHeight)

    // Posición: junto al módulo, hacia el interior de la pantalla.
    readonly property point origin: {
        const s = surface, g = s.geo, sw = s.output.width, sh = s.output.height
        if (s.bar.placement === "free") return Qt.point(g.marginLeft, g.marginTop)
        return Qt.point(s.bar.edge === "right" ? sw - g.width : 0, s.bar.edge === "bottom" ? sh - g.height : 0)
    }
    readonly property rect anchorRect: {
        const a = anchorItem
        if (!a || !surface.contentItem) return Qt.rect(surface.barX, surface.barY, surface.barW, surface.barH)
        const p = a.mapToItem(surface.contentItem, 0, 0)
        return Qt.rect(p.x, p.y, a.width, a.height)
    }
    readonly property bool sideBar: surface.bar.placement === "edge" && (surface.bar.edge === "left" || surface.bar.edge === "right")
    margins.left: {
        const sw = surface.output.width, ax = origin.x + anchorRect.x
        if (sideBar) return Math.round(surface.bar.edge === "left" ? origin.x + surface.barX + surface.barW + 8 : origin.x + surface.barX - implicitWidth - 8)
        return Math.round(Math.max(8, Math.min(sw - implicitWidth - 8, ax + anchorRect.width / 2 - implicitWidth / 2)))
    }
    margins.top: {
        const sh = surface.output.height, ay = origin.y + anchorRect.y
        if (sideBar) return Math.round(Math.max(8, Math.min(sh - implicitHeight - 8, ay + anchorRect.height / 2 - implicitHeight / 2)))
        const below = origin.y + surface.barY + surface.barH / 2 < sh / 2
        return Math.round(below ? Math.min(sh - implicitHeight - 8, origin.y + surface.barY + surface.barH + 8) : Math.max(8, origin.y + surface.barY - implicitHeight - 8))
    }

    function open(p, item) {
        if (page === p && anchorItem === item) { close(); return }
        if (services) {
            if (services.panelOwner && services.panelOwner !== menu && services.panelOwner.closePanel) services.panelOwner.closePanel()
            services.panelOwner = menu
        }
        surface.crimson?.close()
        surface.calendarOpen = false
        anchorItem = item
        page = p
    }
    function confirm(action, item) { pendingAction = action; sessionProbe.check(); open("confirm", item) }
    function close() {
        page = ""; pendingAction = ""; anchorItem = null
        if (services && services.panelOwner === menu) services.panelOwner = null
    }
    function closePanel() { close() }       // contrato de exclusión de RoryBar
    Component.onDestruction: if (services && services.panelOwner === menu) services.panelOwner = null
    HyprlandFocusGrab { windows: [menu, menu.surface]; active: menu.visible; onCleared: menu.close() }
    Shortcut { sequence: "Escape"; enabled: menu.visible; context: Qt.ApplicationShortcut; onActivated: menu.close() }

    Item {
        id: frame
        implicitWidth: loader.item ? loader.item.implicitWidth : 1
        implicitHeight: loader.item ? Math.min(loader.item.implicitHeight, menu.surface.output.height - 80) : 1
        width: implicitWidth; height: implicitHeight
        Loader {
            id: loader
            width: item ? item.implicitWidth : 0
            height: frame.height
            sourceComponent: menu.cardPages.indexOf(menu.page) >= 0 ? card : menu.page === "calendar" ? calendar : menu.page === "launcher" ? launcher : menu.page === "confirm" ? confirmation : null
        }
    }
    // ------------------------------------------------------------ paneles existentes
    Component {
        id: card
        ControlCard {
            page: menu.page
            services: menu.services
            wallpaperSettings: menu.store.wallpaperSettings
            theme: menu.theme
            notificationSource: menu.store.notifications ?? null
            notificationOptions: menu.store.studio ? menu.store.studio.notificationOptions : null
            availablePanelWidth: menu.surface.output.width - 16
            maximumHeight: Math.min(740, menu.surface.output.height - 80)
            height: implicitHeight
            onDismissed: menu.close()
        }
    }
    // ------------------------------------------------------------ calendario
    Component {
        id: calendar
        Rectangle {
            id: cal
            implicitWidth: 292; implicitHeight: 250
            color: "#261b23"; border.color: menu.surface.look.border; radius: 9
            property date date: new Date()
            function navigate(delta) { date = new Date(date.getFullYear(), date.getMonth() + delta, 1) }
            ColumnLayout {
                anchors.fill: parent; anchors.margins: 8
                RowLayout {
                    StudioToolButton { text: "‹"; onClicked: cal.navigate(-1) }
                    Label { Layout.fillWidth: true; text: Qt.formatDate(cal.date, "MMMM yyyy"); color: menu.surface.look.textColor }
                    StudioToolButton { text: "›"; onClicked: cal.navigate(1) }
                    StudioToolButton { text: "×"; onClicked: menu.close() }
                }
                DayOfWeekRow { Layout.fillWidth: true; delegate: Label { required property string shortName; text: shortName; color: menu.surface.look.textColor; horizontalAlignment: Text.AlignHCenter } }
                MonthGrid {
                    Layout.fillWidth: true; Layout.fillHeight: true
                    month: cal.date.getMonth(); year: cal.date.getFullYear()
                    delegate: Label {
                        required property var model
                        text: model.day
                        color: model.today ? "#ff98b7" : menu.surface.look.textColor
                        opacity: model.month === cal.date.getMonth() ? 1 : .45
                        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                    }
                }
            }
        }
    }
    // ------------------------------------------------------------ lanzador
    Component {
        id: launcher
        Rectangle {
            id: box
            implicitWidth: 340; implicitHeight: 420
            color: "#261b23"; border.color: menu.surface.look.border; radius: 10
            readonly property var apps: DesktopEntries.applications.values.filter(a => !a.noDisplay && a.name)
                .filter(a => !field.text.trim() || (a.name + " " + (a.genericName || "") + " " + (a.keywords || []).join(" ")).toLowerCase().indexOf(field.text.trim().toLowerCase()) >= 0)
                .sort((a, b) => a.name.localeCompare(b.name)).slice(0, 80)
            function run(a) { if (a) { a.execute(); menu.close() } }
            ColumnLayout {
                anchors.fill: parent; anchors.margins: 10; spacing: 8
                TextField {
                    id: field
                    Layout.fillWidth: true
                    placeholderText: "Buscar aplicación…"
                    color: menu.surface.look.textColor
                    Component.onCompleted: forceActiveFocus()
                    Keys.onReturnPressed: box.run(box.apps[0])
                    Keys.onEscapePressed: menu.close()
                    background: Rectangle { radius: 7; color: "#1a1117"; border.color: menu.surface.look.border }
                }
                ListView {
                    Layout.fillWidth: true; Layout.fillHeight: true
                    clip: true
                    model: box.apps
                    delegate: ItemDelegate {
                        required property var modelData
                        width: ListView.view.width
                        contentItem: RowLayout {
                            spacing: 10
                            Image { Layout.preferredWidth: 24; Layout.preferredHeight: 24; source: Quickshell.iconPath(modelData.icon, true); sourceSize.width: 48; sourceSize.height: 48; asynchronous: true }
                            Label { Layout.fillWidth: true; text: modelData.name; color: menu.surface.look.textColor; elide: Text.ElideRight }
                        }
                        onClicked: box.run(modelData)
                    }
                }
            }
        }
    }
    // ------------------------------------------------------------ sesión
    // Capacidades reales (logind) y bloqueador de pantalla disponible.
    QtObject {
        id: sessionProbe
        property var can: ({})
        property string locker: ""
        property bool checked: false
        function check() { if (!probe.running) probe.running = true }
    }
    Process {
        id: probe
        command: ["sh", "-c", 'for a in Suspend Reboot PowerOff; do r=$(busctl --system --timeout=2s call org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager "Can$a" 2>/dev/null); echo "$a $r"; done; for l in hyprlock swaylock gtklock waylock; do command -v "$l" >/dev/null && { echo "LOCK $l"; break; }; done']
        stdout: StdioCollector {
            onStreamFinished: {
                const can = {}
                let locker = ""
                for (const line of text.trim().split("\n")) {
                    const m = /^(Suspend|Reboot|PowerOff) s "(yes|challenge)"$/.exec(line)
                    if (m) can[m[1]] = true
                    const l = /^LOCK (\S+)$/.exec(line)
                    if (l) locker = l[1]
                }
                sessionProbe.can = can; sessionProbe.locker = locker; sessionProbe.checked = true
            }
        }
    }
    Process { id: sessionRun; stderr: StdioCollector { id: sessionErr }
        onExited: code => { menu.sessionError = code === 0 ? "" : (sessionErr.text.trim() || "El sistema rechazó la acción."); if (code === 0) menu.close() } }
    property string sessionError: ""
    readonly property var sessionInfo: ({
        "session:lock": {title: "¿Bloquear la sesión?", body: "Necesitarás tu contraseña para volver.", button: "Bloquear", cap: "lock"},
        "session:suspend": {title: "¿Suspender el equipo?", body: "Las aplicaciones quedan como están; el equipo se duerme.", button: "Suspender", cap: "Suspend"},
        "session:logout": {title: "¿Cerrar la sesión?", body: "Se cerrarán todas las aplicaciones. Guarda tu trabajo antes.", button: "Cerrar sesión", cap: "logout"},
        "session:reboot": {title: "¿Reiniciar el equipo?", body: "Se cerrarán todas las aplicaciones. Guarda tu trabajo antes.", button: "Reiniciar", cap: "Reboot"},
        "session:poweroff": {title: "¿Apagar el equipo?", body: "Se cerrarán todas las aplicaciones. Guarda tu trabajo antes.", button: "Apagar", cap: "PowerOff"}})
    function sessionAvailable(action) {
        const i = sessionInfo[action]
        if (!i) return false
        if (i.cap === "logout") return true
        if (i.cap === "lock") return sessionProbe.locker !== ""
        return sessionProbe.can[i.cap] === true
    }
    function sessionCommand(action) {
        switch (action) {
        case "session:lock": return [sessionProbe.locker]
        case "session:suspend": return ["systemctl", "suspend"]
        case "session:reboot": return ["systemctl", "reboot"]
        case "session:poweroff": return ["systemctl", "poweroff"]
        case "session:logout": { const id = Quickshell.env("XDG_SESSION_ID"); return id ? ["loginctl", "terminate-session", id] : ["loginctl", "terminate-session"] }
        }
        return []
    }
    function runSession() {
        const cmd = sessionCommand(pendingAction)
        if (!cmd.length || !sessionAvailable(pendingAction)) return
        if (dryRun) { console.info("RORY_BAR_SESSION " + JSON.stringify(cmd)); menu.lastSession = cmd.join(" "); close(); return }
        if (pendingAction === "session:lock") { Quickshell.execDetached(cmd); close(); return }
        sessionError = ""
        sessionRun.command = cmd
        sessionRun.running = true
    }
    property string lastSession: ""
    Component {
        id: confirmation
        Rectangle {
            id: conf
            implicitWidth: 300; implicitHeight: col.implicitHeight + 24
            color: "#261b23"; border.color: menu.surface.look.border; radius: 10
            readonly property var info: menu.sessionInfo[menu.pendingAction] ?? {title: "", body: "", button: ""}
            readonly property bool ok: menu.sessionAvailable(menu.pendingAction)
            ColumnLayout {
                id: col
                anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 12
                spacing: 8
                Label { Layout.fillWidth: true; text: conf.info.title; color: "#fff2f4"; font.pixelSize: 16; font.bold: true; wrapMode: Text.WordWrap }
                Label { Layout.fillWidth: true; text: conf.info.body; color: menu.surface.look.textColor; wrapMode: Text.WordWrap }
                Label {
                    Layout.fillWidth: true; wrapMode: Text.WordWrap; color: "#f0b56e"
                    visible: sessionProbe.checked && !conf.ok || menu.sessionError !== ""
                    text: menu.sessionError || (menu.pendingAction === "session:lock" ? "No hay un bloqueador de pantalla instalado (hyprlock, swaylock…): la acción no está disponible." : "El sistema no permite esta acción en esta sesión.")
                }
                Label { visible: !sessionProbe.checked; text: "Consultando al sistema…"; color: menu.surface.look.textColor }
                RowLayout {
                    Layout.alignment: Qt.AlignRight
                    RoryButton { theme: menu.theme; text: "Cancelar"; onClicked: menu.close() }
                    RoryButton { objectName: "barSessionConfirm"; theme: menu.theme; text: conf.info.button; selected: true
                        enabled: conf.ok && !sessionRun.running; onClicked: menu.runSession() }
                }
            }
        }
    }
}
