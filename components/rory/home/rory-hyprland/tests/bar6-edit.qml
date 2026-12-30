pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import "BarEngine.js" as E
import "BarModules.js" as M

// Rory Bar Studio fase 6 · «Editar en el escritorio» REAL (barras y menús) en la
// sesión Wayland, con una instancia AISLADA (catálogo y datos temporales). El
// arrastre lo hace un ratón virtual (uinput). Los controles del menú usan
// servicios SIMULADOS y, mientras se edita, no ejecutan nada.
ShellRoot {
    id: root
    QtObject {
        id: links
        readonly property bool ready: true
        function taskbarProfile(url) { return "global" }
        function setTaskbarProfile(u, i) { return true }
    }
    QtObject { id: wallpaper; property string activeWallpaper: "file:///tmp/rory-bar6-edit.png"; property var spectrum: [] }
    QtObject { id: studio; property string page: "taskbars"; property string barsTarget: "modular"; property var roryCrimsonInputs: null; property var notificationOptions: null }
    SystemState { id: services }
    CrimsonCoordinator { id: crimson; services: services }
    WindowCoverage { id: coverage }
    RoryAssistantLink { id: rory; active: false }
    RoryNotificationSource { id: notes; enabledReceiver: false; rory: rory }
    TaskbarStore { id: bars; storagePath: "file://" + Quickshell.shellPath(".taskbars.ini"); associations: links; wallpaperSettings: wallpaper; crimson: crimson; studio: studio
        services: services; notifications: notes }
    TaskbarHost { store: bars; studio: studio; services: services; coverage: coverage }
    readonly property var mm: bars.menuManager
    property var ids: ({})
    function shapeLayer(name, x, y) {
        const l = E.layer("shape", {name: name, x: x, y: y, width: 44, height: 22})
        l.appearance.fill.color = "#e0274f"
        return l
    }
    function layerOf(docId, lid) { let out = null; E.walkLayers(bars.docOf(docId), l => { if (l.id === lid) out = l }); return out }
    function rectJson(r) { return JSON.stringify({x: Math.round(r.x), y: Math.round(r.y), w: Math.round(r.width), h: Math.round(r.height)}) }
    IpcHandler {
        target: "bar6edit"
        function setup(): string {
            const b = bars.createBar("floating", "Barra editable")
            bars.setPath(b, "reserve", false); bars.setPath(b, "stacking", "top")
            const lay = shapeLayer("Rombo de prueba", 40, 10)
            bars.editWorking(list => { list.find(x => x.id === b).layers.push(lay) })
            const m = bars.createMenu("Menú editable")
            const d = E.menuDoc("Menú editable"); d.id = m
            d.children = [E.container("start", {name: "Controles", orientation: "vertical", align: "start", spacing: 8, padding: 0, children: [M.make("ctl-wifi"), M.make("ctl-volume")]})]
            d.layers.push(shapeLayer("Marca del menú", 196, 60))
            bars.replaceBar(m, d, "")
            ids = {bar: b, layer: lay.id, menu: m, mlayer: bars.docOf(m).layers[2].id}
            return JSON.stringify(ids)
        }
        // Editar en el escritorio: barra (modular) o menú.
        function editBar(on: bool): void { studio.barsTarget = "modular"; bars.select(ids.bar, on ? [ids.layer] : []); bars.dragging = on }
        function editMenu(on: bool): void { studio.barsTarget = "menus"; bars.select(ids.menu, on ? [ids.mlayer] : []); bars.dragging = on }
        function editing(): string {
            const s = bars.surfaces.find(x => x.barId === ids.bar), ms = mm.surfaces[ids.menu]
            return JSON.stringify({bar: !!s && s.editing, menu: !!ms && ms.editing, menuOpen: !!mm.instance(ids.menu)})
        }
        // Rectángulo en pantalla de una capa (sin rotación): barra o menú.
        function layerRect(which: string): string {
            const isMenu = which === "menu"
            const s = isMenu ? mm.surfaces[ids.menu] : bars.surfaces.find(x => x.barId === ids.bar)
            if (!s) return ""
            const l = layerOf(isMenu ? ids.menu : ids.bar, isMenu ? ids.mlayer : ids.layer)
            const r = s.screenBarRect()
            return JSON.stringify({x: Math.round(r.x + l.x), y: Math.round(r.y + l.y), w: Math.round(l.width), h: Math.round(l.height), lx: l.x, ly: l.y})
        }
        function layerGeo(which: string): string { const l = layerOf(which === "menu" ? ids.menu : ids.bar, which === "menu" ? ids.mlayer : ids.layer); return JSON.stringify({x: l.x, y: l.y, w: l.width, h: l.height}) }
        function ctlRect(): string {
            const s = mm.surfaces[ids.menu]; if (!s) return ""
            const find = (it) => { if (!it) return null; if (it.pendKey !== undefined && it.c && it.c.target === "wifi.enabled") return it; for (const c of it.children ?? []) { const f = find(c); if (f) return f } return null }
            let n = 0; const count = it => { if (!it) return; if (it.pendKey !== undefined) n++; for (const c of it.children ?? []) count(c) }
            const c = find(s.contentItem)
            if (!c) { count(s.contentItem); return "" + n }
            return rectJson(s.itemScreenRect(c))
        }
        function selection(): string { return JSON.stringify(bars.selection) + " " + bars.selected }
        function pending(): int { return bars.dataHub.pendingRevision + bars.menuSim.revision }
        function undo(): void { bars.undo() }
        function clear(): void { bars.dragging = false; mm.closeAll(true); bars.editWorking(l => l.splice(0, l.length)) }
    }
}
