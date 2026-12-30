pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import "BarEngine.js" as E
import "BarModules.js" as M
import "BarFxDemos.js" as FxDemos

// Rory Bar Studio fase 6 · mediciones de rendimiento comparables (fase 5 frente a
// fase 6) en la sesión Wayland REAL, con una instancia AISLADA: catálogo temporal,
// servicios de menús SIMULADOS, sin clics ni teclado reales. Solo IPC
// (qs ipc -p <dir>/shell.qml call bar6perf …). Funciona con el código de ambas fases.
ShellRoot {
    id: root
    // Asociaciones falsas: un mapa fondo → perfil para medir el cambio de perfil por fondo.
    QtObject {
        id: links
        readonly property bool ready: true
        property var map: ({})
        function taskbarProfile(url) { return map[url] || "global" }
        function setTaskbarProfile(u, i) { const m = Object.assign({}, map); m[u] = i; map = m; return true }
    }
    QtObject { id: wallpaper; property string activeWallpaper: "file:///tmp/rory-bar6-a.png"; property var spectrum: [] }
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
    readonly property var engine: bars.fxEngine
    readonly property var mm: bars.menuManager
    // Espera de apertura de un menú: desde mm.open hasta que su superficie tiene tamaño.
    property double openT0: 0
    property string openId: ""
    property var openTimes: []
    Timer {
        id: openWatch
        interval: 2; repeat: true
        onTriggered: {
            const s = root.mm.surfaces[root.openId]
            if (s && s.visible && s.barW > 0 && s.barH > 0) { root.openTimes = root.openTimes.concat([Date.now() - root.openT0]); stop() }
            else if (Date.now() - root.openT0 > 3000) { root.openTimes = root.openTimes.concat([-1]); stop() }
        }
    }
    // Estabilidad: fotogramas del planificador por segundo.
    property var fpsSamples: []
    property int lastFrames: 0
    Timer {
        id: fpsWatch
        interval: 1000; repeat: true
        onTriggered: { const f = root.engine.frames; root.fpsSamples = root.fpsSamples.concat([f - root.lastFrames]); root.lastFrames = f }
    }
    // Cambio de perfil: hasta que las superficies coinciden con el perfil nuevo.
    property double swT0: 0
    property int swWant: 0
    property var swTimes: []
    Timer {
        id: swWatch
        interval: 2; repeat: true
        onTriggered: {
            if (bars.surfaces.length === root.swWant && bars.surfaces.every(s => s.width > 0)) { root.swTimes = root.swTimes.concat([Date.now() - root.swT0]); stop() }
            else if (Date.now() - root.swT0 > 4000) { root.swTimes = root.swTimes.concat([-1]); stop() }
        }
    }
    property var ids: ({})
    IpcHandler {
        target: "bar6perf"
        function legacy(): string {
            const made = []
            for (const p of ["traditional", "capsules", "floating", "side"]) { const b = bars.createBar(p, "Clásica " + p); bars.setPath(b, "reserve", false); bars.setPath(b, "stacking", "top"); made.push(b) }
            return JSON.stringify(made)
        }
        function compose(name: string, ids: string): string {
            const id = bars.createBar("empty", name)
            if (!id) return "error: " + bars.error
            bars.select(id, [])
            const b = bars.bar
            bars.setPath(id, "edge", "top"); bars.setPath(id, "stretch", true); bars.setPath(id, "height", 40)
            bars.setPath(id, "reserve", false); bars.setPath(id, "stacking", "top")
            bars.setPath(b.layers.find(l => l.kind === "background").id, "enabled", false)
            const c = b.children[0].id
            bars.setPath(c, "slot", "center"); bars.setPath(c, "spacing", 10)
            let n = 0
            for (const t of ids.split(",")) if (bars.addWidget(t.trim(), c)) n++
            return String(n)
        }
        function demo(id: string): string {
            const d = FxDemos.profiles().find(x => x.id === id)
            if (!d) return "error"
            const list = d.bars.map(b => Object.assign(E.copy(b), {reserve: false, stacking: "top"}))
            bars.editWorking(l => { for (const b of list) l.push(b) })
            return String(list.length)
        }
        function clear(): void { mm.closeAll(true); bars.editWorking(list => list.splice(0, list.length)) }
        function count(): int { return bars.surfaces.length }
        function menus(): int { return mm.instances.length }
        function collect(): void { gc() }
        function dropUndo(): int { const n = bars.undoStack.length; bars.undoStack = []; bars.redoStack = []; return n }
        function frames(): string { return JSON.stringify({frames: engine.frames, running: engine.running}) }
        // Menú de controles con servicios SIMULADOS.
        function makeMenu(): string {
            const ctl = bars.createMenu("Controles")
            const cd = E.menuDoc("Controles"); cd.id = ctl
            cd.children = [E.container("start", {name: "Controles", orientation: "vertical", align: "start", spacing: 8, padding: 0,
                children: [M.make("ctl-wifi"), M.make("ctl-volume"), M.make("ctl-profiles"), M.make("dyn-calendar")]})]
            bars.replaceBar(ctl, cd, "")
            ids.ctl = ctl
            return ctl
        }
        function openTimed(): string { root.openT0 = Date.now(); root.openId = ids.ctl; const ok = mm.open(ids.ctl, {origin: "editor", sim: true}); const sync = Date.now() - root.openT0; openWatch.start(); return ok ? String(sync) : "-1" }
        function close(): void { mm.close(ids.ctl) }
        function openTimes(): string { const r = root.openTimes; root.openTimes = []; return JSON.stringify(r) }
        function fpsStart(): void { root.fpsSamples = []; root.lastFrames = engine.frames; fpsWatch.start() }
        function fpsStop(): string { fpsWatch.stop(); return JSON.stringify(root.fpsSamples) }
        // Dos perfiles (A: 4 clásicas; B: 12 módulos) en dos fondos; cambiar = cambiar de fondo.
        function makeProfiles(): string {
            bars.editWorking(list => list.splice(0, list.length))
            legacy()
            const a = bars.profileManager.createProfile("Perfil A")
            bars.editWorking(list => list.splice(0, list.length))
            compose("Sistema", "clock,battery-capsule,volume,wifi,bluetooth,workspaces-numbers,cpu-graph,ram,notifications,rory-icon,media-player,session")
            const b = bars.profileManager.createProfile("Perfil B")
            links.setTaskbarProfile("file:///tmp/rory-bar6-a.png", a)
            links.setTaskbarProfile("file:///tmp/rory-bar6-b.png", b)
            wallpaper.activeWallpaper = "file:///tmp/rory-bar6-a.png"
            ids.pa = a; ids.pb = b
            return JSON.stringify({a: a, b: b, surfaces: bars.surfaces.length})
        }
        function switchTo(which: string): string {
            root.swWant = which === "a" ? 4 : 1
            root.swT0 = Date.now()
            wallpaper.activeWallpaper = "file:///tmp/rory-bar6-" + which + ".png"
            const sync = Date.now() - root.swT0
            swWatch.start()
            return String(sync)
        }
        function switchTimes(): string { const r = root.swTimes; root.swTimes = []; return JSON.stringify(r) }
        function profileNow(): string { return bars.document.working.profile + " " + bars.surfaces.length }
    }
}
