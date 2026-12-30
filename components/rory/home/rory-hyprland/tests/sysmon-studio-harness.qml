import QtQuick
import Quickshell
import Quickshell.Io
import "SysMonStudio.js" as M
import "decor"

// Rory System Monitor Studio harness (offscreen, temporary copy). The collector
// is disabled; deterministic samples are fed to the shared service.
ShellRoot {
    id: root
    readonly property string phase: Quickshell.env("SYSMON_STUDIO_PHASE") || "compat"
    readonly property string out: Quickshell.env("SYSMON_STUDIO_OUT") || "/tmp"
    readonly property string theme: Quickshell.env("SYSMON_STUDIO_THEME") || "sakura"
    property var failures: []
    property int checks: 0
    property var steps: []
    property var lines: []
    property string savedA: ""
    readonly property var overlay: overlays.instances.length ? overlays.instances[0] : null
    readonly property var layer: layers.instances.length ? layers.instances[0] : null
    readonly property var editor: editors.instances.length ? editors.instances[0] : null
    function check(value, message) { checks++; if (!value) { failures = failures.concat([message]); console.warn("CHECK FAILED:", message) } }
    function descendants(item) { let list = [item]; for (const c of (item.children || [])) list = list.concat(descendants(c)); if (item.contentItem && item.contentItem !== item && list.indexOf(item.contentItem) < 0) list = list.concat(descendants(item.contentItem)); return list }
    function named(item, name) { return descendants(item).find(i => i.objectName === name) || null }
    function run() {
        if (!steps.length) { finish(); return }
        const step = steps.shift()
        let wait = 0
        try { wait = step() || 0 } catch (e) { check(false, "exception: " + e.message + " " + e.stack) }
        pause.interval = Math.max(30, wait)
        pause.restart()
    }
    Timer { id: pause; repeat: false; onTriggered: root.run() }
    function grab(item, name) { item.grabToImage(result => result.saveToFile(root.out + "/" + name + ".png")); return 300 }
    function finish() {
        console.warn(failures.length ? "SYSMON_STUDIO_FAIL " + JSON.stringify(failures) : "SYSMON_STUDIO_PASS " + phase + " (" + checks + " comprobaciones)")
        Qt.quit()
    }
    function feed(from, count) { for (let i = from; i < Math.min(lines.length, from + count); ++i) sysmon.ingest(lines[i]) }
    function writeInfo(name, value) { info.path = root.out + "/" + name + ".json"; info.setText(JSON.stringify(value)) }

    FileView { id: fixture; path: Quickshell.env("SYSMON_STUDIO_FIXTURE"); blockLoading: true }
    FileView { id: info; blockLoading: true; atomicWrites: false }

    QtObject {
        id: fakeStudio
        property var targetScreen: Quickshell.screens[0]
        property string roryBarTheme: root.theme
        property bool monitorOpen: false
        // Same shape as StudioController.roryCrimsonInputs.
        property var roryCrimsonInputs: QtObject {
            property var pending: []
            property bool restoring: false
            function beginTransaction() {}
            function endTransaction() {}
            function setInputPending(item, dirty) { pending = pending.filter(i => i && i !== item); if (dirty) pending = pending.concat([item]) }
            function finish() { for (const i of pending.slice()) if (i && i.finishForProfile) i.finishForProfile() }
        }
        property var monitorService: null
        property var destinations: [{id: "monitorStudio", title: "Monitor de rendimiento"}]
        function open() {}
        function closeMonitor() { monitorOpen = false }
        function home() {}
    }
    QtObject { id: wallpaperSettings; property string activeWallpaper: "file:///tmp/fondo-a.png" }
    SysMonService {
        id: sysmon
        storagePath: "file://" + Quickshell.shellPath(".studio-settings.ini")
        disabledByTest: !root.phase.startsWith("perf") || Quickshell.env("SYSMON_FREEZE") === "1"
        monitorShown: false
        overlayShown: sysmon.settings.overlayEnabled && !monitorStudio.replacesLegacy
        studioShown: monitorStudio.layerShown
        studioNeed: monitorStudio.needCats
        studioRates: monitorStudio.rates
        studioInterval: monitorStudio.interval
        designer: monitorStudio
    }
    SysMonStudioSettings {
        id: monitorStudio
        storagePath: "file://" + Quickshell.shellPath(".studio-settings.ini")
        service: sysmon
        studio: fakeStudio
        wallpaperSettings: wallpaperSettings
    }
    Variants { id: overlays; model: Quickshell.screens; SysMonOverlay { studio: fakeStudio; service: sysmon; replaced: monitorStudio.replacesLegacy } }
    Variants { id: layers; model: monitorStudio.view ? Quickshell.screens : []; SysMonStudioLayer { studio: fakeStudio; monitor: monitorStudio } }
    Variants { id: editors; model: monitorStudio.editorUsed ? Quickshell.screens : []; SysMonStudioEditor { studio: fakeStudio; monitor: monitorStudio } }

    Component.onCompleted: { lines = fixture.text().split("\n").filter(l => l.trim()); Qt.callLater(start) }

    // --------------------------------------------------------------- helpers
    function itemFor(id) {
        const rep = named(layer.contentItem, "monitorStudioElements")
        const d = monitorStudio.view
        const i = d ? d.elements.findIndex(e => e.id === id) : -1
        return rep && i >= 0 ? rep.itemAt(i) : null
    }
    function metricEl(id, metric, arg, view, extra) {
        const e = M.elementDefaults("metric")
        e.id = id; e.metric = metric; e.arg = arg || ""; e.view = view; e.x = 40; e.y = 60
        return Object.assign(e, extra || {})
    }
    function designWith(elements, extra) {
        const d = M.docDefaults()
        d.elements = elements
        return JSON.stringify(M.normalize(Object.assign(d, extra || {})))
    }

    function start() {
        check(lines.length > 10, "fixture loaded (" + lines.length + " lines)")
        feed(0, 1)   // hello
        if (phase === "compat") compat()
        else if (phase === "render") render()
        else if (phase === "behaviour") behaviour()
        else if (phase === "persist") persist()
        else if (phase === "editor") editorPhase()
        else if (phase.startsWith("perf")) { perf(phase.slice(5)); return }
        run()
    }

    // Original overlay vs the migrated design, same samples, same theme.
    function compat() {
        steps.push(() => {
            check(monitorStudio.designData === "", "no design stored: original monitor in use")
            check(!monitorStudio.replacesLegacy && !monitorStudio.layerShown, "studio inactive without a design")
            check(overlay.visible, "original overlay visible")
            check(!layer, "studio layer not even created")
            feed(1, lines.length - 1)
            return 500
        })
        steps.push(() => grab(overlay.contentItem, "legacy"))
        steps.push(() => {
            writeInfo("legacy", {w: overlay.width, h: overlay.height, screenW: Quickshell.screens[0].width,
                marginX: sysmon.settings.overlayMarginX, marginY: sysmon.settings.overlayMarginY, corner: sysmon.settings.overlayCorner})
            const need = sysmon.config().need
            check(need === null, "original consumers ask for every sensor (need null)")
            monitorStudio.designData = JSON.stringify(monitorStudio.legacyDraft())
            return 600
        })
        steps.push(() => {
            check(monitorStudio.active, "migrated design active")
            check(!overlay.visible, "original overlay replaced")
            check(layer.visible, "studio layer visible")
            const cfg = sysmon.config()
            check(Array.isArray(cfg.need) && cfg.need.indexOf("cpu") >= 0 && cfg.need.indexOf("fans") < 0 && cfg.need.indexOf("power") < 0, "studio asks only for used sensors: " + JSON.stringify(cfg.need))
            writeInfo("studio", {x: layer.bounds.x, y: layer.bounds.y, w: layer.width, h: layer.height})
            return grab(layer.contentItem, "studio")
        })
        steps.push(() => { monitorStudio.restoreOriginal(); return 300 })
        steps.push(() => {
            check(monitorStudio.designData === "" && overlay.visible && !layer, "restore original brings back the original overlay (studio surfaces released)")
            return 100
        })
    }

    // Every representation, every state, render without errors; images for review.
    function render() {
        const els = []
        let x = 30, y = 40
        for (const v of M.VIEWS) {
            const e = metricEl("v_" + v.id, "cpu.total", "", v.id, {x: x, y: y})
            e.width = ["ring", "arc", "segarc", "needle"].indexOf(v.id) >= 0 ? 110 : v.id === "vbar" ? 18 : M.isHistory(v.id) ? 200 : 150
            e.height = ["ring", "arc", "segarc", "needle"].indexOf(v.id) >= 0 ? 110 : v.id === "vbar" ? 100 : M.isHistory(v.id) ? 60 : 12
            M.applyView(e, v.id)
            e.x = x; e.y = y
            e.labels.name.text = v.name
            if (v.id === "segments" || v.id === "segarc") { e.color.mode = "value"; e.color.scope = "segment" }
            if (v.id === "area") { e.history.grid = true; e.history.smooth = true }
            if (v.id === "ring") { e.neon.enabled = true; e.shadow.enabled = true }
            els.push(e)
            x += 260; if (x > 600) { x = 30; y += 175 }
        }
        y += 175
        const panelBg = M.elementDefaults("panel"); panelBg.id = "bg"; panelBg.x = 0; panelBg.y = 0; panelBg.width = 800; panelBg.height = 1400; panelBg.fill.color = "#ff15101a"; panelBg.stroke.enabled = false
        els.unshift(panelBg)
        els.push(metricEl("zero", "gpu.util", "card0", "text", {x: 30, y: y}))
        els.push(metricEl("na", "disk.temp", "sda", "text", {x: 300, y: y}))
        els.push(metricEl("susp", "gpu.temp", "card0", "text", {x: 570, y: y}))
        els.push(metricEl("igpu", "gpu.temp", "card1", "text", {x: 840, y: y}))
        const t = M.elementDefaults("text"); t.id = "tok"; t.x = 1100; t.y = y; t.text = "RAM {mem.used} · ↓ {net.rx:wlp3s0}[ · {bat.power}]"
        els.push(t)
        steps.push(() => { feed(1, 30); monitorStudio.designData = designWith(els); return 800 })
        steps.push(() => {
            check(layer.visible, "layer visible with a design")
            for (const v of M.VIEWS) check(!!itemFor("v_" + v.id), "rendered " + v.id)
            const zero = itemFor("zero"), na = itemFor("na"), igpu = itemFor("igpu")
            check(zero && zero.res.state === "ok" || zero && zero.res.state === "suspended", "dGPU util resolved: " + (zero ? zero.res.state : "?"))
            check(na && na.res.state === "na" && na.valueString === "N/D", "SATA disk temperature not available: " + (na ? na.res.state + "/" + na.valueString : "?"))
            check(igpu && igpu.res.state === "na", "integrated GPU has no temperature sensor")
            const tok = itemFor("tok")
            const filled = M.fillTokens(t.text, monitorStudio.sample, monitorStudio.ctx, t)
            check(!!tok && /^RAM \d/.test(filled) && filled.indexOf("{") < 0, "tokens filled: " + filled)
            return grab(layer.contentItem, "render-active")
        })
        // NVIDIA suspended: zero vs suspended must differ; the collector is not asked for it.
        steps.push(() => {
            const s = JSON.parse(lines[lines.length - 1])
            for (const g of s.gpus) if (g.kind === "dedicated") Object.assign(g, {state: "suspended", util: 0, temp: null, freq: null, memUsed: null, runtime: "suspended"})
            sysmon.ingest(JSON.stringify(s))
            return 300
        })
        steps.push(() => {
            const susp = itemFor("susp"), zero = itemFor("zero")
            check(susp && susp.res.state === "suspended" && susp.valueString === "Reposo", "suspended dGPU shows its own state: " + (susp ? susp.res.state + "/" + susp.valueString : "?"))
            check(zero && zero.res.state === "suspended", "suspended util is not reported as a measured zero")
            return grab(layer.contentItem, "render-suspended")
        })
    }

    // Thresholds with hysteresis, colour by value, animations and triggers.
    function behaviour() {
        const bar = metricEl("bar", "cpu.total", "", "hbar", {width: 200, height: 12})
        bar.color.mode = "value"; bar.hysteresis = 5; bar.transition = 0; bar.color.transition = "instant"
        const ring = metricEl("ring", "cpu.total", "", "ring", {x: 400, width: 100, height: 100})
        const d = JSON.parse(designWith([bar, ring]))
        d.assignments = [
            {id: "s1", enabled: true, anim: "pulse", targets: ["ring"], source: "", trigger: "above", interval: 10, params: Object.assign(M.paramsDefaults("pulse"), {threshold: 80})},
            {id: "s2", enabled: true, anim: "colorShift", targets: ["bar"], source: "", trigger: "manual", interval: 10, params: M.paramsDefaults("colorShift")},
            {id: "s3", enabled: true, anim: "breathe", targets: ["bar"], source: "", trigger: "loop", interval: 10, params: M.paramsDefaults("breathe")}]
        let s
        function sampleWith(v) { s = JSON.parse(lines[2]); s.cpu.total = v; sysmon.ingest(JSON.stringify(s)) }
        steps.push(() => { monitorStudio.designData = JSON.stringify(M.normalize(d)); sampleWith(50); return 500 })
        steps.push(() => {
            const it = itemFor("bar")
            check(it && it.bandIndex === 1, "50 % in band 40–70: " + (it ? it.bandIndex : "?"))
            check(it && String(it.fillColor) === String(Qt.color("#ffd166")), "colour by value is yellow: " + (it ? it.fillColor : ""))
            check(layer.runs.some(r => r.aid === "s3"), "loop animation running")
            sampleWith(72); return 200
        })
        steps.push(() => { check(itemFor("bar").bandIndex === 2, "72 % rises to band 70–90"); sampleWith(68); return 200 })
        steps.push(() => { check(itemFor("bar").bandIndex === 2, "68 % stays (hysteresis 5)"); sampleWith(64); return 200 })
        steps.push(() => { check(itemFor("bar").bandIndex === 1, "64 % falls below 70 − 5"); sampleWith(85); return 100 })
        steps.push(() => {
            check(layer.runs.some(r => r.aid === "s1"), "crossing 80 % starts the threshold animation")
            check(Math.abs(itemFor("ring").res.v - 85) < 1e-9, "animations never alter the measured value")
            monitorStudio.play("s2")
            return 150
        })
        steps.push(() => {
            check(layer.runs.length >= 2, "simultaneous animations: " + layer.runs.length)
            const design = monitorStudio.designData
            monitorStudio.stopAll()
            check(monitorStudio.designData === design, "stopping animations leaves the design untouched")
            return 200
        })
        steps.push(() => {
            check(!layer.runs.some(r => r.aid === "s1" || r.aid === "s2"), "stop cancels the running animations")
            sampleWith(86); return 200
        })
        steps.push(() => { check(!layer.runs.some(r => r.aid === "s1"), "no re-trigger while above threshold"); sampleWith(70); return 200 })
        steps.push(() => { sampleWith(90); return 200 })
        steps.push(() => { check(layer.runs.some(r => r.aid === "s1"), "re-armed after falling below threshold − hysteresis"); return 100 })
        // No continuous loop without animations.
        steps.push(() => { monitorStudio.designData = designWith([metricEl("still", "cpu.total", "", "hbar")]); return 1500 })
        steps.push(() => { check(!layer.ticking, "no frame loop for a static design (tweens " + layer.tweens + ", runs " + JSON.stringify(layer.runs.map(r => r.aid)) + ")"); return 100 })
    }

    // Persistence, profiles, import/export validation, wallpaper link, undo/redo.
    function persist() {
        steps.push(() => {
            feed(1, 5)
            monitorStudio.openEditor(Quickshell.screens[0], "")
            check(monitorStudio.designData === "", "opening the editor stores nothing: " + monitorStudio.designData.slice(0, 120))
            check(monitorStudio.view && monitorStudio.view.elements.length > 5, "editor shows the original monitor as indicators")
            const first = monitorStudio.view.elements.find(e => e.kind === "metric").id
            monitorStudio.setElements([first], "labels.value.size", 20)
            check(monitorStudio.active, "first change stores the design")
            monitorStudio.undo()
            check(monitorStudio.designData === "" && !monitorStudio.active, "undo returns to the original monitor")
            monitorStudio.redo()
            check(monitorStudio.active, "redo")
            const id = monitorStudio.saveProfile("Prueba")
            check(monitorStudio.profiles.length === 1, "profile saved")
            const text = monitorStudio.exportText(id)
            const back = monitorStudio.importText(text)
            check(monitorStudio.profiles.length === 2 && back !== id, "profile exported and imported")
            let rejected = 0
            for (const bad of ['{"format":"x"}', '{"format":"rory-monitor-profile","design":{"elements":[{"kind":"script","text":"Qt.quit()"}]}}', "no-json",
                               JSON.stringify({format: "rory-monitor-profile", design: {version: 999}})]) {
                try { monitorStudio.importText(bad) } catch (e) { rejected++ }
            }
            check(rejected >= 3, "invalid profiles rejected (" + rejected + ")")
            const evil = JSON.parse(text)
            evil.design.elements[0].source = "http://example.com/x.png"
            evil.design.elements[0].kind = "image"
            evil.design.elements[0].onClicked = "Qt.quit()"
            const eid = monitorStudio.importText(JSON.stringify(evil))
            const stored = monitorStudio.profiles.find(p => p.id === eid).design.elements[0]
            check(stored.source === "" && stored.onClicked === undefined, "remote images and unknown fields dropped")
            return 1800   // first wallpaper sync (1.5 s settle)
        })
        steps.push(() => {
            check(monitorStudio.currentKey === "file:///tmp/fondo-a.png" && monitorStudio.designData !== "", "design on screen kept on wallpaper A")
            root.savedA = monitorStudio.designData
            wallpaperSettings.activeWallpaper = "file:///tmp/fondo-b.png"
            return 400
        })
        steps.push(() => {
            check(!monitorStudio.active && !monitorStudio.linkedHere, "wallpaper without profile shows the default (original monitor)")
            wallpaperSettings.activeWallpaper = "file:///tmp/fondo-a.png"
            return 400
        })
        steps.push(() => {
            check(monitorStudio.active && monitorStudio.designData === root.savedA, "wallpaper A gets its composition back")
            monitorStudio.closeEditor()
            return 100
        })
    }

    // Resource cases, with the real collector (same settings for every case).
    function perf(kind) {
        const screen = Quickshell.screens[0]
        const extra = []
        const views = kind === "history" ? ["line", "area", "histogram"] : ["text", "hbar", "ring", "arc", "segments", "needle"]
        const count = kind === "many" || kind === "manystill" || kind === "manytext" ? 40 : kind === "migrated" || kind.startsWith("only") ? 0 : 6
        const metrics = [["cpu.total", ""], ["mem.percent", ""], ["cpu.temp", ""], ["net.rx", ""], ["gpu.util", "card1"], ["fs.percent", "/"]]
        for (let i = 0; i < count; ++i) {
            const v = views[i % views.length], m = metrics[i % metrics.length]
            const e = M.applyView(metricEl("p" + i, m[0], m[1], v), v)
            e.x = 60 + (i % 8) * Math.floor((screen.width - 300) / 8)
            e.y = 140 + Math.floor(i / 8) * Math.floor((screen.height - 300) / 5)
            if (kind === "history") e.history.smooth = true
            if (kind === "manystill") { e.transition = 0; e.color.transition = "instant" }
            if (kind === "manytext") { M.applyView(e, "text"); e.x = 60 + (i % 8) * Math.floor((screen.width - 300) / 8); e.y = 140 + Math.floor(i / 8) * Math.floor((screen.height - 300) / 5) }
            if (kind === "neon") { e.neon.enabled = true; e.shadow.enabled = true }
            if (kind === "smooth") { e.transition = 300; e.color.transition = "smooth" }
            extra.push(e)
        }
        if (kind !== "original") {
            const d = monitorStudio.legacyDraft()
            d.elements = d.elements.concat(extra)
            if (kind === "onlytext") d.elements = d.elements.filter(e => !M.isHistory(e.view))
            if (kind === "onlygraph") d.elements = d.elements.filter(e => M.isHistory(e.view))
            if (kind === "onlypanel") d.elements = d.elements.filter(e => e.kind === "panel")
            if (kind === "neon") d.assignments = [
                {id: "s1", enabled: true, anim: "breathe", targets: extra.map(e => e.id), source: "", trigger: "loop", interval: 10, params: M.paramsDefaults("breathe")},
                {id: "s2", enabled: true, anim: "flicker", targets: [extra[0].id], source: "", trigger: "loop", interval: 10, params: M.paramsDefaults("flicker")}]
            monitorStudio.designData = JSON.stringify(M.normalize(d))
        }
        DecorBus.instrument = true
        frameLog.start()
        Qt.callLater(() => console.warn("PERF_READY " + kind + " " + (monitorStudio.view ? monitorStudio.view.elements.length : 0) + " elementos · sensores " + JSON.stringify(sysmon.config().need)))
    }

    Timer { id: frameLog; interval: 10000; repeat: true; onTriggered: { DecorBus.instrument = true; console.warn("FRAMES " + JSON.stringify(DecorBus.takeFrames()) + " rev " + sysmon.revision + " hist " + monitorStudio.historyRevision + " cfg " + JSON.stringify(sysmon.config()) + " tweens " + (root.layer ? root.layer.tweens + " runs " + root.layer.runs.length + " bounds " + root.layer.bounds + " paints " + (function () { const rep = root.named(root.layer.contentItem, "monitorStudioElements"); const o = []; for (let i = 0; rep && i < rep.count; ++i) { const it = rep.itemAt(i); if (it && it.paints !== undefined && it.paints) o.push(it.e.name + "=" + it.paints) } return o.join(",") })() : "")) } }
    Connections {
        target: root.layer
        enabled: root.phase.startsWith("perf") && Quickshell.env("TWEENS") === "1"
        function onTweensChanged() {
            const rep = root.named(root.layer.contentItem, "monitorStudioElements")
            const moving = []
            for (let i = 0; rep && i < rep.count; ++i) { const it = rep.itemAt(i); if (it && it.tweening) moving.push(it.e.name + (it.fracMoving ? ":frac" : "") + (it.colorMoving ? ":color " + it.ruleFrom + ">" + it.ruleTarget + " " + it.fillFrom + ">" + it.fillTarget : "")) }
            if (moving.length) console.warn("TWEEN " + moving.join(" | "))
        }
    }

    // The editor opens on the desktop and every section loads.
    function editorPhase() {
        steps.push(() => { feed(1, 10); monitorStudio.openEditor(Quickshell.screens[0], ""); return 600 })
        steps.push(() => {
            check(editor && editor.visible, "editor visible")
            check(layer.visible && layer.editing, "desktop preview in edit mode")
            return grab(editor.contentItem, "editor-0")
        })
        for (let i = 0; i < 10; ++i) {
            steps.push(() => { editor.category = i; return 500 })
            steps.push(() => grab(editor.contentItem, "editor-" + i))
        }
        steps.push(() => {
            const add = named(editor.contentItem, "monitorAdd_ring")
            check(!!add, "add ring button")
            editor.category = 0
            return 200
        })
        steps.push(() => {
            const before = monitorStudio.view.elements.length
            named(editor.contentItem, "monitorAdd_ring").clicked()
            check(monitorStudio.view.elements.length === before + 1, "indicator added")
            const id = monitorStudio.selection[0]
            named(editor.contentItem, "monitorDuplicate").clicked()
            check(monitorStudio.view.elements.length === before + 2, "indicator duplicated")
            named(editor.contentItem, "monitorDelete").clicked()
            check(monitorStudio.view.elements.length === before + 1, "indicator deleted")
            monitorStudio.closeEditor()
            return 300
        })
        steps.push(() => { check(!editor.shown && !layer.editing, "editor closed"); return 100 })
    }
}
