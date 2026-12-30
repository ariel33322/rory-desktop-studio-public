.pragma library

// Rory Desktop Studio · núcleo compartido de edición sobre el escritorio.
// Funciones puras (sin QML): ajuste magnético, guías, distancias, alineación y
// distribución para TODOS los editores (reloj, visualizador, monitor, barras y
// menús). Todo en píxeles lógicos de la pantalla. Los motores siguen siendo
// dueños de sus datos: aquí solo se calculan desplazamientos y líneas.
//
// Un elemento (`item`) es {key, component, id, name, x, y, w, h, rot, locked, hidden}:
// su caja ALINEADA con la pantalla (si gira, la caja que lo envuelve).

var DEFAULTS = {
    desktop: true,            // edición sobre el escritorio al abrir un editor
    screenGuides: true,       // bordes y centro de la pantalla
    itemGuides: true,         // bordes y centros de los elementos del mismo componente
    crossGuides: true,        // … y de los demás componentes
    distances: true,          // distancias durante el movimiento
    spacing: true,            // distribución equidistante
    manualGuides: true,       // guías creadas por coordenadas
    snap: true,               // ajuste magnético
    threshold: 8,             // distancia de ajuste (px lógicos)
    grid: {show: false, size: 16, color: "#ff4f7d", opacity: 0.22, snap: false},
    guideColor: "#ff5b9a",
    guideOpacity: 0.95,
    guides: []                // [{id, axis: "x"|"y", pos, locked}]
}

function clone(o) { return JSON.parse(JSON.stringify(o)) }
function num(v, d, lo, hi) { v = Number(v); if (!isFinite(v)) return d; return Math.max(lo, Math.min(hi, v)) }
function color(v, d) { return typeof v === "string" && /^#([0-9a-f]{6}|[0-9a-f]{8})$/i.test(v) ? v : d }

// Preferencias completas a partir de lo guardado (lo desconocido o inválido se
// sustituye por el valor predeterminado; nunca falla).
function prefs(raw) {
    var d = clone(DEFAULTS), o = raw && typeof raw === "object" ? raw : {}
    var keys = ["desktop", "screenGuides", "itemGuides", "crossGuides", "distances", "spacing", "manualGuides", "snap"]
    for (var i = 0; i < keys.length; ++i) if (typeof o[keys[i]] === "boolean") d[keys[i]] = o[keys[i]]
    d.threshold = Math.round(num(o.threshold, d.threshold, 1, 64))
    var g = o.grid && typeof o.grid === "object" ? o.grid : {}
    if (typeof g.show === "boolean") d.grid.show = g.show
    if (typeof g.snap === "boolean") d.grid.snap = g.snap
    d.grid.size = Math.round(num(g.size, d.grid.size, 4, 400))
    d.grid.color = color(g.color, d.grid.color)
    d.grid.opacity = num(g.opacity, d.grid.opacity, 0.02, 1)
    d.guideColor = color(o.guideColor, d.guideColor)
    d.guideOpacity = num(o.guideOpacity, d.guideOpacity, 0.1, 1)
    d.guides = []
    var seen = {}
    if (Array.isArray(o.guides)) for (var j = 0; j < o.guides.length && d.guides.length < 64; ++j) {
        var m = o.guides[j]
        if (!m || (m.axis !== "x" && m.axis !== "y") || !isFinite(Number(m.pos))) continue
        var id = typeof m.id === "string" && /^[a-z0-9-]{1,40}$/i.test(m.id) && !seen[m.id] ? m.id : "guia-" + j
        seen[id] = true
        d.guides.push({id: id, axis: m.axis, pos: Math.round(num(m.pos, 0, -100000, 100000)), locked: m.locked === true})
    }
    return d
}

// ---------------------------------------------------------------- referencias
// Líneas candidatas de un eje: {pos, kind, key, lo, hi} (lo/hi = extensión en el
// otro eje, para dibujar la guía desde el elemento hasta el que se mueve).
function linesFor(axis, items, screen, p, component) {
    var out = [], horiz = axis === "x"
    if (p.screenGuides && screen) {
        var ext = horiz ? screen.w : screen.h, other = horiz ? screen.h : screen.w
        out.push({pos: 0, kind: "screen", key: "", lo: 0, hi: other})
        out.push({pos: ext / 2, kind: "screen-center", key: "", lo: 0, hi: other})
        out.push({pos: ext, kind: "screen", key: "", lo: 0, hi: other})
    }
    for (var i = 0; i < items.length; ++i) {
        var it = items[i]
        if (it.hidden) continue
        var same = it.component === component
        if (same ? !p.itemGuides : !p.crossGuides) continue
        var a = horiz ? it.x : it.y, len = horiz ? it.w : it.h
        var lo = horiz ? it.y : it.x, hi = lo + (horiz ? it.h : it.w)
        var kind = same ? "item" : "component"
        out.push({pos: a, kind: kind, key: it.key, lo: lo, hi: hi})
        out.push({pos: a + len / 2, kind: kind + "-center", key: it.key, lo: lo, hi: hi})
        out.push({pos: a + len, kind: kind, key: it.key, lo: lo, hi: hi})
    }
    if (p.manualGuides) for (var j = 0; j < p.guides.length; ++j)
        if (p.guides[j].axis === axis) out.push({pos: p.guides[j].pos, kind: "manual", key: p.guides[j].id, lo: -1e6, hi: 1e6})
    return out
}

function overlaps(a0, a1, b0, b1) { return a0 < b1 && b0 < a1 }

// Posiciones del borde inicial (izquierdo/superior) que dejan separaciones iguales
// con los vecinos de la misma fila/columna: {pos, gap, pairs:[[a0,a1],[b0,b1]]}.
function spacingCandidates(axis, rect, items) {
    var horiz = axis === "x", out = []
    var r0 = horiz ? rect.y : rect.x, r1 = r0 + (horiz ? rect.h : rect.w)
    var size = horiz ? rect.w : rect.h
    var row = []
    for (var i = 0; i < items.length; ++i) {
        var it = items[i]
        if (it.hidden) continue
        var o0 = horiz ? it.y : it.x, o1 = o0 + (horiz ? it.h : it.w)
        if (!overlaps(r0, r1, o0, o1)) continue
        row.push({a: horiz ? it.x : it.y, b: (horiz ? it.x + it.w : it.y + it.h)})
    }
    row.sort(function (p, q) { return p.a - q.a })
    // Entre dos vecinos: centrado (misma separación a ambos lados).
    for (var k = 0; k + 1 < row.length; ++k) {
        var L = row[k], R = row[k + 1], free = R.a - L.b
        if (free > size) {
            var g = (free - size) / 2
            out.push({pos: L.b + g, gap: g, marks: [[L.b, L.b + g], [L.b + g + size, R.a]]})
        }
    }
    // Repetir una separación existente a continuación de una pareja.
    for (var m = 0; m + 1 < row.length; ++m) {
        var A = row[m], B = row[m + 1], gap = B.a - A.b
        if (gap <= 0) continue
        out.push({pos: B.b + gap, gap: gap, marks: [[A.b, B.a], [B.b, B.b + gap]]})
        out.push({pos: A.a - gap - size, gap: gap, marks: [[A.a - gap, A.a], [A.b, B.a]]})
    }
    return out
}

// ---------------------------------------------------------------- ajuste
// Ajusta un eje. `refs` = desplazamientos del elemento que se comparan con las
// líneas (borde inicial, centro, borde final). `prev` = línea elegida antes
// (histéresis: se conserva mientras siga a 1,5 × el umbral, sin saltos entre
// referencias cercanas).
function snapAxis(raw, refs, lines, threshold, prev) {
    var best = null
    for (var i = 0; i < lines.length; ++i) for (var r = 0; r < refs.length; ++r) {
        var d = lines[i].pos - (raw + refs[r])
        if (Math.abs(d) > threshold) continue
        if (!best || Math.abs(d) < Math.abs(best.shift) - 0.01) best = {shift: d, line: lines[i], ref: r}
    }
    if (prev) for (var j = 0; j < lines.length; ++j) {
        var l = lines[j]
        if (l.pos !== prev.line.pos || l.kind !== prev.line.kind || l.key !== prev.line.key) continue
        var dd = l.pos - (raw + refs[prev.ref])
        if (Math.abs(dd) <= threshold * 1.5 && (!best || best.line.pos !== l.pos)) {
            // Solo cambia de referencia si la nueva está claramente más cerca.
            if (!best || Math.abs(best.shift) > Math.abs(dd) * 0.5) best = {shift: dd, line: l, ref: prev.ref}
        }
    }
    return best
}

// Movimiento: devuelve {dx, dy, guides, distances, sticky}.
//   o.rect      caja del elemento ANTES de arrastrar
//   o.dx, o.dy  desplazamiento del puntero
//   o.items     los demás elementos (todos los componentes; no los que se mueven)
//   o.screen    {w, h}
//   o.prefs     preferencias (prefs())
//   o.component componente del elemento que se mueve
//   o.free      true = sin ajuste (tecla modificadora)
//   o.sticky    lo que devolvió la llamada anterior del mismo arrastre
function move(o) {
    var p = o.prefs || prefs(null), rect = o.rect
    var res = {dx: o.dx, dy: o.dy, guides: [], distances: [], sticky: {x: null, y: null}}
    var items = o.items || []
    if (!o.free && (p.snap || p.grid.snap)) {
        var axes = ["x", "y"]
        for (var a = 0; a < 2; ++a) {
            var axis = axes[a], horiz = axis === "x"
            var origin = horiz ? rect.x : rect.y, size = horiz ? rect.w : rect.h
            var raw = origin + (horiz ? o.dx : o.dy)
            var hit = null
            if (p.snap) {
                var lines = linesFor(axis, items, o.screen, p, o.component)
                if (p.spacing) {
                    var sp = spacingCandidates(axis, {x: rect.x + o.dx, y: rect.y + o.dy, w: rect.w, h: rect.h}, items)
                    for (var s = 0; s < sp.length; ++s) lines.push({pos: sp[s].pos, kind: "spacing", key: "", gap: sp[s].gap, marks: sp[s].marks, lo: 0, hi: 0, spacingRef: true})
                }
                // Las líneas de espaciado se comparan solo con el borde inicial.
                var normal = lines.filter(function (l) { return !l.spacingRef })
                var spacing = lines.filter(function (l) { return l.spacingRef })
                var prev = o.sticky ? o.sticky[axis] : null
                hit = snapAxis(raw, [0, size / 2, size], normal, p.threshold, prev && prev.line.kind !== "spacing" ? prev : null)
                var hs = snapAxis(raw, [0], spacing, p.threshold, prev && prev.line.kind === "spacing" ? prev : null)
                if (hs && (!hit || Math.abs(hs.shift) < Math.abs(hit.shift) - 0.5)) hit = hs
            }
            var value = raw
            if (hit) value = raw + hit.shift
            else if (p.grid.snap) value = Math.round(raw / p.grid.size) * p.grid.size
            if (horiz) res.dx = value - origin; else res.dy = value - origin
            res.sticky[axis] = hit
        }
        // Guías dibujables (con la caja ya ajustada).
        var fin = {x: rect.x + res.dx, y: rect.y + res.dy, w: rect.w, h: rect.h}
        for (var b = 0; b < 2; ++b) {
            var ax = b === 0 ? "x" : "y", h2 = res.sticky[ax]
            if (!h2) continue
            var L = h2.line
            if (L.kind === "spacing") {
                for (var k = 0; k < L.marks.length; ++k) res.guides.push({axis: ax, kind: "spacing", a: L.marks[k][0], b: L.marks[k][1],
                    at: ax === "x" ? fin.y + fin.h / 2 : fin.x + fin.w / 2, gap: Math.round(L.gap)})
                continue
            }
            var mlo = ax === "x" ? fin.y : fin.x, mhi = mlo + (ax === "x" ? fin.h : fin.w)
            res.guides.push({axis: ax, kind: L.kind, key: L.key, pos: L.pos,
                from: Math.min(mlo, L.lo), to: Math.max(mhi, L.hi)})
        }
    }
    if (p.distances) res.distances = distances({x: rect.x + res.dx, y: rect.y + res.dy, w: rect.w, h: rect.h}, items, o.screen)
    return res
}

// Redimensionado: los bordes que se mueven (edges = {l, r, t, b}) se ajustan a las
// líneas de su eje. Devuelve {rect, guides, sticky}. keepRatio conserva la proporción.
function resize(o) {
    var p = o.prefs || prefs(null), r0 = o.rect, e = o.edges
    var x0 = r0.x, y0 = r0.y, x1 = r0.x + r0.w, y1 = r0.y + r0.h
    if (e.l) x0 += o.dx; if (e.r) x1 += o.dx
    if (e.t) y0 += o.dy; if (e.b) y1 += o.dy
    var res = {guides: [], sticky: {x: null, y: null}}
    if (!o.free && p.snap) {
        var lx = linesFor("x", o.items || [], o.screen, p, o.component), ly = linesFor("y", o.items || [], o.screen, p, o.component)
        var hx = null, hy = null
        if (e.l || e.r) { hx = snapAxis(e.l ? x0 : x1, [0], lx, p.threshold, o.sticky ? o.sticky.x : null); if (hx) { if (e.l) x0 += hx.shift; else x1 += hx.shift } }
        if (e.t || e.b) { hy = snapAxis(e.t ? y0 : y1, [0], ly, p.threshold, o.sticky ? o.sticky.y : null); if (hy) { if (e.t) y0 += hy.shift; else y1 += hy.shift } }
        res.sticky = {x: hx, y: hy}
        if (hx) res.guides.push({axis: "x", kind: hx.line.kind, key: hx.line.key, pos: hx.line.pos, from: Math.min(y0, hx.line.lo), to: Math.max(y1, hx.line.hi)})
        if (hy) res.guides.push({axis: "y", kind: hy.line.kind, key: hy.line.key, pos: hy.line.pos, from: Math.min(x0, hy.line.lo), to: Math.max(x1, hy.line.hi)})
    } else if (!o.free && p.grid.snap) {
        var g = p.grid.size, q = function (v) { return Math.round(v / g) * g }
        if (e.l) x0 = q(x0); if (e.r) x1 = q(x1); if (e.t) y0 = q(y0); if (e.b) y1 = q(y1)
    }
    var min = o.min || 4
    if (x1 - x0 < min) { if (e.l) x0 = x1 - min; else x1 = x0 + min }
    if (y1 - y0 < min) { if (e.t) y0 = y1 - min; else y1 = y0 + min }
    if (o.keepRatio && r0.w > 0 && r0.h > 0) {
        var k = Math.max((x1 - x0) / r0.w, (y1 - y0) / r0.h)
        var w = r0.w * k, h = r0.h * k
        if (e.l) x0 = x1 - w; else x1 = x0 + w
        if (e.t) y0 = y1 - h; else y1 = y0 + h
    }
    res.rect = {x: x0, y: y0, w: x1 - x0, h: y1 - y0}
    return res
}

// Distancias a los vecinos más cercanos (que se solapan en el otro eje) y a los
// bordes de pantalla si no hay vecino: [{x1, y1, x2, y2, value, axis}].
function distances(rect, items, screen) {
    var out = [], cx = rect.x + rect.w / 2, cy = rect.y + rect.h / 2
    var best = {l: null, r: null, t: null, b: null}
    for (var i = 0; i < items.length; ++i) {
        var it = items[i]
        if (it.hidden) continue
        if (overlaps(rect.y, rect.y + rect.h, it.y, it.y + it.h)) {
            var gl = rect.x - (it.x + it.w), gr = it.x - (rect.x + rect.w)
            if (gl >= 0 && (!best.l || gl < best.l.v)) best.l = {v: gl, it: it}
            if (gr >= 0 && (!best.r || gr < best.r.v)) best.r = {v: gr, it: it}
        }
        if (overlaps(rect.x, rect.x + rect.w, it.x, it.x + it.w)) {
            var gt = rect.y - (it.y + it.h), gb = it.y - (rect.y + rect.h)
            if (gt >= 0 && (!best.t || gt < best.t.v)) best.t = {v: gt, it: it}
            if (gb >= 0 && (!best.b || gb < best.b.v)) best.b = {v: gb, it: it}
        }
    }
    var sw = screen ? screen.w : 0, sh = screen ? screen.h : 0
    var l = best.l ? best.l.v : (screen ? rect.x : -1)
    var r = best.r ? best.r.v : (screen ? sw - rect.x - rect.w : -1)
    var t = best.t ? best.t.v : (screen ? rect.y : -1)
    var b = best.b ? best.b.v : (screen ? sh - rect.y - rect.h : -1)
    if (l >= 0) out.push({axis: "x", x1: rect.x - l, y1: cy, x2: rect.x, y2: cy, value: Math.round(l), edge: !best.l})
    if (r >= 0) out.push({axis: "x", x1: rect.x + rect.w, y1: cy, x2: rect.x + rect.w + r, y2: cy, value: Math.round(r), edge: !best.r})
    if (t >= 0) out.push({axis: "y", x1: cx, y1: rect.y - t, x2: cx, y2: rect.y, value: Math.round(t), edge: !best.t})
    if (b >= 0) out.push({axis: "y", x1: cx, y1: rect.y + rect.h, x2: cx, y2: rect.y + rect.h + b, value: Math.round(b), edge: !best.b})
    return out
}

// ---------------------------------------------------------------- acciones explícitas
// Alinear varias cajas: devuelve {key: {dx, dy}}. mode: left, hcenter, right, top, vcenter, bottom.
// `to` = "selection" (respecto a la caja común) o "screen".
function align(items, mode, to, screen) {
    var out = {}
    if (!items.length) return out
    var x0 = 1e9, y0 = 1e9, x1 = -1e9, y1 = -1e9
    for (var i = 0; i < items.length; ++i) { var it = items[i]; x0 = Math.min(x0, it.x); y0 = Math.min(y0, it.y); x1 = Math.max(x1, it.x + it.w); y1 = Math.max(y1, it.y + it.h) }
    if (to === "screen" && screen) { x0 = 0; y0 = 0; x1 = screen.w; y1 = screen.h }
    for (var j = 0; j < items.length; ++j) {
        var e = items[j], dx = 0, dy = 0
        if (mode === "left") dx = x0 - e.x
        else if (mode === "right") dx = x1 - (e.x + e.w)
        else if (mode === "hcenter") dx = (x0 + x1) / 2 - (e.x + e.w / 2)
        else if (mode === "top") dy = y0 - e.y
        else if (mode === "bottom") dy = y1 - (e.y + e.h)
        else if (mode === "vcenter") dy = (y0 + y1) / 2 - (e.y + e.h / 2)
        out[e.key] = {dx: Math.round(dx), dy: Math.round(dy)}
    }
    return out
}

// Distribuir con separaciones iguales (3 o más): los extremos no se mueven.
function distribute(items, axis) {
    var out = {}
    if (items.length < 3) return out
    var horiz = axis === "x"
    var list = items.slice().sort(function (a, b) { return (horiz ? a.x - b.x : a.y - b.y) })
    var first = list[0], last = list[list.length - 1]
    var total = 0
    for (var i = 0; i < list.length; ++i) total += horiz ? list[i].w : list[i].h
    var span = (horiz ? last.x + last.w - first.x : last.y + last.h - first.y)
    var gap = (span - total) / (list.length - 1)
    var at = horiz ? first.x : first.y
    for (var j = 0; j < list.length; ++j) {
        var e = list[j], cur = horiz ? e.x : e.y
        out[e.key] = horiz ? {dx: Math.round(at - cur), dy: 0} : {dx: 0, dy: Math.round(at - cur)}
        at += (horiz ? e.w : e.h) + gap
    }
    return out
}

// Elementos bajo el puntero, del superior al inferior (para elegir entre superpuestos).
function hits(items, x, y) {
    var out = []
    for (var i = items.length - 1; i >= 0; --i) {
        var it = items[i]
        if (it.hidden) continue
        if (x >= it.x && x <= it.x + it.w && y >= it.y && y <= it.y + it.h) out.push(it)
    }
    return out
}

// Caja alineada que envuelve un rectángulo girado `deg` grados alrededor de su centro.
function rotatedBox(x, y, w, h, deg) {
    if (!deg) return {x: x, y: y, w: w, h: h}
    var a = deg * Math.PI / 180, c = Math.abs(Math.cos(a)), s = Math.abs(Math.sin(a))
    var W = w * c + h * s, H = w * s + h * c
    return {x: x + w / 2 - W / 2, y: y + h / 2 - H / 2, w: W, h: H}
}

// ---------------------------------------------------------------- categorías
// Grupos comunes de categorías: cada editor declara a qué grupo pertenece cada una
// de las suyas; al cambiar de editor se conserva el grupo si existe, y si no, el
// más cercano según este orden de parecido.
var GROUPS = ["general", "transform", "appearance", "content", "shapes", "resources", "layers", "animations", "behaviors", "profiles"]
var NEAR = {
    general: ["content", "transform"], transform: ["general", "appearance"], appearance: ["transform", "general"],
    content: ["general", "layers"], shapes: ["appearance", "transform"], resources: ["appearance", "content"],
    layers: ["content", "general"], animations: ["behaviors", "appearance"], behaviors: ["animations", "general"],
    profiles: ["general"]
}
// cats = [{id, group}] del editor de destino; remembered = última categoría usada en él.
function pickCategory(cats, group, remembered) {
    if (!cats || !cats.length) return ""
    var byGroup = function (g) { for (var i = 0; i < cats.length; ++i) if (cats[i].group === g) return cats[i].id; return "" }
    var direct = group ? byGroup(group) : ""
    if (direct) return direct
    if (remembered) for (var r = 0; r < cats.length; ++r) if (cats[r].id === remembered) return remembered
    var near = NEAR[group] || []
    for (var n = 0; n < near.length; ++n) { var c = byGroup(near[n]); if (c) return c }
    return cats[0].id
}

// ---------------------------------------------------------------- transformación
// Escala desde una esquina: proporcional a la distancia del puntero al centro.
function scaleFrom(center, start, now, s0, lo, hi) {
    var d0 = Math.hypot(start.x - center.x, start.y - center.y), d1 = Math.hypot(now.x - center.x, now.y - center.y)
    if (d0 < 1) return s0
    var s = s0 * d1 / d0
    return Math.round(Math.max(lo || 0.1, Math.min(hi || 8, s)) * 100) / 100
}
// Giro desde el indicador superior: 0° = arriba. `step` (p. ej. 15 con Mayús) redondea.
function angleFrom(center, now, step) {
    var a = Math.atan2(now.y - center.y, now.x - center.x) * 180 / Math.PI + 90
    a = ((a + 540) % 360) - 180
    if (step) a = Math.round(a / step) * step
    // Pequeño imán a 0/90/180 sin tecla.
    else for (var k = -180; k <= 180; k += 90) if (Math.abs(a - k) < 3) a = k
    if (a === -180) a = 180
    return Math.round(a * 10) / 10
}

// Sesión de transformación desde los tiradores del cuadro de selección.
//   st = {kind: "scale"|"rotate"|"resize", edges, frame (EditBus.frameOf), start {x,y},
//         s0, r0, w0, h0 (valores del motor al empezar), pivot: "center"|"origin"}
// Devuelve {scale} | {rotation} | {w, h, dx, dy} (dx/dy = desplazamiento de la
// posición en píxeles de pantalla, para los lados izquierdo y superior).
function transform(st, now, modifiers) {
    var f = st.frame, shift = (modifiers & 0x02000000) !== 0   // Qt.ShiftModifier
    var c = {x: f.cx, y: f.cy}
    if (st.kind === "rotate") {
        var a0 = Math.atan2(st.start.y - c.y, st.start.x - c.x), a1 = Math.atan2(now.y - c.y, now.x - c.x)
        var r = st.r0 + (a1 - a0) * 180 / Math.PI
        r = ((r + 540) % 360) - 180
        if (shift) r = Math.round(r / 15) * 15
        else for (var k = -180; k <= 180; k += 90) if (Math.abs(r - k) < 3) r = k
        if (r === -180) r = 180
        return {rotation: Math.round(r * 10) / 10}
    }
    if (st.kind === "scale") {
        var pv = st.pivot === "origin" ? {x: f.ox, y: f.oy} : c
        return {scale: scaleFrom(pv, st.start, now, st.s0, st.min || 0.05, st.max || 20)}
    }
    var a = f.angle * Math.PI / 180, ux = Math.cos(a), uy = Math.sin(a)
    var kx = st.w0 > 0 ? f.w / st.w0 : 1, ky = st.h0 > 0 ? f.h / st.h0 : 1
    var dx = now.x - st.start.x, dy = now.y - st.start.y
    var lu = (dx * ux + dy * uy) / kx, lv = (-dx * uy + dy * ux) / ky
    var e = st.edges || {}, w = st.w0, h = st.h0, su = 0, sv = 0
    if (e.r) w = st.w0 + lu
    if (e.l) { w = st.w0 - lu; su = lu }
    if (e.b) h = st.h0 + lv
    if (e.t) { h = st.h0 - lv; sv = lv }
    var mw = st.minW || 1, mh = st.minH || 1
    if (w < mw) { if (e.l) su -= mw - w; w = mw }
    if (h < mh) { if (e.t) sv -= mh - h; h = mh }
    return {w: Math.round(w), h: Math.round(h), dx: Math.round(su * kx * ux - sv * ky * uy), dy: Math.round(su * kx * uy + sv * ky * ux)}
}
