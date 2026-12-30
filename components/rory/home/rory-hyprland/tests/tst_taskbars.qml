pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import "BarEngine.js" as E
import "TaskbarModel.js" as Legacy

// Rory Bar Studio fase 1 · motor modular: migración v1, barras múltiples,
// plantillas, geometría y superficies reales, regiones de entrada, árbol de
// contenedores/grupos/módulos, capas, bloqueo, historial, perfiles y
// persistencia. Fuera de pantalla, sobre una copia temporal.
ShellRoot {
    id: tests
    readonly property string first: "file:///tmp/rory-bar-first.png"
    readonly property string second: "file:///tmp/rory-bar-second.png"
    readonly property bool resumed: Quickshell.env("RORY_TASKBAR_PHASE") === "restart"
    property int checks: 0
    function check(value, message) { checks++; if (!value) throw new Error(message) }
    function find(item, name) {
        if (!item) return null
        if (item.objectName === name) return item
        for (const child of item.children ?? []) { const m = find(child, name); if (m) return m }
        return null
    }
    function count(item, name) {
        if (!item) return 0
        let n = item.objectName === name ? 1 : 0
        for (const child of item.children ?? []) n += count(child, name)
        return n
    }
    function inRects(sf, x, y) { return sf.inputRects.some(r => x >= r.x && x < r.x + r.width && y >= r.y && y < r.y + r.height) }
    function centerOf(sf, id) { const it = sf.nodeItems[id]; const p = it.mapToItem(sf.contentItem, it.width / 2, it.height / 2); return [p.x, p.y] }
    function surfacesOf(id) { return bars.surfaces.filter(s => s.barId === id) }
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
                if (!started) { started = true; tests.resumed ? tests.restartPhase() : tests.exercisePhase() }
                const step = tests.steps.shift()
                if (step) { const wait = step(); if (wait) interval = wait; return }
                console.log("TASKBAR_TEST_PASS " + (tests.resumed ? "restart" : "exercise") + " (" + tests.checks + " comprobaciones)")
                running = false; Qt.quit()
            } catch (e) { console.log("TASKBAR_TEST_FAIL " + e.message + "\n" + e.stack); running = false; Qt.quit() }
        }
    }

    function exercisePhase() {
        studioCtl.barsTarget = "modular"   // integración de RoryBar: estas pruebas editan barras modulares
        steps.push(() => {
            // Migración v1 → v2 (el ejecutor escribe un catálogo v1 con una barra).
            const doc = bars.document
            check(doc.version === 4 && doc.layouts[0].bars.filter(b => !b.main).length === 1 && doc.layouts[0].bars.filter(b => b.main).length === 1, "v1 catalog converted to v4 (fase 3) + main bar")
            const old = doc.layouts[0].bars.find(b => !b.main)
            check(old.id === "legacy" && old.name === "Anterior" && old.edge === "top" && old.type === "bar", "v1 bar keeps id, name and edge")
            const mods = old.children[0].children.map(n => n.module)
            check(JSON.stringify(mods) === JSON.stringify(["workspaces", "windows", "launcher", "clock", "audio", "battery", "network", "tray", "center"]), "v1 enabled modules kept in order: " + mods)
            check(old.children[0].children[8].props.config.width === 510, "v1 control center appearance kept")
            check(E.same(doc.working.bars, doc.layouts[0].bars) && !bars.dirty, "working composition = Global, nothing unsaved " + E.canon(doc.working.bars).length + " vs " + E.canon(doc.layouts[0].bars).length + " " + doc.working.profile + " " + E.canon(doc.working.bars).slice(0,300) + " ||| " + E.canon(doc.layouts[0].bars).slice(0,300))
            check(surfacesOf("legacy").length === Quickshell.screens.length, "migrated bar drawn on every screen")
            check(count(surfacesOf("legacy")[0].contentItem, "bar-module-clock") === 1 && count(surfacesOf("legacy")[0].contentItem, "bar-module-center") === 1, "existing modules rendered (shared services)")
            // Varias barras a la vez a partir de las plantillas (ejemplos editables).
            for (const p of E.presets) check(bars.createBar(p.id, p.name) !== "", "preset " + p.id + ": " + bars.error)
            check(bars.bars.length === 7 && new Set(bars.bars.map(b => b.id)).size === 7, "7 bars, unique ids")
            check(bars.dirty, "new bars are unsaved changes of the active profile")
            return 400
        })
        steps.push(() => {
            check(bars.surfaces.length === 7 * Quickshell.screens.length, "one surface per bar and screen (" + bars.surfaces.length + ")")
            const byName = n => bars.bars.find(b => b.name === n)
            const trad = surfacesOf(byName("Barra tradicional").id)[0]
            check(trad.anchors.bottom && trad.anchors.left && trad.anchors.right && !trad.anchors.top, "traditional: anchored to the bottom edge and both sides")
            check(trad.exclusiveZone === 40 && trad.implicitHeight === 40 && trad.layerName === "top", "traditional reserves its 40 px")
            const caps = surfacesOf(byName("Cápsulas independientes").id)[0]
            check(caps.exclusiveZone === 0 && !caps.hasFace, "capsules: transparent bar, no reserved space")
            const capBar = byName("Cápsulas independientes")
            const cc = capBar.children.map(c => centerOf(caps, c.id))
            check(caps.inputRects.length >= 3 && cc.every(p => inRects(caps, p[0], p[1])), "capsules: each capsule takes the pointer " + JSON.stringify(cc))
            check(!inRects(caps, (cc[0][0] + cc[1][0]) / 2, cc[0][1]) && !inRects(caps, cc[0][0], 1), "capsules: the gaps let the pointer through")
            check(trad.hasFace && inRects(trad, trad.barX + 4, trad.barY + 4) && inRects(trad, trad.barX + trad.barW - 4, trad.barY + trad.barH - 4), "traditional: the bar face takes the pointer")
            const flo = surfacesOf(byName("Barra flotante").id)[0]
            const sw = flo.output.width, sh = flo.output.height
            check(flo.anchors.top && flo.anchors.left && !flo.anchors.right && !flo.anchors.bottom, "floating: free rectangle")
            check(flo.implicitWidth === 560 && flo.implicitHeight === 44 && flo.margins.left === Math.round((sw - 560) / 2) && flo.margins.top === sh - 44 - 24, "floating: centered 24 px above the bottom, not full screen")
            const side = surfacesOf(byName("Barra lateral").id)[0]
            check(side.anchors.left && side.anchors.top && side.anchors.bottom && !side.anchors.right && side.implicitWidth === 48 + 8 && side.vertical, "side bar: vertical strip on the left edge")
            check(side.geo.bar.height === 520 && side.geo.bar.y === Math.round((sh - 520) / 2), "side bar does not take the whole height")
            check(!bars.surfaces.some(s => s.implicitWidth >= s.output.width && s.implicitHeight >= s.output.height), "no full-screen surface")
            const dock = surfacesOf(byName("Dock").id)[0]
            check(count(dock.contentItem, "bar-module-windows") === 1 && count(dock.contentItem, "bar-module-launcher") === 1, "dock modules rendered")
            // Visibilidad individual: una barra oculta no tiene superficie.
            bars.setBarVisible(byName("Dock").id, false)
            saved.dock = byName("Dock").id
            return 300
        })
        steps.push(() => {
            check(surfacesOf(saved.dock).length === 0 && bars.surfaces.length === 6 * Quickshell.screens.length, "hidden bar: surface destroyed")
            bars.setBarVisible(saved.dock, true)
            // Relación con las ventanas.
            const trad = bars.bars.find(b => b.name === "Barra tradicional").id
            bars.selected = trad
            check(bars.setPath(trad, "stacking", "below"), bars.error)
            check(bars.setPath(trad, "reserve", false), bars.error)
            saved.trad = trad
            return 300
        })
        steps.push(() => {
            const s = surfacesOf(saved.trad)[0]
            check(surfacesOf(saved.dock).length === Quickshell.screens.length, "shown again")
            check(s.layerName === "bottom" && s.exclusiveZone === 0, "below windows, no reserved space")
            bars.setPath(saved.trad, "stacking", "top"); bars.setPath(saved.trad, "reserve", true)
            check(s.layerName === "overlay" && s.exclusiveZone === 40, "always visible + reserve")
            // Duplicar: copia independiente de propiedades, contenedores, módulos y capas.
            bars.selected = saved.trad
            bars.addLayer("shape")
            const copyId = bars.duplicateBar(saved.trad)
            const a = bars.bars.find(b => b.id === saved.trad), b = bars.bars.find(b => b.id === copyId)
            const idsA = new Set(), idsB = new Set()
            E.walk(a, n => idsA.add(n.id)); E.walk(b, n => idsB.add(n.id))
            check(b.name === "Barra tradicional (copia)" && idsB.size === idsA.size && [...idsB].every(id => !idsA.has(id)) && b.layers.find(l => l.kind === "shape").id !== a.layers.find(l => l.kind === "shape").id && b.layers.some(l => l.id === "background"), "duplicate has new ids everywhere")
            bars.selected = copyId
            check(bars.setPath(b.children[0].id, "appearance.fill.color", "#112233"), bars.error)
            check(bars.bars.find(x => x.id === saved.trad).children[0].appearance.fill.color !== "#112233", "editing the copy leaves the original untouched")
            saved.copy = copyId
            // Reordenar, renombrar, eliminar.
            const before = bars.bars.findIndex(x => x.id === copyId)
            bars.moveBar(copyId, -1)
            check(bars.bars.findIndex(x => x.id === copyId) === before - 1, "reordered")
            check(bars.renameBar(copyId, "Mi barra"), bars.error)
            check(bars.removeBar(copyId) && !bars.bars.some(x => x.id === copyId), "removed")
            return 300
        })
        steps.push(() => {
            return 0 })
        steps.push(() => 1500)   // la superficie se libera de forma diferida
        steps.push(() => {
            check(surfacesOf(saved.copy).length === 0, "removed bar: no surface left " + JSON.stringify(surfacesOf(saved.copy).map(x => [x.barKey, x.barId, !!x.bar, x.visible])) + " bars=" + bars.bars.map(b => b.id).join(","))
            // Bloqueo: nada se edita hasta desbloquear.
            bars.selected = saved.trad
            check(bars.setBarLocked(saved.trad, true), bars.error)
            const trad = bars.bars.find(b => b.id === saved.trad)
            check(!bars.setPath(saved.trad, "height", 60) && bars.error.indexOf("Desbloquea") === 0, "locked bar refuses edits")
            check(!bars.addModule("clock"), "locked bar refuses new modules")
            check(bars.setBarLocked(saved.trad, false) && bars.setPath(saved.trad, "height", 48), "unlocked: editable again")
            // Árbol: contenedores, módulos independientes, grupos, elementos visuales.
            bars.selected = bars.bars.find(b => b.name === "Barra vacía").id
            const empty = bars.bar
            bars.selectedNode = empty.children[0].id
            const c1 = bars.addModule("clock"); bars.selectedNode = empty.children[0].id
            const c2 = bars.addModule("clock"); bars.selectedNode = empty.children[0].id
            check(c1 && c2 && c1 !== c2, "two clock modules")
            check(bars.setPath(c1, "props.date", false), bars.error)
            check(E.find(bars.bar, c2).props.date === true, "same module, independent options")
            const t = bars.addVisual("text"); const ic = bars.addVisual("icon"); bars.addVisual("separator"); bars.addVisual("spacer")
            check(bars.setPath(t, "props.text", "Hola") && E.find(bars.bar, t).props.text === "Hola", "text element")
            check(bars.setPath(ic, "appearance.fill.color", "#334455") && bars.bar.appearance.fill.color === "#231820", "element style does not depend on its container")
            const g = bars.groupNodes([c1, c2])
            check(g && E.find(bars.bar, g).type === "group" && E.find(bars.bar, g).children.length === 2 && E.parentOf(bars.bar, c1).id === g, "grouped")
            check(!bars.groupNodes([g, t]), "a group cannot contain a group")
            check(bars.ungroup(g) && E.parentOf(bars.bar, c1).id === empty.children[0].id, "ungrouped in place")
            const c3 = bars.addContainer()
            check(c3 && bars.bar.children.length === 2, "second container")
            bars.selectedNode = c3
            const tray = bars.addModule("tray")
            check(E.parentOf(bars.bar, tray).id === c3, "module added to the selected container")
            check(bars.moveNode(tray, -1) !== false && bars.duplicateNode(t) !== "", "move and duplicate nodes")
            check(!bars.setPath(saved.trad === bars.bar.id ? "" : bars.bar.id, "width", 5), "invalid value rejected")
            // Estados (base extensible): hover cambia el relleno.
            check(bars.setPath(c3, "states", {hover: {"fill.color": "#ff0000", "fill.opacity": 1}}), bars.error)
            check(E.resolve(E.find(bars.bar, c3), "hover").fill.color === "#ff0000" && E.resolve(E.find(bars.bar, c3), "normal").fill.color !== "#ff0000", "state overrides resolved")
            check(!bars.setPath(c3, "states", {hover: {nope: 1}}), "unknown state property rejected")
            saved.empty = bars.bar.id
            return 300
        })
        steps.push(() => {
            const s = surfacesOf(saved.empty)[0]
            check(count(s.contentItem, "bar-module-clock") === 2 && count(s.contentItem, "bar-module-tray") === 1, "new modules rendered")
            // Posición manual de contenedores y libre de la barra.
            check(bars.setPath(saved.empty, "distribution", "manual") && bars.setPath(bars.bar.children[1].id, "x", 300), bars.error)
            check(bars.setPath(saved.empty, "placement", "free") && bars.setPath(saved.empty, "anchor", "top-left") && bars.setPath(saved.empty, "x", 40) && bars.setPath(saved.empty, "y", 200), bars.error)
            // Capa que sobresale: la superficie crece, la entrada no.
            const l = bars.addLayer("shape")
            check(bars.setPath(l, "x", -30) && bars.setPath(l, "y", -20), bars.error)
            return 1000   // fuera de pantalla los lienzos se pintan por software
        })
        steps.push(() => {
            const s = surfacesOf(saved.empty)[0]
            check(s.margins.left === 10 && s.margins.top === 180 && s.implicitWidth === 720 + 30 && s.geo.bar.x === 30, "overflowing layer: surface grows around the bar " + JSON.stringify({l: s.margins.left, t: s.margins.top, w: s.implicitWidth, h: s.implicitHeight, bar: s.geo.bar, ov: E.overflow(bars.bar), lay: bars.bar.layers}))
            check(inRects(s, s.barX + 20, s.barY + 2) && inRects(s, s.barX + 2, s.barY + 22) && !inRects(s, 10, s.barY - 10) && s.barX === 30, "the decoration is outside the input region " + JSON.stringify([s.barX, s.barY, s.inputRects.slice(0, 3), s.inputRects.length]))
            const box = s.contentItem.children ? find(s.contentItem, "barFace") : null
            check(box && box.width === 720, "bar keeps its size")
            // Deshacer / rehacer.
            const n = bars.undoStack.length
            bars.undo()
            check(bars.redoStack.length === 1 && bars.undoStack.length === n - 1 && bars.bar.layers.find(l => l.kind === "shape").y === -2, "undo (the new layer starts centred: y = -2)")
            bars.redo()
            check(bars.bar.layers.find(l => l.kind === "shape").y === -20, "redo")
            // Perfiles: guardar como nuevo (composición completa de varias barras).
            const pm = bars.profileManager
            const count0 = bars.document.layouts.length
            const id = pm.createProfile("Mi escritorio")
            check(id && bars.document.layouts.length === count0 + 1 && pm.activeId === id && !pm.dirty, "save as new profile")
            check(links.taskbarProfile(tests.first) === id && bars.profileId === id, "used on the active wallpaper (Fondos y perfiles)")
            check(bars.document.layouts.find(p => p.id === id).bars.filter(b => !b.main).length === 7, "profile holds every bar")
            check(E.same(bars.document.layouts.find(p => p.id === "global").bars, bars.document.layouts.find(p => p.id === "global").bars) && bars.document.layouts.find(p => p.id === "global").bars.filter(b => !b.main).length === 1, "Global unchanged")
            bars.setPath(saved.empty, "height", 50)
            check(pm.dirty, "edit → unsaved changes")
            check(pm.saveProfile(id, false) && !pm.dirty, "save changes")
            bars.setPath(saved.empty, "height", 52)
            check(!pm.activateProfile("global") && !!pm.pendingChange, "loading with unsaved changes asks first")
            pm.resolvePending("cancel")
            check(bars.bar && E.find(bars.bars.find(b => b.id === saved.empty), saved.empty).height === 52, "cancel keeps the edit")
            pm.saveProfile(id, false)
            check(pm.duplicateProfile(id) !== "" && pm.renameProfile(id, "Mi escritorio A"), "duplicate and rename profiles")
            check(!pm.renameProfile(id, "Global") && pm.error !== "", "duplicate profile name refused")
            check(!pm.canDeleteProfile("global"), "Global cannot be deleted")
            const exported = pm.exportText(id)
            const back = pm.importText(exported)
            // Fase 6: importar crea una copia independiente con identificadores nuevos
            // (las referencias internas se reasignan): misma composición, otros ids.
            const imp = bars.document.layouts.find(p => p.id === back), src = bars.document.layouts.find(p => p.id === id)
            const canonIds = list => { const out = E.copy(list); let k = 0; const ren = {}
                const txt = JSON.stringify(out); const ids = []; for (const b of out) { ids.push(b.id); E.walk(b, x => ids.push(x.id)); E.walkLayers(b, l => ids.push(l.id)) }
                let t = txt; for (const i of ids) if (i && i !== "background" && i !== "content" && !(i in ren)) ren[i] = "#" + (k++)
                for (const i of Object.keys(ren).sort((a, b) => b.length - a.length)) t = t.split("\"" + i + "\"").join("\"" + ren[i] + "\"")
                return t }
            check(back && canonIds(imp.bars) === canonIds(src.bars), "export / import: same composition")
            check(imp.bars.filter(b => !b.main).every(b => src.bars.every(x => x.id !== b.id)), "export / import: fresh ids (la principal conserva su identidad fija)")
            check(pm.importText("{\"format\":\"rory-bar-profile\",\"version\":2,\"name\":\"x\",\"bars\":[{\"id\":\"b\",\"type\":\"bar\",\"name\":\"B\",\"width\":-1}]}") === "" && pm.error !== "", "invalid import refused")
            // Cambiar de fondo: el otro fondo usa Global.
            saved.profile = id
            bars.setPath(saved.empty, "height", 54)   // cambio sin guardar
            wallpaper.observedWallpaper = tests.second
            return 700
        })
        steps.push(() => {
            check(bars.profileId === "global" && bars.bars.length === 1 && bars.bars[0].id === "legacy", "second wallpaper: Global composition on screen")
            check(bars.document.layouts.find(p => p.id === saved.profile).bars.find(b => b.id === saved.empty).height === 54, "unsaved changes kept in their profile on the switch")
            check(bars.surfaces.length === Quickshell.screens.length, "only Global's bar drawn; other surfaces released")
            wallpaper.observedWallpaper = tests.first
            return 700
        })
        steps.push(() => {
            check(bars.profileId === saved.profile && bars.bars.length === 7 && !bars.dirty, "back: the profile's 7 bars")
            bars.selected = saved.empty
            bars.setPath(saved.empty, "height", 56)   // sin guardar, debe sobrevivir al reinicio
            check(bars.dirty, "unsaved before restart")
            return 200
        })
    }

    function restartPhase() {
        studioCtl.barsTarget = "modular"   // integración de RoryBar: estas pruebas editan barras modulares
        steps.push(() => 1800)   // asentamiento del primer arranque
        steps.push(() => {
            check(bars.document.version === 4 && bars.profileId !== "global", "restart: profile linked to the wallpaper (" + bars.profileId + ", " + wallpaper.activeWallpaper + ")")
            check(bars.bars.length === 7 && bars.dirty && bars.bars.find(b => b.height === 56), "restart: composition and unsaved change kept")
            check(bars.profileManager.activeProfile.name === "Mi escritorio A", "restart: renamed profile")
            return 400
        })
        steps.push(() => {
            check(bars.surfaces.length === 7 * Quickshell.screens.length, "restart: surfaces recreated (" + bars.surfaces.length + ")")
            return 100
        })
    }
}
