pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import "BarEngine.js" as E
import "BarFx.js" as F
import "BarModules.js" as M
import "BarData.js" as D
import "BarMenu.js" as Menu
import "BarMenuDemos.js" as MenuDemos

// Rory Bar Studio fase 5 · Rory Menu Studio: modelo y validación, colocación,
// calendario, controles con servicios SIMULADOS (nunca los reales), listas
// dinámicas, páginas, submenús, reglas, perfiles, biblioteca, demostraciones,
// editor real y consumo. Fuera de pantalla, sobre una copia temporal.
ShellRoot {
    id: tests
    readonly property string first: "file:///tmp/rory-bar5-first.png"
    property int checks: 0
    function check(value, message) { checks++; if (!value) throw new Error(message) }
    function near(a, b, tol) { return Math.abs(a - b) <= (tol === undefined ? .5 : tol) }
    function fails(fn) { try { fn(); return false } catch (e) { return true } }
    function findAll(item, pred, out) {
        out = out || []
        if (!item) return out
        if (pred(item)) out.push(item)
        for (const child of item.children ?? []) findAll(child, pred, out)
        return out
    }
    function byName(item, name) { return findAll(item, x => x.objectName === name)[0] ?? null }
    function surfaceOf(id) { return bars.surfaces.find(s => s.barId === id) }
    function menuSurface(id) { return bars.menuManager.surfaces[id] ?? null }
    function cpuTicks() { const f = statFile; f.reload(); const parts = f.text().split(") ")[1].split(" "); return Number(parts[11]) + Number(parts[12]) }
    function rss() { const f = statusFile; f.reload(); const m = /VmRSS:\s+(\d+)/.exec(f.text()); return m ? Number(m[1]) : 0 }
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
    FileView { id: statFile; path: "/proc/self/stat"; blockLoading: true }
    FileView { id: statusFile; path: "/proc/self/status"; blockLoading: true }
    FloatingWindow {
        id: editorWindow
        implicitWidth: 560; implicitHeight: 900
        visible: true
        color: "#1d1419"
        Flickable {
            anchors.fill: parent
            contentHeight: editorLoader.item ? editorLoader.item.implicitHeight + 40 : 0
            Loader {
                id: editorLoader
                x: 12; y: 12; width: 530
                sourceComponent: BarStudioEditor { width: 530; store: bars; studio: studioCtl; category: "bars"; onCategoryRequested: id => category = id }
            }
        }
    }
    readonly property var editor: editorLoader.item
    readonly property var engine: bars.fxEngine
    readonly property var mm: bars.menuManager
    readonly property var sim: bars.menuSim
    function out(name) { return Quickshell.env("RORY_TEST_OUT") + "/" + name + ".png" }
    function grab(item, name) { item.grabToImage(r => r.saveToFile(out(name))) }

    property var steps: []
    property var s: ({})
    Timer {
        interval: 150; running: true; repeat: true
        property int waited: 0
        property bool started: false
        onTriggered: {
            try {
                if (!bars.ready || !links.ready) { if (++waited > 60) throw new Error("stores not ready: " + bars.error); return }
                if (!started) { started = true; tests.plan() }
                const step = tests.steps.shift()
                if (step) { const wait = step(); interval = wait || 150; restart(); return }
                console.log("BAR5_TEST_PASS (" + tests.checks + " comprobaciones)")
                running = false; Qt.quit()
            } catch (e) { console.log("BAR5_TEST_FAIL " + e.message + "\n" + e.stack); running = false; Qt.quit() }
        }
    }
    // Un menú de prueba con un poco de todo.
    function sampleMenu(name) {
        const m = E.menuDoc(name || "Prueba")
        m.children = [
            E.container("start", {name: "Controles", orientation: "vertical", align: "start", spacing: 6, padding: 0, children: [M.make("ctl-wifi"), M.make("ctl-volume"), M.make("ctl-profiles")]}),
            E.container("start", {name: "Lista", orientation: "vertical", align: "start", spacing: 6, padding: 0, children: [M.make("dyn-wifi")]})
        ]
        return m
    }

    function plan() {
        steps.push(() => 1500)
        steps.push(() => { s.f0 = engine.frames; s.c0 = cpuTicks(); s.t0 = Date.now(); s.rss0 = rss(); return 2000 })
        steps.push(() => { console.log("BAR5_PERF idle-start frames=" + (engine.frames - s.f0) + " cpu_ticks=" + (cpuTicks() - s.c0) + " secs=" + ((Date.now() - s.t0) / 1000).toFixed(2) + " rss_kb=" + rss()); return 30 })
        // ---------- lógica pura
        steps.push(() => {
            check(!fails(() => Menu.normalizeMenu(Menu.menuDefaults())), "menu defaults valid")
            check(fails(() => Menu.normalizeMenu(Object.assign(Menu.menuDefaults(), {evil: 1}))), "unknown menu key rejected")
            check(fails(() => Menu.normalizeMenu(Object.assign(Menu.menuDefaults(), {start: "nope"}))), "missing start page rejected")
            const usable = {x: 0, y: 0, width: 1920, height: 1080}
            const m = Menu.menuDefaults()
            const below = Menu.place(m, {w: 300, h: 200}, {x: 900, y: 0, width: 40, height: 36}, null, usable, "center", {x: 0, y: 0})
            check(below.place === "below" && below.y === 36 + 8 && below.x === 920 - 150, "below, centered on trigger: " + JSON.stringify(below))
            const flip = Menu.place(m, {w: 300, h: 200}, {x: 900, y: 1044, width: 40, height: 36}, null, usable, "center", {x: 0, y: 0})
            check(flip.place === "above" && flip.y === 1044 - 8 - 200, "flips above near the bottom edge: " + JSON.stringify(flip))
            const edge = Menu.place(m, {w: 300, h: 200}, {x: 1900, y: 0, width: 20, height: 36}, null, usable, "center", {x: 0, y: 0})
            check(edge.x === 1920 - 300 - 6 && edge.clamped, "clamped inside the screen")
            const reserved = Menu.usableArea(1920, 1080, [0, 40, 0, 0])
            const top = Menu.place(Object.assign(Menu.menuDefaults(), {open: Object.assign(Menu.menuDefaults().open, {place: "screen-center"})}), {w: 300, h: 1200}, null, null, reserved, "center", {x: 0, y: 0})
            check(top.y >= 46, "never under a reserved bar: " + top.y)
            const big = Menu.fitSize({width: 320, height: 220, menu: m}, {w: 400, h: 3000}, reserved)
            check(big.h <= reserved.height - 12 && big.scroll, "too tall content scrolls inside the screen")
            // calendario: bisiestos, cambios de mes y de año, primer día
            check(Menu.daysIn(2024, 1) === 29 && Menu.daysIn(2023, 1) === 28 && Menu.daysIn(2000, 1) === 29 && Menu.daysIn(2100, 1) === 28, "leap years")
            check(Menu.monthOf(2026, 12).year === 2027 && Menu.monthOf(2026, 12).month === 0 && Menu.monthOf(2026, -1).year === 2025 && Menu.monthOf(2026, -1).month === 11, "month wraps years")
            const cells = Menu.monthCells(2026, 11, 1, new Date(2026, 11, 9), [0, 6])   // diciembre de 2026, lunes primero
            check(cells.length === 42 && cells[0].d === 30 && cells[0].other && cells[1].d === 1 && !cells[1].other, "Dec 2026 starts on Tuesday (Mon-first grid): " + cells[0].d + "/" + cells[1].d)
            check(cells.filter(c => c.today).length === 1 && cells.find(c => c.today).d === 9, "today marked once")
            check(cells.filter(c => !c.other).length === 31, "31 days in December")
            const sun = Menu.monthCells(2024, 1, 0, null, [0, 6])
            check(sun.filter(c => !c.other).length === 29 && sun[4].d === 1, "Feb 2024 (Sun-first) starts Thursday")
            check(Menu.weekdayLabels(1, "short")[0] === "Lu" && Menu.weekdayLabels(0, "letter")[0] === "D", "weekday labels")
            check(Menu.monthLabel(2026, 11, "long", "long") === "Diciembre 2026" && Menu.monthLabel(2026, 0, "short", "short") === "Ene 26", "month labels")
            // apertura: estado reservado y transiciones interrumpibles del motor de la fase 4
            const doc = E.menuDoc("x")
            const fx = Menu.openFx(doc, {x: 0, y: 0, width: 80, height: 30}, {w: 300, h: 200}, "below")
            let fxErr = ""; try { F.normalizeFx(E.copy(fx), true) } catch (e) { fxErr = e.message }
            check(fx.initial === Menu.closedState && fx.states.some(s => s.id === Menu.closedState) && fxErr === "", "open fx valid: " + fxErr)
            check(F.findTransition(fx, Menu.closedState, "normal").t.id === "menu-open" && F.findTransition(fx, "normal", Menu.closedState).t.id === "menu-close", "open/close transitions")
            doc.menu.anim.preset = "island"
            const isl = Menu.openFx(doc, {x: 0, y: 0, width: 80, height: 30}, {w: 300, h: 200}, "module-center")
            const st = isl.states.find(s => s.id === Menu.closedState).props
            check(st.width === 80 && st.height === 30 && st.radius === 15 && st.content === 0, "island starts as the capsule")
            check(Menu.wouldCycle(["a", "b"], "a") && !Menu.wouldCycle(["a"], "c"), "cycle detection")
            return 30
        })
        // ---------- validación y seguridad
        steps.push(() => {
            const m = sampleMenu()
            check(!fails(() => E.normalizeBar(m)), "menu document valid")
            const c = m.children[0]
            c.page = "main"; c.fold = "open"; c.arrange = Menu.arrangeDefaults()
            check(!fails(() => E.normalizeBar(m)), "page/fold/arrange accepted")
            const bad = E.copy(m); bad.children[0].arrange.mode = "spiral"
            check(fails(() => E.normalizeBar(bad)), "unknown arrange rejected")
            const bad2 = E.copy(m); bad2.children[0].page = "No Vale"
            check(fails(() => E.normalizeBar(bad2)), "bad page id rejected")
            const plainBar = E.fromPreset("traditional", "Barra")
            plainBar.menu = undefined; delete plainBar.menu
            plainBar.children[0].page = "main"
            check(!fails(() => E.normalizeBar(plainBar)), "page key harmless on bars")
            const w = M.make("ctl-wifi")
            w.elements[0].control.target = "rm -rf"
            check(fails(() => E.normalizeWidget(w)), "unknown setter rejected (closed vocabulary)")
            const w2 = M.make("ctl-button"); w2.elements[0].actions.left = {do: "exec", arg: "sh -c x"}
            check(fails(() => E.normalizeWidget(w2)), "unknown action rejected")
            const r = M.make("dyn-wifi"); r.elements[0].repeat.template.push(M.element("repeat", {}))
            check(fails(() => E.normalizeWidget(r)), "nested repeat rejected")
            const rule = F.ruleDefaults("x"); rule.when.event = "notif.new"; rule.then = [Object.assign(F.actionDefaults("action"), {arg: "session:poweroff"})]
            const f = F.fxDefaults(true); f.rules = [rule]
            check(fails(() => F.normalizeFx(f, true)), "rules still cannot power off")
            const ok = F.ruleDefaults("y"); ok.when.event = "system.output"; ok.then = [Object.assign(F.actionDefaults("menu.open"), {target: "barra-x"})]
            const f2 = F.fxDefaults(true); f2.rules = [ok]
            check(!fails(() => F.normalizeFx(f2, true)), "rule can open a menu")
            const f3 = F.fxDefaults(true); const r3 = F.ruleDefaults("z"); r3.when.event = "notif.new"; r3.then = [Object.assign(F.actionDefaults("action"), {arg: "menu:open|; rm"})]; f3.rules = [r3]
            check(fails(() => F.normalizeFx(f3, true)), "menu id validated in rule actions")
            // perfiles: los menús viajan, sin datos de servicio
            const text = E.exportProfile("p", [m])
            check(text.indexOf("password") < 0 && text.indexOf("psk") < 0, "no credentials in profiles")
            const read = E.readProfile(text)
            check(read.bars.length === 1 && read.bars[0].menu, "menu survives export/import")
            // demostraciones: válidas, geométricas y sin flores
            const ds = MenuDemos.demos()
            check(ds.length === 12, "12 demos")
            for (const d of ds) {
                check(!fails(() => E.normalizeBar(E.copy(d.menu))), "demo valid: " + d.name)
                check(!/flor|sakura|hoja|petal|cerezo|loto/i.test(JSON.stringify(d.menu)), "no floral motifs: " + d.name)
            }
            return 30
        })
        // ---------- almacén: barras y menús por separado; documento compatible
        steps.push(() => {
            s.barsBefore = E.copy(bars.bars)
            // Integración de RoryBar: Studio arranca en «Barra principal» (destino «main»).
            check(bars.target === "main", "editor starts on the main bar")
            studioCtl.barsTarget = "modular"
            check(bars.target === "bars", "modular editor targets the bars")
            const raw = bars.savedSettings.dataV4
            check(raw === "" || raw.indexOf('"version":4') >= 0, "pre-phase-5 copy kept (or no data yet)")
            studioCtl.barsTarget = "menus"
            check(bars.target === "menus", "menus target")
            s.menuA = bars.createMenu("Menú A")
            check(!!s.menuA && bars.menus.length === 1 && bars.bars.length === s.barsBefore.length, "menu created apart from bars: " + bars.error)
            check(bars.bar && bars.bar.id === s.menuA, "new menu selected")
            check(bars.menuManager.instances.length === 0, "creating a menu does not open it")
            return 200
        })
        steps.push(() => {
            check(!bars.surfaces.some(x => x.barId === s.menuA), "no surface for a closed menu")
            check(bars.replaceBar(s.menuA, sampleMenuWithId(s.menuA), ""), "menu content set: " + bars.error)
            check(mm.open(s.menuA, {origin: "editor", sim: true}), "open in simulation")
            return 600
        })
        steps.push(() => {
            const ms = menuSurface(s.menuA)
            check(!!ms && ms.menuMode && ms.simulating, "menu surface exists, simulated")
            check(ms.hub === sim, "uses the simulated hub")
            check(ms.width > 40 && ms.height > 40 && ms.width < 1920 && ms.height < 1080, "menu surface sized: " + ms.width + "x" + ms.height)
            check(ms.bar.placement === "free" && ms.bar.stacking === "top", "placed freely on top")
            grab(ms.contentItem, "menu-a")
            s.closeT = Date.now()
            mm.close(s.menuA)
            return 50
        })
        steps.push(() => {
            check(mm.instance(s.menuA) && mm.instance(s.menuA).closing, "closing animation in progress")
            return 500
        })
        steps.push(() => {
            check(!mm.instance(s.menuA) && !menuSurface(s.menuA), "menu surface destroyed after closing")
            check(E.same(bars.bars, s.barsBefore), "bars untouched")
            return 30
        })

        // ---------- controles con servicios simulados: pendiente → confirmado; errores; no disponible
        steps.push(() => {
            s.realVol = services.audio ? services.audio.volume : null
            s.realMute = services.audio ? services.audio.muted : null
            sim.reset("normal")
            check(mm.open(s.menuA, {origin: "editor", sim: true}), "reopen in simulation")
            return 700
        })
        steps.push(() => {
            const ms = menuSurface(s.menuA)
            const ctls = findAll(ms.contentItem, x => x.pendKey !== undefined && typeof x.send === "function")
            s.ctls = ctls.length
            check(ctls.length >= 3, "controls drawn: " + ctls.length)
            const vol = ctls.find(x => x.c.target === "audio.volume")
            check(!!vol && !vol.disabled && vol.num === sim.state.audio.volume, "volume control reads the shared value")
            s.vol0 = sim.state.audio.volume
            vol.send(37)
            check(vol.pending && sim.state.audio.volume === s.vol0 && vol.num === s.vol0, "pending, no fake success before confirmation")
            check(vol.state_ === "pending", "pending state shown")
            return 700
        })
        steps.push(() => {
            const ms = menuSurface(s.menuA)
            const vol = findAll(ms.contentItem, x => x.pendKey !== undefined && x.c && x.c.target === "audio.volume")[0]
            check(!vol.pending && sim.state.audio.volume === 37 && vol.num === 37, "confirmed by the simulated service")
            const wifi = findAll(ms.contentItem, x => x.pendKey !== undefined && x.c && x.c.target === "wifi.enabled")[0]
            s.wifi0 = sim.state.wifi.enabled
            wifi.activate()
            check(wifi.pending, "switch pending")
            check(services.audio ? services.audio.volume === s.realVol && services.audio.muted === s.realMute : true, "real audio untouched")
            sim.reset("errors")
            vol.send(55)
            check(vol.pending, "errors scenario: pending")
            return 4500
        })
        steps.push(() => {
            const ms = menuSurface(s.menuA)
            const vol = findAll(ms.contentItem, x => x.pendKey !== undefined && x.c && x.c.target === "audio.volume")[0]
            check(!vol.pending && vol.error !== "" && vol.state_ === "error" && sim.state.audio.volume !== 55, "unconfirmed change reported as error: " + vol.error)
            sim.reset("unavailable")
            return 300
        })
        steps.push(() => {
            const ms = menuSurface(s.menuA)
            const vol = findAll(ms.contentItem, x => x.pendKey !== undefined && x.c && x.c.target === "audio.volume")[0]
            check(vol.disabled && vol.state_ === "disabled", "unavailable service → disabled control")
            vol.send(10)
            check(sim.state.audio.status === "unavailable", "disabled control sends nothing")
            sim.reset("normal")
            return 400
        })
        // ---------- listas dinámicas: ids estables, acciones, búsqueda
        steps.push(() => {
            const ms = menuSurface(s.menuA)
            const rep = findAll(ms.contentItem, x => typeof x.sync === "function" && x.byId !== undefined)[0]
            check(!!rep && rep.model.count === sim.list("wifi").length && rep.model.count > 0, "wifi list rows: " + (rep ? rep.model.count : -1))
            s.firstRowId = rep.model.get(0).id
            const known = sim.list("wifi").find(x => !x.connected && (x.known || !x.secure))
            const secureNew = sim.list("wifi").find(x => !x.connected && !x.known && x.secure)
            if (secureNew) { ms.itemAction("activate", secureNew, "", "wifi"); check(ms.lastItemError.indexOf("contraseña") >= 0, "new protected network refused (no passwords asked here)") }
            if (known) { ms.itemAction("activate", known, "", "wifi"); check(sim.pendingOf("item:" + known.id), "known network: pending") }
            sim.putItem("wifi", sim.list("wifi")[sim.list("wifi").length - 1].id, {signal: 11})
            return 300
        })
        steps.push(() => {
            const ms = menuSurface(s.menuA)
            const rep = findAll(ms.contentItem, x => typeof x.sync === "function" && x.byId !== undefined)[0]
            check(rep.model.get(0).id === s.firstRowId, "stable ids after a change")
            ms.menuSearch = "zz-no-such-network"
            return 200
        })
        steps.push(() => {
            const ms = menuSurface(s.menuA)
            const rep = findAll(ms.contentItem, x => typeof x.sync === "function" && x.byId !== undefined)[0]
            check(rep.model.count === 0 || !rep.r.search, "search filters the list")
            ms.menuSearch = ""
            mm.closeAll(true)
            return 300
        })
        // ---------- calendario y notificaciones (simuladas) dentro de un menú; sesión nunca en simulación
        steps.push(() => {
            const m = E.menuDoc("Centro")
            m.children = [E.container("start", {name: "Calendario", orientation: "vertical", align: "start", spacing: 6, padding: 0, children: [M.make("dyn-calendar"), M.make("dyn-notifications")]})]
            s.center = bars.createMenu("Centro"); m.id = s.center
            check(bars.replaceBar(s.center, m, ""), "center menu stored: " + bars.error)
            sim.reset("normal")
            s.realNotes = notes.count !== undefined ? notes.count : null
            check(mm.open(s.center, {origin: "editor", sim: true}), "open center")
            return 700
        })
        steps.push(() => {
            const ms = menuSurface(s.center)
            const cal = findAll(ms.contentItem, x => x.cells !== undefined && typeof x.go === "function")[0]
            check(!!cal && cal.cells.length === 42, "calendar grid drawn")
            const y0 = cal.year, m0 = cal.month
            for (let i = 0; i < 12; i++) cal.go(1)
            check(cal.year === y0 + 1 && cal.month === m0, "12 months forward = next year")
            cal.today()
            check(cal.cells.filter(c => c.today).length === 1, "today marked")
            const n0 = sim.list("notifications").length
            check(n0 > 0, "simulated notifications")
            const first = sim.list("notifications")[0]
            ms.itemAction("dismiss", first, "", "notifications")
            check(sim.list("notifications").length === n0 - 1, "dismiss in simulation")
            const noAct = sim.list("notifications").find(x => !x.action1)
            if (noAct) { ms.itemAction("act", noAct, "1", "notifications"); check(ms.lastItemError.indexOf("no anuncia") >= 0, "only advertised actions") }
            check(D.format("{item.action0}", {item: {status: "ok", action0: "Abrir"}}, {}) === "Abrir", "variables with digits (notification actions)")
            check(s.realNotes === null || notes.count === s.realNotes, "real notifications untouched")
            ms.runAction({do: "session:poweroff", arg: ""}, null, null)
            check(sim.lastAction.indexOf("session:poweroff") >= 0, "session action only logged in simulation")
            mm.closeAll(true)
            return 300
        })
        // ---------- páginas, plegables, submenús, ciclos, exclusividad
        steps.push(() => {
            const m = sampleMenu("Paginado")
            m.menu.pages = [{id: "main", name: "Principal"}, {id: "two", name: "Dos"}]
            m.children[1].page = "two"
            m.children[0].fold = "open"
            s.paged = bars.createMenu("Paginado")
            m.id = s.paged
            check(bars.replaceBar(s.paged, m, ""), "paged menu stored: " + bars.error)
            s.sub = bars.createMenu("Submenú")
            const sm = sampleMenu("Submenú"); sm.id = s.sub; sm.menu.exclusive = "keep"
            check(bars.replaceBar(s.sub, sm, ""), "submenu stored")
            check(mm.open(s.paged, {origin: "editor", sim: true}), "open paged")
            return 600
        })
        steps.push(() => {
            const ms = menuSurface(s.paged)
            const secs = findAll(ms.contentItem, x => x.onPage !== undefined && x.node !== undefined && x.node && x.node.type === "container")
            const two = secs.find(x => x.node.page === "two")
            check(!!two && !two.onPage && ms.menuPage === "main", "page 2 hidden on main")
            ms.setPage("two", true)
            check(ms.menuPage === "two" && two.onPage, "page switch")
            ms.menuBack()
            check(ms.menuPage === "main", "back to previous page")
            const c0 = ms.config.children[0].id
            ms.toggleFold(c0)
            check(ms.isFolded(c0, false), "section folded")
            check(mm.open(s.sub, {surface: ms}), "submenu opens from a menu")
            const si = mm.instance(s.sub)
            check(si && si.chain.length === 1 && si.chain[0] === s.paged && si.sim, "submenu chained, inherits simulation")
            check(!mm.open(s.paged, {fromMenu: s.sub}), "cycle refused")
            return 600
        })
        steps.push(() => {
            mm.close(s.paged)
            check(mm.instance(s.sub).closing, "closing a menu closes its submenus")
            return 600
        })
        steps.push(() => {
            check(mm.instances.length === 0, "all closed and destroyed")
            // reglas: «al abrir» y acción «abrir menú» (en simulación no toca nada más)
            check(F.ruleSafeActions.indexOf("menu:open") >= 0 && F.ruleSafeActions.indexOf("session:poweroff") < 0, "rules may open menus, never power off")
            check(Menu.menuRefs(bars.docOf(s.paged)).indexOf(s.sub) < 0, "no stray references")
            return 30
        })
        // ---------- biblioteca, importación y demostraciones (nunca se abren solas)
        steps.push(() => {
            const n0 = bars.menuTemplates.length, menus0 = bars.menus.length
            bars.saveMenuAsTemplate(s.paged)
            check(bars.menuTemplates.length === n0 + 1, "menu saved as template")
            const t = bars.menuTemplates[bars.menuTemplates.length - 1]
            const made = bars.useMenuTemplate(t.id)
            check(bars.menus.length === menus0 + 1, "template used → new menu")
            bars.removeMenuTemplate(t.id)
            check(bars.menus.length === menus0 + 1 && !bars.menuTemplates.some(x => x.id === t.id), "deleting a template keeps its copies")
            bars.installMenuDemos()
            check(bars.menuTemplates.filter(x => x.demo).length === 12, "12 demos in the library")
            check(bars.menus.length === menus0 + 1 && mm.instances.length === 0, "demos not activated")
            check(E.same(bars.bars, s.barsBefore), "bars still untouched")
            return 100
        })
        // ---------- editor: categorías de Rory Menu Studio
        steps.push(() => { bars.select(s.paged, []); editor.category = "menus"; return 400 })
        steps.push(() => { check(!!byName(editor, "menusManager") && byName(editor, "menusManager").visible, "menus category"); grab(editor, "ed-menus"); editor.category = "menu-general"; return 400 })
        steps.push(() => { check(byName(editor, "menuGeneralOpen").visible && byName(editor, "menuGeneralClose").visible, "general category"); grab(editor, "ed-general"); editor.category = "menu-pages"; return 400 })
        steps.push(() => { check(byName(editor, "menuPages").visible, "pages category"); grab(editor, "ed-pages"); editor.category = "content"; return 400 })
        steps.push(() => { check(byName(editor, "menuLayout").visible, "layout category"); grab(editor, "ed-layout")
            const ctlNode = (() => { let f = null; E.walk(bars.docOf(s.paged), n => { if (!f && n.type === "widget" && n.elements && n.elements.some(e => e.kind === "control")) f = n }); return f })()
            bars.select(s.paged, [ctlNode.id]); editor.category = "menu-controls"; return 500 })
        steps.push(() => { check(byName(editor, "menuControl").visible && byName(editor, "barsModuleLibrary").visible, "controls category (with library)"); grab(editor, "ed-controls")
            const rn = (() => { let f = null; E.walk(bars.docOf(s.paged), n => { if (!f && n.type === "widget" && n.elements && n.elements.some(e => e.kind === "repeat")) f = n }); return f })()
            bars.select(s.paged, [rn.id]); editor.category = "menu-dynamic"; return 500 })
        steps.push(() => { check(byName(editor, "menuRepeat").visible, "dynamic content category"); grab(editor, "ed-dynamic"); bars.select(s.paged, []); editor.category = "fx-anims"; return 400 })
        steps.push(() => { check(byName(editor, "menuAnim").visible, "menu animations"); grab(editor, "ed-anims")
            for (const c of ["transform", "shapes", "cuts", "appearance", "resources", "texts", "layers", "fx-states", "fx-rules"]) editor.category = c
            return 400 })
        // ---------- consumo: 30 ciclos de abrir/cerrar, sin fugas
        steps.push(() => { s.rssA = rss(); s.cA = cpuTicks(); s.tA = Date.now(); s.cycle = 0; s.opened0 = mm.opened; return 30 })
        for (let i = 0; i < 30; i++) {
            steps.push(() => { mm.open(s.paged, {origin: "editor", sim: true}); return 260 })
            steps.push(() => { mm.close(s.paged); return 260 })
            if (i === 9 || i === 19) steps.push(() => { gc(); return 400 })
            if (i === 9 || i === 19) steps.push(() => { console.log("BAR5_PERF rss_after_" + (i + 1) + "_kb=" + rss()); return 30 })
        }
        steps.push(() => 800)
        steps.push(() => {
            check(mm.instances.length === 0 && !menuSurface(s.paged), "no surfaces left after cycles")
            check(mm.opened - s.opened0 === 30, "30 opens")
            gc()
            return 1000
        })
        steps.push(() => {
            console.log("BAR5_PERF cycles30 cpu_ticks=" + (cpuTicks() - s.cA) + " secs=" + ((Date.now() - s.tA) / 1000).toFixed(2) + " rss_before_kb=" + s.rssA + " rss_after_kb=" + rss())
            s.f1 = engine.frames; s.c1 = cpuTicks(); s.t1 = Date.now(); return 3000
        })
        steps.push(() => { console.log("BAR5_PERF idle-end frames=" + (engine.frames - s.f1) + " cpu_ticks=" + (cpuTicks() - s.c1) + " secs=" + ((Date.now() - s.t1) / 1000).toFixed(2) + " rss_kb=" + rss()); return 30 })
        const idle = (label, prep) => {
            steps.push(() => { if (prep) prep(); return 1500 })
            steps.push(() => { s.ci = cpuTicks(); s.ti = Date.now(); s.fi = engine.frames; return 3000 })
            steps.push(() => { console.log("BAR5_PERF idle-" + label + " frames=" + (engine.frames - s.fi) + " cpu_ticks=" + (cpuTicks() - s.ci) + " secs=" + ((Date.now() - s.ti) / 1000).toFixed(2)); return 30 })
        }
        idle("editor-menus", () => { editor.category = "menus" })
        idle("editor-bars-target", () => { studioCtl.barsTarget = "modular"; editor.category = "bars" })
        idle("editor-hidden", () => { editorWindow.visible = false })
    }
    function sampleMenuWithId(id) { const m = sampleMenu("Menú A"); m.id = id; return m }
}
