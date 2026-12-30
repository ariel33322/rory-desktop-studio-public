pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import "SysMonStudio.js" as M
import "StudioSnap.js" as Snap
import "decor"
import "edit"

// Rory System Monitor Studio on the desktop: one surface per screen on the
// Bottom layer (over the wallpaper, under the windows), only as large as the
// indicators it draws. It takes no clicks outside editing, except where the
// user enabled details, hover or right click. Frames run only while a value
// or colour transition or an animation is playing.
PanelWindow {
    id: layer
    required property ShellScreen modelData
    required property var studio
    required property var monitor
    readonly property var doc: monitor.view
    readonly property bool shown: monitor.layerShown && !!doc
        && modelData === (monitor.editorOpen && monitor.editorScreen ? monitor.editorScreen : studio.targetScreen)
    readonly property bool editing: shown && monitor.editorOpen
    // Edición común sobre el escritorio (cualquier editor de Studio abierto en esta
    // pantalla): los indicadores se pueden seleccionar; si el editor abierto no es el
    // del monitor, pulsarlos cambia a él. `active` = el editor del monitor está abierto.
    readonly property bool desk: shown && EditBus.editing && EditBus.sameScreen(EditBus.screen, modelData)
    readonly property bool active: desk && editing
    readonly property bool animate: shown
    property int tweens: 0
    property var fx: ({})
    property var runs: []
    property real guideX: NaN
    property real guideY: NaN
    property double now: Date.now()
    signal frame(real now)
    readonly property var blank: Object.assign(M.elementDefaults("text"), {id: "", visible: false})

    screen: modelData
    visible: shown
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Bottom
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    WlrLayershell.namespace: "rory-monitor-studio"
    anchors { top: true; left: true; right: editing; bottom: editing }
    margins { left: editing ? 0 : bounds.x; top: editing ? 0 : bounds.y }
    implicitWidth: editing ? modelData.width : bounds.width
    implicitHeight: editing ? modelData.height : bounds.height
    // Solo donde hay algo que pulsar: los indicadores (al editar) o los puntos con
    // clics activados. Nunca toda la pantalla (no bloquea aplicaciones).
    mask: Region { regions: layer.hitRegions }

    // ------------------------------------------------------------ bounds
    // Union of the elements as designed (animations move inside the margin).
    property rect bounds: Qt.rect(0, 0, 1, 1)
    readonly property bool tooltips: !!doc && doc.elements.some(e => e.kind === "metric" && e.tooltip)
    function relayout() {
        if (!doc) return
        let x0 = 1e9, y0 = 1e9, x1 = -1e9, y1 = -1e9
        // Room around each element only for what can draw outside it: shadows,
        // neon and animations (the surface stays as small as the design).
        const animated = {}
        for (const as of doc.assignments) if (as.enabled) for (const t of targetsOf(as)) animated[t] = true
        for (let i = 0; i < doc.elements.length; ++i) {
            const e = doc.elements[i], it = elements.itemAt(i)
            if (!e.visible || !it) continue
            const lb = e.labels, glow = e.neon.enabled || e.shadow.enabled
                || ["name", "value", "unit", "icon"].some(k => lb[k] && lb[k].visible && (lb[k].neon.enabled || lb[k].shadow.enabled))
            const pad = (animated[e.id] ? 48 : 0) + (glow ? 40 : 0) + 2
            const r = it.extent, a = e.rotation * Math.PI / 180, c = Math.cos(a), s = Math.sin(a)
            for (const p of [[r.x, r.y], [r.x + r.width, r.y], [r.x, r.y + r.height], [r.x + r.width, r.y + r.height]]) {
                const px = e.x + (p[0] * c - p[1] * s) * e.scale, py = e.y + (p[0] * s + p[1] * c) * e.scale
                x0 = Math.min(x0, px - pad); y0 = Math.min(y0, py - pad); x1 = Math.max(x1, px + pad); y1 = Math.max(y1, py + pad)
            }
        }
        if (x0 > x1) { bounds = Qt.rect(0, 0, 1, 1); return }
        const pad = 0, extra = tooltips ? 260 : 0, q = 16
        const bx = Math.max(0, Math.floor((x0 - pad - extra) / q) * q), by = Math.max(0, Math.floor((y0 - pad - extra / 2) / q) * q)
        const bx1 = Math.min(modelData.width, Math.ceil((x1 + pad + extra) / q) * q), by1 = Math.min(modelData.height, Math.ceil((y1 + pad + extra / 2) / q) * q)
        const next = Qt.rect(bx, by, Math.max(1, bx1 - bx), Math.max(1, by1 - by))
        if (next.x !== bounds.x || next.y !== bounds.y || next.width !== bounds.width || next.height !== bounds.height) bounds = next
        rebuildMask()
    }
    Timer { id: relayoutSoon; interval: 30; onTriggered: layer.relayout() }
    onDocChanged: { relayoutSoon.restart(); refreshRuns() }
    onShownChanged: { relayoutSoon.restart(); if (!shown) runs = []; else ensureLoops(); compose() }

    // Clickable spots outside editing (details, hover triggers, right click).
    property list<Region> hitRegions
    Component { id: regionFactory; Region {} }
    readonly property var hoverIds: {
        const ids = {}
        if (!doc) return ids
        for (const a of doc.assignments) if (a.enabled && a.trigger === "hover") for (const t of targetsOf(a)) ids[t] = true
        return ids
    }
    function wantsPointer(e) { return !!doc && (e.tooltip || doc.rightClick || hoverIds[e.id] === true) }
    // The input region is only sent again when it really changes.
    property string maskKey: ""
    function rebuildMask() {
        const rects = []
        if (doc && desk) {
            // Edición: cada elemento visible, el cuadro de la selección con sus tiradores
            // y el menú contextual mientras está abierto.
            const reach = 34
            for (let i = 0; i < doc.elements.length; ++i) {
                const e = doc.elements[i], it = elements.itemAt(i)
                if (!it || !e.visible) continue
                const f = EditBus.frameOf(it, it.extent, stage)
                const pad = active && monitor.selection.indexOf(e.id) >= 0 ? reach : 2
                rects.push([Math.floor(f.x + stage.x - pad), Math.floor(f.y + stage.y - pad), Math.ceil(f.bw + 2 * pad), Math.ceil(f.bh + 2 * pad)])
            }
            if (ctxMenu.visible) rects.push([Math.floor(ctxMenu.x + stage.x), Math.floor(ctxMenu.y + stage.y), Math.ceil(ctxMenu.width), Math.ceil(ctxMenu.height)])
        } else if (doc && !editing) {
            for (let i = 0; i < doc.elements.length; ++i) {
                const e = doc.elements[i], it = elements.itemAt(i)
                if (!it || !e.visible || !wantsPointer(e)) continue
                const r = it.mapToItem(stage, it.extent.x, it.extent.y, it.extent.width, it.extent.height)
                rects.push([Math.floor(r.x + stage.x), Math.floor(r.y + stage.y), Math.ceil(r.width), Math.ceil(r.height)])
            }
        }
        const key = JSON.stringify(rects)
        if (key === maskKey) return
        maskKey = key
        const old = Array.from(hitRegions)
        hitRegions = rects.map(r => regionFactory.createObject(layer, {x: r[0], y: r[1], width: r[2], height: r[3]}))
        for (const r of old) r.destroy()
    }
    onEditingChanged: { relayoutSoon.restart(); Qt.callLater(rebuildMask) }
    onDeskChanged: { if (!desk) { ctxMenu.close(); EditBus.unregister(adapter) } else EditBus.register(adapter); Qt.callLater(rebuildMask) }
    Component.onCompleted: if (desk) EditBus.register(adapter)
    Component.onDestruction: EditBus.unregister(adapter)
    Connections {
        target: layer.monitor
        function onSelectionChanged() { Qt.callLater(layer.rebuildMask); if (layer.active) EditBus.noteSelection("monitor", layer.monitor.selection) }
    }

    // ------------------------------------------------------------ animation
    function elementIndex(id) { return doc ? doc.elements.findIndex(e => e.id === id) : -1 }
    function itemFor(id) { const i = elementIndex(id); return i >= 0 ? elements.itemAt(i) : null }
    function targetsOf(a) { return a.targets.length ? a.targets : doc.elements.filter(e => e.kind === "metric").map(e => e.id) }
    function start(a) {
        const anim = M.resolveAnimation(doc, a)
        if (!anim || !anim.tracks.length) return
        runs = runs.filter(r => r.aid !== a.id).concat([{aid: a.id, anim: anim, targets: targetsOf(a),
            start: Date.now() + a.params.delay, dur: M.effectiveDuration(anim, a), loop: a.trigger === "loop" || anim.loop === true && a.trigger === "loop"}])
    }
    function stopAll() { runs = []; compose() }
    function ensureLoops() {
        if (!doc || !shown) return
        for (const a of doc.assignments) if (a.enabled && a.trigger === "loop" && !runs.some(r => r.aid === a.id)) start(a)
    }
    function refreshRuns() {
        const keep = []
        for (const r of runs) {
            const a = doc ? M.find(doc.assignments, r.aid) : null
            if (!a || !a.enabled) continue
            const anim = M.resolveAnimation(doc, a)
            if (anim) keep.push(Object.assign({}, r, {anim: anim, targets: targetsOf(a), dur: M.effectiveDuration(anim, a), loop: a.trigger === "loop"}))
        }
        runs = keep
        ensureLoops()
        compose()
    }
    function compose() {
        const out = {}, t = Date.now(), keep = []
        let changed = false
        for (const r of runs) {
            let f = (t - r.start) / r.dur
            if (f < 0) { keep.push(r); continue }
            if (f >= 1) { if (!r.loop) { changed = true; continue } f = f % 1 }
            keep.push(r)
            M.evaluate(r.anim, f, r.targets, out)
        }
        if (changed) runs = keep
        const p = monitor.preview
        if (p && editing && p.anim) M.evaluate(p.anim, p.t, p.targets.length ? p.targets : doc.elements.filter(e => e.kind === "metric").map(e => e.id), out)
        publish(out)
    }
    // Overlays keep their identity while their values do not change.
    property var overlayCache: ({})
    function publish(out) {
        const cache = overlayCache, next = {}, nextCache = {}
        let changed = false
        for (const id in out) {
            const json = JSON.stringify(out[id])
            const hit = cache[id] && cache[id].json === json ? cache[id] : {json: json, obj: out[id]}
            if (hit !== cache[id]) changed = true
            next[id] = hit.obj; nextCache[id] = hit
        }
        for (const id in cache) if (!nextCache[id]) changed = true
        overlayCache = nextCache
        if (changed) fx = next
    }
    // One ticker for transitions and animations, at the design's rate (30 fps by default).
    readonly property int fps: doc ? doc.fps : 30
    readonly property bool ticking: shown && (tweens > 0 || runs.length > 0)
    FrameAnimation {
        running: layer.ticking && layer.fps >= 60
        onTriggered: { const t = Date.now(); layer.frame(t); if (layer.runs.length) layer.compose() }
    }
    Timer {
        interval: Math.round(1000 / Math.max(1, layer.fps)); repeat: true
        running: layer.ticking && layer.fps < 60
        onTriggered: { const t = Date.now(); layer.frame(t); if (layer.runs.length) layer.compose() }
    }
    onRunsChanged: if (!runs.length) compose()
    Connections {
        target: layer.monitor
        function onPlay(id) { const a = layer.doc ? M.find(layer.doc.assignments, id) : null; if (a && layer.shown) layer.start(a) }
        function onStopAll() { layer.stopAll() }
        function onPreviewChanged() { layer.compose() }
    }
    // Time-based colour changes need the clock: one tick per second, only then.
    readonly property bool needsClock: shown && !!doc && doc.elements.some(e => ["second", "minute", "hour", "interval"].indexOf(e.color.change) >= 0 && e.color.mode !== "uniform" && e.color.mode !== "value")
        || shown && !!doc && doc.assignments.some(a => a.enabled && a.trigger === "interval")
    Timer {
        interval: 1000 - (Date.now() % 1000) + 5; repeat: true; running: layer.needsClock
        onTriggered: { interval = 1000 - (Date.now() % 1000) + 5; const before = layer.now; layer.now = Date.now(); layer.intervalTriggers(before, layer.now) }
    }

    // -------------------------------------------------------------- triggers
    // Evaluated on every new measurement, against the raw values (never the animated ones).
    property var triggerState: ({})
    function intervalTriggers(before, after) {
        if (!doc) return
        for (const a of doc.assignments)
            if (a.enabled && a.trigger === "interval" && Math.floor(before / 1000 / a.interval) !== Math.floor(after / 1000 / a.interval)) start(a)
    }
    Connections {
        target: layer.monitor
        function onSamplesChanged() { layer.evaluateTriggers() }
    }
    function evaluateTriggers() {
        if (!doc || !shown) return
        const states = triggerState
        for (const a of doc.assignments) {
            if (!a.enabled || ["change", "above", "below", "state"].indexOf(a.trigger) < 0) continue
            const src = M.find(doc.elements, a.source || (a.targets.length ? a.targets[0] : ""))
            if (!src || src.kind !== "metric") continue
            const res = M.resolve(monitor.sample, src.metric, src.arg, monitor.ctx)
            const st = states[a.id] || (states[a.id] = {})
            const v = res.state === "ok" ? res.v : null
            let fire = false
            if (a.trigger === "change") fire = st.v !== undefined && v !== null && st.v !== null && Math.abs(v - st.v) > a.params.delta
            else if (a.trigger === "state") fire = st.key !== undefined && st.key !== res.key
            else fire = M.crossing(a.trigger, v, a.params.threshold, src.hysteresis, st)
            st.v = v; st.key = res.key
            if (fire && !(runs.some(r => r.aid === a.id) && a.trigger === "change")) start(a)
        }
    }

    // --------------------------------------------------------- pointer
    property var hoverItem: null
    function hoverChanged(it, inside) {
        if (inside) {
            hoverItem = it
            if (!editing && doc) for (const a of doc.assignments)
                if (a.enabled && a.trigger === "hover" && targetsOf(a).indexOf(it.e.id) >= 0 && !runs.some(r => r.aid === a.id)) start(a)
        } else if (hoverItem === it) hoverItem = null
    }
    property var dragIds: []
    property var dragOrigins: ({})
    property point dragStart
    property string dragPrimary: ""
    property var dragRect: null
    property string gesture: ""
    function pressed(it, mouse, area) {
        const id = it.e.id
        if (desk && !active) {
            // Otro editor abierto: el clic cambia al del monitor y selecciona el indicador.
            if (mouse.button === Qt.LeftButton) EditBus.select("monitor", [id], false, modelData)
            return
        }
        if (!active) {
            if (mouse.button === Qt.RightButton && doc.rightClick) monitor.openEditor(modelData, it.e.id)
            return
        }
        const additive = (mouse.modifiers & (Qt.ShiftModifier | Qt.ControlModifier)) !== 0
        if (mouse.button === Qt.RightButton) {
            if (monitor.selection.indexOf(id) < 0) monitor.select(id, false)
            const p = area.mapToItem(stage, mouse.x, mouse.y)
            const under = Snap.hits(EditBus.items(modelData), p.x, p.y)
            ctxMenu.popup(p.x, p.y, adapter, monitor.selection.slice(), under)
            return
        }
        ctxMenu.close()
        if (!(additive && monitor.selection.indexOf(id) >= 0 && monitor.selection.length > 1)) monitor.select(id, additive)
        if (EditBus.tool !== "move") return
        const moving = {}
        for (const sid of monitor.withGroups(monitor.selection)) {
            const e = M.find(doc.elements, sid)
            if (e && !e.locked) moving[sid] = true
        }
        dragIds = Object.keys(moving)
        if (!dragIds.length) return
        const origins = {}
        for (const e of doc.elements) if (moving[e.id]) origins[e.id] = {x: e.x, y: e.y}
        dragOrigins = origins
        dragStart = area.mapToItem(stage, mouse.x, mouse.y)
        dragPrimary = moving[id] ? id : dragIds[0]
        const f = EditBus.frameOf(itemFor(dragPrimary), itemFor(dragPrimary).extent, stage)
        dragRect = {x: f.x, y: f.y, w: f.bw, h: f.bh}
        gesture = EditBus.gestureKey()
        EditBus.beginDrag("monitor", dragIds, modelData)
    }
    function dragged(it, mouse, area) {
        if (!active || !dragIds.length) return
        const p = area.mapToItem(stage, mouse.x, mouse.y)
        const r = EditBus.snapMove(dragRect, p.x - dragStart.x, p.y - dragStart.y, EditBus.freeDrag(mouse.modifiers))
        const dx = Math.round(r.dx), dy = Math.round(r.dy), origins = dragOrigins
        monitor.editStudio(d => { for (const e of d.elements) if (origins[e.id]) { e.x = Math.round(origins[e.id].x + dx); e.y = Math.round(origins[e.id].y + dy) } }, gesture)
    }
    function released() { dragIds = []; EditBus.endDrag() }

    // Tiradores del cuadro de selección: escala (esquinas, desde el origen del
    // indicador), tamaño (lados, solo indicadores gráficos y decoraciones) y giro.
    property var tf: null
    function transformStart(kind, edges, point) {
        const e = monitor.primaryElement, it = itemFor(monitor.primaryId)
        if (!e || !it || e.locked) return
        const p = stage.mapFromItem(null, point.x, point.y)
        tf = {kind: kind, edges: edges, frame: EditBus.frameOf(it, Qt.rect(0, 0, it.width, it.height), stage), start: p,
            s0: e.scale, r0: e.rotation, w0: e.width, h0: e.height, x0: e.x, y0: e.y, pivot: "origin", min: 0.05, max: 20, id: e.id}
        gesture = EditBus.gestureKey()
        if (kind === "resize" && !e.rotation) EditBus.beginDrag("monitor", [e.id], modelData)
    }
    function transformMove(kind, edges, point, modifiers) {
        if (!tf) return
        const p = stage.mapFromItem(null, point.x, point.y)
        const v = Snap.transform(tf, p, modifiers), t = tf
        monitor.editStudio(d => {
            const e = M.find(d.elements, t.id)
            if (!e) return false
            if (t.kind === "scale") e.scale = v.scale
            else if (t.kind === "rotate") e.rotation = v.rotation
            else { e.width = Math.max(1, v.w); e.height = Math.max(1, v.h); e.x = t.x0 + v.dx; e.y = t.y0 + v.dy }
        }, gesture)
    }
    function transformEnd() { tf = null; EditBus.endDrag() }

    // Adaptador del monitor para el sistema común de edición.
    QtObject {
        id: adapter
        readonly property string component: "monitor"
        readonly property var screen: layer.modelData
        function editItems() {
            const out = []
            if (!layer.doc) return out
            for (let i = 0; i < layer.doc.elements.length; ++i) {
                const e = layer.doc.elements[i], it = elements.itemAt(i)
                if (!it || !e.visible) continue
                const f = EditBus.frameOf(it, it.extent, stage)
                out.push({key: "monitor:" + e.id, component: "monitor", id: e.id, name: e.name, x: f.x, y: f.y, w: f.bw, h: f.bh, locked: e.locked, hidden: !e.visible})
            }
            return out
        }
        function selectIds(ids, additive) {
            if (!ids.length) { layer.monitor.select(""); return }
            if (additive) for (const id of ids) layer.monitor.select(id, true)
            else layer.monitor.selection = ids.slice()
        }
        function selectedIds() { return layer.monitor.selection.slice() }
        function moveBy(id, dx, dy) {
            layer.monitor.editStudio(d => { const e = M.find(d.elements, id); if (!e || e.locked) return false; e.x += dx; e.y += dy }, adapter.batch)
        }
        property string batch: ""
        function beginBatch() { batch = EditBus.gestureKey() }
        function endBatch() { batch = "" }
        readonly property var styleSkip: ["id", "name", "kind", "x", "y", "group", "locked", "visible", "metric", "arg", "labels.name.text"]
        function canDo(action, ids) {
            const list = ids.map(id => M.find(layer.doc.elements, id)).filter(e => e)
            if (!list.length) return false
            const one = list.length === 1 ? list[0] : null
            switch (action) {
            case "select": return false
            case "lock": return list.some(e => !e.locked)
            case "unlock": return list.some(e => e.locked)
            case "copyStyle": return !!one
            case "pasteStyle": return list.every(e => EditBus.canPasteStyle("monitor", e.kind))
            case "resetTransform": return list.some(e => !e.locked && (e.rotation || e.scale !== 1))
            default: return true
            }
        }
        function doAction(action, ids) {
            const m = layer.monitor
            if (action === "deselect") { m.select(""); return }
            if (action === "copyStyle") { const e = M.find(layer.doc.elements, ids[0]); if (e) EditBus.copyStyle("monitor", e.kind, e); return }
            let made = []
            m.editStudio(d => {
                const pick = d.elements.filter(e => ids.indexOf(e.id) >= 0)
                if (action === "duplicate") for (const src of pick) {
                    const n = M.copy(src)
                    n.id = M.newId(d, src.kind === "metric" ? "m" : "d"); n.name = src.name + " (copia)"; n.x += 24; n.y += 24; n.locked = false
                    d.elements.splice(d.elements.indexOf(src) + 1, 0, n); made.push(n.id)
                }
                else if (action === "delete") {
                    d.elements = d.elements.filter(e => ids.indexOf(e.id) < 0)
                    d.assignments.forEach(a => { a.targets = a.targets.filter(t => ids.indexOf(t) < 0) })
                }
                else if (action === "lock" || action === "unlock") pick.forEach(e => e.locked = action === "lock")
                else if (action === "hide") pick.forEach(e => e.visible = false)
                else if (action === "pasteStyle") { let any = false; pick.forEach(e => { if (EditBus.pasteInto(e, adapter.styleSkip)) any = true }); return any }
                else if (action === "resetTransform") pick.forEach(e => { if (!e.locked) { e.rotation = 0; e.scale = 1 } })
                else if (action === "raise" || action === "lower") {
                    const rest = d.elements.filter(e => ids.indexOf(e.id) < 0)
                    d.elements = action === "raise" ? rest.concat(pick) : pick.concat(rest)
                }
                else return false
            }, "")
            // Selección automática: lo nuevo queda seleccionado; lo borrado u ocultado sale de la selección.
            if (action === "duplicate" && made.length) m.selection = made
            else if (action === "delete" || action === "hide") m.selection = m.selection.filter(id => ids.indexOf(id) < 0)
        }
    }

    // ----------------------------------------------------------------- stage
    FrameProbe { surface: "monitor-studio" }
    Item {
        id: stage
        x: layer.editing ? 0 : -layer.bounds.x
        y: layer.editing ? 0 : -layer.bounds.y
        width: layer.modelData.width; height: layer.modelData.height
        // (Cuadrícula y guías: capa común StudioGuideLayer.)
        Canvas {
            anchors.fill: parent
            visible: false
            readonly property int size: layer.doc ? layer.doc.grid.size : 16
            onSizeChanged: requestPaint()
            onVisibleChanged: if (visible) requestPaint()
            onPaint: {
                const ctx = getContext("2d")
                ctx.reset()
                ctx.strokeStyle = "rgba(255,79,125,0.22)"; ctx.lineWidth = 1; ctx.beginPath()
                for (let x = 0; x <= width; x += size) { ctx.moveTo(x + 0.5, 0); ctx.lineTo(x + 0.5, height) }
                for (let y = 0; y <= height; y += size) { ctx.moveTo(0, y + 0.5); ctx.lineTo(width, y + 0.5) }
                ctx.stroke()
            }
        }
        Repeater {
            id: elements
            objectName: "monitorStudioElements"
            model: layer.doc ? layer.doc.elements.length : 0
            delegate: SysMonStudioItem {
                required property int index
                element: layer.doc && layer.doc.elements[index] ? layer.doc.elements[index] : layer.blank
                monitor: layer.monitor
                host: layer
                ov: layer.fx[element.id] || null
                selected: false                  // cuadro común: EditSelectionBox
                editable: layer.desk
                pointerWanted: layer.shown && !layer.desk && !layer.editing && layer.wantsPointer(element)
                onExtentChanged: relayoutSoon.restart()
            }
        }
        // Cuadros de selección (el principal con tiradores) y menú contextual.
        Repeater {
            model: layer.active ? layer.monitor.selection : []
            delegate: EditSelectionBox {
                required property string modelData
                required property int index
                readonly property var it: layer.itemFor(modelData)
                readonly property var el: layer.doc ? M.find(layer.doc.elements, modelData) : null
                visible: !!it && !!el
                frame: it && el ? (el.x, el.y, el.scale, el.rotation, el.width, el.height, it.extent, EditBus.frameOf(it, Qt.rect(0, 0, it.width, it.height), stage)) : ({ox: 0, oy: 0, w: 0, h: 0, angle: 0})
                label: el ? el.name : ""
                locked: !!el && el.locked
                canScale: index === 0
                canRotate: index === 0
                canResize: index === 0 && !!it && (it.graphic || !it.isMetric)
                onStarted: (kind, edges, p) => layer.transformStart(kind, edges, p)
                onMoved: (kind, edges, p, mods) => layer.transformMove(kind, edges, p, mods)
                onEnded: layer.transformEnd()
            }
        }
        EditContextMenu { id: ctxMenu; onVisibleChanged: Qt.callLater(layer.rebuildMask) }
        // Details on hover (only indicators with «Información al pasar el cursor»).
        Rectangle {
            id: tip
            readonly property var it: layer.hoverItem
            visible: !!it && it.isMetric && it.e.tooltip && !layer.editing
            readonly property point at: it ? it.mapToItem(stage, it.extent.x + it.extent.width, it.extent.y) : Qt.point(0, 0)
            x: Math.min(at.x + 10, layer.bounds.x + layer.bounds.width - width - 4)
            y: Math.max(layer.bounds.y + 4, at.y)
            width: tipText.implicitWidth + 20; height: tipText.implicitHeight + 16
            radius: 10; color: "#e6170a12"; border.color: "#80ff5b9a"
            Text {
                id: tipText
                x: 10; y: 8
                color: "#ffe6f0"; font.pixelSize: 12; lineHeight: 1.15
                text: tip.visible ? layer.details(tip.it) : ""
            }
        }
    }
    function details(it) {
        const m = M.metric(it.e.metric), res = it.res
        const lines = [it.e.name, (m ? m.name : "") + (it.e.arg ? " · " + it.e.arg : ""), "Valor: " + it.valueString]
        const h = monitor.histories[monitor.historyKey(it.e)]
        if (h && h.points.length) {
            const pts = h.points, f = v => M.valueText(M.format({v: v, state: "ok"}, it.e.metric, it.e), it.e)
            lines.push("Mín. " + f(Math.min(...pts)) + " · máx. " + f(Math.max(...pts)) + " · media " + f(pts.reduce((a, b) => a + b, 0) / pts.length))
        }
        if (res.state === "suspended") lines.push("GPU en reposo: no se consulta para no despertarla")
        else if (res.state === "na") lines.push("Sensor no disponible" + (res.note ? ": " + res.note : ""))
        else if (res.note) lines.push(res.note)
        return lines.filter(x => x).join("\n")
    }
}
