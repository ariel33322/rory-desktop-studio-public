.pragma library
.import "BarData.js" as D

// Rory Bar Studio · fase 4 · motor de comportamientos y animaciones (sin estado).
//
// Cualquier barra, contenedor, grupo, módulo, elemento interno o capa puede
// llevar `fx` (opcional: sin `fx` nada cambia ni consume). Aquí solo hay DATOS
// y funciones puras; el planificador y los estados en ejecución viven en
// BarFxEngine.qml / BarFxRun.qml y nunca se guardan en el catálogo.
//
//   fx.states       estados visuales con nombre (sobre el diseño = «normal»)
//   fx.transitions  animación según estado de origen → destino
//   fx.anims        animaciones con pistas y fotogramas clave (los efectos
//                   predefinidos crean pistas editables)
//   fx.audio        propiedades vinculadas al audio en vivo
//   fx.magnify      ampliación tipo dock de los elementos que contiene
//   fx.showIn       solo visible en ciertos estados del padre o de la barra
//   barra: fx.visibility, fx.zones (activación), fx.rules (CUANDO/SI/ENTONCES), fx.fps
//
// Nada se ejecuta como código: eventos, condiciones y acciones son de un
// vocabulario cerrado y se validan al cargar o importar.

const VERSION = 1
const limits = {states:24, anims:16, tracks:24, keys:64, transitions:32, audio:8, rules:64, conds:32, actions:8, zones:8,
    duration:60000, delay:30000, loops:1000, list:64, json:512 * 1024, depth:6}

// ---------------------------------------------------------------- utilidades
function copy(v) { return v === undefined ? undefined : JSON.parse(JSON.stringify(v)) }
function fail(m) { throw new Error(m) }
function clamp(v, lo, hi) { return Math.max(lo, Math.min(hi, v)) }
function isColor(v) { return typeof v === "string" && /^#[0-9a-f]{6}$/i.test(v) }
function num(v, lo, hi, what) { if (typeof v !== "number" || !Number.isFinite(v) || v < lo || v > hi) fail("Valor fuera de rango: " + what); return v }
function str(v, max, what) { if (typeof v !== "string" || v.length > max) fail("Texto inválido: " + what); return v }
function bool(v, what) { if (typeof v !== "boolean") fail("Ajuste inválido: " + what); return v }
function oneOf(v, list, what) { if (list.indexOf(v) < 0) fail("Opción inválida: " + what); return v }
function arr(v, max, what) { if (!Array.isArray(v) || v.length > max) fail("Lista inválida o demasiado larga: " + what); return v }
const idPattern = /^[a-z][a-z0-9_-]{0,31}$/
const refPattern = /^(?:self|@bar|[A-Za-z0-9_-]{1,80}(?:\/[A-Za-z0-9_@-]{1,80})?)$/
const signalPattern = /^[A-Za-z0-9 _.:-]{1,40}$/
const appPattern = /^[A-Za-z0-9._+ -]{1,120}$/
let counter = 0
function newId(prefix) { return prefix + "-" + Date.now().toString(36) + (counter++).toString(36) + Math.random().toString(36).slice(2, 5) }

// ---------------------------------------------------------------- propiedades animables
// Canales del vector visual. type: num (interpolable), color, disc (cambia de golpe).
// rel: cómo se combina una pista con el estado: add (suma), mul (multiplica), set (sustituye).
const channels = {
    dx:{type:"num", name:"Posición X (desplazamiento)", range:[-4000, 4000], rel:"add", unit:" px", rest:0},
    dy:{type:"num", name:"Posición Y (desplazamiento)", range:[-4000, 4000], rel:"add", unit:" px", rest:0},
    width:{type:"num", name:"Ancho", range:[1, 8192], rel:"set", unit:" px"},
    height:{type:"num", name:"Alto", range:[1, 8192], rel:"set", unit:" px"},
    scale:{type:"num", name:"Escala", range:[0, 20], rel:"mul", unit:"", rest:1, decimals:2},
    rotation:{type:"num", name:"Rotación", range:[-720, 720], rel:"add", unit:"°", rest:0},
    opacity:{type:"num", name:"Opacidad", range:[0, 1], rel:"mul", unit:"", rest:1, decimals:2},
    color:{type:"color", name:"Color de relleno", rel:"set"},
    strokeColor:{type:"color", name:"Color del contorno", rel:"set"},
    strokeWidth:{type:"num", name:"Grosor del contorno", range:[0, 40], rel:"set", unit:" px"},
    radius:{type:"num", name:"Radio de esquinas", range:[0, 400], rel:"set", unit:" px"},
    shadow:{type:"num", name:"Sombra (intensidad)", range:[0, 1], rel:"set", unit:"", decimals:2},
    neon:{type:"num", name:"Neón (intensidad)", range:[0, 1], rel:"set", unit:"", decimals:2},
    blur:{type:"num", name:"Desenfoque", range:[0, 64], rel:"set", unit:" px"},
    spacing:{type:"num", name:"Separación", range:[0, 200], rel:"set", unit:" px"},
    content:{type:"num", name:"Contenido visible (opacidad)", range:[0, 1], rel:"mul", unit:"", rest:1, decimals:2},
    reveal:{type:"num", name:"Revelado por recorte", range:[0, 1], rel:"mul", unit:"", rest:1, decimals:2},
    scroll:{type:"num", name:"Desplazamiento interno", range:[-2000, 2000], rel:"add", unit:" px", rest:0},
    shape:{type:"disc", name:"Forma", values:["rect", "ellipse", "polygon", "star", "triangle", "diamond"]},
    layout:{type:"disc", name:"Distribución", values:["row", "column", "manual", "horizontal", "vertical"]},
    cuts:{type:"disc", name:"Recortes activos", values:[true, false]}
}
const numericChannels = Object.keys(channels).filter(k => channels[k].type !== "disc")
const channelOrder = ["dx", "dy", "width", "height", "scale", "rotation", "opacity", "color", "strokeColor", "strokeWidth", "radius",
    "shadow", "neon", "blur", "spacing", "content", "reveal", "scroll", "shape", "layout", "cuts"]
// Canales que cambian el dibujo (apariencia) y no solo la transformación.
const lookChannels = ["color", "strokeColor", "strokeWidth", "radius", "shadow", "neon", "blur", "shape", "cuts"]
// Qué canales admite cada tipo de objeto.
function channelsFor(kind) {
    const all = channelOrder.slice()
    if (kind === "bar") return all.filter(k => k !== "layout")
    if (kind === "container" || kind === "group") return all.filter(k => k !== "reveal")
    if (kind === "widget") return all
    if (kind === "module" || kind === "text" || kind === "icon" || kind === "image" || kind === "spacer" || kind === "separator")
        return ["dx", "dy", "scale", "rotation", "opacity", "content", "reveal"]
    return all.filter(k => k !== "layout" && k !== "spacing")   // capas y elementos internos
}

// ---------------------------------------------------------------- curvas
const easings = ["linear", "in", "out", "in-out", "back-out", "elastic", "bounce", "spring", "bezier", "step"]
const easingNames = {linear:"Lineal", in:"Acelerar (ease-in)", out:"Frenar (ease-out)", "in-out":"Suave (ease-in-out)", "back-out":"Pasarse y volver",
    elastic:"Elástico", bounce:"Rebote", spring:"Resorte", bezier:"Bézier personalizada", step:"Por pasos (sin interpolar)"}
function easingDefaults() { return {type:"in-out", bezier:[.25, .1, .25, 1], stiffness:170, damping:18, steps:4} }
// Bézier cúbica (x1, y1, x2, y2) por Newton + bisección.
function bezier(x1, y1, x2, y2, t) {
    const cx = 3 * x1, bx = 3 * (x2 - x1) - cx, ax = 1 - cx - bx
    const cy = 3 * y1, by = 3 * (y2 - y1) - cy, ay = 1 - cy - by
    const sx = u => ((ax * u + bx) * u + cx) * u
    const dsx = u => (3 * ax * u + 2 * bx) * u + cx
    let u = t
    for (let i = 0; i < 6; i++) { const d = dsx(u); if (Math.abs(d) < 1e-6) break; const x = sx(u) - t; if (Math.abs(x) < 1e-5) break; u -= x / d }
    if (u < 0 || u > 1 || Math.abs(sx(u) - t) > 1e-3) {
        let lo = 0, hi = 1; u = t
        for (let i = 0; i < 24; i++) { const x = sx(u); if (Math.abs(x - t) < 1e-5) break; if (x < t) lo = u; else hi = u; u = (lo + hi) / 2 }
    }
    return ((ay * u + by) * u + cy) * u
}
function ease(e, t) {
    t = clamp(t, 0, 1)
    const type = typeof e === "string" ? e : e && e.type || "linear"
    switch (type) {
    case "linear": return t
    case "in": return t * t * t
    case "out": return 1 - Math.pow(1 - t, 3)
    case "in-out": return t < .5 ? 4 * t * t * t : 1 - Math.pow(-2 * t + 2, 3) / 2
    case "back-out": { const c1 = 1.70158, c3 = c1 + 1; return 1 + c3 * Math.pow(t - 1, 3) + c1 * Math.pow(t - 1, 2) }
    case "elastic": return t === 0 || t === 1 ? t : Math.pow(2, -10 * t) * Math.sin((t * 10 - .75) * (2 * Math.PI) / 3) + 1
    case "bounce": {
        const n = 7.5625, d = 2.75
        if (t < 1 / d) return n * t * t
        if (t < 2 / d) { t -= 1.5 / d; return n * t * t + .75 }
        if (t < 2.5 / d) { t -= 2.25 / d; return n * t * t + .9375 }
        t -= 2.625 / d; return n * t * t + .984375
    }
    case "spring": {   // oscilador amortiguado; el tiempo se ajusta para que se asiente al final
        const k = e && e.stiffness || 170, c = e && e.damping || 18
        const w0 = Math.sqrt(k), zeta = clamp(c / (2 * w0), .05, .98)
        const wd = w0 * Math.sqrt(1 - zeta * zeta)
        const settle = 4.6 / (zeta * w0)
        const s = t * settle
        if (t >= 1) return 1
        return 1 - Math.exp(-zeta * w0 * s) * (Math.cos(wd * s) + zeta * w0 / wd * Math.sin(wd * s))
    }
    case "bezier": { const b = e.bezier || [.25, .1, .25, 1]; return bezier(b[0], b[1], b[2], b[3], t) }
    case "step": { const n = Math.max(1, e && e.steps || 4); return Math.min(1, Math.floor(t * n) / (n - 1 || 1)) }
    default: return t
    }
}

// ---------------------------------------------------------------- colores e interpolación
function rgb(h) { return [parseInt(h.slice(1, 3), 16), parseInt(h.slice(3, 5), 16), parseInt(h.slice(5, 7), 16)] }
function hexOf(c) { return "#" + c.map(x => { const s = clamp(Math.round(x), 0, 255).toString(16); return s.length < 2 ? "0" + s : s }).join("") }
function mixColor(a, b, t) {
    if (!isColor(a)) return isColor(b) && t >= .5 ? b : a
    if (!isColor(b)) return a
    const x = rgb(a), y = rgb(b)
    return hexOf([0, 1, 2].map(i => x[i] + (y[i] - x[i]) * t))
}
function lerp(ch, a, b, t) {
    const c = channels[ch]
    if (!c || c.type === "disc") return t < .5 ? a : b
    if (c.type === "color") return mixColor(a, b, t)
    if (a === null || a === undefined) return b
    if (b === null || b === undefined) return a
    return a + (b - a) * t
}

// ---------------------------------------------------------------- estados
// Ejemplos para crear estados (todos editables; «normal» es el diseño).
const stateExamples = [
    {id:"compact", name:"Compacto", props:{scale:.9}},
    {id:"expanded", name:"Expandido", props:{scale:1.08}},
    {id:"hidden", name:"Oculto", props:{opacity:0, scale:.92}},
    {id:"active", name:"Activo", props:{neon:.8}},
    {id:"inactive", name:"Inactivo", props:{opacity:.55}},
    {id:"hover", name:"Hover (puntero encima)", props:{scale:1.06}},
    {id:"pressed", name:"Presionado", props:{scale:.94}},
    {id:"selected", name:"Seleccionado", props:{strokeWidth:2, strokeColor:"#ff9bbf"}},
    {id:"playing", name:"Reproduciendo", props:{neon:.6}},
    {id:"pending", name:"Notificación pendiente", props:{color:"#e94978"}},
    {id:"alert", name:"Alerta", props:{color:"#d83a4a", neon:1}},
    {id:"custom", name:"Personalizado", props:{}}
]
function stateDefaults(id, name) { return {id:id || newId("st").slice(0, 24), name:name || "Estado", props:{}, hide:[]} }
function stateName(fx, id) {
    if (!id || id === "normal") return "Normal"
    const s = fx && fx.states ? fx.states.find(x => x.id === id) : null
    return s ? s.name : id
}

// ---------------------------------------------------------------- efectos predefinidos → pistas
const presets = [
    {id:"slide", name:"Deslizamiento", params:{distance:40, side:"bottom"}},
    {id:"fade", name:"Aparición gradual", params:{}},
    {id:"fade-out", name:"Desaparición gradual", params:{}},
    {id:"scale", name:"Escalado", params:{from:.6}},
    {id:"expand", name:"Expansión", params:{amount:1.25}},
    {id:"contract", name:"Contracción", params:{amount:.8}},
    {id:"rotate", name:"Rotación", params:{turns:1}},
    {id:"bounce", name:"Rebote", params:{height:12}},
    {id:"pulse", name:"Pulso", params:{amount:1.12}},
    {id:"color", name:"Cambio de color", params:{from:"#e94978", to:"#5a8cff"}},
    {id:"stroke", name:"Cambio de contorno", params:{from:0, to:3, color:"#ff9bbf"}},
    {id:"radius", name:"Cambio de radio de esquinas", params:{from:0, to:22}},
    {id:"shadow", name:"Cambio de sombra", params:{from:0, to:1}},
    {id:"neon", name:"Intensidad del neón", params:{from:0, to:1}},
    {id:"reveal", name:"Revelado mediante recorte", params:{}},
    {id:"scroll", name:"Desplazamiento de elementos internos", params:{distance:60}},
    {id:"shake", name:"Sacudida", params:{distance:6}},
    {id:"empty", name:"Vacía (fotogramas propios)", params:{}}
]
function key(t, v, e) { return {t:t, v:v, ease:e || "in-out"} }
function track(prop, keys) { return {prop:prop, keys:keys} }
function presetTracks(id, p) {
    p = p || {}
    switch (id) {
    case "slide": {
        const d = p.distance || 40, side = p.side || "bottom"
        const prop = side === "left" || side === "right" ? "dx" : "dy"
        const sign = side === "bottom" || side === "right" ? 1 : -1
        return [track(prop, [key(0, d * sign, "out"), key(1, 0)]), track("opacity", [key(0, 0, "out"), key(.6, 1), key(1, 1)])]
    }
    case "fade": return [track("opacity", [key(0, 0), key(1, 1)])]
    case "fade-out": return [track("opacity", [key(0, 1), key(1, 0)])]
    case "scale": return [track("scale", [key(0, p.from === undefined ? .6 : p.from, "back-out"), key(1, 1)]), track("opacity", [key(0, 0), key(.4, 1), key(1, 1)])]
    case "expand": return [track("scale", [key(0, 1, "out"), key(1, p.amount || 1.25)])]
    case "contract": return [track("scale", [key(0, 1, "out"), key(1, p.amount || .8)])]
    case "rotate": return [track("rotation", [key(0, 0, "linear"), key(1, 360 * (p.turns || 1))])]
    case "bounce": { const h = p.height || 12; return [track("dy", [key(0, 0, "out"), key(.3, -h, "in"), key(.55, 0, "out"), key(.72, -h * .4, "in"), key(.86, 0, "out"), key(.94, -h * .12, "in"), key(1, 0)])] }
    case "pulse": return [track("scale", [key(0, 1), key(.5, p.amount || 1.12), key(1, 1)])]
    case "color": return [track("color", [key(0, p.from || "#e94978"), key(1, p.to || "#5a8cff")])]
    case "stroke": return [track("strokeWidth", [key(0, p.from || 0), key(1, p.to === undefined ? 3 : p.to)]), track("strokeColor", [key(0, p.color || "#ff9bbf"), key(1, p.color || "#ff9bbf")])]
    case "radius": return [track("radius", [key(0, p.from || 0), key(1, p.to === undefined ? 22 : p.to)])]
    case "shadow": return [track("shadow", [key(0, p.from || 0), key(1, p.to === undefined ? 1 : p.to)])]
    case "neon": return [track("neon", [key(0, p.from || 0), key(1, p.to === undefined ? 1 : p.to)])]
    case "reveal": return [track("reveal", [key(0, 0, "out"), key(1, 1)])]
    case "scroll": return [track("scroll", [key(0, 0, "linear"), key(1, -(p.distance || 60))])]
    case "shake": { const d = p.distance || 6; return [track("dx", [key(0, 0, "linear"), key(.15, -d, "linear"), key(.35, d, "linear"), key(.55, -d * .6, "linear"), key(.75, d * .4, "linear"), key(1, 0)])] }
    default: return []
    }
}
function animDefaults(preset, name) {
    const p = presets.find(x => x.id === preset) || presets[presets.length - 1]
    return {id:newId("an").slice(0, 24), name:name || p.name, preset:p.id, duration:preset === "rotate" ? 1200 : preset === "pulse" ? 900 : 400, delay:0,
        speed:1, direction:"normal", easing:Object.assign(easingDefaults(), {type:"linear"}), loops:1, infinite:preset === "rotate" || preset === "pulse", fill:"none",
        autoplay:"none", stagger:0, tracks:presetTracks(p.id, p.params)}
}
const directions = ["normal", "reverse", "alternate", "alternate-reverse"]
const directionNames = {normal:"Normal", reverse:"Inversa", alternate:"Alternar (ida y vuelta)", "alternate-reverse":"Alternar empezando por la vuelta"}
const fills = ["none", "forwards", "backwards", "both"]
const fillNames = {none:"Volver al estado", forwards:"Mantener el final", backwards:"Aplicar el inicio durante el retraso", both:"Inicio en el retraso y mantener el final"}
const autoplays = ["none", "load", "loop-visible"]
const autoplayNames = {none:"Solo cuando la inicie una regla o transición", load:"Al aparecer (una vez)", "loop-visible":"Mientras se ve (se suspende oculta)"}

// Valor de una pista en la fracción u (0–1) de la animación.
function sampleTrack(tr, u) {
    const k = tr.keys
    if (!k.length) return undefined
    if (u <= k[0].t) return k[0].v
    if (u >= k[k.length - 1].t) return k[k.length - 1].v
    for (let i = 0; i < k.length - 1; i++) {
        const a = k[i], b = k[i + 1]
        if (u >= a.t && u <= b.t) {
            const span = b.t - a.t
            const local = span <= 0 ? 1 : (u - a.t) / span
            return lerp(tr.prop, a.v, b.v, ease(a.ease, local))
        }
    }
    return k[k.length - 1].v
}
// Estado de reproducción de una animación t ms después de empezar.
// Devuelve {u (0–1 dentro de la pasada), done, values} o null si no aplica nada.
function progress(anim, t) {
    const speed = Math.max(.05, anim.speed || 1)
    const local = t * speed - anim.delay
    const dur = Math.max(1, anim.duration)
    if (local < 0) {
        if (anim.fill === "backwards" || anim.fill === "both") return {u:startU(anim), done:false, waiting:true}
        return {u:-1, done:false, waiting:true}
    }
    const loops = anim.infinite ? Infinity : Math.max(1, anim.loops)
    const pass = Math.floor(local / dur)
    if (pass >= loops) {
        const lastPass = loops - 1
        const end = passU(anim, lastPass, 1)
        return {u:anim.fill === "forwards" || anim.fill === "both" ? end : -1, done:true, waiting:false}
    }
    const frac = (local - pass * dur) / dur
    return {u:passU(anim, pass, ease(anim.easing, frac)), done:false, waiting:false}
}
function passU(anim, pass, f) {
    const d = anim.direction
    const back = d === "reverse" || (d === "alternate" && pass % 2 === 1) || (d === "alternate-reverse" && pass % 2 === 0)
    return back ? 1 - f : f
}
function startU(anim) { return anim.direction === "reverse" || anim.direction === "alternate-reverse" ? 1 : 0 }
function sampleAnim(anim, u) {
    const out = {}
    if (u < 0) return out
    for (const tr of anim.tracks) { const v = sampleTrack(tr, u); if (v !== undefined) out[tr.prop] = v }
    return out
}
// Duración total (ms, Infinity si se repite sin fin).
function totalTime(anim) { return anim.infinite ? Infinity : (anim.delay + anim.duration * Math.max(1, anim.loops)) / Math.max(.05, anim.speed) }

// ---------------------------------------------------------------- transiciones
function transitionDefaults(from, to) {
    return {id:newId("tr").slice(0, 24), from:from || "*", to:to || "*", duration:240, delay:0, easing:easingDefaults(), anim:"", stagger:0, order:"together", reverse:"auto"}
}
const orders = ["together", "content-first", "content-last"]
const orderNames = {together:"A la vez", "content-first":"Primero el contenido, después el tamaño", "content-last":"Primero el tamaño, después el contenido"}
// Transición para ir de `from` a `to`: exacta, la inversa reutilizada, comodines o la predeterminada.
function findTransition(fx, from, to) {
    const list = fx && fx.transitions || []
    const exact = list.find(t => t.from === from && t.to === to)
    if (exact) return {t:exact, reversed:false}
    const back = list.find(t => t.from === to && t.to === from && t.reverse === "auto")
    if (back) return {t:back, reversed:true}
    const wild = list.find(t => (t.from === from || t.from === "*") && (t.to === to || t.to === "*"))
    if (wild) return {t:wild, reversed:false}
    return {t:transitionDefaults(from, to), reversed:false, implicit:true}
}

// ---------------------------------------------------------------- audio
const bands = ["all", "bass", "low-mid", "mid", "treble"]
const bandNames = {all:"Todo el espectro", bass:"Graves", "low-mid":"Medios graves", mid:"Medios", treble:"Agudos"}
function audioDefaults(prop) { return {prop:prop || "scale", band:"bass", sensitivity:1, smoothing:.6, min:prop === "opacity" ? .4 : prop === "scale" ? 1 : 0, max:prop === "opacity" ? 1 : prop === "scale" ? 1.25 : prop === "rotation" ? 20 : prop === "color" ? 1 : 1, color:"#e94978", color2:"#ffd0e0"} }
// Nivel 0–1 de una banda del espectro (valores del visualizador existente, ~0–1000).
function bandLevel(spectrum, band) {
    const n = spectrum ? spectrum.length : 0
    if (!n) return 0
    const r = band === "bass" ? [0, .15] : band === "low-mid" ? [.15, .35] : band === "mid" ? [.35, .65] : band === "treble" ? [.65, 1] : [0, 1]
    const a = Math.floor(r[0] * n), b = Math.max(a + 1, Math.ceil(r[1] * n))
    let s = 0
    for (let i = a; i < b && i < n; i++) s += spectrum[i] || 0
    return clamp(s / (b - a) / 600, 0, 1)
}
function audioValue(binding, level) {
    const l = clamp(level * binding.sensitivity, 0, 1)
    if (binding.prop === "color") return mixColor(binding.color, binding.color2, l)
    return binding.min + (binding.max - binding.min) * l
}

// ---------------------------------------------------------------- ampliación tipo dock
const magnifyModes = ["neighbors", "single", "lift", "push", "lift-scale"]
const magnifyModeNames = {neighbors:"Ampliar progresivamente los cercanos", single:"Ampliar solo el elemento señalado", lift:"Elevar el elemento",
    push:"Ampliar y desplazar los vecinos", "lift-scale":"Elevar y ampliar"}
const curves = ["cosine", "gaussian", "linear"]
const curveNames = {cosine:"Coseno (suave)", gaussian:"Campana", linear:"Lineal"}
function magnifyDefaults() {
    return {enabled:false, max:1.7, radius:120, count:3, curve:"cosine", response:14, mode:"push", lift:8, direction:"auto", anchor:"edge", background:true, collective:false}
}
// Factor (0–1) de influencia de un elemento a distancia d (en px) del puntero.
function influence(m, d, rank) {
    if (m.mode === "single") return rank === 0 ? 1 : 0
    if (rank > m.count) return 0
    const x = Math.abs(d) / Math.max(1, m.radius)
    if (x >= 1) return 0
    if (m.curve === "linear") return 1 - x
    if (m.curve === "gaussian") return Math.exp(-x * x * 4.5)
    return (Math.cos(x * Math.PI) + 1) / 2
}
// Escalas y desplazamientos de una fila de elementos (centros y tamaños BASE,
// sin ampliar: el puntero se compara siempre con la disposición base, así que el
// elemento señalado no cambia mientras crecen los demás).
function magnifyRow(m, centers, sizes, pointer) {
    const n = centers.length, scale = [], shift = [], lift = []
    if (pointer === null || pointer === undefined || !n) { for (let i = 0; i < n; i++) { scale.push(1); shift.push(0); lift.push(0) } return {scale:scale, shift:shift, lift:lift, extra:0} }
    let nearest = 0
    for (let i = 1; i < n; i++) if (Math.abs(centers[i] - pointer) < Math.abs(centers[nearest] - pointer)) nearest = i
    const grow = m.mode === "lift" ? 0 : m.max - 1
    for (let i = 0; i < n; i++) {
        const f = influence(m, centers[i] - pointer, Math.abs(i - nearest))
        scale.push(1 + grow * f)
        lift.push(m.mode === "lift" || m.mode === "lift-scale" ? m.lift * f : 0)
    }
    // Disposición ampliada continua: el punto bajo el puntero queda fijo (sin
    // saltos al cruzar el centro de un elemento) y los vecinos se apartan.
    const starts = centers.map((c, i) => c - sizes[i] / 2)
    const push = m.mode === "push" || m.mode === "neighbors" || m.mode === "lift-scale"
    const S = [starts[0]]
    for (let i = 1; i < n; i++) S.push(S[i - 1] + sizes[i - 1] * (push ? scale[i - 1] : 1) + (starts[i] - starts[i - 1] - sizes[i - 1]))
    let P = pointer
    if (pointer < starts[0]) P = S[0] - (starts[0] - pointer)
    else {
        for (let i = 0; i < n; i++) {
            const end = starts[i] + sizes[i], next = i + 1 < n ? starts[i + 1] : Infinity
            const k = push ? scale[i] : 1
            if (pointer <= end) { P = S[i] + (pointer - starts[i]) * k; break }
            if (pointer < next) { P = S[i] + sizes[i] * k + (pointer - end); break }
        }
    }
    const o = pointer - P
    let total = 0
    for (let i = 0; i < n; i++) {
        const k = push ? scale[i] : 1
        shift.push(push ? S[i] + o + sizes[i] * k / 2 - centers[i] : 0)
        total += sizes[i] * (scale[i] - 1)
    }
    return {scale:scale, shift:shift, lift:lift, extra:total}
}

// ---------------------------------------------------------------- visibilidad y zonas
const visibilityModes = ["always", "autohide", "proximity", "hover", "click", "smart", "desktop", "apps", "workspaces", "monitors", "events", "manual", "rules"]
const visibilityNames = {always:"Siempre visible", autohide:"Ocultación automática (aparece desde una zona)", proximity:"Mostrar al acercar el puntero",
    hover:"Mostrar mediante hover sobre su sitio", click:"Mostrar mediante clic en una zona", smart:"Ocultación inteligente (según las ventanas)",
    desktop:"Visible solo en el escritorio (sin ventanas)", apps:"Visible cuando está activa una aplicación", workspaces:"Visible en ciertos espacios de trabajo",
    monitors:"Visible en ciertos monitores", events:"Visible solo durante eventos (reglas)", manual:"Visibilidad manual (acciones y señales)",
    rules:"Visible según condiciones propias"}
const hideAnims = ["slide-fade", "slide", "fade", "scale", "none"]
const hideAnimNames = {"slide-fade":"Deslizar y desvanecer", slide:"Deslizar hacia el borde", fade:"Desvanecer", scale:"Encoger", none:"Sin animación"}
const exceptionModes = ["ignore", "hide", "show"]
const exceptionNames = {ignore:"Sin efecto", hide:"Ocultar la barra", show:"Mostrar la barra"}
function visibilityDefaults() {
    return {mode:"always", apps:[], workspaces:[], monitors:[], rule:groupDefaults(), initial:true, showDelay:0, hideDelay:600, minVisible:800,
        keepSpace:true, anim:{kind:"slide-fade", duration:260, easing:easingDefaults()},
        smart:{scope:"any", floating:true, tolerance:2, emptyShow:true, keepApps:[], delay:250},
        exceptions:{apps:[], fullscreen:"ignore", maximized:"ignore", floating:"ignore"}}
}
const zoneKinds = ["edge", "corner", "rect", "circle", "custom", "proximity", "bar"]
const zoneNames = {edge:"Borde de la pantalla", corner:"Esquina", rect:"Región rectangular", circle:"Región circular", custom:"Región por puntos",
    proximity:"Cerca de la barra (distancia)", bar:"Desde otra barra (puntero encima de ella)"}
const corners = ["top-left", "top-right", "bottom-left", "bottom-right"]
function zoneDefaults(kind, edge) {
    return {id:newId("z").slice(0, 24), kind:kind || "edge", edge:edge || "bottom", corner:"bottom-left", x:0, y:0, width:120, height:60, size:2, length:0,
        offset:0, points:[[0, 0], [80, 0], [40, 60]], distance:40, dwell:150, activation:"hover", sensitivity:0, bar:""}
}

// ---------------------------------------------------------------- eventos, condiciones y acciones
// kind: point (sucede una vez) o continuous (valor que cambia: con «solo al
// cumplirse» la regla se dispara al pasar la condición de falsa a verdadera).
const events = [
    {id:"pointer.enter", group:"Puntero", name:"Entrada del puntero", kind:"point", source:true},
    {id:"pointer.leave", group:"Puntero", name:"Salida del puntero", kind:"point", source:true},
    {id:"pointer.dwell", group:"Puntero", name:"Permanencia del puntero", kind:"point", source:true, ms:true},
    {id:"pointer.click", group:"Puntero", name:"Clic izquierdo", kind:"point", source:true, explicit:true},
    {id:"pointer.right", group:"Puntero", name:"Clic derecho", kind:"point", source:true, explicit:true},
    {id:"pointer.middle", group:"Puntero", name:"Clic central", kind:"point", source:true, explicit:true},
    {id:"pointer.double", group:"Puntero", name:"Doble clic", kind:"point", source:true, explicit:true},
    {id:"pointer.wheel", group:"Puntero", name:"Rueda", kind:"point", source:true, explicit:true},
    {id:"pointer.press", group:"Puntero", name:"Presionar", kind:"point", source:true, explicit:true},
    {id:"pointer.release", group:"Puntero", name:"Soltar", kind:"point", source:true, explicit:true},
    {id:"desktop.workspace", group:"Escritorio", name:"Cambio de espacio de trabajo", kind:"point"},
    {id:"desktop.window", group:"Escritorio", name:"Cambio de ventana activa", kind:"point"},
    {id:"desktop.open", group:"Escritorio", name:"Apertura de una aplicación", kind:"point"},
    {id:"desktop.close", group:"Escritorio", name:"Cierre de una aplicación", kind:"point"},
    {id:"desktop.monitor", group:"Escritorio", name:"Cambio de monitor enfocado", kind:"point"},
    {id:"desktop.fullscreen-on", group:"Escritorio", name:"Entrada en pantalla completa", kind:"point"},
    {id:"desktop.fullscreen-off", group:"Escritorio", name:"Salida de pantalla completa", kind:"point"},
    {id:"system.volume", group:"Sistema", name:"Cambio de volumen", kind:"continuous", watch:["audio.volume", "audio.muted"]},
    {id:"system.brightness", group:"Sistema", name:"Cambio de brillo", kind:"continuous", watch:["brightness.percent"]},
    {id:"system.plugged", group:"Sistema", name:"Conexión de la alimentación", kind:"point", watch:["battery.charging"]},
    {id:"system.unplugged", group:"Sistema", name:"Desconexión de la alimentación", kind:"point", watch:["battery.charging"]},
    {id:"system.battery", group:"Sistema", name:"Nivel de batería", kind:"continuous", watch:["battery.percent"]},
    {id:"system.network", group:"Sistema", name:"Cambio de conexión de red", kind:"point", watch:["network.connected", "network.kind"]},
    {id:"system.bt-on", group:"Sistema", name:"Conexión Bluetooth", kind:"point", watch:["bluetooth.connected"]},
    {id:"system.bt-off", group:"Sistema", name:"Desconexión Bluetooth", kind:"point", watch:["bluetooth.connected"]},
    {id:"system.sensor", group:"Sistema", name:"Cambio de un sensor o dato", kind:"continuous", key:true},
    {id:"system.output", group:"Sistema", name:"Cambio de salida de audio (auriculares…)", kind:"point", watch:["audio.device"]},
    {id:"media.play", group:"Multimedia", name:"Inicio de la reproducción", kind:"point", watch:["media.playing"]},
    {id:"media.pause", group:"Multimedia", name:"Pausa", kind:"point", watch:["media.playing"]},
    {id:"media.track", group:"Multimedia", name:"Cambio de canción", kind:"point", watch:["media.title"]},
    {id:"media.end", group:"Multimedia", name:"Fin de la reproducción", kind:"point", watch:["media.present"]},
    {id:"notif.new", group:"Rory y notificaciones", name:"Nueva notificación", kind:"point", watch:["notifications.count"]},
    {id:"notif.count", group:"Rory y notificaciones", name:"Cambio del contador de notificaciones", kind:"continuous", watch:["notifications.count"]},
    {id:"rory.pending", group:"Rory y notificaciones", name:"Mensaje pendiente de Rory", kind:"point", watch:["rory.unread"]},
    {id:"rory.state", group:"Rory y notificaciones", name:"Cambio del estado de Rory", kind:"point", watch:["rory.emotion"]},
    {id:"internal.state", group:"Internos", name:"Cambio de estado", kind:"point", source:true, state:true},
    {id:"internal.anim-start", group:"Internos", name:"Inicio de una animación", kind:"point", source:true},
    {id:"internal.anim-end", group:"Internos", name:"Final de una animación", kind:"point", source:true},
    {id:"internal.timer", group:"Internos", name:"Temporizador", kind:"point", ms:true},
    {id:"internal.load", group:"Internos", name:"Al cargar la barra", kind:"point"},
    {id:"internal.signal", group:"Internos", name:"Señal de otra barra o módulo", kind:"point", signal:true},
    {id:"internal.manual", group:"Internos", name:"Acción manual (botón «Probar»)", kind:"point", explicit:true},
    {id:"internal.visible", group:"Internos", name:"La barra aparece", kind:"point"},
    {id:"internal.hidden", group:"Internos", name:"La barra se oculta", kind:"point"},
    {id:"menu.open", group:"Menús", name:"Se abre un menú", kind:"point", source:true},
    {id:"menu.close", group:"Menús", name:"Se cierra un menú", kind:"point", source:true},
    {id:"menu.item", group:"Menús", name:"Se activa un elemento de una lista del menú", kind:"point", source:true}
]
const eventIds = events.map(e => e.id)
function eventOf(id) { return events.find(e => e.id === id) || null }
// Fuentes de datos (BarDataHub) que necesita un evento.
function eventSources(ev) {
    const e = eventOf(ev.event)
    if (!e) return []
    const keys = (e.watch || []).concat(e.key && ev.key ? [ev.key] : [])
    return keys.map(k => k.split(".")[0])
}
const condTypes = ["data", "state", "visible", "app", "workspace", "monitor", "fullscreen", "windows", "group"]
const condNames = {data:"Dato de un módulo", state:"Estado de un elemento", visible:"Una barra está visible", app:"Aplicación activa", workspace:"Espacio de trabajo activo",
    monitor:"Monitor enfocado", fullscreen:"Hay una ventana en pantalla completa", windows:"Hay ventanas en el espacio activo", group:"Grupo de condiciones"}
function condDefaults(type) {
    switch (type) {
    case "data": return {type:"data", not:false, key:"battery.percent", op:"lt", value:"15"}
    case "state": return {type:"state", not:false, target:"@bar", state:"normal"}
    case "visible": return {type:"visible", not:false, target:"@bar"}
    case "app": return {type:"app", not:false, value:""}
    case "workspace": return {type:"workspace", not:false, value:1}
    case "monitor": return {type:"monitor", not:false, value:""}
    case "fullscreen": return {type:"fullscreen", not:false}
    case "windows": return {type:"windows", not:false}
    default: return groupDefaults()
    }
}
function groupDefaults() { return {type:"group", op:"all", not:false, items:[]} }
const actionKinds = ["state.set", "state.toggle", "state.clear", "expand", "collapse", "bar.show", "bar.hide", "bar.toggle", "anim.play", "anim.stop", "signal.emit", "action",
    "menu.open", "menu.close", "menu.toggle"]
const actionNames = {"state.set":"Cambiar el estado", "state.toggle":"Alternar entre dos estados", "state.clear":"Cancelar los comportamientos automáticos",
    expand:"Expandir", collapse:"Contraer", "bar.show":"Mostrar una barra", "bar.hide":"Ocultar una barra", "bar.toggle":"Alternar la visibilidad de una barra",
    "anim.play":"Iniciar una animación", "anim.stop":"Detener una animación", "signal.emit":"Emitir una señal con nombre", action:"Acción de módulo (menús, multimedia, espacios)",
    "menu.open":"Abrir un menú personalizado", "menu.close":"Cerrar un menú personalizado", "menu.toggle":"Abrir o cerrar un menú personalizado"}
const onEnds = ["restore", "keep", "default"]
const onEndNames = {restore:"Restaurar el estado anterior", keep:"Mantener el estado actual", default:"Volver al estado predeterminado"}
function actionDefaults(kind) {
    return {do:kind || "state.set", target:"@bar", state:"expanded", state2:"normal", duration:0, onEnd:"restore", anim:"", name:"", arg:"", manual:false}
}
// Acciones de la fase 3 que una regla puede lanzar sola. Nunca sesión ni energía,
// ni abrir aplicaciones o cambiar Wi-Fi/Bluetooth: esas necesitan un clic real.
const ruleSafeActions = ["menu:audio", "menu:network", "menu:bluetooth", "menu:battery", "menu:notifications", "menu:rory", "menu:calendar", "menu:launcher",
    "media:toggle", "media:next", "media:prev", "workspace:next", "workspace:prev", "workspace:go", "menu:open", "menu:toggle", "menu:close", "menu:close-all"]
const explicitOnlyActions = ["session:lock", "session:suspend", "session:logout", "session:reboot", "session:poweroff"]
function ruleDefaults(name) {
    return {id:newId("r").slice(0, 24), name:name || "Regla", enabled:true, when:{event:"pointer.click", source:"@bar", key:"", name:"", ms:1000, state:""},
        if:groupDefaults(), then:[actionDefaults("state.toggle")], delay:0, priority:40, cooldown:0, edge:true, cancel:{event:"", source:"", name:""}}
}
function showInDefaults() { return {scope:"bar", states:[]} }

// ---------------------------------------------------------------- fx completo
function fxDefaults(isBar) {
    const f = {v:VERSION, inherit:true, initial:"normal", states:[], transitions:[], anims:[], audio:[], magnify:magnifyDefaults(), showIn:showInDefaults(),
        pointer:{hover:true, pressed:true, hoverPriority:30, pressedPriority:35}}
    if (isBar) Object.assign(f, {visibility:visibilityDefaults(), zones:[], rules:[], fps:30, anchorX:"auto", anchorY:"auto"})
    return f
}
function has(node) { return !!(node && node.fx) }
// ¿Hace algo? (un fx vacío no crea motor en ejecución).
function active(fx) {
    if (!fx) return false
    return fx.states.length > 0 || fx.anims.some(a => a.autoplay !== "none") || fx.audio.length > 0 || fx.magnify.enabled || fx.showIn.states.length > 0
        || (fx.rules && fx.rules.some(r => r.enabled)) || (fx.visibility && fx.visibility.mode !== "always") || fx.inherit && false
}

// ---------------------------------------------------------------- validación
function checkEasing(e, what) {
    if (!e || typeof e !== "object") fail("Curva inválida: " + what)
    fillIn(e, easingDefaults())
    oneOf(e.type, easings, what)
    arr(e.bezier, 4, what); if (e.bezier.length !== 4) fail("Bézier inválida")
    num(e.bezier[0], 0, 1, "bézier"); num(e.bezier[1], -2, 3, "bézier"); num(e.bezier[2], 0, 1, "bézier"); num(e.bezier[3], -2, 3, "bézier")
    num(e.stiffness, 10, 1000, "rigidez"); num(e.damping, 1, 100, "amortiguación"); num(e.steps, 1, 60, "pasos")
    only(e, easingDefaults(), "la curva")
}
function fillIn(o, d) {
    for (const k in d) {
        if (o[k] === undefined) o[k] = copy(d[k])
        else if (d[k] && typeof d[k] === "object" && !Array.isArray(d[k]) && o[k] && typeof o[k] === "object" && !Array.isArray(o[k])) fillIn(o[k], d[k])
    }
    return o
}
function only(o, d, what) { for (const k in o) if (!(k in d)) fail("Propiedad desconocida en " + what + ": " + k) }
function checkValue(prop, v) {
    const c = channels[prop]
    if (!c) fail("Propiedad no animable: " + prop)
    if (c.type === "num") num(v, c.range[0], c.range[1], c.name)
    else if (c.type === "color") { if (!isColor(v)) fail("Color inválido: " + c.name) }
    else if (c.values.indexOf(v) < 0) fail("Valor inválido: " + c.name)
}
function checkProps(props) {
    if (!props || typeof props !== "object" || Array.isArray(props)) fail("Propiedades de estado inválidas")
    for (const k in props) checkValue(k, props[k])
}
function checkState(s, ids) {
    if (!s || typeof s !== "object") fail("Estado inválido")
    fillIn(s, stateDefaults("x", "x"))
    if (!idPattern.test(s.id) || s.id === "normal" || ids.has(s.id)) fail("Identificador de estado inválido o repetido: " + s.id)
    ids.add(s.id)
    str(s.name, 60, "nombre del estado"); if (!s.name.trim()) fail("Nombre de estado vacío")
    checkProps(s.props)
    arr(s.hide, limits.list, "capas ocultas"); for (const h of s.hide) str(h, 80, "capa oculta")
    only(s, stateDefaults("x", "x"), "el estado")
}
function stateRef(v, ids, what) { if (v !== "*" && v !== "normal" && !ids.has(v)) fail("Estado desconocido en " + what + ": " + v) }
function checkAnim(a, ids) {
    if (!a || typeof a !== "object") fail("Animación inválida")
    fillIn(a, animDefaults("empty"))
    if (typeof a.id !== "string" || !/^[a-z][a-z0-9_-]{0,31}$/.test(a.id) || ids.has(a.id)) fail("Identificador de animación inválido o repetido")
    ids.add(a.id)
    str(a.name, 60, "nombre de la animación"); if (!a.name.trim()) fail("Nombre de animación vacío")
    oneOf(a.preset, presets.map(p => p.id), "efecto")
    num(a.duration, 16, limits.duration, "duración"); num(a.delay, 0, limits.delay, "retraso"); num(a.speed, .05, 10, "velocidad")
    oneOf(a.direction, directions, "dirección"); checkEasing(a.easing, "animación")
    num(a.loops, 1, limits.loops, "repeticiones"); bool(a.infinite, "repetición infinita"); oneOf(a.fill, fills, "al finalizar")
    oneOf(a.autoplay, autoplays, "inicio"); num(a.stagger, 0, 2000, "escalonado")
    arr(a.tracks, limits.tracks, "pistas")
    const props = new Set()
    for (const t of a.tracks) {
        if (!t || typeof t !== "object") fail("Pista inválida")
        only(t, {prop:1, keys:1}, "la pista")
        if (!channels[t.prop] || props.has(t.prop)) fail("Pista inválida o repetida: " + t.prop)
        props.add(t.prop)
        arr(t.keys, limits.keys, "fotogramas clave")
        let last = -1
        for (const k of t.keys) {
            if (!k || typeof k !== "object") fail("Fotograma inválido")
            fillIn(k, {t:0, v:0, ease:"in-out"})
            only(k, {t:0, v:0, ease:""}, "el fotograma")
            num(k.t, 0, 1, "instante"); if (k.t < last) fail("Fotogramas desordenados"); last = k.t
            checkValue(t.prop, k.v)
            oneOf(k.ease, easings.filter(e => e !== "bezier" && e !== "spring"), "interpolación")
        }
    }
    only(a, animDefaults("empty"), "la animación")
}
function checkTransition(t, stateIds, animIds) {
    if (!t || typeof t !== "object") fail("Transición inválida")
    fillIn(t, transitionDefaults())
    str(t.id, 32, "transición"); stateRef(t.from, stateIds, "transición"); stateRef(t.to, stateIds, "transición")
    num(t.duration, 0, limits.duration, "duración"); num(t.delay, 0, limits.delay, "retraso"); checkEasing(t.easing, "transición")
    if (t.anim !== "" && !animIds.has(t.anim)) fail("Animación desconocida en una transición")
    num(t.stagger, 0, 2000, "escalonado"); oneOf(t.order, orders, "orden"); oneOf(t.reverse, ["auto", "own"], "inversa")
    only(t, transitionDefaults(), "la transición")
}
function checkAudio(b) {
    if (!b || typeof b !== "object") fail("Vínculo de audio inválido")
    fillIn(b, audioDefaults(b.prop))
    if (["scale", "opacity", "neon", "color", "dx", "dy", "rotation", "radius", "strokeWidth", "blur", "shadow", "content"].indexOf(b.prop) < 0) fail("Propiedad de audio inválida")
    oneOf(b.band, bands, "banda"); num(b.sensitivity, .1, 10, "sensibilidad"); num(b.smoothing, 0, .99, "suavizado")
    if (b.prop !== "color") { checkValue(b.prop, b.min); checkValue(b.prop, b.max) } else { num(b.min, 0, 1, "mínimo"); num(b.max, 0, 1, "máximo") }
    if (!isColor(b.color) || !isColor(b.color2)) fail("Color de audio inválido")
    only(b, audioDefaults(), "el vínculo de audio")
}
function checkMagnify(m) {
    if (!m || typeof m !== "object") fail("Ampliación inválida")
    fillIn(m, magnifyDefaults())
    bool(m.enabled, "ampliación"); num(m.max, 1, 4, "tamaño máximo"); num(m.radius, 10, 800, "radio de influencia"); num(m.count, 0, 12, "elementos afectados")
    oneOf(m.curve, curves, "curva"); num(m.response, 1, 60, "velocidad de respuesta"); oneOf(m.mode, magnifyModes, "modo")
    num(m.lift, 0, 80, "elevación"); oneOf(m.direction, ["auto", "up", "down", "left", "right"], "dirección"); oneOf(m.anchor, ["edge", "center"], "anclaje")
    bool(m.background, "adaptar el fondo"); bool(m.collective, "ampliación colectiva")
    only(m, magnifyDefaults(), "la ampliación")
}
function checkGroup(g, depth, count) {
    if (!g || typeof g !== "object" || g.type !== "group") fail("Grupo de condiciones inválido")
    if (depth > limits.depth) fail("Demasiados niveles de condiciones")
    fillIn(g, groupDefaults()); oneOf(g.op, ["all", "any"], "combinación"); bool(g.not, "negación")
    arr(g.items, limits.conds, "condiciones")
    only(g, groupDefaults(), "el grupo")
    for (const c of g.items) {
        if (++count.n > limits.conds) fail("Demasiadas condiciones (máximo " + limits.conds + ")")
        if (!c || condTypes.indexOf(c.type) < 0) fail("Condición inválida")
        if (c.type === "group") { checkGroup(c, depth + 1, count); continue }
        const d = condDefaults(c.type)
        fillIn(c, d); only(c, d, "la condición"); bool(c.not, "negación")
        if (c.type === "data") { if (!D.isKey(c.key)) fail("Dato desconocido: " + c.key); oneOf(c.op, D.ops, "comparación"); str(String(c.value), 80, "valor") }
        if (c.type === "state") { if (!refPattern.test(c.target)) fail("Referencia inválida"); if (!idPattern.test(c.state)) fail("Estado inválido") }
        if (c.type === "visible") { if (!refPattern.test(c.target)) fail("Referencia inválida") }
        if (c.type === "app" && c.value !== "" && !appPattern.test(c.value)) fail("Aplicación inválida")
        if (c.type === "workspace") num(c.value, 1, 999, "espacio de trabajo")
        if (c.type === "monitor") str(c.value, 64, "monitor")
    }
}
function checkAction(a, explicit) {
    if (!a || typeof a !== "object") fail("Acción inválida")
    fillIn(a, actionDefaults()); only(a, actionDefaults(), "la acción")
    oneOf(a.do, actionKinds, "acción")
    if (!refPattern.test(a.target)) fail("Destinatario inválido")
    if (a.state !== "normal" && !idPattern.test(a.state) || a.state2 !== "normal" && !idPattern.test(a.state2)) fail("Estado inválido en una acción")
    num(a.duration, 0, 600000, "duración"); oneOf(a.onEnd, onEnds, "al terminar"); bool(a.manual, "manual")
    if (a.anim !== "" && !/^[a-z][a-z0-9_-]{0,31}$/.test(a.anim)) fail("Animación inválida en una acción")
    if (a.name !== "" && !signalPattern.test(a.name)) fail("Nombre de señal inválido")
    if (a.do === "signal.emit" && !signalPattern.test(a.name)) fail("La señal necesita un nombre")
    if (a.do === "action") {
        const ok = ruleSafeActions.indexOf(a.arg.split("|")[0]) >= 0 || (explicit && explicitOnlyActions.indexOf(a.arg) >= 0)
        if (!ok) fail("Una regla no puede lanzar esa acción por sí sola: " + a.arg)
        if (a.arg.indexOf("workspace:go|") === 0 && !/^workspace:go\|[1-9][0-9]{0,2}$/.test(a.arg)) fail("Espacio de trabajo inválido")
        if (/^menu:(open|toggle)/.test(a.arg) && !/^menu:(open|toggle)\|[A-Za-z0-9-]{1,64}$/.test(a.arg)) fail("Menú inválido en una acción")
    } else str(a.arg, 80, "argumento")
}
function checkRule(r, ids) {
    if (!r || typeof r !== "object") fail("Regla inválida")
    fillIn(r, ruleDefaults()); only(r, ruleDefaults(), "la regla")
    if (typeof r.id !== "string" || !/^[a-z][a-z0-9_-]{0,31}$/.test(r.id) || ids.has(r.id)) fail("Identificador de regla inválido o repetido")
    ids.add(r.id)
    str(r.name, 60, "nombre de la regla"); bool(r.enabled, "activa"); bool(r.edge, "solo al cumplirse")
    const w = r.when
    fillIn(w, ruleDefaults().when); only(w, ruleDefaults().when, "el evento")
    oneOf(w.event, eventIds, "evento")
    if (w.source !== "" && !refPattern.test(w.source)) fail("Origen inválido")
    if (w.key !== "" && !D.isKey(w.key)) fail("Dato desconocido: " + w.key)
    if (w.name !== "" && !signalPattern.test(w.name)) fail("Señal inválida")
    num(w.ms, 100, 3600000, "tiempo"); if (w.state !== "" && w.state !== "normal" && !idPattern.test(w.state)) fail("Estado inválido")
    checkGroup(r.if, 1, {n:0})
    arr(r.then, limits.actions, "acciones"); if (!r.then.length) fail("La regla necesita al menos una acción")
    const explicit = !!(eventOf(w.event) && eventOf(w.event).explicit)
    for (const a of r.then) checkAction(a, explicit)
    num(r.delay, 0, 600000, "retraso"); num(r.priority, 0, 100, "prioridad"); num(r.cooldown, 0, 3600000, "enfriamiento")
    const c = r.cancel
    fillIn(c, ruleDefaults().cancel); only(c, ruleDefaults().cancel, "la cancelación")
    if (c.event !== "" && eventIds.indexOf(c.event) < 0) fail("Evento de cancelación inválido")
    if (c.source !== "" && !refPattern.test(c.source)) fail("Origen inválido")
    if (c.name !== "" && !signalPattern.test(c.name)) fail("Señal inválida")
}
function checkZone(z) {
    if (!z || typeof z !== "object") fail("Zona inválida")
    fillIn(z, zoneDefaults(z.kind)); only(z, zoneDefaults(), "la zona")
    str(z.id, 32, "zona"); oneOf(z.kind, zoneKinds, "tipo de zona"); oneOf(z.edge, ["top", "bottom", "left", "right"], "borde"); oneOf(z.corner, corners, "esquina")
    for (const k of ["x", "y"]) num(z[k], -8000, 8000, k)
    num(z.width, 1, 8000, "ancho"); num(z.height, 1, 8000, "alto"); num(z.size, 1, 60, "grosor"); num(z.length, 0, 8000, "longitud"); num(z.offset, -8000, 8000, "desplazamiento")
    arr(z.points, 32, "puntos"); if (z.points.length < 3) fail("Una región por puntos necesita al menos 3")
    for (const p of z.points) { if (!Array.isArray(p) || p.length !== 2) fail("Punto inválido"); num(p[0], -8000, 8000, "punto"); num(p[1], -8000, 8000, "punto") }
    num(z.distance, 1, 400, "distancia"); num(z.dwell, 0, 10000, "permanencia"); oneOf(z.activation, ["hover", "click"], "activación")
    num(z.sensitivity, 0, 60, "sensibilidad"); str(z.bar, 80, "barra")
}
function checkVisibility(v) {
    if (!v || typeof v !== "object") fail("Visibilidad inválida")
    fillIn(v, visibilityDefaults()); only(v, visibilityDefaults(), "la visibilidad")
    oneOf(v.mode, visibilityModes, "modo de visibilidad")
    arr(v.apps, limits.list, "aplicaciones"); for (const a of v.apps) if (!appPattern.test(a)) fail("Aplicación inválida")
    arr(v.workspaces, limits.list, "espacios"); for (const w of v.workspaces) num(w, 1, 999, "espacio de trabajo")
    arr(v.monitors, 16, "monitores"); for (const m of v.monitors) str(m, 64, "monitor")
    checkGroup(v.rule, 1, {n:0}); bool(v.initial, "visible al empezar")
    num(v.showDelay, 0, 10000, "retraso de aparición"); num(v.hideDelay, 0, 30000, "retraso de ocultación"); num(v.minVisible, 0, 30000, "tiempo mínimo visible")
    bool(v.keepSpace, "conservar el espacio")
    fillIn(v.anim, visibilityDefaults().anim); only(v.anim, visibilityDefaults().anim, "la animación de visibilidad")
    oneOf(v.anim.kind, hideAnims, "animación de ocultación"); num(v.anim.duration, 0, 5000, "duración"); checkEasing(v.anim.easing, "visibilidad")
    const s = v.smart
    only(s, visibilityDefaults().smart, "la ocultación inteligente")
    oneOf(s.scope, ["any", "active"], "ventanas"); bool(s.floating, "flotantes"); num(s.tolerance, 0, 200, "tolerancia"); bool(s.emptyShow, "espacio vacío")
    arr(s.keepApps, limits.list, "aplicaciones"); for (const a of s.keepApps) if (!appPattern.test(a)) fail("Aplicación inválida")
    num(s.delay, 0, 5000, "retraso")
    const e = v.exceptions
    only(e, visibilityDefaults().exceptions, "las excepciones")
    arr(e.apps, limits.list, "aplicaciones"); for (const a of e.apps) if (!appPattern.test(a)) fail("Aplicación inválida")
    oneOf(e.fullscreen, exceptionModes, "pantalla completa"); oneOf(e.maximized, exceptionModes, "maximizadas"); oneOf(e.floating, exceptionModes, "flotantes")
}
// Valida y completa un fx (lanza un Error si no es válido). kind = tipo de objeto.
function normalizeFx(fx, isBar) {
    if (!fx || typeof fx !== "object" || Array.isArray(fx)) fail("Comportamiento inválido")
    if (JSON.stringify(fx).length > limits.json) fail("Comportamientos demasiado grandes")
    const d = fxDefaults(isBar)
    fillIn(fx, d)
    only(fx, d, "los comportamientos")
    if (fx.v !== VERSION) fail("Versión de comportamientos desconocida")
    bool(fx.inherit, "heredar")
    arr(fx.states, limits.states, "estados")
    const stateIds = new Set()
    for (const s of fx.states) checkState(s, stateIds)
    if (fx.initial !== "normal" && !stateIds.has(fx.initial)) fail("Estado inicial desconocido")
    arr(fx.anims, limits.anims, "animaciones")
    const animIds = new Set()
    for (const a of fx.anims) checkAnim(a, animIds)
    arr(fx.transitions, limits.transitions, "transiciones")
    for (const t of fx.transitions) checkTransition(t, stateIds, animIds)
    arr(fx.audio, limits.audio, "audio"); for (const b of fx.audio) checkAudio(b)
    checkMagnify(fx.magnify)
    fillIn(fx.showIn, showInDefaults()); only(fx.showIn, showInDefaults(), "mostrar en")
    oneOf(fx.showIn.scope, ["bar", "parent"], "ámbito"); arr(fx.showIn.states, limits.states, "estados")
    for (const s of fx.showIn.states) if (s !== "normal" && !idPattern.test(s)) fail("Estado inválido")
    fillIn(fx.pointer, d.pointer); only(fx.pointer, d.pointer, "el puntero")
    bool(fx.pointer.hover, "hover"); bool(fx.pointer.pressed, "presionado")
    num(fx.pointer.hoverPriority, 0, 100, "prioridad"); num(fx.pointer.pressedPriority, 0, 100, "prioridad")
    if (isBar) {
        checkVisibility(fx.visibility)
        arr(fx.zones, limits.zones, "zonas"); for (const z of fx.zones) checkZone(z)
        arr(fx.rules, limits.rules, "reglas")
        const ruleIds = new Set()
        for (const r of fx.rules) checkRule(r, ruleIds)
        oneOf(fx.fps, [30, 60], "fotogramas por segundo")
        oneOf(fx.anchorX, ["auto", "start", "center", "end"], "anclaje"); oneOf(fx.anchorY, ["auto", "start", "center", "end"], "anclaje")
    }
    return fx
}

// ---------------------------------------------------------------- referencias (duplicar/importar)
// Sustituye identificadores de nodos y barras en las referencias de un fx.
function remapRef(ref, map) {
    if (!ref || ref === "self" || ref === "@bar" || ref === "*") return ref
    const parts = ref.split("/")
    return parts.map(p => map[p] || p).join("/")
}
function remapFx(fx, map) {
    if (!fx) return
    const group = g => { for (const c of g.items) { if (c.type === "group") group(c); else if (c.target) c.target = remapRef(c.target, map) } }
    for (const s of fx.states) s.hide = s.hide.map(h => map[h] || h)
    if (fx.rules) for (const r of fx.rules) {
        r.when.source = remapRef(r.when.source, map); r.cancel.source = remapRef(r.cancel.source, map)
        group(r.if); for (const a of r.then) a.target = remapRef(a.target, map)
    }
    if (fx.visibility) group(fx.visibility.rule)
    if (fx.zones) for (const z of fx.zones) if (z.bar) z.bar = map[z.bar] || z.bar
}
// Todas las referencias de un fx de barra (para avisar de las no disponibles).
function refsOf(fx) {
    const out = []
    if (!fx) return out
    const group = g => { for (const c of g.items) { if (c.type === "group") group(c); else if (c.target) out.push({ref:c.target, where:"condición"}) } }
    if (fx.rules) for (const r of fx.rules) {
        if (r.when.source) out.push({ref:r.when.source, where:"regla «" + r.name + "»"})
        group(r.if); for (const a of r.then) if (["signal.emit", "action", "menu.open", "menu.close", "menu.toggle"].indexOf(a.do) < 0) out.push({ref:a.target, where:"regla «" + r.name + "»"})
    }
    if (fx.visibility) group(fx.visibility.rule)
    if (fx.zones) for (const z of fx.zones) if (z.kind === "bar" && z.bar) out.push({ref:z.bar, where:"zona de activación"})
    return out
}

// ---------------------------------------------------------------- condiciones en ejecución
// ctx: {data, state(ref) → id, visible(ref) → bool, app, workspace, monitor, fullscreen, windows}
function evalCond(c, ctx) {
    let r
    switch (c.type) {
    case "group": {
        const items = c.items
        r = c.op === "any" ? (items.length === 0 ? true : items.some(x => evalCond(x, ctx))) : items.every(x => evalCond(x, ctx))
        break
    }
    case "data": r = D.test({key:c.key, op:c.op, value:c.value}, ctx.data || {}); break
    case "state": r = (ctx.state ? ctx.state(c.target) : "normal") === c.state; break
    case "visible": r = ctx.visible ? !!ctx.visible(c.target) : true; break
    case "app": r = !!ctx.app && String(ctx.app).toLowerCase().indexOf(String(c.value).toLowerCase()) >= 0 && c.value !== ""; break
    case "workspace": r = ctx.workspace === c.value; break
    case "monitor": r = ctx.monitor === c.value; break
    case "fullscreen": r = !!ctx.fullscreen; break
    case "windows": r = !!ctx.windows; break
    default: r = true
    }
    return c.not ? !r : r
}
// Claves de datos que lee un grupo de condiciones.
function condKeys(g, out) {
    out = out || []
    for (const c of g.items) { if (c.type === "group") condKeys(c, out); else if (c.type === "data" && out.indexOf(c.key) < 0) out.push(c.key) }
    return out
}

// ---------------------------------------------------------------- prioridades
// claims: {fuente: {state, prio, seq, until, onEnd}} → la de mayor prioridad
// (a igual prioridad, la más reciente). Determinista.
function resolveClaims(claims) {
    let best = null
    for (const k in claims) {
        const c = claims[k]
        if (!best || c.prio > best.prio || (c.prio === best.prio && c.seq > best.seq)) best = c
    }
    return best
}

// ---------------------------------------------------------------- vector visual
// Propiedades de un estado sobre el reposo (null = la del diseño).
function restVector() {
    const v = {}
    for (const k of channelOrder) v[k] = channels[k].rest === undefined ? null : channels[k].rest
    return v
}
function stateVector(fx, id) {
    const v = restVector()
    if (!fx || !id || id === "normal") return v
    const s = fx.states.find(x => x.id === id)
    if (!s) return v
    for (const k in s.props) v[k] = s.props[k]
    return v
}
// Combina el valor de una pista (o del audio) con el del estado.
function combine(ch, stateVal, trackVal) {
    const c = channels[ch]
    if (trackVal === undefined || trackVal === null) return stateVal
    if (!c || c.type !== "num") return trackVal
    if (c.rel === "add") return (stateVal || 0) + trackVal
    if (c.rel === "mul") return (stateVal === null || stateVal === undefined ? 1 : stateVal) * trackVal
    return trackVal
}
// Aplica los canales de apariencia a una apariencia de la fase 2 (copia nueva).
function applyLook(a, v) {
    if (!v) return a
    let touched = false
    for (const k of lookChannels) if (v[k] !== null && v[k] !== undefined) { touched = true; break }
    if (!touched) return a
    const o = JSON.parse(JSON.stringify(a))
    if (isColor(v.color)) { if (o.fill.type === "none") o.fill.type = "solid"; o.fill.color = v.color }
    if (isColor(v.strokeColor)) { o.stroke.color = v.strokeColor; if (!o.stroke.enabled) { o.stroke.enabled = true; if (!(o.stroke.width > 0)) o.stroke.width = 1 } }
    if (typeof v.strokeWidth === "number") { o.stroke.width = Math.max(.01, v.strokeWidth); o.stroke.enabled = v.strokeWidth > .05 }
    if (typeof v.radius === "number") o.shape.corners = [v.radius, v.radius, v.radius, v.radius]
    if (typeof v.shadow === "number") { o.effects.shadow.enabled = v.shadow > .01; o.effects.shadow.opacity = clamp(v.shadow, 0, 1); if (!(o.effects.shadow.blur > 0)) o.effects.shadow.blur = 14 }
    if (typeof v.neon === "number") { o.effects.neon.enabled = v.neon > .01; o.effects.neon.opacity = clamp(v.neon, 0, 1) }
    if (typeof v.blur === "number") { o.effects.blur.enabled = v.blur > .2; o.effects.blur.amount = v.blur }
    if (typeof v.shape === "string" && v.shape !== o.shape.kind) o.shape.kind = v.shape
    if (typeof v.cuts === "boolean") for (const c of o.cuts) c.enabled = v.cuts
    return o
}
// Claves de texto de las partes del vector que obligan a recalcular el dibujo:
// "" cuando no cambian nada (las animaciones de transformación no redibujan).
function partsKey(v, keys) {
    if (!v) return ""
    let any = false
    // Números redondeados (centésimas por debajo de 10): cambios imperceptibles no redibujan.
    const out = keys.map(k => { const x = v[k]; if (x !== null && x !== undefined) any = true; return x === null || x === undefined ? "" : typeof x === "number" ? String(Math.abs(x) < 10 ? Math.round(x * 100) / 100 : Math.round(x)) : String(x) })
    return any ? out.join("|") : ""
}
function lookKey(v) { return partsKey(v, lookChannels) }
function shapeKey(v) { return partsKey(v, ["width", "height"].concat(lookChannels)) }
// Valores de reposo del diseño (para interpolar desde/hacia null).
function designValue(ch, look, size) {
    switch (ch) {
    case "width": return size ? size.width : null
    case "height": return size ? size.height : null
    case "color": return look && isColor(look.fill.color) ? look.fill.color : null
    case "strokeColor": return look && isColor(look.stroke.color) ? look.stroke.color : null
    case "strokeWidth": return look ? (look.stroke.enabled ? look.stroke.width : 0) : null
    case "radius": return look ? look.shape.corners[0] : null
    case "shadow": return look ? (look.effects.shadow.enabled ? look.effects.shadow.opacity : 0) : null
    case "neon": return look ? (look.effects.neon.enabled ? look.effects.neon.opacity : 0) : null
    case "blur": return look ? (look.effects.blur.enabled ? look.effects.blur.amount : 0) : null
    case "spacing": return size && size.spacing !== undefined ? size.spacing : null
    default: return channels[ch].rest === undefined ? null : channels[ch].rest
    }
}
// Tamaño máximo que puede alcanzar (sobre todos los estados) una barra: la
// superficie se crea con ese tamaño y la barra se anima dentro (sin
// reconfigurar la superficie en cada fotograma).
function envelope(fx, w, h) {
    let mw = w, mh = h
    if (!fx) return {width:mw, height:mh}
    for (const s of fx.states) {
        const sc = Math.max(1, s.props.scale || 1)
        mw = Math.max(mw, (s.props.width || w) * sc + Math.abs(s.props.dx || 0) * 2)
        mh = Math.max(mh, (s.props.height || h) * sc + Math.abs(s.props.dy || 0) * 2)
    }
    for (const a of fx.anims) for (const t of a.tracks) for (const k of t.keys) {
        if (t.prop === "width") mw = Math.max(mw, k.v)
        if (t.prop === "height") mh = Math.max(mh, k.v)
        if (t.prop === "scale") { mw = Math.max(mw, w * k.v); mh = Math.max(mh, h * k.v) }
    }
    for (const b of fx.audio) if (b.prop === "scale") { mw = Math.max(mw, w * b.max); mh = Math.max(mh, h * b.max) }
    return {width:Math.ceil(Math.min(8192, mw)), height:Math.ceil(Math.min(8192, mh))}
}
// ¿Una ventana (rectángulo en coordenadas del monitor) ocupa la región de la barra?
function overlaps(r, w, tolerance) {
    const t = tolerance || 0
    return w.x < r.x + r.width - t && w.x + w.width > r.x + t && w.y < r.y + r.height - t && w.y + w.height > r.y + t
}
