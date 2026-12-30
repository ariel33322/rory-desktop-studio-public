pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import "BarEngine.js" as E
import "BarGraphics.js" as G
import "BarDemos.js" as Demos

// Rory Bar Studio fase 2 · editor avanzado: formas, recortes (y su región de
// entrada), capas y grupos, puntos, estilos, alinear, selección múltiple,
// biblioteca de recursos, SVG seguro, demostraciones, exportación portátil,
// animaciones y efectos. Fuera de pantalla, sobre una copia temporal.
ShellRoot {
    id: tests
    readonly property string first: "file:///tmp/rory-bar2-first.png"
    readonly property string assets: Quickshell.env("RORY_TEST_ASSETS")
    property int checks: 0
    function check(value, message) { checks++; if (!value) throw new Error(message) }
    function count(item, name) {
        if (!item) return 0
        let n = item.objectName === name ? 1 : 0
        for (const child of item.children ?? []) n += count(child, name)
        return n
    }
    function findAll(item, pred, out) {
        out = out || []
        if (!item) return out
        if (pred(item)) out.push(item)
        for (const child of item.children ?? []) findAll(child, pred, out)
        return out
    }
    function inRects(sf, x, y) { return sf.inputRects.some(r => x >= r.x && x < r.x + r.width && y >= r.y && y < r.y + r.height) }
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
    TaskbarStore { id: bars; storagePath: "file://" + Quickshell.shellPath(".taskbars.ini"); associations: links; wallpaperSettings: wallpaper; crimson: crimson; studio: studioCtl }
    TaskbarHost { store: bars; studio: studioCtl; services: services; coverage: coverage }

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
                if (step) { const wait = step(); if (wait) interval = wait; return }
                console.log("BAR2_TEST_PASS (" + tests.checks + " comprobaciones)")
                running = false; Qt.quit()
            } catch (e) { console.log("BAR2_TEST_FAIL " + e.message + "\n" + e.stack); running = false; Qt.quit() }
        }
    }

    function plan() {
        // Integración de RoryBar: Studio abre por defecto la barra principal; estas pruebas editan barras modulares.
        studioCtl.barsTarget = "modular"
        // ---------- motor gráfico puro
        steps.push(() => {
            for (const k of G.shapeKinds.filter(k => k !== "svg")) {
                const s = G.shapeDefaults(k)
                if (k === "path") s.points = [{x: 0, y: 0, ix: 0, iy: 0, ox: 0, oy: 0}, {x: 1, y: 0, ix: 0, iy: 0, ox: 0, oy: 0}, {x: .5, y: 1, ix: 0, iy: 0, ox: 0, oy: 0}]
                check(G.shapePath(s, 100, 40).length > 1, "shape path: " + k)
            }
            const svg = G.shapeDefaults("svg"); svg.svg = [{d: "M0 0 L10 0 Q10 10 0 10 A5 5 0 0 1 0 0 Z", m: [1, 0, 0, 1, 0, 0]}]; svg.viewBox = [0, 0, 10, 10]
            check(G.shapePath(svg, 100, 100).length >= 4, "svg path parsed (M L Q A Z)")
            const a = G.appearanceDefaults(); a.fill.type = "solid"
            const hole = Object.assign(G.cut("circle", 100, 40), {x: 40, y: 10, width: 20, height: 20})
            a.cuts.push(hole)
            const prims = G.primitives(a, 100, 40, G.identity())
            check(!G.inside(prims, 50, 20) && G.inside(prims, 10, 20), "subtract: hole without pointer, rest with pointer")
            hole.enabled = false
            check(G.inside(G.primitives(a, 100, 40, G.identity()), 50, 20), "disabled cut: no hole (non destructive)")
            hole.enabled = true; hole.op = "intersect"
            const inter = G.primitives(a, 100, 40, G.identity())
            check(G.inside(inter, 50, 20) && !G.inside(inter, 10, 20), "intersect keeps only the common area")
            hole.op = "union"; hole.x = 90; hole.width = 40
            check(G.inside(G.primitives(a, 100, 40, G.identity()), 120, 20) && G.margin(a, 100, 40) >= 30, "union extends the silhouette")
            hole.op = "exclude"; hole.x = 80
            const ex = G.primitives(a, 100, 40, G.identity())
            check(!G.inside(ex, 90, 20) && G.inside(ex, 110, 20) && G.inside(ex, 50, 20), "exclude toggles the overlap")
            // Corte diagonal: la región de entrada sigue el borde inclinado por franjas.
            const d = G.appearanceDefaults(); d.fill.type = "solid"
            d.cuts.push(Object.assign(G.cut("diagonal", 200, 40), {x: 95, y: -20, width: 10, height: 80, rotation: 30}))
            const rects = G.regionRects(G.primitives(d, 200, 40, G.identity()), 2, 400)
            check(rects.length > 20 && !G.inside(G.primitives(d, 200, 40, G.identity()), 100, 20), "diagonal cut: staircase input region (" + rects.length + " rects)")
            // Recursos referenciados y recorrido de referencias.
            const demo = Demos.profiles({"bit-sticker.png": "a".repeat(64), "orbe.gif": "b".repeat(64), "rayas.png": "c".repeat(64)})
            check(demo.length === 7 && demo.every(p => p.bars.length >= 1), "7 demo profiles valid")
            check(E.resourcesOf(demo[3].bars).length === 2 && E.resourcesOf(demo[5].bars)[0] === "b".repeat(64), "demo resources referenced by hash")
            check(!JSON.stringify(demo).match(/flor|hoja|petal|leaf|sakura/i), "no floral or leaf decoration in demos")
            return 50
        })
        // ---------- almacén: capas, formas, recortes
        steps.push(() => {
            saved.bar = bars.createBar("floating", "Prueba F2")
            check(saved.bar, "bar created " + bars.error)
            bars.select(saved.bar, [])
            const layers0 = bars.bar.layers.map(l => l.kind)
            check(JSON.stringify(layers0) === JSON.stringify(["background", "content"]), "default layers: background, content")
            const b0 = bars.bar
            check(b0.appearance.effects.shadow.enabled === false && !b0.backdrop.blur && b0.appearance.cuts.length === 0, "no effects/blur/cuts applied by default")
            saved.shapes = G.shapeKinds.filter(k => k !== "svg").map(k => bars.addShape(k))
            check(saved.shapes.every(id => id) && bars.bar.layers.length === 2 + saved.shapes.length, "one layer per shape kind " + bars.error)
            check(bars.bar.layers.slice(2).every(l => l.kind === "shape"), "new layers go in front of the content")
            // Selección múltiple y propiedades compartidas.
            bars.select(saved.bar, saved.shapes.slice(0, 3))
            check(bars.selection.length === 3 && bars.selectedNode === saved.shapes[0], "multi-selection, first is primary")
            check(bars.setPathMany(bars.selection, "opacity", .5), bars.error)
            check(bars.bar.layers.filter(l => l.opacity === .5).length === 3, "edit applied to the whole selection")
            bars.toggleSelected(saved.bar, saved.shapes[1])
            check(bars.selection.length === 2 && bars.selection.indexOf(saved.shapes[1]) < 0, "ctrl-click toggles")
            // Alinear.
            bars.select(saved.bar, [saved.shapes[0]])
            check(bars.alignSelection("left") && Math.round(G.boxBounds(E.find(bars.bar, saved.shapes[0])).x) === 0, "align left to the bar")
            // Copiar / pegar estilo.
            check(bars.setPath(saved.shapes[0], "appearance.fill.type", "linear") && bars.setPath(saved.shapes[0], "appearance.effects.glow.enabled", true), bars.error)
            check(bars.copyStyle(saved.shapes[0]) && bars.pasteStyle([saved.shapes[1]]), "copy/paste style")
            const s1 = E.find(bars.bar, saved.shapes[1])
            check(s1.appearance.fill.type === "linear" && s1.appearance.effects.glow.enabled && s1.appearance.shape.kind === "capsule", "pasted fill/effects, own shape kept")
            // Grupos con transformación.
            check(bars.setPath(saved.shapes[2], "rotation", 30), bars.error)
            const before = E.layerMatrix(bars.bar, saved.shapes[2]).matrix
            const g = bars.groupLayers([saved.shapes[2], saved.shapes[3]])
            check(g && E.find(bars.bar, g).children.length === 2, "group created")
            const inGroup = E.layerMatrix(bars.bar, saved.shapes[2]).matrix
            check(before.every((v, i) => Math.abs(v - inGroup[i]) < .01), "grouping keeps positions on screen")
            check(bars.setPath(g, "rotation", 90) && bars.ungroupLayer(g), "rotate group and ungroup " + bars.error)
            const out = E.find(bars.bar, saved.shapes[2])
            check(Math.abs(out.rotation - 120) < .01 && !E.find(bars.bar, g), "ungroup applies the group transform")
            // Arrastrar en el panel de capas: meter en un grupo, sacar.
            const g2 = bars.groupLayers([saved.shapes[4]])
            check(bars.moveLayer(saved.shapes[5], g2, 0) && E.layerParent(bars.bar, saved.shapes[5]).id === g2, "drag a layer into a group")
            check(bars.moveLayer(saved.shapes[5], "", 2) && bars.bar.layers[2].id === saved.shapes[5], "drag a layer back below the others")
            check(!bars.moveLayer("content", g2, 0), "content cannot go into a group")
            check(!bars.removeNode("background") && bars.bar.layers.some(l => l.id === "background"), "background cannot be deleted")
            return 100
        })
        steps.push(() => {
            // Forma libre: convertir, puntos, curvas.
            const id = saved.shapes[0]
            check(bars.toPath(id) && E.find(bars.bar, id).appearance.shape.kind === "path", "convert to free shape")
            const n = E.find(bars.bar, id).appearance.shape.points.length
            bars.pointIndex = 0
            check(bars.addPoint(id) && E.find(bars.bar, id).appearance.shape.points.length === n + 1 && bars.pointIndex === 1, "add point")
            check(bars.togglePointCurve(id) && E.find(bars.bar, id).appearance.shape.points[1].ox !== 0, "segment becomes a curve")
            check(bars.togglePointCurve(id) && E.find(bars.bar, id).appearance.shape.points[1].ox === 0, "and straight again")
            check(bars.removePoint(id) && E.find(bars.bar, id).appearance.shape.points.length === n, "remove point")
            // Recortes en la barra.
            bars.select(saved.bar, [])
            saved.cut = bars.addCut("", "circle")
            check(saved.cut && bars.bar.appearance.cuts.length === 1 && bars.selection[0] === saved.cut, "cut added and selected")
            check(bars.setPath(saved.cut, "x", 100) && bars.setPath(saved.cut, "y", 4) && bars.setPath(saved.cut, "width", 36) && bars.setPath(saved.cut, "height", 36), bars.error)
            const dup = bars.duplicateNode(saved.cut)
            check(dup && bars.bar.appearance.cuts.length === 2, "duplicate cut")
            check(bars.removeNode(dup) && bars.bar.appearance.cuts.length === 1, "delete cut")
            const n0 = bars.undoStack.length
            bars.undo()
            check(bars.bar.appearance.cuts.length === 2, "undo restores the cut")
            bars.redo()
            check(bars.bar.appearance.cuts.length === 1 && bars.undoStack.length === n0, "redo")
            return 1000
        })
        steps.push(() => {
            const s = surfaceOf(saved.bar)
            check(s && s.hasFace, "surface drawn")
            const cx = s.barX + 118, cy = s.barY + 22
            check(!inRects(s, cx, cy) && inRects(s, s.barX + 40, cy), "the hole lets the pointer through " + JSON.stringify([cx, cy, s.inputRects.length]))
            check(count(s.contentItem, "barFace") === 1, "bar face rendered")
            bars.setPath(saved.cut, "enabled", false)
            return 1000
        })
        steps.push(() => {
            const s = surfaceOf(saved.bar)
            check(inRects(s, s.barX + 118, s.barY + 22), "disabled cut: pointer taken again")
            bars.setPath(saved.cut, "enabled", true)
            // Bloqueo.
            check(bars.setBarLocked(saved.bar, true) && !bars.addCut("", "rect") && !bars.addShape("rect"), "locked bar refuses cuts and layers")
            bars.setBarLocked(saved.bar, false)
            // Sustituir la barra completa (edición directa) se valida.
            const b = E.copy(bars.bar); b.width = 3
            check(!bars.replaceBar(saved.bar, b) && bars.bar.width !== 3, "replaceBar validates")
            const ok = E.copy(bars.bar); ok.width = 600
            check(bars.replaceBar(saved.bar, ok) && bars.bar.width === 600, "replaceBar applies")
            // Efectos sobre la barra (no aplicados solos, se activan a mano).
            check(bars.setPath(saved.bar, "appearance.effects.shadow.enabled", true) && bars.setPath(saved.bar, "appearance.effects.neon.enabled", true), bars.error)
            check(bars.setPath(saved.bar, "appearance.stroke.enabled", true) && bars.setPath(saved.bar, "appearance.stroke.style", "dashed") && bars.setPath(saved.bar, "appearance.stroke.sides.top", false), bars.error)
            check(!bars.setPath(saved.bar, "appearance.fill.type", "plasma"), "unknown fill rejected")
            check(!bars.setPath(saved.bar, "appearance.fill.image", "../../etc/passwd"), "unsafe resource path rejected")
            // Texto.
            saved.text = bars.addLayer("text")
            check(bars.setPath(saved.text, "text.text", "Hola F2") && bars.setPath(saved.text, "text.outline.enabled", true), bars.error)
            // Biblioteca: importar los recursos propios (asíncrono).
            bars.library.importFiles([assets + "/bit-sticker.png", assets + "/orbe.gif", assets + "/bit-sticker.png"], (ok, map) => { saved.imported = ok; saved.map = map })
            return 2500
        })
        steps.push(() => {
            check(saved.imported && saved.imported.length === 3 && saved.imported[0] === saved.imported[2], "import + dedupe by content")
            check(Object.keys(bars.library.items).length === 2, "library holds 2 unique resources")
            const gif = saved.map[assets + "/orbe.gif"]
            check(bars.library.items[gif].animated && bars.library.items[gif].frames === 24, "GIF detected as animated (24 frames)")
            check(bars.library.url(gif).indexOf(bars.library.dir) === 7, "library copy, not the original path")
            saved.gif = gif
            saved.png = saved.map[assets + "/bit-sticker.png"]
            bars.select(saved.bar, [])
            saved.img = bars.addLayer("image", {width: 64, height: 64, x: 20, y: -30})
            check(bars.setPath(saved.img, "image.resource", gif), bars.error)
            saved.sticker = bars.addLayer("image", {width: 70, height: 70, x: -20, y: -50})
            check(bars.setPath(saved.sticker, "image.resource", saved.png), bars.error)
            const uses = bars.library.usage()
            check(uses[gif] && uses[gif].indexOf("en pantalla") >= 0, "usage tracked")
            // SVG malicioso como forma.
            bars.library.svgShape(Quickshell.env("RORY_TEST_SVG"), r => saved.svg = r)
            return 2000
        })
        steps.push(() => {
            const s = surfaceOf(saved.bar)
            const anims = findAll(s.contentItem, i => i.frameCount !== undefined && i.currentFrame !== undefined && i.paused !== undefined)
            check(anims.length === 1 && anims[0].playing && anims[0].frameCount === 24, "GIF plays for real (" + anims.length + ")")
            saved.frame0 = anims[0].currentFrame
            check(s.geo.bar.y >= 50, "sticker overflows above the bar: surface grows (" + JSON.stringify(s.geo.bar) + ")")
            check(!inRects(s, s.barX + 10, s.barY - 30), "decoration sticker lets the pointer through")
            check(saved.svg && saved.svg.ok && saved.svg.svg.length === 1, "SVG shape: only vector paths, scripts discarded")
            check(bars.setSvgShape(saved.shapes[6], saved.svg) && E.find(bars.bar, saved.shapes[6]).appearance.shape.kind === "svg", "SVG imported as a shape")
            return 700
        })
        steps.push(() => {
            const s = surfaceOf(saved.bar)
            const a = findAll(s.contentItem, i => i.frameCount !== undefined && i.currentFrame !== undefined && i.paused !== undefined)[0]
            check(a.currentFrame !== saved.frame0, "GIF frames advance")
            check(bars.setPath(saved.img, "image.anim.playing", false) && bars.setPath(saved.img, "image.anim.frame", 5), bars.error)
            return 400
        })
        steps.push(() => {
            const s = surfaceOf(saved.bar)
            const a = findAll(s.contentItem, i => i.frameCount !== undefined && i.currentFrame !== undefined && i.paused !== undefined)[0]
            check(!a.playing && a.currentFrame === 5, "paused on the chosen static frame (" + a.currentFrame + ")")
            // Ocultar la barra destruye su superficie (no sigue animando).
            bars.setBarVisible(saved.bar, false)
            return 1500
        })
        steps.push(() => {
            check(!surfaceOf(saved.bar), "hidden bar: surface and animation gone")
            bars.setBarVisible(saved.bar, true)
            // Perfiles: exportación portátil y reimportación.
            const pm = bars.profileManager
            saved.profile = pm.createProfile("F2 exportable")
            check(saved.profile, "profile saved " + pm.error)
            pm.exportFile(saved.profile, Quickshell.env("RORY_TEST_OUT") + "/f2.rorybar", ok => saved.exported = ok)
            return 2500
        })
        steps.push(() => {
            check(saved.exported === true, "portable export written: " + bars.profileManager.transferInfo + " " + bars.profileManager.error)
            // Simular otra máquina: se borra la copia de la biblioteca y se reimporta el paquete.
            bars.library.remove(saved.gif, ok => saved.removed = ok)
            return 1500
        })
        steps.push(() => {
            check(saved.removed && !bars.library.items[saved.gif], "resource deleted from the library (only the copy)")
            bars.profileManager.importFile(Quickshell.env("RORY_TEST_OUT") + "/f2.rorybar", id => saved.reimported = id)
            return 2500
        })
        steps.push(() => {
            check(saved.reimported, "bundle imported: " + bars.profileManager.error)
            const p = bars.document.layouts.find(x => x.id === saved.reimported)
            check(p && p.name !== "F2 exportable" && E.resourcesOf(p.bars).indexOf(saved.gif) >= 0, "imported as a NEW profile, same resource hashes")
            check(!!bars.library.items[saved.gif], "resources restored from the bundle")
            check(bars.profileManager.activeId === saved.profile, "import does not activate the profile")
            bars.profileManager.importFile(Quickshell.env("RORY_TEST_BAD"), id => saved.bad = id)
            return 1500
        })
        steps.push(() => {
            check(saved.bad === "", "tampered bundle with unsafe profile refused")
            const before = bars.document.layouts.length, active = bars.profileManager.activeId
            bars.profileManager.installDemos(made => saved.demos = made)
            saved.layouts0 = before; saved.active0 = active
            return 3000
        })
        steps.push(() => {
            check(saved.demos && saved.demos.length === 7 && bars.document.layouts.length === saved.layouts0 + 7, "7 demo profiles installed")
            check(bars.profileManager.activeId === saved.active0, "demos are not activated")
            const gifDemo = bars.document.layouts.find(p => p.id === saved.demos[5])
            check(E.resourcesOf(gifDemo.bars).every(sha => bars.library.items[sha]), "demo resources are in the library")
            // Cargar una demo y comprobar que se dibuja.
            check(bars.profileManager.saveProfile(saved.profile, false) && bars.profileManager.load(saved.demos[6]), "load the multi-bar demo " + bars.profileManager.error)
            return 2500
        })
        steps.push(() => {
            check(bars.bars.length === 3 && bars.surfaces.length === 3 * Quickshell.screens.length, "multi-bar demo: 3 surfaces")
            const v = bars.bars.find(b => b.orientation === "vertical")
            check(v && surfaceOf(v.id).vertical, "vertical side bar")
            check(bars.bars.some(b => b.backdrop.blur === false), "demo bars do not force blur")
            return 100
        })
    }
}
