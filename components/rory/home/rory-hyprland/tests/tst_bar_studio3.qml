pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import "BarEngine.js" as E
import "BarGraphics.js" as G
import "BarData.js" as D
import "BarModules.js" as M

// Rory Bar Studio fase 3 · módulos funcionales: datos compartidos, textos
// dinámicos, condiciones, vínculos y umbrales con histéresis, iconos por estado,
// plantillas, elementos internos, acciones, regiones de entrada, biblioteca de
// módulos (guardar, duplicar, renombrar, borrar, exportar/importar), perfiles,
// seguridad de importación y rendimiento con muchas instancias.
// Fuera de pantalla, sobre una copia temporal.
ShellRoot {
    id: tests
    readonly property string first: "file:///tmp/rory-bar3-first.png"
    property int checks: 0
    function check(value, message) { checks++; if (!value) throw new Error(message) }
    function findAll(item, pred, out) {
        out = out || []
        if (!item) return out
        if (pred(item)) out.push(item)
        for (const child of item.children ?? []) findAll(child, pred, out)
        return out
    }
    function surfaceOf(id) { return bars.surfaces.find(s => s.barId === id) }
    function widgetsIn(sf) { return sf ? findAll(sf.contentItem, x => x.hitRects !== undefined && x.sources !== undefined) : [] }
    function elementsIn(sf) { return sf ? findAll(sf.contentItem, x => x.drawSpec !== undefined && x.spec !== undefined) : [] }
    function inRects(sf, x, y) { return sf.inputRects.some(r => x >= r.x && x < r.x + r.width && y >= r.y && y < r.y + r.height) }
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
    // El editor real (Studio › Barras › barra modular), fuera de pantalla.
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
                active: Quickshell.env("RORY_PERF_ONLY") !== "none"
                x: 12; y: 12; width: 530
                sourceComponent: BarStudioEditor { width: 530; store: bars; studio: studioCtl; category: "library" }
            }
        }
    }
    readonly property var editor: editorLoader.item ?? ({category: "none"})
    Item {
    }
    function grab(name, done) { editor.grabToImage(r => { r.saveToFile(Quickshell.env("RORY_TEST_OUT") + "/" + name + ".png"); if (done) done() }) }

    property var steps: []
    property var saved: ({})
    Timer {
        interval: 150; running: true; repeat: true
        property int waited: 0
        property bool started: false
        onTriggered: {
            try {
                if (!bars.ready || !links.ready) { if (++waited > 60) throw new Error("stores not ready: " + bars.error); return }
                if (!started) { started = true; tests.plan() }
                const step = tests.steps.shift()
                if (step) { const wait = step(); interval = wait || 150; return }
                console.log("BAR3_TEST_PASS (" + tests.checks + " comprobaciones)")
                running = false; Qt.quit()
            } catch (e) { console.log("BAR3_TEST_FAIL " + e.message + "\n" + e.stack); running = false; Qt.quit() }
        }
    }

    function perfPlan() {
        steps.push(() => {
            saved.bar = bars.createBar("empty", "Perf")
            bars.select(saved.bar, [])
            saved.container = bars.bar.children[0].id
            const times = []
            const legacy = Quickshell.env("RORY_PERF_LEGACY") === "1"
            for (let i = 0; i < 20; i++) { const t0 = Date.now(); if (legacy) bars.addModule(["clock", "battery", "workspaces"][i % 3]); else bars.addWidget(i % 3 === 0 ? "cpu-graph" : i % 3 === 1 ? "battery-ring" : "clock", saved.container); times.push(Date.now() - t0) }
            console.log("BAR3_PERF legacy=" + legacy + " editor=" + editor.category + " adds=" + JSON.stringify(times))
            const t1 = Date.now(); bars.setPath(saved.bar, "height", 44); console.log("BAR3_PERF setPath=" + (Date.now() - t1))
            const t2 = Date.now(); const c = E.copy(bars.document); console.log("BAR3_PERF copy=" + (Date.now() - t2))
            const t3 = Date.now(); E.read(E.copy(bars.document)); console.log("BAR3_PERF read=" + (Date.now() - t3))
            const t4 = Date.now(); bars.change(d => {}); console.log("BAR3_PERF change-noop=" + (Date.now() - t4))
            const t5 = Date.now(); const st = JSON.stringify(bars.document); console.log("BAR3_PERF stringify=" + (Date.now() - t5) + " size=" + st.length)
            const t6 = Date.now(); bars.dataHub.acquire("x", ["cpu"], false, []); bars.dataHub.release("x"); console.log("BAR3_PERF hub=" + (Date.now() - t6))
            const t7 = Date.now(); bars.persist(E.read(E.copy(bars.document))); console.log("BAR3_PERF persist+read=" + (Date.now() - t7))
            const ta = Date.now(); bars.savedSettings.data = JSON.stringify(bars.document) + " "; bars.savedSettings.sync(); console.log("BAR3_PERF settings-write=" + (Date.now() - ta))
            const tb = Date.now(); bars.document = E.copy(bars.document); console.log("BAR3_PERF document-assign=" + (Date.now() - tb))
            const t8 = Date.now(); bars.dataHub.acquire("y", ["battery"], false, []); console.log("BAR3_PERF hub-battery=" + (Date.now() - t8)); bars.dataHub.release("y")
            const sf = surfaceOf(saved.bar)
            const t9 = Date.now(); sf.rebuildInput(); console.log("BAR3_PERF input=" + (Date.now() - t9))
            return 300
        })
        steps.push(() => {
            bars.setBarVisible(saved.bar, false)
            return 600
        })
        steps.push(() => {
            const t4 = Date.now(); bars.change(d => {}); console.log("BAR3_PERF change-noop-hidden=" + (Date.now() - t4))
            const t5 = Date.now(); bars.setPath(saved.container, "spacing", 7); console.log("BAR3_PERF setPath-hidden=" + (Date.now() - t5))
            return 500
        })
    }
    function plan() {
        // Integración de RoryBar: Studio abre por defecto la barra principal; estas pruebas editan barras modulares.
        studioCtl.barsTarget = "modular"
        if (Quickshell.env("RORY_PERF_ONLY")) { editor.category = Quickshell.env("RORY_PERF_ONLY"); perfPlan(); return }
        // ---------- lógica pura: textos dinámicos
        steps.push(() => {
            const data = {battery: {status: "ok", percent: 82.4, charging: true, state: "Cargando"}, cpu: {status: "ok", usage: 24.56},
                net: {status: "ok", down: 1536, up: 0}, clock: {status: "ok", now: new Date(2026, 11, 9, 7, 5, 3)},
                workspace: {status: "ok", active: 3}, media: {status: "ok", title: "Canción muy larga de prueba", artist: "Artista"},
                wifi: {status: "disconnected", ssid: null}, temp: {status: "ok", cpu: 47.2}}
            check(D.format("Batería: {battery.percent}%", data) === "Batería: 82%", "percent no decimals")
            check(D.format("CPU — {cpu.usage|1}%", data) === "CPU — 24,6%", "one decimal with comma: " + D.format("CPU — {cpu.usage|1}%", data))
            check(D.format("Espacio {workspace.active|pad2}", data) === "Espacio 03", "leading zeros")
            check(D.format("{net.down}", data) === "1.5 KiB/s", "rate as bytes: " + D.format("{net.down}", data))
            check(D.format("{net.up}", data) === "0 B/s", "zero is a value, not missing")
            check(D.format("{clock.now|HH:mm:ss}", data) === "07:05:03", "date format seconds")
            check(D.format("{clock.now|dddd d 'de' MMMM}", data) === "miércoles 9 de diciembre", "date words: " + D.format("{clock.now|dddd d 'de' MMMM}", data))
            check(D.format("{media.title} — {media.artist}", data, {maxLength: 20}) === "Canción muy larga d…", "ellipsis")
            check(D.format("Wi-Fi: {wifi.ssid}", data, {fallback: "Sin Wi-Fi"}) === "Sin Wi-Fi", "fallback when disconnected")
            check(D.format("Wi-Fi: {wifi.ssid}", data) === "Wi-Fi: —", "missing value shows a dash")
            const yt = {media: {status: "ok", title: "Vídeo de YouTube", artist: null, album: null}}
            check(D.format("{media.title} — {media.artist}", yt, {fallback: "Sin reproducción"}) === "Vídeo de YouTube", "partial data: the missing part and its separator are dropped: " + D.format("{media.title} — {media.artist}", yt, {fallback: "Sin reproducción"}))
            check(D.format("{media.artist} · {media.title}", yt) === "Vídeo de YouTube", "also when the missing part comes first")
            check(D.format("{media.title} — {media.artist}", {media: {status: "disconnected"}}, {fallback: "Sin reproducción"}) === "Sin reproducción", "all missing: fallback")
            check(D.format("{battery.charging|Cargando=En batería}", data) === "Cargando", "bool labels")
            check(D.format("{temp.cpu|0|unit}", data) === "47 °C", "unit")
            check(D.format("{media.artist|upper}", data) === "ARTISTA", "upper case")
            check(D.format("Línea 1\\nLínea 2", data) === "Línea 1\nLínea 2", "line break")
            check(D.format("{rm -rf /}", data) === "{rm -rf /}" && D.format("{cpu.usage|x;y}", data).indexOf("—") < 0, "no code: unknown text stays literal")
            check(D.usesSeconds("{clock.now|HH:mm:ss}") && !D.usesSeconds("{clock.now|HH:mm}"), "seconds detection")
            // condiciones
            check(D.test({key: "battery.charging", op: "truthy", value: ""}, data) && !D.test({key: "battery.charging", op: "falsy", value: ""}, data), "truthy/falsy")
            check(D.test({key: "battery.percent", op: "gt", value: "80"}, data) && !D.test({key: "battery.percent", op: "lt", value: "80"}, data), "gt/lt")
            check(D.test({key: "wifi.ssid", op: "unavailable", value: ""}, data) && !D.test({key: "wifi.ssid", op: "truthy", value: ""}, data), "unavailable vs value")
            // umbrales con histéresis
            const st = [{at: 70}, {at: 90}]
            check(D.thresholdIndex(st, 69, -1, 2) === -1 && D.thresholdIndex(st, 71, -1, 2) === -1, "rising: needs to pass the margin")
            check(D.thresholdIndex(st, 72.5, -1, 2) === 0, "rising past the margin")
            check(D.thresholdIndex(st, 69, 0, 2) === 0 && D.thresholdIndex(st, 67.5, 0, 2) === -1, "falling: keeps state inside the margin")
            check(D.thresholdIndex(st, 95, 0, 0) === 1, "no hysteresis")
            check(D.gradientColor([{at: 0, color: "#000000"}, {at: 100, color: "#ffffff"}], 50) === "#808080", "gradient mid")
            const memo = {}
            const b = {target: "appearance.fill.color", key: "cpu.usage", mode: "thresholds", min: 0, max: 100, from: "#000000", to: "#000000", invert: false, stops: [{at: 20, value: "#ff0000"}], hysteresis: 0}
            check(D.bindValue(b, data, memo) === "#ff0000" && memo.index === 0, "threshold binding")
            const r = {target: "opacity", key: "battery.percent", mode: "range", min: 0, max: 100, from: 0, to: 1, invert: true, stops: [], hysteresis: 0}
            check(Math.abs(D.bindValue(r, data, {}) - .176) < .01, "inverted range binding")
            check(D.bindValue(r, {battery: {status: "unavailable"}}, {}) === undefined, "unavailable: binding not applied")
            return 30
        })
        // ---------- plantillas y validación
        steps.push(() => {
            check(M.templates.length >= 60, "template catalog: " + M.templates.length)
            for (const t of M.templates) {
                const w = M.make(t.id)
                try { E.normalizeWidget(w) } catch (e) { throw new Error("template " + t.id + ": " + e.message) }
                check(M.templateGroups.some(g => g.id === t.group), "template group " + t.id)
            }
            for (const g of D.groups) check(M.templates.some(t => t.group === g.id), "templates in group " + g.id)
            // iconos automáticos
            check(M.autoIcon("battery", {battery: {status: "ok", charging: true}}) === "battery-charging", "battery charging icon")
            check(M.autoIcon("battery", {battery: {status: "ok", percent: 8, charging: false}}) === "battery-0", "battery low icon")
            check(M.autoIcon("wifi", {wifi: {status: "ok", enabled: true, connected: true, level: 2}}) === "wifi-2", "wifi level icon")
            check(M.autoIcon("wifi", {wifi: {status: "disconnected", enabled: false}}) === "wifi-off", "wifi off icon")
            check(M.autoIcon("audio", {audio: {status: "ok", volume: 50, muted: true}}) === "volume-muted", "muted icon")
            check(M.autoIcon("bluetooth", {bluetooth: {status: "ok", enabled: true, connected: true}}) === "bluetooth-connected", "bt connected icon")
            check(M.autoIcon("mic", {mic: {status: "ok", muted: true}}) === "mic-off", "mic muted icon")
            check(M.autoIcon("notifications", {notifications: {status: "ok", pending: true}}) === "bell-dot", "pending bell")
            check(M.autoIcon("media", {media: {status: "ok", playing: true}}) === "pause", "playing shows pause")
            // acciones: vocabulario cerrado
            const w = M.make("volume")
            w.actions.left = {do: "sh -c 'rm -rf ~'", arg: ""}
            let rejected = false
            try { E.normalizeWidget(w) } catch (e) { rejected = true }
            check(rejected, "unknown action rejected")
            const w2 = M.make("shortcut"); w2.elements[0].actions.left.arg = "firefox; rm -rf ~"
            rejected = false; try { E.normalizeWidget(w2) } catch (e) { rejected = true }
            check(rejected, "app id with shell characters rejected")
            const w3 = M.make("cpu"); w3.elements[0].bind.props[0].target = "text.text"
            rejected = false; try { E.normalizeWidget(w3) } catch (e) { rejected = true }
            check(rejected, "non bindable property rejected")
            const w4 = M.make("cpu"); w4.elements[0].text.text = "{cpu.usage}"; w4.elements[0].bind.visible = {key: "cpu.nope", op: "truthy", value: ""}
            rejected = false; try { E.normalizeWidget(w4) } catch (e) { rejected = true }
            check(rejected, "unknown data key rejected")
            check(JSON.stringify(M.sourcesOf(M.make("media-full")).sort()) === JSON.stringify(["audioviz", "media"]), "media-full sources: " + M.sourcesOf(M.make("media-full")))
            check(M.sourcesOf(M.make("battery-ring")).join() === "battery", "battery ring source")
            check(M.needsSeconds(M.make("clock-seconds")) && !M.needsSeconds(M.make("clock")), "seconds only when shown")
            return 30
        })
        // ---------- en una barra: varias instancias, una sola fuente
        steps.push(() => {
            saved.bar = bars.createBar("empty", "Prueba F3")
            check(saved.bar, "bar created " + bars.error)
            bars.select(saved.bar, [])
            check(bars.setPath(bars.bar.layers.find(l => l.kind === "background").id, "enabled", false), "transparent bar " + bars.error)
            saved.container = bars.bar.children[0].id
            saved.w = []
            for (const id of ["battery-icon", "battery-capsule", "battery-ring", "clock", "volume", "wifi", "workspaces-numbers", "dock", "notifications", "rory-icon", "media-player", "cpu-graph", "session", "decor-pill", "custom-button"]) {
                const made = bars.addWidget(id, saved.container)
                check(made, "add " + id + ": " + bars.error)
                saved.w.push(made)
            }
            return 1200
        })
        steps.push(() => {
            const sf = surfaceOf(saved.bar)
            check(sf, "surface")
            const ws = widgetsIn(sf)
            check(ws.length === saved.w.length, "every module is drawn: " + ws.length)
            const hub = bars.dataHub
            check(hub.counts.battery === 3, "three battery modules, one shared source: " + JSON.stringify(hub.counts))
            check(hub.on.battery && hub.on.clock && hub.on.audio && hub.on.media && hub.on.cpu, "sources on while used")
            check(!hub.on.gpu && !hub.on.ram && !hub.on.disk, "unused sources stay off")
            check(hub.sysmonNeed.join() === "cpu", "collector asked only for cpu: " + hub.sysmonNeed)
            check(!hub.secondsWanted, "no seconds clock without a seconds text")
            check(hub.historyKeys.join() === "cpu.usage", "history only for graphs")
            check(elementsIn(sf).length > 20, "elements drawn: " + elementsIn(sf).length)
            return 50
        })
        // ---------- acciones, menús y sesión (simulada)
        steps.push(() => {
            const sf = surfaceOf(saved.bar)
            sf.runAction({do: "menu:calendar", arg: ""}, sf.contentItem, null)
            return 300
        })
        steps.push(() => {
            const sf = surfaceOf(saved.bar)
            check(sf.menuHost && sf.menuHost.page === "calendar", "calendar menu opens")
            sf.runAction({do: "menu:audio", arg: ""}, sf.contentItem, null)
            check(sf.menuHost.page === "audio", "existing audio panel opens (ControlCard)")
            check(services.panelOwner === sf.menuHost, "shares the panel exclusion with RoryBar")
            sf.runAction({do: "session:poweroff", arg: ""}, sf.contentItem, null)
            check(sf.menuHost.page === "confirm" && sf.menuHost.pendingAction === "session:poweroff", "power off asks for confirmation")
            sf.menuHost.close()
            check(sf.menuHost.page === "" && sf.menuHost.lastSession === "", "cancel: nothing ran")
            sf.runAction({do: "bar:toggle", arg: saved.bar}, null, null)
            check(bars.hiddenBars.indexOf(saved.bar) >= 0, "another bar hidden manually (not saved)")
            check(bars.document.working.bars.find(b => b.id === saved.bar).enabled, "profile not modified by manual hide")
            bars.toggleRuntimeHidden(saved.bar)
            return 800
        })
        steps.push(() => {
            check(surfaceOf(saved.bar), "bar shown again")
            // Regiones del puntero: el contenedor transparente solo recibe clics en los módulos con acciones.
            const sf = surfaceOf(saved.bar)
            check(!sf.hasFace, "test bar without a painted face (only modules catch the pointer)")
            const vol = sf.nodeItems[saved.w[4]]
            const p = vol.mapToItem(sf.contentItem, vol.width / 2, vol.height / 2)
            check(inRects(sf, p.x, p.y), "module with actions receives the pointer")
            const bi = sf.nodeItems[saved.w[13]]       // decoración sin acciones
            const q = bi.mapToItem(sf.contentItem, bi.width / 2, bi.height / 2)
            check(!inRects(sf, q.x, q.y), "decorative module lets the pointer through " + JSON.stringify(sf.inputRects) + " q=" + q.x + "," + q.y + " paints=" + G.paints(bars.bar.children[0].appearance) + " ws=" + sf.hasWidgets(bars.bar.children[0]))
            // Biblioteca en el editor real.
            check(findAll(editor, x => x.objectName && x.objectName.indexOf("barModuleCard_") === 0).length >= 60, "library cards in the editor")
            grab("biblioteca")
            return 1500
        })
        steps.push(() => {
            // Previsualizaciones: no crean consumidores reales.
            check(bars.dataHub.counts.wifi === 1, "previews do not acquire real sources: " + JSON.stringify(bars.dataHub.counts))
            // Añadir desde el editor (botón de la tarjeta).
            const add = findAll(editor, x => x.objectName === "barModuleAdd_cpu")[0]
            check(add && add.enabled, "add button enabled")
            const before = bars.bar.children[0].children.length
            add.clicked()
            check(bars.bar.children[0].children.length === before + 1, "module added from the library card")
            saved.cpuText = bars.bar.children[0].children[before].id
            saved.w.push(saved.cpuText)
            // Editor del módulo: elementos y vínculos.
            bars.select(saved.bar, [saved.cpuText])
            editor.category = "module"
            return 600
        })
        steps.push(() => {
            check(bars.widget && bars.widget.id === saved.cpuText, "module selected for editing")
            const els = findAll(editor, x => x.objectName && x.objectName.indexOf("barModuleElement_") === 0)
            check(els.length === bars.widget.elements.length, "element list shows every element: " + els.length)
            // Elemento nuevo: texto, con su plantilla.
            const id = bars.addElement("text")
            check(id && bars.node.id === id, "element added and selected " + bars.error)
            check(bars.setPath(id, "text.text", "Uso {cpu.usage|1} %"), bars.error)
            check(bars.setPath(id, "bind.props", [{target: "appearance.fill.color", key: "cpu.usage", mode: "thresholds", min: 0, max: 100, from: "#ffffff", to: "#ffffff", invert: false, stops: [{at: 0, value: "#00ff00"}, {at: 90, value: "#ff0000"}], hysteresis: 3}]), bars.error)
            check(!bars.setPath(id, "bind.props", [{target: "appearance.fill.color", key: "cpu.usage", mode: "thresholds", min: 0, max: 100, from: "#fff", to: "#fff", invert: false, stops: [{at: 90, value: "#ff0000"}, {at: 0, value: "#00ff00"}], hysteresis: 0}]), "unordered thresholds refused")
            bars.error = ""
            saved.textEl = id
            // Duplicar, agrupar, desagrupar, reordenar y borrar elementos.
            check(bars.duplicateNode(id), "duplicate element " + bars.error)
            const list0 = bars.widget.elements.map(e => e.id)
            check(list0.length === 3, "three elements now: " + list0.length)
            check(bars.moveNode(list0[2], -1) && bars.widget.elements[1].id === list0[2], "reorder element")
            const g = bars.groupElements([list0[1], list0[2]])
            check(g && bars.widget.elements.length === 2 && bars.widget.elements[1].kind === "group", "group elements " + bars.error)
            check(bars.ungroupElement(g) && bars.widget.elements.length === 3, "ungroup elements")
            const wd = () => E.find(bars.bar, saved.cpuText)
            check(bars.removeNode(wd().elements.find(e => e.id !== saved.textEl && e.kind === "text").id) && wd().elements.length === 2 && !!E.find(bars.bar, saved.textEl), "remove element")
            bars.select(saved.bar, [saved.cpuText])
            // Deshacer / rehacer con módulos (historial compacto y limitado).
            const nEls = E.find(bars.bar, saved.cpuText).elements.length
            check(bars.addElement("shape"), "element for undo")
            bars.undo()
            check(E.find(bars.bar, saved.cpuText).elements.length === nEls, "undo removes the new element")
            bars.redo()
            check(E.find(bars.bar, saved.cpuText).elements.length === nEls + 1, "redo restores it")
            bars.undo()
            check(typeof bars.undoStack[0] === "string" && bars.capHistory(["a".repeat(4000000), "b".repeat(4000000), "c"]).length === 2, "history capped by size")
            bars.select(saved.bar, [saved.cpuText])
            check(bars.setWidgetLayout(saved.cpuText, "manual") && bars.widget.layout === "manual" && bars.widget.width > 0, "switch to manual layout keeps a size")
            check(bars.setPath(saved.cpuText, "actions.left", {do: "menu:launcher", arg: ""}), bars.error)
            check(!bars.setPath(saved.cpuText, "actions.left", {do: "exec", arg: "rm -rf ~"}), "arbitrary command refused in the editor")
            bars.error = ""
            bars.select(saved.bar, [saved.textEl])
            return 700
        })
        steps.push(() => {
            check(findAll(editor, x => x.objectName === "barModuleTextTemplate" && x.visible).length === 1, "text element: dynamic text section shown")
            grab("editor-modulo")
            return 1500
        })
        steps.push(() => {
            check(!bars.dataHub.counts.ram, "ram not used yet")
            check(bars.setPath(saved.textEl, "text.text", "RAM {ram.usage}%"), bars.error)
            check(bars.dataHub.counts.ram === 1 && bars.dataHub.sysmonNeed.indexOf("mem") >= 0, "editing a text to a new source acquires it: " + JSON.stringify(bars.dataHub.counts))
            check(bars.setPath(saved.textEl, "text.text", "Uso {cpu.usage|1} %"), bars.error)
            check(!bars.dataHub.counts.ram, "and releases it when no longer used")
            const sf = surfaceOf(saved.bar)
            const els = elementsIn(sf).filter(e => e.spec.id === saved.textEl)
            check(els.length === 1, "edited element drawn")
            check(sf.nodeItems[saved.textEl] === els[0], "element registered for the desktop editor")
            // Plantilla propia: guardar, duplicar, renombrar, borrar (sin tocar los módulos ya usados).
            const t = bars.saveTemplate(saved.cpuText, "Mi CPU", "")
            check(t && bars.moduleTemplates.length === 1 && bars.moduleTemplates[0].name === "Mi CPU", "template saved " + bars.error)
            const dup = bars.duplicateTemplate(t)
            check(dup && bars.moduleTemplates.length === 2 && bars.moduleTemplates[1].name !== "Mi CPU", "template duplicated with a unique name")
            check(bars.renameTemplate(dup, "Otra CPU") && bars.moduleTemplates[1].name === "Otra CPU", "template renamed")
            const inst = bars.addWidget(t)
            check(inst, "template used in the bar " + bars.error)
            saved.w.push(inst)
            const used = E.find(bars.bar, inst)
            check(used.template === t && used.elements.length === 2, "instance made from the template")
            bars.removeTemplate(t); bars.removeTemplate(dup)
            check(bars.moduleTemplates.length === 0 && E.find(bars.bar, inst), "deleting templates keeps the modules in the bars")
            // Copias independientes.
            check(bars.setPath(used.elements[0].id, "opacity", .5), bars.error)
            check(E.find(bars.bar, saved.cpuText).elements[0].opacity === 1, "editing a copy does not change the original")
            // Exportar un módulo con un recurso y volver a importarlo.
            bars.library.importFiles([Quickshell.env("RORY_TEST_ASSETS") + "/bit-sticker.png"], (ok, map) => { saved.sha = map ? Object.values(map)[0] : ""; saved.importInfo = ok + " " + bars.library.error })
            return 3500
        })
        steps.push(() => {
            check(saved.sha && /^[0-9a-f]{64}$/.test(saved.sha), "resource imported: " + saved.sha + " " + saved.importInfo)
            const w = M.make("empty")
            const img = M.element("image", {width: 24, height: 24}); img.image.resource = saved.sha
            w.elements.push(img)
            const id = bars.addWidget(w)
            check(id, "module with an image " + bars.error)
            saved.w.push(id)
            saved.imgModule = id
            check(bars.saveTemplate(id, "Con imagen", "prueba"), "template with image")
            saved.tpl = bars.moduleTemplates[0].id
            check(bars.library.usage()[saved.sha].some(u => u.indexOf("plantilla") >= 0), "resource usage includes templates")
            bars.exportTemplate(saved.tpl, Quickshell.env("RORY_TEST_OUT") + "/m.rorymodule", ok => saved.mexp = ok)
            return 2000
        })
        steps.push(() => {
            check(saved.mexp === true, "module exported " + bars.error)
            bars.removeTemplate(saved.tpl)
            bars.importTemplate(Quickshell.env("RORY_TEST_OUT") + "/m.rorymodule", id => saved.mimp = id)
            return 2000
        })
        steps.push(() => {
            check(saved.mimp && bars.moduleTemplates.length === 1, "module imported as a template " + bars.error)
            const tw = bars.moduleTemplates[0].widget
            check(JSON.stringify(tw).indexOf(saved.sha) >= 0, "imported module keeps its resource hash")
            // Perfil con módulos: exportar e importar; un perfil importado no trae órdenes de terminal.
            const pm = bars.profileManager
            saved.profile = pm.createProfile("F3 exportable")
            check(saved.profile, "profile saved " + pm.error)
            pm.exportFile(saved.profile, Quickshell.env("RORY_TEST_OUT") + "/f3.rorybar", ok => saved.pexp = ok)
            return 2500
        })
        steps.push(() => {
            check(saved.pexp === true, "profile exported " + bars.profileManager.error)
            // Un perfil malicioso: módulo clásico con orden de terminal y módulo nuevo con una acción inventada.
            const evilBar = E.copy(bars.bar)
            evilBar.id = "evil"
            evilBar.children[0].children.push({id: "evl", type: "module", module: "launcher", name: "x", enabled: true, locked: false, props: Object.assign(E.moduleProps("launcher"), {launcher: "rm -rf ~"})})
            const text = JSON.stringify({format: "rory-bar-profile", version: 4, name: "Malicioso", bars: [evilBar]})
            let read = null
            try { read = E.readProfile(text) } catch (e) { read = {error: e.message} }
            check(read && read.sanitized >= 1, "legacy terminal command removed on import: " + JSON.stringify(read && (read.error || read.sanitized)))
            check(JSON.stringify(read.bars).indexOf("rm -rf") < 0, "no terminal command survives the import")
            const w = M.make("volume"); w.actions.left = {do: "sh", arg: "x"}
            evilBar.children[0].children = [w]
            let refused = false
            try { E.readProfile(JSON.stringify({format: "rory-bar-profile", version: 4, name: "x", bars: [evilBar]})) } catch (e) { refused = true }
            check(refused, "profile with an unknown action refused")
            // Exportación sin datos sensibles: ni rutas del usuario ni credenciales.
            const exported = JSON.stringify(bars.document.layouts.find(x => x.id === saved.profile).bars)
            check(!/password|token|secret|ssid|psk/i.test(exported), "profile has no credentials or network secrets")
            return 50
        })
        steps.push(() => {
            // Editor del escritorio: elegir un elemento dentro de un módulo y moverlo.
            const sf = surfaceOf(saved.bar)
            bars.select(saved.bar, [saved.cpuText])
            studioCtl.page = "taskbars"; studioCtl.barsTarget = "modular"
            bars.dragging = true
            return 900
        })
        steps.push(() => {
            const sf = surfaceOf(saved.bar)
            const ov = findAll(sf.contentItem, x => x.elementFrame !== undefined)[0]
            check(ov, "desktop editor overlay")
            const e = bars.widget.elements[1]
            const f = ov.elementFrame(e)
            check(f && f.w > 0, "element frame")
            const c = G.apply(f.m, f.w / 2, f.h / 2)
            check(ov.pickAt(c[0], c[1]) === e.id, "click inside a selected module picks its element")
            bars.dragging = false
            return 400
        })
        // ---------- rendimiento: muchas instancias, una sola fuente
        steps.push(() => {
            saved.perf = []
            saved.t0 = Date.now()
            for (let i = 0; i < 30; i++) saved.perf.push(bars.addWidget(i % 3 === 0 ? "cpu-graph" : i % 3 === 1 ? "battery-ring" : "clock", saved.container))
            saved.addMs = Date.now() - saved.t0
            return 1500
        })
        steps.push(() => {
            const hub = bars.dataHub
            check(hub.counts.cpu >= 10 && hub.counts.battery >= 10, "30 instances share the sources: " + JSON.stringify(hub.counts))
            check(hub.sysmonNeed.join() === "cpu", "still one collector category")
            console.log("BAR3_PERF add30=" + saved.addMs + "ms holders=" + Object.keys(hub.holders).length + " history=" + JSON.stringify(Object.keys(hub.history)))
            for (const id of saved.perf) bars.removeNode(id)
            return 300
        })
        // ---------- liberar al quitar
        steps.push(() => {
            for (const id of saved.w) bars.removeNode(id)
            return 2200
        })
        steps.push(() => {
            const hub = bars.dataHub
            const left = Object.keys(hub.holders)
            check(left.length === 0, "all modules released: " + JSON.stringify(left) + " bar=" + JSON.stringify(bars.bar.children.map(c => c.children.map(n => n.id + ":" + n.name))) + " w=" + JSON.stringify(saved.w) + " perf=" + JSON.stringify(saved.perf))
            check(Object.keys(hub.on).length === 0, "sources off after removal: " + JSON.stringify(hub.on))
            check(!hub.sysmonWanted, "collector no longer requested")
            return 50
        })
    }
}
