.pragma library
// Rory Clock Studio: document model, validation, colours, animation library and
// keyframe evaluation. Pure functions only: QML owns state and rendering.
// A clock without a studio document keeps the original (legacy) renderer.

var VERSION = 1
var KINDS = ["hours", "minutes", "seconds", "sep", "ampm", "date", "text", "symbol", "line", "rect", "circle", "image"]
var TEXT_KINDS = {hours: true, minutes: true, seconds: true, sep: true, ampm: true, date: true, text: true, symbol: true}
var CLOCK_KINDS = {hours: true, minutes: true, seconds: true, ampm: true, date: true}
var NAMES = {hours: "Horas", minutes: "Minutos", seconds: "Segundos", sep: "Separador", ampm: "AM/PM",
    date: "Fecha", text: "Texto", symbol: "Símbolo", line: "Línea", rect: "Rectángulo", circle: "Círculo", image: "Imagen"}
var COLOR_MODES = [
    {id: "uniform", name: "Uniforme"}, {id: "alternate", name: "Alternado"}, {id: "random", name: "Aleatorio"},
    {id: "palette", name: "Paleta personalizada"}, {id: "gradient", name: "Degradado"}, {id: "rainbow", name: "Arcoíris"}]
var CHANGES = [
    {id: "none", name: "Fijo"}, {id: "second", name: "Cada segundo"}, {id: "minute", name: "Cada minuto"},
    {id: "hour", name: "Cada hora"}, {id: "interval", name: "Intervalo personalizado"}, {id: "beat", name: "Al ritmo de la música"}]
var TRIGGERS = [
    {id: "second", name: "Cambio de segundo"}, {id: "minute", name: "Cambio de minuto"}, {id: "hour", name: "Cambio de hora"},
    {id: "ampm", name: "Cambio de AM/PM"}, {id: "date", name: "Cambio de fecha"}, {id: "hover", name: "Paso del cursor"},
    {id: "interval", name: "Intervalo personalizado"}, {id: "loop", name: "Repetición continua"}, {id: "audio", name: "Audio (pulsos)"},
    {id: "manual", name: "Solo al probar"}]
var EASES = [
    {id: "linear", name: "Lineal"}, {id: "smooth", name: "Suave"}, {id: "step", name: "Escalonada"},
    {id: "in", name: "Aceleración"}, {id: "out", name: "Desaceleración"}, {id: "back", name: "Rebote suave"},
    {id: "bounce", name: "Rebote"}, {id: "elastic", name: "Elástica"}]
var BANDS = [{id: "all", name: "Todo el espectro"}, {id: "bass", name: "Graves"}, {id: "mid", name: "Medios"}, {id: "treble", name: "Agudos"}]
// Animatable properties. Values are offsets from the design, never stored into it.
var PROPERTIES = [
    {id: "x", name: "Desplazamiento X", min: -600, max: 600, neutral: 0, decimals: 0, unit: " px"},
    {id: "y", name: "Desplazamiento Y", min: -600, max: 600, neutral: 0, decimals: 0, unit: " px"},
    {id: "scale", name: "Escala", min: 0, max: 5, neutral: 1, decimals: 2, unit: " ×"},
    {id: "rotation", name: "Rotación", min: -720, max: 720, neutral: 0, decimals: 0, unit: "°"},
    {id: "opacity", name: "Opacidad", min: 0, max: 1, neutral: 1, decimals: 2, unit: ""},
    {id: "fill", name: "Color de relleno", color: true, neutral: "#ffffff"},
    {id: "stroke", name: "Color de contorno", color: true, neutral: "#000000"},
    {id: "strokeWidth", name: "Grosor del contorno (añadido)", min: 0, max: 24, neutral: 0, decimals: 1, unit: " px"},
    {id: "shadow", name: "Sombra (intensidad añadida)", min: 0, max: 1, neutral: 0, decimals: 2, unit: ""},
    {id: "neon", name: "Intensidad del neón (añadida)", min: 0, max: 2, neutral: 0, decimals: 2, unit: ""},
    {id: "spacing", name: "Espaciado (añadido)", min: -60, max: 200, neutral: 0, decimals: 1, unit: " px"}]
var INTERNAL_PROPS = {flipX: true, flipY: true, reveal: true}
var PRESETS = [
    {id: "slideV", name: "Deslizamiento vertical", directions: [["up", "Desde abajo"], ["down", "Desde arriba"]], duration: 450, easing: "out"},
    {id: "slideH", name: "Deslizamiento horizontal", directions: [["left", "Desde la derecha"], ["right", "Desde la izquierda"]], duration: 450, easing: "out"},
    {id: "fade", name: "Fundido", directions: [["in", "Aparecer"], ["outin", "Desaparecer y volver"]], duration: 500, easing: "smooth"},
    {id: "flip", name: "Volteo", directions: [["vertical", "Vertical"], ["horizontal", "Horizontal"]], duration: 500, easing: "out"},
    {id: "pulse", name: "Pulso", directions: [], duration: 400, easing: "smooth"},
    {id: "typewriter", name: "Máquina de escribir", directions: [["forward", "De izquierda a derecha"]], duration: 700, easing: "linear"},
    {id: "glitch", name: "Glitch", directions: [], duration: 450, easing: "step"},
    {id: "breathe", name: "Respiración", directions: [], duration: 3000, easing: "smooth"},
    {id: "heartbeat", name: "Latido doble", directions: [], duration: 390, easing: "smooth"},
    {id: "swing", name: "Péndulo", directions: [], duration: 1600, easing: "smooth"},
    {id: "lift", name: "Salto luminoso", directions: [], duration: 320, easing: "out"},
    {id: "expand", name: "Acordeón", directions: [], duration: 800, easing: "smooth"},
    {id: "shake", name: "Sacudida", directions: [], duration: 350, easing: "linear"},
    {id: "spin", name: "Giro completo", directions: [["right", "A la derecha"], ["left", "A la izquierda"]], duration: 900, easing: "smooth"},
    {id: "drop", name: "Caída con rebote", directions: [], duration: 900, easing: "bounce"},
    {id: "flicker", name: "Neón intermitente", directions: [], duration: 1200, easing: "step"}]
// Ready-made links with music. `time` applies to the digits and separators, `other`
// to the rest of the visible elements; `pulses` are animations fired by a band.
var MUSIC_STYLES = [
    {id: "club", name: "Electrónica", hint: "Pulso fuerte con cada bombo y brillo en los agudos.", sensitivity: 1.1,
        time: {band: "bass", scale: 14, glow: 55}, other: {band: "treble", glow: 80},
        pulses: [{anim: "pulse", band: "bass", params: {duration: 260, intensity: 0.4}}]},
    {id: "latin", name: "Reguetón", hint: "Latido doble con los graves y un ligero rebote.", sensitivity: 1.1,
        time: {band: "bass", offset: 25, glow: 30}, other: {band: "mid", scale: 30, glow: 40},
        pulses: [{anim: "heartbeat", band: "bass", params: {duration: 340, intensity: 0.8}}]},
    {id: "rock", name: "Rock", hint: "Sacudida con la batería y destellos de guitarra.", sensitivity: 1,
        time: {band: "mid", glow: 60, scale: 10}, other: {band: "treble", glow: 90, scale: 40},
        pulses: [{anim: "shake", band: "bass", params: {duration: 240, intensity: 0.7}}]},
    {id: "pop", name: "Pop y voces", hint: "Sigue la voz con color y un salto luminoso.", sensitivity: 1.2,
        time: {band: "mid", color: 70, glow: 35, colorTo: "#ff4f7d"}, other: {band: "mid", glow: 60},
        pulses: [{anim: "lift", band: "mid", params: {duration: 300, intensity: 0.5}}]},
    {id: "lofi", name: "Lo-fi", hint: "Respira despacio con la música, sin golpes.", sensitivity: 1,
        time: {band: "all", scale: 8, glow: 40}, other: {band: "all", glow: 50}, pulses: []},
    {id: "classical", name: "Clásica", hint: "Muy sensible: el brillo sigue los matices y las notas agudas.", sensitivity: 2,
        time: {band: "mid", glow: 60, opacity: 25}, other: {band: "treble", glow: 80, offset: 15},
        pulses: [{anim: "expand", band: "treble", params: {duration: 700, intensity: 0.4}}]}]

function copy(value) { return value === undefined ? undefined : JSON.parse(JSON.stringify(value)) }
function clamp(v, a, b) { return Math.max(a, Math.min(b, v)) }
function isColor(v) { return typeof v === "string" && /^#(?:[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$/.test(v) }
function find(list, id) { for (var i = 0; i < list.length; ++i) if (list[i].id === id) return list[i]; return null }
function preset(id) { return find(PRESETS, id) }
function property(id) { return find(PROPERTIES, id) }
function isText(kind) { return TEXT_KINDS[kind] === true }

// ---------------------------------------------------------------- defaults
function elementDefaults(kind) {
    var text = kind === "sep" ? ":" : kind === "symbol" ? "❧" : kind === "text" ? "Texto" : ""
    var size = {date: 16, ampm: 40, text: 24, symbol: 26, sep: 76}[kind] || 76
    return {
        id: "", kind: kind, name: NAMES[kind] || kind, visible: true, locked: false, group: "", follows: "",
        x: 0, y: 0, rotation: 0, scale: 1, opacity: 1, align: 0,
        text: text, format: kind === "date" ? "dddd, d 'de' MMMM" : "", pad: true, lower: false,
        box: 0, family: "Noto Sans", size: size, weight: 400, italic: false, spacing: 0, tabular: false,
        width: kind === "line" ? 120 : kind === "circle" ? 60 : 120, height: kind === "line" ? 2 : 60,
        radius: 0, source: "", fit: "contain",
        fill: {enabled: true, color: "#ffffff"},
        stroke: {enabled: false, color: "#000000", width: 1},
        shadow: {enabled: false, dx: 3, dy: 3, color: "#000000", blur: 0.4, opacity: 0.7},
        neon: {enabled: false, color: "", intensity: 0.8, radius: 0.5},
        color: {mode: "uniform", scope: "element", palette: ["#ff174d", "#ffd166", "#06d6a0", "#118ab2"],
            gradient: [{pos: 0, color: "#ff174d"}, {pos: 1, color: "#ffd166"}], angle: 0, fromPalette: false, seed: 0,
            saturation: 0.85, lightness: 0.6, change: "none", interval: 10, transition: "instant", duration: 400},
        audio: {enabled: false, band: "all", color: 0, scale: 0, opacity: 0, glow: 0, offset: 0, colorTo: "#ffffff"}
    }
}
function docDefaults() {
    return {version: VERSION, nextId: 1, clip: true, guides: true, fps: 30,
        grid: {show: false, size: 16, snap: false}, snap: {enabled: true, threshold: 6},
        audio: {enabled: false}, elements: [], animations: [], assignments: []}
}
function paramsDefaults(presetId) {
    var p = preset(presetId)
    return {duration: p ? p.duration : 600, intensity: 1, direction: p && p.directions.length ? p.directions[0][0] : "",
        speed: 1, delay: 0, easing: p ? p.easing : "smooth"}
}

// ------------------------------------------------------------- validation
var RANGES = {
    x: [-8192, 8192], y: [-8192, 8192], rotation: [-360, 360], scale: [0.05, 20], opacity: [0, 1], align: [0, 2],
    box: [0, 8192], size: [4, 600], weight: [100, 900], spacing: [-60, 200], width: [0, 8192], height: [0, 8192], radius: [0, 4096],
    "stroke.width": [0, 24], "shadow.dx": [-200, 200], "shadow.dy": [-200, 200], "shadow.blur": [0, 1], "shadow.opacity": [0, 1],
    "neon.intensity": [0, 2], "neon.radius": [0, 1], "color.angle": [-360, 360], "color.saturation": [0, 1],
    "color.lightness": [0, 1], "color.seed": [0, 1000000], "color.interval": [1, 86400], "color.duration": [0, 10000],
    "audio.color": [0, 100], "audio.scale": [0, 100], "audio.opacity": [0, 100], "audio.glow": [0, 100], "audio.offset": [0, 100],
    "music.sensitivity": [0.25, 4],
    "grid.size": [4, 400], "snap.threshold": [1, 50],
    duration: [50, 120000], intensity: [0, 5], speed: [0.1, 10], delay: [0, 60000], interval: [1, 86400]
}
var ENUMS = {kind: KINDS, fit: ["contain", "cover", "stretch", "original"], "color.mode": COLOR_MODES.map(function (m) { return m.id }),
    "color.scope": ["element", "char"], "color.change": CHANGES.map(function (m) { return m.id }),
    "color.transition": ["instant", "smooth"], "audio.band": BANDS.map(function (m) { return m.id })}

function mergeStrict(base, value, path) {
    // Returns `base` filled from `value` where types match; numbers are clamped.
    if (!value || typeof value !== "object" || Array.isArray(value)) return base
    for (var key in base) {
        if (!(key in value)) continue
        var full = path ? path + "." + key : key, b = base[key], v = value[key]
        if (b !== null && typeof b === "object" && !Array.isArray(b)) base[key] = mergeStrict(b, v, full)
        else if (Array.isArray(b)) {
            if (!Array.isArray(v)) continue
            if (key === "palette") { var p = v.filter(isColor).slice(0, 256); if (p.length) base[key] = p }
            else if (key === "gradient") {
                var g = v.filter(function (s) { return s && isColor(s.color) && Number.isFinite(s.pos) })
                    .map(function (s) { return {pos: clamp(s.pos, 0, 1), color: s.color} }).slice(0, 64)
                g.sort(function (a, c) { return a.pos - c.pos })
                if (g.length) base[key] = g
            }
        } else if (typeof b === "number") {
            if (typeof v !== "number" || !Number.isFinite(v)) continue
            var r = RANGES[full] || RANGES[key]
            base[key] = r ? clamp(v, r[0], r[1]) : v
            if (key === "align") base[key] = Math.round(base[key])
        } else if (typeof b === "boolean") { if (typeof v === "boolean") base[key] = v }
        else if (typeof b === "string") {
            if (typeof v !== "string") continue
            var e = ENUMS[full] || (key === "kind" ? ENUMS.kind : null)
            if (e) { if (e.indexOf(v) >= 0) base[key] = v; continue }
            if (/color(To)?$/i.test(key) && !(full === "neon.color" && v === "")) { if (isColor(v)) base[key] = v; continue }
            if (key === "source") { if (v === "" || /^file:\/\/\/.+\.(png|jpe?g|webp|svg|gif)$/i.test(v)) base[key] = v; continue }
            base[key] = v.slice(0, key === "family" ? 200 : 400)
        }
    }
    return base
}
function normalizeElement(raw) {
    if (!raw || typeof raw !== "object" || KINDS.indexOf(raw.kind) < 0) return null
    var e = mergeStrict(elementDefaults(raw.kind), raw, "")
    if (typeof raw.id !== "string" || !/^[a-z0-9_-]{1,40}$/i.test(raw.id)) return null
    e.id = raw.id
    if (e.neon.color !== "" && !isColor(e.neon.color)) e.neon.color = ""
    return e
}
function normalizeKey(raw, isColorProp) {
    if (!raw || !Number.isFinite(raw.t)) return null
    var v = raw.v
    if (isColorProp ? !isColor(v) : !(typeof v === "number" && Number.isFinite(v))) return null
    return {t: clamp(raw.t, 0, 1), v: v, ease: find(EASES, raw.ease) ? raw.ease : "smooth"}
}
function normalizeAnimation(raw) {
    if (!raw || typeof raw !== "object" || typeof raw.id !== "string" || !/^[a-z0-9_-]{1,40}$/i.test(raw.id)) return null
    var a = {id: raw.id, name: typeof raw.name === "string" && raw.name.trim() ? raw.name.trim().slice(0, 80) : "Animación",
        duration: Number.isFinite(raw.duration) ? clamp(raw.duration, 50, 120000) : 1000, loop: raw.loop === true, tracks: []}
    var tracks = Array.isArray(raw.tracks) ? raw.tracks : []
    for (var i = 0; i < tracks.length && a.tracks.length < 200; ++i) {
        var t = tracks[i]
        if (!t || (!property(t.prop) && !INTERNAL_PROPS[t.prop])) continue
        var target = typeof t.target === "string" && /^[a-z0-9_-]{0,40}$/i.test(t.target) ? t.target : ""
        var isC = !!(property(t.prop) && property(t.prop).color)
        var keys = (Array.isArray(t.keys) ? t.keys : []).map(function (k) { return normalizeKey(k, isC) })
            .filter(function (k) { return k }).slice(0, 500)
        keys.sort(function (x, y) { return x.t - y.t })
        a.tracks.push({target: target, prop: t.prop, keys: keys})
    }
    return a
}
function normalizeAssignment(raw) {
    if (!raw || typeof raw !== "object" || typeof raw.id !== "string" || !/^[a-z0-9_-]{1,40}$/i.test(raw.id)) return null
    if (typeof raw.anim !== "string" || !(preset(raw.anim) || /^custom:[a-z0-9_-]{1,40}$/i.test(raw.anim))) return null
    var p = mergeStrict(paramsDefaults(raw.anim), raw.params || {}, "")
    if (!find(EASES, p.easing)) p.easing = "smooth"
    var targets = (Array.isArray(raw.targets) ? raw.targets : []).filter(function (t) {
        return typeof t === "string" && /^[a-z0-9_-]{1,40}$/i.test(t) }).slice(0, 200)
    var a = {id: raw.id, enabled: raw.enabled !== false, anim: raw.anim, targets: targets.length ? targets : ["clock"],
        trigger: find(TRIGGERS, raw.trigger) ? raw.trigger : "manual",
        interval: Number.isFinite(raw.interval) ? clamp(raw.interval, 1, 86400) : 10, params: p}
    // Optional fields are written only when set, so existing profiles stay identical.
    if (raw.band !== "all" && find(BANDS, raw.band)) a.band = raw.band
    if (raw.fromStyle === true) a.fromStyle = true
    return a
}
// Throws only when the value is not a studio document at all; bad parts are dropped.
function normalize(raw) {
    if (typeof raw === "string") raw = JSON.parse(raw)
    if (!raw || typeof raw !== "object" || Array.isArray(raw)) throw new Error("Diseño del reloj inválido")
    if (raw.version !== undefined && raw.version !== VERSION) throw new Error("Versión de diseño no compatible")
    var d = docDefaults()
    d.clip = raw.clip !== false
    d.fps = raw.fps === 60 ? 60 : 30
    d.guides = raw.guides !== false
    d.grid = mergeStrict(d.grid, raw.grid, "grid")
    d.snap = mergeStrict(d.snap, raw.snap, "snap")
    d.audio.enabled = !!(raw.audio && raw.audio.enabled === true)
    if (raw.audio && Number.isFinite(raw.audio.sensitivity)) {
        var sens = clamp(raw.audio.sensitivity, RANGES["music.sensitivity"][0], RANGES["music.sensitivity"][1])
        if (sens !== 1) d.audio.sensitivity = sens
    }
    var seen = {}
    var all = (Array.isArray(raw.elements) ? raw.elements : []).map(normalizeElement)
    for (var i = 0; i < all.length && d.elements.length < 500; ++i) if (all[i] && !seen[all[i].id]) { seen[all[i].id] = true; d.elements.push(all[i]) }
    var anims = (Array.isArray(raw.animations) ? raw.animations : []).map(normalizeAnimation)
    for (i = 0; i < anims.length && d.animations.length < 500; ++i) if (anims[i] && !seen[anims[i].id]) { seen[anims[i].id] = true; d.animations.push(anims[i]) }
    var assigns = (Array.isArray(raw.assignments) ? raw.assignments : []).map(normalizeAssignment)
    for (i = 0; i < assigns.length && d.assignments.length < 500; ++i) if (assigns[i] && !seen[assigns[i].id]) { seen[assigns[i].id] = true; d.assignments.push(assigns[i]) }
    var maxId = 0
    for (var id in seen) { var m = /(\d+)$/.exec(id); if (m) maxId = Math.max(maxId, parseInt(m[1], 10)) }
    d.nextId = Math.max(Number.isInteger(raw.nextId) ? raw.nextId : 1, maxId + 1)
    return d
}
function parse(data) {
    if (!data) return null
    try { return normalize(data) } catch (e) { return null }
}
function newId(doc, prefix) { var id = prefix + doc.nextId; doc.nextId++; return id }

// ------------------------------------------------------------------ colours
function rgba(hex) {
    var h = hex.slice(1), a = 1
    if (h.length === 8) { a = parseInt(h.slice(0, 2), 16) / 255; h = h.slice(2) }
    return [parseInt(h.slice(0, 2), 16) / 255, parseInt(h.slice(2, 4), 16) / 255, parseInt(h.slice(4, 6), 16) / 255, a]
}
function hex2(v) { var s = Math.round(clamp(v, 0, 1) * 255).toString(16); return s.length < 2 ? "0" + s : s }
function toHex(c) { return "#" + (c[3] < 1 ? hex2(c[3]) : "") + hex2(c[0]) + hex2(c[1]) + hex2(c[2]) }
function mix(a, b, t) {
    var x = rgba(a), y = rgba(b)
    return toHex([x[0] + (y[0] - x[0]) * t, x[1] + (y[1] - x[1]) * t, x[2] + (y[2] - x[2]) * t, x[3] + (y[3] - x[3]) * t])
}
function hsl(h, s, l) {
    h = ((h % 360) + 360) % 360 / 360
    function f(n) { var k = (n + h * 12) % 12, a = s * Math.min(l, 1 - l); return l - a * Math.max(-1, Math.min(k - 3, 9 - k, 1)) }
    return toHex([f(0), f(8), f(4), 1])
}
function hash(text) { var h = 2166136261; for (var i = 0; i < text.length; ++i) { h ^= text.charCodeAt(i); h = Math.imul(h, 16777619) } return h >>> 0 }
function random(seed) {
    var t = seed >>> 0
    return function () { t = (t + 0x6D2B79F5) >>> 0; var r = Math.imul(t ^ (t >>> 15), 1 | t); r ^= r + Math.imul(r ^ (r >>> 7), 61 | r); return ((r ^ (r >>> 14)) >>> 0) / 4294967296 }
}
function sampleGradient(stops, t) {
    if (!stops.length) return "#ffffff"
    if (t <= stops[0].pos) return stops[0].color
    for (var i = 1; i < stops.length; ++i)
        if (t <= stops[i].pos) { var a = stops[i - 1], b = stops[i]; return mix(a.color, b.color, (t - a.pos) / Math.max(1e-6, b.pos - a.pos)) }
    return stops[stops.length - 1].color
}
// Epoch counter for a colour change setting. `beats` counts detected pulses.
function epoch(change, interval, nowMs, beats) {
    var local = nowMs - new Date(nowMs).getTimezoneOffset() * 60000
    switch (change) {
    case "second": return Math.floor(nowMs / 1000)
    case "minute": return Math.floor(local / 60000)
    case "hour": return Math.floor(local / 3600000)
    case "interval": return Math.floor(nowMs / (Math.max(1, interval) * 1000))
    case "beat": return beats
    default: return 0
    }
}
// Colours of one element: {single, chars (array|null), gradient (stops|null)}.
function colors(e, count, ep) {
    var c = e.color, base = e.fill.color, result = {single: base, chars: null, gradient: null}
    var perChar = c.scope === "char" && count > 0, pal = c.palette.length ? c.palette : [base]
    var i, list
    switch (c.mode) {
    case "alternate":
        if (!perChar) { result.single = ep % 2 === 0 ? base : pal[0]; break }
        list = []; for (i = 0; i < count; ++i) list.push((i + ep) % 2 === 0 ? base : pal[0]); result.chars = list; break
    case "palette":
        if (!perChar) { result.single = pal[((ep % pal.length) + pal.length) % pal.length]; break }
        list = []; for (i = 0; i < count; ++i) list.push(pal[(i + ep) % pal.length]); result.chars = list; break
    case "random":
        var rnd = random(hash(e.id) + Math.imul(ep, 7919) + Math.imul(c.seed, 104729))
        var pick = function () { return c.fromPalette ? pal[Math.floor(rnd() * pal.length) % pal.length] : hsl(rnd() * 360, c.saturation, c.lightness) }
        if (!perChar) { result.single = pick(); break }
        list = []; for (i = 0; i < count; ++i) list.push(pick()); result.chars = list; break
    case "gradient":
        var shift = c.change === "none" ? 0 : (ep % 10) / 10
        if (!perChar) {
            result.single = c.gradient[0].color
            result.gradient = shift ? c.gradient.map(function (s) { return {pos: s.pos, color: sampleGradient(c.gradient, (s.pos + shift) % 1)} }) : c.gradient
            break
        }
        list = []; for (i = 0; i < count; ++i) list.push(sampleGradient(c.gradient, ((count > 1 ? i / (count - 1) : 0) + shift) % 1.0001)); result.chars = list; break
    case "rainbow":
        var hue = c.change === "none" ? c.angle : c.angle + ep * 37
        if (!perChar) { result.single = hsl(hue, c.saturation, c.lightness); break }
        list = []; for (i = 0; i < count; ++i) list.push(hsl(hue + i * 360 / Math.max(count, 1), c.saturation, c.lightness)); result.chars = list; break
    }
    return result
}

// ------------------------------------------------------------------ easing
function ease(name, t) {
    switch (name) {
    case "linear": return t
    case "step": return t < 1 ? 0 : 1
    case "in": return t * t * t
    case "out": return 1 - Math.pow(1 - t, 3)
    case "back": var c1 = 1.70158, c3 = c1 + 1; return 1 + c3 * Math.pow(t - 1, 3) + c1 * Math.pow(t - 1, 2)
    case "bounce":
        var n = 7.5625, d = 2.75
        if (t < 1 / d) return n * t * t
        if (t < 2 / d) { t -= 1.5 / d; return n * t * t + 0.75 }
        if (t < 2.5 / d) { t -= 2.25 / d; return n * t * t + 0.9375 }
        t -= 2.625 / d; return n * t * t + 0.984375
    case "elastic": return t === 0 || t === 1 ? t : Math.pow(2, -10 * t) * Math.sin((t * 10 - 0.75) * (2 * Math.PI / 3)) + 1
    default: return t < 0.5 ? 4 * t * t * t : 1 - Math.pow(-2 * t + 2, 3) / 2 // smooth
    }
}
function sampleTrack(track, t, isColorProp) {
    var keys = track.keys
    if (!keys.length) return null
    if (t <= keys[0].t) return keys[0].v
    for (var i = 1; i < keys.length; ++i) {
        if (t <= keys[i].t) {
            var a = keys[i - 1], b = keys[i]
            var f = ease(a.ease, (t - a.t) / Math.max(1e-6, b.t - a.t))
            return isColorProp ? mix(a.v, b.v, clamp(f, 0, 1)) : a.v + (b.v - a.v) * f
        }
    }
    return keys[keys.length - 1].v
}

// ------------------------------------------------------ preset → keyframes
function presetAnimation(id, params) {
    var I = params.intensity, d = params.direction, e = params.easing, tracks = []
    function track(prop, keys) { tracks.push({target: "", prop: prop, keys: keys}) }
    function k(t, v, ez) { return {t: t, v: v, ease: ez || e} }
    switch (id) {
    case "heartbeat":
        track("scale", [k(0, 1), k(.15, 1+.16*I), k(.4, 1), k(.58, 1+.09*I), k(1, 1)])
        break
    case "swing":
        track("rotation", [k(0, 0), k(.25, 6*I), k(.75, -6*I), k(1, 0)])
        track("y", [k(0, 0), k(.25, -5*I), k(.5, 0), k(.75, -5*I), k(1, 0)])
        break
    case "lift":
        track("y", [k(0, 0), k(.32, -16*I, e === "out" ? "in" : e), k(1, 0)])
        track("neon", [k(0, 0), k(.16, I), k(1, 0)])
        break
    case "expand":
        track("spacing", [k(0, 0), k(.4, 8*I), k(1, 0)])
        break
    case "shake":
        var amp = [0, 1, -0.9, 0.7, -0.5, 0.25, 0]
        track("x", amp.map(function (v, n) { return k(n / 6, 12 * I * v) }))
        track("rotation", amp.map(function (v, n) { return k(n / 6, -2 * I * v) }))
        break
    case "spin": track("rotation", [k(0, 0), k(1, d === "left" ? -360 : 360)]); break
    case "drop":
        track("y", [k(0, -70 * I), k(1, 0)])
        track("opacity", [k(0, 0, "linear"), k(.2, 1, "linear"), k(1, 1)])
        break
    case "slideV": var sy = (d === "down" ? -1 : 1) * 40 * I; track("y", [k(0, sy), k(1, 0)]); track("opacity", [k(0, 0), k(1, 1)]); break
    case "slideH": var sx = (d === "right" ? -1 : 1) * 60 * I; track("x", [k(0, sx), k(1, 0)]); track("opacity", [k(0, 0), k(1, 1)]); break
    case "fade":
        if (d === "outin") track("opacity", [k(0, 1), k(0.5, Math.max(0, 1 - I)), k(1, 1)])
        else track("opacity", [k(0, Math.max(0, 1 - I)), k(1, 1)])
        break
    case "flip": track(d === "horizontal" ? "flipY" : "flipX", [k(0, 90 * Math.min(2, I)), k(1, 0)]); break
    case "pulse": track("scale", [k(0, 1), k(0.4, 1 + 0.25 * I), k(1, 1)]); break
    case "typewriter": track("reveal", [k(0, 0, "linear"), k(1, 1)]); break
    case "glitch":
        var r = random(hash(id + I)), xs = [], op = [], col = []
        for (var i = 0; i <= 8; ++i) {
            var t = i / 8, last = i === 8
            xs.push(k(t, last ? 0 : (r() - 0.5) * 24 * I, "step"))
            op.push(k(t, last ? 1 : 0.55 + r() * 0.45, "step"))
            col.push(k(t, last ? "#00000000" : (i % 2 ? "#ff00e0ff" : "#ff00ffe0"), "step"))
        }
        track("x", xs); track("opacity", op); tracks.push({target: "", prop: "fillGlitch", keys: col}); break
    case "breathe": track("scale", [k(0, 1), k(0.5, 1 + 0.06 * I), k(1, 1)]); track("opacity", [k(0, 1), k(0.5, Math.max(0, 1 - 0.25 * I)), k(1, 1)]); break
    case "flicker":
        var seq = [1, 0.15, 1, 1, 0.3, 1, 0.05, 1, 1, 1]
        var keys = [], ops = []
        for (var j = 0; j < seq.length; ++j) { keys.push(k(j / (seq.length - 1), seq[j] * I, "step")); ops.push(k(j / (seq.length - 1), 0.6 + 0.4 * seq[j], "step")) }
        track("neon", keys); track("opacity", ops); break
    }
    return {id: "preset:" + id, name: (preset(id) || {name: id}).name, duration: params.duration, loop: false, tracks: tracks}
}
function resolveAnimation(doc, assignment) {
    if (assignment.anim.indexOf("custom:") === 0) return find(doc.animations, assignment.anim.slice(7))
    return presetAnimation(assignment.anim, assignment.params)
}

// ---------------------------------------------------------------- overlays
// One overlay per element id (and "clock"); neutral values mean "no change".
function overlay() { return {dx: 0, dy: 0, scale: 1, rot: 0, opacity: 1, fill: "", stroke: "", strokeW: 0, shadow: 0, neon: 0, spacing: 0, flipX: 0, flipY: 0, reveal: 1, glitch: ""} }
function apply(ov, prop, v) {
    switch (prop) {
    case "x": ov.dx += v; break
    case "y": ov.dy += v; break
    case "scale": ov.scale *= v; break
    case "rotation": ov.rot += v; break
    case "opacity": ov.opacity *= v; break
    case "fill": ov.fill = v; break
    case "fillGlitch": if (v !== "#00000000") ov.glitch = v; break
    case "stroke": ov.stroke = v; break
    case "strokeWidth": ov.strokeW += v; break
    case "shadow": ov.shadow += v; break
    case "neon": ov.neon += v; break
    case "spacing": ov.spacing += v; break
    case "flipX": ov.flipX += v; break
    case "flipY": ov.flipY += v; break
    case "reveal": ov.reveal = Math.min(ov.reveal, v); break
    }
}
// Adds animation `anim` at fraction t to `out` (map id → overlay).
function evaluate(anim, t, targets, out) {
    for (var i = 0; i < anim.tracks.length; ++i) {
        var tr = anim.tracks[i], p = property(tr.prop)
        var v = sampleTrack(tr, t, (p && p.color) || tr.prop === "fillGlitch")
        if (v === null) continue
        var ids = tr.target === "" ? targets : [tr.target]
        for (var j = 0; j < ids.length; ++j) {
            if (!out[ids[j]]) out[ids[j]] = overlay()
            apply(out[ids[j]], tr.prop, v)
        }
    }
    return out
}
function effectiveDuration(anim, assignment) {
    var speed = assignment && assignment.params ? assignment.params.speed : 1
    return Math.max(16, anim.duration / Math.max(0.1, speed))
}

// --------------------------------------------------------------- audio
function bandLevel(spectrum, band) {
    var n = spectrum ? spectrum.length : 0
    if (!n) return 0
    var a = 0, b = n
    if (band === "bass") b = Math.max(1, Math.round(n * 0.15))
    else if (band === "mid") { a = Math.round(n * 0.15); b = Math.round(n * 0.55) }
    else if (band === "treble") a = Math.round(n * 0.55)
    var sum = 0
    for (var i = a; i < b; ++i) sum += spectrum[i]
    return clamp(sum / Math.max(1, b - a) / 400, 0, 1)
}
function sensitivity(doc) { return doc && doc.audio.sensitivity ? doc.audio.sensitivity : 1 }
function beatState() { return {average: 0, previous: 0, last: 0} }
// Feeds one energy sample to a band detector; true on an attack. It reacts to rises,
// not to sustained loud notes. Higher sensitivity accepts softer attacks.
function detectBeat(state, energy, nowMs, sens) {
    var attack = energy - state.previous
    state.previous = energy
    state.average = energy > 0 ? state.average * .94 + energy * .06 : 0
    if (energy <= .022 / sens || attack <= Math.max(.009, state.average * .12) / sens
            || energy <= state.average * (1 + .12 / sens) || nowMs - state.last <= 180) return false
    state.last = nowMs
    return true
}
// Removes what a music style added: links and its own pulses. Animations assigned by
// hand are kept. `ids` limits it to some elements; empty = the whole clock.
function clearMusicStyle(doc, ids) {
    var all = !ids || !ids.length
    doc.elements.forEach(function (e) { if (all || ids.indexOf(e.id) >= 0) e.audio = elementDefaults(e.kind).audio })
    doc.assignments = doc.assignments.filter(function (a) {
        if (!a.fromStyle) return true
        if (all) return false
        a.targets = a.targets.filter(function (t) { return ids.indexOf(t) < 0 })
        return a.targets.length > 0
    })
}
function applyMusicStyle(doc, styleId, ids) {
    var style = find(MUSIC_STYLES, styleId), all = !ids || !ids.length
    if (!style) return false
    clearMusicStyle(doc, ids)
    doc.audio.enabled = true
    if (all) doc.audio.sensitivity = style.sensitivity
    doc.elements.forEach(function (e) {
        if (all ? !shown(doc, e) : ids.indexOf(e.id) < 0) return
        var time = e.kind === "hours" || e.kind === "minutes" || e.kind === "seconds" || e.kind === "sep"
        e.audio = Object.assign(elementDefaults(e.kind).audio, time ? style.time : style.other, {enabled: true})
    })
    style.pulses.forEach(function (p) {
        doc.assignments.push({id: newId(doc, "s"), enabled: true, anim: p.anim, targets: all ? ["clock"] : ids.slice(), trigger: "audio",
            interval: 10, params: Object.assign(paramsDefaults(p.anim), p.params), band: p.band, fromStyle: true})
    })
    return true
}
function applyAudio(ov, e, level) {
    var a = e.audio
    if (a.scale) ov.scale *= 1 + a.scale / 100 * level * 0.5
    if (a.opacity) ov.opacity *= 1 - a.opacity / 100 * (1 - level)
    if (a.glow) ov.neon += a.glow / 100 * level * 1.5
    if (a.offset) ov.dy -= a.offset / 100 * level * 40
    if (a.color) ov.fill = mix(e.fill.color, a.colorTo, clamp(a.color / 100 * level * 1.5, 0, 1))
}

// ---------------------------------------------------------------- layout
// Snap `value` to the nearest candidate within threshold; returns {value, guide|null}.
function snap(value, candidates, threshold) {
    var best = null, dist = threshold + 1e-9
    for (var i = 0; i < candidates.length; ++i) {
        var d = Math.abs(candidates[i] - value)
        if (d <= dist) { dist = d; best = candidates[i] }
    }
    return best === null ? {value: value, guide: null} : {value: best, guide: best}
}
// Element text for the clock kinds.
function clockText(e, now, use24, locale) {
    switch (e.kind) {
    case "hours":
        var h = now.getHours(), v = use24 ? h : h % 12 || 12
        return e.pad ? (v < 10 ? "0" : "") + v : String(v)
    case "minutes": var m = now.getMinutes(); return (m < 10 ? "0" : "") + m
    case "seconds": var s = now.getSeconds(); return (s < 10 ? "0" : "") + s
    case "ampm": var ap = now.getHours() < 12 ? "AM" : "PM"; return e.lower ? ap.toLowerCase() : ap
    case "date":
        var f = locale.toString(now, e.format || "dddd, d 'de' MMMM")
        return f.length ? f.charAt(0).toLocaleUpperCase() + f.slice(1) : f
    default: return e.text
    }
}
// Removes elements and everything that pointed at them, without side effects on the rest:
// an animation that only played on a removed element goes away (an empty target list would
// mean the whole clock) and what was shown only next to it (its separator) is hidden.
function removeElements(doc, ids) {
    function gone(id) { return ids.indexOf(id) >= 0 }
    var count = doc.elements.length
    doc.elements = doc.elements.filter(function (e) { return !gone(e.id) })
    if (doc.elements.length === count) return false
    doc.elements.forEach(function (e) { if (gone(e.follows)) { e.follows = ""; e.visible = false } })
    doc.animations.forEach(function (a) { a.tracks = a.tracks.filter(function (t) { return !gone(t.target) }) })
    doc.assignments = doc.assignments.filter(function (a) {
        if (!a.targets.some(gone)) return true
        a.targets = a.targets.filter(function (t) { return !gone(t) })
        if (a.targets.length) return true
        // A custom animation whose tracks all name other elements still has work to do.
        var custom = a.anim.indexOf("custom:") === 0 ? find(doc.animations, a.anim.slice(7)) : null
        if (!custom || !custom.tracks.length || !custom.tracks.every(function (t) { return t.target !== "" })) return false
        a.targets = custom.tracks.map(function (t) { return t.target }).filter(function (t, i, list) { return list.indexOf(t) === i })
        return true
    })
    return true
}
// Visibility including "follows" (a separator shown only with its seconds, for example).
function shown(doc, e) {
    if (!e.visible) return false
    if (!e.follows) return true
    var other = find(doc.elements, e.follows)
    return !other || other.visible
}
// Smallest time unit the studio needs to refresh: 1000 (second) or 60000 (minute).
function granularity(doc) {
    if (!doc) return 1000
    for (var i = 0; i < doc.elements.length; ++i) {
        var e = doc.elements[i]
        if (e.visible && e.kind === "seconds") return 1000
        if (e.visible && (e.color.change === "second" || e.color.change === "interval") && e.color.mode !== "uniform") return 1000
    }
    for (i = 0; i < doc.assignments.length; ++i) {
        var a = doc.assignments[i]
        if (a.enabled && (a.trigger === "second" || a.trigger === "interval")) return 1000
    }
    return 60000
}
function needsAudio(doc) {
    if (!doc) return false
    for (var i = 0; i < doc.assignments.length; ++i) if (doc.assignments[i].enabled && doc.assignments[i].trigger === "audio") return true
    for (i = 0; i < doc.elements.length; ++i) {
        var e = doc.elements[i]
        if (!e.visible) continue
        if (e.color.change === "beat" && e.color.mode !== "uniform") return true
        if (doc.audio.enabled && e.audio.enabled && (e.audio.color || e.audio.scale || e.audio.opacity || e.audio.glow || e.audio.offset)) return true
    }
    return false
}

// --------------------------------------------------------- import / export
function exportAnimation(anim) { return JSON.stringify({format: "rory-clock-animation", version: VERSION, animation: anim}, null, 1) }
function importAnimation(text, doc) {
    var raw = JSON.parse(text)
    if (!raw || raw.format !== "rory-clock-animation") throw new Error("El archivo no es una animación de Rory Clock Studio")
    var src = copy(raw.animation || {})
    src.id = "tmp1"
    var a = normalizeAnimation(src)
    if (!a) throw new Error("Animación inválida")
    a.id = newId(doc, "a")
    // Targets that do not exist in this design animate the assigned elements instead.
    a.tracks.forEach(function (t) { if (t.target && t.target !== "clock" && !find(doc.elements, t.target)) t.target = "" })
    return a
}
function exportProfile(name, snapshot) { return JSON.stringify({format: "rory-clock-profile", version: VERSION, name: name, snapshot: snapshot}, null, 1) }
function readProfile(text) {
    var raw = JSON.parse(text)
    if (!raw || raw.format !== "rory-clock-profile" || !raw.snapshot || typeof raw.snapshot !== "object") throw new Error("El archivo no es un perfil de Rory Clock Studio")
    return {name: typeof raw.name === "string" && raw.name.trim() ? raw.name.trim().slice(0, 80) : "Perfil importado", snapshot: raw.snapshot}
}
