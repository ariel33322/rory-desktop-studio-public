.pragma library

// Rory Bar Studio · motor gráfico (fase 2). Funciones puras, sin QML:
//   · formas → trazados (M/L/C/Z) en el rectángulo propio del elemento;
//   · transformaciones (posición, tamaño, rotación, escala, origen, reflejo);
//   · recortes no destructivos (unión, sustracción, intersección, exclusión):
//       - dibujo: composición de QPainter en un Canvas (bordes suavizados);
//       - puntero: bandas horizontales exactas → rectángulos de la región de entrada;
//   · apariencia: rellenos (sólido, degradados lineal/radial/angular, imagen),
//     contornos (alineación, discontinuo, lados parciales, degradado) y efectos.
// Un mismo trazado sirve para dibujar, seleccionar y recibir el puntero.

const KAPPA = 0.5522847498
const shapeKinds = ["rect", "capsule", "ellipse", "triangle", "diamond", "trapezoid", "polygon", "line", "path", "svg"]
const shapeNames = {rect:"Rectángulo", capsule:"Cápsula", ellipse:"Círculo / elipse", triangle:"Triángulo", diamond:"Rombo",
    trapezoid:"Trapecio", polygon:"Polígono / estrella", line:"Línea", path:"Forma libre (puntos)", svg:"Forma importada (SVG)"}
const cornerStyles = ["round", "bevel", "notch", "square"]
const cornerNames = {round:"Redondeada", bevel:"Biselada", notch:"Cóncava", square:"Escalón"}
const ops = ["subtract", "intersect", "union", "exclude"]
const opNames = {subtract:"Sustracción (quitar)", intersect:"Intersección (conservar solo lo común)", union:"Unión (añadir)", exclude:"Exclusión (alternar)"}
const fillTypes = ["none", "solid", "linear", "radial", "conic", "image"]
const fillNames = {none:"Sin relleno", solid:"Color sólido", linear:"Degradado lineal", radial:"Degradado radial", conic:"Degradado angular", image:"Imagen o textura"}
const tokens = ["@background", "@border", "@text", "@icon", "@accent", "@hover"]
const tokenNames = {"@background":"Fondo del tema", "@border":"Contorno del tema", "@text":"Texto del tema", "@icon":"Iconos del tema", "@accent":"Activo del tema", "@hover":"Cursor del tema"}

function copy(v) { return JSON.parse(JSON.stringify(v)) }
function clamp(v, lo, hi) { return Math.max(lo, Math.min(hi, v)) }

// ---------------------------------------------------------------- modelo
function shapeDefaults(kind) {
    return {kind:kind || "rect", corners:[0, 0, 0, 0], cornerStyles:["round", "round", "round", "round"], round:0,
        sides:6, star:0, inset:.25, apex:.5, points:[], closed:true, svg:[], viewBox:[0, 0, 1, 1]}
}
function stops(a, b) { return [{at:0, color:a, opacity:1}, {at:1, color:b, opacity:1}] }
function fillDefaults() {
    return {type:"none", color:"#231820", opacity:1, stops:stops("#e94978", "#5a2a6e"), angle:0, cx:.5, cy:.5, radius:.5,
        image:"", fit:"cover", scale:1, tint:"", tintAmount:0}
}
function strokeDefaults() {
    return {enabled:false, color:"#795164", opacity:1, width:1, align:"inside", style:"solid", dash:6, gap:4,
        cap:"butt", join:"miter", sides:{top:true, right:true, bottom:true, left:true}, gradient:false,
        stops:stops("#ff9bbf", "#7b3a63"), angle:0}
}
function effectsDefaults() {
    return {shadow:{enabled:false, color:"#000000", opacity:.5, x:0, y:4, blur:12, spread:0},
        inner:{enabled:false, color:"#000000", opacity:.5, x:0, y:2, blur:6, spread:0},
        glow:{enabled:false, color:"#ff6fa3", opacity:.8, blur:16, spread:0},
        neon:{enabled:false, color:"#ff3f8e", opacity:1, blur:10, width:2},
        blur:{enabled:false, amount:8},
        adjust:{enabled:false, brightness:0, contrast:0, saturation:0}}
}
function appearanceDefaults() {
    return {shape:shapeDefaults("rect"), fill:fillDefaults(), stroke:strokeDefaults(), effects:effectsDefaults(), cuts:[], opacity:1}
}
let counter = 0
function newId(prefix) { return prefix + "-" + Date.now().toString(36) + (counter++).toString(36) + Math.random().toString(36).slice(2, 6) }
// Recorte: una figura con su propia transformación dentro del elemento.
const cutPresets = [
    {id:"rect", name:"Rectangular", shape:"rect"},
    {id:"circle", name:"Circular", shape:"ellipse"},
    {id:"triangle", name:"Triangular", shape:"triangle"},
    {id:"diagonal", name:"Diagonal", shape:"rect", rotation:30},
    {id:"curve", name:"Curvo", shape:"ellipse", wide:true},
    {id:"irregular", name:"Irregular (puntos)", shape:"path"}
]
function cut(preset, w, h) {
    const p = cutPresets.find(x => x.id === preset) || cutPresets[0]
    const s = shapeDefaults(p.shape)
    if (p.shape === "path") s.points = [{x:.1, y:0, ix:0, iy:0, ox:0, oy:0}, {x:1, y:.2, ix:0, iy:0, ox:0, oy:0}, {x:.7, y:1, ix:0, iy:0, ox:0, oy:0}, {x:0, y:.6, ix:0, iy:0, ox:0, oy:0}]
    const size = Math.max(12, Math.round(Math.min(w || 48, h || 48) * .8))
    const cw = p.wide ? Math.round((w || 48) * .6) : p.id === "diagonal" ? Math.round(size * .5) : size
    const ch = p.wide ? Math.round((h || 48) * 1.2) : p.id === "diagonal" ? Math.round((h || 48) * 2) : size
    return {id:newId("c"), type:"cut", name:"Recorte " + p.name.toLowerCase(), enabled:true, locked:false, op:"subtract", target:"fill",
        shape:s, x:Math.round(((w || 48) - cw) / 2), y:Math.round(((h || 48) - ch) / 2), width:cw, height:ch,
        rotation:p.rotation || 0, scaleX:1, scaleY:1, originX:.5, originY:.5, flipX:false, flipY:false}
}
function imageDefaults() {
    return {resource:"", fit:"contain", crop:{x:0, y:0, width:1, height:1}, tint:"", tintAmount:0, smooth:true,
        anim:{playing:true, speed:1, loops:0, frame:0, fps:0}}
}
function textDefaults() {
    return {text:"Texto", family:"", size:16, weight:600, italic:false, spacing:0, lineHeight:1.2, align:"center", valign:"center",
        outline:{enabled:false, color:"#000000", opacity:1, width:2}}
}

// ---------------------------------------------------------------- validación
const ranges = {
    corners:[0, 2000], round:[0, 1000], sides:[3, 24], star:[0, .95], inset:[-.5, .5], apex:[0, 1], opacity:[0, 1], width:[0, 200],
    dash:[.5, 400], gap:[0, 400], angle:[-360, 360], cx:[-1, 2], cy:[-1, 2], radius:[.01, 3], scale:[.05, 20], tintAmount:[0, 1],
    x:[-8000, 8000], y:[-8000, 8000], blur:[0, 200], spread:[0, 100], amount:[0, 64], brightness:[-1, 1], contrast:[-1, 1], saturation:[-1, 1],
    at:[0, 1], rotation:[-360, 360], scaleX:[-20, 20], scaleY:[-20, 20], originX:[-2, 3], originY:[-2, 3], speed:[.05, 8], loops:[0, 1000],
    frame:[0, 100000], fps:[0, 120], size:[4, 400], weight:[100, 900], spacing:[-20, 200], lineHeight:[.5, 4]
}
function fail(m) { throw new Error(m) }
function isHex(v) { return typeof v === "string" && /^#[0-9a-f]{6}$/i.test(v) }
function isColor(v) { return isHex(v) || tokens.indexOf(v) >= 0 }
function num(k, v) { const r = ranges[k]; if (!Number.isFinite(v) || (r && (v < r[0] || v > r[1]))) fail("Valor fuera de rango: " + k) }
function fillIn(obj, d) {
    for (const k in d) {
        if (obj[k] === undefined) obj[k] = copy(d[k])
        else if (d[k] && typeof d[k] === "object" && !Array.isArray(d[k]) && obj[k] && typeof obj[k] === "object" && !Array.isArray(obj[k])) fillIn(obj[k], d[k])
    }
    return obj
}
function checkKeys(o, d, what) { for (const k in o) if (!(k in d)) fail("Propiedad desconocida en " + what + ": " + k) }
function checkStops(list) {
    if (!Array.isArray(list) || list.length < 2 || list.length > 16) fail("Un degradado necesita entre 2 y 16 colores")
    for (const s of list) { if (!s || !isColor(s.color)) fail("Color de degradado inválido"); num("at", s.at); if (s.opacity === undefined) s.opacity = 1; num("opacity", s.opacity) }
}
const refPattern = /^(?:[0-9a-f]{64}|\/[^\0]{1,1000})$/   // recurso de la biblioteca (SHA-256) o ruta local (diseños anteriores)
function checkRef(v) { if (typeof v !== "string" || (v !== "" && !refPattern.test(v))) fail("Recurso gráfico inválido") }
function checkPoint(p) {
    if (!p || typeof p !== "object") fail("Punto inválido")
    for (const k of ["x", "y", "ix", "iy", "ox", "oy"]) { if (p[k] === undefined) p[k] = 0; if (!Number.isFinite(p[k]) || Math.abs(p[k]) > 20) fail("Punto fuera de rango") }
}
function normalizeShape(s) {
    if (!s || typeof s !== "object") fail("Forma inválida")
    fillIn(s, shapeDefaults(s.kind))
    checkKeys(s, shapeDefaults(), "la forma")
    if (shapeKinds.indexOf(s.kind) < 0) fail("Forma desconocida: " + s.kind)
    if (!Array.isArray(s.corners) || s.corners.length !== 4) fail("Esquinas inválidas")
    s.corners.forEach(v => num("corners", v))
    if (!Array.isArray(s.cornerStyles) || s.cornerStyles.length !== 4 || s.cornerStyles.some(v => cornerStyles.indexOf(v) < 0)) fail("Tipo de esquina inválido")
    for (const k of ["round", "sides", "star", "inset", "apex"]) num(k, s[k])
    s.sides = Math.round(s.sides)
    if (typeof s.closed !== "boolean" || !Array.isArray(s.points) || s.points.length > 400) fail("Puntos inválidos")
    s.points.forEach(checkPoint)
    if (s.kind === "path" && s.points.length < 2) fail("Una forma libre necesita al menos 2 puntos")
    if (!Array.isArray(s.svg) || s.svg.length > 200) fail("Forma SVG inválida")
    for (const part of s.svg) {
        if (!part || typeof part.d !== "string" || part.d.length > 200000 || !/^[\s0-9MmLlHhVvCcSsQqTtAaZz.,eE+-]*$/.test(part.d)) fail("Trazado SVG inválido")
        if (!Array.isArray(part.m) || part.m.length !== 6 || part.m.some(v => !Number.isFinite(v))) fail("Transformación SVG inválida")
    }
    if (!Array.isArray(s.viewBox) || s.viewBox.length !== 4 || s.viewBox.some(v => !Number.isFinite(v)) || s.viewBox[2] <= 0 || s.viewBox[3] <= 0) fail("viewBox inválido")
    if (s.kind === "svg" && !s.svg.length) fail("La forma importada no tiene trazados")
    return s
}
function normalizeFill(f) {
    fillIn(f, fillDefaults()); checkKeys(f, fillDefaults(), "el relleno")
    if (fillTypes.indexOf(f.type) < 0 || !isColor(f.color)) fail("Relleno inválido")
    for (const k of ["opacity", "angle", "cx", "cy", "radius", "scale", "tintAmount"]) num(k, f[k])
    checkStops(f.stops); checkRef(f.image)
    if (["cover", "contain", "stretch", "tile"].indexOf(f.fit) < 0 || (f.tint !== "" && !isColor(f.tint))) fail("Relleno de imagen inválido")
    return f
}
function normalizeStroke(s) {
    fillIn(s, strokeDefaults()); checkKeys(s, strokeDefaults(), "el contorno")
    if (typeof s.enabled !== "boolean" || typeof s.gradient !== "boolean" || !isColor(s.color)) fail("Contorno inválido")
    for (const k of ["opacity", "width", "dash", "gap", "angle"]) num(k, s[k])
    if (["inside", "center", "outside"].indexOf(s.align) < 0 || ["solid", "dashed", "dotted"].indexOf(s.style) < 0
        || ["butt", "round", "square"].indexOf(s.cap) < 0 || ["miter", "round", "bevel"].indexOf(s.join) < 0) fail("Contorno inválido")
    for (const k of ["top", "right", "bottom", "left"]) if (typeof s.sides[k] !== "boolean") fail("Lados del contorno inválidos")
    checkStops(s.stops)
    return s
}
function normalizeEffects(e) {
    const d = effectsDefaults()
    fillIn(e, d); checkKeys(e, d, "los efectos")
    for (const name in d) {
        checkKeys(e[name], d[name], "el efecto " + name)
        for (const k in e[name]) {
            const v = e[name][k]
            if (k === "enabled") { if (typeof v !== "boolean") fail("Efecto inválido") }
            else if (k === "color") { if (!isColor(v)) fail("Color de efecto inválido") }
            else num(k === "width" ? "width" : k, v)
        }
    }
    return e
}
function normalizeCut(c, ids) {
    if (!c || typeof c.id !== "string" || !c.id || (ids && ids.has(c.id))) fail("Recorte inválido")
    if (ids) ids.add(c.id)
    const d = cut("rect"); delete d.id
    fillIn(c, d); checkKeys(c, Object.assign({id:""}, d), "el recorte")
    if (typeof c.name !== "string" || !c.name.trim() || c.name.length > 80) fail("Nombre de recorte inválido")
    if (typeof c.enabled !== "boolean" || typeof c.locked !== "boolean" || typeof c.flipX !== "boolean" || typeof c.flipY !== "boolean") fail("Recorte inválido")
    if (ops.indexOf(c.op) < 0 || ["fill", "all"].indexOf(c.target) < 0) fail("Operación de recorte inválida")
    for (const k of ["x", "y", "rotation", "scaleX", "scaleY", "originX", "originY"]) num(k, c[k])
    if (!Number.isFinite(c.width) || !Number.isFinite(c.height) || c.width < 1 || c.height < 1 || c.width > 8192 || c.height > 8192) fail("Tamaño de recorte inválido")
    normalizeShape(c.shape)
    return c
}
function normalizeAppearance(a, ids) {
    if (!a || typeof a !== "object" || Array.isArray(a)) fail("Apariencia inválida")
    fillIn(a, appearanceDefaults()); checkKeys(a, appearanceDefaults(), "la apariencia")
    normalizeShape(a.shape); normalizeFill(a.fill); normalizeStroke(a.stroke); normalizeEffects(a.effects)
    num("opacity", a.opacity)
    if (!Array.isArray(a.cuts) || a.cuts.length > 32) fail("Demasiados recortes (máximo 32)")
    a.cuts.forEach(c => normalizeCut(c, ids))
    return a
}
function normalizeImage(i) {
    fillIn(i, imageDefaults()); checkKeys(i, imageDefaults(), "la imagen")
    checkRef(i.resource)
    if (["contain", "cover", "stretch", "tile"].indexOf(i.fit) < 0 || (i.tint !== "" && !isColor(i.tint)) || typeof i.smooth !== "boolean") fail("Imagen inválida")
    num("tintAmount", i.tintAmount)
    for (const k of ["x", "y", "width", "height"]) { const v = i.crop[k]; if (!Number.isFinite(v) || v < 0 || v > 1) fail("Recorte de imagen inválido") }
    if (i.crop.width <= 0 || i.crop.height <= 0 || i.crop.x + i.crop.width > 1.0001 || i.crop.y + i.crop.height > 1.0001) fail("Recorte de imagen inválido")
    checkKeys(i.anim, imageDefaults().anim, "la animación")
    if (typeof i.anim.playing !== "boolean") fail("Animación inválida")
    for (const k of ["speed", "loops", "frame", "fps"]) num(k, i.anim[k])
    return i
}
function normalizeText(t) {
    fillIn(t, textDefaults()); checkKeys(t, textDefaults(), "el texto")
    if (typeof t.text !== "string" || t.text.length > 2000 || typeof t.family !== "string" || t.family.length > 120 || typeof t.italic !== "boolean") fail("Texto inválido")
    for (const k of ["size", "weight", "spacing", "lineHeight"]) num(k, t[k])
    if (["left", "center", "right"].indexOf(t.align) < 0 || ["top", "center", "bottom"].indexOf(t.valign) < 0) fail("Alineación de texto inválida")
    checkKeys(t.outline, textDefaults().outline, "el contorno del texto")
    if (typeof t.outline.enabled !== "boolean" || !isColor(t.outline.color)) fail("Contorno de texto inválido")
    num("opacity", t.outline.opacity); num("width", t.outline.width)
    return t
}
// Estados (hover, pressed…): rutas dentro de la apariencia → valor del mismo tipo.
function checkStatePath(path, value) {
    const d = appearanceDefaults()
    let v = d
    for (const k of path.split(".")) { if (!v || typeof v !== "object" || !(k in v)) fail("Propiedad de estado desconocida: " + path); v = v[k] }
    if (typeof v !== typeof value || (v && typeof v === "object")) fail("Valor de estado inválido: " + path)
    if (typeof value === "string" && /color$/i.test(path) && !isColor(value)) fail("Color de estado inválido")
    if (typeof value === "number") num(path.split(".").pop(), value)
}

// ---------------------------------------------------------------- colores
function hexToRgb(h) { return [parseInt(h.slice(1, 3), 16), parseInt(h.slice(3, 5), 16), parseInt(h.slice(5, 7), 16)] }
function palette(look) {
    look = look || {}
    const pick = (v, d) => isHex(v) ? v : d
    return {"@background":pick(look.background, "#231820"), "@border":pick(look.border, "#795164"), "@text":pick(look.textColor, "#f4e6ee"),
        "@icon":pick(look.iconColor, "#f4d9e7"), "@accent":pick(look.activeColor, "#824259"), "@hover":pick(look.hoverColor, "#604457")}
}
function hex(c, pal) { return tokens.indexOf(c) >= 0 ? (pal || palette())[c] : isHex(c) ? c : "#000000" }
function rgba(c, alpha, pal) { const [r, g, b] = hexToRgb(hex(c, pal)); return "rgba(" + r + "," + g + "," + b + "," + clamp(alpha, 0, 1).toFixed(4) + ")" }

// ---------------------------------------------------------------- matrices
// [a, b, c, d, e, f]: x' = a·x + c·y + e ; y' = b·x + d·y + f
function identity() { return [1, 0, 0, 1, 0, 0] }
function multiply(m, n) { return [m[0] * n[0] + m[2] * n[1], m[1] * n[0] + m[3] * n[1], m[0] * n[2] + m[2] * n[3], m[1] * n[2] + m[3] * n[3], m[0] * n[4] + m[2] * n[5] + m[4], m[1] * n[4] + m[3] * n[5] + m[5]] }
function translate(x, y) { return [1, 0, 0, 1, x, y] }
function rotate(deg) { const r = deg * Math.PI / 180, c = Math.cos(r), s = Math.sin(r); return [c, s, -s, c, 0, 0] }
function scale(x, y) { return [x, 0, 0, y, 0, 0] }
function invert(m) {
    const det = m[0] * m[3] - m[1] * m[2]
    if (Math.abs(det) < 1e-12) return identity()
    return [m[3] / det, -m[1] / det, -m[2] / det, m[0] / det, (m[2] * m[5] - m[3] * m[4]) / det, (m[1] * m[4] - m[0] * m[5]) / det]
}
function apply(m, x, y) { return [m[0] * x + m[2] * y + m[4], m[1] * x + m[3] * y + m[5]] }
// Elemento (capa o recorte): su rectángulo local [0,w]×[0,h] → coordenadas del padre.
function boxMatrix(b) {
    const w = b.width, h = b.height, ox = (b.originX ?? .5) * w, oy = (b.originY ?? .5) * h
    const sx = (b.scaleX ?? 1) * (b.flipX ? -1 : 1), sy = (b.scaleY ?? 1) * (b.flipY ? -1 : 1)
    return multiply(translate((b.x || 0) + ox, (b.y || 0) + oy), multiply(rotate(b.rotation || 0), multiply(scale(sx, sy), translate(-ox, -oy))))
}

// ---------------------------------------------------------------- formas → trazados
function corner(out, c, pin, pout, style) {
    const a = [pin[0] - c[0], pin[1] - c[1]], b = [pout[0] - c[0], pout[1] - c[1]]
    if (Math.hypot(a[0], a[1]) < 1e-6) { out.push(["L", c[0], c[1]]); return }
    switch (style) {
    case "bevel": out.push(["L", pout[0], pout[1]]); break
    case "notch": out.push(["C", c[0] + a[0] + b[0] * KAPPA, c[1] + a[1] + b[1] * KAPPA, c[0] + b[0] + a[0] * KAPPA, c[1] + b[1] + a[1] * KAPPA, pout[0], pout[1]]); break
    case "square": out.push(["L", c[0] + a[0] + b[0], c[1] + a[1] + b[1]], ["L", pout[0], pout[1]]); break
    default: out.push(["C", pin[0] + (c[0] - pin[0]) * KAPPA, pin[1] + (c[1] - pin[1]) * KAPPA, pout[0] + (c[0] - pout[0]) * KAPPA, pout[1] + (c[1] - pout[1]) * KAPPA, pout[0], pout[1]])
    }
}
function rectRadii(r, w, h) {
    r = r.map(v => Math.max(0, v))
    const f = Math.min(1, w / Math.max(1e-9, r[0] + r[1]), h / Math.max(1e-9, r[1] + r[2]), w / Math.max(1e-9, r[2] + r[3]), h / Math.max(1e-9, r[3] + r[0]))
    return r.map(v => v * f)
}
function rectPath(w, h, radii, styles) {
    const r = rectRadii(radii, w, h), st = styles || ["round", "round", "round", "round"]
    const out = [["M", r[0], 0], ["L", w - r[1], 0]]
    if (r[1] > 0) corner(out, [w, 0], [w - r[1], 0], [w, r[1]], st[1]); else out.push(["L", w, 0])
    out.push(["L", w, h - r[2]])
    if (r[2] > 0) corner(out, [w, h], [w, h - r[2]], [w - r[2], h], st[2]); else out.push(["L", w, h])
    out.push(["L", r[3], h])
    if (r[3] > 0) corner(out, [0, h], [r[3], h], [0, h - r[3]], st[3]); else out.push(["L", 0, h])
    out.push(["L", 0, r[0]])
    if (r[0] > 0) corner(out, [0, 0], [0, r[0]], [r[0], 0], st[0]); else out.push(["L", 0, 0])
    out.push(["Z"])
    return out
}
function ellipsePath(x, y, w, h) {
    const rx = w / 2, ry = h / 2, cx = x + rx, cy = y + ry, kx = rx * KAPPA, ky = ry * KAPPA
    return [["M", cx + rx, cy], ["C", cx + rx, cy + ky, cx + kx, cy + ry, cx, cy + ry], ["C", cx - kx, cy + ry, cx - rx, cy + ky, cx - rx, cy],
        ["C", cx - rx, cy - ky, cx - kx, cy - ry, cx, cy - ry], ["C", cx + kx, cy - ry, cx + rx, cy - ky, cx + rx, cy], ["Z"]]
}
// Polígono con esquinas redondeadas (radio limitado por los lados contiguos).
function polygonPath(v, round) {
    const n = v.length
    if (!(round > 0)) return [["M", v[0][0], v[0][1]]].concat(v.slice(1).map(p => ["L", p[0], p[1]]), [["Z"]])
    const out = []
    for (let i = 0; i < n; i++) {
        const p = v[(i + n - 1) % n], c = v[i], q = v[(i + 1) % n]
        const lp = Math.hypot(c[0] - p[0], c[1] - p[1]), lq = Math.hypot(q[0] - c[0], q[1] - c[1])
        const r = Math.min(round, lp / 2, lq / 2)
        const pin = [c[0] + (p[0] - c[0]) * r / (lp || 1), c[1] + (p[1] - c[1]) * r / (lp || 1)]
        const pout = [c[0] + (q[0] - c[0]) * r / (lq || 1), c[1] + (q[1] - c[1]) * r / (lq || 1)]
        out.push([i === 0 ? "M" : "L", pin[0], pin[1]])
        corner(out, c, pin, pout, "round")
    }
    out.push(["Z"])
    return out
}
function polygonVertices(s, w, h) {
    switch (s.kind) {
    case "triangle": return [[s.apex * w, 0], [w, h], [0, h]]
    case "diamond": return [[w / 2, 0], [w, h / 2], [w / 2, h], [0, h / 2]]
    case "trapezoid": {
        const t = Math.max(0, s.inset) * w, b = Math.max(0, -s.inset) * w
        return [[t, 0], [w - t, 0], [w - b, h], [b, h]]
    }
    default: {
        const n = Math.max(3, Math.round(s.sides)), star = s.star > 0, out = []
        const count = star ? n * 2 : n
        for (let i = 0; i < count; i++) {
            const a = -Math.PI / 2 + i * 2 * Math.PI / count, k = star && i % 2 ? 1 - s.star : 1
            out.push([w / 2 + Math.cos(a) * w / 2 * k, h / 2 + Math.sin(a) * h / 2 * k])
        }
        return out
    }
    }
}
function pointsPath(points, closed, w, h) {
    if (!points.length) return []
    const P = points.map(p => ({x:p.x * w, y:p.y * h, ix:p.ix * w, iy:p.iy * h, ox:p.ox * w, oy:p.oy * h}))
    const out = [["M", P[0].x, P[0].y]]
    const seg = (a, b) => {
        if (a.ox || a.oy || b.ix || b.iy) out.push(["C", a.x + a.ox, a.y + a.oy, b.x + b.ix, b.y + b.iy, b.x, b.y])
        else out.push(["L", b.x, b.y])
    }
    for (let i = 1; i < P.length; i++) seg(P[i - 1], P[i])
    if (closed) { seg(P[P.length - 1], P[0]); out.push(["Z"]) }
    return out
}
// ---------------------------------------------------------------- SVG
const svgCache = new Map()
function arcToCubics(x1, y1, rx, ry, phi, large, sweep, x2, y2) {
    if (rx === 0 || ry === 0) return [["L", x2, y2]]
    const sin = Math.sin(phi * Math.PI / 180), cos = Math.cos(phi * Math.PI / 180)
    const dx = (x1 - x2) / 2, dy = (y1 - y2) / 2
    const x1p = cos * dx + sin * dy, y1p = -sin * dx + cos * dy
    rx = Math.abs(rx); ry = Math.abs(ry)
    const lambda = x1p * x1p / (rx * rx) + y1p * y1p / (ry * ry)
    if (lambda > 1) { rx *= Math.sqrt(lambda); ry *= Math.sqrt(lambda) }
    const sign = large === sweep ? -1 : 1
    const num2 = rx * rx * ry * ry - rx * rx * y1p * y1p - ry * ry * x1p * x1p
    const co = sign * Math.sqrt(Math.max(0, num2 / (rx * rx * y1p * y1p + ry * ry * x1p * x1p)))
    const cxp = co * rx * y1p / ry, cyp = -co * ry * x1p / rx
    const cx = cos * cxp - sin * cyp + (x1 + x2) / 2, cy = sin * cxp + cos * cyp + (y1 + y2) / 2
    const ang = (ux, uy, vx, vy) => { const a = Math.atan2(ux * vy - uy * vx, ux * vx + uy * vy); return a }
    let t1 = ang(1, 0, (x1p - cxp) / rx, (y1p - cyp) / ry)
    let dt = ang((x1p - cxp) / rx, (y1p - cyp) / ry, (-x1p - cxp) / rx, (-y1p - cyp) / ry)
    if (!sweep && dt > 0) dt -= 2 * Math.PI
    if (sweep && dt < 0) dt += 2 * Math.PI
    const segs = Math.ceil(Math.abs(dt) / (Math.PI / 2)), out = []
    const d = dt / segs, k = 4 / 3 * Math.tan(d / 4)
    const pt = (t) => [cx + rx * Math.cos(t) * cos - ry * Math.sin(t) * sin, cy + rx * Math.cos(t) * sin + ry * Math.sin(t) * cos]
    const der = (t) => [-rx * Math.sin(t) * cos - ry * Math.cos(t) * sin, -rx * Math.sin(t) * sin + ry * Math.cos(t) * cos]
    for (let i = 0; i < segs; i++) {
        const a = t1 + i * d, b = a + d, p1 = pt(a), p2 = pt(b), d1 = der(a), d2 = der(b)
        out.push(["C", p1[0] + k * d1[0], p1[1] + k * d1[1], p2[0] - k * d2[0], p2[1] - k * d2[1], p2[0], p2[1]])
    }
    return out
}
// Trazado SVG (atributo d) → M/L/C/Z absolutos.
function parseSvgPath(d) {
    if (svgCache.has(d)) return svgCache.get(d)
    const tokens = d.match(/[MmLlHhVvCcSsQqTtAaZz]|[-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?/g) || []
    const out = []
    let i = 0, cmd = "", x = 0, y = 0, sx = 0, sy = 0, lc = null, lq = null
    const n = () => { const v = parseFloat(tokens[i++]); if (!Number.isFinite(v)) throw new Error("Trazado SVG inválido"); return v }
    const isNum = () => i < tokens.length && !/^[A-Za-z]$/.test(tokens[i])
    while (i < tokens.length) {
        if (/^[A-Za-z]$/.test(tokens[i])) cmd = tokens[i++]
        else if (!cmd) throw new Error("Trazado SVG inválido")
        const rel = cmd === cmd.toLowerCase(), C = cmd.toUpperCase()
        const ox = rel ? x : 0, oy = rel ? y : 0
        switch (C) {
        case "M": x = ox + n(); y = oy + n(); sx = x; sy = y; out.push(["M", x, y]); cmd = rel ? "l" : "L"; lc = lq = null; break
        case "L": x = ox + n(); y = oy + n(); out.push(["L", x, y]); lc = lq = null; break
        case "H": x = ox + n(); out.push(["L", x, y]); lc = lq = null; break
        case "V": y = oy + n(); out.push(["L", x, y]); lc = lq = null; break
        case "C": { const a = [ox + n(), oy + n()], b = [ox + n(), oy + n()]; x = ox + n(); y = oy + n(); out.push(["C", a[0], a[1], b[0], b[1], x, y]); lc = b; lq = null; break }
        case "S": { const a = lc ? [2 * x - lc[0], 2 * y - lc[1]] : [x, y], b = [ox + n(), oy + n()]; x = ox + n(); y = oy + n(); out.push(["C", a[0], a[1], b[0], b[1], x, y]); lc = b; lq = null; break }
        case "Q": case "T": {
            const q = C === "Q" ? [ox + n(), oy + n()] : lq ? [2 * x - lq[0], 2 * y - lq[1]] : [x, y]
            const nx = ox + n(), ny = oy + n()
            out.push(["C", x + 2 / 3 * (q[0] - x), y + 2 / 3 * (q[1] - y), nx + 2 / 3 * (q[0] - nx), ny + 2 / 3 * (q[1] - ny), nx, ny])
            x = nx; y = ny; lq = q; lc = null; break
        }
        case "A": {
            const rx = n(), ry = n(), phi = n(), large = n() ? 1 : 0, sweep = n() ? 1 : 0, nx = ox + n(), ny = oy + n()
            for (const c of arcToCubics(x, y, rx, ry, phi, large, sweep, nx, ny)) out.push(c)
            x = nx; y = ny; lc = lq = null; break
        }
        case "Z": out.push(["Z"]); x = sx; y = sy; lc = lq = null; break
        default: throw new Error("Trazado SVG inválido")
        }
        if (C === "Z") continue
        if (!isNum() && i < tokens.length && !/^[A-Za-z]$/.test(tokens[i])) throw new Error("Trazado SVG inválido")
    }
    if (svgCache.size > 64) svgCache.clear()
    svgCache.set(d, out)
    return out
}
function svgPathFor(s, w, h) {
    const vb = s.viewBox, fit = multiply(scale(w / vb[2], h / vb[3]), translate(-vb[0], -vb[1]))
    let out = []
    for (const part of s.svg) out = out.concat(transformCmds(parseSvgPath(part.d), multiply(fit, part.m)))
    return out
}
// Trazado de una forma en su rectángulo [0,w]×[0,h].
function shapePath(s, w, h) {
    w = Math.max(.5, w); h = Math.max(.5, h)
    switch (s.kind) {
    case "rect": return rectPath(w, h, s.corners, s.cornerStyles)
    case "capsule": { const r = Math.min(w, h) / 2; return rectPath(w, h, [r, r, r, r]) }
    case "ellipse": return ellipsePath(0, 0, w, h)
    case "line": return [["M", 0, h / 2], ["L", w, h / 2]]
    case "path": return pointsPath(s.points, s.closed, w, h)
    case "svg": return svgPathFor(s, w, h)
    default: return polygonPath(polygonVertices(s, w, h), s.round)
    }
}
function isOpen(s) { return s.kind === "line" || (s.kind === "path" && !s.closed) }
function transformCmds(cmds, m) {
    return cmds.map(c => {
        if (c[0] === "Z") return c
        const o = [c[0]]
        for (let i = 1; i < c.length; i += 2) { const p = apply(m, c[i], c[i + 1]); o.push(p[0], p[1]) }
        return o
    })
}
// Lado rectangular para contornos parciales (solo rectángulos sin recortes).
function sidePaths(s, w, h, sides) {
    const r = rectRadii(s.kind === "capsule" ? [Math.min(w, h) / 2, Math.min(w, h) / 2, Math.min(w, h) / 2, Math.min(w, h) / 2] : s.corners, w, h)
    const out = []
    if (sides.top) out.push([["M", sides.left ? r[0] : 0, 0], ["L", w - (sides.right ? r[1] : 0), 0]])
    if (sides.right) out.push([["M", w, sides.top ? r[1] : 0], ["L", w, h - (sides.bottom ? r[2] : 0)]])
    if (sides.bottom) out.push([["M", w - (sides.right ? r[2] : 0), h], ["L", sides.left ? r[3] : 0, h]])
    if (sides.left) out.push([["M", 0, h - (sides.bottom ? r[3] : 0)], ["L", 0, sides.top ? r[0] : 0]])
    const corners = [[0, 0, "left", "top", [0, r[0]], [r[0], 0]], [w, 0, "top", "right", [w - r[1], 0], [w, r[1]]],
        [w, h, "right", "bottom", [w, h - r[2]], [w - r[2], h]], [0, h, "bottom", "left", [r[3], h], [0, h - r[3]]]]
    corners.forEach((c, i) => {
        if (r[i] > 0 && sides[c[2]] && sides[c[3]]) { const o = [["M", c[4][0], c[4][1]]]; corner(o, [c[0], c[1]], c[4], c[5], s.kind === "capsule" ? "round" : s.cornerStyles[i]); out.push(o) }
    })
    return out
}

// ---------------------------------------------------------------- geometría: polígonos y regiones
function flatten(cmds) {
    const polys = []
    let cur = null, x = 0, y = 0
    for (const c of cmds) {
        if (c[0] === "M") { cur = [[c[1], c[2]]]; polys.push(cur); x = c[1]; y = c[2] }
        else if (c[0] === "L") { if (!cur) { cur = [[x, y]]; polys.push(cur) } cur.push([c[1], c[2]]); x = c[1]; y = c[2] }
        else if (c[0] === "C") {
            if (!cur) { cur = [[x, y]]; polys.push(cur) }
            const len = Math.hypot(c[1] - x, c[2] - y) + Math.hypot(c[3] - c[1], c[4] - c[2]) + Math.hypot(c[5] - c[3], c[6] - c[4])
            const n = clamp(Math.ceil(len / 3), 2, 48)
            for (let i = 1; i <= n; i++) {
                const t = i / n, u = 1 - t
                cur.push([u * u * u * x + 3 * u * u * t * c[1] + 3 * u * t * t * c[3] + t * t * t * c[5], u * u * u * y + 3 * u * u * t * c[2] + 3 * u * t * t * c[4] + t * t * t * c[6]])
            }
            x = c[5]; y = c[6]
        } else if (c[0] === "Z") { if (cur && cur.length) { x = cur[0][0]; y = cur[0][1] } cur = null }
    }
    return polys.filter(p => p.length >= 3)
}
function boundsOf(polys) {
    let x0 = Infinity, y0 = Infinity, x1 = -Infinity, y1 = -Infinity
    for (const p of polys) for (const q of p) { x0 = Math.min(x0, q[0]); y0 = Math.min(y0, q[1]); x1 = Math.max(x1, q[0]); y1 = Math.max(y1, q[1]) }
    return x0 === Infinity ? null : {x:x0, y:y0, width:x1 - x0, height:y1 - y0}
}
// Intervalos [x0, x1] dentro de los polígonos (par-impar) en la recta y.
function intervals(polys, y) {
    const xs = []
    for (const p of polys) for (let i = 0, n = p.length; i < n; i++) {
        const a = p[i], b = p[(i + 1) % n]
        if ((a[1] <= y && b[1] > y) || (b[1] <= y && a[1] > y)) xs.push(a[0] + (y - a[1]) / (b[1] - a[1]) * (b[0] - a[0]))
    }
    xs.sort((p, q) => p - q)
    const out = []
    for (let i = 0; i + 1 < xs.length; i += 2) if (xs[i + 1] > xs[i]) out.push([xs[i], xs[i + 1]])
    return out
}
function combine(a, b, op) {
    const ev = []
    for (const [x0, x1] of a) ev.push([x0, 1, 0], [x1, -1, 0])
    for (const [x0, x1] of b) ev.push([x0, 0, 1], [x1, 0, -1])
    ev.sort((p, q) => p[0] - q[0])
    const out = []
    let ca = 0, cb = 0, start = null
    const inside = () => { const A = ca > 0, B = cb > 0; return op === "union" ? A || B : op === "intersect" ? A && B : op === "subtract" ? A && !B : A !== B }
    for (let i = 0; i < ev.length; ) {
        const x = ev[i][0]
        while (i < ev.length && ev[i][0] === x) { ca += ev[i][1]; cb += ev[i][2]; i++ }
        const now = inside()
        if (now && start === null) start = x
        else if (!now && start !== null) { if (x > start) out.push([start, x]); start = null }
    }
    return out
}
// Primitivas de un elemento en coordenadas del destino: [{polys, op}] (la primera es la base).
function primitives(appearance, w, h, m, cutFilter) {
    const base = {polys:isOpen(appearance.shape) ? [] : flatten(transformCmds(shapePath(appearance.shape, w, h), m)), op:"base"}
    const out = [base]
    for (const c of appearance.cuts) {
        if (!c.enabled || (cutFilter && !cutFilter(c))) continue
        out.push({polys:flatten(transformCmds(shapePath(c.shape, c.width, c.height), multiply(m, boxMatrix(c)))), op:c.op})
    }
    return out
}
function spansAt(prims, y) {
    let cur = intervals(prims[0].polys, y)
    for (let i = 1; i < prims.length; i++) cur = combine(cur, intervals(prims[i].polys, y), prims[i].op)
    return cur
}
// ¿El punto (x, y) cae dentro del resultado?
function inside(prims, x, y) { return spansAt(prims, y).some(s => x >= s[0] && x <= s[1]) }
// Región de entrada: rectángulos enteros que cubren el resultado (bandas de `band` px;
// las bandas iguales se funden). Exacta para formas rectas; escalonada en diagonales.
function regionRects(prims, band, limit) {
    let all = []
    for (const p of prims) if (p.op === "base" || p.op === "union" || p.op === "exclude") all = all.concat(p.polys)
    const bb = boundsOf(all)
    if (!bb) return []
    band = Math.max(1, band || 2)
    const rows = Math.ceil(bb.height / band)
    if (limit && rows > limit) band = Math.ceil(bb.height / limit)
    const out = []
    let prev = null, open = []
    const y0 = Math.floor(bb.y)
    for (let y = y0; y < bb.y + bb.height; y += band) {
        const spans = spansAt(prims, Math.min(y + band / 2, bb.y + bb.height - .01)).map(s => [Math.floor(s[0]), Math.ceil(s[1])])
        const key = JSON.stringify(spans)
        if (key === prev) { for (const r of open) r.height += band; continue }
        open = spans.map(s => ({x:s[0], y:y, width:s[1] - s[0], height:band}))
        for (const r of open) out.push(r)
        prev = key
    }
    const yEnd = Math.ceil(bb.y + bb.height)
    for (const r of out) if (r.y + r.height > yEnd) r.height = Math.max(1, yEnd - r.y)
    return out.filter(r => r.width > 0 && r.height > 0)
}
// Caja que ocupa un elemento en su padre (para desbordes, selección y guías).
function boxBounds(box) {
    const m = boxMatrix(box), pts = [[0, 0], [box.width, 0], [box.width, box.height], [0, box.height]].map(p => apply(m, p[0], p[1]))
    return boundsOf([pts])
}

// ---------------------------------------------------------------- dibujo (Context2D)
function addPath(ctx, cmds) {
    for (const c of cmds) {
        if (c[0] === "M") ctx.moveTo(c[1], c[2])
        else if (c[0] === "L") ctx.lineTo(c[1], c[2])
        else if (c[0] === "C") ctx.bezierCurveTo(c[1], c[2], c[3], c[4], c[5], c[6])
        else ctx.closePath()
    }
}
function fillCmds(ctx, cmds) { ctx.beginPath(); addPath(ctx, cmds); ctx.fill() }
function strokeCmds(ctx, cmds) { ctx.beginPath(); addPath(ctx, cmds); ctx.stroke() }
function gradientLine(angle, w, h) {
    const r = angle * Math.PI / 180, dx = Math.cos(r), dy = Math.sin(r)
    const half = Math.abs(w * dx) / 2 + Math.abs(h * dy) / 2
    return [w / 2 - dx * half, h / 2 - dy * half, w / 2 + dx * half, h / 2 + dy * half]
}
function addStops(g, list, opacity, pal) {
    const sorted = list.slice().sort((a, b) => a.at - b.at)
    for (const s of sorted) g.addColorStop(clamp(s.at, 0, 1), rgba(s.color, s.opacity * opacity, pal))
    return g
}
function fillStyle(ctx, f, w, h, pal) {
    switch (f.type) {
    case "linear": { const l = gradientLine(f.angle, w, h); return addStops(ctx.createLinearGradient(l[0], l[1], l[2], l[3]), f.stops, f.opacity, pal) }
    case "radial": { const cx = f.cx * w, cy = f.cy * h; return addStops(ctx.createRadialGradient(cx, cy, 0, cx, cy, f.radius * Math.max(w, h)), f.stops, f.opacity, pal) }
    case "conic": return addStops(ctx.createConicalGradient(f.cx * w, f.cy * h, -f.angle * Math.PI / 180), f.stops, f.opacity, pal)
    default: return rgba(f.color, f.opacity, pal)
    }
}
function strokeStyle(ctx, s, w, h, pal) {
    if (!s.gradient) return rgba(s.color, s.opacity, pal)
    const l = gradientLine(s.angle, w, h)
    return addStops(ctx.createLinearGradient(l[0], l[1], l[2], l[3]), s.stops, s.opacity, pal)
}
function setupStroke(ctx, s, w, h, pal, width, color) {
    ctx.lineWidth = width
    ctx.strokeStyle = color ? color : strokeStyle(ctx, s, w, h, pal)
    ctx.lineCap = s.style === "dotted" ? "round" : s.cap
    ctx.lineJoin = s.join
    // Qt multiplica el patrón por el grosor: se divide para que dash/gap sean píxeles.
    if (s.style === "dashed") ctx.setLineDash([s.dash / Math.max(.1, width), s.gap / Math.max(.1, width)])
    else if (s.style === "dotted") ctx.setLineDash([.001, Math.max(1, s.gap + width) / Math.max(.1, width)])
    else ctx.setLineDash([])
}
// Copia una instantánea (sin la transformación del margen) con un modo de composición.
function blit(ctx, img, mode) {
    ctx.save(); ctx.setTransform(1, 0, 0, 1, 0, 0); ctx.globalCompositeOperation = mode || "source-over"; ctx.drawImage(img, 0, 0); ctx.restore()
}
function complement(ctx, cmds, m, W, H) {
    ctx.save(); ctx.fillRule = Qt.OddEvenFill
    ctx.beginPath(); ctx.rect(-m - 2, -m - 2, W + 4, H + 4); addPath(ctx, cmds); ctx.fill(); ctx.restore()
}
// Pinta un elemento en un Canvas de (w + 2m) × (h + 2m) con su origen en (m, m).
//   mode: "full" (relleno + contorno + sombra interior), "mask" (silueta blanca),
//         "stroke" (solo contorno; color opcional para el neón).
// Recortes: cada uno se compone sobre la silueta; el contorno sigue el borde del resultado.
function paint(ctx, a, w, h, m, opts) {
    opts = opts || {}
    const W = Math.ceil(w + 2 * m), H = Math.ceil(h + 2 * m), pal = opts.palette || palette()
    const mode = opts.mode || "full"
    ctx.reset()
    ctx.clearRect(0, 0, W, H)
    if (w < .5 || h < .5) return
    ctx.translate(m, m)
    const base = shapePath(a.shape, w, h)
    const open = isOpen(a.shape)
    const cutFilter = opts.cutFilter || (c => true)
    const cuts = open ? [] : a.cuts.filter(c => c.enabled && cutFilter(c)).map(c => ({cmds:transformCmds(shapePath(c.shape, c.width, c.height), boxMatrix(c)), op:c.op}))
    const s = a.stroke
    const strokeOn = mode !== "mask" && s.enabled && s.width > 0 && s.opacity > 0
    const fillOn = mode === "full" && a.fill.type !== "none" && a.fill.type !== "image" && !open
    const inner = mode === "full" && a.effects.inner.enabled && !open
    const strokeW = s.align === "center" || open ? (opts.strokeWidth || s.width) : 2 * s.width
    const color = opts.strokeColor || null
    const partial = !cuts.length && (a.shape.kind === "rect" || a.shape.kind === "capsule") && !(s.sides.top && s.sides.right && s.sides.bottom && s.sides.left)
    ctx.fillStyle = "#ffffff"

    if (mode === "mask") {
        if (open) { ctx.lineWidth = Math.max(1, s.width); ctx.strokeStyle = "#ffffff"; strokeCmds(ctx, base); return }
        fillCmds(ctx, base)
        for (const c of cuts) applyCut(ctx, c, m, W, H)
        return
    }
    // Camino sencillo: sin recortes ni sombra interior (sin instantáneas).
    if (!cuts.length && !inner) {
        if (strokeOn) {
            setupStroke(ctx, s, w, h, pal, strokeW, color)
            if (partial) for (const p of sidePaths(a.shape, w, h, s.sides)) strokeCmds(ctx, p)
            else strokeCmds(ctx, base)
            ctx.setLineDash([])
            if (!open && s.align === "inside") { ctx.globalCompositeOperation = "destination-out"; complement(ctx, base, m, W, H) }
            if (!open && s.align === "outside") { ctx.globalCompositeOperation = "destination-out"; fillCmds(ctx, base) }
        }
        if (fillOn) { ctx.globalCompositeOperation = "destination-over"; ctx.fillStyle = fillStyle(ctx, a.fill, w, h, pal); fillCmds(ctx, base) }
        ctx.globalCompositeOperation = "source-over"
        return
    }
    // Silueta con recortes (y sus estados intermedios para el contorno).
    const steps = []
    fillCmds(ctx, base)
    for (const c of cuts) { steps.push(ctx.getImageData(0, 0, W, H)); applyCut(ctx, c, m, W, H) }
    const F = ctx.getImageData(0, 0, W, H)
    let filled = null, innerImg = null, strokeImg = null
    if (fillOn) {
        ctx.save(); ctx.globalCompositeOperation = "source-in"; ctx.fillStyle = fillStyle(ctx, a.fill, w, h, pal); ctx.fillRect(-m, -m, W, H); ctx.restore()
        filled = ctx.getImageData(0, 0, W, H)
    }
    if (inner) {
        const e = a.effects.inner
        ctx.clearRect(-m, -m, W, H)
        ctx.fillStyle = "#ffffff"; ctx.fillRect(-m - 2, -m - 2, W + 4, H + 4)
        blit(ctx, F, "destination-out")
        if (e.spread > 0) { ctx.lineWidth = 2 * e.spread; ctx.strokeStyle = "#ffffff"; strokeCmds(ctx, base); for (const c of cuts) strokeCmds(ctx, c.cmds) }
        const inv = ctx.getImageData(0, 0, W, H)
        ctx.clearRect(-m, -m, W, H)
        ctx.save(); ctx.setTransform(1, 0, 0, 1, 0, 0)
        ctx.shadowColor = rgba(e.color, e.opacity, pal); ctx.shadowBlur = e.blur; ctx.shadowOffsetX = e.x; ctx.shadowOffsetY = e.y
        ctx.drawImage(inv, 0, 0); ctx.restore()
        blit(ctx, inv, "destination-out")
        blit(ctx, F, "destination-in")
        innerImg = ctx.getImageData(0, 0, W, H)
    }
    if (strokeOn) {
        ctx.clearRect(-m, -m, W, H)
        setupStroke(ctx, s, w, h, pal, strokeW, color)
        strokeCmds(ctx, base)
        cuts.forEach((c, k) => {
            // Parte del contorno ya dibujado que deja de ser borde.
            ctx.save(); ctx.fillStyle = "#ffffff"
            if (c.op === "subtract" || c.op === "union") { ctx.globalCompositeOperation = "destination-out"; fillCmds(ctx, c.cmds) }
            else if (c.op === "intersect") { ctx.globalCompositeOperation = "destination-out"; complement(ctx, c.cmds, m, W, H) }
            ctx.restore()
            // Borde nuevo que aporta el recorte.
            const kept = ctx.getImageData(0, 0, W, H)
            ctx.clearRect(-m, -m, W, H)
            strokeCmds(ctx, c.cmds)
            if (c.op === "subtract" || c.op === "intersect") blit(ctx, steps[k], "destination-in")
            else if (c.op === "union") blit(ctx, steps[k], "destination-out")
            blit(ctx, kept, "source-over")
        })
        ctx.setLineDash([])
        if (s.align === "inside") blit(ctx, F, "destination-in")
        else if (s.align === "outside") blit(ctx, F, "destination-out")
        strokeImg = ctx.getImageData(0, 0, W, H)
    }
    ctx.clearRect(-m, -m, W, H)
    if (filled) blit(ctx, filled)
    if (innerImg) blit(ctx, innerImg)
    if (strokeImg) blit(ctx, strokeImg)
}
function applyCut(ctx, c, m, W, H) {
    ctx.save(); ctx.fillStyle = "#ffffff"
    switch (c.op) {
    case "union": ctx.globalCompositeOperation = "source-over"; fillCmds(ctx, c.cmds); break
    case "exclude": ctx.globalCompositeOperation = "xor"; fillCmds(ctx, c.cmds); break
    case "intersect": ctx.globalCompositeOperation = "destination-out"; complement(ctx, c.cmds, m, W, H); break
    default: ctx.globalCompositeOperation = "destination-out"; fillCmds(ctx, c.cmds)
    }
    ctx.restore()
}
// ¿Necesita el elemento dibujarse? (sin relleno, contorno ni sombra interior = nada que pintar)
function paints(a) {
    return a.fill.type !== "none" || (a.stroke.enabled && a.stroke.width > 0 && a.stroke.opacity > 0) || a.effects.inner.enabled
}
// Margen del lienzo alrededor del elemento (contorno exterior, uniones que
// sobresalen y bordes suavizados).
function margin(a, w, h) {
    const s = a.stroke
    let m = 2
    if (s.enabled) m += s.align === "inside" ? 0 : s.align === "center" ? s.width / 2 : s.width
    if (isOpen(a.shape)) m += s.width
    const bb = unionBounds(a, w, h)
    const out = Math.max(0, -bb.x, -bb.y, bb.x + bb.width - w, bb.y + bb.height - h)
    return Math.ceil(m + Math.min(2000, out))
}
// Desborde de las uniones/exclusiones fuera del rectángulo del elemento.
function unionBounds(a, w, h) {
    let bb = {x:0, y:0, width:w, height:h}
    for (const c of a.cuts) {
        if (!c.enabled || (c.op !== "union" && c.op !== "exclude")) continue
        const b = boxBounds(c)
        const x0 = Math.min(bb.x, b.x), y0 = Math.min(bb.y, b.y), x1 = Math.max(bb.x + bb.width, b.x + b.width), y1 = Math.max(bb.y + bb.height, b.y + b.height)
        bb = {x:x0, y:y0, width:x1 - x0, height:y1 - y0}
    }
    return bb
}

// ---------------------------------------------------------------- texto
function fontString(t) {
    const fam = t.family ? "\"" + t.family.replace(/"/g, "") + "\"" : "sans-serif"
    return (t.italic ? "italic " : "") + Math.round(t.weight) + " " + t.size + "px " + fam
}
function paintText(ctx, t, a, w, h, m, pal) {
    const W = Math.ceil(w + 2 * m), H = Math.ceil(h + 2 * m)
    ctx.reset(); ctx.clearRect(0, 0, W, H)
    ctx.translate(m, m)
    ctx.font = fontString(t)
    ctx.textBaseline = "middle"
    const lines = t.text.split("\n"), lh = t.size * t.lineHeight
    const total = lh * lines.length
    const top = t.valign === "top" ? lh / 2 : t.valign === "bottom" ? h - total + lh / 2 : (h - total) / 2 + lh / 2
    const measure = s => { let x = 0; for (const ch of s) x += ctx.measureText(ch).width + t.spacing; return Math.max(0, x - t.spacing) }
    const fill = a.fill.type === "none" || a.fill.type === "image" ? rgba("@text", 1, pal) : fillStyle(ctx, a.fill, w, h, pal)
    const draw = (op) => lines.forEach((line, i) => {
        const lw = t.spacing ? measure(line) : ctx.measureText(line).width
        let x = t.align === "left" ? 0 : t.align === "right" ? w - lw : (w - lw) / 2
        const y = top + i * lh
        if (!t.spacing) { op(line, x, y); return }
        for (const ch of line) { op(ch, x, y); x += ctx.measureText(ch).width + t.spacing }
    })
    if (t.outline.enabled && t.outline.width > 0) {
        ctx.lineWidth = t.outline.width * 2; ctx.lineJoin = "round"; ctx.strokeStyle = rgba(t.outline.color, t.outline.opacity, pal)
        draw((s, x, y) => ctx.strokeText(s, x, y))
    }
    ctx.fillStyle = fill
    draw((s, x, y) => ctx.fillText(s, x, y))
}
