pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "BarEngine.js" as E
import "BarDesigns.js" as Designs

// Rory Bar Studio fase 6 · los 12 diseños preestablecidos en la sesión Wayland
// REAL, en una instancia AISLADA (catálogo, biblioteca y datos temporales).
// Menús con servicios SIMULADOS. Un fondo neutro propio (capa superior, sin
// entrada) tapa el escritorio mientras se captura, para que las miniaturas solo
// muestren el diseño. Solo IPC (qs ipc -p <dir>/shell.qml call bar6designs …).
ShellRoot {
    id: root
    QtObject {
        id: links
        readonly property bool ready: true
        function taskbarProfile(url) { return "global" }
        function setTaskbarProfile(u, i) { return true }
    }
    QtObject { id: wallpaper; property string activeWallpaper: "file:///tmp/rory-bar6-designs.png"; property var spectrum: [] }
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
    readonly property var mm: bars.menuManager
    readonly property var engine: bars.fxEngine
    // Fondo neutro de captura: geometría oscura y una imagen de contraste a la derecha
    // (para ver transparencias y desenfoque). No recibe el puntero.
    PanelWindow {
        id: backdrop
        visible: false
        WlrLayershell.layer: WlrLayer.Overlay   // por encima de RoryBar; las barras de prueba se crean después
        WlrLayershell.namespace: "rory-bar6-backdrop"
        exclusionMode: ExclusionMode.Ignore
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"
        mask: Region {}
        Rectangle {
            anchors.fill: parent
            gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: root.light ? "#d9d4d8" : "#2b2530" } GradientStop { position: 1; color: root.light ? "#a9a3a8" : "#14101a" } }
        }
        Repeater {
            model: 14
            delegate: Rectangle {
                required property int index
                x: parent.width * .55 + index * 46; y: -100; width: 16; height: parent.height + 200
                rotation: 30; color: index % 3 === 0 ? "#c8102e" : "#ffffff"; opacity: index % 3 === 0 ? .35 : .08
            }
        }
    }
    property bool light: false
    property var ids: ({})
    property var res: ({})
    property bool resReady: false
    function findAll(item, pred, out) {
        out = out || []
        if (!item) return out
        if (pred(item)) out.push(item)
        for (const child of item.children ?? []) findAll(child, pred, out)
        return out
    }
    IpcHandler {
        target: "bar6designs"
        function catalog(): string { return JSON.stringify(Designs.catalog().map(d => d.id)) }
        function backdrop(on: bool, light: bool): void { root.light = light; backdrop.visible = on }
        // Recursos de «Creative Layers»: se importan a la biblioteca TEMPORAL de esta instancia.
        function prepare(): void {
            const dir = Qt.resolvedUrl("assets/bar-studio-demo").toString().replace("file://", "")
            const files = Designs.resourceFiles
            bars.library.importFiles(Object.keys(files).map(k => dir + "/" + files[k]), (ok, map) => {
                const r = {}
                for (const k in files) r[k] = map[dir + "/" + files[k]] || ""
                root.res = r; root.resReady = true
            })
        }
        function ready(): bool { return root.resReady }
        function design(id: string): string {
            const d = Designs.design(id, root.res)
            if (!d) return "error"
            mm.closeAll(true)
            const list = d.bars.map(b => b.menu ? b : Object.assign(E.copy(b), {reserve: false, stacking: "top"}))
            bars.editWorking(l => l.splice(0, l.length, ...list))
            root.ids = {bars: list.filter(b => !b.menu).map(b => b.id), menus: list.filter(b => b.menu).map(b => b.id)}
            return JSON.stringify({bars: root.ids.bars.length, menus: root.ids.menus.length, error: bars.error})
        }
        // Rectángulo que cubre todas las barras visibles (pantalla).
        function rect(): string {
            let x0 = 1e9, y0 = 1e9, x1 = -1e9, y1 = -1e9
            for (const s of bars.surfaces) {
                if (s.menuMode || !s.visible) continue
                const r = s.screenBarRect()
                if (r.width < 1) continue
                x0 = Math.min(x0, r.x); y0 = Math.min(y0, r.y); x1 = Math.max(x1, r.x + r.width); y1 = Math.max(y1, r.y + r.height)
            }
            return x1 < x0 ? "" : JSON.stringify({x: Math.round(x0), y: Math.round(y0), w: Math.round(x1 - x0), h: Math.round(y1 - y0)})
        }
        function barRects(): string { return JSON.stringify(bars.surfaces.filter(s => !s.menuMode).map(s => { const r = s.screenBarRect(); return {name: s.bar.name, x: Math.round(r.x), y: Math.round(r.y), w: Math.round(r.width), h: Math.round(r.height), shown: s.visible} })) }
        function openMenu(i: int): string {
            const id = root.ids.menus[i]; if (!id) return ""
            mm.closeAll(true)
            mm.open(id, {origin: "editor", sim: true})
            return id
        }
        function menuRect(i: int): string {
            const s = mm.surfaces[root.ids.menus[i]]; if (!s) return ""
            const o = s.windowOrigin()
            return JSON.stringify({x: Math.round(o.x + s.barX), y: Math.round(o.y + s.barY), w: Math.round(s.barW), h: Math.round(s.barH), name: s.bar.name})
        }
        function closeMenus(): void { mm.closeAll(true) }
        function setState(i: int, st: string): void { const s = bars.surfaces.find(x => x.barId === root.ids.bars[i]); if (s && s.fxRun) s.fxRun.setManual(st) }
        // Para la captura: muestra las barras que se ocultan solas (reclamo «captura», se retira al limpiar).
        function forceShow(): void { for (const s of bars.surfaces) if (s.fxBar && !s.menuMode) s.fxBar.claimVisible("captura", true, 100, 0, "restore", false) }
        function diag(): string {
            const h = bars.dataHub
            return JSON.stringify({blurReady: bars.blurRuleReady, blurError: bars.blurError, anyBlur: bars.anyBlur,
                counts: h ? h.counts : null, sysmon: h ? h.sysmon : null, cpu: h && h.cpu ? h.cpu : null,
                shown: bars.surfaces.filter(s => !s.menuMode && s.fxBar).map(s => ({n: s.bar.name, shown: s.fxBar.fxShown, hidden: s.fxBar.hidden, mode: s.fxBar.mode}))})
        }
        function errors(): string { return bars.error + " | " + (engine ? engine.notes.join(" · ") : "") }
        function clear(): void { mm.closeAll(true); bars.editWorking(l => l.splice(0, l.length)) }
    }
}
