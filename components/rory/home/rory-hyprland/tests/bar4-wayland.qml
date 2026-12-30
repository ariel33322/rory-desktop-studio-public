pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import "BarEngine.js" as E
import "BarFx.js" as F
import "BarFxDemos.js" as FxDemos

// Rory Bar Studio fase 4 · prueba en la sesión Wayland REAL con una instancia
// AISLADA (catálogo temporal; no toca la configuración del usuario, su RoryBar
// ni sus barras). Islas, dock con ampliación, autoocultar con zona de borde,
// ocultación inteligente con una ventana real de esta instancia, señales entre
// barras, audio con un espectro sintético (no se inicia ninguna captura) y
// consumo. Se controla por IPC (qs ipc -p <dir>/shell.qml call bar4test …).
ShellRoot {
    id: root
    QtObject {
        id: links
        readonly property bool ready: true
        function taskbarProfile(url) { return "global" }
        function setTaskbarProfile(u, i) { return true }
    }
    QtObject { id: wallpaper; property string activeWallpaper: "file:///tmp/rory-bar4-wayland.png"; property var spectrum: [] }
    QtObject { id: studio; property string page: ""; property string barsTarget: "modular"; property var roryCrimsonInputs: null; property var notificationOptions: null }
    SystemState { id: services }
    CrimsonCoordinator { id: crimson; services: services }
    WindowCoverage { id: coverage }
    RoryAssistantLink { id: rory; active: false }
    RoryNotificationSource { id: notes; enabledReceiver: false; rory: rory }
    TaskbarStore { id: bars; storagePath: "file://" + Quickshell.shellPath(".taskbars.ini"); associations: links; wallpaperSettings: wallpaper; crimson: crimson; studio: studio
        services: services; notifications: notes }
    TaskbarHost { store: bars; studio: studio; services: services; coverage: coverage }
    readonly property var engine: bars.fxEngine
    function surf(name) { return bars.surfaces.find(s => s.bar.name === name) }
    function findAll(item, pred, out) {
        out = out || []
        if (!item) return out
        if (pred(item)) out.push(item)
        for (const child of item.children ?? []) findAll(child, pred, out)
        return out
    }
    // Ventana real de esta instancia para la ocultación inteligente.
    FloatingWindow {
        id: blocker
        visible: false
        implicitWidth: 900; implicitHeight: 700
        color: "#402030"
        title: "rory-bar4-blocker"
    }
    // Espectro sintético (como el del visualizador existente) para el audio.
    Timer {
        id: synth
        interval: 33; repeat: true
        property real level: 0
        property int n: 0
        onTriggered: { n++; const base = level * (0.6 + 0.4 * Math.abs(Math.sin(n / 6))); wallpaper.spectrum = Array.from({length: 32}, (x, i) => Math.round(base * (i < 8 ? 900 : 300))) }
    }
    IpcHandler {
        target: "bar4test"
        // Carga las barras de una demostración (sin reservar espacio y por encima de todo mientras dura).
        function demo(id: string): string {
            const d = FxDemos.profiles().find(x => x.id === id)
            if (!d) return "error"
            const list = d.bars.map(b => Object.assign(E.copy(b), {reserve: false, stacking: "top"}))
            bars.editWorking(l => { for (const b of list) l.push(b) })
            return JSON.stringify(list.map(b => b.name))
        }
        // Barras clásicas sin comportamientos (comparación con la fase 3).
        function legacy(): string {
            const made = []
            for (const p of ["traditional", "capsules", "floating", "side"]) { const b = bars.createBar(p, "Clásica " + p); bars.setPath(b, "reserve", false); bars.setPath(b, "stacking", "top"); made.push(b) }
            return JSON.stringify(made)
        }
        function clear(): void { bars.editWorking(list => list.splice(0, list.length)) }
        function count(): int { return bars.surfaces.length }
        // Rectángulo de la barra en reposo (pantalla) y tamaño actual animado.
        function rect(name: string): string {
            const s = surf(name); if (!s) return ""
            const r = s.baseScreenRect
            return JSON.stringify({x: Math.round(r.x), y: Math.round(r.y), w: Math.round(r.width), h: Math.round(r.height), bw: Math.round(s.barW), bh: Math.round(s.barH), sw: s.width, sh: s.height})
        }
        function size(name: string): string { const s = surf(name); return s ? Math.round(s.barW) + "x" + Math.round(s.barH) : "" }
        function state(name: string): string { const s = surf(name); return s && s.fxRun ? s.fxRun.state : "" }
        function animating(name: string): bool { const s = surf(name); return !!s && !!s.fxRun && s.fxRun.animating }
        // Interrupción: tamaño visible justo antes y justo después (mismo instante).
        function interrupt(name: string, st: string): string { const s = surf(name); if (!s || !s.fxRun) return ""; const a = Math.round(s.barW) + "x" + Math.round(s.barH); s.fxRun.setManual(st); return a + "|" + Math.round(s.barW) + "x" + Math.round(s.barH) }
        // ¿Alguna ventana real del espacio activo solapa la barra en reposo?
        function overlapped(name: string): bool { const s = surf(name); if (!s || !s.fxBar) return false; return s.fxBar.interfering.length > 0 }
        function setManual(name: string, st: string): void { const s = surf(name); if (s && s.fxRun) s.fxRun.setManual(st) }
        function shown(name: string): string {
            const s = surf(name); if (!s || !s.fxBar) return ""
            return JSON.stringify({shown: s.fxBar.fxShown, hidden: Math.round(s.fxBar.hidden * 100) / 100, suspended: s.fxBar.suspended, input: s.inputRects.length, zone: s.fxBar.zoneHot, exclusive: s.exclusiveZone})
        }
        function inside(name: string): bool { const s = surf(name); return !!s && s.pointerInside }
        // Escalas de la ampliación de los hijos del primer contenedor.
        function mag(name: string): string {
            const s = surf(name); if (!s) return ""
            const c = s.bar.children[0]
            const items = (c.children || []).map(n => s.nodeItems[n.id]).filter(x => !!x)
            return JSON.stringify(items.map(it => Math.round((it.magScale ?? 1) * 100) / 100))
        }
        function audio(level: real): void { synth.level = level; synth.running = level > 0; if (level <= 0) wallpaper.spectrum = [] }
        function layerValues(name: string): string {
            const s = surf(name); if (!s) return ""
            const out = []
            for (const k in engine.runs) if (k.indexOf(s.barId + "/") === 0 && engine.runs[k].v) out.push(k.split("/")[1] + ":" + JSON.stringify({opacity: engine.runs[k].v.opacity, scale: engine.runs[k].v.scale, dy: engine.runs[k].v.dy, neon: engine.runs[k].v.neon}))
            return out.join(" ")
        }
        function blocker(on: bool): void { blocker.visible = on }
        function windows(): string { return JSON.stringify(engine.windows.map(w => ({app: w.app, x: w.x, y: w.y, w: w.width, h: w.height, ws: w.workspace}))) + " desk=" + JSON.stringify(engine.desk) }
        function signal(name: string): void { const b = bars.bars[0]; engine.sendSignal(name, b ? b.id : "", false) }
        function preview(on: bool): void { if (on) engine.startPreview(); else engine.stopPreview() }
        function simulate(type: string, data: string): string {
            const b = bars.bars[0]
            engine.simulate({type: type, bar: b ? b.id : "", source: "@bar"}, data ? JSON.parse(data) : null)
            return engine.lastFired + "|" + engine.firedCount
        }
        function frames(): string { return JSON.stringify({frames: engine.frames, tickMs: engine.tickMs, running: engine.running, clients: engine.clients.length, notes: engine.notes}) }
        function collect(): void { gc() }
        // Coste (ms) de 100 publicaciones del vector de cada objeto animado de la barra, con sus enlaces.
        function pubcost(name: string): string {
            const sf = surf(name); if (!sf) return ""
            const out = []
            for (const k in engine.runs) if (k.indexOf(sf.barId + "/") === 0) {
                const r = engine.runs[k]; const t = Date.now()
                for (let i = 0; i < 100; i++) r.publish()
                const t1 = Date.now(); for (let i = 0; i < 100; i++) r.fxTick(Date.now()); 
                out.push(k.split("/")[1] + "=" + (t1 - t) + "/" + (Date.now() - t1))
            }
            return out.join(" ")
        }
        function dropUndo(): int { const n = bars.undoStack.length; bars.undoStack = []; bars.redoStack = []; return n }
    }
}
