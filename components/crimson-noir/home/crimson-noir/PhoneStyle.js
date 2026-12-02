.pragma library
// Customization of the Crimson Noir phone launcher (~/crimson-noir).
// Studio (Super+P › Teléfono) edits one JSON document; the phone watches it and
// applies every change live. Every default reproduces the original phone, so a
// missing, partial or damaged document never changes or disables it.
//
// This file exists twice: rory-hyprland/PhoneStyle.js (canonical) and an
// identical copy in crimson-noir/, so each Quickshell process stays
// self-contained. tests/run-phone-tests.sh checks that both copies match.

const version = 1

const themes = ["crimson", "sakura"]
const themeModes = ["crimson", "sakura", "studio"]
const themeModeLabels = ["Crimson Original", "Sakura Pink", "Seguir el tema de Studio"]

const hAligns = ["left", "center", "right"]
const hAlignLabels = ["Izquierda", "Centro", "Derecha"]
const vAligns = ["top", "center", "bottom"]
const vAlignLabels = ["Arriba", "Centro", "Abajo"]

const easings = ["cubic", "quint", "expo", "back", "sine", "linear"]
const easingLabels = ["Suave (original)", "Muy suave", "Exponencial", "Con rebote", "Senoidal", "Lineal"]
const directions = ["auto", "bottom", "top", "left", "right", "none"]
const directionLabels = ["Desde el borde más cercano", "Desde abajo", "Desde arriba", "Desde la izquierda", "Desde la derecha", "En su sitio"]
const unlockStyles = ["slide", "fade", "zoom", "none"]
const unlockStyleLabels = ["Deslizar hacia arriba (original)", "Desvanecer", "Alejar", "Sin transición"]
const iconEffects = ["none", "fade", "rise", "pop", "cascade"]
const iconEffectLabels = ["Sin animación (original)", "Aparecer", "Subir", "Crecer", "Cascada diagonal"]
const pageEffects = ["slide", "fade", "depth", "none"]
const pageEffectLabels = ["Deslizar", "Fundido", "Profundidad", "Instantáneo"]
const drawerEffects = ["rise", "sheet", "fade", "zoom"]
const drawerEffectLabels = ["Elevarse (original)", "Hoja desde abajo", "Fundido", "Acercar"]
const hoverEffects = ["none", "grow", "lift", "glow"]
const hoverEffectLabels = ["Ninguno", "Crecer", "Elevarse", "Resplandor"]
const launchEffects = ["none", "pulse", "zoom"]
const launchEffectLabels = ["Ninguno (original)", "Pulso", "Acercar el icono"]
const launchTimings = ["after", "immediate"]
const launchTimingLabels = ["Al terminar de cerrarse (original)", "Al instante"]
const tileShapes = ["rounded", "circle", "squircle", "square", "none"]
const tileShapeLabels = ["Redondeado (original)", "Círculo", "Superelipse", "Cuadrado", "Sin fondo"]
const clockFormats = ["24", "12"]
const clockFormatLabels = ["24 horas", "12 horas"]
const drawerSorts = ["name", "usage", "recent"]
const drawerSortLabels = ["Alfabético", "Más usadas primero", "Usadas recientemente"]
const openTargets = ["home", "drawer"]
const openTargetLabels = ["Pantalla de inicio", "Cajón de aplicaciones"]

// Colors per theme. Stored overrides are #rrggbb; the original alpha of each
// role is kept, so a custom color never changes how transparent that part is.
const colorKeys = ["frame", "frameBorder", "screenTop", "screenMiddle", "screenBottom", "accent", "heading",
    "clock", "date", "label", "tile", "tileBorder", "dock", "dockBorder", "chip", "chipBorder",
    "drawer", "field", "fieldBorder", "panel", "panelBorder", "option", "shadow"]
const colorLabels = {
    frame: "Carcasa", frameBorder: "Borde de la carcasa", screenTop: "Pantalla · arriba",
    screenMiddle: "Pantalla · centro", screenBottom: "Pantalla · abajo", accent: "Acento",
    heading: "Títulos", clock: "Hora", date: "Fecha", label: "Nombres de las aplicaciones",
    tile: "Fondo de los iconos", tileBorder: "Borde de los iconos", dock: "Dock",
    dockBorder: "Borde del dock", chip: "Botones flotantes", chipBorder: "Borde de los botones flotantes",
    drawer: "Cajón de aplicaciones", field: "Campo de búsqueda", fieldBorder: "Borde del campo de búsqueda",
    panel: "Menús y carpetas", panelBorder: "Borde de menús y carpetas", option: "Opciones de los menús",
    shadow: "Sombra"
}
const colorGroups = [
    {id: "body", title: "Carcasa y pantalla", keys: ["frame", "frameBorder", "screenTop", "screenMiddle", "screenBottom", "shadow"]},
    {id: "text", title: "Textos y acento", keys: ["accent", "heading", "clock", "date", "label"]},
    {id: "icons", title: "Iconos y dock", keys: ["tile", "tileBorder", "dock", "dockBorder", "chip", "chipBorder"]},
    {id: "drawer", title: "Cajón, menús y carpetas", keys: ["drawer", "field", "fieldBorder", "panel", "panelBorder", "option"]}
]
// Original colors (#aarrggbb). Crimson is exactly the original phone.
const originals = {
    crimson: {
        frame: "#ff111111", frameBorder: "#ff650000", screenTop: "#ff350c1c", screenMiddle: "#ff190c16",
        screenBottom: "#ff0d090f", accent: "#fff04b64", heading: "#ffe44b65", clock: "#fffff1f4",
        date: "#ffdb9caa", label: "#ffffffff", tile: "#b8201720", tileBorder: "#704f2632",
        dock: "#bc09090c", dockBorder: "#805a1727", chip: "#b0101015", chipBorder: "#805d202a",
        drawer: "#fc09090d", field: "#ff27202a", fieldBorder: "#ff744050", panel: "#ff1a131b",
        panelBorder: "#ff9b344c", option: "#ff40202b", shadow: "#ff000000"
    },
    sakura: {
        frame: "#ff1c0d18", frameBorder: "#ffff5b9a", screenTop: "#ff4d1a3c", screenMiddle: "#ff25101e",
        screenBottom: "#ff120b14", accent: "#ffff5b9a", heading: "#ffff9dc3", clock: "#ffffe6f0",
        date: "#fff7c7da", label: "#fffff4f8", tile: "#b83a1832", tileBorder: "#70ff5b9a",
        dock: "#bc1a0c16", dockBorder: "#80ff5b9a", chip: "#b025101e", chipBorder: "#80f02f7e",
        drawer: "#fc120b14", field: "#ff2e1427", fieldBorder: "#ff873556", panel: "#ff25101e",
        panelBorder: "#ffff5b9a", option: "#ff422238", shadow: "#ff1a0010"
    }
}

const limits = {
    // General
    width: [220, 520], height: [420, 1000], scale: [.5, 1.6], marginX: [0, 600], marginY: [0, 400],
    // Apariencia
    radius: [0, 70], borderWidth: [0, 10], bezel: [0, 20], screenRadius: [0, 70],
    shadowBlur: [0, 1], shadowOpacity: [0, 1], shadowOffset: [0, 40],
    wallpaperDim: [0, .9], tileOpacity: [0, 1], dockOpacity: [0, 1], drawerOpacity: [.3, 1], chipOpacity: [0, 1],
    clockSize: [24, 96], dateSize: [8, 22], clockTop: [16, 140],
    // Iconos y aplicaciones
    columns: [2, 6], rows: [2, 7], tileSize: [28, 84], iconSize: [16, 72], tileRadius: [0, 42],
    labelSize: [7, 16], spacingX: [0, 40], spacingY: [0, 40], gridTop: [60, 360], gridSide: [0, 60],
    dockSize: [0, 6], dockIconSize: [20, 56], dockRadius: [0, 40], dockHeight: [44, 110],
    drawerColumns: [2, 6], drawerIconSize: [28, 84], folderColumns: [2, 5],
    // Animaciones
    openMs: [0, 2000], closeMs: [0, 1500], openRotation: [-360, 360], closeRotation: [-180, 180],
    openScale: [.3, 1.2], unlockMs: [0, 1200], iconMs: [60, 900], iconStagger: [0, 120],
    pageMs: [0, 900], drawerMs: [0, 900], folderMs: [0, 900], hoverScale: [1, 1.35], hoverMs: [0, 400],
    launchMs: [60, 600], speed: [.25, 3]
}

function defaults() {
    return {
        // General
        themeMode: "crimson", width: 300, height: 600, scale: 1, autoFit: true,
        hAlign: "center", vAlign: "bottom", marginX: 0, marginY: 12,
        // Apariencia (los colores se guardan por tema)
        colors: {crimson: {}, sakura: {}},
        radius: 38, borderWidth: 3, bezel: 4, screenRadius: 34,
        shadow: false, shadowBlur: .6, shadowOpacity: .55, shadowOffset: 10,
        wallpaperDim: 0, tileOpacity: 1, dockOpacity: 1, drawerOpacity: 1, chipOpacity: 1,
        showClock: true, showDate: true, clockFormat: "24", clockSize: 55, dateSize: 13, clockTop: 42,
        showWallpaperButton: true, showStatusBar: false,
        // Iconos y aplicaciones
        columns: 4, rows: 3, tileSize: 50, iconSize: 34, tileShape: "rounded", tileRadius: 14,
        showLabels: true, labelSize: 10, spacingX: 0, spacingY: 0, gridTop: 161, gridSide: 10,
        dockSize: 4, dockIconSize: 35, dockRadius: 23, dockHeight: 72, showDock: true, showPageDots: true,
        drawerColumns: 4, drawerIconSize: 50, folderColumns: 3, drawerLabelLines: true,
        // Animaciones
        animate: true, speed: 1, openMs: 590, closeMs: 340, openRotation: 180, closeRotation: 24,
        openScale: 1, openFade: true, direction: "auto", easing: "cubic",
        unlockStyle: "slide", unlockMs: 360, iconEffect: "none", iconMs: 260, iconStagger: 22,
        pageEffect: "slide", pageMs: 280, drawerEffect: "rise", drawerMs: 210, folderMs: 230,
        hoverEffect: "grow", hoverScale: 1.06, hoverMs: 120, launchEffect: "none", launchMs: 180,
        // Comportamiento
        lockScreen: true, closeOnFocusLoss: true, launchTiming: "after", openOn: "home",
        typeToSearch: true, enterLaunchesFirst: true, rememberPage: false, wheelPages: true,
        drawerSort: "name", showFavorites: true, showRecents: true, searchKeywords: true,
        folders: true, edgeFlip: true
    }
}

// Keys restored by each "Restaurar" button. Colors are restored per theme.
const categories = {
    general: ["themeMode", "width", "height", "scale", "autoFit", "hAlign", "vAlign", "marginX", "marginY"],
    appearance: ["radius", "borderWidth", "bezel", "screenRadius", "shadow", "shadowBlur", "shadowOpacity",
        "shadowOffset", "wallpaperDim", "tileOpacity", "dockOpacity", "drawerOpacity", "chipOpacity",
        "showClock", "showDate", "clockFormat", "clockSize", "dateSize", "clockTop", "showWallpaperButton",
        "showStatusBar"],
    icons: ["columns", "rows", "tileSize", "iconSize", "tileShape", "tileRadius", "showLabels", "labelSize",
        "spacingX", "spacingY", "gridTop", "gridSide", "dockSize", "dockIconSize", "dockRadius", "dockHeight",
        "showDock", "showPageDots", "drawerColumns", "drawerIconSize", "folderColumns", "drawerLabelLines"],
    animation: ["animate", "speed", "openMs", "closeMs", "openRotation", "closeRotation", "openScale", "openFade",
        "direction", "easing", "unlockStyle", "unlockMs", "iconEffect", "iconMs", "iconStagger", "pageEffect",
        "pageMs", "drawerEffect", "drawerMs", "folderMs", "hoverEffect", "hoverScale", "hoverMs",
        "launchEffect", "launchMs"],
    behavior: ["lockScreen", "closeOnFocusLoss", "launchTiming", "openOn", "typeToSearch", "enterLaunchesFirst",
        "rememberPage", "wheelPages", "drawerSort", "showFavorites", "showRecents", "searchKeywords",
        "folders", "edgeFlip"]
}

// Animation styles. "original" is the original timing of the phone.
const presets = {
    original: {animate: true, speed: 1, openMs: 590, closeMs: 340, openRotation: 180, closeRotation: 24,
        openScale: 1, openFade: true, direction: "auto", easing: "cubic", unlockStyle: "slide", unlockMs: 360,
        iconEffect: "none", pageEffect: "slide", drawerEffect: "rise", drawerMs: 210, launchEffect: "none"},
    elegant: {animate: true, speed: 1, openMs: 640, closeMs: 320, openRotation: 0, closeRotation: 0,
        openScale: .86, openFade: true, direction: "auto", easing: "quint", unlockStyle: "fade", unlockMs: 420,
        iconEffect: "rise", iconMs: 320, iconStagger: 18, pageEffect: "slide", drawerEffect: "sheet",
        drawerMs: 280, launchEffect: "zoom"},
    playful: {animate: true, speed: 1, openMs: 620, closeMs: 300, openRotation: -14, closeRotation: 18,
        openScale: .92, openFade: true, direction: "auto", easing: "back", unlockStyle: "zoom", unlockMs: 380,
        iconEffect: "pop", iconMs: 300, iconStagger: 26, pageEffect: "depth", drawerEffect: "zoom",
        drawerMs: 240, launchEffect: "pulse"},
    quick: {animate: true, speed: 1.6, openMs: 300, closeMs: 180, openRotation: 0, closeRotation: 0,
        openScale: 1, openFade: true, direction: "auto", easing: "cubic", unlockStyle: "fade", unlockMs: 180,
        iconEffect: "fade", iconMs: 160, iconStagger: 10, pageEffect: "fade", drawerEffect: "fade",
        drawerMs: 140, launchEffect: "none"},
    off: {animate: false, iconEffect: "none", launchEffect: "none", unlockStyle: "none"}
}
const presetIds = ["original", "elegant", "playful", "quick", "off"]
const presetLabels = ["Original", "Elegante", "Con vida", "Rápido", "Sin animaciones"]

const choices = {
    themeMode: themeModes, hAlign: hAligns, vAlign: vAligns, easing: easings, direction: directions,
    unlockStyle: unlockStyles, iconEffect: iconEffects, pageEffect: pageEffects, drawerEffect: drawerEffects,
    hoverEffect: hoverEffects, launchEffect: launchEffects, launchTiming: launchTimings, tileShape: tileShapes,
    clockFormat: clockFormats, drawerSort: drawerSorts, openOn: openTargets
}

function copy(value) { return JSON.parse(JSON.stringify(value)) }
function isColor(value) { return value === "" || /^#[0-9a-f]{6}$/i.test(value) }

// Validates one value. Returns the normalized value or throws.
function check(key, value) {
    const base = defaults()
    if (!(key in base)) throw new Error("Ajuste del teléfono desconocido: " + key)
    const reference = base[key]
    if (key === "colors") {
        if (!value || typeof value !== "object" || Array.isArray(value)) throw new Error("Colores inválidos")
        const result = {crimson: {}, sakura: {}}
        for (const theme of Object.keys(value)) {
            if (!(theme in result)) throw new Error("Tema de color desconocido: " + theme)
            const entries = value[theme] || {}
            for (const name of Object.keys(entries)) {
                if (!colorKeys.includes(name) || !isColor(entries[name])) throw new Error("Color del teléfono inválido: " + name)
                if (entries[name]) result[theme][name] = entries[name].toLowerCase()
            }
        }
        return result
    }
    if (typeof value !== typeof reference) throw new Error("Ajuste del teléfono inválido: " + key)
    if (typeof reference === "number") {
        const range = limits[key]
        if (!Number.isFinite(value) || (range && (value < range[0] || value > range[1])))
            throw new Error("Ajuste del teléfono fuera de rango: " + key)
        return value
    }
    if (choices[key] && !choices[key].includes(value)) throw new Error("Opción no disponible para " + key)
    return value
}

// Reads the settings part of a document. Unknown or damaged entries fall back to
// their default, so an old or partial document never breaks the phone.
function read(value) {
    const result = defaults()
    if (!value || typeof value !== "object" || Array.isArray(value)) return result
    for (const key of Object.keys(result)) {
        if (value[key] === undefined) continue
        if (key === "colors") { result.colors = readColors(value.colors); continue }
        try { result[key] = check(key, value[key]) } catch (_) {}
    }
    return result
}
// Keeps every valid color; a damaged entry only loses itself.
function readColors(value) {
    const result = {crimson: {}, sakura: {}}
    if (!value || typeof value !== "object" || Array.isArray(value)) return result
    for (const theme of themes) {
        const entries = value[theme]
        if (!entries || typeof entries !== "object") continue
        for (const name of Object.keys(entries))
            if (colorKeys.includes(name) && typeof entries[name] === "string" && entries[name] && isColor(entries[name]))
                result[theme][name] = entries[name].toLowerCase()
    }
    return result
}

// Whole shared document: {version, studioTheme, settings}.
function parseDocument(raw) {
    let value = {}
    try { value = typeof raw === "string" ? (raw.trim() ? JSON.parse(raw) : {}) : (raw || {}) } catch (_) { value = {} }
    if (!value || typeof value !== "object" || Array.isArray(value)) value = {}
    return {
        version: version,
        studioTheme: themes.includes(value.studioTheme) ? value.studioTheme : "crimson",
        settings: read(value.settings)
    }
}
function serialize(settings, studioTheme) {
    return JSON.stringify({version: version, studioTheme: themes.includes(studioTheme) ? studioTheme : "crimson",
        settings: settings}, null, 1)
}

function edit(current, changes) {
    const next = copy(current)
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

function preset(current, name) { return edit(current, presets[name] || {}) }
function matchesPreset(current, name) {
    const values = presets[name]
    return !!values && Object.keys(values).every(key => current[key] === values[key])
}

function effectiveTheme(settings, studioTheme) {
    if (settings.themeMode === "studio") return themes.includes(studioTheme) ? studioTheme : "crimson"
    return settings.themeMode === "sakura" ? "sakura" : "crimson"
}

function hex2(value) { return Math.round(Math.max(0, Math.min(255, value))).toString(16).padStart(2, "0") }
// Final #aarrggbb of a role: custom rgb (if any) with the original alpha scaled by opacity.
function color(settings, theme, key, opacity) {
    const t = theme === "sakura" ? "sakura" : "crimson"
    const original = originals[t][key] || "#ffff00ff"
    const custom = settings && settings.colors && settings.colors[t] ? settings.colors[t][key] : ""
    const alpha = parseInt(original.slice(1, 3), 16) * (opacity === undefined ? 1 : Math.max(0, Math.min(1, opacity)))
    const rgb = custom ? custom.slice(1) : original.slice(3)
    return "#" + hex2(alpha) + rgb
}
// #rrggbb shown in the color editor.
function shownColor(settings, theme, key) { return "#" + color(settings, theme, key).slice(3) }

// Easing name for QML: open uses the "Out" curve, close the "In" curve.
function curve(name, closing) {
    const table = {cubic: ["OutCubic", "InCubic"], quint: ["OutQuint", "InQuint"], expo: ["OutExpo", "InExpo"],
        back: ["OutBack", "InBack"], sine: ["OutSine", "InSine"], linear: ["Linear", "Linear"]}
    return (table[name] || table.cubic)[closing ? 1 : 0]
}
