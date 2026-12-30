.pragma library
.import "ClockStudio.js" as Clock

// Rory System Monitor Studio: model, metric catalogue, value resolution,
// formatting, threshold colours with hysteresis and file validation.
// Colours, easing, keyframes and the preset animations come unchanged from
// Rory Clock Studio (ClockStudio.js), so animations move between both.
// Pure functions only: no I/O, nothing here can run commands.

var VERSION = 1

// ------------------------------------------------------------------ catalogue
// cat: collector category that must be sampled. arg: kind of argument.
// unit: percent | bytes | rate | temp | freq | power | duration | count | rpm | load | state
var METRICS = [
    {id: "cpu.total", name: "CPU · uso total", group: "CPU", cat: "cpu", unit: "percent", arg: ""},
    {id: "cpu.core", name: "CPU · uso de un núcleo", group: "CPU", cat: "cpu", unit: "percent", arg: "thread"},
    {id: "cpu.freq", name: "CPU · frecuencia media", group: "CPU", cat: "freq", unit: "freq", arg: ""},
    {id: "cpu.freqCore", name: "CPU · frecuencia de un núcleo", group: "CPU", cat: "freq", unit: "freq", arg: "thread"},
    {id: "cpu.temp", name: "CPU · temperatura", group: "CPU", cat: "temps", unit: "temp", arg: ""},
    {id: "cpu.load", name: "CPU · carga media (1 min)", group: "CPU", cat: "cpu", unit: "load", arg: ""},
    {id: "cpu.power", name: "CPU · consumo energético", group: "CPU", cat: "power", unit: "power", arg: ""},
    {id: "temp.sensor", name: "Temperatura · sensor concreto", group: "CPU", cat: "temps", unit: "temp", arg: "sensor"},
    {id: "gpu.util", name: "GPU · utilización", group: "GPU", cat: "gpu", unit: "percent", arg: "gpu"},
    {id: "gpu.freq", name: "GPU · frecuencia", group: "GPU", cat: "gpu", unit: "freq", arg: "gpu"},
    {id: "gpu.temp", name: "GPU · temperatura", group: "GPU", cat: "gpu", unit: "temp", arg: "gpu"},
    {id: "gpu.vram", name: "GPU · memoria gráfica (%)", group: "GPU", cat: "gpu", unit: "percent", arg: "gpu"},
    {id: "gpu.vramUsed", name: "GPU · memoria gráfica usada", group: "GPU", cat: "gpu", unit: "bytes", arg: "gpu"},
    {id: "gpu.power", name: "GPU · consumo energético", group: "GPU", cat: "gpu", unit: "power", arg: "gpu"},
    {id: "mem.percent", name: "RAM · porcentaje de uso", group: "RAM", cat: "mem", unit: "percent", arg: ""},
    {id: "mem.used", name: "RAM · memoria utilizada", group: "RAM", cat: "mem", unit: "bytes", arg: ""},
    {id: "mem.available", name: "RAM · memoria disponible", group: "RAM", cat: "mem", unit: "bytes", arg: ""},
    {id: "mem.total", name: "RAM · capacidad total", group: "RAM", cat: "mem", unit: "bytes", arg: ""},
    {id: "swap.percent", name: "Swap · porcentaje de uso", group: "RAM", cat: "mem", unit: "percent", arg: ""},
    {id: "swap.used", name: "Swap · utilizada", group: "RAM", cat: "mem", unit: "bytes", arg: ""},
    {id: "fs.percent", name: "Almacenamiento · espacio usado (%)", group: "Almacenamiento", cat: "fs", unit: "percent", arg: "mount"},
    {id: "fs.used", name: "Almacenamiento · espacio usado", group: "Almacenamiento", cat: "fs", unit: "bytes", arg: "mount"},
    {id: "fs.avail", name: "Almacenamiento · espacio disponible", group: "Almacenamiento", cat: "fs", unit: "bytes", arg: "mount"},
    {id: "fs.total", name: "Almacenamiento · capacidad", group: "Almacenamiento", cat: "fs", unit: "bytes", arg: "mount"},
    {id: "disk.read", name: "Almacenamiento · velocidad de lectura", group: "Almacenamiento", cat: "disk", unit: "rate", arg: "block"},
    {id: "disk.write", name: "Almacenamiento · velocidad de escritura", group: "Almacenamiento", cat: "disk", unit: "rate", arg: "block"},
    {id: "disk.temp", name: "Almacenamiento · temperatura", group: "Almacenamiento", cat: "temps", unit: "temp", arg: "disk"},
    {id: "net.rx", name: "Red · descarga", group: "Red", cat: "net", unit: "rate", arg: "iface"},
    {id: "net.tx", name: "Red · subida", group: "Red", cat: "net", unit: "rate", arg: "iface"},
    {id: "net.rxTotal", name: "Red · descargado desde el arranque", group: "Red", cat: "net", unit: "bytes", arg: "iface"},
    {id: "net.txTotal", name: "Red · subido desde el arranque", group: "Red", cat: "net", unit: "bytes", arg: "iface"},
    {id: "bat.percent", name: "Batería · porcentaje", group: "Batería", cat: "battery", unit: "percent", arg: "battery"},
    {id: "bat.state", name: "Batería · estado de carga", group: "Batería", cat: "battery", unit: "state", arg: "battery"},
    {id: "bat.power", name: "Batería · potencia", group: "Batería", cat: "battery", unit: "power", arg: "battery"},
    {id: "bat.time", name: "Batería · autonomía estimada", group: "Batería", cat: "battery", unit: "duration", arg: "battery"},
    {id: "sys.uptime", name: "Sistema · tiempo encendido", group: "Sistema", cat: "system", unit: "duration", arg: ""},
    {id: "sys.procs", name: "Sistema · procesos", group: "Sistema", cat: "system", unit: "count", arg: ""},
    {id: "sys.fan", name: "Sistema · ventilador", group: "Sistema", cat: "fans", unit: "rpm", arg: "fan"},
    {id: "rory.cpu", name: "Rory · CPU de sus procesos", group: "Sistema", cat: "rory", unit: "percent", arg: ""},
    {id: "rory.mem", name: "Rory · memoria de sus procesos", group: "Sistema", cat: "rory", unit: "bytes", arg: ""}]
var CATEGORIES = [
    {id: "cpu", name: "Uso del procesador", rate: 1000}, {id: "freq", name: "Frecuencias", rate: 2000},
    {id: "temps", name: "Temperaturas", rate: 2000}, {id: "gpu", name: "GPU", rate: 2000},
    {id: "mem", name: "Memoria", rate: 2000}, {id: "disk", name: "Lectura y escritura de discos", rate: 1000},
    {id: "fs", name: "Espacio en disco", rate: 10000}, {id: "net", name: "Red", rate: 1000},
    {id: "battery", name: "Batería", rate: 5000}, {id: "system", name: "Sistema (encendido, procesos)", rate: 5000},
    {id: "fans", name: "Ventiladores", rate: 2000}, {id: "power", name: "Consumo de la CPU", rate: 2000},
    {id: "rory", name: "Procesos de Rory", rate: 2000}]
var VIEWS = [
    {id: "text", name: "Texto numérico"}, {id: "hbar", name: "Barra horizontal"}, {id: "vbar", name: "Barra vertical"},
    {id: "segments", name: "Barra segmentada"}, {id: "ring", name: "Círculo completo"}, {id: "arc", name: "Arco circular"},
    {id: "segarc", name: "Arco segmentado"}, {id: "line", name: "Gráfica histórica de líneas"},
    {id: "area", name: "Gráfica histórica con relleno"}, {id: "histogram", name: "Histograma"},
    {id: "needle", name: "Indicador de aguja"}, {id: "color", name: "Solo color (sin números)"}]
var HISTORY_VIEWS = {line: true, area: true, histogram: true}
var KINDS = ["metric", "text", "icon", "image", "line", "rect", "ellipse", "panel"]
var NAMES = {metric: "Indicador", text: "Texto", icon: "Icono", image: "Imagen", line: "Línea", rect: "Rectángulo",
    ellipse: "Círculo o elipse", panel: "Fondo"}
var COLOR_MODES = [
    {id: "uniform", name: "Uniforme"}, {id: "alternate", name: "Alternado"}, {id: "random", name: "Aleatorio"},
    {id: "palette", name: "Paleta personalizada"}, {id: "gradient", name: "Degradado"}, {id: "rainbow", name: "Arcoíris"},
    {id: "value", name: "Según el valor de la métrica"}]
var CHANGES = [
    {id: "none", name: "Sin cambios"}, {id: "sample", name: "Con cada medición"}, {id: "second", name: "Cada segundo"},
    {id: "minute", name: "Cada minuto"}, {id: "hour", name: "Cada hora"}, {id: "interval", name: "Intervalo personalizado"}]
var TRIGGERS = [
    {id: "change", name: "Cambio de valor"}, {id: "above", name: "Superación de un umbral"},
    {id: "below", name: "Descenso por debajo de un umbral"}, {id: "state", name: "Cambio de estado"},
    {id: "interval", name: "Intervalo personalizado"}, {id: "hover", name: "Paso del cursor"},
    {id: "loop", name: "Repetición continua"}, {id: "manual", name: "Solo vista previa"}]
// Clock presets reused as they are, plus three of the monitor.
var PRESETS = [
    {id: "pulse", name: "Pulso", clock: true}, {id: "breathe", name: "Respiración", clock: true},
    {id: "fade", name: "Fundido", clock: true}, {id: "slideV", name: "Deslizamiento vertical", clock: true},
    {id: "slideH", name: "Deslizamiento horizontal", clock: true}, {id: "flicker", name: "Neón intermitente", clock: true},
    {id: "colorShift", name: "Cambio gradual de color", directions: [], duration: 1600, easing: "smooth"},
    {id: "expand", name: "Expansión y contracción", directions: [], duration: 1400, easing: "smooth"},
    {id: "glow", name: "Destello de neón", directions: [], duration: 900, easing: "out"}]
var BYTE_UNITS = ["auto", "B", "KiB", "MiB", "GiB", "TiB", "kB", "MB", "GB", "TB"]

function copy(v) { return Clock.copy(v) }
function clamp(v, a, b) { return Math.max(a, Math.min(b, v)) }
function find(list, id) { return Clock.find(list, id) }
function metric(id) { return find(METRICS, id) }
function isColor(v) { return Clock.isColor(v) }
function isHistory(view) { return HISTORY_VIEWS[view] === true }

// ------------------------------------------------------------------ defaults
function textDefaults(size, color) {
    // family "" = the system font (what the original monitor uses).
    return {visible: true, text: "", dx: 0, dy: 0, align: "left", family: "", size: size || 12, weight: 400,
        italic: false, spacing: 0, rotation: 0, color: color || "#ffffff", rule: false,
        stroke: {enabled: false, color: "#000000", width: 1},
        shadow: {enabled: false, dx: 2, dy: 2, color: "#000000", blur: 0.3, opacity: 0.7},
        neon: {enabled: false, color: "", intensity: 0.8, radius: 0.4}}
}
function elementDefaults(kind) {
    var metricKind = kind === "metric"
    var name = textDefaults(12, "#ffe6f0"), value = textDefaults(16, "#ffffff"), unit = textDefaults(11, "#ffffff"), icon = textDefaults(16, "#ff5b9a")
    name.dy = -18; value.dy = 0; value.weight = 600; value.rule = true; unit.visible = false; icon.visible = false; icon.dx = -22
    return {
        id: "", kind: kind, name: NAMES[kind] || kind, visible: true, locked: false, group: "",
        x: 0, y: 0, rotation: 0, scale: 1, opacity: 1,
        width: kind === "line" ? 160 : kind === "panel" ? 240 : metricKind ? 140 : 100,
        height: kind === "line" ? 2 : kind === "panel" ? 160 : metricKind ? 10 : 60,
        metric: "cpu.total", arg: "", view: metricKind ? "hbar" : "",
        thickness: 8, corner: 4, rounded: true, start: 225, sweep: 270, reverse: false, segments: 10, gap: 2,
        range: "metric", min: 0, max: 100, marks: [],
        track: {enabled: true, color: "#33ffffff"},
        history: {seconds: 60, sample: 1, scale: "fixed", minScale: 1, grid: false, gridLines: 4, gridColor: "#22ffffff",
            smooth: false, fillTop: 0.38, fillBottom: 0.02, inset: 2},
        fill: {enabled: true, color: metricKind ? "#ff5b9a" : kind === "panel" ? "#c71a0a10" : "#ffffff"},
        stroke: {enabled: kind === "line" || kind === "panel", color: kind === "panel" ? "#5affffff" : "#ffffff", width: 1},
        bg: {enabled: false, color: "#99000000", radius: 10, padding: 8, borderColor: "#00000000", borderWidth: 0},
        shadow: {enabled: false, dx: 3, dy: 3, color: "#000000", blur: 0.4, opacity: 0.7},
        neon: {enabled: false, color: "", intensity: 0.8, radius: 0.5},
        color: {mode: "uniform", scope: "element", palette: ["#ffffff", "#ffd166", "#dc143c", "#ff1a1a"],
            gradient: [{pos: 0, color: "#ff174d"}, {pos: 1, color: "#ffd166"}], angle: 0, fromPalette: false, seed: 0,
            saturation: 0.85, lightness: 0.6, change: "none", interval: 10, transition: "instant", duration: 400, blend: false},
        thresholds: [{from: 0, color: "#ffffff"}, {from: 40, color: "#ffd166"}, {from: 70, color: "#dc143c"}, {from: 90, color: "#ff1a1a"}],
        hysteresis: 2, naColor: "#8a7f86", suspendedColor: "",
        rules: {stroke: false, bg: false, neon: false, track: false},
        labels: {name: name, value: value, unit: unit, icon: icon},
        decimals: 0, compact: false, unit: "", unitMode: "inline", byteUnit: "auto",
        naText: "N/D", suspendedText: "Reposo", waitingText: metricKind ? "…" : "", stateTexts: true,
        // Smooth value/colour transitions redraw for a moment on every sample:
        // available, but off until the user turns them on.
        transition: 0, tooltip: false,
        text: kind === "text" ? "Texto" : "", glyph: kind === "icon" ? "◆" : "", source: "", fit: "contain", decor: false
    }
}
function docDefaults() {
    var rates = {}
    for (var i = 0; i < CATEGORIES.length; ++i) rates[CATEGORIES[i].id] = CATEGORIES[i].rate
    return {version: VERSION, nextId: 1, fps: 30, guides: true, rightClick: false,
        grid: {show: false, size: 16, snap: false}, snap: {enabled: true, threshold: 6},
        sampling: {base: 1000, followProfile: true, rates: rates, maxHistory: 600},
        elements: [], animations: [], assignments: []}
}
function paramsDefaults(presetId) {
    var own = find(PRESETS, presetId)
    if (own && own.clock) {
        var p = Clock.paramsDefaults(presetId)
        p.threshold = 80; p.delta = 0
        return p
    }
    return {duration: own ? own.duration : 800, intensity: 1, direction: "", speed: 1, delay: 0, easing: own ? own.easing : "smooth",
        threshold: 80, delta: 0, color: "#ff1a1a"}
}

// ------------------------------------------------------------------ validation
var RANGES = {
    x: [-16384, 16384], y: [-16384, 16384], rotation: [-360, 360], scale: [0.05, 20], opacity: [0, 1],
    width: [1, 8192], height: [1, 8192], thickness: [0.5, 400], corner: [0, 4096], start: [-720, 720], sweep: [1, 360],
    segments: [1, 200], gap: [0, 200], min: [-1e15, 1e15], max: [-1e15, 1e15],
    "history.seconds": [5, 86400], "history.sample": [0.25, 3600], "history.minScale": [0, 1e15], "history.gridLines": [1, 20],
    "history.fillTop": [0, 1], "history.fillBottom": [0, 1], "history.inset": [0, 50],
    "stroke.width": [0, 50], "shadow.dx": [-200, 200], "shadow.dy": [-200, 200], "shadow.blur": [0, 1], "shadow.opacity": [0, 1],
    "neon.intensity": [0, 2], "neon.radius": [0, 1], "bg.radius": [0, 4096], "bg.padding": [0, 400], "bg.borderWidth": [0, 50],
    "color.angle": [-360, 360], "color.saturation": [0, 1], "color.lightness": [0, 1], "color.seed": [0, 1000000],
    "color.interval": [1, 86400], "color.duration": [0, 10000],
    hysteresis: [0, 1e9], decimals: [0, 6], transition: [0, 10000],
    dx: [-4096, 4096], dy: [-4096, 4096], size: [4, 600], weight: [100, 900], spacing: [-60, 200],
    "grid.size": [4, 400], "snap.threshold": [1, 50], "sampling.base": [250, 10000], "sampling.maxHistory": [30, 3600],
    duration: [50, 120000], intensity: [0, 5], speed: [0.1, 10], delay: [0, 60000], interval: [1, 86400],
    threshold: [-1e15, 1e15], delta: [0, 1e15]
}
var ENUMS = {
    kind: KINDS, view: [""].concat(VIEWS.map(function (v) { return v.id })), range: ["metric", "fixed", "auto"],
    "history.scale": ["fixed", "auto"], "color.mode": COLOR_MODES.map(function (m) { return m.id }),
    "color.scope": ["element", "segment"], "color.change": CHANGES.map(function (m) { return m.id }),
    "color.transition": ["instant", "smooth"], unitMode: ["inline", "separate", "none"], byteUnit: BYTE_UNITS,
    align: ["left", "center", "right"], fit: ["contain", "cover", "stretch", "original"]
}
function mergeStrict(base, value, path) {
    if (!value || typeof value !== "object" || Array.isArray(value)) return base
    for (var key in base) {
        if (!(key in value)) continue
        var full = path ? path + "." + key : key, b = base[key], v = value[key]
        if (b !== null && typeof b === "object" && !Array.isArray(b)) {
            base[key] = mergeStrict(b, v, full)
        } else if (Array.isArray(b)) {
            if (!Array.isArray(v)) continue
            if (key === "palette") { var p = v.filter(isColor).slice(0, 256); if (p.length) base[key] = p }
            else if (key === "gradient") {
                var g = v.filter(function (s) { return s && isColor(s.color) && Number.isFinite(s.pos) })
                    .map(function (s) { return {pos: clamp(s.pos, 0, 1), color: s.color} }).slice(0, 64)
                g.sort(function (a, c) { return a.pos - c.pos })
                if (g.length) base[key] = g
            } else if (key === "thresholds") {
                var t = v.filter(function (s) { return s && isColor(s.color) && Number.isFinite(s.from) })
                    .map(function (s) { return {from: clamp(s.from, -1e15, 1e15), color: s.color} }).slice(0, 64)
                t.sort(function (a, c) { return a.from - c.from })
                base[key] = t
            } else if (key === "marks") {
                base[key] = v.filter(function (s) { return s && Number.isFinite(s.value) && isColor(s.color) })
                    .map(function (s) { return {value: clamp(s.value, -1e15, 1e15), color: s.color,
                        width: Number.isFinite(s.width) ? clamp(s.width, 0.5, 40) : 1.5} }).slice(0, 64)
            }
        } else if (typeof b === "number") {
            if (typeof v !== "number" || !Number.isFinite(v)) continue
            var r = RANGES[full] || RANGES[key]
            base[key] = r ? clamp(v, r[0], r[1]) : v
            if (key === "segments" || key === "decimals" || key === "gridLines") base[key] = Math.round(base[key])
        } else if (typeof b === "boolean") {
            if (typeof v === "boolean") base[key] = v
        } else if (typeof b === "string") {
            if (typeof v !== "string") continue
            var e = ENUMS[full] || ENUMS[key]
            if (e) { if (e.indexOf(v) >= 0) base[key] = v; continue }
            if (/color$/i.test(key) || /Color$/.test(key)) {
                if (isColor(v) || (key === "color" && path.slice(-4) === "neon" && v === "")) base[key] = v
                continue
            }
            if (key === "metric") { if (metric(v)) base[key] = v; continue }
            if (key === "source") { if (v === "" || /^file:\/\/\/[^\0]+\.(png|jpe?g|webp|svg|gif)$/i.test(v)) base[key] = v; continue }
            if (key === "arg") { base[key] = v.replace(/[\0\n]/g, "").slice(0, 200); continue }
            base[key] = v.slice(0, key === "family" ? 200 : 2000)
        }
    }
    return base
}
function normalizeElement(raw) {
    if (!raw || typeof raw !== "object" || KINDS.indexOf(raw.kind) < 0) return null
    if (typeof raw.id !== "string" || !/^[a-z0-9_-]{1,40}$/i.test(raw.id)) return null
    var e = mergeStrict(elementDefaults(raw.kind), raw, "")
    e.id = raw.id
    if (raw.kind === "metric" && e.view === "") e.view = "text"
    if (typeof e.group !== "string" || !/^[a-z0-9_-]{0,40}$/i.test(e.group)) e.group = ""
    return e
}
function normalizeAnimation(raw) {
    // The clock format is shared; tracks targeting "clock" mean the assigned indicators.
    var a = Clock.normalizeAnimation(raw)
    if (a) a.tracks.forEach(function (t) { if (t.target === "clock") t.target = "" })
    return a
}
function normalizeAssignment(raw) {
    if (!raw || typeof raw !== "object" || typeof raw.id !== "string" || !/^[a-z0-9_-]{1,40}$/i.test(raw.id)) return null
    if (typeof raw.anim !== "string" || !(find(PRESETS, raw.anim) || /^custom:[a-z0-9_-]{1,40}$/i.test(raw.anim))) return null
    var p = mergeStrict(paramsDefaults(raw.anim), raw.params || {}, "")
    if (!find(Clock.EASES, p.easing)) p.easing = "smooth"
    var targets = (Array.isArray(raw.targets) ? raw.targets : []).filter(function (t) {
        return typeof t === "string" && /^[a-z0-9_-]{1,40}$/i.test(t) }).slice(0, 200)
    return {id: raw.id, enabled: raw.enabled !== false, anim: raw.anim, targets: targets,
        source: typeof raw.source === "string" && /^[a-z0-9_-]{0,40}$/i.test(raw.source) ? raw.source : "",
        trigger: find(TRIGGERS, raw.trigger) ? raw.trigger : "manual",
        interval: Number.isFinite(raw.interval) ? clamp(raw.interval, 1, 86400) : 10, params: p}
}
// Throws only when the value is not a monitor design at all; bad parts are dropped.
function normalize(raw) {
    if (typeof raw === "string") raw = JSON.parse(raw)
    if (!raw || typeof raw !== "object" || Array.isArray(raw)) throw new Error("Diseño del monitor inválido")
    if (raw.version !== undefined && raw.version !== VERSION) throw new Error("Versión de diseño no compatible")
    var d = docDefaults()
    d.fps = raw.fps === 60 ? 60 : 30
    d.guides = raw.guides !== false
    d.rightClick = raw.rightClick === true
    d.grid = mergeStrict(d.grid, raw.grid, "grid")
    d.snap = mergeStrict(d.snap, raw.snap, "snap")
    if (raw.sampling && typeof raw.sampling === "object") {
        d.sampling.base = Number.isFinite(raw.sampling.base) ? clamp(Math.round(raw.sampling.base), 250, 10000) : 1000
        d.sampling.followProfile = raw.sampling.followProfile !== false
        d.sampling.maxHistory = Number.isFinite(raw.sampling.maxHistory) ? clamp(Math.round(raw.sampling.maxHistory), 30, 3600) : 600
        var rates = raw.sampling.rates || {}
        for (var c in d.sampling.rates)
            if (Number.isFinite(rates[c])) d.sampling.rates[c] = clamp(Math.round(rates[c]), 250, 600000)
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

// ------------------------------------------------------------------ resolution
// Result: {v: number|null, state: ok|na|suspended|waiting, key: string for
// state changes, text: label for state metrics, max: natural maximum|null, note}
function result(v, state, extra) {
    var r = {v: v === undefined ? null : v, state: state, key: state, text: "", max: null, note: ""}
    for (var k in (extra || {})) r[k] = extra[k]
    if (r.state === "ok" && (r.v === null || !Number.isFinite(r.v)) && !r.text) { r.v = null; r.state = "na" }
    return r
}
function cpuTemp(sample) {
    var t = sample.temps || [], i
    var cpuChips = {coretemp: true, k10temp: true, zenpower: true}
    for (i = 0; i < t.length; ++i) if (cpuChips[t[i].chip] && /package|tctl|tdie/i.test(t[i].label)) return t[i]
    for (i = 0; i < t.length; ++i) if (cpuChips[t[i].chip]) return t[i]
    for (i = 0; i < t.length; ++i) if (t[i].chip === "acpitz") return t[i]
    return null
}
function gpuOf(sample, arg) {
    var g = sample.gpus || []
    for (var i = 0; i < g.length; ++i) if (g[i].id === arg) return g[i]
    if (arg === "integrated" || arg === "dedicated") for (i = 0; i < g.length; ++i) if (g[i].kind === arg) return g[i]
    return arg ? null : (g[0] || null)
}
function batteryOf(sample, arg) {
    var b = sample.battery || []
    for (var i = 0; i < b.length; ++i) if (b[i].name === arg) return b[i]
    return arg ? null : (b[0] || null)
}
var BATTERY_STATES = {Charging: "Cargando", Discharging: "Descargando", Full: "Completa", "Not charging": "Sin cargar", Unknown: "Desconocido"}
// sample: collector document; ctx: {hello, rory}
function resolve(sample, id, arg, ctx) {
    var m = metric(id)
    if (!m) return result(null, "na", {note: "Métrica desconocida"})
    if (!sample) return result(null, "waiting")
    var i, list
    switch (id) {
    case "cpu.total": return result(sample.cpu ? sample.cpu.total : null, "ok", {max: 100})
    case "cpu.core":
        list = sample.cpu ? sample.cpu.threads : []
        i = parseInt(arg || "0", 10)
        return result(Number.isInteger(i) && i >= 0 && i < list.length ? list[i] : null, "ok", {max: 100})
    case "cpu.freq":
        list = (sample.cpu ? sample.cpu.freq : []).filter(function (f) { return f })
        return result(list.length ? list.reduce(function (a, b) { return a + b }, 0) / list.length : null, "ok",
            {max: ctx && ctx.hello && ctx.hello.cpu ? ctx.hello.cpu.freqMax : null})
    case "cpu.freqCore":
        list = sample.cpu ? sample.cpu.freq : []
        i = parseInt(arg || "0", 10)
        return result(Number.isInteger(i) && i >= 0 && i < list.length ? list[i] : null, "ok",
            {max: ctx && ctx.hello && ctx.hello.cpu ? ctx.hello.cpu.freqMax : null})
    case "cpu.temp": var ct = cpuTemp(sample); return result(ct ? ct.value : null, "ok", {max: ct && ct.crit ? ct.crit : 100})
    case "cpu.load": return result(sample.cpu && sample.cpu.load ? sample.cpu.load[0] : null, "ok",
        {max: ctx && ctx.hello && ctx.hello.cpu ? ctx.hello.cpu.threads : null})
    case "cpu.power":
        return result(sample.power ? sample.power.cpu : null, "ok",
            {note: ctx && ctx.hello && ctx.hello.rapl === false ? "El sistema no permite leer el consumo (RAPL) sin privilegios" : ""})
    case "temp.sensor":
        list = sample.temps || []
        for (i = 0; i < list.length; ++i) if (list[i].chip + ":" + list[i].label === arg) return result(list[i].value, "ok", {max: list[i].crit || 100})
        return result(null, "na")
    case "disk.temp":
        list = sample.temps || []
        var best = null
        for (i = 0; i < list.length; ++i) if (list[i].disk && list[i].disk === arg && (!best || /composite/i.test(list[i].label))) best = list[i]
        return result(best ? best.value : null, "ok", {max: best && best.crit ? best.crit : 80, note: best ? "" : "Este disco no informa su temperatura"})
    }
    if (m.group === "GPU") {
        var g = gpuOf(sample, arg)
        if (!g) return result(null, "na", {note: "GPU no encontrada"})
        // A suspended GPU is never queried: its values are unknown, not zero.
        if (g.state === "suspended") return result(null, "suspended", {key: "suspended", note: g.utilSource || "GPU en reposo"})
        if (g.state === "unavailable") return result(null, "na", {note: g.note || ""})
        switch (id) {
        case "gpu.util": return result(g.util, "ok", {max: 100, key: "active", note: g.utilSource || ""})
        case "gpu.freq": return result(g.freq, "ok", {max: g.freqMax, key: "active"})
        case "gpu.temp": return result(g.temp, "ok", {max: 100, key: "active"})
        case "gpu.vram": return result(g.memTotal ? g.memUsed / g.memTotal * 100 : null, "ok", {max: 100, key: "active", note: g.memTotal ? "" : g.note || ""})
        case "gpu.vramUsed": return result(g.memUsed, "ok", {max: g.memTotal, key: "active", note: g.memTotal ? "" : g.note || ""})
        case "gpu.power": return result(g.power, "ok", {key: "active", note: g.power === null || g.power === undefined ? (g.note || "Sin sensor de consumo") : ""})
        }
    }
    var mem = sample.mem || {}
    switch (id) {
    case "mem.percent": return result(mem.total ? mem.used / mem.total * 100 : null, "ok", {max: 100})
    case "mem.used": return result(mem.total ? mem.used : null, "ok", {max: mem.total || null})
    case "mem.available": return result(mem.total ? mem.available : null, "ok", {max: mem.total || null})
    case "mem.total": return result(mem.total || null, "ok", {max: mem.total || null})
    case "swap.percent": return result(mem.swapTotal ? mem.swapUsed / mem.swapTotal * 100 : null, "ok", {max: 100, note: mem.swapTotal ? "" : "Sin swap"})
    case "swap.used": return result(mem.swapTotal ? mem.swapUsed : null, "ok", {max: mem.swapTotal || null, note: mem.swapTotal ? "" : "Sin swap"})
    }
    if (m.cat === "fs") {
        list = sample.fs || []
        var f = null
        for (i = 0; i < list.length; ++i) if (list[i].mount === (arg || "/")) f = list[i]
        if (!f) return result(null, "na", {note: "Punto de montaje no encontrado"})
        switch (id) {
        case "fs.percent": return result(f.total ? f.used / f.total * 100 : null, "ok", {max: 100})
        case "fs.used": return result(f.used, "ok", {max: f.total})
        case "fs.avail": return result(f.avail, "ok", {max: f.total})
        case "fs.total": return result(f.total, "ok", {max: f.total})
        }
    }
    if (m.cat === "disk") {
        list = (sample.disks || []).concat(sample.parts || [])
        var dsum = null
        for (i = 0; i < list.length; ++i) {
            if (arg ? list[i].name !== arg : !!list[i].parent) continue
            dsum = (dsum || 0) + (id === "disk.read" ? list[i].read : list[i].write)
        }
        return result(dsum, "ok", {note: dsum === null ? "Disco no encontrado" : ""})
    }
    if (m.cat === "net") {
        list = sample.net || []
        var nsum = null, field = id.slice(4)
        for (i = 0; i < list.length; ++i) {
            if (arg ? list[i].name !== arg : !list[i].up) continue
            nsum = (nsum || 0) + list[i][field]
        }
        if (nsum === null && !arg) nsum = 0
        return result(nsum, "ok", {note: nsum === null ? "Interfaz no encontrada" : ""})
    }
    if (m.cat === "battery") {
        var b = batteryOf(sample, arg)
        if (!b) return result(null, "na", {note: "Sin batería"})
        switch (id) {
        case "bat.percent": return result(b.capacity, "ok", {max: 100, key: b.status})
        case "bat.state": return result(null, "ok", {key: b.status, text: BATTERY_STATES[b.status] || b.status})
        case "bat.power": return result(b.power, "ok", {key: b.status})
        case "bat.time":
            // Only meaningful while discharging; otherwise there is no estimate.
            return result(b.remaining, "ok", {key: b.status, note: b.remaining === null ? "Solo hay estimación al descargar" : ""})
        }
    }
    switch (id) {
    case "sys.uptime": return result(sample.uptime, "ok")
    case "sys.procs": return result(sample.procCount, "ok")
    case "sys.fan":
        list = sample.fans || []
        if (!list.length) return result(null, "na", {note: "El sistema no expone ningún ventilador"})
        for (i = 0; i < list.length; ++i) if (!arg || list[i].chip + ":" + list[i].label === arg) return result(list[i].rpm, "ok")
        return result(null, "na")
    case "rory.cpu":
        var r = ctx && ctx.rory
        return r ? result(r.total.cpu, "ok", {max: 100}) : result(null, "waiting")
    case "rory.mem":
        var rm = ctx && ctx.rory
        return rm ? result(rm.total.rss, "ok") : result(null, "waiting")
    }
    return result(null, "na")
}
// Choices for the argument of a metric, from the collector's hello and last sample.
function argChoices(id, hello, sample) {
    var m = metric(id), out = [], i
    if (!m || !m.arg) return out
    switch (m.arg) {
    case "thread":
        var n = hello && hello.cpu ? hello.cpu.threads : (sample && sample.cpu ? sample.cpu.threads.length : 0)
        for (i = 0; i < n; ++i) out.push({id: String(i), name: "Hilo " + i})
        break
    case "gpu":
        var g = sample ? sample.gpus : (hello ? hello.gpus : [])
        for (i = 0; i < (g || []).length; ++i)
            out.push({id: g[i].id, name: (g[i].name || g[i].vendor) + (g[i].kind === "integrated" ? " (integrada)" : " (dedicada)")})
        break
    case "sensor":
        var t = sample ? sample.temps : []
        for (i = 0; i < (t || []).length; ++i) out.push({id: t[i].chip + ":" + t[i].label, name: t[i].group + " · " + t[i].label})
        break
    case "mount":
        var f = sample ? sample.fs : []
        for (i = 0; i < (f || []).length; ++i) out.push({id: f[i].mount, name: f[i].mount + " (" + f[i].device + ")"})
        break
    case "block":
        out.push({id: "", name: "Todos los discos"})
        var d = sample ? (sample.disks || []).concat(sample.parts || []) : []
        for (i = 0; i < d.length; ++i) out.push({id: d[i].name, name: d[i].parent ? d[i].name + " (partición de " + d[i].parent + ")" : d[i].name + " (disco)"})
        break
    case "disk":
        var dd = sample ? sample.disks || [] : []
        for (i = 0; i < dd.length; ++i) out.push({id: dd[i].name, name: dd[i].name})
        break
    case "iface":
        out.push({id: "", name: "Todas las conectadas"})
        var nn = sample ? sample.net || [] : []
        for (i = 0; i < nn.length; ++i) out.push({id: nn[i].name, name: nn[i].name + (nn[i].up ? "" : " (desconectada)")})
        break
    case "battery":
        var bb = sample ? sample.battery || [] : []
        for (i = 0; i < bb.length; ++i) out.push({id: bb[i].name, name: bb[i].name + (bb[i].model ? " · " + bb[i].model : "")})
        break
    case "fan":
        var ff = sample ? sample.fans || [] : []
        for (i = 0; i < ff.length; ++i) out.push({id: ff[i].chip + ":" + ff[i].label, name: ff[i].chip + " · " + ff[i].label})
        break
    }
    return out
}
// Collector categories a design needs (only visible indicators and texts with values).
function needs(doc) {
    var set = {}, list = []
    if (!doc) return list
    for (var i = 0; i < doc.elements.length; ++i) {
        var e = doc.elements[i]
        if (!e.visible) continue
        if (e.kind === "metric") { var m = metric(e.metric); if (m) set[m.cat] = true }
        if (e.kind === "text") { var toks = tokens(e.text); for (var j = 0; j < toks.length; ++j) { var tm = metric(toks[j].metric); if (tm) set[tm.cat] = true } }
    }
    for (var c in set) list.push(c)
    list.sort()
    return list
}

// ------------------------------------------------------------------ formatting
// Same output as the original monitor (SysMonService.bytes/pct/duration) by default.
function bytesText(value, perSecond, unit, decimals, compact) {
    if (value === null || value === undefined) return null
    var bin = ["B", "KiB", "MiB", "GiB", "TiB"], si = ["B", "kB", "MB", "GB", "TB"]
    var v = value, i = 0, list = bin, base = 1024
    if (unit && unit !== "auto") {
        list = si.indexOf(unit) >= 0 ? si : bin
        base = list === si ? 1000 : 1024
        i = Math.max(0, list.indexOf(unit))
        v = value / Math.pow(base, i)
    } else {
        while (v >= 1024 && i < bin.length - 1) { v /= 1024; i++ }
    }
    var num = decimals >= 0 && (unit && unit !== "auto" || decimals > 0) ? v.toFixed(decimals)
        : (v >= 100 || i === 0 ? String(Math.round(v)) : v.toFixed(1))
    if (compact && num.indexOf(".") >= 0) num = String(parseFloat(num))
    return {num: num, unit: list[i] + (perSecond ? "/s" : "")}
}
function durationText(seconds) {
    if (seconds === null || seconds === undefined) return null
    var d = Math.floor(seconds / 86400), h = Math.floor(seconds % 86400 / 3600), m = Math.floor(seconds % 3600 / 60)
    return (d ? d + " d " : "") + (d || h ? h + " h " : "") + m + " min"
}
function compactNumber(v, decimals) {
    var a = Math.abs(v), s = ["", "k", "M", "G", "T"], i = 0
    while (a >= 1000 && i < s.length - 1) { a /= 1000; v /= 1000; i++ }
    return parseFloat(v.toFixed(decimals)).toString() + s[i]
}
// Text parts of a resolved value: {num, unit, state}. `e` gives decimals,
// compact, custom unit and the texts of the special states.
function format(res, id, e) {
    var m = metric(id) || {unit: "count"}
    var d = e ? e.decimals : 0
    if (res.state === "waiting") return {num: e ? e.waitingText : "…", unit: "", state: "waiting"}
    if (res.state === "suspended") return {num: e ? e.suspendedText : "Reposo", unit: "", state: "suspended"}
    if (m.unit === "state") return res.text ? {num: res.text, unit: "", state: "ok"} : {num: e ? e.naText : "N/D", unit: "", state: "na"}
    if (res.state === "na" || res.v === null) return {num: e ? e.naText : "N/D", unit: "", state: "na"}
    var v = res.v, out
    switch (m.unit) {
    case "percent": out = {num: e && e.compact ? parseFloat(v.toFixed(d)).toString() : (d ? v.toFixed(d) : String(Math.round(v))), unit: "%"}; break
    case "bytes": out = bytesText(v, false, e ? e.byteUnit : "auto", e && (e.byteUnit !== "auto" || d) ? d : -1, e && e.compact); break
    case "rate": out = bytesText(v, true, e ? e.byteUnit : "auto", e && (e.byteUnit !== "auto" || d) ? d : -1, e && e.compact); break
    case "temp": out = {num: e && e.compact ? parseFloat(v.toFixed(d)).toString() : (d ? v.toFixed(d) : String(Math.round(v))), unit: "°C"}; break
    case "freq":
        out = e && e.compact && v >= 1000 ? {num: parseFloat((v / 1000).toFixed(Math.max(1, d))).toString(), unit: "GHz"}
            : {num: d ? v.toFixed(d) : String(Math.round(v)), unit: "MHz"}
        break
    case "power": out = {num: v.toFixed(d || 1), unit: "W"}; break
    case "duration": out = {num: durationText(v), unit: ""}; break
    case "rpm": out = {num: String(Math.round(v)), unit: "RPM"}; break
    case "load": out = {num: v.toFixed(d || 2), unit: ""}; break
    default: out = {num: e && e.compact ? compactNumber(v, d) : (d ? v.toFixed(d) : String(Math.round(v))), unit: ""}
    }
    if (e && e.unit) out.unit = e.unit
    out.state = "ok"
    return out
}
// "42 %": value text with the unit inline (original monitor style).
function valueText(parts, e) {
    if (parts.state !== "ok" || !parts.unit || (e && e.unitMode !== "inline")) return parts.num
    return parts.num + " " + parts.unit
}
// Texts with values: "Red  ↓ {net.rx}  ↑ {net.tx:wlp3s0}". "{rory.cpu|1}" sets the
// decimals of one value; "[ · {bat.power}]" is left out when its values are
// missing or zero.
var TOKEN = /\{([a-z]+\.[a-zA-Z]+)(?::([^}|]*))?(?:\|(\d))?\}/g
function tokens(text) {
    var out = [], m
    TOKEN.lastIndex = 0
    while ((m = TOKEN.exec(text || "")) !== null)
        if (metric(m[1])) out.push({metric: m[1], arg: m[2] || "", decimals: m[3] === undefined ? -1 : parseInt(m[3], 10), index: m.index, length: m[0].length})
    return out
}
function fillPlain(text, sample, ctx, e, flags) {
    var toks = tokens(text)
    if (!toks.length) return text
    var out = "", last = 0
    for (var i = 0; i < toks.length; ++i) {
        var t = toks[i], res = resolve(sample, t.metric, t.arg, ctx)
        if (res.state === "waiting") flags.waiting = true
        if (res.state === "ok" && res.v) flags.any = true
        var opts = e
        if (t.decimals >= 0 && e) { opts = copy(e); opts.decimals = t.decimals }
        out += text.slice(last, t.index) + valueText(format(res, t.metric, opts), opts)
        last = t.index + t.length
    }
    return out + text.slice(last)
}
// Result text, or e.waitingText while some value has not arrived yet (when set).
function fillTokens(text, sample, ctx, e) {
    var flags = {waiting: false, any: false}
    var out = String(text || "").replace(/\[([^\[\]]*)\]/g, function (all, inner) {
        if (!tokens(inner).length) return all
        var f = {waiting: false, any: false}
        var filled = fillPlain(inner, sample, ctx, e, f)
        if (f.waiting) flags.waiting = true
        return f.any ? filled : ""
    })
    out = fillPlain(out, sample, ctx, e, flags)
    if (flags.waiting && e && e.waitingText) return e.waitingText
    return out
}

// ------------------------------------------------------------------ thresholds
// Band index of value v (bands sorted by "from"); the first band also covers
// everything below it. With hysteresis h the previous band is kept until the
// value leaves it by more than h: rising needs v >= from, falling v < from - h.
function band(bands, v, prev, h) {
    if (!bands.length || v === null || v === undefined) return -1
    var raw = 0
    for (var i = 0; i < bands.length; ++i) if (v >= bands[i].from) raw = i
    if (prev === undefined || prev < 0 || prev >= bands.length || !h) return raw
    if (raw > prev) return raw
    if (raw < prev) {
        // Falling: stay in prev until v < from(prev) - h, then settle on the band that v really is in.
        if (v >= bands[prev].from - h) return prev
    }
    return raw
}
function bandColor(bands, index, v, blend) {
    if (index < 0) return null
    if (!blend || index >= bands.length - 1) return bands[index].color
    var a = bands[index], b = bands[index + 1]
    var t = clamp((v - a.from) / Math.max(1e-9, b.from - a.from), 0, 1)
    return Clock.mix(a.color, b.color, t)
}
// Threshold trigger with re-arm by hysteresis. state = {armed}
function crossing(kind, v, threshold, h, state) {
    if (v === null || v === undefined) return false
    if (kind === "above") {
        if (state.armed !== false && v >= threshold) { state.armed = false; return true }
        if (v < threshold - h) state.armed = true
        return false
    }
    if (state.armed !== false && v < threshold) { state.armed = false; return true }
    if (v >= threshold + h) state.armed = true
    return false
}

// ------------------------------------------------------------------ colours
// Clock colour engine; "value" mode is resolved by the caller through bands.
function colors(e, count, ep) {
    if (e.color.mode === "value") return {single: e.fill.color, chars: null, gradient: null}
    // The clock calls "char" what the monitor calls "segment" (one colour per segment or bar).
    var c = copy(e.color)
    c.scope = c.scope === "segment" ? "char" : "element"
    return Clock.colors({id: e.id, fill: e.fill, color: c}, count, ep)
}
function epoch(change, interval, nowMs, samples) {
    if (change === "sample") return samples
    return Clock.epoch(change, interval, nowMs, 0)
}

// ------------------------------------------------------------------ animations
function presetAnimation(id, params) {
    var own = find(PRESETS, id)
    if (own && own.clock) return Clock.presetAnimation(id, params)
    var I = params.intensity, e = params.easing, tracks = []
    function k(t, v, ez) { return {t: t, v: v, ease: ez || e} }
    switch (id) {
    case "colorShift":
        // "tint" mixes the indicator's own colours toward params.color and back.
        tracks.push({target: "", prop: "tint", keys: [k(0, 0), k(0.5, Math.min(1, I)), k(1, 0)]})
        break
    case "expand": tracks.push({target: "", prop: "scale", keys: [k(0, 1), k(0.35, 1 + 0.3 * I), k(0.65, 1 + 0.3 * I), k(1, 1)]}); break
    case "glow": tracks.push({target: "", prop: "neon", keys: [k(0, 0), k(0.2, 1.2 * I), k(1, 0)]}); break
    }
    return {id: "preset:" + id, name: own ? own.name : id, duration: params.duration, loop: false, tracks: tracks,
        tintColor: params.color || "#ff1a1a"}
}
// Clock overlays plus the monitor's tint channel.
function overlay() { var o = Clock.overlay(); o.tint = 0; o.tintColor = ""; return o }
function evaluate(anim, t, targets, out) {
    var plain = {id: anim.id, tracks: []}, i, j
    for (i = 0; i < anim.tracks.length; ++i) {
        var tr = anim.tracks[i]
        if (tr.prop !== "tint") { plain.tracks.push(tr); continue }
        var v = Clock.sampleTrack(tr, t, false)
        if (v === null) continue
        var ids = tr.target === "" ? targets : [tr.target]
        for (j = 0; j < ids.length; ++j) {
            if (!out[ids[j]]) out[ids[j]] = overlay()
            if (v > out[ids[j]].tint) { out[ids[j]].tint = v; out[ids[j]].tintColor = anim.tintColor || "#ff1a1a" }
        }
    }
    // Clock.evaluate creates its own overlays: give them the tint fields afterwards.
    Clock.evaluate(plain, t, targets, out)
    for (var id in out) if (out[id].tint === undefined) { out[id].tint = 0; out[id].tintColor = "" }
    return out
}
function effectiveDuration(anim, assignment) { return Clock.effectiveDuration(anim, assignment) }
function sampleTrack(track, t, isColorProp) { return Clock.sampleTrack(track, t, isColorProp) }
function resolveAnimation(doc, assignment) {
    if (assignment.anim.indexOf("custom:") === 0) return find(doc.animations, assignment.anim.slice(7))
    return presetAnimation(assignment.anim, assignment.params)
}

// ------------------------------------------------------------------ files
// Every import is plain JSON validated field by field: nothing is executed.
function exportProfile(name, doc) { return JSON.stringify({format: "rory-monitor-profile", version: VERSION, name: name, design: doc}, null, 1) }
function readProfile(text) {
    if (typeof text !== "string" || text.length > 8 * 1024 * 1024) throw new Error("Archivo demasiado grande")
    var raw = JSON.parse(text)
    if (!raw || raw.format !== "rory-monitor-profile" || !raw.design || typeof raw.design !== "object")
        throw new Error("El archivo no es un perfil de Rory System Monitor Studio")
    return {name: typeof raw.name === "string" && raw.name.trim() ? raw.name.trim().slice(0, 80) : "Perfil importado",
        design: normalize(raw.design)}
}
function exportAnimation(anim) { return JSON.stringify({format: "rory-monitor-animation", version: VERSION, animation: anim}, null, 1) }
function importAnimation(text, doc) {
    if (typeof text !== "string" || text.length > 4 * 1024 * 1024) throw new Error("Archivo demasiado grande")
    var raw = JSON.parse(text)
    // Animations exported from Rory Clock Studio are accepted as well.
    if (!raw || (raw.format !== "rory-monitor-animation" && raw.format !== "rory-clock-animation")) throw new Error("El archivo no es una animación de Rory")
    var src = copy(raw.animation || {})
    src.id = "tmp1"
    var a = normalizeAnimation(src)
    if (!a) throw new Error("Animación inválida")
    a.id = newId(doc, "a")
    a.tracks.forEach(function (t) { if (t.target && !find(doc.elements, t.target)) t.target = "" })
    return a
}

// ------------------------------------------------------------------ layout
function snap(value, candidates, threshold) { return Clock.snap(value, candidates, threshold) }

// Value at a dotted path ("labels.value.size"), or undefined.
function getPath(o, path) {
    var parts = path.split("."), v = o
    for (var i = 0; i < parts.length && v !== null && v !== undefined; ++i) v = v[parts[i]]
    return v
}

// Size and label placement that suit a representation (new indicators and
// "another representation of this metric").
function applyView(n, view) {
    n.view = view
    var round = view === "ring" || view === "arc" || view === "segarc" || view === "needle"
    n.width = round ? 120 : view === "vbar" ? 18 : view === "color" ? 40 : isHistory(view) ? 200 : view === "text" ? 60 : 160
    n.height = round ? 120 : view === "vbar" ? 110 : view === "color" ? 40 : isHistory(view) ? 60 : view === "segments" ? 14 : view === "text" ? 20 : 10
    var v = n.labels.value, name = n.labels.name
    v.align = "left"; name.align = "left"; v.dx = 0; name.dx = 0; name.dy = -18; v.visible = true
    if (round) {
        v.align = "center"; v.dx = n.width / 2; v.dy = n.height / 2 - 14; v.size = 20
        name.align = "center"; name.dx = n.width / 2; name.dy = n.height / 2 + 12
        if (view === "needle") { v.dy = n.height * 0.62; name.dy = n.height * 0.62 + 26 }
    } else if (view === "text") {
        v.size = 22; v.dy = 0
    } else if (view === "vbar") {
        v.align = "center"; v.dx = n.width / 2; v.dy = n.height + 4
        name.align = "center"; name.dx = n.width / 2
    } else if (view === "color") {
        v.visible = false; n.color.mode = "value"
    } else {
        v.dx = n.width + 8; v.dy = n.height / 2 - 11
    }
    if (view === "segments" || view === "segarc") { n.color.mode = "value"; n.color.scope = "segment" }
    if (view === "segarc") n.gap = 4
    if (isHistory(view)) { v.dx = n.width; v.align = "right"; v.dy = -20; n.history.grid = true }
    return n
}
