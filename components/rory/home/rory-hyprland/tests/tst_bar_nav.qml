pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import "BarEngine.js" as E
import "BarDock.js" as Dock
import "BarDemos.js" as Demos
import "BarFxDemos.js" as FxDemos
import "BarModules.js" as M
import "edit"

// Rory Bar Studio · menú lateral, selector, dock y apertura automática; basado en tst_mainbar:
// copia temporal. RORY_TEST_TASKBARS = copia del .taskbars.ini real (migración con
// los datos del usuario, sin tocarlos). Comprueba: migración idéntica, una barra
// principal por perfil, interruptor, motor original/modular, edición → modular,
// deshacer, restaurar, sustituir por barra modular, perfiles, exportación portátil,
// partes nativas (servicios compartidos), edición común (EditBus) y seguridad.
ShellRoot {
    id: tests
    readonly property string first: "file:///tmp/rory-mainbar-first.png"
    property int checks: 0
    function check(value, message) { checks++; if (!value) throw new Error(message) }
    function fails(fn) { try { fn(); return false } catch (e) { return true } }
    function findAll(item, pred, out) {
        out = out || []
        if (!item) return out
        if (pred(item)) out.push(item)
        for (const child of item.children ?? []) findAll(child, pred, out)
        return out
    }
    function surfaceOf(id) { return bars.surfaces.find(s => s.barId === id) }
    function partsIn(surface) { return findAll(surface.contentItem, x => typeof x.objectName === "string" && x.objectName.indexOf("roryPart-") === 0) }
    ClockSettings { id: clock; storagePath: "file://" + Quickshell.shellPath(".clock-settings.ini") }
    ClockProfileManager { id: clocks; settings: clock }
    WallpaperSettings { id: wallpaper; externalWallpaper: true; observedWallpaper: tests.first }
    VisualizerHistory { id: history; settings: wallpaper }
    StudioProfileManager { id: audio; settings: wallpaper; controller: history; associationManager: links }
    StudioAssociations { id: links; storagePath: "file://" + Quickshell.shellPath(".studio-associations.ini"); clockManager: clocks; audioManager: audio; wallpaperSettings: wallpaper }
    StudioController { id: studioCtl; storagePath: "file://" + Quickshell.shellPath(".studio-settings.ini"); clockSettings: clock; wallpaperSettings: wallpaper; clockManager: clocks; audioManager: audio }
    CrimsonCoordinator { id: crimson; services: services }
    SystemState { id: services }
    WindowCoverage { id: coverage }
    RoryNotificationSource { id: notes; enabledReceiver: false }
    TaskbarStore { id: bars; storagePath: "file://" + Quickshell.shellPath(".taskbars.ini"); associations: links; wallpaperSettings: wallpaper; crimson: crimson; studio: studioCtl
        services: services; notifications: notes }
    TaskbarHost { store: bars; studio: studioCtl; services: services; coverage: coverage }
    Binding { target: EditBus; property: "studio"; value: studioCtl }
    Binding { target: EditBus; property: "store"; value: studioCtl.editStore }
    Binding { target: EditBus; property: "barStore"; value: bars }
    readonly property var pm: bars.profileManager
    FloatingWindow {
        id: editorWindow
        implicitWidth: 760; implicitHeight: 900
        visible: true
        color: "#1d1419"
        BarStudioNav { id: nav; x: 8; y: 8; width: implicitWidth; height: 860; editor: editorLoader.item }
        BarTargetPicker { id: picker; x: 200; y: 8; width: 540; studio: studioCtl; store: bars }
        Loader {
            id: editorLoader
            x: 200; y: 56; width: 540
            active: false
            sourceComponent: BarsEditor { width: 540; studio: studioCtl; store: bars; associations: links }
        }
    }
    readonly property var ed: editorLoader.item
    property var steps: []
    property var s: ({})
    function fileText(path) {
        const f = Qt.createQmlObject('import Quickshell.Io; FileView { blockLoading: true }', tests)
        f.path = path
        const t = f.text()
        f.destroy()
        return t
    }
    function navItems() {
        const out = []
        for (const sec of ed.navSections) for (const i of sec.items) out.push(Object.assign({section: sec.id}, i))
        return out
    }
    function inner(name) { return findAll(ed, x => x.objectName === name)[0] ?? null }
    function visibleNamed(name) { const x = inner(name); if (!x) return false; for (let p = x; p && p !== ed; p = p.parent) if (!p.visible) return false; return true }
    function plan() {
        steps.push(() => { editorLoader.active = true; return 400 })
        steps.push(() => {
            s.layouts = JSON.stringify(bars.document.layouts)
            s.working = JSON.stringify(bars.document.working)
            check(!!ed, "editor loaded")
            check(JSON.stringify(ed.navSections.map(x => x.title)) === JSON.stringify(["Estructura", "Transformación", "Apariencia", "Capas", "Interacción", "Animaciones", "Perfiles"]), "seven sections")
            return 100
        })
        // Cada categoría existente se alcanza desde el menú lateral, en los tres destinos.
        for (const target of ["rory", "modular", "menus"]) {
            steps.push(() => { studioCtl.barsTarget = target; return 150 })
            steps.push(() => {
                const items = navItems()
                for (const c of ed.categories) check(items.some(i => i.id === c.id && (!i.target || i.target === ed.targetKey)), target + ": category " + c.id + " reachable from the sidebar")
                s.items = items
                return 50
            })
            steps.push(() => {
                for (const i of s.items) {
                    studioCtl.barsTarget = target
                    ed.navigate(i)
                    check(ed.shownCategory === i.id, target + ": navigate " + i.id + " shows " + ed.shownCategory)
                    if (i.target) check(ed.targetKey === i.target, "navigate " + i.id + " switches to " + i.target)
                    check(ed.sectionOf(i.id) === i.section, "section of " + i.id)
                }
                studioCtl.barsTarget = target
                return 150
            })
        }
        // Detección del dock.
        steps.push(() => {
            check(Dock.isDockBar(E.fromPreset("dock", "Dock")), "preset dock is a dock")
            check(!Dock.isDockBar(E.fromPreset("traditional", "Barra")), "traditional bar is not a dock")
            check(Dock.isDockBar(Demos.list.find(d => d.id === "dock").build({})[0]), "demo floating dock")
            check(Dock.isDockBar(FxDemos.list.find(d => d.id === "fx-dock").build()[0]), "fx demo dock")
            const b = E.fromPreset("empty", "Vacía"); b.children[0].children.push(M.make("dock"))
            check(Dock.isDockBar(b) && Dock.mainNode(b).type === "widget", "bar with the dock module")
            const o = E.fromPreset("empty", "Vacía"); o.children[0].children.push(M.make("open-apps"))
            check(!Dock.isDockBar(o), "open apps list alone is not a dock")
            check(!Dock.isDockBar(bars.mainBar), "main bar is not a dock")
            check(!!Dock.magnifyTarget(E.fromPreset("dock", "Dock")), "dock magnify target")
            return 50
        })
        // Panel del dock: crear desde el ejemplo y editar con las herramientas de siempre.
        steps.push(() => {
            s.undo = bars.undoStack.length
            ed.navigate({id: "dock", target: "modular"})
            check(studioCtl.barsTarget === "modular" && ed.shownCategory === "dock", "dock entry opens the modular dock view")
            s.docks = Dock.docks(bars.bars).length
            check(visibleNamed("dockCreate"), "create dock button visible")
            inner("dockCreate").clicked()
            return 300
        })
        steps.push(() => {
            check(Dock.docks(bars.bars).length === s.docks + 1, "dock created")
            s.dock = bars.bar
            check(Dock.isDockBar(bars.bar) && !!bars.node && Dock.inDock(bars.bar, bars.node.id), "new dock selected with its module")
            check(visibleNamed("dockTools"), "dock tools shown")
            check(visibleNamed("dockModuleOptions"), "options of the dock windows module shown in place")
            check(bars.drawnBars.some(b => b.id === s.dock.id), "dock drawn by the modular engine")
            const c2 = findAll(picker, x => x.objectName === "barTargetCombo")[0]
            check(c2.displayText.indexOf("Dock · ") === 0, "combo follows the new dock: " + c2.displayText)
            const id = bars.addWidget("dock")
            check(id !== "", "dock module added")
            bars.select(s.dock.id, [id])
            return 300
        })
        steps.push(() => {
            check(ed.shownCategory === "dock", "still in dock view")
            check(visibleNamed("barModuleWidget"), "module editor shown for the dock module inside the dock view")
            inner("dockTransform").clicked()
            return 200
        })
        steps.push(() => {
            check(ed.shownCategory === "transform" && !bars.node && bars.bar.id === s.dock.id, "dock position opens Transformación with the dock bar")
            ed.navigate({id: "dock", target: "modular"})
            inner("dockMagnify").clicked()
            return 200
        })
        steps.push(() => {
            check(ed.shownCategory === "fx-behaviors" && !!bars.node, "dock magnify opens Comportamientos on the dock list/container")
            return 50
        })
        // Selección sobre el escritorio: abre las propiedades del elemento.
        steps.push(() => {
            ed.navigate({id: "bars", target: "modular"})
            const n = Dock.mainNode(bars.docOf(s.dock.id))
            bars.select(s.dock.id, [n.id])
            EditBus.selected("bars", [n.id])
            return 300
        })
        steps.push(() => {
            check(ed.shownCategory === "dock", "desktop selection of the dock opens the dock view: " + ed.shownCategory)
            ed.navigate({id: "appearance"})
            const n = Dock.mainNode(bars.docOf(s.dock.id))
            bars.select(s.dock.id, [n.id]); EditBus.selected("bars", [n.id])
            return 300
        })
        steps.push(() => {
            check(ed.shownCategory === "appearance", "property category kept on desktop selection")
            ed.navigate({id: "main", target: "rory"})
            const part = bars.mainBar.children[0].children[0]
            bars.select(bars.mainBar.id, [part.id]); EditBus.selected("mainbar", [part.id])
            return 300
        })
        steps.push(() => {
            // La barra principal (y sus partes) abre sus Propiedades del dock.
            check(ed.targetKey === "rory" && ed.shownCategory === "maindock", "main bar part opens Propiedades del dock: " + ed.shownCategory)
            ed.navigate({id: "profiles"})
            bars.select(bars.mainBar.id, []); EditBus.selected("mainbar", [])
            return 300
        })
        steps.push(() => {
            check(ed.shownCategory === "maindock", "main bar selection from Perfiles opens Propiedades del dock: " + ed.shownCategory)
            return 50
        })
        // Selector de barra.
        steps.push(() => {
            const i = picker.entries.findIndex(e => e.id === s.dock.id)
            check(i >= 0 && picker.entries[i].label.indexOf("Dock · ") === 0, "picker lists the dock")
            check(picker.entries[0].target === "rory", "picker starts with the main bar")
            picker.pick(i)
            return 100
        })
        steps.push(() => {
            const combo = findAll(picker, x => x.objectName === "barTargetCombo")[0]
            check(studioCtl.barsTarget === "modular" && bars.bar.id === s.dock.id && picker.currentIndex === picker.entries.findIndex(e => e.id === s.dock.id), "picker selects the dock")
            check(combo.currentIndex === picker.currentIndex && combo.displayText.indexOf("Dock · ") === 0, "combo shows the dock: " + combo.displayText)
            picker.pick(0)
            return 100
        })
        steps.push(() => { check(studioCtl.barsTarget === "rory" && picker.currentIndex === 0, "picker back to the main bar"); return 50 })
        // Persistencia: última categoría por destino y menú plegado.
        steps.push(() => {
            studioCtl.barsTarget = "modular"; ed.navigate({id: "fx-zones"})
            ed.navCollapsed = true
            return 200
        })
        steps.push(() => {
            check(nav.collapsed && nav.implicitWidth < 60, "sidebar collapses")
            return 1500
        })
        steps.push(() => {
            const t = fileText(Quickshell.shellPath(".studio-settings.ini"))
            check(t.indexOf("[RoryBarStudioNav]") >= 0 && t.indexOf("fx-zones") >= 0 && /collapsed=true/.test(t), "navigation saved in .studio-settings.ini")
            editorLoader.active = false
            return 100
        })
        steps.push(() => { console.log("BARNAV_RELOAD"); editorLoader.active = true; return 300 })
        steps.push(() => {
            check(ed.shownCategory === "fx-zones" && ed.navCollapsed, "last category and collapsed state restored: " + ed.shownCategory)
            ed.navCollapsed = false
            return 100
        })
        // Deshacer todo: el documento vuelve a ser idéntico; los perfiles nunca cambiaron.
        steps.push(() => {
            let guard = 50
            while (bars.undoStack.length > s.undo && guard-- > 0) bars.undo()
            return 400
        })
        steps.push(() => {
            check(JSON.stringify(bars.document.working) === s.working, "working composition identical after undo")
            check(JSON.stringify(bars.document.layouts) === s.layouts, "profiles never changed")
            return 50
        })
    }
    Timer {
        id: runner
        interval: 400; running: true
        property int index: -1
        onTriggered: {
            try {
                if (index < 0) { tests.plan(); index = 0 }
                if (index >= tests.steps.length) {
                    console.log("BARNAV_TEST_PASS (" + tests.checks + " comprobaciones)")
                    running = false; Qt.quit(); return
                }
                const wait = tests.steps[index++]()
                interval = Math.max(10, wait || 50)
                restart()
            } catch (e) { console.log("BARNAV_TEST_FAIL " + e.message + "\n" + e.stack); running = false; Qt.quit() }
        }
    }
}
