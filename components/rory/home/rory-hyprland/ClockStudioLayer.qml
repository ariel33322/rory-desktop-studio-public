pragma ComponentBehavior: Bound
import QtQuick
import "ClockStudio.js" as Studio
import "StudioSnap.js" as Snap
import "edit"

// Rory Clock Studio stage: draws the design, runs animations and audio links,
// and handles pointer editing (selection, dragging, snapping, guides, grid).
// A frame loop runs only while an animation plays; audio work happens only
// when the design asks for it and the visualizer is already capturing.
Item {
    id: layer
    required property ClockSettings settings
    required property var doc
    required property date now
    property bool active: true
    property bool editing: false
    property bool pointerEditing: false
    // Edición común sobre el escritorio (ClockWidget): `desk` = algún editor de Studio
    // abierto en esta pantalla; `deskActive` = el abierto es el del reloj. `overlay` es un
    // elemento a pantalla completa (coordenadas de pantalla) para cuadros y menú.
    property bool desk: false
    property bool deskActive: false
    property Item overlay: null
    property var screenRef: null
    signal regionsChanged()
    property bool use24: false
    property var spectrum: null
    property var fx: ({})
    property var runs: []
    property int beats: 0
    property var levels: ({all: 0, bass: 0, mid: 0, treble: 0})
    // One attack detector per band; plain state, nothing binds to it.
    readonly property var detectors: ({all: Studio.beatState(), bass: Studio.beatState(), mid: Studio.beatState(), treble: Studio.beatState()})
    property var lastTick: null
    property real guideX: NaN
    property real guideY: NaN
    readonly property var locale: Qt.locale("es_MX")
    // Shown for an instant while a delegate outlives its removed element.
    readonly property var blank: Object.assign(Studio.elementDefaults("text"), {id: "", visible: false})
    readonly property rect contentRect: stage.childrenRect
    readonly property var hoverIds: {
        const ids = {}
        if (!doc) return ids
        for (const a of doc.assignments) if (a.enabled && a.trigger === "hover") for (const t of a.targets) ids[t] = true
        return ids
    }

    function elementIndex(id) { return doc ? doc.elements.findIndex(e => e.id === id) : -1 }
    function itemFor(id) { const i = elementIndex(id); return i >= 0 ? elements.itemAt(i) : null }

    // ------------------------------------------------------------ animation
    function start(assignment) {
        const anim = Studio.resolveAnimation(doc, assignment)
        if (!anim || !anim.tracks.length) return
        const run = {aid: assignment.id, anim: anim, targets: assignment.targets,
            start: Date.now() + assignment.params.delay, dur: Studio.effectiveDuration(anim, assignment),
            loop: assignment.trigger === "loop"}
        runs = runs.filter(r => r.aid !== assignment.id).concat([run])
    }
    function stopAll() { runs = []; compose() }
    function fire(trigger, filter) {
        if (!doc || !active) return
        for (const a of doc.assignments)
            if (a.enabled && a.trigger === trigger && (!filter || filter(a))) start(a)
    }
    function ensureLoops() {
        if (!doc || !active) return
        for (const a of doc.assignments)
            if (a.enabled && a.trigger === "loop" && !runs.some(r => r.aid === a.id)) start(a)
    }
    function refreshRuns() {
        // Edited or removed assignments: drop stale runs and pick up new parameters.
        const keep = []
        for (const r of runs) {
            const a = doc ? Studio.find(doc.assignments, r.aid) : null
            if (!a || !a.enabled) continue
            const anim = Studio.resolveAnimation(doc, a)
            if (!anim) continue
            keep.push(Object.assign({}, r, {anim: anim, targets: a.targets, dur: Studio.effectiveDuration(anim, a), loop: a.trigger === "loop"}))
        }
        runs = keep
        ensureLoops()
        compose()
    }
    function compose() {
        const out = {}
        const t = Date.now()
        let changed = false
        const keep = []
        for (const r of runs) {
            let f = (t - r.start) / r.dur
            if (f < 0) { keep.push(r); continue }
            if (f >= 1) {
                if (!r.loop) { changed = true; continue }
                f = f % 1
            }
            keep.push(r)
            Studio.evaluate(r.anim, f, r.targets, out)
        }
        if (changed) runs = keep
        const preview = settings.studioPreview
        if (preview && editing && preview.anim) Studio.evaluate(preview.anim, preview.t, preview.targets, out)
        if (doc && doc.audio.enabled && spectrum) {
            for (const e of doc.elements) {
                if (!e.audio.enabled || !e.visible) continue
                if (!out[e.id]) out[e.id] = Studio.overlay()
                Studio.applyAudio(out[e.id], e, levels[e.audio.band] || 0)
            }
        }
        publish(out)
    }
    // Overlays keep their identity while their values do not change, so a frame
    // only re-evaluates the elements that actually move. The clock transform and
    // the clock-wide style are separate, for the same reason.
    property var overlayCache: ({})
    property var clockFx: null
    property var clockStyle: null
    property string clockStyleKey: ""
    function publish(out) {
        const cache = overlayCache, next = {}, nextCache = {}
        let changed = false
        for (const id in out) {
            if (id === "clock") continue
            const json = JSON.stringify(out[id])
            const hit = cache[id] && cache[id].json === json ? cache[id] : {json: json, obj: out[id]}
            if (hit !== cache[id]) changed = true
            next[id] = hit.obj; nextCache[id] = hit
        }
        for (const id in cache) if (!nextCache[id]) changed = true
        overlayCache = nextCache
        if (changed) fx = next
        const c = out.clock || null
        clockFx = c
        const styleKey = c ? JSON.stringify([c.fill, c.glitch, c.stroke, c.strokeW, c.shadow, c.neon, c.spacing, c.reveal]) : ""
        if (styleKey !== clockStyleKey) { clockStyleKey = styleKey; clockStyle = c && styleKey !== JSON.stringify(["", "", "", 0, 0, 0, 0, 1]) ? c : null }
    }
    // 60 fps follows the display (FrameAnimation); 30 fps, the default, halves
    // the redraws of the full-screen clock surface.
    readonly property int fps: doc ? doc.fps : 30
    FrameAnimation {
        running: layer.active && layer.runs.length > 0 && layer.fps >= 60
        onTriggered: layer.compose()
    }
    Timer {
        interval: Math.round(1000 / Math.max(1, layer.fps))
        repeat: true
        running: layer.active && layer.runs.length > 0 && layer.fps < 60
        onTriggered: layer.compose()
    }
    onRunsChanged: if (!runs.length) compose()
    onDocChanged: { refreshRuns(); if (editing) Qt.callLater(publishBoxes); if (desk) regionsChanged() }
    onActiveChanged: { if (!active) runs = []; else ensureLoops(); compose() }
    Connections {
        target: layer.settings
        function onStudioPlay(id) { const a = layer.doc ? Studio.find(layer.doc.assignments, id) : null; if (a) layer.start(a) }
        function onStudioStop() { layer.stopAll() }
        function onStudioPreviewChanged() { layer.compose() }
    }

    // -------------------------------------------------------------- triggers
    onNowChanged: {
        const n = now, ms = n.getTime(), local = ms - n.getTimezoneOffset() * 60000
        const tick = {s: Math.floor(ms / 1000), m: Math.floor(local / 60000), h: Math.floor(local / 3600000),
            ap: n.getHours() < 12, d: n.toDateString()}
        const last = lastTick
        lastTick = tick
        if (!last || !doc) return
        fire("second", () => tick.s !== last.s)
        fire("minute", () => tick.m !== last.m)
        fire("hour", () => tick.h !== last.h)
        fire("ampm", () => tick.ap !== last.ap)
        fire("date", () => tick.d !== last.d)
        fire("interval", a => Math.floor(tick.s / a.interval) !== Math.floor(last.s / a.interval))
    }
    function hovered(id) {
        fire("hover", a => (a.targets.indexOf(id) >= 0 || a.targets.indexOf("clock") >= 0) && !runs.some(r => r.aid === a.id))
    }

    // ----------------------------------------------------------------- audio
    property bool hadSpectrum: false
    onSpectrumChanged: {
        const s = spectrum
        const hasSpec = !!(s && s.length)
        const specToggled = hasSpec !== hadSpectrum
        hadSpectrum = hasSpec
        const raw = {all: Studio.bandLevel(s, "all"), bass: Studio.bandLevel(s, "bass"),
            mid: Studio.bandLevel(s, "mid"), treble: Studio.bandLevel(s, "treble")}
        const sens = Studio.sensitivity(doc), next = {}
        let levelMoved = false
        for (const k in raw) {
            const v = hasSpec ? Math.min(1, raw[k] * sens) : 0
            const cur = levels[k]
            let nl = hasSpec ? cur + (v - cur) * (v > cur ? 0.6 : 0.15) : 0
            if (nl < 0.0015 && v === 0) nl = 0
            if (nl !== cur) levelMoved = true
            next[k] = nl
        }
        if (levelMoved) levels = next
        const t = Date.now()
        // The full spectrum gives kicks extra weight; each other band listens to itself.
        const hits = {}
        let any = false
        for (const k in raw) {
            const energy = k === "all" ? Math.max(raw.all, .7 * raw.bass + .3 * raw.all) : raw[k]
            if (Studio.detectBeat(detectors[k], energy, t, sens)) { hits[k] = true; any = true }
        }
        if (hits.all) beats++
        if (any) fire("audio", a => hits[a.band || "all"] === true && !runs.some(r => r.aid === a.id))
        // Audio-linked properties refresh at the animation rate at most; skip idle silent frames.
        if (runs.length || (!levelMoved && !specToggled && !audioTrail.running)) return
        const wait = 1000 / Math.max(1, fps) - (t - lastAudioFrame)
        if (wait <= 2) { audioTrail.stop(); lastAudioFrame = t; compose() }
        else if (!audioTrail.running) { audioTrail.interval = Math.ceil(wait); audioTrail.start() }
    }
    property double lastAudioFrame: 0
    // The last spectrum of a burst is always applied, once the frame interval has passed.
    Timer { id: audioTrail; repeat: false; onTriggered: { layer.lastAudioFrame = Date.now(); layer.compose() } }

    // ------------------------------------------------------- pointer editing
    property var dragIds: []
    property var dragOrigins: ({})
    property point dragStart
    property string dragPrimary: ""
    property point dragScene
    property var dragRect: null
    property string gesture: ""
    function beginDrag(id, point, modifiers, button, scene) {
        if (desk && !deskActive) {
            // Otro editor abierto: el clic cambia al del reloj y selecciona el elemento.
            if (button === Qt.LeftButton) EditBus.select("clock", [id], false, screenRef)
            return
        }
        if (desk && button === Qt.RightButton) {
            if (settings.selection.indexOf(id) < 0) settings.selection = [id]
            const under = Snap.hits(EditBus.items(screenRef), scene.x, scene.y)
            ctxMenu.popup(scene.x, scene.y, adapter, settings.selection.slice(), under)
            return
        }
        if (desk) ctxMenu.close()
        let selection = settings.selection.slice()
        if (modifiers & Qt.ShiftModifier) {
            selection = selection.indexOf(id) >= 0 ? selection.filter(s => s !== id) : selection.concat([id])
        } else if (selection.indexOf(id) < 0) selection = [id]
        settings.selection = selection
        dragIds = []
        if (desk && EditBus.tool !== "move") return
        const moving = {}
        for (const sid of selection) {
            const e = Studio.find(doc.elements, sid)
            if (!e || e.locked) continue
            moving[sid] = true
            if (e.group) for (const other of doc.elements) if (other.group === e.group && !other.locked) moving[other.id] = true
        }
        dragIds = Object.keys(moving)
        const origins = {}
        for (const e of doc.elements) if (moving[e.id]) origins[e.id] = {x: e.x, y: e.y}
        dragOrigins = origins
        dragStart = point
        dragPrimary = moving[id] ? id : (dragIds[0] || "")
        if (desk && dragIds.length && overlay) {
            const it = itemFor(dragPrimary), f = EditBus.frameOf(it, Qt.rect(0, 0, it.width, it.height), overlay)
            dragRect = {x: f.x, y: f.y, w: f.bw, h: f.bh}
            dragScene = scene
            gesture = EditBus.gestureKey()
            EditBus.beginDrag("clock", dragIds, screenRef)
        }
    }
    // Desplazamiento de pantalla → coordenadas del diseño (la esfera puede estar girada).
    function sceneDelta(from, dx, dy) {
        const a = layer.mapFromItem(overlay, from.x, from.y), b = layer.mapFromItem(overlay, from.x + dx, from.y + dy)
        return {x: b.x - a.x, y: b.y - a.y}
    }
    function snapAxis(origin, delta, size, alignF, horizontal) {
        // Configuración común de guías (la misma que en la edición sobre el escritorio).
        const P = EditBus.prefs
        const s = {enabled: P.snap, threshold: P.threshold}, g = {snap: P.grid.snap, size: P.grid.size}
        const raw = origin + delta
        if (!s.enabled && !g.snap) return {value: raw, guide: NaN}
        const lead = raw - size * alignF                   // left / top edge
        const refs = [0, size / 2, size]                    // edge, centre, far edge offsets
        const targets = []
        if (s.enabled) {
            const extent = horizontal ? layer.width : layer.height
            targets.push(0, extent / 2, extent)
            for (const e of doc.elements) {
                if (dragOrigins[e.id] || !e.visible) continue
                const other = itemFor(e.id)
                if (!other) continue
                const a = horizontal ? other.x : other.y, len = horizontal ? other.width : other.height
                targets.push(a, a + len / 2, a + len)
            }
        }
        let best = null
        for (const r of refs) {
            const res = Studio.snap(lead + r, targets, s.enabled ? s.threshold : 0)
            if (res.guide !== null && (!best || Math.abs(res.value - lead - r) < Math.abs(best.shift))) best = {shift: res.value - lead - r, guide: res.guide}
        }
        if (best) return {value: raw + best.shift, guide: best.guide}
        if (g.snap) return {value: Math.round(lead / g.size) * g.size + size * alignF, guide: NaN}
        return {value: raw, guide: NaN}
    }
    function dragTo(point, modifiers, scene) {
        if (!dragIds.length) return
        let dx = point.x - dragStart.x, dy = point.y - dragStart.y
        if (desk && dragRect) {
            // Ajuste común: pantalla, elementos y otros componentes; Alt = libre.
            const r = EditBus.snapMove(dragRect, scene.x - dragScene.x, scene.y - dragScene.y, EditBus.freeDrag(modifiers))
            const d = sceneDelta(dragScene, r.dx, r.dy)
            dx = d.x; dy = d.y
        } else {
            const primary = itemFor(dragPrimary), origin = dragOrigins[dragPrimary]
            if (primary && origin) {
                const e = Studio.find(doc.elements, dragPrimary)
                const alignF = e.align === 1 ? 0.5 : e.align === 2 ? 1 : 0
                const sx = snapAxis(origin.x, dx, primary.width, alignF, true)
                const sy = snapAxis(origin.y, dy, primary.height, 0, false)
                dx = sx.value - origin.x; dy = sy.value - origin.y
                guideX = EditBus.prefs.itemGuides || EditBus.prefs.screenGuides ? sx.guide : NaN
                guideY = EditBus.prefs.itemGuides || EditBus.prefs.screenGuides ? sy.guide : NaN
            }
        }
        const ids = dragIds, origins = dragOrigins
        settings.editStudio(d => {
            for (const e of d.elements) if (origins[e.id]) { e.x = Math.round(origins[e.id].x + dx); e.y = Math.round(origins[e.id].y + dy) }
        }, desk ? gesture : "drag")
    }
    function endDrag() { dragIds = []; guideX = NaN; guideY = NaN; EditBus.endDrag(); publishBoxes() }

    // Tiradores: escala y giro desde el centro (como el motor del reloj); tamaño en las
    // formas e imágenes sin girar.
    property var tf: null
    function transformStart(kind, edges, scene) {
        const id = settings.selection[0], e = doc ? Studio.find(doc.elements, id) : null, it = itemFor(id)
        if (!e || !it || e.locked || !overlay) return
        tf = {kind: kind, edges: edges, frame: EditBus.frameOf(it, Qt.rect(0, 0, it.width, it.height), overlay), start: scene,
            s0: e.scale, r0: e.rotation, w0: e.width, h0: e.height, x0: e.x, y0: e.y, pivot: "center", min: 0.1, max: 10, id: id,
            alignF: e.align === 1 ? 0.5 : e.align === 2 ? 1 : 0}
        gesture = EditBus.gestureKey()
    }
    function transformMove(kind, edges, scene, modifiers) {
        if (!tf) return
        const v = Snap.transform(tf, scene, modifiers), t = tf
        const d = kind === "resize" ? sceneDelta(t.start, v.dx, v.dy) : null
        settings.editStudio(doc2 => {
            const e = Studio.find(doc2.elements, t.id)
            if (!e) return false
            if (t.kind === "scale") e.scale = v.scale
            else if (t.kind === "rotate") e.rotation = v.rotation
            else {
                e.width = Math.max(1, v.w); e.height = Math.max(1, v.h)
                // La posición del motor depende de la alineación del elemento.
                e.x = Math.round(t.x0 + d.x + (v.w - t.w0) * t.alignF); e.y = Math.round(t.y0 + d.y)
            }
        }, gesture)
    }
    function transformEnd() { tf = null; publishBoxes() }

    // Marcos de los elementos en pantalla (región de entrada de ClockWidget).
    function deskRects(reach) {
        const out = []
        if (!doc || !overlay) return out
        for (let i = 0; i < doc.elements.length; ++i) {
            const it = elements.itemAt(i), e = doc.elements[i]
            if (!it || !it.visible) continue
            const f = EditBus.frameOf(it, Qt.rect(0, 0, it.width, it.height), overlay)
            const pad = deskActive && settings.selection.indexOf(e.id) >= 0 ? reach : 2
            out.push([Math.floor(f.x - pad), Math.floor(f.y - pad), Math.ceil(f.bw + 2 * pad), Math.ceil(f.bh + 2 * pad)])
        }
        if (ctxMenu.visible) out.push([Math.floor(ctxMenu.x), Math.floor(ctxMenu.y), Math.ceil(ctxMenu.width), Math.ceil(ctxMenu.height)])
        return out
    }
    onDeskChanged: { if (!desk) ctxMenu.close(); regionsChanged() }
    onDeskActiveChanged: regionsChanged()
    Connections {
        target: layer.settings
        function onSelectionChanged() { layer.regionsChanged(); if (layer.deskActive) EditBus.noteSelection("clock", layer.settings.selection) }
    }

    // Adaptador del reloj para el sistema común de edición.
    QtObject {
        id: adapter
        readonly property string component: "clock"
        readonly property var screen: layer.screenRef
        function editItems() {
            const out = []
            if (!layer.doc || !layer.overlay) return out
            for (let i = 0; i < layer.doc.elements.length; ++i) {
                const it = elements.itemAt(i), e = layer.doc.elements[i]
                if (!it || !it.visible) continue
                const f = EditBus.frameOf(it, Qt.rect(0, 0, it.width, it.height), layer.overlay)
                out.push({key: "clock:" + e.id, component: "clock", id: e.id, name: e.name, x: f.x, y: f.y, w: f.bw, h: f.bh, locked: e.locked, hidden: false})
            }
            return out
        }
        function selectIds(ids, additive) {
            const s = layer.settings
            if (additive) { let cur = s.selection.slice(); for (const id of ids) cur = cur.indexOf(id) >= 0 ? cur.filter(x => x !== id) : cur.concat([id]); s.selection = cur }
            else s.selection = ids.slice()
        }
        function selectedIds() { return layer.settings.selection.slice() }
        property string batch: ""
        function beginBatch() { batch = EditBus.gestureKey() }
        function endBatch() { batch = "" }
        function moveBy(id, dx, dy) {
            const it = layer.itemFor(id)
            const c = it ? it.mapToItem(layer.overlay, it.width / 2, it.height / 2) : Qt.point(0, 0)
            const d = layer.sceneDelta(c, dx, dy)
            layer.settings.editStudio(doc2 => { const e = Studio.find(doc2.elements, id); if (!e || e.locked) return false; e.x = Math.round(e.x + d.x); e.y = Math.round(e.y + d.y) }, batch)
        }
        readonly property var styleSkip: ["id", "name", "kind", "x", "y", "group", "locked", "visible", "follows", "text", "format", "source", "align"]
        function canDo(action, ids) {
            const list = ids.map(id => Studio.find(layer.doc.elements, id)).filter(e => e)
            if (!list.length) return false
            switch (action) {
            case "select": return false
            case "lock": return list.some(e => !e.locked)
            case "unlock": return list.some(e => e.locked)
            case "copyStyle": return list.length === 1
            case "pasteStyle": return list.every(e => EditBus.canPasteStyle("clock", e.kind))
            case "resetTransform": return list.some(e => !e.locked && (e.rotation || e.scale !== 1))
            default: return true
            }
        }
        function doAction(action, ids) {
            const s = layer.settings
            if (action === "deselect") { s.selection = []; return }
            if (action === "copyStyle") { const e = Studio.find(layer.doc.elements, ids[0]); if (e) EditBus.copyStyle("clock", e.kind, e); return }
            const made = []
            s.editStudio(d => {
                const pick = d.elements.filter(e => ids.indexOf(e.id) >= 0)
                if (action === "duplicate") {
                    const copies = []
                    for (const e of pick) { const c = Studio.copy(e); c.id = Studio.newId(d, "e"); c.name = e.name + " (copia)"; c.x += 12; c.y += 12; c.locked = false; c.follows = ""; copies.push(c); made.push(c.id) }
                    d.elements = d.elements.concat(copies)
                } else if (action === "delete") {
                    return Studio.removeElements(d, ids)
                } else if (action === "lock" || action === "unlock") pick.forEach(e => e.locked = action === "lock")
                else if (action === "hide") pick.forEach(e => e.visible = false)
                else if (action === "pasteStyle") { let any = false; pick.forEach(e => { if (EditBus.pasteInto(e, adapter.styleSkip)) any = true }); return any }
                else if (action === "resetTransform") pick.forEach(e => { if (!e.locked) { e.rotation = 0; e.scale = 1 } })
                else if (action === "raise" || action === "lower") {
                    const rest = d.elements.filter(e => ids.indexOf(e.id) < 0)
                    d.elements = action === "raise" ? rest.concat(pick) : pick.concat(rest)
                } else return false
            }, "")
            if (action === "duplicate" && made.length) s.selection = made
            else if (action === "delete" || action === "hide") s.selection = s.selection.filter(id => ids.indexOf(id) < 0)
        }
    }
    onScreenRefChanged: if (desk) { EditBus.unregister(adapter); EditBus.register(adapter) }
    readonly property bool registered: desk
    onRegisteredChanged: if (registered) EditBus.register(adapter); else EditBus.unregister(adapter)
    Component.onCompleted: if (registered) EditBus.register(adapter)
    Component.onDestruction: EditBus.unregister(adapter)

    // Cuadros de selección y menú contextual, en coordenadas de pantalla.
    Item {
        parent: layer.overlay
        anchors.fill: parent
        visible: layer.desk
        Repeater {
            model: layer.deskActive ? layer.settings.selection : []
            delegate: EditSelectionBox {
                required property string modelData
                required property int index
                readonly property var it: layer.itemFor(modelData)
                readonly property var el: layer.doc ? Studio.find(layer.doc.elements, modelData) : null
                visible: !!it && !!el && it.visible
                frame: it && el ? (el.x, el.y, el.scale, el.rotation, el.width, el.height, el.size, it.width, it.height, layer.now,
                    EditBus.frameOf(it, Qt.rect(0, 0, it.width, it.height), layer.overlay)) : ({ox: 0, oy: 0, w: 0, h: 0, angle: 0})
                label: el ? el.name : ""
                locked: !!el && el.locked
                canScale: index === 0
                canRotate: index === 0
                canResize: index === 0 && !!el && ["line", "rect", "circle", "image"].indexOf(el.kind) >= 0 && !el.rotation
                onStarted: (kind, edges, p) => layer.transformStart(kind, edges, p)
                onMoved: (kind, edges, p, mods) => layer.transformMove(kind, edges, p, mods)
                onEnded: layer.transformEnd()
            }
        }
        EditContextMenu { id: ctxMenu; onVisibleChanged: layer.regionsChanged() }
    }

    // Element boxes for the editor's alignment tools (only while editing on this screen).
    function publishBoxes() {
        if (!editing || !doc) return
        const boxes = {}
        for (let i = 0; i < doc.elements.length; ++i) {
            const it = elements.itemAt(i)
            if (it) boxes[doc.elements[i].id] = {x: it.x, y: it.y, w: it.width, h: it.height}
        }
        settings.studioBoxes = boxes
    }
    onEditingChanged: Qt.callLater(publishBoxes)

    // ----------------------------------------------------------------- stage
    Item {
        id: stage
        width: layer.width; height: layer.height
        readonly property var ov: layer.clockFx
        x: ov ? ov.dx : 0
        y: ov ? ov.dy : 0
        scale: ov ? ov.scale : 1
        rotation: ov ? ov.rot : 0
        opacity: ov ? ov.opacity : 1
        Repeater {
            id: elements
            model: layer.doc ? layer.doc.elements.length : 0
            delegate: ClockStudioElement {
                required property int index
                element: layer.doc && layer.doc.elements[index] ? layer.doc.elements[index] : layer.blank
                settings: layer.settings
                use24: layer.use24
                followShown: !element.follows || Studio.shown(layer.doc, element)
                text: Studio.isText(element.kind) ? Studio.clockText(element, layer.now, layer.use24, layer.locale) : ""
                colorEpoch: element.color.mode === "uniform" || element.color.change === "none" ? 0
                    : Studio.epoch(element.color.change, element.color.interval, layer.now.getTime(), layer.beats)
                ov: layer.fx[element.id] || null
                clockOv: layer.clockStyle
                selected: !layer.desk && layer.editing && layer.settings.selection.indexOf(element.id) >= 0
                hoverWanted: layer.active && (layer.hoverIds[element.id] === true || layer.hoverIds.clock === true)
                editable: layer.pointerEditing || layer.desk
                controller: layer
                onHoverEntered: layer.hovered(element.id)
            }
        }
    }

    // --------------------------------------------------- grid and guides
    Canvas {
        anchors.fill: parent
        visible: layer.editing && !layer.desk && !!layer.doc && EditBus.prefs.grid.show
        readonly property int size: EditBus.prefs.grid.size
        onSizeChanged: requestPaint()
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onVisibleChanged: if (visible) requestPaint()
        onPaint: {
            const ctx = getContext("2d")
            ctx.reset()
            ctx.strokeStyle = "rgba(255,79,125,0.22)"
            ctx.lineWidth = 1
            ctx.beginPath()
            for (let x = 0; x <= width; x += size) { ctx.moveTo(x + 0.5, 0); ctx.lineTo(x + 0.5, height) }
            for (let y = 0; y <= height; y += size) { ctx.moveTo(0, y + 0.5); ctx.lineTo(width, y + 0.5) }
            ctx.stroke()
        }
    }
    Rectangle { visible: !isNaN(layer.guideX); x: layer.guideX; y: -4000; width: 1; height: 8000; color: "#36d6ff" }
    Rectangle { visible: !isNaN(layer.guideY); y: layer.guideY; x: -4000; height: 1; width: 8000; color: "#36d6ff" }
}
