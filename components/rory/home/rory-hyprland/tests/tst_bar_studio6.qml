pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import "BarEngine.js" as E
import "BarFx.js" as F
import "BarModules.js" as M
import "BarDesigns.js" as Designs

// Rory Bar Studio fase 6 · diseños preestablecidos, instalación como copia
// independiente, portabilidad (exportar → importar en otra biblioteca),
// seguridad de la importación y de la edición, caché de validación y editor.
// Fuera de pantalla, sobre una copia temporal (catálogo, biblioteca y datos propios).
ShellRoot {
    id: tests
    readonly property string first: "file:///tmp/rory-bar6-first.png"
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
    function byName(item, name) { return findAll(item, x => x.objectName === name)[0] ?? null }
    function surfaceOf(id) { return bars.surfaces.find(s => s.barId === id) }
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
    FileView { id: scratchFile; blockLoading: true; atomicWrites: true }
    // Un lector nuevo por archivo: cambiar «path» de un FileView y leer en el mismo
    // instante devuelve el contenido anterior.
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
        Flickable {
            anchors.fill: parent
            contentHeight: editorLoader.item ? editorLoader.item.implicitHeight + 40 : 0
            Loader {
                id: editorLoader
                x: 12; y: 12; width: 530
                sourceComponent: BarStudioEditor { width: 530; store: bars; studio: studioCtl; category: "profiles"; onCategoryRequested: id => category = id }
            }
        }
    }
    readonly property var editor: editorLoader.item
    readonly property var pm: bars.profileManager
    readonly property var mm: bars.menuManager
    readonly property string outDir: Quickshell.env("RORY_TEST_OUT")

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
                console.log("BAR6_TEST_PASS (" + tests.checks + " comprobaciones)")
                running = false; Qt.quit()
            } catch (e) { console.log("BAR6_TEST_FAIL " + e.message + "\n" + e.stack); running = false; Qt.quit() }
        }
    }
    // Todas las acciones {do, arg} de un documento.
    function actionsOf(x, out) {
        out = out || []
        if (!x || typeof x !== "object") return out
        if (Array.isArray(x)) { for (const v of x) actionsOf(v, out); return out }
        if (typeof x.do === "string" && typeof x.arg === "string") out.push(x)
        for (const k in x) if (x[k] && typeof x[k] === "object") actionsOf(x[k], out)
        return out
    }
    // La barra principal (RoryBar) se añade a cada perfil con su identidad fija: no es contenido importado.
    function idsOf(bars) { const out = []; for (const b of bars) { if (b.main) continue; out.push(b.id); E.walk(b, n => out.push(n.id)) } return out }
    function textOf(x) { return JSON.stringify(x).toLowerCase() }

    function plan() {
        // Integración de RoryBar: Studio abre por defecto la barra principal; estas pruebas editan barras modulares.
        studioCtl.barsTarget = "modular"
        // ---------- diseños: validez, independencia, estética y referencias
        steps.push(() => {
            const cat = Designs.catalog()
            check(cat.length === 12, "12 designs: " + cat.length)
            const want = ["Crimson Geometry", "Gothic Noir", "Minimal Black", "Minimal White", "Glass Desktop", "Dynamic Islands", "Floating Modules",
                "Adaptive Desktop", "Audio Reactive", "System Command Center", "Creative Layers", "Rory Signature"]
            check(JSON.stringify(cat.map(d => d.name)) === JSON.stringify(want), "the requested designs, in order")
            const res = {sticker: "a".repeat(64), gif: "b".repeat(64), stripes: "c".repeat(64)}
            const shapes = {}
            for (const c of cat) {
                const d = Designs.design(c.id, res)
                check(d.bars.length >= 1 && d.bars.some(b => !b.menu), c.id + ": has bars")
                check(!fails(() => E.normalizeBars(E.copy(d.bars))), c.id + ": validates")
                check(c.description.length > 40 && c.tags.length > 0 && c.tools.length > 1, c.id + ": description, tags and tools")
                // Sin motivos vegetales ni orientales en nombres, textos o descripciones.
                const t = textOf(d) + " " + c.description.toLowerCase()
                for (const w of ["flor", "hoja", "sakura", "cerezo", "pétalo", "bambú", "leaf", "flower", "petal", "blossom", "bamboo", "loto", "lotus"]) check(t.indexOf(w) < 0, c.id + ": no «" + w + "»")
                // Toda referencia a un menú apunta a un menú del propio diseño.
                const own = new Set(d.bars.map(b => b.id))
                for (const a of actionsOf(d.bars)) if (/^menu:(open|toggle)$/.test(a.do) && a.arg) check(own.has(a.arg) && d.bars.find(b => b.id === a.arg).menu, c.id + ": menu reference resolves")
                // Nada reserva espacio ni ejecuta órdenes; nada de sesión automática.
                check(d.bars.every(b => !b.reserve), c.id + ": no reserved space")
                check(actionsOf(d.bars).every(a => a.do !== "launch" || !/[;&|$`]/.test(a.arg)), c.id + ": no shell commands")
                for (const b of d.bars) if (b.fx && b.fx.rules) for (const r of b.fx.rules) for (const a of r.then) check(!(a.do === "action" && /^session:/.test(a.arg)), c.id + ": no automatic session action")
                // Estructura propia (no «el mismo diseño con otro color»).
                const sig = d.bars.map(b => [b.placement, b.edge, b.anchor, b.appearance.shape.kind, b.children.length, b.layers.length, b.menu ? 1 : 0].join(",")).join("|")
                check(!shapes[sig], c.id + ": distinct structure from " + shapes[sig]); shapes[sig] = c.id
            }
            // Cada diseño usa herramientas distintas: al menos 6 usan menús, 5 comportamientos, 3 capas de forma.
            const all = cat.map(c => Designs.design(c.id, res))
            check(all.filter(d => d.bars.some(b => b.menu)).length >= 9, "most designs bring their own menus")
            check(all.filter(d => d.bars.some(b => b.fx && (b.fx.rules.length || b.fx.states.length || b.fx.anims.length))).length >= 8, "behaviours used")
            check(all.filter(d => d.bars.some(b => b.layers.length > 2)).length >= 5, "shape/text/image layers used")
            check(Designs.design("creative-layers", res).bars[0].layers.some(l => l.kind === "image" && l.image.resource === res.gif), "creative layers uses the animated resource")
            check(Designs.design("glass-desktop", res).bars.some(b => b.backdrop.blur) && Designs.design("glass-desktop", res).bars.some(b => b.children.some(c => c.fx && c.fx.magnify.enabled)), "glass: real blur + magnifying dock")
            check(Designs.design("adaptive-desktop", res).bars[0].fx.visibility.exceptions.fullscreen === "hide", "adaptive: hides on fullscreen")
            check(Designs.design("dynamic-islands", res).bars.some(b => b.fx.rules.some(r => r.when.event === "internal.signal")) && Designs.design("dynamic-islands", res).bars.some(b => b.fx.rules.some(r => r.then.some(a => a.do === "signal.emit"))), "islands talk to each other")
            check(Designs.design("audio-reactive", res).bars[0].layers.filter(l => l.fx && l.fx.audio.length).length >= 5, "audio-reactive layers")
            check(Designs.design("minimal-black", "").bars[0].layers.length === 2 && Designs.design("minimal-black", "").bars[0].height <= 28, "minimal black stays minimal")
            return 30
        })
        // ---------- caché de validación: mismo resultado que validar de nuevo, sin guardar lo inválido
        steps.push(() => {
            const d = Designs.design("rory-signature", {})
            const a = E.normalizeBars(E.copy(d.bars))
            const b = E.normalizeBars(E.copy(d.bars))
            check(JSON.stringify(a) === JSON.stringify(b), "cached validation = fresh validation")
            a[0].name = "Otra"; const c = E.normalizeBars(E.copy(a))
            check(c[0].name === "Otra", "a changed bar is validated again")
            const bad = E.copy(d.bars); bad[0].height = 2
            check(fails(() => E.normalizeBars(E.copy(bad))) && fails(() => E.normalizeBars(E.copy(bad))), "an invalid bar fails every time (never cached)")
            const dup = E.copy(d.bars); dup[1].id = dup[0].id
            check(fails(() => E.normalizeBars(dup)), "duplicate ids still rejected with the cache")
            // Lo importado nunca aprovecha la caché: una barra con el mismo id que una ya
            // validada, pero manipulada, se valida entera y se rechaza.
            const known = E.normalizeBars(E.copy(d.bars))
            const evil = E.copy(known); evil[0].height = 2
            check(fails(() => E.readProfile(E.exportProfile("x", evil))), "import always fully validated (cache bypassed)")
            check(E.readProfile(E.exportProfile("x", known)).bars.length === known.length, "a valid import still reads")
            const x = E.normalizeBars(E.copy(d.bars)); x[0].layers.push(E.layer("shape"))
            const y = E.normalizeBars(E.copy(d.bars))
            check(y[0].layers.length === d.bars[0].layers.length, "results are independent copies (mutating one does not touch the cache)")
            return 30
        })
        // ---------- copia independiente de un perfil: identificadores nuevos y referencias remapeadas
        steps.push(() => {
            const d = Designs.design("dynamic-islands", {})
            const f = Designs.design("floating-modules", {})
            for (const src of [d, f]) {
                const copy = E.reidentifyProfile(src.bars)
                const oldIds = new Set(idsOf(src.bars)), newIds = idsOf(copy)
                check(newIds.filter(i => i !== "background" && i !== "content").every(i => !oldIds.has(i)), src.id + ": every id is new")
                check(!fails(() => E.normalizeBars(E.copy(copy))), src.id + ": the copy validates")
                const own = new Set(copy.map(b => b.id))
                for (const a of actionsOf(copy)) if (/^menu:(open|toggle)$/.test(a.do) && a.arg) check(own.has(a.arg), src.id + ": menu reference follows the copy")
                const again = E.reidentifyProfile(src.bars)
                check(idsOf(again).filter(i => i !== "background" && i !== "content").every(i => newIds.indexOf(i) < 0), src.id + ": two copies never share ids")
            }
            // Referencias de reglas/zonas a OTRA barra del perfil.
            const a = E.bar("A"), b = E.bar("B")
            a.fx = F.fxDefaults(true); b.fx = F.fxDefaults(true)
            const r = F.ruleDefaults("x"); r.then = [Object.assign(F.actionDefaults("bar.toggle"), {target: b.id})]; a.fx.rules = [r]
            const z = F.zoneDefaults("bar"); z.bar = a.id; b.fx.zones = [z]
            const w = M.make("custom-button"); w.actions = M.acts({left: {do: "bar:toggle", arg: b.id}}); a.children[0] = E.container("start", {children: [w]})
            const pair = E.reidentifyProfile(E.normalizeBars([a, b]))
            check(pair[0].fx.rules[0].then[0].target === pair[1].id, "rule target follows the copy")
            check(pair[1].fx.zones[0].bar === pair[0].id, "zone «from another bar» follows the copy")
            check(actionsOf(pair[0]).some(x => x.do === "bar:toggle" && x.arg === pair[1].id), "«show another bar» follows the copy")
            return 30
        })
        // ---------- importación: rutas locales y órdenes fuera, copias independientes
        steps.push(() => {
            const d = Designs.design("crimson-geometry", {})
            const evil = E.copy(d.bars)
            const img = E.layer("image", {name: "ruta"}); img.image.resource = "/home/otra/persona/foto.png"
            const img2 = E.layer("image", {name: "ruta2"}); img2.image.resource = "../../etc/passwd"
            const rel = E.copy(d.bars); rel[0].layers.push(img2)
            check(fails(() => E.readProfile(E.exportProfile("Relativa", rel))), "a relative/traversal path is rejected outright")
            evil[0].layers.push(img)
            evil[0].appearance.fill.type = "image"; evil[0].appearance.fill.image = "/etc/shadow"
            const lm = E.moduleNode("launcher", {launcher: "rm -rf ~"}); evil[0].children[0].children.push(lm)
            const read = E.readProfile(E.exportProfile("Malicioso", evil))
            check(read.sanitized >= 3, "dangerous refs/commands removed: " + read.sanitized)
            check(!JSON.stringify(read.bars).includes("/etc/") && !JSON.stringify(read.bars).includes("/home/otra") && !JSON.stringify(read.bars).includes("rm -rf"), "nothing dangerous survives")
            check(fails(() => E.readProfile("{\"format\":\"rory-bar-profile\",\"version\":4,\"name\":\"x\",\"bars\":[{\"id\":\"b\",\"type\":\"bar\",\"evil\":1}]}")), "manipulated profile rejected")
            check(fails(() => E.readProfile("no es json")) && fails(() => E.readProfile("{\"format\":\"otra-cosa\"}")), "garbage rejected")
            s.before = JSON.stringify(bars.document.working)
            s.layouts0 = bars.document.layouts.length
            const id1 = pm.importText(E.exportProfile("Importado", d.bars))
            const id2 = pm.importText(E.exportProfile("Importado", d.bars))
            check(id1 && id2 && id1 !== id2, "import twice → two profiles")
            const p1 = bars.document.layouts.find(p => p.id === id1), p2 = bars.document.layouts.find(p => p.id === id2)
            check(p1.name !== p2.name, "unique names: " + p1.name + " / " + p2.name)
            const i1 = idsOf(p1.bars).filter(i => i !== "background" && i !== "content"), i2 = new Set(idsOf(p2.bars))
            check(i1.every(i => !i2.has(i)) && i1.every(i => idsOf(d.bars).indexOf(i) < 0), "imported copies get fresh ids")
            check(JSON.stringify(bars.document.working) === s.before, "importing does not change what is on screen")
            pm.requestDelete(id1); pm.confirmDelete(true); pm.requestDelete(id2); pm.confirmDelete(true)
            check(bars.document.layouts.length === s.layouts0, "imported copies removed")
            return 30
        })
        // ---------- perfiles exportados por las fases 1–4 (archivos reales generados con su código)
        steps.push(() => {
            const dir = Quickshell.env("RORY_TEST_FIXTURES")
            const n0 = bars.document.layouts.length
            for (const f of ["fase1", "fase2", "fase3", "fase4"]) {
                const text = readText(dir + "/perfil-" + f + ".rorybar")
                check(text.length > 100, f + ": fixture present")
                const src = JSON.parse(text)
                check(src.name === "Perfil " + f && src.version === ({fase1: 2, fase2: 3, fase3: 4, fase4: 4})[f], f + ": the right file was read (" + src.name + ", v" + src.version + ")")
                const id = pm.importText(text)
                check(!!id, f + " (version " + src.version + ") imports: " + pm.error)
                const p = bars.document.layouts.find(x => x.id === id)
                // Cada perfil recibe además su barra principal (RoryBar), que no venía en el archivo.
                const got = p.bars.filter(b => !b.main)
                check(got.length === src.bars.length && got.every((b, i) => b.name === src.bars[i].name) && p.bars.filter(b => b.main).length === 1, f + ": every bar kept")
                check(got.every(b => src.bars.every(x => x.id !== b.id)), f + ": fresh ids")
                check(!fails(() => E.normalizeBars(E.copy(p.bars))), f + ": validates in phase 6")
                pm.requestDelete(id); pm.confirmDelete(true)
            }
            check(bars.document.layouts.length === n0, "old-format imports removed")
            return 30
        })
        // ---------- instalar diseños: copia independiente, nada activado ni asociado
        steps.push(() => {
            s.assoc = JSON.stringify(links.document)
            s.working = JSON.stringify(bars.document.working)
            s.wall = wallpaper.activeWallpaper
            s.profileId = bars.profileId
            s.layouts0 = bars.document.layouts.length
            s.made = {}
            for (const c of Designs.catalog()) if (!c.resources) pm.installDesign(c.id, id => { s.made[c.id] = id })
            return 400
        })
        steps.push(() => {
            check(Object.keys(s.made).length === 11 && Object.values(s.made).every(x => !!x), "11 designs installed synchronously: " + JSON.stringify(s.made))
            check(bars.document.layouts.length === s.layouts0 + 11, "11 new profiles")
            check(JSON.stringify(bars.document.working) === s.working && bars.profileId === s.profileId, "nothing activated: the screen composition is unchanged")
            check(JSON.stringify(links.document) === s.assoc && wallpaper.activeWallpaper === s.wall, "wallpaper and associations untouched")
            check(mm.instances.length === 0, "no menu opened")
            for (const id in s.made) {
                const p = bars.document.layouts.find(x => x.id === s.made[id])
                check(p.from === id && pm.designCopies(id).length === 1, id + ": tracked as an installed copy")
                const src = Designs.design(id, {})
                check(idsOf(p.bars).filter(i => i !== "background" && i !== "content").every(i => idsOf(src.bars).indexOf(i) < 0), id + ": installed copy has its own ids")
                const own = new Set(p.bars.map(b => b.id))
                for (const a of actionsOf(p.bars)) if (/^menu:(open|toggle)$/.test(a.do) && a.arg) check(own.has(a.arg), id + ": installed menu reference resolves")
            }
            // Una segunda copia es independiente de la primera.
            pm.installDesign("gothic-noir", id => { s.second = id })
            check(!!s.second && pm.designCopies("gothic-noir").length === 2, "a second copy")
            const a = bars.document.layouts.find(x => x.id === s.made["gothic-noir"]), b = bars.document.layouts.find(x => x.id === s.second)
            check(idsOf(a.bars).filter(i => i !== "background" && i !== "content").every(i => idsOf(b.bars).indexOf(i) < 0), "copies share no ids")
            // Duplicar = perfil normal, ya no cuenta como copia instalada del diseño (es tuyo).
            const dupId = pm.duplicateProfile(s.second)
            check(!!dupId && pm.designCopies("gothic-noir").length === 2 && bars.document.layouts.some(p => p.id === dupId), "duplicate is an independent profile")
            s.dup = dupId
            // Con recursos: Creative Layers importa a la biblioteca (temporal) sin duplicar.
            pm.installDesign("creative-layers", id => { s.creative = id })
            return 2500
        })
        steps.push(() => {
            check(!!s.creative, "creative layers installed (resources imported): " + pm.error + " " + pm.transferInfo)
            const p = bars.document.layouts.find(x => x.id === s.creative)
            const refs = []
            E.walkAllRefs(p.bars, r => refs.push(r))
            check(refs.length === 3 && refs.every(r => /^[0-9a-f]{64}$/.test(r) && !!bars.library.infoOf(r)), "its 3 resources are in the library: " + refs.length)
            s.libCount = Object.keys(bars.library.items).length
            pm.installDesign("creative-layers", id => { s.creative2 = id })
            return 2500
        })
        steps.push(() => {
            check(!!s.creative2 && Object.keys(bars.library.items).length === s.libCount, "second install reuses the same resources (no duplicates)")
            // Exportar la copia instalada a un .rorybar portátil…
            s.bundle = outDir + "/creative.rorybar"
            pm.exportFile(s.creative, s.bundle, ok => { s.exported = ok })
            return 2500
        })
        steps.push(() => {
            check(s.exported === true, "exported: " + pm.error)
            const text = readText(s.bundle)
            check(text.indexOf("/home/") < 0 && text.indexOf(Quickshell.env("HOME")) < 0, "the bundle has no home paths")
            const bundle = JSON.parse(text)
            check(bundle.format === "rory-bar-bundle" && Object.keys(bundle.resources).length === 3, "bundle with its 3 resources: " + bundle.format + " " + Object.keys(bundle.resources || {}).length + " " + text.length)
            s.bundleObj = bundle
            // …e importarlo en una biblioteca VACÍA (como en otro equipo).
            for (const sha in bars.library.items) bars.library.remove(sha)
            return 1500
        })
        steps.push(() => {
            check(Object.keys(bars.library.items).length === 0, "library emptied (isolated import)")
            pm.importFile(s.bundle, id => { s.imported = id })
            return 2500
        })
        steps.push(() => {
            check(!!s.imported, "portable import: " + pm.error)
            const p = bars.document.layouts.find(x => x.id === s.imported)
            const refs = []; E.walkAllRefs(p.bars, r => refs.push(r))
            check(refs.length === 3 && refs.every(r => !!bars.library.infoOf(r)), "resources restored from the bundle")
            const src = bars.document.layouts.find(x => x.id === s.creative)
            check(idsOf(p.bars).filter(i => i !== "background" && i !== "content").every(i => idsOf(src.bars).indexOf(i) < 0), "imported as an independent copy (new ids)")
            const strip = b => { const c = E.copy(b); const out = []; E.walk(c, n => out.push(n.type + ":" + n.name)); return out.join(",") + "|" + c.layers.map(l => l.kind + ":" + l.name + ":" + JSON.stringify(l.fx || null).length).join(",") }
            check(strip(p.bars[0]) === strip(src.bars[0]), "same composition: nodes, layers, animations")
            // Paquetes manipulados: recurso alterado, identificador con ruta, contenido ejecutable.
            const t = E.copy(s.bundleObj)
            const sha = Object.keys(t.resources)[0]
            t.resources[sha].data = "AAAA" + t.resources[sha].data.slice(4)
            t.resources["../../../etc/passwd"] = {ext: "png", data: "AAAA"}
            t.resources["d".repeat(64)] = {ext: "sh", data: Qt.btoa("#!/bin/sh\nrm -rf ~\n")}
            scratchFile.path = outDir + "/manipulado.rorybar"; scratchFile.setText(JSON.stringify(t))
            s.libBefore = Object.keys(bars.library.items).length
            pm.importFile(outDir + "/manipulado.rorybar", id => { s.tampered = id })
            return 2500
        })
        steps.push(() => {
            check(/se rechazaron 3 recursos/.test(pm.transferInfo), "tampered, path and executable entries rejected: " + pm.transferInfo)
            check(Object.keys(bars.library.items).length === s.libBefore, "nothing new stored from the tampered bundle")
            return 30
        })
        // ---------- seguridad durante la edición: los controles no ejecutan su acción
        steps.push(() => {
            const id = bars.createBar("empty", "Seguridad")
            bars.select(id, [])
            const c = bars.bar.children[0].id
            const off = M.make("poweroff")
            s.safe = {bar: id, w: bars.addWidget(off, c), wifi: bars.addWidget("ctl-wifi", c)}
            studioCtl.page = "taskbars"; studioCtl.barsTarget = "modular"
            bars.dragging = true          // «Editar en el escritorio»
            return 700
        })
        steps.push(() => {
            const sf = surfaceOf(s.safe.bar)
            check(!!sf && sf.editing, "the bar is in desktop-edit mode: " + (!!sf) + " page=" + studioCtl.page + " drag=" + bars.dragging + " locked=" + (sf && sf.bar.locked) + " studio=" + (sf && !!sf.studio))
            const n0 = sf.actionCount
            sf.runAction({do: "session:poweroff", arg: ""}, null, null)
            sf.runAction({do: "toggle:wifi", arg: ""}, null, null)
            sf.runAction({do: "media:toggle", arg: ""}, null, null)
            sf.runAction({do: "volume:up", arg: ""}, null, null)
            check(sf.actionCount === n0 && (!sf.menuHost || sf.menuHost.pendingAction === ""), "while editing, no action runs (power, Wi-Fi, media, volume)")
            const ctl = findAll(sf.contentItem, x => x.pendKey !== undefined && x.c)[0]
            check(!!ctl && ctl.editing, "controls know they are being edited")
            const w0 = bars.dataHub.pendingRevision
            ctl.activate(); ctl.send(false); ctl.pick(0)
            check(bars.dataHub.pendingRevision === w0, "editing a control sends nothing to the service")
            bars.dragging = false
            // Reglas: una acción de sesión nunca se ejecuta por un evento automático.
            check(F.explicitOnlyActions.indexOf("session:poweroff") >= 0 && F.explicitOnlyActions.indexOf("session:reboot") >= 0 && F.explicitOnlyActions.indexOf("session:logout") >= 0, "session actions need an explicit click")
            bars.removeBar(s.safe.bar)
            studioCtl.page = ""
            return 400
        })
        // ---------- editor: biblioteca de diseños (buscar, filtrar, instalar, gestionar)
        steps.push(() => {
            editor.category = "profiles"
            return 600
        })
        steps.push(() => {
            const lib = byName(editor, "barsDesignLibrary")
            check(!!lib && lib.visible, "design library visible in Perfiles")
            check(findAll(lib, x => /^design_/.test(x.objectName)).length === 12, "12 cards")
            lib.search = "gótic"
            return 300
        })
        steps.push(() => {
            const lib = byName(editor, "barsDesignLibrary")
            check(findAll(lib, x => /^design_/.test(x.objectName) && x.visible).length === 1, "search finds Gothic Noir")
            lib.search = ""; lib.tag = "minimalista"
            return 300
        })
        steps.push(() => {
            const lib = byName(editor, "barsDesignLibrary")
            const cards = findAll(lib, x => /^design_/.test(x.objectName))
            check(cards.length === 2 && cards.every(c => /minimal/.test(c.objectName)), "tag filter: the two minimal designs")
            lib.tag = ""
            s.n0 = pm.designCopies("minimal-white").length
            return 300
        })
        steps.push(() => {
            const btn = byName(editor, "designInstall_minimal-white")
            check(!!btn, "install button")
            btn.clicked()
            return 300
        })
        steps.push(() => {
            check(pm.designCopies("minimal-white").length === s.n0 + 1, "installed from the editor")
            check(/no se activó/i.test(pm.transferInfo), "says it was not activated")
            const card = byName(editor, "design_minimal-white")
            check(findAll(card, x => x.text !== undefined && /^Instalado: «/.test(String(x.text))).length >= 1, "installed copy listed on its card")
            const img = findAll(card, x => x.source !== undefined && /assets\/bar-designs\/minimal-white\.png$/.test(String(x.source)))[0]
            check(!!img, "real thumbnail wired")
            s.thumb = img
            return 1200
        })
        steps.push(() => {
            check(s.thumb.status === Image.Ready && s.thumb.implicitWidth > 100 && s.thumb.height > 20, "real thumbnail loaded and shown: status=" + s.thumb.status + " " + s.thumb.implicitWidth + "x" + s.thumb.height + " " + s.thumb.source)
            return 30
        })
        // Capturas del editor (renderizado real del componente, fuera de pantalla).
        steps.push(() => {
            const lib = byName(editor, "barsDesignLibrary")
            lib.grabToImage(r => r.saveToFile(outDir + "/editor-biblioteca-disenos.png"))
            const card = byName(editor, "design_minimal-white")
            card.grabToImage(r => r.saveToFile(outDir + "/editor-tarjeta-instalada.png"))
            return 800
        })
        // ---------- resistencia
        steps.push(() => {
            // Instalar y eliminar 20 veces: el catálogo y la biblioteca vuelven a su tamaño.
            const n0 = bars.document.layouts.length, lib0 = Object.keys(bars.library.items).length
            for (let i = 0; i < 20; i++) {
                let id = ""; pm.installDesign(["crimson-geometry", "floating-modules", "command-center", "rory-signature"][i % 4], x => { id = x })
                check(!!id, "install " + i); pm.requestDelete(id); pm.confirmDelete(true)
            }
            check(bars.document.layouts.length === n0 && Object.keys(bars.library.items).length === lib0, "20 install/delete cycles leave no trace")
            // Deshacer y rehacer 40 cambios.
            const id = bars.createBar("empty", "Historial"); bars.select(id, [])
            s.hist = id
            const start = JSON.stringify(bars.docOf(id))
            for (let i = 0; i < 40; i++) bars.setPath(id, i % 2 ? "height" : "margin", 20 + i)
            const end = JSON.stringify(bars.docOf(id))
            let u = 0; while (bars.undoStack.length && JSON.stringify(bars.docOf(id)) !== start && u < 100) { bars.undo(); u++ }
            check(JSON.stringify(bars.docOf(id)) === start, "undo back to the start (" + u + " steps)")
            let r = 0; while (bars.redoStack.length && r < 100) { bars.redo(); r++ }
            check(JSON.stringify(bars.docOf(id)) === end, "redo back to the end (" + r + " steps)")
            return 300
        })
        steps.push(() => {
            // Islas: 60 cambios de estado seguidos (interrupciones) y eventos simultáneos.
            const d = Designs.design("dynamic-islands", {})
            const list = E.reidentifyProfile(d.bars).map(b => b.menu ? b : Object.assign(b, {reserve: false}))
            console.log("MARK islands-load")
            bars.editWorking(l => { for (const b of list) l.push(b) })
            s.islands = list.map(b => b.id)
            return 900
        })
        steps.push(() => {
            const media = surfaceOf(s.islands[1])
            check(!!media && !!media.fxRun, "media island running")
            s.flip = 0
            console.log("MARK flips")
            return 30
        })
        // 60 cambios de estado cada 20 ms (más rápido que cualquier clic: interrumpe cada transición).
        for (let i = 0; i < 60; i++) steps.push(() => { surfaceOf(s.islands[1]).fxRun.setManual(s.flip++ % 2 ? "normal" : "expanded"); return 20 })
        steps.push(() => {
            console.log("MARK events")
            // Eventos simultáneos en las tres islas.
            const eng = bars.fxEngine
            for (let i = 0; i < 40; i++) eng.simulate({type: ["notif.new", "media.track", "internal.signal", "pointer.enter"][i % 4], bar: s.islands[i % 3], source: "@bar", name: "islas"}, null)
            return 2500
        })
        steps.push(() => {
            const media = surfaceOf(s.islands[1])
            check(media.fxRun.state === "normal" || media.fxRun.state === "expanded", "a consistent state after the burst: " + media.fxRun.state)
            console.log("MARK menus")
            // Menús: 50 aperturas y cierres sin esperar (servicios simulados).
            const m = bars.createMenu("Ráfaga"); s.burst = m
            for (let i = 0; i < 50; i++) { mm.open(m, {origin: "editor", sim: true}); if (i % 3) mm.close(m) }
            mm.closeAll(true)
            return 1500
        })
        steps.push(() => {
            check(mm.instances.length === 0 && !mm.surfaces[s.burst], "no menu surfaces left after the burst")
            // Cambio rápido de perfil: 20 cargas seguidas sin esperar.
            pm.installDesign("minimal-black", x => { s.pa = x }); pm.installDesign("gothic-noir", x => { s.pb = x })
            for (let i = 0; i < 20; i++) pm.load(i % 2 ? s.pa : s.pb)
            return 1500
        })
        steps.push(() => {
            check(bars.document.working.profile === s.pa && JSON.stringify(bars.document.working.bars.map(b => b.name)) === JSON.stringify(bars.document.layouts.find(p => p.id === s.pa).bars.map(b => b.name)), "the last profile wins after rapid switching")
            check(bars.surfaces.filter(x => !x.menuMode).length === bars.drawnBars.filter(b => !b.menu && b.enabled).length, "one surface per bar, none abandoned: " + bars.surfaces.length)
            check(mm.instances.length === 0, "switching closed every menu")
            pm.load("global")
            return 2500
        })
        steps.push(() => {
            check(!bars.fxEngine.running, "the scheduler stops when nothing animates (no timer left running)")
            return 30
        })
        // ---------- limpieza: borrar todas las copias instaladas devuelve el catálogo como estaba
        steps.push(() => {
            for (const p of bars.document.layouts.slice()) if (p.from || p.id === s.dup || p.id === s.imported) { pm.requestDelete(p.id); pm.confirmDelete(true) }
            check(bars.document.layouts.every(p => !p.from), "all installed copies deleted")
            check(bars.document.working.profile === "global", "back on the default profile")
            return 30
        })
    }
}
