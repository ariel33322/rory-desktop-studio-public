pragma ComponentBehavior: Bound
import QtQuick
import QtCore
import Quickshell
import "SysMonStudio.js" as M
import "StudioStyle.js" as S
import "WallpaperIdentity.js" as Wallpaper
import "StudioProfiles.js" as Profiles
import "decor"

// Rory System Monitor Studio: the design document, editing (selection, undo,
// redo), the measurements shared by every indicator and the profiles.
// Without a saved design the original overlay (SysMonOverlay) is untouched.
Item {
    id: root
    visible: false; width: 0; height: 0
    required property url storagePath
    required property var service
    property var studio: null
    property var wallpaperSettings: null

    Settings {
        id: store
        location: root.storagePath
        category: "RoryMonitorStudio"
        property string data: ""
        property string profiles: "[]"
        property string links: "{}"
        property string activeProfile: ""
        // One composition per wallpaper (same identity as the clock and the
        // visualizer: WallpaperIdentity.normalize). store.data is the composition
        // on screen; it belongs to the wallpaper "current" when owner === current,
        // otherwise it is the default composition and is never saved over another.
        property string wallpapers: "{}"
        property string current: ""
        property string owner: ""
        property bool shownHere: true
        property string defaultMode: "original"   // original | profile | hidden
        property string defaultProfile: ""
        property bool wallpaperMigrated: false
        // Named profiles are the only stored designs; each wallpaper keeps a
        // link {profile, shown} (same model as the clock and the visualizer).
        // "wallpapers"/"owner" are the former per-wallpaper compositions: read
        // once by the migration and kept untouched as a safety copy.
        property string wallpaperLinks: "{}"
        property bool profilesMigrated: false
    }
    property alias designData: store.data
    readonly property var doc: M.parse(store.data)
    readonly property bool active: doc !== null
    // Draft of the original overlay, built when the editor opens; it becomes the
    // design with the first change, so opening the editor alone changes nothing.
    property var draft: null
    readonly property var view: doc || (editorOpen ? draft : null)
    // The new monitor replaces the original overlay only with a design (or while editing).
    readonly property bool hiddenHere: !store.shownHere
    readonly property bool replacesLegacy: active || editorOpen || hiddenHere
    readonly property bool layerShown: view !== null && (editorOpen || (service.settings.overlayEnabled && !hiddenHere))

    // ---------------------------------------------------------------- editor
    property bool editorOpen: false
    property bool editorUsed: false   // the editor windows exist from the first opening on
    property var editorScreen: null
    property var selection: []
    readonly property string primaryId: selection.length ? selection[0] : ""
    readonly property var primaryElement: view && primaryId ? M.find(view.elements, primaryId) : null
    property var undoStack: []
    property var redoStack: []
    property string lastMergeKey: ""
    property double lastEditTime: 0
    property var preview: null
    signal play(string assignmentId)
    signal stopAll()

    function openEditor(screen, elementId) {
        if (!doc) draft = legacyDraft()
        editorScreen = screen || (studio ? studio.targetScreen : null)
        selection = elementId ? [elementId] : []
        editorUsed = true
        editorOpen = true
    }
    function closeEditor() { preview = null; editorOpen = false; stopAll() }
    function select(id, add) {
        if (!id) { selection = []; return }
        if (add) selection = selection.indexOf(id) >= 0 ? selection.filter(x => x !== id) : selection.concat([id])
        else selection = [id]
    }
    function editStudio(mutator, mergeKey) {
        const base = M.copy(doc || draft || M.docDefaults())
        if (mutator(base) === false) return false
        let next
        try { next = M.normalize(base) } catch (e) { console.warn("Rory System Monitor Studio:", e.message); return false }
        const text = JSON.stringify(next)
        if (text === store.data) return false
        const now = Date.now()
        // Un gesto sobre el escritorio («gesture-N»: arrastre, escala, giro) es un solo paso.
        if (!(mergeKey && mergeKey === lastMergeKey && (now - lastEditTime < 900 || mergeKey.indexOf("gesture-") === 0))) {
            undoStack = undoStack.concat([store.data]).slice(-100)
        }
        lastMergeKey = mergeKey || ""; lastEditTime = now
        redoStack = []
        store.data = text
        return true
    }
    function undo() {
        if (!undoStack.length) return
        redoStack = redoStack.concat([store.data])
        store.data = undoStack[undoStack.length - 1]
        undoStack = undoStack.slice(0, -1)
        lastMergeKey = ""
    }
    function redo() {
        if (!redoStack.length) return
        undoStack = undoStack.concat([store.data])
        store.data = redoStack[redoStack.length - 1]
        redoStack = redoStack.slice(0, -1)
        lastMergeKey = ""
    }
    function setPath(obj, path, value) {
        const parts = path.split(".")
        let o = obj
        for (let i = 0; i < parts.length - 1; ++i) o = o[parts[i]]
        o[parts[parts.length - 1]] = M.copy(value)
    }
    function setElements(ids, path, value, mergeKey) {
        return editStudio(d => {
            let changed = false
            for (const e of d.elements) if (ids.indexOf(e.id) >= 0) { setPath(e, path, value); changed = true }
            return changed
        }, mergeKey === undefined ? ids.join(",") + "/" + path : mergeKey)
    }
    // Members of the groups of the given elements (moving one moves its group).
    function withGroups(ids) {
        if (!view) return ids
        const groups = {}, out = ids.slice()
        for (const e of view.elements) if (ids.indexOf(e.id) >= 0 && e.group) groups[e.group] = true
        for (const e of view.elements) if (e.group && groups[e.group] && out.indexOf(e.id) < 0) out.push(e.id)
        return out
    }
    function restoreOriginal() {
        if (!store.data) return
        undoStack = undoStack.concat([store.data]).slice(-100)
        redoStack = []
        store.data = ""
        store.activeProfile = ""
        selection = []
        draft = editorOpen ? legacyDraft() : null
        // The original monitor on this wallpaper: its link goes (profiles stay).
        if (store.current) setLink(store.current, "", store.shownHere)
    }

    // ---------------------------------------------------------------- data
    readonly property var sample: service.sample
    readonly property var ctx: ({hello: service.hello, rory: service.rory, revision: service.revision})
    property int samples: 0
    // Histories: one ring per metric + argument + sampling period, shared by
    // every indicator that shows it. Raw measurements; drawing may smooth, never these.
    property var histories: ({})
    property int historyRevision: 0
    readonly property int maxHistory: view ? view.sampling.maxHistory : 600
    function historyKey(e) { return e.metric + "|" + e.arg + "|" + e.history.sample }
    function historyCapacity(e) { return Math.max(2, Math.min(maxHistory, Math.ceil(e.history.seconds / e.history.sample) + 1)) }
    // Same series the original monitor keeps, to start graphs where they were.
    function legacySeries(e) {
        if (Math.abs(e.history.sample * 1000 - service.interval) > 1) return []
        const map = {"cpu.total": "cpu", "mem.percent": "mem", "swap.percent": "swap", "cpu.temp": "tempcpu", "net.rx": "rx",
            "net.tx": "tx", "cpu.freq": "freq"}
        let key = map[e.metric] || ""
        if (e.metric === "cpu.core") key = "cpu" + (e.arg || "0")
        if (e.metric === "gpu.util" && e.arg) key = "gpu:" + e.arg
        if (e.metric === "gpu.temp" && e.arg) key = "gputemp:" + e.arg
        if ((e.metric === "disk.read" || e.metric === "disk.write") && !e.arg) key = e.metric === "disk.read" ? "dread" : "dwrite"
        if ((e.metric === "net.rx" || e.metric === "net.tx") && e.arg) key = ""
        return key ? service.series(key).slice() : []
    }
    function syncHistories() {
        const next = {}
        for (const e of (view ? view.elements : [])) {
            if (e.kind !== "metric" || !M.isHistory(e.view)) continue
            const key = historyKey(e), cap = historyCapacity(e)
            const old = histories[key] || next[key]
            if (old) { old.cap = Math.max(next[key] ? next[key].cap : 0, cap); while (old.points.length > old.cap) old.points.shift(); next[key] = old }
            else next[key] = {metric: e.metric, arg: e.arg, sample: e.history.sample, cap: cap, points: legacySeries(e).slice(-cap), last: 0}
        }
        histories = next
        historyRevision++
    }
    function history(e) { const r = historyRevision; const h = histories[historyKey(e)]; return h ? h.points : [] }
    onViewChanged: syncHistories()
    Connections {
        target: root.service
        function onRevisionChanged() {
            if (!root.layerShown) return
            root.samples++
            const now = Date.now()
            let changed = false
            for (const key in root.histories) {
                const h = root.histories[key]
                if (h.last && now - h.last < h.sample * 1000 - 250) continue
                const res = M.resolve(root.sample, h.metric, h.arg, root.ctx)
                h.last = now
                if (res.state !== "ok" || res.v === null) continue
                h.points.push(res.v)
                while (h.points.length > h.cap) h.points.shift()
                changed = true
            }
            if (changed) root.historyRevision++
        }
    }
    // What the collector has to read for the shown design, and how often.
    readonly property var needCats: layerShown ? M.needs(view) : []
    readonly property var rates: {
        const out = {}
        if (!view) return out
        for (const c of needCats) if (view.sampling.rates[c]) out[c] = view.sampling.rates[c]
        return out
    }
    readonly property int interval: !view ? 1000 : view.sampling.followProfile
        ? Math.max(view.sampling.base, DecorBus.perf.graphInterval) : view.sampling.base

    // ---------------------------------------------------------------- migration
    // Elements that draw exactly what the original overlay draws today, computed
    // from the same settings, theme and text metrics (no screenshot involved).
    Text { id: probe12; font.pixelSize: 12; text: "Ag" }
    Text { id: probe12b; font.pixelSize: 12; font.weight: Font.DemiBold; text: "Ag" }
    Text { id: probe11; font.pixelSize: 11; text: "Ag" }
    function legacyDraft() {
        const cfg = service.settings
        const ui = S.tokens(studio ? studio.roryBarTheme : "crimson")
        const screen = studio && studio.targetScreen ? studio.targetScreen : (Quickshell.screens[0] || {width: 1920, height: 1080})
        const metrics = cfg.overlayMetrics.split(",").filter(x => x)
        const d = M.docDefaults()
        d.sampling.base = cfg.interval
        d.sampling.followProfile = cfg.followProfile
        for (const c in d.sampling.rates) d.sampling.rates[c] = cfg.interval
        d.sampling.rates.fs = cfg.interval * 10
        d.sampling.rates.gpu = cfg.interval >= 2000 ? cfg.interval : cfg.interval * 2   // same pace as the original (gpuEvery)
        const s = cfg.overlayScale, op = Math.max(.35, cfg.overlayOpacity)
        const ok = cfg.colorOk || ui.accent
        const sysFont = ""
        const width = 236, h12 = probe12.implicitHeight, h12b = probe12b.implicitHeight, h11 = probe11.implicitHeight
        let rows = [{kind: "header", h: h11}]
        if (metrics.includes("cpu")) rows.push({kind: "cpu", h: Math.max(h12, h12b, cfg.overlayGraphs ? 18 : 0)})
        if (metrics.includes("mem")) rows.push({kind: "mem", h: Math.max(h12, h12b, cfg.overlayGraphs ? 18 : 0)})
        const gpus = metrics.includes("gpu") ? ((service.sample && service.sample.gpus) || []) : []
        for (const g of gpus) rows.push({kind: "gpu", gpu: g, h: Math.max(h12, h12b, h11)})
        if (metrics.includes("temp")) rows.push({kind: "temp", h: Math.max(h12, h12b, cfg.overlayGraphs ? 18 : 0)})
        if (metrics.includes("net")) rows.push({kind: "net", h: h12})
        if (metrics.includes("disk")) rows.push({kind: "disk", h: h12})
        if (metrics.includes("battery") && service.sample && service.sample.battery.length) rows.push({kind: "battery", h: h12})
        if (metrics.includes("rory")) rows.push({kind: "rory", h: h12})
        let content = 0
        rows.forEach((r, i) => content += r.h + (i ? 6 : 0))
        const ph = content + 20
        const pw = Math.ceil(width * s), phs = Math.ceil(ph * s)
        const corner = cfg.overlayCorner
        const px = corner.endsWith("left") ? cfg.overlayMarginX : screen.width - cfg.overlayMarginX - pw
        const py = corner.startsWith("top") ? cfg.overlayMarginY : screen.height - cfg.overlayMarginY - phs
        // Local panel point → screen point (the panel scales from its top-left corner).
        const at = (lx, ly) => ({x: px + lx * s, y: py + ly * s})
        const group = "legacy"
        let n = 1
        const base = (kind, name, lx, ly, extra) => {
            const e = Object.assign(M.elementDefaults(kind), {id: kind[0] + (n++), name: name, group: group, scale: s, opacity: op}, at(lx, ly), extra || {})
            e.color.transition = "instant"   // the original switches colours at once
            return e
        }
        const label = (text, size, color, weight) => {
            const t = M.textDefaults(size, color); t.text = text; t.family = sysFont; t.weight = weight || 400; t.dy = 0
            return t
        }
        const toneText = (e, warn, crit) => {
            e.thresholds = [{from: -1e15, color: ok}, {from: warn, color: cfg.colorWarn}, {from: crit, color: cfg.colorCrit}]
            e.hysteresis = 0; e.naColor = ui.faint; e.suspendedColor = ok
            e.labels.value.rule = true
        }
        // Text-only indicator: value text at the element origin (no graphic).
        const valueOnly = (name, metricId, arg, lx, ly, size, weight, color) => {
            const e = base("metric", name, lx, ly, {metric: metricId, arg: arg, view: "text", width: 46, height: size === 11 ? h11 : h12})
            e.labels.name.visible = false; e.labels.unit.visible = false
            e.labels.value = label("", size, color, weight)
            e.transition = 0
            return e
        }
        const textLine = (name, text, lx, ly, size, color, waiting) => {
            const e = base("text", name, lx, ly, {text: text, waitingText: waiting || "", width: 216, height: size === 11 ? h11 : h12})
            e.labels.name = label("", size, color, 400)
            return e
        }
        const graph = (name, metricId, color, lx, ly, auto) => {
            const e = base("metric", name, lx, ly, {metric: metricId, view: "area", width: 100, height: 18, transition: 0})
            e.fill.color = color
            e.thickness = 1.2
            e.stroke = {enabled: false, color: color, width: 1}
            e.history = Object.assign(e.history, {seconds: (cfg.historyLength - 1) * cfg.interval / 1000, sample: cfg.interval / 1000,
                scale: auto ? "auto" : "fixed", minScale: auto ? 60 : 1, grid: false, fillTop: .38, fillBottom: .02, inset: 2})
            e.range = auto ? "auto" : "fixed"; e.min = 0; e.max = 100
            e.labels.name.visible = false; e.labels.value.visible = false; e.labels.unit.visible = false
            return e
        }
        const panel = base("panel", "Fondo del monitor", 0, 0, {width: width, height: ph, corner: 12, decor: true})
        panel.fill = {enabled: true, color: S.alpha(ui.bg, .78 * cfg.overlayOpacity)}
        panel.stroke = {enabled: true, color: S.alpha(ui.borderStrong, cfg.overlayOpacity), width: 1}
        d.elements.push(panel)
        let y = 10
        for (const r of rows) {
            switch (r.kind) {
            case "header": d.elements.push(textLine("Encabezado", "Rory · {sys.uptime}", 10, y, 11, ui.muted, "Rory · leyendo…")); break
            case "cpu": case "mem": case "temp": {
                const id = r.kind === "cpu" ? "cpu.total" : r.kind === "mem" ? "mem.percent" : "cpu.temp"
                const title = r.kind === "cpu" ? "CPU" : r.kind === "mem" ? "RAM" : "Temp."
                d.elements.push(textLine(title, title, 10, y, 12, ui.text))
                const v = valueOnly(title + " · valor", id, "", 80, y, 12, 600, ok)
                v.waitingText = r.kind === "temp" ? "N/D" : "—"
                if (r.kind === "cpu") toneText(v, cfg.warnCpu, cfg.critCpu)
                else if (r.kind === "mem") toneText(v, cfg.warnMem, cfg.critMem)
                else toneText(v, cfg.warnTemp, cfg.critTemp)
                d.elements.push(v)
                if (cfg.overlayGraphs) d.elements.push(graph(title + " · gráfica", id, r.kind === "cpu" ? ui.accent : r.kind === "mem" ? ui.accent2 : cfg.colorWarn, 132, y, r.kind === "temp"))
                break
            }
            case "gpu": {
                const title = r.gpu.kind === "integrated" ? "iGPU" : "dGPU"
                d.elements.push(textLine(title, title, 10, y, 12, ui.text))
                const v = valueOnly(title + " · valor", "gpu.util", r.gpu.id, 80, y, 12, 600, ok)
                v.suspendedText = "reposo"; v.naText = "—"
                toneText(v, cfg.warnGpu, cfg.critGpu)
                d.elements.push(v)
                const t = valueOnly(title + " · temperatura", "gpu.temp", r.gpu.id, 132, y, 11, 400, ui.muted)
                t.naText = ""; t.suspendedText = ""; t.decimals = 3; t.compact = true; t.labels.value.rule = false
                d.elements.push(t)
                break
            }
            case "net": d.elements.push(textLine("Red", "Red  ↓ {net.rx}  ↑ {net.tx}", 10, y, 12, ui.text)); break
            case "disk": d.elements.push(textLine("Discos", "Disco  L {disk.read}  E {disk.write}", 10, y, 12, ui.text)); break
            case "battery": d.elements.push(textLine("Batería", "Batería  {bat.percent}[ · {bat.power}]", 10, y, 12, ui.text)); break
            case "rory": d.elements.push(textLine("Rory", "Rory  {rory.cpu|1} · {rory.mem}", 10, y, 12, ui.text, "Rory  (abre el monitor para medir)")); break
            }
            y += r.h + 6
        }
        d.nextId = n
        return M.normalize(d)
    }

    // ---------------------------------------------------------------- profiles
    // Named compositions, independent of wallpapers. One list in one place.
    readonly property var profiles: { try { const l = JSON.parse(store.profiles); return Array.isArray(l) ? l : [] } catch (e) { return [] } }
    property alias activeProfile: store.activeProfile
    property string message: ""
    readonly property var activeEntry: profiles.find(p => p.id === store.activeProfile) || null
    function writeProfiles(list) { store.profiles = JSON.stringify(list) }
    function profileName(id) { const p = profiles.find(x => x.id === id); return p ? p.name : "" }
    function uniqueName(name) { return Profiles.uniqueName({profiles: profiles}, name) }
    function newId() { return "monitor-" + Date.now().toString(36) + "-" + Math.random().toString(36).slice(2, 7) }
    function designText(design) { try { return JSON.stringify(M.normalize(design)) } catch (e) { return null } }
    function sameDesign(text, design) {
        if (!text) return false
        try { return JSON.stringify(M.normalize(JSON.parse(text))) === designText(design) } catch (e) { return false }
    }
    // Unsaved changes: the design on screen differs from the active profile
    // (or, without a profile, it is a design and not the original monitor).
    readonly property bool dirty: activeEntry ? !sameDesign(store.data, activeEntry.design) : store.data !== ""
    function currentDesign() { return doc || draft || legacyDraft() }
    function addProfile(name, design) {
        const id = newId()
        writeProfiles(profiles.concat([{id: id, name: uniqueName(name), design: M.normalize(M.copy(design))}]))
        return id
    }
    // Saves the composition on screen as a new named profile (it becomes the
    // active one and is used on this wallpaper). Nothing on screen changes.
    function saveProfile(name) {
        const design = currentDesign()
        const id = addProfile((name || "Monitor").trim() || "Monitor", design)
        if (!store.data) store.data = designText(design)   // original monitor → the identical studio design
        store.activeProfile = id
        if (store.current) setLink(store.current, id, store.shownHere)
        return id
    }
    function overwriteProfile(id) {
        const design = currentDesign()
        writeProfiles(profiles.map(p => p.id === id ? {id: p.id, name: p.name, design: M.normalize(M.copy(design))} : p))
    }
    // Loads a profile and uses it on the wallpaper on screen.
    function loadProfile(id) {
        const p = profiles.find(x => x.id === id)
        if (!p) return false
        const text = designText(p.design)
        if (text === null) return false
        if (text !== store.data) { undoStack = undoStack.concat([store.data]).slice(-100); redoStack = []; lastMergeKey = ""; store.data = text }
        store.activeProfile = id
        selection = []
        if (store.current) setLink(store.current, id, store.shownHere)
        return true
    }
    function duplicateProfile(id) {
        const p = profiles.find(x => x.id === id)
        return p ? addProfile(p.name + " (copia)", p.design) : ""
    }
    function renameProfile(id, name) {
        const clean = Profiles.validName({profiles: profiles}, name, id)
        writeProfiles(profiles.map(p => p.id === id ? {id: p.id, name: clean, design: p.design} : p))
    }
    // Deleting a profile never changes what is on screen; wallpapers that used
    // it fall back to the default composition.
    function deleteProfile(id) {
        writeProfiles(profiles.filter(p => p.id !== id))
        const l = Object.assign({}, links)
        for (const k in l) if (l[k].profile === id) l[k] = {profile: "", shown: l[k].shown !== false}
        writeLinks(l)
        if (store.activeProfile === id) store.activeProfile = ""
        if (store.defaultProfile === id) { store.defaultProfile = ""; if (store.defaultMode === "profile") store.defaultMode = "original" }
    }
    function exportText(id) {
        const p = profiles.find(x => x.id === id)
        return p ? M.exportProfile(p.name, M.normalize(p.design)) : M.exportProfile("Diseño actual", currentDesign())
    }
    // Validated field by field before it is stored; never executed.
    function importText(text) {
        const read = M.readProfile(text)
        return addProfile(read.name, read.design)
    }

    // Same contract as ClockProfileManager / StudioProfileManager, so the
    // monitor uses the shared StudioProfileBar (and its confirmations).
    readonly property QtObject profileManager: QtObject {
        id: manager
        readonly property bool ready: true
        readonly property var catalog: ({profiles: root.profiles, order: root.profiles.map(p => p.id)})
        readonly property int count: root.profiles.length
        readonly property string activeId: root.activeEntry ? root.activeEntry.id : ""
        readonly property var activeProfile: root.activeEntry
        readonly property var orderedProfiles: root.profiles
        readonly property bool dirty: root.dirty
        property string error: ""
        property var pendingChange: null
        property string pendingSave: ""
        property string pendingDelete: ""
        readonly property QtObject controller: QtObject {
            function endTransaction() { finishPendingInputs() }
            function finishPendingInputs() { if (root.studio && root.studio.roryCrimsonInputs) root.studio.roryCrimsonInputs.finish() }
        }
        function fail(e) { error = String(e.message || e); return false }
        function profileName(id) { return root.profileName(id) || "Perfil no disponible" }
        function createProfile(name) { controller.finishPendingInputs(); error = ""; return root.saveProfile(name) }
        function renameProfile(id, name) { try { root.renameProfile(id, name); error = ""; return true } catch (e) { return fail(e) } }
        function duplicateProfile(id) { error = ""; return root.duplicateProfile(id) }
        function activateProfile(id) { return id === activeId || requestLoad(id, "manual", "") }
        function requestLoad(id, source, unused) {
            controller.finishPendingInputs()
            if (!root.profiles.some(p => p.id === id)) return false
            if (root.dirty) { pendingChange = {id: id, source: source}; return false }
            return root.loadProfile(id)
        }
        function resolvePending(choice) {
            const request = pendingChange
            if (!request) return
            if (choice === "save") {
                if (activeProfile) root.overwriteProfile(activeId)
                else root.saveProfile(root.uniqueName("Monitor"))
            }
            pendingChange = null
            if (choice !== "cancel") root.loadProfile(request.id)
        }
        function saveProfile(id, confirmed) {
            controller.finishPendingInputs()
            if (id !== activeId && !confirmed) { pendingSave = id; return false }
            if (!root.profiles.some(p => p.id === id)) return fail("El perfil ya no existe")
            root.overwriteProfile(id); pendingSave = ""; error = ""; return true
        }
        function confirmSave(confirmed) { const id = pendingSave; pendingSave = ""; if (confirmed) saveProfile(id, true) }
        function deleteBlockReason(id) { return root.profiles.some(p => p.id === id) ? "" : "El perfil no está disponible" }
        function canDeleteProfile(id) { return deleteBlockReason(id) === "" }
        function requestDelete(id) { controller.finishPendingInputs(); if (canDeleteProfile(id)) pendingDelete = id }
        function confirmDelete(confirmed) {
            const id = pendingDelete; pendingDelete = ""
            if (!confirmed || !canDeleteProfile(id)) return
            root.deleteProfile(id)
            if (pendingChange && pendingChange.id === id) pendingChange = null
            if (pendingSave === id) pendingSave = ""
        }
        function exportText(id) { return root.exportText(id) }
        function importText(text) { try { error = ""; return root.importText(text) } catch (e) { fail(e); return "" } }
    }

    // ---------------------------------------------------------------- wallpapers
    readonly property string wallpaperKey: {
        const url = wallpaperSettings ? String(wallpaperSettings.activeWallpaper || "") : ""
        try { return url ? Wallpaper.normalize(url) : "" } catch (e) { return "" }
    }
    readonly property var links: { try { const l = JSON.parse(store.wallpaperLinks); return l && typeof l === "object" && !Array.isArray(l) ? l : {} } catch (e) { return {} } }
    readonly property string currentKey: store.current
    property alias defaultMode: store.defaultMode
    property alias defaultProfile: store.defaultProfile
    readonly property bool shownHere: store.shownHere
    readonly property bool linkedHere: linkOf(store.current) !== ""
    property bool wallpaperReady: false
    function writeLinks(map) { store.wallpaperLinks = JSON.stringify(map) }
    function wallpaperLabel(key) { return key ? Wallpaper.label(key).split("/").pop() : "Sin fondo detectado" }
    function linkOf(key) {
        const l = links[key]
        return l && l.profile && profiles.some(p => p.id === l.profile) ? l.profile : ""
    }
    function setLink(key, id, shown) {
        if (!key) return
        const map = Object.assign({}, links)
        if (!id && shown !== false) delete map[key]
        else map[key] = {profile: id || "", shown: shown !== false}
        writeLinks(map)
    }
    function linkedKeys() { return Object.keys(links).filter(k => links[k].profile).sort() }
    // Wallpapers Studio already knows: monitor links plus the clock/visualizer associations.
    function knownWallpapers() {
        const keys = Object.keys(links)
        try { for (const k of (studio && studio.associations ? studio.associations.allKeys() : [])) if (keys.indexOf(k) < 0) keys.push(k) } catch (e) {}
        if (store.current && keys.indexOf(store.current) < 0) keys.push(store.current)
        return keys.sort()
    }
    // What a wallpaper shows: its profile, else the default.
    function resolved(key) {
        const l = links[key]
        const id = linkOf(key)
        const shownOverride = l ? l.shown !== false : null
        if (id) return {profile: id, shown: shownOverride === null ? true : shownOverride}
        if (store.defaultMode === "profile" && profiles.some(p => p.id === store.defaultProfile))
            return {profile: store.defaultProfile, shown: shownOverride === null ? true : shownOverride}
        return {profile: "", shown: shownOverride === null ? store.defaultMode !== "hidden" : shownOverride}
    }
    function shownFor(key) { return resolved(key).shown }
    function setShownFor(key, value) {
        if (!key) return false
        setLink(key, linkOf(key), !!value)
        if (key === store.current) store.shownHere = !!value
        return true
    }
    function setShownHere(value) { setShownFor(store.current, value) }
    // Links a profile to any wallpaper ("" = follow the default), like the clock.
    function linkWallpaper(key, id, shown) {
        if (!key || (id && !profiles.some(p => p.id === id))) return false
        const visible = shown === undefined ? shownFor(key) : shown
        if (key === store.current) saveOutgoing()   // unsaved edits are kept first
        setLink(key, id, visible)
        if (key === store.current) show(resolved(key))
        return true
    }
    function unlinkWallpaper(key) { return linkWallpaper(key, "", shownFor(key)) }
    function resetEditing() {
        undoStack = []; redoStack = []; lastMergeKey = ""
        selection = []; preview = null
        draft = editorOpen && !doc ? legacyDraft() : null
    }
    function show(r) {
        const p = r.profile ? profiles.find(x => x.id === r.profile) : null
        const text = p ? designText(p.design) : ""
        if (text !== null && store.data !== text) store.data = text
        store.activeProfile = p ? p.id : ""
        store.shownHere = r.shown
        resetEditing()
    }
    // Unsaved changes are never lost when the wallpaper changes: they go to the
    // profile this wallpaper uses, or become a new profile linked to it (the
    // default composition is never modified by accident).
    function saveOutgoing() {
        if (!store.current || !dirty) return
        const linked = linkOf(store.current)
        if (linked && linked === store.activeProfile) overwriteProfile(linked)
        else {
            const id = addProfile("Composición de " + wallpaperLabel(store.current).replace(/\.[^.]+$/, ""), JSON.parse(store.data))
            setLink(store.current, id, store.shownHere)
            store.activeProfile = id
        }
    }
    function switchWallpaper(key) {
        if (!key || key === store.current) return
        saveOutgoing()
        store.current = key
        show(resolved(key))
    }
    // From per-wallpaper compositions to named profiles + links. The design on
    // screen keeps its exact text; the old store is left untouched.
    function migrate(key) {
        const map = {}
        let comps = {}
        try { comps = JSON.parse(store.wallpapers) || {} } catch (e) {}
        for (const k in comps) if (comps[k] && typeof comps[k].data === "string") map[k] = {data: comps[k].data, shown: comps[k].shown !== false}
        // The composition on screen: owned by its wallpaper (or, before
        // wallpapers existed, the design of the active wallpaper).
        const owner = store.wallpaperMigrated ? (store.owner && store.owner === store.current ? store.current : "") : key
        if (owner && store.data) map[owner] = {data: store.data, shown: store.shownHere}
        if (!store.wallpaperMigrated) store.current = key
        const list = profiles.slice(), l = Object.assign({}, links)
        for (const k of Object.keys(map).sort()) {
            const c = map[k]
            let design = null
            if (c.data) { try { design = M.normalize(JSON.parse(c.data)) } catch (e) { console.warn("Rory System Monitor Studio: composición dañada para", k); continue } }
            if (!design) { if (!c.shown) l[k] = {profile: "", shown: false}; continue }
            const id = newId() + "-" + list.length
            list.push({id: id, name: Profiles.uniqueName({profiles: list}, "Composición de " + wallpaperLabel(k).replace(/\.[^.]+$/, "")), design: design})
            l[k] = {profile: id, shown: c.shown}
            if (k === store.current && store.data && c.data === store.data) store.activeProfile = id
        }
        writeProfiles(list)
        writeLinks(l)
        store.wallpaperMigrated = true
        store.profilesMigrated = true
    }
    function syncWallpaper() {
        const key = wallpaperKey
        if (!key) return
        if (!store.profilesMigrated) migrate(key)
        if (key !== store.current) switchWallpaper(key)
        wallpaperReady = true
    }
    function setDefault(mode, profileId) {
        store.defaultMode = mode
        store.defaultProfile = mode === "profile" ? (profileId || "") : ""
        if (store.current && !linkOf(store.current) && !dirty) show(resolved(store.current))
    }
    Timer {
        id: wallpaperDebounce
        // A longer first wait lets the wallpaper settings and observer settle.
        interval: root.wallpaperReady ? 250 : 1500
        onTriggered: root.syncWallpaper()
    }
    onWallpaperKeyChanged: wallpaperDebounce.restart()
    Component.onCompleted: wallpaperDebounce.restart()
}
