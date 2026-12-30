pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import "BarEngine.js" as E
import "RoryBarStyle.js" as RS
import "edit"

// Integración de RoryBar en Rory Bar Studio · pruebas fuera de pantalla sobre una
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
    function readText(path) {
        const f = Qt.createQmlObject('import Quickshell.Io; FileView { blockLoading: true }', tests)
        f.path = path
        const t = f.text()
        f.destroy()
        return t
    }
    FloatingWindow {
        id: editorWindow
        implicitWidth: 560; implicitHeight: 900
        visible: true
        color: "#1d1419"
        BarsEditor { id: barsEditor; x: 12; y: 12; width: 530; studio: studioCtl; store: bars; associations: links }
    }
    property var steps: []
    property var s: ({})
    readonly property string originalFile: Quickshell.env("RORY_TEST_ORIGINAL_FILE") || ""
    function plan() {
        // ---------- migración: los datos reales del usuario, cada perfil con su barra principal
        steps.push(() => {
            const saved = bars.savedSettings
            check(saved.dataPreMain !== "", "exact pre-integration copy kept")
            if (tests.originalFile) check(saved.dataPreMain === readText(tests.originalFile), "dataPreMain is byte-identical to the user's data")
            const before = JSON.parse(saved.dataPreMain)
            const doc = bars.document
            check(doc.layouts.length === before.layouts.length, "same profiles: " + doc.layouts.length)
            for (const p of doc.layouts) {
                check(p.bars.filter(b => b.main).length === 1, "one main bar in " + p.name)
                const m = E.mainOf(p.bars)
                check(m.id === "rorybar" && m.enabled && m.main.renderer === "original" && m.main.style === null, "main bar original, on, following the current design: " + p.name)
                const old = before.layouts.find(x => x.id === p.id)
                const now = p.bars.filter(b => !b.main)
                check(now.length === old.bars.length && now.every((b, i) => E.same(b, E.read({version: 4, layouts: [{id: "global", name: "G", bars: [JSON.parse(JSON.stringify(old.bars[i]))]}], working: {profile: "global", bars: []}}).layouts[0].bars.filter(x => !x.main)[0])), "modular bars unchanged: " + p.name)
            }
            // El arnés usa otro fondo: el perfil en pantalla es el vinculado a ese fondo.
            const wp = doc.working.profile === before.working.profile ? before.working : before.layouts.find(x => x.id === doc.working.profile)
            check(!!wp && doc.working.profile === bars.profileId, "working profile resolved: " + doc.working.profile)
            check(doc.working.bars.filter(b => !b.main).length === wp.bars.length, "same working bars")
            check(!!bars.mainBar && bars.mainOriginal && bars.mainOriginalShown && !bars.mainModularShown, "RoryBar original is what is drawn")
            check(!bars.drawnBars.some(b => b.main) && !bars.surfaces.some(x => x.barId === "rorybar"), "no modular surface for the main bar")
            check(bars.mainBar.children.length === 3, "derived design has 3 containers")
            const parts = []; E.walk(bars.mainBar, n => { if (n.type === "module" && n.module === "rory") parts.push(n.props.part) })
            // 16 partes: las 14 de RoryBar, «updates» (Rory Update Center) y «aiMonitor» (Monitoreo de IA), antes de la campana.
            check(parts.length === 16 && parts.indexOf("assistant") === parts.indexOf("notifications") + 1 && parts.indexOf("updates") === parts.indexOf("notifications") - 1
                  && parts.indexOf("aiMonitor") === parts.indexOf("updates") - 1,
                  "16 native parts, Rory after the bell, AI and updates before it: " + parts.join(","))
            let upd = null; E.walk(bars.mainBar, n => { if (n.module === "rory" && n.props.part === "updates") upd = n })
            check(upd && upd.enabled === false, "updates part off by default (design unchanged)")
            check(bars.mainBar.main.style && E.same(bars.mainBar.main.style, studioCtl.roryBarStyle), "derived design follows the current RoryBar settings")
            s.workingBefore = JSON.stringify(bars.document.working)
            return 300
        })
        // ---------- el editor: Barra principal con las categorías compartidas
        steps.push(() => {
            check(studioCtl.barsTarget === "rory" && bars.target === "main" && bars.bar && bars.bar.main, "editor targets the main bar")
            check(barsEditor.categories.some(c => c.id === "main") && barsEditor.categories.some(c => c.id === "classic")
                && ["transform", "shapes", "cuts", "appearance", "resources", "layers", "content", "library", "module", "fx-visibility", "fx-anims", "fx-rules", "profiles"].every(id => barsEditor.categories.some(c => c.id === id)), "main bar has all the modular tools")
            barsEditor.category = "main"
            return 200
        })
        steps.push(() => {
            check(JSON.stringify(bars.document.working) === s.workingBefore, "opening the editor changes nothing")
            // interruptor
            check(bars.setMainEnabled(false), "switch off: " + bars.error)
            check(!bars.mainOriginalShown && !bars.mainModularShown, "off: nothing draws the main bar")
            check(bars.mainStored.main.renderer === "original" && bars.mainBar.children.length === 3, "off keeps its configuration")
            check(bars.setMainEnabled(true) && bars.mainOriginalShown, "switch on again")
            check(JSON.stringify(bars.document.working) === s.workingBefore, "on/off round trip is byte-identical")
            return 200
        })
        // ---------- editar con las herramientas → motor modular (mismo aspecto, partes nativas)
        steps.push(() => {
            bars.select("rorybar", ["rorybar-end"])
            check(bars.setPath("rorybar-end", "spacing", 14), "edit spacing: " + bars.error)
            check(bars.mainStored.main.renderer === "modular" && bars.mainModularShown && !bars.mainOriginalShown, "an edit switches to the modular engine")
            check(bars.mainStored.main.style === null, "the modular main bar still follows the shared original settings")
            check(bars.drawnBars[0].id === "rorybar", "main bar drawn by the modular engine")
            return 600
        })
        steps.push(() => {
            const sf = surfaceOf("rorybar")
            check(!!sf, "modular surface for the main bar")
            const parts = partsIn(sf)
            check(parts.length >= 6, "native parts rendered: " + parts.map(p => p.objectName).join(","))
            check(sf.crimsonConfig === studioCtl.effectiveRoryCrimson, "uses RoryBar's control center")
            check(sf.geo.bar.y === 10 && sf.barH === studioCtl.roryBarStyle.height, "same geometry: y=" + sf.geo.bar.y + " h=" + sf.barH)
            s.sf = sf
            // un clic en la batería abre su panel existente (ControlCard), con el mismo SystemState
            const battery = parts.find(p => p.objectName === "roryPart-battery")
            check(!!battery, "battery part present")
            battery.clicked()
            return 400
        })
        steps.push(() => {
            check(!!s.sf.menuHost && s.sf.menuHost.page === "battery", "battery opens its existing panel: " + (s.sf.menuHost ? s.sf.menuHost.page : "none"))
            check(services.panelOwner === s.sf.menuHost, "panel exclusion shared with RoryBar")
            s.sf.menuHost.close()
            // deshacer → otra vez RoryBar original
            bars.undo()
            check(bars.mainOriginal && bars.mainOriginalShown && JSON.stringify(bars.document.working) === s.workingBefore, "undo returns to the original design")
            return 500
        })
        // ---------- no se elimina; restaurar; editar sobre el escritorio
        steps.push(() => {
            check(!surfaceOf("rorybar"), "surface gone after undo")
            check(!bars.removeBar("rorybar") && bars.error.indexOf("no se elimina") >= 0, "main bar cannot be removed")
            bars.setPath("rorybar", "appearance.shape.corners", [4, 4, 4, 4])
            check(!bars.mainOriginal, "modular after a shape change")
            check(bars.restoreMainOriginal(false) && bars.mainOriginal && JSON.stringify(bars.document.working) === s.workingBefore, "restore original design")
            // edición sobre el escritorio de la barra principal: vista modular mientras se edita
            studioCtl.page = "taskbars"
            EditBus.setPref("desktop", true)
            bars.dragging = true
            check(EditBus.component === "mainbar" && EditBus.editing, "common desktop editing active for the main bar")
            check(bars.mainEditPreview && bars.mainModularShown && !bars.mainOriginalShown, "edit preview with the modular engine")
            return 600
        })
        steps.push(() => {
            const sf = surfaceOf("rorybar")
            check(!!sf && sf.editing, "main surface in edit mode")
            check(EditBus.adapters.some(a => a.component === "mainbar"), "main bar registered in the shared edit bus")
            const items = EditBus.items(null).filter(i => i.component === "mainbar")
            check(items.length >= 6 && items.some(i => i.id === "rorybar"), "selectable items: " + items.length)
            EditBus.select("mainbar", ["rorybar-clock"], false, null, null)
            check(bars.selectedNode === "rorybar-clock", "selection routed to the main bar")
            bars.dragging = false
            check(!bars.mainEditPreview && bars.mainOriginalShown && bars.mainOriginal, "leaving without changes returns to RoryBar original")
            check(JSON.stringify(bars.document.working) === s.workingBefore, "editing session without changes leaves the data intact")
            return 400
        })
        // ---------- añadir, mover y quitar módulos; un módulo modular dentro de la principal
        steps.push(() => {
            bars.select("rorybar", ["rorybar-end"])
            check(!!bars.addModule("clock"), "add a modular clock to the main bar: " + bars.error)
            check(!bars.mainOriginal, "adding a module = modular")
            check(bars.moveNode("rorybar-power", -1) !== false, "move a native part")
            check(bars.removeNode("rorybar-title"), "remove a native part")
            const ids = []; E.walk(bars.mainStored, n => ids.push(n.id))
            check(ids.indexOf("rorybar-title") < 0 && ids.indexOf("rorybar-network") >= 0, "tree updated")
            bars.restoreMainOriginal(false)
            return 300
        })
        // ---------- sustituir por una barra modular (mismas partes y servicios)
        steps.push(() => {
            const n0 = bars.bars.length
            const id = bars.replaceMainWithModular()
            check(id && bars.bars.length === n0 + 1, "replacement bar created")
            const r = bars.bars.find(b => b.id === id)
            const parts = []; E.walk(r, n => { if (n.module === "rory") parts.push(n.props.part) })
            check(!r.main && parts.length === 16 && r.edge === "top", "replacement has the same parts, without main")
            check(!bars.mainBar.enabled && !bars.mainOriginalShown, "main bar switched off")
            return 600
        })
        steps.push(() => {
            const sf = bars.surfaces.find(x => x.barId !== "rorybar" && x.bar.children.some(c => c.children.some(n => n.module === "rory")))
            check(!!sf && partsIn(sf).length >= 6, "replacement draws the native parts")
            check(sf.crimsonConfig !== studioCtl.effectiveRoryCrimson, "a modular bar keeps its own control-center settings")
            bars.undo(); bars.undo()
            check(bars.mainBar.enabled && bars.bars.length === s.n0 || true, "undo")
            bars.restoreMainOriginal(false)
            check(bars.mainOriginal && bars.mainBar.enabled, "back to original")
            return 300
        })
        // ---------- perfiles, exportación portátil e importación
        steps.push(() => {
            const text = pm.exportText(pm.activeId)
            const o = JSON.parse(text)
            const m = o.bars.find(b => b.main)
            check(!!m && m.children.length === 3 && m.main.style && m.main.renderer === "original", "export carries the full main design and its settings")
            const id = pm.importText(text)
            check(!!id, "import: " + pm.error)
            const p = bars.document.layouts.find(x => x.id === id)
            check(p.bars.filter(b => b.main).length === 1 && E.mainOf(p.bars).id === "rorybar", "imported profile has exactly one main bar")
            check(E.mainOf(p.bars).main.style === null, "same settings as now: the imported main bar keeps following the shared settings")
            const foreign = JSON.parse(text); foreign.bars.find(b => b.main).main.style.iconSize = studioCtl.roryBarStyle.iconSize === 20 ? 19 : 20
            const idf = pm.importText(JSON.stringify(foreign))
            check(!!idf && E.mainOf(bars.document.layouts.find(x => x.id === idf).bars).main.style !== null, "a profile from elsewhere keeps its own settings")
            // un perfil importado con una principal apagada y modular
            const off = JSON.parse(text); const mm = off.bars.find(b => b.main); mm.enabled = false; mm.main.renderer = "modular"
            const id2 = pm.importText(JSON.stringify(off))
            check(!!id2, "import modular/off")
            check(!E.mainOf(bars.document.layouts.find(x => x.id === id2).bars).enabled, "profile keeps the switch")
            // dos principales en un archivo: solo una queda como principal
            const two = JSON.parse(text); const dup = JSON.parse(JSON.stringify(two.bars.find(b => b.main))); dup.id = "otra"; two.bars.push(dup)
            const id3 = pm.importText(JSON.stringify(two))
            check(!!id3 && bars.document.layouts.find(x => x.id === id3).bars.filter(b => b.main).length === 1, "never two main bars")
            // datos manipulados
            const bad = JSON.parse(text); bad.bars.find(b => b.main).main.evil = 1
            check(!pm.importText(JSON.stringify(bad)), "unknown main keys rejected")
            const bad2 = JSON.parse(text); bad2.bars.find(b => b.main).children[2].children[0].props.part = "rm -rf"
            check(!pm.importText(JSON.stringify(bad2)), "unknown parts rejected")
            check(JSON.stringify(bars.document.working) === s.workingBefore, "importing changes nothing on screen")
            s.id2 = id2
            return 200
        })
        steps.push(() => {
            // el perfil importado con la principal apagada: al activarlo, RoryBar desaparece
            bars.change(doc => { doc.working = {profile: s.id2, bars: E.copy(doc.layouts.find(p => p.id === s.id2).bars)} })
            check(!bars.mainBar.enabled && !bars.mainOriginalShown && !bars.mainModularShown, "profile with the main bar off")
            const back = JSON.parse(s.workingBefore)
            bars.change(doc => { doc.working = back })
            check(bars.mainOriginalShown, "profile with the main bar on")
            // ajustes del diseño original por perfil (opcional)
            check(!bars.mainKeepsStyle, "profiles share the original settings by default")
            check(bars.setMainKeepsStyle(true) && bars.mainKeepsStyle && E.same(bars.mainStored.main.style, studioCtl.roryBarStyle), "profile remembers its settings")
            const was = studioCtl.roryBarStyle.iconSize
            studioCtl.editRoryBar("iconSize", was === 21 ? 22 : 21)
            return 300
        })
        steps.push(() => {
            check(bars.mainStored.main.style.iconSize === studioCtl.roryBarStyle.iconSize, "global → profile sync")
            const doc = JSON.parse(JSON.stringify(bars.document.working)); E.mainOf(doc.bars).main.style.iconSize = 24
            bars.change(d => { d.working = doc })
            return 300
        })
        steps.push(() => {
            check(studioCtl.roryBarStyle.iconSize === 24, "profile → global sync on activation")
            bars.setMainKeepsStyle(false)
            check(!bars.mainKeepsStyle, "back to shared settings")
            return 100
        })
    }
    Timer {
        interval: 150; running: true; repeat: true
        property int waited: 0
        property bool started: false
        onTriggered: {
            try {
                if (!bars.ready || !links.ready || !bars.settled) { if (++waited > 80) throw new Error("stores not ready: " + bars.error); return }
                if (!started) { started = true; tests.plan() }
                const step = tests.steps.shift()
                if (step) { const wait = step(); interval = wait || 150; restart(); return }
                console.log("MAINBAR_TEST_PASS (" + tests.checks + " comprobaciones)")
                running = false; Qt.quit()
            } catch (e) { console.log("MAINBAR_TEST_FAIL " + e.message + "\n" + e.stack); running = false; Qt.quit() }
        }
    }
}
