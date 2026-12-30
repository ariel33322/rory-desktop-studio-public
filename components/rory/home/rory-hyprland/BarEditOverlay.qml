pragma ComponentBehavior: Bound
import QtQuick
import "BarEngine.js" as E
import "BarGraphics.js" as G
import "ClockStudio.js" as Snap
import "edit"

// Rory Bar Studio · edición directa sobre el escritorio (solo con «Editar en el
// escritorio» activado en Studio). Mientras dura, la barra entera recibe el
// puntero y se distingue con un contorno discontinuo y una etiqueta.
//   · clic: selecciona lo que hay debajo (otro clic en el mismo sitio baja al
//     elemento interior: grupo → capa, contenedor → módulo);
//   · arrastrar: mueve la selección (capas, recortes, contenedores con
//     distribución manual o la barra), con guías y ajuste magnético a bordes y
//     centros de la barra y de los demás elementos, y a la cuadrícula;
//   · tiradores: redimensionar (8) y rotar (capas y recortes);
//   · puntos: con «Editar puntos», mover puntos y tiradores de curva;
//   · arrastrar sobre una zona vacía: selección múltiple por rectángulo.
// Todo cambio se previsualiza en la barra y se guarda al soltar (deshacer/rehacer).
Item {
    id: ov
    required property var surface
    required property var store
    readonly property var bar: surface.bar
    property bool freeDrag: false   // Alt: sin ajuste magnético
    // Edición común: ajuste, cuadrícula y umbral salen de la configuración compartida de
    // guías (la misma en todos los editores); el resto de preferencias de barras sigue igual.
    readonly property bool unified: EditBus.editing
    readonly property bool transformsEnabled: !unified || EditBus.tool === "move"
    readonly property var basePrefs: unified ? Object.assign({}, store.editorPrefs, {snap: EditBus.prefs.snap, grid: EditBus.prefs.grid.snap,
        gridSize: EditBus.prefs.grid.size, threshold: EditBus.prefs.threshold}) : store.editorPrefs
    readonly property var prefs: freeDrag ? Object.assign({}, basePrefs, {snap: false, grid: false}) : basePrefs
    readonly property bool mine: store.bar && store.bar.id === surface.barId
    readonly property var selection: mine ? store.selection : []
    property var guides: []                // [{x}|{y}] en coordenadas de la superficie
    property var marquee: null
    property string hint: ""
    readonly property real bx: surface.barX
    readonly property real by: surface.barY

    // ------------------------------------------------------------ geometría
    function barMatrix() { return G.translate(bx, by) }
    // Marco de un elemento: matriz local→superficie, tamaño y tipo.
    function frameOf(b, id) {
        if (!id || id === b.id) return {kind: "bar", m: barMatrix(), w: surface.barW, h: surface.barH, target: b}
        const t = E.find(b, id)
        if (!t) return null
        if (t.type === "layer" && E.elementWidget(b, id)) return elementFrame(t)
        if (t.type === "layer") {
            if (t.kind === "background") return frameOf(b, b.id)
            if (t.kind === "content") return null
            const lm = E.layerMatrix(b, id)
            return lm ? {kind: "layer", m: G.multiply(barMatrix(), lm.matrix), parent: G.multiply(barMatrix(), lm.parent), w: t.width, h: t.height, target: t} : null
        }
        if (t.type === "cut") {
            const owner = E.cutOwner(b, id)
            const of = owner ? frameOf(b, owner.id) : null
            return of ? {kind: "cut", m: G.multiply(of.m, G.boxMatrix(t)), parent: of.m, w: t.width, h: t.height, target: t, owner: owner} : null
        }
        const it = surface.nodeItems[id]
        if (!it || !it.visible) return null
        const p = it.mapToItem(ov, 0, 0)
        return {kind: "node", m: G.translate(p.x, p.y), w: it.width, h: it.height, target: t}
    }
    // Elemento interno de un módulo (fase 3): su caja dibujada, con las
    // transformaciones de los grupos y del sitio que le da la fila/columna.
    function elementFrame(t) {
        const el = surface.nodeItems[t.id]
        if (!el || !el.visible || !el.drawSpec) return null
        const o = el.mapToItem(ov, 0, 0), ax = el.mapToItem(ov, 1, 0), ay = el.mapToItem(ov, 0, 1)
        const parent = [ax.x - o.x, ax.y - o.y, ay.x - o.x, ay.y - o.y, o.x, o.y]
        const d = el.drawSpec
        return {kind: "layer", element: true, m: G.multiply(parent, G.boxMatrix(d)), parent: parent, w: d.width, h: d.height, target: t}
    }
    // Elemento interno bajo el puntero dentro de un módulo ya elegido (o de uno de sus elementos).
    function pickElement(x, y) {
        const w = store.widget
        if (!w) return ""
        let hit = ""
        const visit = list => {
            for (const e of list) {
                if (!e.enabled) continue
                const f = elementFrame(e)
                if (f) { const q = G.apply(G.invert(f.m), x, y); if (q[0] >= -3 && q[1] >= -3 && q[0] <= f.w + 3 && q[1] <= f.h + 3) hit = e.id }
                if (e.kind === "group" && (store.selectedNode === e.id || E.layerList(bar, store.selectedNode) === e.children)) visit(e.children)
            }
        }
        visit(w.elements)
        return hit
    }
    function corners(f) { return [[0, 0], [f.w, 0], [f.w, f.h], [0, f.h]].map(p => G.apply(f.m, p[0], p[1])) }
    function handles(f) {
        const out = []
        for (const hx of [0, .5, 1]) for (const hy of [0, .5, 1]) if (hx !== .5 || hy !== .5) out.push({hx: hx, hy: hy, p: G.apply(f.m, hx * f.w, hy * f.h)})
        return out
    }
    // Asa de giro a 22 px del lado superior; si quedaría fuera de la superficie
    // (elemento pegado al borde), se pone en el lado opuesto para poder alcanzarla.
    function rotateHandle(f) {
        const c = G.apply(f.m, f.w / 2, f.h / 2)
        const knob = side => { const p = G.apply(f.m, f.w / 2, side); const d = Math.hypot(p[0] - c[0], p[1] - c[1]) || 1; return [p[0] + (p[0] - c[0]) / d * 22, p[1] + (p[1] - c[1]) / d * 22] }
        const top = knob(0)
        const inside = p => p[0] >= 6 && p[1] >= 6 && p[0] <= ov.width - 6 && p[1] <= ov.height - 6
        return inside(top) ? top : knob(f.h)
    }
    function canRotate(f) { return f.kind === "layer" || f.kind === "cut" }
    function canResize(f) { return f.kind !== "node" || f.target.type === "container" }
    function hitShape(a, w, h, m, x, y) {
        const inv = G.invert(m), q = G.apply(inv, x, y)
        if (q[0] < -4 || q[1] < -4 || q[0] > w + 4 || q[1] > h + 4) return false
        if (G.isOpen(a.shape)) return Math.abs(q[1] - h / 2) <= Math.max(6, a.stroke.width)
        return G.inside(G.primitives(a, w, h, G.identity()), q[0], q[1])
    }
    // Capas de arriba abajo, con el punto de inserción del contenido y del fondo.
    function pickAt(x, y) {
        const b = bar
        // 1) recortes del elemento seleccionado
        const primary = store.selectedNode
        const owner = primary ? E.find(b, primary) : b
        const ownerFrame = owner && owner.type !== "cut" ? frameOf(b, owner === b ? b.id : primary) : null
        if (ownerFrame && owner.appearance) {
            for (let i = owner.appearance.cuts.length - 1; i >= 0; i--) {
                const c = owner.appearance.cuts[i]
                const m = G.multiply(ownerFrame.m, G.boxMatrix(c))
                const probe = {shape: c.shape, cuts: [], stroke: G.strokeDefaults()}
                if (hitShape(probe, c.width, c.height, m, x, y)) return c.id
            }
        }
        // 2) capas, de la más alta a la más baja
        const order = b.layers.slice().reverse()
        for (const l of order) {
            if (!l.enabled) continue
            if (l.kind === "content") { const e = pickElement(x, y); if (e) return e; const n = pickNode(x, y); if (n) return n; continue }
            if (l.kind === "background") { if (x >= bx && y >= by && x <= bx + surface.barW && y <= by + surface.barH) return b.id; continue }
            const hit = pickLayer(l, G.multiply(barMatrix(), E.layerMatrix(b, l.id).parent), x, y)
            if (hit) return hit
        }
        if (x >= bx && y >= by && x <= bx + surface.barW && y <= by + surface.barH) return b.id
        return ""
    }
    function pickLayer(l, parentM, x, y) {
        const m = G.multiply(parentM, G.boxMatrix(l))
        if (l.kind === "group") {
            for (let i = l.children.length - 1; i >= 0; i--) {
                const c = l.children[i]
                if (!c.enabled) continue
                if (pickLayer(c, m, x, y)) {
                    // El grupo se elige primero; si ya está elegido, su capa interior.
                    return selection.indexOf(l.id) >= 0 || E.layerParent(bar, store.selectedNode) === l ? pickLayer(c, m, x, y) : l.id
                }
            }
            return ""
        }
        const a = l.kind === "shape" ? l.appearance : {shape: l.appearance.shape, cuts: l.appearance.cuts, stroke: G.strokeDefaults()}
        return hitShape(a, l.width, l.height, m, x, y) ? l.id : ""
    }
    // Nodo más profundo bajo el puntero; un clic repetido sube por sus contenedores.
    function pickNode(x, y) {
        let chain = []
        const visit = (list, path) => {
            for (const n of list) {
                if (!n.enabled) continue
                const it = surface.nodeItems[n.id]
                if (!it || !it.visible) continue
                const p = it.mapToItem(ov, 0, 0)
                if (x >= p.x && y >= p.y && x <= p.x + it.width && y <= p.y + it.height) {
                    const next = [n.id].concat(path)
                    if (next.length > chain.length) chain = next
                    if (n.children) visit(n.children, next)
                }
            }
        }
        visit(bar.children, [])
        if (!chain.length) return ""
        const i = chain.indexOf(store.selectedNode)
        return i >= 0 && i + 1 < chain.length ? chain[i + 1] : i === chain.length - 1 ? chain[0] : chain[0]
    }

    // ------------------------------------------------------------ arrastre
    property string mode: ""      // move | resize | rotate | point | inHandle | outHandle | marquee
    property var start: null
    property var original: null
    property var grab: null       // {hx, hy} | {index}
    property bool moved: false
    function setPreview(b) { surface.preview = b; canvas.requestPaint() }
    function commit() {
        const b = surface.preview
        surface.preview = null
        if (b && moved) store.replaceBar(surface.barId, surface.toDoc ? surface.toDoc(b) : b, "")
    }
    function editableIds(b) {
        return selection.filter(id => { const t = E.find(b, id); return t && (id === b.id || !E.isLocked(b, id)) && !(id === b.id && b.locked) })
    }
    function snapTargets(b, skip) {
        const xs = [bx, bx + surface.barW / 2, bx + surface.barW], ys = [by, by + surface.barH / 2, by + surface.barH]
        E.walkLayers(b, l => {
            if (skip.indexOf(l.id) >= 0 || !l.enabled || l.kind === "background" || l.kind === "content" || l.kind === "group") return
            const f = frameOf(b, l.id)
            if (!f) return
            const bb = G.boundsOf([corners(f)])
            xs.push(bb.x, bb.x + bb.width / 2, bb.x + bb.width); ys.push(bb.y, bb.y + bb.height / 2, bb.y + bb.height)
        })
        for (const c of b.children) {
            if (skip.indexOf(c.id) >= 0) continue
            const f = frameOf(b, c.id)
            if (f) { const bb = G.boundsOf([corners(f)]); xs.push(bb.x, bb.x + bb.width / 2, bb.x + bb.width); ys.push(bb.y, bb.y + bb.height / 2, bb.y + bb.height) }
        }
        return {xs: xs, ys: ys}
    }
    // Ajuste del desplazamiento (dx, dy) de una caja a guías y cuadrícula.
    function snapMove(bb, dx, dy, targets) {
        if (unified && EditBus.dragging) {
            // Coordenadas de pantalla: guías de pantalla, de esta barra y de los demás componentes.
            const o = surface.windowOrigin()
            const r = EditBus.snapMove({x: bb.x + o.x, y: bb.y + o.y, w: bb.width, h: bb.height}, dx, dy, freeDrag)
            return {dx: r.dx, dy: r.dy, guides: []}
        }
        const out = {dx: dx, dy: dy, guides: []}
        if (prefs.snap) {
            const axis = (lead, size, list) => {
                let best = null
                for (const f of [0, .5, 1]) {
                    const r = Snap.snap(lead + size * f, list, prefs.threshold)
                    if (r.guide !== null && (!best || Math.abs(r.value - lead - size * f) < Math.abs(best.shift))) best = {shift: r.value - lead - size * f, guide: r.guide}
                }
                return best
            }
            const sx = axis(bb.x + dx, bb.width, targets.xs), sy = axis(bb.y + dy, bb.height, targets.ys)
            if (sx) { out.dx += sx.shift; out.guides.push({x: sx.guide}) }
            if (sy) { out.dy += sy.shift; out.guides.push({y: sy.guide}) }
            if (sx && sy) return out
            if (prefs.grid && !sx) out.dx = Math.round((bb.x + dx - bx) / prefs.gridSize) * prefs.gridSize + bx - bb.x
            if (prefs.grid && !sy) out.dy = Math.round((bb.y + dy - by) / prefs.gridSize) * prefs.gridSize + by - bb.y
        } else if (prefs.grid) {
            out.dx = Math.round((bb.x + dx - bx) / prefs.gridSize) * prefs.gridSize + bx - bb.x
            out.dy = Math.round((bb.y + dy - by) / prefs.gridSize) * prefs.gridSize + by - bb.y
        }
        return out
    }
    // Desplazamiento en coordenadas del padre de un elemento.
    function localDelta(parentM, dx, dy) {
        const inv = G.invert(parentM), a = G.apply(inv, 0, 0), b = G.apply(inv, dx, dy)
        return [b[0] - a[0], b[1] - a[1]]
    }
    function doMove(dx, dy) {
        const b = E.copy(original)
        const ids = editableIds(b)
        if (!ids.length) return
        // Caja conjunta para las guías.
        const boxes = ids.map(id => frameOf(original, id)).filter(f => f).map(f => G.boundsOf([corners(f)]))
        const bb = G.boundsOf(boxes.map(r => [[r.x, r.y], [r.x + r.width, r.y + r.height]]))
        const s = bb ? snapMove(bb, dx, dy, snapTargets(original, ids)) : {dx: dx, dy: dy, guides: []}
        guides = prefs.guides ? s.guides : []
        hint = ""
        for (const id of ids) {
            const f = frameOf(original, id)
            const t = E.find(b, id)
            if (!f || !t) continue
            if (f.kind === "layer" || f.kind === "cut") {
                const d = localDelta(f.parent, s.dx, s.dy)
                t.x = Math.round(f.target.x + d[0]); t.y = Math.round(f.target.y + d[1])
            } else if (f.kind === "node") {
                if (t.type === "container" && b.distribution === "manual") { t.x = Math.round(f.target.x + s.dx); t.y = Math.round(f.target.y + s.dy) }
                else hint = "Este elemento se coloca automáticamente: usa distribución manual (Barras) o cambia su orden en Capas/Contenido."
            } else if (f.kind === "bar") moveBar(b, original, s.dx, s.dy)
        }
        setPreview(b)
    }
    // Alinear y distribuir desde la barra de herramientas común: {id: {dx, dy}} en un solo cambio.
    function applyMoves(moves) {
        const src = E.copy(bar), b = E.copy(bar)
        let any = false
        for (const id in moves) {
            const f = frameOf(src, id), t = E.find(b, id), m = moves[id]
            if (!f || !t || (id !== b.id && E.isLocked(b, id))) continue
            if (f.kind === "layer" || f.kind === "cut") { const d = localDelta(f.parent, m.dx, m.dy); t.x = Math.round(f.target.x + d[0]); t.y = Math.round(f.target.y + d[1]); any = true }
            else if (f.kind === "node" && t.type === "container" && b.distribution === "manual") { t.x = Math.round(f.target.x + m.dx); t.y = Math.round(f.target.y + m.dy); any = true }
            else if (f.kind === "bar") { moveBar(b, src, m.dx, m.dy); any = true }
        }
        if (any) store.replaceBar(surface.barId, surface.toDoc ? surface.toDoc(b) : b, "")
        return any
    }
    function moveBar(p, o, dx, dy) {
        if (p.placement === "free") { p.x = Math.round(o.x + dx); p.y = Math.round(o.y + dy); return }
        const horizontal = p.edge === "top" || p.edge === "bottom"
        const along = horizontal ? dx : dy, across = horizontal ? dy : dx
        if (!p.stretch) { p.offset = Math.round(o.offset + (p.align === "end" ? -along : along)); if (p.align === "center" && Math.abs(p.offset) < prefs.threshold && prefs.snap) p.offset = 0 }
        p.margin = Math.max(0, Math.round(o.margin + (p.edge === "bottom" || p.edge === "right" ? -across : across)))
    }
    function doResize(x, y) {
        const b = E.copy(original)
        const id = selection[0]
        const f = frameOf(original, id)
        const t = E.find(b, id)
        if (!f || !t) return
        const hx = grab.hx, hy = grab.hy
        if (f.kind === "bar" || f.kind === "node") {
            const dx = x - start.x, dy = y - start.y
            const w0 = f.w, h0 = f.h
            const w = Math.max(8, Math.round(hx === .5 ? w0 : hx === 1 ? w0 + dx : w0 - dx))
            const h = Math.max(8, Math.round(hy === .5 ? h0 : hy === 1 ? h0 + dy : h0 - dy))
            t.width = w; t.height = h
            if (f.kind === "node" && b.distribution === "manual") { if (hx === 0) t.x = Math.round(f.target.x + w0 - w); if (hy === 0) t.y = Math.round(f.target.y + h0 - h) }
            setPreview(b); return
        }
        const src = f.target
        const local = G.boxMatrix(src)
        const L = [local[0], local[1], local[2], local[3], 0, 0]
        const ax = 1 - hx, ay = 1 - hy
        const Ap = G.apply(local, (hx === .5 ? .5 : ax) * src.width, (hy === .5 ? .5 : ay) * src.height)
        const q = G.apply(G.invert(f.parent), x, y)
        const d = G.apply(G.invert(L), q[0] - Ap[0], q[1] - Ap[1])
        let w = hx === .5 ? src.width : Math.max(1, hx === 1 ? d[0] : -d[0])
        let h = hy === .5 ? src.height : Math.max(1, hy === 1 ? d[1] : -d[1])
        if (prefs.keepRatio && hx !== .5 && hy !== .5) { const k = Math.max(w / src.width, h / src.height); w = src.width * k; h = src.height * k }
        w = Math.round(w); h = Math.round(h)
        const ox = src.originX * w, oy = src.originY * h
        const anchor = [(hx === .5 ? .5 : ax) * w, (hy === .5 ? .5 : ay) * h]
        const v = G.apply(L, anchor[0] - ox, anchor[1] - oy)
        t.width = w; t.height = h
        t.x = Math.round(Ap[0] - ox - v[0]); t.y = Math.round(Ap[1] - oy - v[1])
        setPreview(b)
    }
    function doRotate(x, y) {
        const b = E.copy(original)
        const id = selection[0]
        const f = frameOf(original, id), t = E.find(b, id)
        if (!f || !t) return
        const pivot = G.apply(f.m, f.target.originX * f.w, f.target.originY * f.h)
        const a0 = Math.atan2(start.y - pivot[1], start.x - pivot[0]), a1 = Math.atan2(y - pivot[1], x - pivot[0])
        let r = f.target.rotation + (a1 - a0) * 180 / Math.PI
        r = ((r + 540) % 360) - 180
        if (prefs.snap) { const k = Math.round(r / 15) * 15; if (Math.abs(k - r) < 4) r = k }
        t.rotation = Math.round(r * 10) / 10
        setPreview(b)
    }
    // Forma cuyos puntos se editan: la del elemento seleccionado (o su recorte).
    function pointOwner(b) {
        const t = E.find(b, store.selectedNode || b.id)
        if (!t) return null
        const shape = t.type === "cut" ? t.shape : t.appearance ? t.appearance.shape : null
        return shape && shape.kind === "path" ? {target: t, shape: shape} : null
    }
    function doPoint(x, y) {
        const b = E.copy(original)
        const po = pointOwner(b), f = frameOf(original, store.selectedNode || original.id)
        if (!po || !f) return
        const q = G.apply(G.invert(f.m), x, y)
        const p = po.shape.points[grab.index]
        const nx = q[0] / f.w, ny = q[1] / f.h
        const r = v => Math.round(v * 10000) / 10000
        if (mode === "point") { p.x = r(Math.max(-2, Math.min(3, nx))); p.y = r(Math.max(-2, Math.min(3, ny))) }
        else if (mode === "inHandle") { p.ix = r(nx - p.x); p.iy = r(ny - p.y); if (p.smooth !== false) { p.ox = -p.ix; p.oy = -p.iy } }
        else { p.ox = r(nx - p.x); p.oy = r(ny - p.y); if (p.smooth !== false) { p.ix = -p.ox; p.iy = -p.oy } }
        delete p.smooth
        setPreview(b)
    }

    // ------------------------------------------------------------ puntero
    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        preventStealing: true
        acceptedButtons: Qt.LeftButton
        cursorShape: ov.mode === "move" ? Qt.SizeAllCursor : ov.mode === "rotate" ? Qt.CrossCursor : Qt.ArrowCursor
        onPressed: event => {
            const x = event.x, y = event.y
            ov.start = {x: x, y: y}
            ov.original = E.copy(ov.surface.bar)
            ov.moved = false
            ov.guides = []
            // Tiradores de la selección actual (solo una).
            if (ov.transformsEnabled && ov.mine && ov.selection.length === 1) {
                const f = ov.frameOf(ov.original, ov.selection[0])
                if (f && ov.prefs.pointEdit) {
                    const po = ov.pointOwner(ov.original)
                    if (po) {
                        const pts = po.shape.points
                        for (let i = pts.length - 1; i >= 0; i--) {
                            const p = pts[i]
                            const at = G.apply(f.m, p.x * f.w, p.y * f.h)
                            const hi = G.apply(f.m, (p.x + p.ix) * f.w, (p.y + p.iy) * f.h), ho = G.apply(f.m, (p.x + p.ox) * f.w, (p.y + p.oy) * f.h)
                            if (Math.hypot(at[0] - x, at[1] - y) < 7) { ov.mode = "point"; ov.grab = {index: i}; ov.store.pointIndex = i; return }
                            if ((p.ix || p.iy) && Math.hypot(hi[0] - x, hi[1] - y) < 6) { ov.mode = "inHandle"; ov.grab = {index: i}; return }
                            if ((p.ox || p.oy) && Math.hypot(ho[0] - x, ho[1] - y) < 6) { ov.mode = "outHandle"; ov.grab = {index: i}; return }
                        }
                    }
                }
                if (f && !E.isLocked(ov.original, ov.selection[0] === ov.original.id ? ov.original.id : ov.selection[0])) {
                    if (ov.canRotate(f)) { const r = ov.rotateHandle(f); if (Math.hypot(r[0] - x, r[1] - y) < 8) { ov.mode = "rotate"; return } }
                    if (ov.canResize(f)) for (const h of ov.handles(f)) if (Math.hypot(h.p[0] - x, h.p[1] - y) < 7) { ov.mode = "resize"; ov.grab = h; return }
                }
            }
            const hit = ov.pickAt(x, y)
            if (!hit) {
                ov.mode = "marquee"
                if (!ov.prefs.additive) ov.store.select(ov.surface.barId, [])
                return
            }
            if (ov.prefs.additive) ov.store.toggleSelected(ov.surface.barId, hit)
            else if (!(ov.mine && ov.selection.indexOf(hit) >= 0)) ov.store.select(ov.surface.barId, [hit])
            else if (ov.selection.length > 1) { /* arrastrar toda la selección */ }
            else ov.store.select(ov.surface.barId, [hit])
            // Selección directa sobre el escritorio: el editor abre las propiedades del elemento.
            EditBus.selected(ov.surface.menuMode ? "menus" : ov.original && ov.original.main ? "mainbar" : "bars", [hit])
            if (!ov.transformsEnabled) return
            ov.mode = "move"
            if (ov.unified) EditBus.beginDrag(ov.surface.menuMode ? "menus" : "bars", ov.editableIds(ov.original), ov.surface.output)
        }
        onPositionChanged: event => {
            if (!pressed || !ov.mode) return
            ov.freeDrag = (event.modifiers & Qt.AltModifier) !== 0
            const dx = event.x - ov.start.x, dy = event.y - ov.start.y
            if (!ov.moved && Math.hypot(dx, dy) < 3) return
            ov.moved = true
            if (ov.mode === "move") ov.doMove(dx, dy)
            else if (ov.mode === "resize") ov.doResize(event.x, event.y)
            else if (ov.mode === "rotate") ov.doRotate(event.x, event.y)
            else if (ov.mode === "point" || ov.mode === "inHandle" || ov.mode === "outHandle") ov.doPoint(event.x, event.y)
            else if (ov.mode === "marquee") { ov.marquee = {x: Math.min(ov.start.x, event.x), y: Math.min(ov.start.y, event.y), width: Math.abs(dx), height: Math.abs(dy)}; canvas.requestPaint() }
        }
        onReleased: {
            if (ov.mode === "marquee" && ov.marquee) {
                const r = ov.marquee, picked = []
                E.walkLayers(ov.bar, (l, parent) => {
                    if (parent || !l.enabled || l.kind === "background" || l.kind === "content") return
                    const f = ov.frameOf(ov.bar, l.id)
                    if (!f) return
                    const bb = G.boundsOf([ov.corners(f)])
                    if (bb.x >= r.x && bb.y >= r.y && bb.x + bb.width <= r.x + r.width && bb.y + bb.height <= r.y + r.height) picked.push(l.id)
                })
                for (const c of ov.bar.children) { const f = ov.frameOf(ov.bar, c.id); if (f) { const bb = G.boundsOf([ov.corners(f)]); if (bb.x >= r.x && bb.y >= r.y && bb.x + bb.width <= r.x + r.width && bb.y + bb.height <= r.y + r.height) picked.push(c.id) } }
                ov.store.select(ov.surface.barId, ov.prefs.additive ? ov.selection.concat(picked.filter(id => ov.selection.indexOf(id) < 0)) : picked)
            } else ov.commit()
            ov.mode = ""; ov.marquee = null; ov.guides = []
            EditBus.endDrag()
            canvas.requestPaint()
        }
        onCanceled: { ov.surface.preview = null; ov.mode = ""; ov.marquee = null; ov.guides = []; EditBus.endDrag() }
    }

    // ------------------------------------------------------------ dibujo
    readonly property string paintKey: JSON.stringify(selection) + "|" + store.selectedNode + "|" + JSON.stringify(prefs) + "|" + E.canon(bar) + "|" + width + "x" + height + "|" + store.pointIndex
    onPaintKeyChanged: canvas.requestPaint()
    Timer { interval: 120; running: true; onTriggered: canvas.requestPaint() }   // tras la primera disposición
    Canvas {
        id: canvas
        anchors.fill: parent
        onPaint: {
            const ctx = getContext("2d")
            ctx.reset(); ctx.clearRect(0, 0, width, height)
            const b = ov.bar
            // Modo edición: velo, contorno discontinuo de la barra y cuadrícula.
            ctx.fillStyle = "rgba(255,155,191,0.06)"; ctx.fillRect(0, 0, width, height)
            if (ov.prefs.grid && !ov.unified) {
                ctx.strokeStyle = "rgba(255,255,255,0.10)"; ctx.lineWidth = 1
                ctx.beginPath()
                for (let x = ov.bx % ov.prefs.gridSize; x < width; x += ov.prefs.gridSize) { ctx.moveTo(Math.round(x) + .5, 0); ctx.lineTo(Math.round(x) + .5, height) }
                for (let y = ov.by % ov.prefs.gridSize; y < height; y += ov.prefs.gridSize) { ctx.moveTo(0, Math.round(y) + .5); ctx.lineTo(width, Math.round(y) + .5) }
                ctx.stroke()
            }
            ctx.setLineDash([3, 3]); ctx.strokeStyle = "rgba(255,155,191,0.9)"; ctx.lineWidth = 1
            ctx.strokeRect(ov.bx + .5, ov.by + .5, surface.barW - 1, surface.barH - 1)
            ctx.setLineDash([])
            // Recortes del elemento seleccionado (discontinuos, en cian).
            const primary = ov.mine ? (store.selectedNode || b.id) : ""
            const owner = primary ? E.find(b, primary) : null
            const ownerFrame = owner && owner.type !== "cut" ? ov.frameOf(b, primary) : null
            if (ownerFrame && owner.appearance) for (const c of owner.appearance.cuts) {
                const m = G.multiply(ownerFrame.m, G.boxMatrix(c))
                ctx.save(); ctx.setLineDash([2, 2]); ctx.strokeStyle = c.enabled ? "rgba(54,214,255,0.95)" : "rgba(54,214,255,0.4)"; ctx.lineWidth = .5
                ctx.beginPath(); G.addPath(ctx, G.transformCmds(G.shapePath(c.shape, c.width, c.height), m)); ctx.stroke(); ctx.restore()
            }
            // Selección.
            for (const id of ov.selection) {
                const f = ov.frameOf(b, id)
                if (!f) continue
                const cs = ov.corners(f)
                ctx.strokeStyle = f.kind === "cut" ? "#36d6ff" : "#ff9bbf"; ctx.lineWidth = 1.5
                ctx.beginPath(); ctx.moveTo(cs[0][0], cs[0][1]); for (const p of cs.slice(1)) ctx.lineTo(p[0], p[1]); ctx.closePath(); ctx.stroke()
                if (ov.selection.length === 1) {
                    const locked = E.isLocked(b, id === b.id ? b.id : id)
                    if (!locked && ov.canResize(f)) for (const h of ov.handles(f)) { ctx.fillStyle = "#ffffff"; ctx.fillRect(h.p[0] - 3.5, h.p[1] - 3.5, 7, 7); ctx.strokeRect(h.p[0] - 3.5, h.p[1] - 3.5, 7, 7) }
                    if (!locked && ov.canRotate(f)) {
                        const r = ov.rotateHandle(f), t0 = G.apply(f.m, f.w / 2, 0), t1 = G.apply(f.m, f.w / 2, f.h), top = Math.hypot(t0[0] - r[0], t0[1] - r[1]) < Math.hypot(t1[0] - r[0], t1[1] - r[1]) ? t0 : t1
                        ctx.beginPath(); ctx.moveTo(top[0], top[1]); ctx.lineTo(r[0], r[1]); ctx.stroke()
                        ctx.beginPath(); ctx.arc(r[0], r[1], 5, 0, Math.PI * 2); ctx.fillStyle = "#ff9bbf"; ctx.fill()
                    }
                    if (locked) { ctx.fillStyle = "#ff9bbf"; ctx.font = "11px sans-serif"; ctx.fillText("🔒", cs[0][0] + 2, cs[0][1] - 4) }
                    // Puntos y tiradores de curva.
                    const po = ov.prefs.pointEdit ? ov.pointOwner(b) : null
                    if (po) po.shape.points.forEach((p, i) => {
                        const at = G.apply(f.m, p.x * f.w, p.y * f.h)
                        for (const k of [["ix", "iy"], ["ox", "oy"]]) if (p[k[0]] || p[k[1]]) {
                            const hp = G.apply(f.m, (p.x + p[k[0]]) * f.w, (p.y + p[k[1]]) * f.h)
                            ctx.strokeStyle = "rgba(54,214,255,0.9)"; ctx.beginPath(); ctx.moveTo(at[0], at[1]); ctx.lineTo(hp[0], hp[1]); ctx.stroke()
                            ctx.beginPath(); ctx.arc(hp[0], hp[1], 3.5, 0, Math.PI * 2); ctx.fillStyle = "#36d6ff"; ctx.fill()
                        }
                        ctx.fillStyle = i === ov.store.pointIndex ? "#36d6ff" : "#ffffff"; ctx.strokeStyle = "#16323b"
                        ctx.fillRect(at[0] - 4, at[1] - 4, 8, 8); ctx.strokeRect(at[0] - 4, at[1] - 4, 8, 8)
                    })
                }
            }
            // Guías y rectángulo de selección.
            ctx.strokeStyle = "#36d6ff"; ctx.lineWidth = 1
            for (const g of ov.guides) { ctx.beginPath(); if (g.x !== undefined) { ctx.moveTo(g.x + .5, 0); ctx.lineTo(g.x + .5, height) } else { ctx.moveTo(0, g.y + .5); ctx.lineTo(width, g.y + .5) } ctx.stroke() }
            if (ov.marquee) { ctx.fillStyle = "rgba(54,214,255,0.12)"; ctx.fillRect(ov.marquee.x, ov.marquee.y, ov.marquee.width, ov.marquee.height); ctx.strokeRect(ov.marquee.x + .5, ov.marquee.y + .5, ov.marquee.width, ov.marquee.height) }
        }
    }
    // Etiqueta del modo edición (dentro de la superficie).
    Rectangle {
        x: Math.max(2, Math.min(ov.width - width - 2, ov.bx))
        y: ov.by >= 22 ? ov.by - 20 : Math.min(ov.height - height - 2, ov.by + surface.barH + 2)
        width: label.implicitWidth + 12; height: 18; radius: 9
        color: "#e94978"
        Text {
            id: label
            anchors.centerIn: parent
            color: "white"; font.pixelSize: 11; font.bold: true
            text: ov.hint !== "" ? ov.hint : "Editando «" + ov.bar.name + "»" + (ov.bar.locked ? " · bloqueada" : "") + (ov.prefs.additive ? " · añadir a la selección" : "")
        }
    }
}
