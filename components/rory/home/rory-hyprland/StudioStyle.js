.pragma library
// Visual tokens for Rory Desktop Studio.
//
// Studio surfaces stamp their theme on the Qt palette (palette.window = theme
// background). Every Studio control reads its tokens with tokens(themeOf(palette)).
// Outside a Studio surface (Crimson Control Center, taskbar panels, RoryBar
// cards) the palette keeps the system value, so controls fall back to the
// "legacy" tokens: exactly the colours those controls used before the redesign.

const SAKURA_BG = "#120b14"
const CRIMSON_BG = "#120a0e"

function base(theme) {
    if (theme === "sakura") return {
        theme: "sakura", name: "Sakura Pink",
        bg: SAKURA_BG, surface: "#25101e", raised: "#2e1427", hover: "#422238", selected: "#5a2142",
        border: "#5b2742", borderStrong: "#873556", accent: "#ff5b9a", accent2: "#f02f7e",
        accentSoft: "#3a1730", onAccent: "#25101e", text: "#f7c7da", strong: "#ffe6f0",
        muted: "#c694af", faint: "#93667f", disabled: "#7d5a6e", field: "#1a0c16", track: "#3a1a2e"
    }
    return {
        theme: "crimson", name: "Crimson Original",
        bg: CRIMSON_BG, surface: "#211820", raised: "#2a1d26", hover: "#34212a", selected: "#421725",
        border: "#43262f", borderStrong: "#6b2a3a", accent: "#ba4255", accent2: "#b1162e",
        accentSoft: "#2f1520", onAccent: "#fff1f4", text: "#f4e8eb", strong: "#fff5f7",
        muted: "#a9949c", faint: "#7c6870", disabled: "#6f5f66", field: "#170f13", track: "#3a2730"
    }
}

function build(b) {
    return Object.assign({}, b, {
        legacy: false,
        motion: 1,
        control: b.raised, controlHover: b.hover, controlDown: b.selected, controlChecked: b.selected,
        controlDisabled: b.surface, controlBorder: b.border, controlBorderChecked: b.accent, focus: b.accent,
        comboBg: b.field, comboDown: b.hover, comboBorder: b.border, indicator: b.muted,
        itemBg: "transparent", itemHover: b.hover,
        popup: b.surface, popupBorder: b.borderStrong,
        fieldBg: b.field, fieldDisabled: b.surface, fieldBorder: b.border,
        placeholder: b.faint, selection: b.selected, selectionText: b.strong,
        toggleOn: b.accent, toggleOff: b.field, toggleBorder: b.borderStrong, check: b.onAccent,
        trackFill: b.accent, handle: b.strong, handlePressed: "#ffffff", handleBorder: b.accent,
        label: b.text, menuText: b.text, menuDisabled: b.disabled,
        saved: "#8fcfa6", dirty: "#f0b56e", none: b.faint, danger: "#ff7d95",
        shadow: "#66000000", radius: 8, cardRadius: 14
    })
}

const LEGACY = {
    theme: "", name: "", legacy: true, motion: 0,
    bg: "#1c191e", surface: "#262227", raised: "#2c252c", hover: "#3b2b33", selected: "#58303f",
    border: "#4c3943", borderStrong: "#6b3e4d", accent: "#a15c70", accent2: "#8d485e", accentSoft: "#3b2b33",
    onAccent: "#f4e9ee", text: "#ece4e7", strong: "#f0e6eb", muted: "#bea8b3", faint: "#95878e",
    disabled: "#81757c", field: "#242126", track: "#45383f",
    control: "#2c252c", controlHover: "#3b2b33", controlDown: "#58303f", controlChecked: "#58303f",
    controlDisabled: "#221f23", controlBorder: "#4c3943", controlBorderChecked: "#8d485e", focus: "#a15c70",
    comboBg: "#262227", comboDown: "#382930", comboBorder: "#503d47", indicator: "#b88a9a",
    itemBg: "#272228", itemHover: "#58313f", popup: "#272228", popupBorder: "#684351",
    fieldBg: "#242126", fieldDisabled: "#201e22", fieldBorder: "#443840",
    placeholder: "#95878e", selection: "#743449", selectionText: "#fff6f8",
    toggleOn: "#71384d", toggleOff: "#242126", toggleBorder: "#67505c", check: "#f4e9ee",
    trackFill: "#995269", handle: "#c68a9d", handlePressed: "#e5b6c4", handleBorder: "#452a35",
    label: "#e6dde2", menuText: "#e9dfe5", menuDisabled: "#8c7d85",
    saved: "#9fcfb0", dirty: "#e8b27a", none: "#95878e", danger: "#efb0c0",
    shadow: "#52000000", radius: 6, cardRadius: 10
}

const SAKURA = build(base("sakura"))
const CRIMSON = build(base("crimson"))

function valid(theme) { return theme === "sakura" || theme === "crimson" }
function background(theme) { return theme === "sakura" ? SAKURA_BG : CRIMSON_BG }
function tokens(theme) { return theme === "sakura" ? SAKURA : theme === "crimson" ? CRIMSON : LEGACY }
function themeOf(palette) {
    if (!palette) return ""
    const value = String(palette.window).toLowerCase()
    return value === SAKURA_BG ? "sakura" : value === CRIMSON_BG ? "crimson" : ""
}
function of(palette) { return tokens(themeOf(palette)) }
function ornament(theme, name) { return "assets/" + (theme === "sakura" ? "sakura-" : "") + name + ".svg" }
function alpha(color, value) {
    const hex = String(color).replace("#", "")
    const rgb = hex.length === 8 ? hex.slice(2) : hex
    const a = Math.round(Math.max(0, Math.min(1, value)) * 255).toString(16).padStart(2, "0")
    return "#" + a + rgb
}

// Durations in milliseconds. Legacy controls keep their instant colour changes.
const fast = 120
const normal = 180
const slow = 240

// Typographic scale.
const type = { window: 20, title: 17, section: 14, body: 13, small: 12, caption: 11 }

// Unicode labels that tool buttons used before vector icons existed.
const glyphs = {
    "×": "close", "⋯": "more", "↶": "undo", "↷": "redo", "+": "plus", "↑": "up", "↓": "down",
    "◉": "eye", "○": "eye-off", "—": "minimize", "▣": "restore", "↻": "refresh", "−": "minus", "✓": "check"
}
function iconForGlyph(text) { return glyphs[String(text)] || "" }

// Session memory for collapsible groups: lives as long as the shell process.
const memory = ({})
function remembered(key) { return key && Object.prototype.hasOwnProperty.call(memory, key) ? memory[key] : undefined }
function remember(key, value) { if (key) memory[key] = value }

// Presentation of StudioController.destinations (titles stay in the controller).
const sections = {
    home: {symbol: "home", label: "Inicio", description: "Elige qué parte del escritorio quieres personalizar."},
    wallpapers: {symbol: "image", label: "Fondos de pantalla", description: "Elige la imagen del escritorio y ajusta cómo se encuadra."},
    clock: {symbol: "clock", label: "Reloj", description: "La hora y la fecha sobre el escritorio: tamaño, letra, color y posición."},
    audio: {symbol: "wave", label: "Visualizador de audio", description: "Barras y ondas que se mueven con la música que suena."},
    associations: {symbol: "link", label: "Fondos y perfiles", description: "Qué reloj, visualizador, monitor, teléfono y barra de tareas aparecen con cada fondo."},
    taskbars: {symbol: "topbar", label: "Barras", description: "La barra principal y la barra modular: iconos, colores, animaciones y comportamiento."},
    monitorStudio: {symbol: "gauge", label: "Monitor de rendimiento", description: "Indicadores del sistema sobre el escritorio: diseño, colores, animaciones y una composición por fondo."},
    phone: {symbol: "phone", label: "Teléfono", description: "El lanzador tipo teléfono: tamaño, colores, iconos, carpetas y animaciones."},
    decorations: {symbol: "flower", label: "Decoraciones", description: "Ornamentos, dibujos, partículas y animaciones de cada componente del escritorio."},
    aiMonitor: {symbol:"sparkle", label:"Monitoreo de IA", description:"Cuotas de Claude Code y Codex: indicador en la barra, panel, avisos e historial."},
    updates: {symbol: "download", label: "Actualizaciones", description: "Rory Update Center: paquetes pendientes, autorización, automatización, reglas e historial."},
    performance: {symbol: "gauge", label: "Rendimiento", description: "Perfiles que limitan efectos, partículas y animaciones, y su adaptación automática."},
    monitor: {symbol: "chart", label: "Monitor del sistema", description: "Procesador, GPU, memoria, discos, red, batería y el consumo de Rory."},
    settings: {symbol: "settings", label: "Configuración de Studio", description: "Notificaciones y atajo de teclado de Studio."}
}
function section(id) { return sections[id] || {symbol: "sparkle", label: String(id || ""), description: ""} }
