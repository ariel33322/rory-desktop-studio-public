pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import "BarEngine.js" as E
import "BarModules.js" as M
import "BarMenu.js" as Menu
import "BarMenuDemos.js" as MenuDemos

// Rory Bar Studio fase 5 · Rory Menu Studio en la sesión Wayland REAL con una
// instancia AISLADA (catálogo temporal; no toca la configuración del usuario,
// su RoryBar, sus barras ni sus menús). Los menús con controles se abren con
// servicios SIMULADOS: nada cambia la red, el audio, el brillo, la multimedia,
// las notificaciones ni la sesión. El menú que se abre con un clic real solo
// contiene un calendario (no usa ningún servicio). Se controla por IPC
// (qs ipc -p <dir>/shell.qml call bar5test …).
ShellRoot {
    id: root
    QtObject {
        id: links
        readonly property bool ready: true
        function taskbarProfile(url) { return "global" }
        function setTaskbarProfile(u, i) { return true }
    }
    QtObject { id: wallpaper; property string activeWallpaper: "file:///tmp/rory-bar5-wayland.png"; property var spectrum: [] }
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
    readonly property var mm: bars.menuManager
    readonly property var sim: bars.menuSim
    function findAll(item, pred, out) {
        out = out || []
        if (!item) return out
        if (pred(item)) out.push(item)
        for (const child of item.children ?? []) findAll(child, pred, out)
        return out
    }
    function surf(name) { return bars.surfaces.find(s => s.bar.name === name) }
    function msurf(id) { return mm.surfaces[id] ?? null }
    function rectJson(r) { return JSON.stringify({x: Math.round(r.x), y: Math.round(r.y), w: Math.round(r.width), h: Math.round(r.height)}) }
    // Ventana propia de esta instancia: «fuera» del menú, para el clic exterior real.
    FloatingWindow {
        id: outside
        visible: false
        implicitWidth: 360; implicitHeight: 240
        color: "#2a1a22"
        title: "rory-bar5-outside"
    }
    property var ids: ({})
    IpcHandler {
        target: "bar5test"
        // Barra con un módulo cuyo clic abre un menú SOLO con calendario (sin servicios).
        function setup(): string {
            const cal = bars.createMenu("Calendario real")
            const doc = E.menuDoc("Calendario real"); doc.id = cal
            doc.children = [E.container("start", {name: "Calendario", orientation: "vertical", align: "start", spacing: 6, padding: 0, children: [M.make("dyn-calendar")]})]
            bars.replaceBar(cal, doc, "")
            const b = bars.createBar("traditional", "Barra de prueba")
            bars.setPath(b, "reserve", false); bars.setPath(b, "stacking", "top")
            // Módulo libre «Fecha y hora» cuyo clic izquierdo abre el menú.
            const w = M.make("clock-date"); w.actions.left = {do: "menu:open", arg: cal}
            let box = ""
            E.walk(bars.docOf(b), n => { if (!box && n.type === "container") box = n.id })
            bars.select(b, [])
            const wid = bars.addWidget(w, box)
            // Menú con controles y un submenú: siempre con servicios simulados.
            const sub = bars.createMenu("Submenú")
            const sd = E.menuDoc("Submenú"); sd.id = sub; sd.menu.exclusive = "keep"
            sd.children = [E.container("start", {name: "Datos", orientation: "vertical", align: "start", spacing: 6, padding: 0, children: [M.make("ctl-volume")]})]
            bars.replaceBar(sub, sd, "")
            const ctl = bars.createMenu("Controles")
            const cd = E.menuDoc("Controles"); cd.id = ctl
            const nav = M.make("nav-submenu"); nav.elements[0].actions.left = {do: "menu:open", arg: sub}
            cd.children = [E.container("start", {name: "Controles", orientation: "vertical", align: "start", spacing: 8, padding: 0, children: [M.make("ctl-wifi"), M.make("ctl-volume"), M.make("ctl-profiles"), nav]})]
            bars.replaceBar(ctl, cd, "")
            ids = {cal: cal, bar: b, widget: wid, ctl: ctl, sub: sub}
            if (!wid) return "error: " + bars.error
            return JSON.stringify(ids)
        }
        function barAction(): string { const s = bars.surfaces.find(x => x.barId === ids.bar); return s ? "acciones de la barra: " + s.actionCount + " · última: «" + s.lastAction + "» · cierre: " + mm.lastClose + " · " + mm.lastNote : "" }
        function widgetRect(): string {
            const s = bars.surfaces.find(x => x.barId === ids.bar); if (!s) return ""
            const it = findAll(s.contentItem, x => x.node !== undefined && x.node && x.node.id === ids.widget)[0]
            return it ? rectJson(s.itemScreenRect(it)) : rectJson(s.screenBarRect())
        }
        function info(id: string): string {
            const key = ids[id] || id
            const i = mm.instance(key), s = msurf(key)
            if (!i) return JSON.stringify({open: false})
            const o = s ? s.windowOrigin() : {x: 0, y: 0}
            return JSON.stringify({open: !i.closing, closing: i.closing, sim: i.sim, chain: i.chain.length, x: s ? Math.round(o.x + s.barX) : -1, y: s ? Math.round(o.y + s.barY) : -1,
                w: s ? Math.round(s.barW) : 0, h: s ? Math.round(s.barH) : 0, place: s && s.menuPlace ? s.menuPlace.place : "", top: s ? s.menuTop : false})
        }
        function openSim(id: string): bool { return mm.open(ids[id] || id, {origin: "editor", sim: true}) }
        function close(id: string): void { mm.close(ids[id] || id) }
        function closeAll(): void { mm.closeAll(true) }
        function count(): int { return mm.instances.length }
        function showOutside(on: bool): void { outside.visible = on }
        // Rectángulo en pantalla del control de un menú que cambia `target`.
        function ctlRect(id: string, target: string): string {
            const s = msurf(ids[id] || id); if (!s) return ""
            const c = findAll(s.contentItem, x => x.pendKey !== undefined && x.c && (x.c.target === target || (target === "@submenu" && x.el && x.el.spec && x.el.spec.actions && x.el.spec.actions.left && x.el.spec.actions.left.do === "menu:open")))[0]
            return c ? rectJson(s.itemScreenRect(c)) : ""
        }
        function ctlState(id: string, target: string): string {
            const s = msurf(ids[id] || id); if (!s) return ""
            const c = findAll(s.contentItem, x => x.pendKey !== undefined && x.c && x.c.target === target)[0]
            return c ? c.state_ || "normal" : ""
        }
        function simValue(src: string, key: string): string { return String(sim.state[src] ? sim.state[src][key] : "") }
        function simReset(id: string): void { sim.reset(id) }
        function simLog(): string { return sim.log.slice(-6).join(" | ") }
        // Demostraciones: se crean como menús de esta instancia y se abren SIMULADAS.
        function demoNames(): string { return JSON.stringify(MenuDemos.demos().map(d => d.name)) }
        function demo(i: int): string {
            const d = MenuDemos.demos()[i]; if (!d) return ""
            const id = bars.createMenu(d.name); const doc = E.copy(d.menu); doc.id = id
            if (!bars.replaceBar(id, doc, "")) return "error: " + bars.error
            mm.open(id, {origin: "editor", sim: true})
            return id
        }
        function removeMenu(id: string): void { bars.removeBar(id) }
        function frames(): string { return JSON.stringify({frames: engine.frames, running: engine.running, notes: mm.lastNote}) }
        function collect(): void { gc() }
        function legacy(): string {
            const made = []
            for (const p of ["traditional", "capsules", "floating", "side"]) { const b = bars.createBar(p, "Clásica " + p); bars.setPath(b, "reserve", false); bars.setPath(b, "stacking", "top"); made.push(b) }
            return JSON.stringify(made)
        }
        function clear(): void { mm.closeAll(true); bars.editWorking(list => list.splice(0, list.length)) }
        function dropUndo(): void { if (bars.clearHistory) bars.clearHistory() }
    }
}
