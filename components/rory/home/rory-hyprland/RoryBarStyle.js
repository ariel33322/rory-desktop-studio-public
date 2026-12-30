.pragma library
// Customization of RoryBar, the main top bar. Every default reproduces the
// original look and timing, so a missing or partial document changes nothing.
// Colors are stored per theme ("" = original color of that theme).

const statusModules = ["network", "bluetooth", "audio", "battery", "notifications", "clock", "power"]
const moduleLabels = {
    network: "Red", bluetooth: "Bluetooth", audio: "Audio", battery: "Batería",
    notifications: "Notificaciones", clock: "Hora y fecha", power: "Energía"
}
const moduleSymbols = {
    network: "wifi", bluetooth: "bluetooth", audio: "volume", battery: "battery",
    notifications: "bell", clock: "clock", power: "power"
}
// Click actions that RoryBar already implements for each indicator.
const actionLabels = {
    auto: "Automático (centro de control si está activo)", center: "Abrir el centro de control",
    panel: "Abrir su panel", mute: "Silenciar o activar el sonido", none: "No hacer nada",
    monitor: "Abrir el monitor del sistema"
}
const actions = {
    network: ["auto", "center", "panel", "none"],
    bluetooth: ["auto", "center", "panel", "none"],
    audio: ["auto", "center", "panel", "mute", "none"],
    battery: ["panel", "center", "monitor", "none"],
    notifications: ["panel", "none"],
    clock: ["none", "center", "monitor"],
    power: ["panel", "none"]
}
const easings = ["cubic", "quint", "sine", "back", "linear"]
const easingLabels = ["Suave (original)", "Muy suave", "Senoidal", "Con rebote", "Lineal"]
const iconAnimations = ["none", "fade", "rise", "pop"]
const iconAnimationLabels = ["Sin animación", "Aparecer", "Subir", "Crecer"]
const afterPanelModes = ["delay", "immediate"]
const colorKeys = ["background", "border", "innerBorder", "icon", "text", "hover", "selected", "selectedBorder"]
const colorLabels = {
    background: "Fondo", border: "Borde", innerBorder: "Borde interior", icon: "Iconos", text: "Texto",
    hover: "Fondo al pasar el cursor", selected: "Fondo del elemento seleccionado", selectedBorder: "Borde del elemento seleccionado"
}
// Original colors, used to show the current value in the editor.
const originals = {
    crimson: {background: "#0c090d", border: "#b1162e", innerBorder: "#810f25", icon: "#ff6676", text: "#f4edef",
        hover: "#34212a", selected: "#421725", selectedBorder: "#ba4255"},
    sakura: {background: "#25101e", border: "#ff5b9a", innerBorder: "#f02f7e", icon: "#ff9dc3", text: "#f7c7da",
        hover: "#422238", selected: "#5a2142", selectedBorder: "#ff5b9a"}
}

const limits = {
    iconSize: [12, 32], buttonSize: [24, 48], statusSpacing: [0, 24], scale: [.5, 2],
    workspaceSize: [20, 40], workspaceText: [9, 22], workspaceSpacing: [0, 20],
    titleSize: [9, 22], clockSize: [10, 26], dateSize: [7, 16],
    hoverMs: [0, 400], hoverScale: [1, 1.3],
    opacity: [.2, 1], radius: [0, 22], borderWidth: [0, 4], padding: [16, 120],
    height: [30, 64], sideMargin: [0, 400], ornaments: [0, 1],
    openMs: [0, 900], closeMs: [0, 900], ornamentMs: [0, 1200], speed: [.4, 2.5],
    offset: [0, 1], fade: [0, 1], iconStagger: [0, 90],
    sensor: [1, 12], revealDelay: [0, 1000], hideDelay: [0, 3000], keepMargin: [0, 40],
    panelOpenMs: [0, 500], panelCloseMs: [0, 500], hoverOpenDelay: [150, 1200]
}

function defaults() {
    return {
        // Iconos y módulos
        showWorkspaces: true, showWindowIcon: true, showWindowTitle: true, showOrnament: true,
        showNetwork: true, showBluetooth: true, showAudio: true, showBattery: true,
        showClock: true, showDate: true, showPower: true, showSeparators: true,
        showUpdates: false,   // Rory Update Center: opcional, apagado de fábrica (junto a la campana)
        order: statusModules.slice(),
        actions: {network: "auto", bluetooth: "auto", audio: "auto", battery: "panel",
            notifications: "panel", clock: "none", power: "panel"},
        audioWheel: false, hoverOpen: false, hoverOpenDelay: 350,
        iconSize: 21, buttonSize: 34, statusSpacing: 8,
        // Escala de las partes de la barra principal en el motor modular (1 = tamaño de los ajustes).
        scale: 1,
        workspaceSize: 28, workspaceText: 15, workspaceSpacing: 7,
        titleSize: 14, clockSize: 17, dateSize: 10,
        hoverMs: 120, hoverScale: 1,
        // Apariencia
        colors: {crimson: {}, sakura: {}},
        opacity: 1, radius: 10, borderWidth: 1, innerBorder: true, padding: 42,
        height: 44, sideMargin: 24, ornaments: 1, corners: true,
        // Animaciones
        animate: true, openMs: 210, closeMs: 160, ornamentMs: 390, easing: "cubic", speed: 1,
        offset: 1, fade: 0, icons: "none", iconStagger: 28, ornamentGrowth: true, hoverAnimation: true,
        // Comportamiento
        autohide: true, reserveSpace: false, hideFullscreen: false,
        sensor: 2, revealDelay: 0, hideDelay: 380, keepMargin: 10,
        afterPanel: "delay", panelOpenMs: 170, panelCloseMs: 140, flashOnWorkspace: false
    }
}

// Keys restored by each "Restaurar" button. Colors are restored per theme.
const categories = {
    modules: ["showWorkspaces", "showWindowIcon", "showWindowTitle", "showOrnament", "showNetwork",
        "showBluetooth", "showAudio", "showBattery", "showClock", "showDate", "showPower", "showSeparators", "showUpdates",
        "order", "actions", "audioWheel", "hoverOpen", "hoverOpenDelay", "iconSize", "buttonSize", "scale",
        "statusSpacing", "workspaceSize", "workspaceText", "workspaceSpacing", "titleSize", "clockSize",
        "dateSize", "hoverMs", "hoverScale"],
    appearance: ["opacity", "radius", "borderWidth", "innerBorder", "padding", "height", "sideMargin",
        "ornaments", "corners"],
    animation: ["animate", "openMs", "closeMs", "ornamentMs", "easing", "speed", "offset", "fade",
        "icons", "iconStagger", "ornamentGrowth", "hoverAnimation"],
    behavior: ["autohide", "reserveSpace", "hideFullscreen", "sensor", "revealDelay", "hideDelay",
        "keepMargin", "afterPanel", "panelOpenMs", "panelCloseMs", "flashOnWorkspace"]
}

// Animation presets. "Discreto" is the original timing.
const presets = {
    discreet: {animate: true, openMs: 210, closeMs: 160, ornamentMs: 390, easing: "cubic", speed: 1,
        offset: 1, fade: 0, icons: "none", ornamentGrowth: true, hoverAnimation: true},
    soft: {animate: true, openMs: 320, closeMs: 220, ornamentMs: 520, easing: "quint", speed: 1,
        offset: .55, fade: .85, icons: "fade", iconStagger: 30, ornamentGrowth: true, hoverAnimation: true},
    lively: {animate: true, openMs: 260, closeMs: 150, ornamentMs: 420, easing: "back", speed: 1,
        offset: .7, fade: .4, icons: "pop", iconStagger: 36, ornamentGrowth: true, hoverAnimation: true},
    quick: {animate: true, openMs: 120, closeMs: 90, ornamentMs: 200, easing: "cubic", speed: 1.3,
        offset: .35, fade: .6, icons: "none", ornamentGrowth: true, hoverAnimation: true},
    off: {animate: false, icons: "none", ornamentGrowth: false, hoverAnimation: false}
}

function copy(value) { return JSON.parse(JSON.stringify(value)) }

// Medidas de las partes multiplicadas por la escala (solo para dibujar; nunca se guarda).
const scaledKeys = ["iconSize", "buttonSize", "workspaceSize", "workspaceText", "workspaceSpacing", "titleSize", "clockSize", "dateSize"]
function scaleOf(style) { const k = style && typeof style.scale === "number" ? style.scale : 1; return Math.max(limits.scale[0], Math.min(limits.scale[1], k)) }
function scaled(style, k) {
    if (k === 1) return style
    const out = Object.assign({}, style)
    for (const key of scaledKeys) out[key] = Math.max(1, Math.round(style[key] * k))
    return out
}
function isColor(value) { return value === "" || /^#[0-9a-f]{6}$/i.test(value) }

// Validates one value. Returns the normalized value or throws.
function check(key, value) {
    const base = defaults()
    if (!(key in base)) throw new Error("Ajuste de RoryBar desconocido: " + key)
    const reference = base[key]
    if (key === "order") {
        if (!Array.isArray(value) || value.length !== statusModules.length
            || new Set(value).size !== statusModules.length || value.some(id => !statusModules.includes(id)))
            throw new Error("Orden de módulos inválido")
        return value.slice()
    }
    if (key === "actions") {
        if (!value || typeof value !== "object" || Array.isArray(value)) throw new Error("Acciones inválidas")
        const result = Object.assign({}, reference)
        for (const id of Object.keys(value)) {
            if (!actions[id] || !actions[id].includes(value[id])) throw new Error("Acción no disponible: " + id)
            result[id] = value[id]
        }
        return result
    }
    if (key === "colors") {
        if (!value || typeof value !== "object" || Array.isArray(value)) throw new Error("Colores inválidos")
        const result = {crimson: {}, sakura: {}}
        for (const theme of Object.keys(value)) {
            if (!(theme in result)) throw new Error("Tema de color desconocido: " + theme)
            const entries = value[theme] || {}
            for (const name of Object.keys(entries)) {
                if (!colorKeys.includes(name) || !isColor(entries[name])) throw new Error("Color de RoryBar inválido: " + name)
                if (entries[name]) result[theme][name] = entries[name].toLowerCase()
            }
        }
        return result
    }
    if (typeof value !== typeof reference) throw new Error("Ajuste de RoryBar inválido: " + key)
    if (typeof reference === "number") {
        const range = limits[key]
        if (!Number.isFinite(value) || (range && (value < range[0] || value > range[1])))
            throw new Error("Ajuste de RoryBar fuera de rango: " + key)
        return value
    }
    if (key === "easing" && !easings.includes(value)) throw new Error("Curva de animación inválida")
    if (key === "icons" && !iconAnimations.includes(value)) throw new Error("Animación de iconos inválida")
    if (key === "afterPanel" && !afterPanelModes.includes(value)) throw new Error("Comportamiento inválido")
    return value
}

// Reads a stored document. Unknown or damaged entries fall back to their default,
// so an old or partial document never disables the bar.
function read(raw) {
    const value = typeof raw === "string" ? (raw ? JSON.parse(raw) : {}) : raw
    const result = defaults()
    if (!value || typeof value !== "object" || Array.isArray(value)) return result
    for (const key of Object.keys(result)) {
        if (value[key] === undefined) continue
        try { result[key] = check(key, value[key]) } catch (_) {}
    }
    return result
}

function edit(current, changes) {
    const next = Object.assign(copy(current), {})
    for (const key of Object.keys(changes)) next[key] = check(key, changes[key])
    return next
}

function reset(current, category, theme) {
    const base = defaults()
    const next = copy(current)
    if (category === "colors") next.colors[theme] = {}
    else for (const key of categories[category] || []) next[key] = copy(base[key])
    return next
}

function preset(current, name) {
    return edit(current, presets[name] || {})
}

// Background gradient of the bar: the original stops, or three stops derived
// from a custom color. "opacity" scales every stop's alpha.
const originalStops = {
    crimson: ["#ea11090e", "#e80c090d", "#f012090e"],
    sakura: ["#ea120b14", "#e825101e", "#f0120b14"]
}
function hex2(value) { return Math.round(Math.max(0, Math.min(255, value))).toString(16).padStart(2, "0") }
function stops(theme, custom, opacity) {
    const base = originalStops[theme === "sakura" ? "sakura" : "crimson"]
    if (!custom && opacity >= 1) return base
    return base.map((stop, index) => {
        const alpha = parseInt(stop.slice(1, 3), 16) * Math.max(0, Math.min(1, opacity))
        let rgb = stop.slice(3)
        if (custom) {
            const c = custom.replace("#", "")
            const k = index === 1 ? 1 : .55
            rgb = hex2(parseInt(c.slice(0, 2), 16) * k) + hex2(parseInt(c.slice(2, 4), 16) * k) + hex2(parseInt(c.slice(4, 6), 16) * k)
        }
        return "#" + hex2(alpha) + rgb
    })
}
