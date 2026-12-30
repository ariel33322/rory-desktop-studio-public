pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import "BarEngine.js" as E
import "BarModules.js" as M

// Rory Bar Studio fase 3 · prueba en la sesión Wayland REAL con una instancia
// AISLADA (catálogo y biblioteca temporales; no toca la configuración del
// usuario ni su RoryBar). Los servicios son los reales en modo lectura:
// batería, audio, red, Bluetooth, Hyprland, reproductor y el recolector del
// monitor (un proceso propio de esta instancia mientras dura la prueba).
// Las acciones de sesión corren en simulación (RORY_BAR_SESSION_DRYRUN=1).
// Se controla por IPC (qs ipc -p <dir>/shell.qml call bar3test …).
ShellRoot {
    id: root
    QtObject {
        id: links
        readonly property bool ready: true
        function taskbarProfile(url) { return "global" }
        function setTaskbarProfile(u, i) { return true }
    }
    QtObject { id: wallpaper; property string activeWallpaper: "file:///tmp/rory-bar3-wayland.png"; property var spectrum: [] }
    QtObject { id: studio; property string page: ""; property string barsTarget: "modular"; property var roryCrimsonInputs: null; property var notificationOptions: null }
    SystemState { id: services }
    CrimsonCoordinator { id: crimson; services: services }
    WindowCoverage { id: coverage }
    RoryAssistantLink { id: rory; active: false }
    RoryNotificationSource { id: notes; enabledReceiver: false; rory: rory }
    SysMonService {
        id: sysmon
        storagePath: "file://" + Quickshell.shellPath(".studio-settings.ini")
        studioShown: bars.dataHub.sysmonWanted
        studioNeed: bars.dataHub.sysmonNeed
        studioRates: bars.dataHub.sysmonRates
        studioInterval: bars.dataHub.sysmonInterval
    }
    TaskbarStore { id: bars; storagePath: "file://" + Quickshell.shellPath(".taskbars.ini"); associations: links; wallpaperSettings: wallpaper; crimson: crimson; studio: studio
        services: services; notifications: notes; sysmon: sysmon }
    TaskbarHost { store: bars; studio: studio; services: services; coverage: coverage }
    function findAll(item, pred, out) {
        out = out || []
        if (!item) return out
        if (pred(item)) out.push(item)
        for (const child of item.children ?? []) findAll(child, pred, out)
        return out
    }
    function surf(name) { return bars.surfaces.find(s => s.bar.name === name) }
    IpcHandler {
        target: "bar3test"
        // Barra superior transparente con los módulos pedidos (ids de plantilla separados por comas).
        function compose(name: string, ids: string, edge: string): string {
            const id = bars.createBar("empty", name)
            if (!id) return "error: " + bars.error
            bars.select(id, [])
            const b = bars.bar
            bars.setPath(id, "edge", edge || "top")
            bars.setPath(id, "stretch", true)
            bars.setPath(id, "height", 40)
            bars.setPath(id, "reserve", false)          // no mueve las ventanas del usuario
            bars.setPath(id, "stacking", "top")         // por encima de RoryBar mientras dura la prueba
            bars.setPath(b.layers.find(l => l.kind === "background").id, "enabled", false)
            const c = b.children[0].id
            bars.setPath(c, "slot", "center")
            bars.setPath(c, "spacing", 10)
            const made = []
            for (const t of ids.split(",")) made.push(bars.addWidget(t.trim(), c))
            return JSON.stringify(made)
        }
        function clear(): void { bars.editWorking(list => list.splice(0, list.length)) }
        function count(): int { return bars.surfaces.length }
        // Rectángulo del módulo en coordenadas de pantalla.
        function rect(name: string, id: string): string {
            const s = surf(name); if (!s) return ""
            const it = s.nodeItems[id]; if (!it) return ""
            const p = it.mapToItem(s.contentItem, 0, 0)
            return JSON.stringify({x: Math.round(s.margins.left + p.x), y: Math.round(s.margins.top + p.y), w: Math.round(it.width), h: Math.round(it.height), sx: s.margins.left, sy: s.margins.top})
        }
        function inside(name: string): bool { const s = surf(name); return !!s && s.pointerInside }
        function lastAction(name: string): string { const s = surf(name); return s ? s.lastAction : "" }
        function menu(name: string): string { const s = surf(name); return s && s.menuHost ? s.menuHost.page + "|" + s.menuHost.pendingAction + "|" + s.menuHost.lastSession : "" }
        function closeMenu(name: string): void { const s = surf(name); if (s && s.menuHost) s.menuHost.close() }
        function confirm(name: string): void { const s = surf(name); if (s && s.menuHost) s.menuHost.runSession() }
        function sessionReady(name: string): string { const s = surf(name); return s && s.menuHost ? JSON.stringify({checked: true, ok: s.menuHost.sessionAvailable(s.menuHost.pendingAction)}) : "" }
        function run(name: string, action: string, arg: string): void { const s = surf(name); if (s) s.runAction({do: action, arg: arg}, s.contentItem, null) }
        function hub(): string {
            const h = bars.dataHub
            return JSON.stringify({counts: h.counts, on: h.on, sysmon: h.sysmonNeed, seconds: h.secondsWanted, history: Object.keys(h.history),
                battery: h.battery, audio: h.audio, wifi: h.wifi, bluetooth: h.bluetooth, workspace: h.workspace, window: h.window ? {present: h.window.present, title: h.window.title} : null,
                media: h.media ? {status: h.media.status, title: h.media.title, canNext: h.media.canNext} : null, cpu: h.cpu, gpu: h.gpu, sampleAt: sysmon.lastSampleAt})
        }
        function hidden(): string { return JSON.stringify(bars.hiddenBars) }
        function texts(name: string): string {
            const s = surf(name); if (!s) return ""
            return JSON.stringify(findAll(s.contentItem, x => x.drawSpec !== undefined && x.spec !== undefined && x.spec.kind === "text").map(x => x.rs.text ? x.rs.text.text : ""))
        }
        function collect(): void { gc() }
        function dropUndo(): int { const n = bars.undoStack.length; bars.undoStack = []; bars.redoStack = []; return n }
        function preset(id: string): string { const b = bars.createBar(id, id); if (b) { bars.setPath(b, "reserve", false); bars.setPath(b, "stacking", "top") } return b }
        function procs(): string { return String(sysmon.procRunning) }
    }
}
