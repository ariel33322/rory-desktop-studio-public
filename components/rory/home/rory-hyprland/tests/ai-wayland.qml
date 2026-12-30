pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import "BarEngine.js" as E
import "BarModules.js" as M

// Monitoreo de IA · sesión Wayland REAL con una instancia AISLADA (catálogo de barras temporal, ajustes y estado del
// monitor en un directorio temporal). Una barra modular de prueba con el módulo «IA · Icono y barras»; su clic abre el
// panel real (BarMenuHost › página aiMonitor). Se controla por IPC: qs ipc -p <dir>/shell.qml call aitest …
ShellRoot {
    id: root
    QtObject {
        id: links
        readonly property bool ready: true
        function taskbarProfile(url) { return "global" }
        function setTaskbarProfile(u, i) { return true }
    }
    QtObject { id: wallpaper; property string activeWallpaper: "file:///tmp/rory-ai-wayland.png"; property var spectrum: [] }
    QtObject { id: studio; property string page: ""; property string barsTarget: "modular"; property var roryCrimsonInputs: null; property var notificationOptions: null }
    AiMonitorService { id: ai }
    SystemState { id: services; aiMonitor: ai }
    CrimsonCoordinator { id: crimson; services: services }
    WindowCoverage { id: coverage }
    RoryAssistantLink { id: rory; active: false }
    RoryNotificationSource { id: notes; enabledReceiver: false; rory: rory }
    TaskbarStore { id: bars; storagePath: "file://" + Quickshell.shellPath(".taskbars.ini"); associations: links; wallpaperSettings: wallpaper; crimson: crimson; studio: studio
        services: services; notifications: notes }
    TaskbarHost { store: bars; studio: studio; services: services; coverage: coverage }
    function findAll(item, pred, out) {
        out = out || []
        if (!item) return out
        if (pred(item)) out.push(item)
        for (const child of item.children ?? []) findAll(child, pred, out)
        return out
    }
    function rectJson(r) { return JSON.stringify({x: Math.round(r.x), y: Math.round(r.y), w: Math.round(r.width), h: Math.round(r.height)}) }
    function surface() { return bars.surfaces.find(x => x.barId === ids.bar) }
    FloatingWindow {
        id: outside
        visible: false
        implicitWidth: 360; implicitHeight: 240
        color: "#2a1a22"
        title: "rory-ai-outside"
    }
    // Indicador de la RoryBar (AiMonitorBadge con el aspecto guardado) en una superficie propia de la prueba.
    PanelWindow {
        id: badgeWin
        visible: false
        anchors { top: true; right: true }
        margins { top: 60; right: 40 }
        implicitWidth: badgeRow.implicitWidth + 24; implicitHeight: 40
        color: "#f30e0c10"
        exclusionMode: ExclusionMode.Ignore
        AiMonitorBadge { id: badgeRow; anchors.centerIn: parent; service: ai }
    }
    property var ids: ({})
    IpcHandler {
        target: "aitest"
        function setup(): string {
            const b = bars.createBar("traditional", "Barra de prueba IA")
            bars.setPath(b, "reserve", false); bars.setPath(b, "stacking", "top")
            let box = ""
            E.walk(bars.docOf(b), n => { if (!box && n.type === "container") box = n.id })
            bars.select(b, [])
            const wid = bars.addWidget(M.make("ai-bars-both"), box)
            ids = {bar: b, widget: wid}
            return wid ? JSON.stringify(ids) : "error: " + bars.error
        }
        function ready(): bool { return !!ai.info("claude") && !!ai.info("codex") }
        function widgetRect(): string {
            const s = root.surface(); if (!s) return ""
            const it = root.findAll(s.contentItem, x => x.node !== undefined && x.node && x.node.id === root.ids.widget)[0]
            return it ? root.rectJson(s.itemScreenRect(it)) : ""
        }
        // Lo que dibuja el módulo: medidores (barras) y textos visibles.
        function moduleInfo(): string {
            const s = root.surface(); if (!s) return "{}"
            const it = root.findAll(s.contentItem, x => x.node !== undefined && x.node && x.node.id === root.ids.widget)[0]
            const els = root.findAll(it, x => x.spec !== undefined && x.spec && x.spec.kind !== undefined)
            const meters = els.filter(x => x.spec.kind === "meter" && x.visible)
            const texts = els.filter(x => x.spec.kind === "text" && x.visible)
            return JSON.stringify({meters: meters.map(m => ({key: m.spec.meter.key, w: Math.round(m.width), h: Math.round(m.height), opacity: Math.round(m.opacity * 100) / 100})),
                                   texts: texts.length, icons: els.filter(x => x.spec.kind === "icon" && x.visible).length})
        }
        function data(): string { return JSON.stringify({claude: ai.claude, codex: ai.codex}) }
        function page(): string { const s = root.surface(); return s && s.menuHost ? s.menuHost.page : "" }
        function panelRect(): string { const s = root.surface(); const m = s ? s.menuHost : null; return m && m.visible ? root.rectJson({x: m.margins.left, y: m.margins.top, width: m.implicitWidth, height: m.implicitHeight}) : "" }
        function panelText(): string {
            const s = root.surface(); const m = s ? s.menuHost : null; if (!m || !m.visible) return ""
            return root.findAll(m.contentItem, x => x.visible && typeof x.text === "string" && x.text !== "" && x.hasOwnProperty("font")).map(x => x.text).join("\n")
        }
        function showOutside(on: bool): void { outside.visible = on }
        function showBadge(on: bool): string { badgeWin.visible = on; return JSON.stringify({w: badgeWin.implicitWidth, h: badgeWin.implicitHeight}) }
        function setTheme(name: string): string { bars.setPath(root.ids.bar, "theme", name); const s = root.surface(); return s ? s.bar.theme : "" }
        function close(): void { const s = root.surface(); if (s && s.menuHost) s.menuHost.close() }
    }
}
