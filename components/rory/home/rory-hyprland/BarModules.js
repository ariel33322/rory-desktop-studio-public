.pragma library
.import "BarGraphics.js" as G
.import "BarData.js" as D

// Rory Bar Studio · fase 3 · módulos de composición libre («widgets»).
//
// Un módulo = servicio (fuentes de BarDataHub) + representación (elementos
// propios con el motor gráfico de la fase 2) + acciones (vocabulario cerrado).
//   widget → elements[] : forma, imagen, texto, grupo, icono, indicador,
//                         lista (espacios, aplicaciones, bandeja), Rory, visualizador
// Cada elemento tiene su transformación, apariencia, estados y además:
//   bind.visible  condición simple para mostrarse
//   bind.props    vínculos valor → propiedad (rangos, umbrales, degradados)
//   bind.text     texto alternativo, longitud máxima, mayúsculas…
//   actions       clic izquierdo/derecho/central/doble y rueda (si recibe el puntero)
// Nunca se ejecuta código ni órdenes de terminal: las acciones son identificadores.

function copy(v) { return JSON.parse(JSON.stringify(v)) }
let counter = 0
function newId(prefix) { return prefix + "-" + Date.now().toString(36) + (counter++).toString(36) + Math.random().toString(36).slice(2, 6) }
function fail(m) { throw new Error(m) }

// ---------------------------------------------------------------- iconos vectoriales incluidos (24 × 24)
// Cada icono: lista de partes {d, mode:"fill"|"stroke", w, dim}. «dim» = parte apagada (25 %).
function bat(level, charging) {
    const parts = [{d:"M3 7h15a1.5 1.5 0 0 1 1.5 1.5v7A1.5 1.5 0 0 1 18 17H3a1.5 1.5 0 0 1-1.5-1.5v-7A1.5 1.5 0 0 1 3 7zM3.2 8.7v6.6h14.6V8.7z", mode:"fill"},
                   {d:"M20.3 10h1.4a.8.8 0 0 1 .8.8v2.4a.8.8 0 0 1-.8.8h-1.4z", mode:"fill"}]
    if (level > 0) parts.push({d:"M4.4 9.9h" + (12.2 * level).toFixed(2) + "v4.2H4.4z", mode:"fill"})
    if (charging) parts.push({d:"M11.6 7.6 7.4 12.6h3.1l-.9 3.8 4.3-5h-3.1z", mode:"fill"})
    return parts
}
const S = (d, w) => ({d:d, mode:"stroke", w:w || 2})
const F = d => ({d:d, mode:"fill"})
const dim = p => Object.assign({dim:true}, p)
const wifiArcs = ["M8.6 15.9a4.8 4.8 0 0 1 6.8 0", "M5.6 12.8a9.1 9.1 0 0 1 12.8 0", "M2.6 9.7a13.4 13.4 0 0 1 18.8 0"]
const wifiDot = F("M12 18.3a1.7 1.7 0 1 1 0 3.4a1.7 1.7 0 1 1 0-3.4z")
function wifi(level) { return [wifiDot].concat(wifiArcs.map((d, i) => i < level - 1 || (level === 4 && i < 3) ? S(d) : dim(S(d)))) }
const speaker = F("M3 9h4l5-4.5v15L7 15H3z")
const waves = ["M15.4 9.2a4 4 0 0 1 0 5.6", "M17.9 6.6a7.7 7.7 0 0 1 0 10.8", "M20.4 4.1a11.3 11.3 0 0 1 0 15.8"]
function vol(level) { return [speaker].concat(waves.map((d, i) => i < level ? S(d) : dim(S(d)))) }
const micBody = F("M12 2.5a3.2 3.2 0 0 1 3.2 3.2v5.6a3.2 3.2 0 0 1-6.4 0V5.7A3.2 3.2 0 0 1 12 2.5z")
const micStand = [S("M6 11a6 6 0 0 0 12 0"), S("M12 17v4"), S("M8.5 21h7")]
const bellBody = F("M12 3a6 6 0 0 1 6 6v4.2l1.8 2.8H4.2L6 13.2V9a6 6 0 0 1 6-6zM9.8 17.5h4.4a2.2 2.2 0 0 1-4.4 0z")
const slash = S("M3.5 3.5l17 17", 2.2)
const icons = {
    "battery-0":bat(0), "battery-1":bat(.25), "battery-2":bat(.5), "battery-3":bat(.75), "battery-4":bat(1), "battery-full":bat(1),
    "battery-charging":bat(.5, true), "battery-unknown":bat(0).concat([S("M9.6 10a1.6 1.6 0 1 1 1.9 1.6v.9", 1.6), F("M11.5 13.6a.8.8 0 1 1 0 1.6a.8.8 0 1 1 0-1.6z")]),
    bolt:[F("M13.5 2 4.5 14h6.7l-1.2 8 9-12h-6.7z")],
    "wifi-0":wifi(0), "wifi-1":wifi(1), "wifi-2":wifi(2), "wifi-3":wifi(3), "wifi-4":wifi(4), "wifi-off":wifi(0).concat([slash]),
    ethernet:[F("M8 3h8v5h3v7h-4v2h-6v-2H5V8h3z"), S("M12 17v4"), S("M8 21h8")],
    "network-off":[F("M8 3h8v5h3v7h-4v2h-6v-2H5V8h3z"), slash],
    bluetooth:[S("M7 7.5l10 9-5 4.5V3l5 4.5-10 9")], "bluetooth-off":[S("M7 7.5l10 9-5 4.5V3l5 4.5-10 9"), slash],
    "bluetooth-connected":[S("M7 7.5l10 9-5 4.5V3l5 4.5-10 9"), F("M3 11a1.2 1.2 0 1 1 0 2.4a1.2 1.2 0 1 1 0-2.4z"), F("M21 11a1.2 1.2 0 1 1 0 2.4a1.2 1.2 0 1 1 0-2.4z")],
    "volume-0":vol(0), "volume-1":vol(1), "volume-2":vol(2), "volume-3":vol(3), "volume-muted":[speaker, S("M15.5 9.5l5 5"), S("M20.5 9.5l-5 5")],
    mic:[micBody].concat(micStand), "mic-off":[micBody].concat(micStand, [slash]),
    bell:[bellBody], "bell-dot":[bellBody, F("M18.5 1.8a2.7 2.7 0 1 1 0 5.4a2.7 2.7 0 1 1 0-5.4z")], "bell-off":[bellBody, slash],
    play:[F("M7 4.5v15l12.5-7.5z")], pause:[F("M6.5 4.5h4v15h-4zM13.5 4.5h4v15h-4z")], stop:[F("M6 6h12v12H6z")],
    previous:[F("M6 5h2.4v14H6zM19.5 5v14L9.5 12z")], next:[F("M15.6 5H18v14h-2.4zM4.5 5l10 7-10 7z")],
    music:[F("M9 17.5a2.8 2.8 0 1 1-2.8-2.8c.4 0 .7.1 1 .2V5.2L19 3v12a2.8 2.8 0 1 1-1.8-2.6V7.4L9 9z")],
    headphones:[S("M4 15v-3a8 8 0 0 1 16 0v3"), F("M3 14h4v7H5a2 2 0 0 1-2-2zM17 14h4v5a2 2 0 0 1-2 2h-2z")],
    eq:[S("M6 3v18"), S("M12 3v18"), S("M18 3v18"), F("M3.5 13h5v3h-5zM9.5 6h5v3h-5zM15.5 11h5v3h-5z")],
    cpu:[F("M7 6h10a1 1 0 0 1 1 1v10a1 1 0 0 1-1 1H7a1 1 0 0 1-1-1V7a1 1 0 0 1 1-1zM9 9v6h6V9z"), S("M9 2.5v3M15 2.5v3M9 18.5v3M15 18.5v3M2.5 9h3M2.5 15h3M18.5 9h3M18.5 15h3", 1.6)],
    gpu:[F("M2 7h20v10H2zM8 9.2a2.8 2.8 0 1 0 0 5.6a2.8 2.8 0 1 0 0-5.6zM14 9.5h6v1.5h-6zM14 12.5h6V14h-6z"), S("M5 17v3M9 17v3", 1.6)],
    ram:[F("M3 7h18v8h-2v2h-2v-2h-2v2h-2v-2H9v2H7v-2H5v2H3zM6 9.5v3h2v-3zM11 9.5v3h2v-3zM16 9.5v3h2v-3z")],
    thermometer:[F("M9.5 4.5a2.5 2.5 0 0 1 5 0v9a4.5 4.5 0 1 1-5 0zM11.2 5v9.6a3 3 0 1 0 1.6 0V5a.8.8 0 0 0-1.6 0z"), F("M12 15.5a2 2 0 1 1 0 4a2 2 0 1 1 0-4z")],
    disk:[F("M4 4h16v16H4zM6 6v9h12V6zM15.5 16.3a1.2 1.2 0 1 0 0 2.4a1.2 1.2 0 1 0 0-2.4z")],
    download:[S("M12 3.5v12"), S("M6.5 10.5l5.5 5.5 5.5-5.5"), S("M5 20.5h14")], upload:[S("M12 16.5v-12"), S("M6.5 9.5 12 4l5.5 5.5"), S("M5 20.5h14")],
    clock:[S("M12 3a9 9 0 1 1 0 18a9 9 0 1 1 0-18z"), S("M12 7v5l3.5 2")], hourglass:[S("M6 3h12M6 21h12M7 3c0 5 10 5 10 9s-10 4-10 9M17 3c0 5-10 5-10 9s10 4 10 9")],
    calendar:[F("M4 5h16a1 1 0 0 1 1 1v14a1 1 0 0 1-1 1H4a1 1 0 0 1-1-1V6a1 1 0 0 1 1-1zM5 10v9h14v-9z"), S("M8 3v4M16 3v4"), F("M7 12h3v3H7z")],
    sun:[F("M12 7.5a4.5 4.5 0 1 1 0 9a4.5 4.5 0 1 1 0-9z"), S("M12 1.5v2.5M12 20v2.5M1.5 12H4M20 12h2.5M4.6 4.6l1.8 1.8M17.6 17.6l1.8 1.8M4.6 19.4l1.8-1.8M17.6 6.4l1.8-1.8")],
    moon:[F("M20 14.5A8.5 8.5 0 0 1 9.5 4a8.5 8.5 0 1 0 10.5 10.5z")],
    gauge:[S("M4 17a8 8 0 1 1 16 0"), S("M12 17l3.5-5")], "gauge-low":[S("M4 17a8 8 0 1 1 16 0"), S("M12 17 8 13")], "gauge-high":[S("M4 17a8 8 0 1 1 16 0"), S("M12 17l5-2.5")],
    power:[S("M12 3v8.5"), S("M7 6a8 8 0 1 0 10 0")], lock:[F("M5 10.5h14v10.5H5zM11 14v4h2v-4z"), S("M8 10.5V7a4 4 0 0 1 8 0v3.5")],
    logout:[S("M14 4H5v16h9"), S("M10 12h11"), S("M17 8l4 4-4 4")], reboot:[S("M20 12a8 8 0 1 1-2.4-5.7"), F("M20.5 3v6.5H14z")],
    apps:[F("M4 4h4v4H4zM10 4h4v4h-4zM16 4h4v4h-4zM4 10h4v4H4zM10 10h4v4h-4zM16 10h4v4h-4zM4 16h4v4H4zM10 16h4v4h-4zM16 16h4v4h-4z")],
    desktop:[F("M2.5 4h19v12.5h-19zM4.5 6v8.5h15V6z"), S("M8 20.5h8M12 16.5v4")], window:[F("M3 4h18v16H3zM5 8.5V18h14V8.5z")],
    chat:[F("M4 4h16a1.5 1.5 0 0 1 1.5 1.5v10A1.5 1.5 0 0 1 20 17h-9l-5 4v-4H4a1.5 1.5 0 0 1-1.5-1.5v-10A1.5 1.5 0 0 1 4 4z")],
    studio:[S("M12 3a9 9 0 1 0 0 18c1.5 0 1.8-1 1.2-2-.7-1.2.1-2.5 1.5-2.5H17a4 4 0 0 0 4-4C21 7 17 3 12 3z"), F("M7.5 10a1.3 1.3 0 1 1 0 2.6a1.3 1.3 0 1 1 0-2.6zM11 6.5a1.3 1.3 0 1 1 0 2.6a1.3 1.3 0 1 1 0-2.6zM15.5 7.5a1.3 1.3 0 1 1 0 2.6a1.3 1.3 0 1 1 0-2.6z")],
    tray:[S("M6 15l6-6 6 6")], globe:[S("M12 3a9 9 0 1 1 0 18a9 9 0 1 1 0-18zM3 12h18M12 3c3 3 3 15 0 18M12 3c-3 3-3 15 0 18", 1.6)],
    dot:[F("M12 7a5 5 0 1 1 0 10a5 5 0 1 1 0-10z")], circle:[S("M12 4a8 8 0 1 1 0 16a8 8 0 1 1 0-16z")], diamond:[F("M12 3l9 9-9 9-9-9z")],
    star:[F("M12 2.5l2.9 6 6.6.9-4.8 4.6 1.2 6.5L12 17.4l-5.9 3.1 1.2-6.5L2.5 9.4l6.6-.9z")], heart:[F("M12 20.5S3 15 3 8.8A4.6 4.6 0 0 1 12 6.5a4.6 4.6 0 0 1 9 2.3C21 15 12 20.5 12 20.5z")],
    plus:[S("M12 5v14M5 12h14")], close:[S("M6 6l12 12M18 6 6 18")], check:[S("M5 12.5l4.5 4.5L19 7.5")], "chevron-down":[S("M6 9l6 6 6-6")], "chevron-right":[S("M9 6l6 6-6 6")], "chevron-left":[S("M15 6l-6 6 6 6")], search:[S("M10.5 4a6.5 6.5 0 1 1 0 13a6.5 6.5 0 1 1 0-13zM15.5 15.5 21 21")],
    "update-ok":[S("M12 3a9 9 0 1 1 0 18a9 9 0 1 1 0-18z"), S("M7.8 12.3l3 3 5.6-6")],
    "update-available":[S("M12 3v11.5"), S("M7 10l5 5 5-5"), S("M3.5 16v4.5h17V16"), F("M19.5 1.5a2.7 2.7 0 1 1 0 5.4a2.7 2.7 0 1 1 0-5.4z")],
    "update-checking":[S("M20 12a8 8 0 0 1-13.7 5.6M4 12a8 8 0 0 1 13.7-5.6"), F("M20.5 3v6h-6zM3.5 21v-6h6z")],
    "update-download":[S("M12 3v11.5"), S("M7 10l5 5 5-5"), S("M3.5 16v4.5h17V16")],
    "update-install":[S("M3.5 9 12 13.2 20.5 9M3.5 9v8l8.5 4.2 8.5-4.2V9M12 13.2v8"), S("M12 1.5v6.5M9 5.2l3 3 3-3")],
    "update-error":[S("M12 3.2 21.5 20H2.5z"), S("M12 9.5v4.8"), F("M12 16.3a1.1 1.1 0 1 1 0 2.2a1.1 1.1 0 1 1 0-2.2z")],
    folder:[F("M3 5h6l2 2h10v12H3z")], terminal:[F("M3 4h18v16H3zM5 6v12h14V6z"), S("M7 9l3 3-3 3M12 15h5", 1.6)], signal:[F("M3 18h3v3H3zM8 14h3v7H8zM13 10h3v11h-3zM18 5h3v16h-3z")]
}
const iconNames = Object.keys(icons)
// Icono automático según el estado de los datos (sustitución por estados).
const autoSources = ["battery", "wifi", "network", "bluetooth", "audio", "mic", "notifications", "media", "power", "brightness", "updates", "claude", "codex"]
function autoIcon(src, data) {
    const r = k => D.read(data, src + "." + k)
    const s = data ? data[src] : null
    const st = s ? s.status || "ok" : "waiting"
    switch (src) {
    case "battery": {
        if (st !== "ok") return "battery-unknown"
        if (r("charging").value) return "battery-charging"
        if (r("full").value) return "battery-full"
        const p = r("percent").value
        return p === null ? "battery-unknown" : "battery-" + (p <= 10 ? 0 : p <= 35 ? 1 : p <= 60 ? 2 : p <= 85 ? 3 : 4)
    }
    case "wifi": if (st !== "ok" || !r("enabled").value) return "wifi-off"
        return r("connected").value ? "wifi-" + Math.max(1, Math.min(4, r("level").value || 1)) : "wifi-0"
    case "network": {
        if (st !== "ok" || !r("connected").value) return "network-off"
        return r("kind").value === "ethernet" ? "ethernet" : "wifi-" + Math.max(1, Math.min(4, D.value(data, "wifi.level") || 3))
    }
    case "bluetooth": if (st !== "ok" || !r("enabled").value) return "bluetooth-off"
        return r("connected").value ? "bluetooth-connected" : "bluetooth"
    case "audio": { if (st !== "ok") return "volume-muted"; const v = r("volume").value; return r("muted").value || !v ? "volume-muted" : v < 34 ? "volume-1" : v < 67 ? "volume-2" : "volume-3" }
    case "mic": return st !== "ok" || r("muted").value ? "mic-off" : "mic"
    case "notifications": return r("quiet").value ? "bell-off" : r("pending").value ? "bell-dot" : "bell"
    case "media": return r("playing").value ? "pause" : "play"
    case "power": return r("saver").value ? "gauge-low" : r("performance").value ? "gauge-high" : "gauge"
    case "brightness": return "sun"
    case "claude": case "codex": {
        const v=r("state").value
        return v==="approval"?"bell":v==="error"||v==="exhausted"?"update-error":v==="done"?"update-ok":r("pulse").value?"dot":src==="claude"?"star":"terminal"
    }
    case "updates": {
        if (st !== "ok") return "update-ok"
        const v = r("state").value
        return v === "available" ? "update-available" : v === "checking" ? "update-checking" : v === "downloading" ? "update-download"
            : v === "installing" ? "update-install" : v === "error" ? "update-error" : v === "reboot" ? "reboot" : "update-ok"
    }
    default: return "dot"
    }
}

// ---------------------------------------------------------------- acciones (vocabulario cerrado)
const actionSlots = ["left", "right", "middle", "double", "up", "down", "hover"]
const slotNames = {left:"Clic izquierdo", right:"Clic derecho", middle:"Clic central", double:"Doble clic", up:"Rueda hacia arriba", down:"Rueda hacia abajo",
    hover:"Puntero encima (abrir menús al pasar)"}
const actions = [
    {id:"none", name:"Nada"},
    {id:"menu:network", name:"Abrir el menú de Wi-Fi y red"}, {id:"menu:bluetooth", name:"Abrir el menú de Bluetooth"},
    {id:"menu:audio", name:"Abrir el menú de audio"}, {id:"menu:battery", name:"Abrir el menú de batería y energía"},
    {id:"menu:calendar", name:"Abrir el calendario"}, {id:"menu:notifications", name:"Abrir el centro de notificaciones"},
    {id:"menu:rory", name:"Abrir el centro de Rory"}, {id:"menu:launcher", name:"Abrir el lanzador de aplicaciones"},
    {id:"menu:power", name:"Abrir el menú de sesión (suspender, reiniciar, apagar)"}, {id:"menu:center", name:"Abrir el centro de control"},
    {id:"menu:aiMonitor", name:"Abrir el panel de Monitoreo de IA"},
    {id:"menu:updates", name:"Abrir el centro de actualizaciones"}, {id:"updates:check", name:"Comprobar actualizaciones (sin instalar nada)"},
    {id:"toggle:wifi", name:"Activar o desactivar el Wi-Fi"}, {id:"toggle:bluetooth", name:"Activar o desactivar el Bluetooth"},
    {id:"toggle:mute", name:"Silenciar o activar el sonido"}, {id:"toggle:micmute", name:"Silenciar o activar el micrófono"},
    {id:"volume:up", name:"Subir el volumen"}, {id:"volume:down", name:"Bajar el volumen"},
    {id:"mic:up", name:"Subir el micrófono"}, {id:"mic:down", name:"Bajar el micrófono"},
    {id:"brightness:up", name:"Subir el brillo"}, {id:"brightness:down", name:"Bajar el brillo"},
    {id:"power:next", name:"Cambiar al siguiente perfil energético"},
    {id:"workspace:next", name:"Ir al siguiente espacio de trabajo"}, {id:"workspace:prev", name:"Ir al espacio de trabajo anterior"},
    {id:"workspace:go", name:"Ir al espacio de trabajo…", arg:"number"},
    {id:"media:toggle", name:"Reproducir o pausar"}, {id:"media:next", name:"Canción siguiente"}, {id:"media:prev", name:"Canción anterior"},
    {id:"rory:chat", name:"Abrir el chat de Rory"}, {id:"eq:open", name:"Abrir el ecualizador (EasyEffects)"},
    {id:"studio:open", name:"Abrir Rory Desktop Studio"}, {id:"bar:toggle", name:"Mostrar u ocultar otra barra…", arg:"bar"},
    {id:"launch", name:"Abrir una aplicación…", arg:"app"},
    {id:"session:lock", name:"Bloquear la sesión"}, {id:"session:suspend", name:"Suspender (con confirmación)"},
    {id:"session:logout", name:"Cerrar la sesión (con confirmación)"}, {id:"session:reboot", name:"Reiniciar (con confirmación)"},
    {id:"session:poweroff", name:"Apagar (con confirmación)"},
    // Fase 5: menús personalizados y listas dinámicas.
    {id:"menu:open", name:"Abrir un menú personalizado…", arg:"menu"}, {id:"menu:toggle", name:"Abrir o cerrar un menú personalizado…", arg:"menu"},
    {id:"menu:close", name:"Cerrar este menú"}, {id:"menu:close-all", name:"Cerrar todos los menús de la cadena"},
    {id:"menu:back", name:"Volver (página o menú anterior)"}, {id:"menu:page", name:"Ir a la página del menú…", arg:"page"},
    {id:"menu:fold", name:"Plegar o desplegar una sección…", arg:"node"}, {id:"menu:pin", name:"Fijar o soltar el menú"},
    {id:"item:activate", name:"Elemento de la lista: activar (conectar, abrir, enfocar…)"}, {id:"item:secondary", name:"Elemento de la lista: acción secundaria"},
    {id:"item:dismiss", name:"Notificación: descartar"}, {id:"item:act", name:"Notificación: acción anunciada…", arg:"index"},
    {id:"notifications:clear", name:"Limpiar todas las notificaciones"}
]
const actionIds = actions.map(a => a.id)
function actionName(id) { const a = actions.find(x => x.id === id); return a ? a.name : id }
function actionArg(id) { const a = actions.find(x => x.id === id); return a && a.arg ? a.arg : "" }
function noActions() { const o = {}; for (const s of actionSlots) o[s] = {do:"none", arg:""}; return o }
function acts(map) { const o = noActions(); for (const k in map || {}) o[k] = typeof map[k] === "string" ? {do:map[k], arg:""} : map[k]; return o }
function hasActions(a) { return !!a && actionSlots.some(s => a[s] && a[s].do !== "none") }
function checkActions(a) {
    if (!a || typeof a !== "object" || Array.isArray(a)) fail("Acciones inválidas")
    const d = noActions()
    for (const k in d) if (a[k] === undefined) a[k] = d[k]
    for (const k in a) {
        if (actionSlots.indexOf(k) < 0) fail("Interacción desconocida: " + k)
        const x = a[k]
        if (!x || typeof x !== "object" || actionIds.indexOf(x.do) < 0) fail("Acción desconocida")
        if (x.arg === undefined) x.arg = ""
        if (typeof x.arg !== "string" || x.arg.length > 120 || Object.keys(x).length !== 2) fail("Acción inválida")
        const kind = actionArg(x.do)
        if (kind === "app" && x.arg !== "" && !/^[A-Za-z0-9._+-]{1,120}$/.test(x.arg)) fail("Identificador de aplicación inválido")
        if (kind === "number" && x.arg !== "" && !/^[1-9][0-9]{0,2}$/.test(x.arg)) fail("Número de espacio inválido")
        if (kind === "bar" && x.arg !== "" && !/^[A-Za-z0-9-]{1,64}$/.test(x.arg)) fail("Barra inválida")
        if (kind === "menu" && x.arg !== "" && !/^[A-Za-z0-9-]{1,64}$/.test(x.arg)) fail("Menú inválido")
        if (kind === "page" && x.arg !== "" && !/^[a-z][a-z0-9_-]{0,31}$/.test(x.arg)) fail("Página inválida")
        if (kind === "node" && x.arg !== "" && !/^[A-Za-z0-9-]{1,80}$/.test(x.arg)) fail("Sección inválida")
        if (kind === "index" && x.arg !== "" && !/^[0-2]$/.test(x.arg)) fail("Acción de notificación inválida")
        if (!kind && x.arg !== "") fail("Esta acción no lleva opciones")
    }
    return a
}
// Fuente de datos que implica una acción (para saber si se admite).
function actionSource(id) { return /^media:/.test(id) ? "media" : /^session:/.test(id) ? "" : "" }

// ---------------------------------------------------------------- elementos
const elementKinds = ["shape", "image", "text", "group", "icon", "meter", "list", "rory", "viz", "control", "calendar", "repeat", "panel"]
const elementNames = {shape:"Forma", image:"Imagen", text:"Texto", group:"Grupo", icon:"Icono", meter:"Indicador", list:"Lista (espacios, aplicaciones, bandeja)",
    rory:"Icono de Rory", viz:"Visualizador de audio", control:"Control interactivo", calendar:"Calendario", repeat:"Lista dinámica (plantilla)", panel:"Panel existente"}
// Fase 5: controles interactivos dibujados con el motor propio (no los de Qt Quick Controls).
const controlTypes = ["button", "switch", "check", "slider", "knob", "segmented", "select", "search", "input", "tabs", "progress", "separator"]
const controlNames = {button:"Botón", switch:"Interruptor", check:"Casilla", slider:"Deslizador", knob:"Control circular", segmented:"Control segmentado",
    select:"Menú desplegable", search:"Campo de búsqueda", input:"Campo de texto", tabs:"Pestañas", progress:"Barra de progreso", separator:"Separador"}
const controlStates = ["hover", "pressed", "active", "disabled", "focus", "pending", "error"]
const controlStateNames = {hover:"Puntero encima", pressed:"Presionado", active:"Activo", disabled:"Desactivado / no disponible", focus:"Foco del teclado",
    pending:"Operación pendiente", error:"Error"}
function controlLookDefaults() {
    return {track:"@border", trackOpacity:.45, fill:"@accent", thumb:"#ffffff", thumbSize:16, thickness:6, text:"@text", textSize:13, textWeight:500, font:"",
        iconSize:16, gap:6, activeFill:"@accent", activeText:"#ffffff", inactiveFill:"@background", focus:"#ff9bbf", focusWidth:2, disabledOpacity:.4,
        radius:8, align:"center", startAngle:135, sweep:270}
}
function optionDefaults() { return {value:"", label:"", icon:"", action:{do:"none", arg:""}} }
function controlDefaults(type) {
    return {type:type || "button", label:"", icon:"", iconRes:"", value:"", target:"", min:0, max:100, step:5, options:[], placeholder:"Buscar…",
        orientation:"horizontal", showValue:false, decimals:0, pendingMs:4000, look:controlLookDefaults()}
}
const calendarShapes = ["circle", "rounded", "square", "none"]
function calendarDefaults() {
    return {firstDay:1, dayNames:"short", monthStyle:"long", yearStyle:"long", header:true, nav:true, todayButton:true, selectable:true,
        cell:32, gap:4, headerSize:15, weekdaySize:11, size:13, weight:500, font:"", shape:"circle", weekend:[0, 6],
        looks:{normal:listLook({color:"@text"}), today:listLook({fill:"@accent", color:"#ffffff"}), selected:listLook({stroke:"@accent", strokeWidth:2, color:"@text"}),
            weekend:listLook({color:"#ff9bbf"}), other:listLook({opacity:.35}), hover:listLook({fill:"@hover"}), header:listLook({color:"@text"}), weekday:listLook({color:"@icon", opacity:.7}),
            nav:listLook({color:"@text", fill:"@hover", fillOpacity:.6})}}
}
const calendarLooks = ["normal", "today", "selected", "weekend", "other", "hover", "header", "weekday", "nav"]
const calendarLookNames = {normal:"Días", today:"Día actual", selected:"Día seleccionado", weekend:"Fines de semana", other:"Días de otros meses", hover:"Puntero encima",
    header:"Mes y año", weekday:"Nombres de los días", nav:"Botones de navegación"}
const repeatSorts = ["default", "name", "active", "signal", "time", "number", "workspace", "category"]
const repeatSortNames = {default:"Orden del servicio", name:"Nombre", active:"Activos primero", signal:"Señal", time:"Más recientes primero", number:"Número", workspace:"Espacio de trabajo", category:"Categoría"}
const repeatGroups = ["none", "app", "category", "workspace"]
function repeatDefaults() {
    return {source:"wifi", direction:"column", columns:1, spacing:6, max:0, filter:{key:"", op:"truthy", value:""}, sort:"default", reverse:false,
        search:true, group:"none", pinned:[], pinnedOnly:false, itemWidth:0, itemHeight:40, maxHeight:0, empty:"Nada que mostrar", emptyColor:"@text", template:[]}
}
const panelPages = ["network", "bluetooth", "audio", "battery", "power", "notifications", "rory", "updates", "aiMonitor"]
const panelNames = {aiMonitor:"Monitoreo de IA", updates:"Centro de actualizaciones", network:"Wi-Fi y red", bluetooth:"Bluetooth", audio:"Audio y ecualizador", battery:"Batería", power:"Energía y sesión", notifications:"Notificaciones", rory:"Centro de Rory"}
const meterStyles = ["hbar", "vbar", "segments", "ring", "arc", "number", "graph", "color"]
const meterNames = {hbar:"Barra horizontal", vbar:"Barra vertical", segments:"Barra segmentada", ring:"Indicador circular", arc:"Arco",
    number:"Indicador numérico", graph:"Gráfica de historial", color:"Indicador mediante color"}
const iconModes = ["builtin", "auto", "glyph", "theme", "resource"]
const iconModeNames = {builtin:"Icono vectorial incluido", auto:"Automático según el estado", glyph:"Símbolo tipográfico", theme:"Icono del tema del sistema", resource:"Imagen propia (SVG, PNG, WebP, GIF)"}
const listSources = ["workspaces", "apps", "tray", "windows"]
const listSourceNames = {workspaces:"Espacios de trabajo", apps:"Aplicaciones (fijadas y abiertas)", tray:"Bandeja del sistema", windows:"Ventanas abiertas"}
const listStyles = ["number", "name", "dot", "circle", "diamond", "bar", "icon", "image", "text"]
const listStyleNames = {number:"Números", name:"Nombres", dot:"Puntos", circle:"Círculos", diamond:"Rombos", bar:"Barras", icon:"Iconos", image:"Imágenes propias", text:"Texto libre"}
const listStates = ["normal", "active", "occupied", "empty", "urgent", "hover"]
const listStateNames = {normal:"Normal", active:"Activo", occupied:"Ocupado", empty:"Vacío", urgent:"Urgente", hover:"Puntero encima"}
function listLook(extra) { return Object.assign({color:"", fill:"", fillOpacity:1, stroke:"", strokeWidth:0, opacity:1, scale:1, radius:6, width:0, height:0}, extra || {}) }
function bindDefaults() { return {visible:{key:"", op:"truthy", value:""}, props:[], text:{fallback:"", maxLength:0, ellipsis:true, case:"none", autoWidth:true}, image:"", hideUnsupported:true} }
function iconDefaults() {
    return {mode:"builtin", builtin:"dot", auto:"battery", glyph:"●", family:"", theme:"", resource:"", recolor:true, color:"@icon",
        outline:{enabled:false, color:"#000000", width:1.5}, variants:[]}
}
function meterDefaults() {
    return {style:"hbar", key:"cpu.usage", min:0, max:100, invert:false, segments:8, gap:2, thickness:4, start:-90, sweep:360, round:true,
        track:"@border", trackOpacity:.35, color:"@accent", mode:"fixed", stops:[{at:70, color:"#f0b56e"}, {at:90, color:"#ff5b6e"}], hysteresis:2,
        history:40, decimals:0, unit:true}
}
function listDefaults() {
    return {source:"workspaces", style:"number", direction:"row", size:22, spacing:4, minCount:0, showEmpty:true, thisMonitor:true,
        pinned:[], show:"both", separator:true, group:true, counter:true, indicator:"dot", custom:[],
        font:{family:"", size:12, weight:600},
        actions:{left:true, middle:true, right:true, wheel:true, drag:true},
        looks:{normal:listLook({color:"@icon"}), active:listLook({color:"@text", fill:"@accent"}), occupied:listLook({color:"@text"}),
               empty:listLook({opacity:.55}), urgent:listLook({fill:"#c0304f", color:"#ffffff"}), hover:listLook({fill:"@hover"})}}
}
function roryDefaults() { return {emotion:true, badge:true, animate:true, color:"#ff6676"} }
function vizDefaults() { return {bands:12, style:"bars", color:"@accent", gap:2, round:true, mirror:false, gain:1} }
function element(kind, extra) {
    const e = {id:newId("l"), type:"layer", kind:kind, name:elementNames[kind] || "Elemento", enabled:true, locked:false,
        x:0, y:0, width:24, height:24, rotation:0, scaleX:1, scaleY:1, originX:.5, originY:.5, flipX:false, flipY:false, opacity:1,
        clip:false, interactive:false, appearance:G.appearanceDefaults(), states:{}, bind:bindDefaults(), actions:noActions()}
    if (kind === "shape") { e.appearance.fill.type = "solid"; e.appearance.fill.color = "@accent" }
    if (kind === "image") e.image = G.imageDefaults()
    if (kind === "text") { e.text = G.textDefaults(); e.text.size = 13; e.text.text = "Texto"; e.appearance.fill.type = "solid"; e.appearance.fill.color = "@text"; e.width = 60; e.height = 22 }
    if (kind === "group") e.children = []
    if (kind === "icon") { e.icon = iconDefaults(); e.width = 20; e.height = 20 }
    if (kind === "meter") { e.meter = meterDefaults(); e.width = 48; e.height = 8 }
    if (kind === "list") { e.list = listDefaults(); e.width = 120; e.height = 26 }
    if (kind === "rory") { e.rory = roryDefaults(); e.width = 22; e.height = 22 }
    if (kind === "viz") { e.viz = vizDefaults(); e.width = 60; e.height = 20 }
    if (kind === "control") { e.control = controlDefaults(); e.width = 120; e.height = 32; e.interactive = true }
    if (kind === "calendar") { e.calendar = calendarDefaults(); e.width = 260; e.height = 280; e.interactive = true }
    if (kind === "repeat") { e.repeat = repeatDefaults(); e.width = 260; e.height = 180; e.interactive = true }
    if (kind === "panel") { e.panel = {page:"network"}; e.width = 340; e.height = 360; e.interactive = true }
    const out = Object.assign(e, extra || {})
    return out
}
function widget(name, extra) {
    return Object.assign({id:newId("n"), type:"widget", name:name || "Módulo", enabled:true, locked:false, appearance:G.appearanceDefaults(), states:{},
        layout:"row", width:0, height:0, spacing:4, padding:0, align:"center", template:"", settings:{step:5},
        actions:noActions(), elements:[]}, extra || {})
}

// ---------------------------------------------------------------- recorrido
function walk(list, fn, parent, widgetNode) {
    (list || []).forEach((e, i) => { fn(e, parent, list, i, widgetNode); if (e.kind === "group") walk(e.children, fn, e, widgetNode); if (e.kind === "repeat" && e.repeat) walk(e.repeat.template, fn, e, widgetNode) })
}
// Fuentes de datos que usa un widget.
function sourcesOf(w) {
    const out = {}
    const add = k => { const s = D.sourceOf(k); if (s) out[s] = true }
    walk(w.elements, e => {
        const b = e.bind || {}
        if (b.visible && b.visible.key) add(b.visible.key)
        if (b.image) add(b.image)
        for (const p of b.props || []) add(p.key)
        if (e.kind === "text") D.variables(e.text.text).forEach(add)
        if (e.kind === "meter") add(e.meter.key)
        if (e.kind === "icon") { if (e.icon.mode === "auto") out[e.icon.auto] = true; for (const v of e.icon.variants) if (v.when && v.when.key) add(v.when.key) }
        if (e.kind === "rory") out.rory = true
        if (e.kind === "viz") out.audioviz = true
        if (e.kind === "control") {
            const c = e.control
            if (c.value) add(c.value)
            const st = D.setters[c.target]
            if (st && st.value) add(st.value)
            if (st && st.list && !c.options.length) out["list:" + st.list] = true
            for (const o of c.options) if (/^media:/.test(o.action.do)) out.media = true
        }
        if (e.kind === "repeat") { out["list:" + e.repeat.source] = true; if (e.repeat.filter.key) add(e.repeat.filter.key) }
        if (e.kind === "calendar") out.clock = true
        for (const s of actionSlots) if (e.actions && /^media:/.test(e.actions[s].do)) out.media = true
    })
    if (w.actions) for (const s of actionSlots) if (/^media:/.test(w.actions[s].do)) out.media = true
    return Object.keys(out).filter(s => (D.sources[s] && !D.sources[s].hidden) || (s.indexOf("list:") === 0 && D.lists[s.slice(5)]))
}
// ¿Necesita el reloj con segundos?
function needsSeconds(w) { let hit = false; walk(w.elements, e => { if (e.kind === "text" && D.usesSeconds(e.text.text)) hit = true }); return hit }
// Claves con historial (gráficas).
function historyKeys(w) { const out = []; walk(w.elements, e => { if (e.kind === "meter" && e.meter.style === "graph" && out.indexOf(e.meter.key) < 0) out.push(e.meter.key) }); return out }
// Referencias a recursos de la biblioteca dentro de un widget: fn(obj, key).
function refsOf(w, fn) {
    walk(w.elements, e => {
        if (e.appearance && e.appearance.fill) fn(e.appearance.fill, "image")
        if (e.image) fn(e.image, "resource")
        if (e.icon) { fn(e.icon, "resource"); for (const v of e.icon.variants) fn(v, "resource") }
        if (e.list) for (const c of e.list.custom) fn(c, "resource")
        if (e.control) fn(e.control, "iconRes")
        for (const p of (e.bind && e.bind.props) || []) if (p.target === "image.resource") for (const s of p.stops) fn(s, "value")
    })
    if (w.appearance && w.appearance.fill) fn(w.appearance.fill, "image")
}

// ---------------------------------------------------------------- validación
const refPattern = /^(?:[0-9a-f]{64}|\/[^\0]{1,1000})?$/
function isColor(v) { return G.isColor(v) }
function checkNum(v, lo, hi, what) { if (!Number.isFinite(v) || v < lo || v > hi) fail("Valor fuera de rango: " + what) }
function fillIn(o, d) {
    for (const k in d) {
        if (o[k] === undefined) o[k] = copy(d[k])
        else if (d[k] && typeof d[k] === "object" && !Array.isArray(d[k]) && o[k] && typeof o[k] === "object" && !Array.isArray(o[k])) fillIn(o[k], d[k])
    }
    return o
}
function keysOnly(o, d, what) { for (const k in o) if (!(k in d)) fail("Propiedad desconocida en " + what + ": " + k) }
function checkCond(c, what) {
    if (!c || typeof c !== "object") fail("Condición inválida")
    fillIn(c, {key:"", op:"truthy", value:""}); keysOnly(c, {key:"", op:"", value:""}, what || "la condición")
    if (c.key !== "" && !D.isKey(c.key)) fail("Dato desconocido: " + c.key)
    if (D.ops.indexOf(c.op) < 0) fail("Comparación inválida")
    if (typeof c.value !== "string" || c.value.length > 120) fail("Valor de comparación inválido")
}
function checkBinding(b) {
    if (!b || typeof b !== "object") fail("Vínculo inválido")
    fillIn(b, {target:"opacity", key:"", mode:"range", min:0, max:100, from:0, to:1, invert:false, stops:[], hysteresis:0})
    keysOnly(b, {target:"", key:"", mode:"", min:0, max:0, from:0, to:0, invert:false, stops:[], hysteresis:0}, "el vínculo")
    const type = D.bindTargets[b.target]
    if (!type) fail("Propiedad no vinculable: " + b.target)
    if (!D.isKey(b.key)) fail("Dato desconocido: " + b.key)
    if (D.bindModes.indexOf(b.mode) < 0) fail("Modo de vínculo inválido")
    checkNum(b.min, -1e12, 1e12, "mínimo"); checkNum(b.max, -1e12, 1e12, "máximo"); checkNum(b.hysteresis, 0, 1e9, "histéresis")
    if (typeof b.invert !== "boolean") fail("Vínculo inválido")
    const val = v => {
        if (type === "number") { if (typeof v !== "number") fail("Valor numérico inválido"); checkNum(v, -1e6, 1e6, "valor") }
        else if (type === "color") { if (!isColor(v)) fail("Color inválido en un vínculo") }
        else if (typeof v !== "string" || !refPattern.test(v)) fail("Recurso inválido en un vínculo")
    }
    if (b.mode === "range") { if (type === "resource") fail("Una imagen solo cambia por umbrales"); val(b.from); val(b.to) }
    else if (b.mode === "gradient" && type !== "color") fail("El degradado solo vale para colores")
    if (typeof b.from !== typeof b.to) fail("Vínculo inválido")
    if (!Array.isArray(b.stops) || b.stops.length > 16) fail("Demasiados umbrales (máximo 16)")
    for (const s of b.stops) { if (!s || typeof s !== "object" || Object.keys(s).some(k => k !== "at" && k !== "value")) fail("Umbral inválido"); checkNum(s.at, -1e12, 1e12, "umbral"); val(s.value) }
    if (b.mode !== "range" && !b.stops.length) fail("Añade al menos un umbral")
    for (let i = 1; i < b.stops.length; i++) if (b.stops[i].at < b.stops[i - 1].at) fail("Los umbrales deben ir de menor a mayor")
}
function checkBind(b) {
    if (!b || typeof b !== "object" || Array.isArray(b)) fail("Vínculos inválidos")
    fillIn(b, bindDefaults()); keysOnly(b, bindDefaults(), "los vínculos")
    checkCond(b.visible)
    if (!Array.isArray(b.props) || b.props.length > 16) fail("Demasiados vínculos (máximo 16)")
    b.props.forEach(checkBinding)
    keysOnly(b.text, bindDefaults().text, "el texto dinámico")
    if (typeof b.text.fallback !== "string" || b.text.fallback.length > 200) fail("Texto alternativo inválido")
    checkNum(b.text.maxLength, 0, 500, "longitud máxima")
    if (typeof b.image !== "string" || (b.image !== "" && (!D.isKey(b.image) || D.fieldOf(b.image).type !== "image"))) fail("Imagen dinámica inválida")
    if (typeof b.text.ellipsis !== "boolean" || typeof b.text.autoWidth !== "boolean" || D.caseModes.indexOf(b.text.case) < 0 || typeof b.hideUnsupported !== "boolean") fail("Texto dinámico inválido")
}
function checkLook(l) {
    fillIn(l, listLook()); keysOnly(l, listLook(), "el aspecto")
    for (const k of ["color", "fill", "stroke"]) if (l[k] !== "" && !isColor(l[k])) fail("Color inválido: " + k)
    checkNum(l.fillOpacity, 0, 1, "opacidad"); checkNum(l.opacity, 0, 1, "opacidad"); checkNum(l.scale, .2, 4, "escala")
    checkNum(l.strokeWidth, 0, 20, "contorno"); checkNum(l.radius, 0, 200, "radio"); checkNum(l.width, 0, 400, "ancho"); checkNum(l.height, 0, 400, "alto")
}
function checkIcon(i) {
    fillIn(i, iconDefaults()); keysOnly(i, iconDefaults(), "el icono")
    if (iconModes.indexOf(i.mode) < 0 || iconNames.indexOf(i.builtin) < 0 || autoSources.indexOf(i.auto) < 0) fail("Icono inválido")
    if (typeof i.glyph !== "string" || i.glyph.length > 8 || typeof i.family !== "string" || i.family.length > 120) fail("Símbolo inválido")
    if (typeof i.theme !== "string" || !/^[A-Za-z0-9._+-]{0,120}$/.test(i.theme)) fail("Nombre de icono del tema inválido")
    if (typeof i.resource !== "string" || !refPattern.test(i.resource)) fail("Recurso de icono inválido")
    if (typeof i.recolor !== "boolean" || !isColor(i.color)) fail("Color de icono inválido")
    keysOnly(i.outline, iconDefaults().outline, "el contorno del icono")
    if (typeof i.outline.enabled !== "boolean" || !isColor(i.outline.color)) fail("Contorno de icono inválido")
    checkNum(i.outline.width, 0, 12, "contorno")
    if (!Array.isArray(i.variants) || i.variants.length > 16) fail("Demasiadas variantes (máximo 16)")
    const vd = {when:{key:"", op:"truthy", value:""}, mode:"builtin", builtin:"dot", glyph:"", theme:"", resource:"", color:""}
    for (const v of i.variants) {
        fillIn(v, vd); keysOnly(v, vd, "la variante del icono")
        checkCond(v.when, "la variante")
        if (["builtin", "glyph", "theme", "resource"].indexOf(v.mode) < 0 || iconNames.indexOf(v.builtin) < 0) fail("Variante de icono inválida")
        if (typeof v.glyph !== "string" || v.glyph.length > 8 || !/^[A-Za-z0-9._+-]{0,120}$/.test(v.theme) || !refPattern.test(v.resource)) fail("Variante de icono inválida")
        if (v.color !== "" && !isColor(v.color)) fail("Color de variante inválido")
    }
}
function checkMeter(m) {
    fillIn(m, meterDefaults()); keysOnly(m, meterDefaults(), "el indicador")
    if (meterStyles.indexOf(m.style) < 0) fail("Estilo de indicador inválido")
    if (!D.isKey(m.key)) fail("Dato desconocido: " + m.key)
    const numeric = D.numericKey(m.key)
    if (!numeric && m.style !== "color") fail("Este dato no es numérico: elige «Indicador mediante color»")
    for (const [k, lo, hi] of [["min", -1e12, 1e12], ["max", -1e12, 1e12], ["segments", 1, 64], ["gap", 0, 40], ["thickness", .5, 200],
        ["start", -360, 360], ["sweep", 1, 360], ["trackOpacity", 0, 1], ["hysteresis", 0, 1e9], ["history", 4, 240], ["decimals", 0, 3]]) checkNum(m[k], lo, hi, k)
    for (const k of ["invert", "round", "unit"]) if (typeof m[k] !== "boolean") fail("Indicador inválido")
    if (!isColor(m.track) || !isColor(m.color)) fail("Color de indicador inválido")
    if (["fixed", "thresholds", "gradient"].indexOf(m.mode) < 0) fail("Modo de color inválido")
    if (!Array.isArray(m.stops) || m.stops.length > 16) fail("Demasiados umbrales (máximo 16)")
    for (const s of m.stops) { if (!s || Object.keys(s).some(k => k !== "at" && k !== "color") || !isColor(s.color)) fail("Umbral inválido"); checkNum(s.at, -1e12, 1e12, "umbral") }
    for (let i = 1; i < m.stops.length; i++) if (m.stops[i].at < m.stops[i - 1].at) fail("Los umbrales deben ir de menor a mayor")
}
function checkList(l) {
    fillIn(l, listDefaults()); keysOnly(l, listDefaults(), "la lista")
    if (listSources.indexOf(l.source) < 0 || listStyles.indexOf(l.style) < 0 || ["row", "column"].indexOf(l.direction) < 0) fail("Lista inválida")
    if (["pinned", "open", "both"].indexOf(l.show) < 0 || ["dot", "bar", "none"].indexOf(l.indicator) < 0) fail("Lista inválida")
    checkNum(l.size, 6, 200, "tamaño"); checkNum(l.spacing, 0, 100, "separación"); checkNum(l.minCount, 0, 30, "cantidad mínima")
    for (const k of ["showEmpty", "thisMonitor", "separator", "group", "counter"]) if (typeof l[k] !== "boolean") fail("Lista inválida")
    if (!Array.isArray(l.pinned) || l.pinned.length > 64 || l.pinned.some(p => typeof p !== "string" || !/^[A-Za-z0-9._+-]{1,120}$/.test(p))) fail("Aplicaciones fijadas inválidas")
    if (!Array.isArray(l.custom) || l.custom.length > 40) fail("Personalización de la lista inválida")
    const cd = {key:"", text:"", glyph:"", resource:""}
    for (const c of l.custom) {
        fillIn(c, cd); keysOnly(c, cd, "la personalización de la lista")
        if (typeof c.key !== "string" || !/^[A-Za-z0-9._+-]{1,120}$/.test(c.key) || typeof c.text !== "string" || c.text.length > 60 || typeof c.glyph !== "string" || c.glyph.length > 8 || !refPattern.test(c.resource)) fail("Personalización de la lista inválida")
    }
    keysOnly(l.font, listDefaults().font, "la tipografía")
    if (typeof l.font.family !== "string" || l.font.family.length > 120) fail("Tipografía inválida")
    checkNum(l.font.size, 4, 200, "tamaño"); checkNum(l.font.weight, 100, 900, "grosor")
    keysOnly(l.actions, listDefaults().actions, "las acciones de la lista")
    for (const k in l.actions) if (typeof l.actions[k] !== "boolean") fail("Acciones de la lista inválidas")
    keysOnly(l.looks, listDefaults().looks, "los aspectos")
    for (const k of listStates) checkLook(l.looks[k])
}
function checkAction1(a, what) {
    if (!a || typeof a !== "object") fail("Acción inválida: " + what)
    const o = {left:a}
    checkActions(Object.assign(noActions(), o))
}
function checkLookObj(l, d, what) {
    fillIn(l, d); keysOnly(l, d, what)
    for (const k in d) {
        if (typeof l[k] !== typeof d[k]) fail("Valor inválido en " + what + ": " + k)
        if (typeof d[k] === "string" && (k === "font" || k === "align")) { if (l[k].length > 120) fail("Texto demasiado largo: " + k); continue }
        if (typeof d[k] === "string" && !isColor(l[k])) fail("Color inválido en " + what + ": " + k)
        if (typeof d[k] === "number") checkNum(l[k], k === "startAngle" ? -360 : 0, k === "textWeight" ? 900 : k === "startAngle" || k === "sweep" ? 360 : 400, k)
    }
    if (["start", "center", "end"].indexOf(l.align) < 0) fail("Alineación inválida")
}
function checkControl(c) {
    fillIn(c, controlDefaults(c.type)); keysOnly(c, controlDefaults(), "el control")
    if (controlTypes.indexOf(c.type) < 0) fail("Tipo de control inválido: " + c.type)
    if (typeof c.label !== "string" || c.label.length > 120 || typeof c.placeholder !== "string" || c.placeholder.length > 80) fail("Texto del control inválido")
    if (typeof c.icon !== "string" || (c.icon !== "" && iconNames.indexOf(c.icon) < 0)) fail("Icono del control inválido")
    if (typeof c.iconRes !== "string" || !refPattern.test(c.iconRes)) fail("Imagen del control inválida")
    if (typeof c.value !== "string" || (c.value !== "" && !D.isKey(c.value))) fail("Dato del control desconocido: " + c.value)
    if (typeof c.target !== "string" || (c.target !== "" && D.setterIds.indexOf(c.target) < 0)) fail("El control no puede cambiar «" + c.target + "»")
    checkNum(c.min, -1e6, 1e6, "mínimo"); checkNum(c.max, -1e6, 1e6, "máximo"); checkNum(c.step, 0, 1e6, "paso"); checkNum(c.decimals, 0, 3, "decimales"); checkNum(c.pendingMs, 500, 30000, "espera")
    if (c.max <= c.min) fail("El máximo del control debe ser mayor que el mínimo")
    if (["horizontal", "vertical"].indexOf(c.orientation) < 0 || typeof c.showValue !== "boolean") fail("Control inválido")
    if (!Array.isArray(c.options) || c.options.length > 16) fail("Demasiadas opciones (máximo 16)")
    for (const o of c.options) {
        fillIn(o, optionDefaults()); keysOnly(o, optionDefaults(), "la opción")
        if (typeof o.value !== "string" || o.value.length > 80 || typeof o.label !== "string" || o.label.length > 60) fail("Opción inválida")
        if (typeof o.icon !== "string" || (o.icon !== "" && iconNames.indexOf(o.icon) < 0)) fail("Icono de opción inválido")
        checkAction1(o.action, "la opción")
    }
    checkLookObj(c.look, controlLookDefaults(), "el aspecto del control")
}
function checkCalendar(c) {
    fillIn(c, calendarDefaults()); keysOnly(c, calendarDefaults(), "el calendario")
    if ([0, 1, 6].indexOf(c.firstDay) < 0) fail("Primer día de la semana inválido")
    if (["short", "letter", "long", "none"].indexOf(c.dayNames) < 0 || ["long", "short", "number"].indexOf(c.monthStyle) < 0 || ["long", "short", "none"].indexOf(c.yearStyle) < 0) fail("Formato del calendario inválido")
    for (const k of ["header", "nav", "todayButton", "selectable"]) if (typeof c[k] !== "boolean") fail("Calendario inválido")
    checkNum(c.cell, 8, 120, "tamaño de celda"); checkNum(c.gap, 0, 40, "separación"); checkNum(c.headerSize, 6, 64, "tamaño del encabezado")
    checkNum(c.weekdaySize, 6, 48, "tamaño de los días"); checkNum(c.size, 6, 64, "tamaño"); checkNum(c.weight, 100, 900, "grosor")
    if (typeof c.font !== "string" || c.font.length > 120 || calendarShapes.indexOf(c.shape) < 0) fail("Calendario inválido")
    if (!Array.isArray(c.weekend) || c.weekend.length > 7 || c.weekend.some(d => [0, 1, 2, 3, 4, 5, 6].indexOf(d) < 0)) fail("Fin de semana inválido")
    keysOnly(c.looks, calendarDefaults().looks, "los aspectos del calendario")
    for (const k of calendarLooks) checkLook(c.looks[k])
}
function checkRepeat(r, ids, depth, hooks) {
    fillIn(r, repeatDefaults()); keysOnly(r, repeatDefaults(), "la lista dinámica")
    if (D.listIds.indexOf(r.source) < 0) fail("Lista desconocida: " + r.source)
    if (["row", "column", "grid"].indexOf(r.direction) < 0 || repeatSorts.indexOf(r.sort) < 0 || repeatGroups.indexOf(r.group) < 0) fail("Lista dinámica inválida")
    checkNum(r.columns, 1, 24, "columnas"); checkNum(r.spacing, 0, 200, "separación"); checkNum(r.max, 0, 500, "cantidad visible")
    checkNum(r.itemWidth, 0, 4096, "ancho de cada elemento"); checkNum(r.itemHeight, 8, 4096, "alto de cada elemento"); checkNum(r.maxHeight, 0, 8192, "alto máximo")
    for (const k of ["reverse", "search", "pinnedOnly"]) if (typeof r[k] !== "boolean") fail("Lista dinámica inválida")
    checkCond(r.filter, "el filtro")
    if (!Array.isArray(r.pinned) || r.pinned.length > 64 || r.pinned.some(p => typeof p !== "string" || !/^[A-Za-z0-9._+-]{1,120}$/.test(p))) fail("Favoritos inválidos")
    if (typeof r.empty !== "string" || r.empty.length > 120 || !isColor(r.emptyColor)) fail("Texto de lista vacía inválido")
    if (!Array.isArray(r.template) || r.template.length > 32) fail("Demasiados elementos en la plantilla (máximo 32)")
    for (const e of r.template) {
        if (e && (e.kind === "repeat" || e.kind === "panel" || e.kind === "calendar")) fail("Una plantilla de lista no puede contener otra lista, un calendario ni un panel")
        normalizeElement(e, ids, depth + 1, hooks)
    }
}
// Elemento (recursivo en grupos). base = función de normalización de apariencia/estados de BarEngine.
function normalizeElement(e, ids, depth, hooks) {
    if (!e || typeof e !== "object" || typeof e.id !== "string" || !e.id || ids.has(e.id)) fail("Elemento interno inválido")
    if (depth > 4) fail("Demasiados niveles de grupos dentro del módulo")
    ids.add(e.id)
    if (e.type !== "layer" || elementKinds.indexOf(e.kind) < 0) fail("Tipo de elemento inválido: " + e.kind)
    const d = element(e.kind); delete d.id
    fillIn(e, d); for (const k in e) if (!(k in d) && k !== "id" && k !== "fx") fail("Propiedad desconocida en el elemento: " + k)
    if (e.fx !== undefined) { if (!hooks || !hooks.fx) fail("Comportamientos no admitidos aquí"); hooks.fx(e.fx) }
    if (typeof e.name !== "string" || !e.name.trim() || e.name.length > 80) fail("Nombre inválido")
    for (const k of ["enabled", "locked", "flipX", "flipY", "clip", "interactive"]) if (typeof e[k] !== "boolean") fail("Elemento inválido")
    for (const [k, lo, hi] of [["x", -8000, 8000], ["y", -8000, 8000], ["rotation", -360, 360], ["scaleX", -20, 20], ["scaleY", -20, 20], ["originX", -2, 3], ["originY", -2, 3], ["opacity", 0, 1]]) checkNum(e[k], lo, hi, k)
    if (!Number.isFinite(e.width) || !Number.isFinite(e.height) || e.width < 1 || e.height < 1 || e.width > 4096 || e.height > 4096) fail("Tamaño de elemento inválido")
    G.normalizeAppearance(e.appearance, ids); hooks.states(e.states)
    checkBind(e.bind); checkActions(e.actions)
    if (e.kind === "image") G.normalizeImage(e.image)
    if (e.kind === "text") G.normalizeText(e.text)
    if (e.kind === "icon") checkIcon(e.icon)
    if (e.kind === "meter") checkMeter(e.meter)
    if (e.kind === "list") checkList(e.list)
    if (e.kind === "rory") { fillIn(e.rory, roryDefaults()); keysOnly(e.rory, roryDefaults(), "Rory"); for (const k of ["emotion", "badge", "animate"]) if (typeof e.rory[k] !== "boolean") fail("Rory inválido"); if (!isColor(e.rory.color)) fail("Color inválido") }
    if (e.kind === "viz") {
        fillIn(e.viz, vizDefaults()); keysOnly(e.viz, vizDefaults(), "el visualizador")
        if (["bars", "line", "dots"].indexOf(e.viz.style) < 0 || !isColor(e.viz.color) || typeof e.viz.round !== "boolean" || typeof e.viz.mirror !== "boolean") fail("Visualizador inválido")
        checkNum(e.viz.bands, 2, 64, "bandas"); checkNum(e.viz.gap, 0, 20, "separación"); checkNum(e.viz.gain, .1, 8, "ganancia")
    }
    if (e.kind === "group") { if (!Array.isArray(e.children)) fail("Grupo inválido"); for (const c of e.children) normalizeElement(c, ids, depth + 1, hooks) }
    if (e.kind === "control") checkControl(e.control)
    if (e.kind === "calendar") checkCalendar(e.calendar)
    if (e.kind === "repeat") checkRepeat(e.repeat, ids, depth, hooks)
    if (e.kind === "panel") { if (!e.panel || typeof e.panel !== "object") fail("Panel inválido"); fillIn(e.panel, {page:"network"}); keysOnly(e.panel, {page:""}, "el panel"); if (panelPages.indexOf(e.panel.page) < 0) fail("Panel desconocido") }
    return e
}
function normalizeWidget(w, ids, hooks) {
    const d = widget(); delete d.id
    fillIn(w, d); for (const k in w) if (!(k in d) && k !== "id" && k !== "fx") fail("Propiedad desconocida en el módulo: " + k)
    if (w.fx !== undefined) { if (!hooks || !hooks.fx) fail("Comportamientos no admitidos aquí"); hooks.fx(w.fx) }
    if (["manual", "row", "column"].indexOf(w.layout) < 0 || ["start", "center", "end"].indexOf(w.align) < 0) fail("Distribución del módulo inválida")
    checkNum(w.width, 0, 4096, "ancho"); checkNum(w.height, 0, 4096, "alto"); checkNum(w.spacing, 0, 200, "separación"); checkNum(w.padding, 0, 200, "margen")
    if (w.layout === "manual" && (w.width < 1 || w.height < 1)) fail("Un módulo con distribución manual necesita ancho y alto")
    if (typeof w.template !== "string" || w.template.length > 80) fail("Plantilla inválida")
    if (!w.settings || typeof w.settings !== "object" || Array.isArray(w.settings)) fail("Ajustes del módulo inválidos")
    fillIn(w.settings, {step:5}); keysOnly(w.settings, {step:5}, "los ajustes del módulo"); checkNum(w.settings.step, 1, 25, "paso")
    checkActions(w.actions)
    if (!Array.isArray(w.elements) || w.elements.length > 64) fail("Demasiados elementos en el módulo (máximo 64)")
    for (const e of w.elements) normalizeElement(e, ids, 1, hooks)
    return w
}
// Copia con identificadores nuevos (elementos y recortes).
function reidentify(w) {
    const out = copy(w)
    out.id = newId("n")
    const map = {}
    walk(out.elements, e => { const old = e.id; e.id = newId("l"); map[old] = e.id; for (const c of e.appearance.cuts) c.id = newId("c") })
    // Fase 4: las capas ocultas por estado siguen a sus elementos.
    const fix = x => { if (x.fx && Array.isArray(x.fx.states)) for (const st of x.fx.states) if (Array.isArray(st.hide)) st.hide = st.hide.map(h => map[h] || h) }
    fix(out); walk(out.elements, fix)
    for (const c of out.appearance.cuts) c.id = newId("c")
    return out
}

// ---------------------------------------------------------------- plantillas incluidas
// Ejemplos editables: cada una crea un módulo normal, con elementos propios.
function txt(t, extra) {
    const e = element("text", extra)
    e.text.text = t
    e.text.align = "left"
    if (extra && extra.size) { e.text.size = extra.size; delete e.size }
    return e
}
function T(t, size, extra) { const e = txt(t, extra); e.text.size = size || 13; e.height = Math.round((size || 13) * 1.7); return e }
function ico(b, extra) { return element("icon", Object.assign({}, extra || {}, {icon:Object.assign(iconDefaults(), {mode:"builtin", builtin:b}, (extra || {}).icon || {})})) }
function autoIco(src, extra) { return element("icon", Object.assign({}, extra || {}, {icon:Object.assign(iconDefaults(), {mode:"auto", auto:src}, (extra || {}).icon || {})})) }
function meter(key, style, extra) { return element("meter", Object.assign({}, extra || {}, {meter:Object.assign(meterDefaults(), {key:key, style:style}, (extra || {}).meter || {})})) }
function capsuleLook(fill, op) { const a = G.appearanceDefaults(); a.fill.type = "solid"; a.fill.color = fill || "@background"; a.fill.opacity = op === undefined ? .9 : op; a.shape.kind = "capsule"; return a }
function aiBars(p) {
    const parts = [autoIco(p, {width:16, height:16})]
    for (const k of ["session", "week"]) {
        const m = meter(p + "." + k, "vbar", {width:4, height:16, name:(k === "session" ? "Cuota de 5 horas" : "Cuota semanal"),
            meter:{mode:"thresholds", color:"#8fd18b", thickness:4, track:"#ffffff", trackOpacity:.18, round:true,
                   stops:[{at:75, color:"#f0b56e"}, {at:90, color:"#ff5b6e"}], hysteresis:1}})
        m.bind.props = [{target:"opacity", key:p + ".stale", mode:"range", min:0, max:1, from:1, to:.45, invert:false, stops:[], hysteresis:0}]
        parts.push(m)
    }
    return parts
}
function W(name, elements, extra) { return widget(name, Object.assign({elements:elements}, extra || {})) }
function cover24(size, extra) {
    const c = element("image", Object.assign({name:"Portada", width:size, height:size}, extra))
    c.bind.image = "media.art"; c.bind.visible = {key:"media.art", op:"truthy", value:""}
    c.image.fit = "cover"; c.appearance.shape.corners = [size / 6, size / 6, size / 6, size / 6]
    return c
}
function button(b, action, extra) {
    return ico(b, Object.assign({interactive:true, actions:acts({left:action}), width:20, height:20}, extra || {}))
}
function textThresholds(e, key, warn, crit) { e.bind.props.push({target:"appearance.fill.color", key:key, mode:"thresholds", min:0, max:100, from:"@text", to:"@text", invert:false, stops:[{at:warn, value:"#f0b56e"}, {at:crit, value:"#ff5b6e"}], hysteresis:2}); return e }
const templateGroups = [{id:"system", name:"Sistema"}, {id:"connectivity", name:"Conectividad"}, {id:"media", name:"Audio y multimedia"},
    {id:"desktop", name:"Escritorio y aplicaciones"}, {id:"rory", name:"Notificaciones y Rory"}, {id:"session", name:"Sesión"}, {id:"basic", name:"Básicos y decorativos"},
    {id:"controls", name:"Controles de menú"}, {id:"dynamic", name:"Contenido dinámico y calendario"}, {id:"menu", name:"Navegación del menú"}]
// ---- fase 5: ayudas para crear controles y listas
function ctl(type, extra, control) {
    const e = element("control", extra)
    e.control = Object.assign(controlDefaults(type), control || {})
    e.control.look = Object.assign(controlLookDefaults(), (control || {}).look || {})
    e.name = (extra && extra.name) || controlNames[type]
    return e
}
function cardLook(fill, op, radius) { const a = G.appearanceDefaults(); a.fill.type = "solid"; a.fill.color = fill || "@background"; a.fill.opacity = op === undefined ? .7 : op; a.shape.corners = [radius || 12, radius || 12, radius || 12, radius || 12]; return a }
function itemText(t, size, extra) { const e = T(t, size, extra); e.bind.text.autoWidth = false; return e }
function rep(source, template, extra, repeat) {
    const e = element("repeat", extra)
    e.repeat = Object.assign(repeatDefaults(), {source:source, template:template}, repeat || {})
    e.name = (extra && extra.name) || "Lista: " + D.lists[source].name
    return e
}
// Fila típica de una lista: icono, nombre, detalle y acción al hacer clic.
function rowTemplate(icon, detail, w) {
    const bg = element("shape", {name:"Fondo de la fila", x:0, y:0, width:w, height:40, interactive:true, actions:acts({left:"item:activate", right:"item:secondary"})})
    bg.appearance = cardLook("@hover", .0, 10); bg.states = {hover:{"fill.opacity":.55}}
    const on = element("shape", {name:"Fondo activo", x:0, y:0, width:w, height:40}); on.appearance = cardLook("@accent", .35, 10); on.bind.visible = {key:"item.active", op:"truthy", value:""}
    const ic = typeof icon === "string" ? ico(icon, {x:10, y:10, width:20, height:20}) : icon
    const name = itemText("{item.name}", 13, {name:"Nombre", x:40, y:detail ? 3 : 10, width:w - 90, height:20}); name.bind.text.maxLength = 40
    const out = [bg, on, ic, name]
    if (detail) { const d = itemText(detail, 10, {name:"Detalle", x:40, y:22, width:w - 90, height:16}); d.opacity = .7; d.bind.text.maxLength = 48; out.push(d) }
    return out
}
const templates = [
    // ---- Sistema
    {id:"clock", group:"system", name:"Reloj", description:"Hora con el formato que quieras.", make:() => W("Reloj", [T("{clock.now|HH:mm}", 14)], {actions:acts({left:"menu:calendar"})})},
    {id:"clock-seconds", group:"system", name:"Reloj con segundos", description:"Hora, minutos y segundos.", make:() => W("Reloj con segundos", [T("{clock.now|HH:mm:ss}", 14)], {actions:acts({left:"menu:calendar"})})},
    {id:"date", group:"system", name:"Fecha", description:"Día de la semana, día y mes.", make:() => W("Fecha", [T("{clock.now|dddd d 'de' MMMM}", 13)], {actions:acts({left:"menu:calendar"})})},
    {id:"clock-date", group:"system", name:"Hora y fecha apiladas", description:"Dos textos en columna.", make:() => W("Hora y fecha", [T("{clock.now|HH:mm}", 14, {name:"Hora"}), T("{clock.now|ddd dd MMM}", 10, {name:"Fecha"})], {layout:"column", spacing:0, actions:acts({left:"menu:calendar"})})},
    {id:"calendar", group:"system", name:"Calendario", description:"Icono y fecha; abre el calendario.", make:() => W("Calendario", [ico("calendar"), T("{clock.day}", 13)], {actions:acts({left:"menu:calendar"})})},
    {id:"battery-icon", group:"system", name:"Batería (icono)", description:"El icono cambia con la carga y al cargar.", make:() => W("Batería", [autoIco("battery", {width:24})], {actions:acts({left:"menu:battery"})})},
    {id:"battery-capsule", group:"system", name:"Batería en cápsula", description:"Icono y porcentaje dentro de una cápsula.", make:() => W("Batería en cápsula", [autoIco("battery", {width:22}), T("{battery.percent}%", 12)], {appearance:capsuleLook(), padding:6, actions:acts({left:"menu:battery"})})},
    {id:"battery-ring", group:"system", name:"Batería circular", description:"Anillo que se llena con la carga y porcentaje en el centro.", make:() => {
        const ring = meter("battery.percent", "ring", {width:30, height:30, meter:{thickness:3, mode:"thresholds", stops:[{at:0, color:"#ff5b6e"}, {at:21, color:"#f0b56e"}, {at:41, color:"#8fd18b"}]}})
        const t = T("{battery.percent}", 10, {x:0, y:0, width:30, height:30}); t.text.align = "center"
        return W("Batería circular", [ring, t], {layout:"manual", width:30, height:30, actions:acts({left:"menu:battery"})})
    }},
    {id:"charging", group:"system", name:"Estado de carga", description:"Rayo mientras carga y estado en texto.", make:() => {
        const b = ico("bolt"); b.bind.visible = {key:"battery.charging", op:"truthy", value:""}
        return W("Estado de carga", [b, T("{battery.state}", 12)], {actions:acts({left:"menu:battery"})})
    }},
    {id:"brightness", group:"system", name:"Brillo", description:"Porcentaje de brillo; la rueda lo ajusta.", make:() => W("Brillo", [ico("sun"), T("{brightness.percent}%", 12)], {actions:acts({up:"brightness:up", down:"brightness:down", left:"menu:battery"})})},
    {id:"power-profile", group:"system", name:"Perfil energético", description:"Icono y nombre del perfil; clic derecho cambia de perfil.", make:() => W("Perfil energético", [autoIco("power"), T("{power.name}", 12)], {actions:acts({left:"menu:battery", right:"power:next"})})},
    {id:"cpu", group:"system", name:"CPU", description:"Uso de la CPU en texto, con color por umbrales.", make:() => W("CPU", [textThresholds(T("CPU — {cpu.usage|0}%", 12), "cpu.usage", 70, 90)])},
    {id:"cpu-graph", group:"system", name:"CPU con gráfica", description:"Historial del uso y porcentaje.", make:() => W("CPU con gráfica", [meter("cpu.usage", "graph", {width:44, height:18, meter:{color:"@accent"}}), T("{cpu.usage|0}%", 11)])},
    {id:"cpu-segments", group:"system", name:"CPU segmentada", description:"Segmentos encendidos según el uso.", make:() => W("CPU segmentada", [ico("cpu", {width:18, height:18}), meter("cpu.usage", "segments", {width:50, height:10, meter:{segments:8, mode:"thresholds"}})])},
    {id:"gpu", group:"system", name:"GPU", description:"Uso y estado; no despierta la GPU dedicada en reposo.", make:() => W("GPU", [ico("gpu"), T("{gpu.usage|0}%", 12, {bind:Object.assign(bindDefaults(), {text:Object.assign(bindDefaults().text, {fallback:"En reposo"})})})])},
    {id:"ram", group:"system", name:"Memoria RAM", description:"Barra y porcentaje de memoria.", make:() => W("RAM", [ico("ram"), meter("ram.usage", "hbar", {width:40, height:6, meter:{mode:"gradient", stops:[{at:40, color:"#8fd18b"}, {at:75, color:"#f0b56e"}, {at:95, color:"#ff5b6e"}]}}), T("{ram.usage|0}%", 11)])},
    {id:"temps", group:"system", name:"Temperatura", description:"Temperatura de la CPU con color por umbrales.", make:() => W("Temperatura", [ico("thermometer"), textThresholds(T("{cpu.temp|0} °C", 12), "temp.cpu", 75, 90)])},
    {id:"storage", group:"system", name:"Almacenamiento", description:"Uso del disco raíz.", make:() => W("Almacenamiento", [ico("disk"), T("{disk.usage|0}%", 12)])},
    {id:"net-activity", group:"system", name:"Actividad de red", description:"Velocidad de bajada y subida.", make:() => W("Actividad de red", [ico("download", {width:16, height:16}), T("{net.down}", 11), ico("upload", {width:16, height:16}), T("{net.up}", 11)])},
    {id:"uptime", group:"system", name:"Tiempo de actividad", description:"Cuánto lleva encendido el equipo.", make:() => W("Tiempo de actividad", [ico("hourglass", {width:18, height:18}), T("{uptime.text}", 12)])},
    {id:"ai-all",group:"system",name:"Rory AI Monitor",description:"Panel combinado y contador de sesiones recientes.",make:()=>W("Rory AI Monitor",[autoIco("claude"),autoIco("codex"),T("{aimonitor.count}",12)],{actions:acts({left:"menu:aiMonitor"})})},
    // Monitoreo de IA (v2): icono + barras pequeñas de consumo, sin textos. El color sigue el consumo (umbrales editables
    // en el indicador) y la opacidad baja cuando la lectura está desactualizada (sesión cerrada con Ctrl+C, sin conexión).
    ...["claude","codex","both"].map(p=>({id:"ai-bars-"+p,group:"system",name:"IA · Icono y barras"+(p==="both"?"":p==="claude"?" (Claude Code)":" (Codex)"),
        description:"Icono del proveedor y barras de las cuotas de 5 horas y semanal. Clic: panel con el detalle.",
        make:()=>W("IA · Icono y barras",[].concat(...(p==="both"?["claude","codex"]:[p]).map(q=>aiBars(q))),{actions:acts({left:"menu:aiMonitor"})})})),
    {id:"ai-sessions",group:"dynamic",name:"Sesiones de IA",description:"Proyectos, modelos y estados en Menu Studio.",make:()=>W("Sesiones de IA",[rep("aisessions",rowTemplate("terminal","{item.detail}",280),{width:280,height:160},{itemHeight:40})],{layout:"manual",width:280,height:160})},
    ...[].concat(...["claude","codex"].map(p=>Object.entries({icon:"Icono dinámico",count:"Contador",used:"Anillo de sesión",weekly:"Anillo semanal",context:"Contexto",bar:"Barra de sesión",progress:"Progreso del plan",timer:"Reinicio de sesión",weekTimer:"Reinicio semanal",tokens:"Tokens",label:"Estado"}).map(([k,label])=>{
        const title=(p==="claude"?"Claude":"Codex")+" · "+label
        return {id:"ai-"+p+"-"+k.toLowerCase(),group:"system",name:title,description:"Rory AI Monitor · "+title,make:()=>{
            const parts=[autoIco(p)], key=p+"."+(k==="bar"?"used":k)
            if (["used","weekly","context","bar","progress"].includes(k)) {
                const ring=k!=="bar" && k!=="progress"
                const m=meter(key,ring?"ring":"hbar",ring?{width:22,height:22}:{width:60,height:6})
                m.bind.visible={key:key,op:"available",value:""}
                parts.push(m)
            } else if(k!=="icon") parts.push(T("{"+key+"}",12))
            return W(title,parts,{actions:acts({left:"menu:aiMonitor"})})
        }}
    }))),
    {id:"updates", group:"system", name:"Actualizaciones", description:"Icono por estado y contador; clic abre el centro de actualizaciones, clic central comprueba.", make:() => {
        const n = T("{updates.count}", 11, {name:"Contador"}); n.bind.visible = {key:"updates.available", op:"truthy", value:""}
        return W("Actualizaciones", [autoIco("updates"), n], {actions:acts({left:"menu:updates", middle:"updates:check"})})
    }},
    {id:"updates-label", group:"system", name:"Actualizaciones con texto", description:"Icono y estado en texto (disponibles, descargando, instalando…).", make:() => W("Estado de las actualizaciones", [autoIco("updates"), T("{updates.label}", 12)], {actions:acts({left:"menu:updates", middle:"updates:check"})})},
    {id:"updates-progress", group:"system", name:"Progreso de la actualización", description:"Barra de progreso; solo se ve mientras se comprueba o actualiza (indeterminada si no se conoce el porcentaje).", make:() => {
        const parts = [autoIco("updates"), meter("updates.progress", "hbar", {width:60, height:6})]
        for (const e of parts) e.bind.visible = {key:"updates.busy", op:"truthy", value:""}
        return W("Progreso de la actualización", parts, {actions:acts({left:"menu:updates"})})
    }},
    // ---- Conectividad
    {id:"wifi", group:"connectivity", name:"Wi-Fi", description:"El icono sigue la señal; clic abre el menú y clic central lo activa o desactiva.", make:() => W("Wi-Fi", [autoIco("wifi")], {actions:acts({left:"menu:network", middle:"toggle:wifi"})})},
    {id:"wifi-name", group:"connectivity", name:"Nombre de la red", description:"Icono y nombre de la red Wi-Fi.", make:() => W("Nombre de la red", [autoIco("wifi"), T("{wifi.ssid}", 12, {bind:Object.assign(bindDefaults(), {text:Object.assign(bindDefaults().text, {fallback:"Sin Wi-Fi", maxLength:24})})})], {actions:acts({left:"menu:network"})})},
    {id:"wifi-signal", group:"connectivity", name:"Intensidad de señal", description:"Barras segmentadas con la señal.", make:() => W("Intensidad de señal", [meter("wifi.signal", "segments", {width:26, height:14, meter:{segments:4, gap:2}})], {actions:acts({left:"menu:network"})})},
    {id:"ethernet", group:"connectivity", name:"Ethernet", description:"Visible solo con cable conectado.", make:() => { const i = ico("ethernet"); return W("Ethernet", [i, T("{ethernet.name}", 12)], {actions:acts({left:"menu:network"})}) }},
    {id:"bluetooth", group:"connectivity", name:"Bluetooth", description:"Icono activado, desactivado o conectado.", make:() => W("Bluetooth", [autoIco("bluetooth")], {actions:acts({left:"menu:bluetooth", middle:"toggle:bluetooth"})})},
    {id:"bluetooth-devices", group:"connectivity", name:"Dispositivos conectados", description:"Cantidad y nombres de los dispositivos Bluetooth.", make:() => W("Dispositivos Bluetooth", [autoIco("bluetooth"), T("{bluetooth.devices}", 12, {bind:Object.assign(bindDefaults(), {text:Object.assign(bindDefaults().text, {fallback:"Ninguno", maxLength:28})})})], {actions:acts({left:"menu:bluetooth"})})},
    {id:"connection", group:"connectivity", name:"Estado de conexión", description:"Icono y descripción de la conexión.", make:() => W("Estado de conexión", [autoIco("network"), T("{network.label}", 12)], {actions:acts({left:"menu:network"})})},
    {id:"net-speed", group:"connectivity", name:"Velocidad de subida y bajada", description:"↓ y ↑ en columna.", make:() => W("Velocidad de red", [T("↓ {net.down}", 10), T("↑ {net.up}", 10)], {layout:"column", spacing:0})},
    // ---- Audio y multimedia
    {id:"volume", group:"media", name:"Volumen", description:"Icono por nivel y porcentaje; rueda ajusta, clic central silencia.", make:() => W("Volumen", [autoIco("audio"), T("{audio.volume}%", 12)], {actions:acts({left:"menu:audio", middle:"toggle:mute", up:"volume:up", down:"volume:down"})})},
    {id:"volume-bar", group:"media", name:"Volumen con barra", description:"La barra se alarga con el volumen.", make:() => W("Volumen con barra", [autoIco("audio"), meter("audio.volume", "hbar", {width:52, height:6})], {actions:acts({left:"menu:audio", middle:"toggle:mute", up:"volume:up", down:"volume:down"})})},
    {id:"mic", group:"media", name:"Micrófono", description:"Activo o silenciado y su volumen.", make:() => W("Micrófono", [autoIco("mic"), T("{mic.volume}%", 12)], {actions:acts({left:"toggle:micmute", up:"mic:up", down:"mic:down", right:"menu:audio"})})},
    {id:"mute", group:"media", name:"Indicador de silencio", description:"Solo aparece con el sonido silenciado.", make:() => { const i = ico("volume-muted", {icon:{color:"#ff5b6e"}}); i.bind.visible = {key:"audio.muted", op:"truthy", value:""}; return W("Silencio", [i], {actions:acts({left:"toggle:mute"})}) }},
    {id:"output-device", group:"media", name:"Dispositivo de salida", description:"Nombre del altavoz o auriculares.", make:() => W("Dispositivo de salida", [ico("headphones"), T("{audio.device}", 12, {bind:Object.assign(bindDefaults(), {text:Object.assign(bindDefaults().text, {maxLength:28})})})], {actions:acts({left:"menu:audio"})})},
    {id:"input-device", group:"media", name:"Dispositivo de entrada", description:"Nombre del micrófono.", make:() => W("Dispositivo de entrada", [ico("mic"), T("{mic.device}", 12, {bind:Object.assign(bindDefaults(), {text:Object.assign(bindDefaults().text, {maxLength:28})})})], {actions:acts({left:"menu:audio"})})},
    {id:"equalizer", group:"media", name:"Ecualizador", description:"Abre el ecualizador existente (EasyEffects).", make:() => W("Ecualizador", [ico("eq")], {actions:acts({left:"eq:open"})})},
    {id:"media-button", group:"media", name:"Botón multimedia", description:"Un solo botón de reproducir o pausar.", make:() => W("Botón multimedia", [element("icon", {interactive:true, actions:acts({left:"media:toggle"}), icon:Object.assign(iconDefaults(), {mode:"auto", auto:"media"})})])},
    {id:"media-player", group:"media", name:"Reproductor compacto", description:"Portada, canción y artista, y controles que el reproductor admita.", make:() => {
        const cover = cover24(24, {})
        return W("Reproductor compacto", [cover, T("{media.title} — {media.artist}", 12, {bind:Object.assign(bindDefaults(), {text:Object.assign(bindDefaults().text, {fallback:"Sin reproducción", maxLength:36})})}),
            button("previous", "media:prev", {width:16, height:16}), element("icon", {name:"Reproducir o pausar", interactive:true, width:18, height:18, actions:acts({left:"media:toggle"}), icon:Object.assign(iconDefaults(), {mode:"auto", auto:"media"})}), button("next", "media:next", {width:16, height:16})])
    }},
    {id:"media-full", group:"media", name:"Reproductor completo", description:"Portada, canción, artista, álbum, progreso, tiempos, controles y visualizador.", make:() => {
        const cover = cover24(40, {x:0, y:0})
        const title = T("{media.title}", 12, {name:"Canción", x:48, y:0, width:150, height:16}); title.bind.text.fallback = "Sin reproducción"; title.bind.text.maxLength = 30; title.bind.text.autoWidth = false
        const artist = T("{media.artist} · {media.album}", 10, {name:"Artista y álbum", x:48, y:16, width:150, height:14}); artist.bind.text.maxLength = 36; artist.bind.text.autoWidth = false; artist.opacity = .8
        const bar = meter("media.progress", "hbar", {name:"Progreso", x:48, y:34, width:150, height:4})
        const pos = T("{media.positionText}", 9, {name:"Transcurrido", x:204, y:28, width:34, height:14}); pos.bind.text.autoWidth = false
        const len = T("{media.lengthText}", 9, {name:"Duración", x:204, y:40, width:34, height:14}); len.bind.text.autoWidth = false
        const prev = button("previous", "media:prev", {x:244, y:12, width:16, height:16})
        const play = element("icon", {name:"Reproducir o pausar", interactive:true, x:264, y:10, width:20, height:20, actions:acts({left:"media:toggle"}), icon:Object.assign(iconDefaults(), {mode:"auto", auto:"media"})})
        const next = button("next", "media:next", {x:288, y:12, width:16, height:16})
        const viz = element("viz", {name:"Visualizador", x:312, y:8, width:48, height:24})
        return W("Reproductor completo", [cover, title, artist, bar, pos, len, prev, play, next, viz], {layout:"manual", width:364, height:44})
    }},
    {id:"media-progress", group:"media", name:"Progreso de reproducción", description:"Barra de progreso de la canción.", make:() => W("Progreso", [meter("media.progress", "hbar", {width:80, height:4})])},
    {id:"audio-viz", group:"media", name:"Visualizador de audio", description:"Reacciona al audio con la captura existente (no inicia otra).", make:() => W("Visualizador", [element("viz", {width:64, height:20})])},
    // ---- Escritorio y aplicaciones
    {id:"workspaces-numbers", group:"desktop", name:"Espacios (números)", description:"Números; activo resaltado.", make:() => W("Espacios de trabajo", [element("list", {list:Object.assign(listDefaults(), {style:"number"}), width:150, height:24})])},
    {id:"workspaces-dots", group:"desktop", name:"Espacios (puntos)", description:"Un punto por espacio; el activo crece.", make:() => {
        const l = listDefaults(); l.style = "dot"; l.size = 14; l.minCount = 5; l.looks.active = listLook({color:"@accent", scale:1.4}); l.looks.occupied = listLook({color:"@text"}); l.looks.empty = listLook({color:"@icon", opacity:.45}); l.looks.hover = listLook({color:"@text"})
        return W("Espacios (puntos)", [element("list", {list:l, width:100, height:16})])
    }},
    {id:"workspaces-diamonds", group:"desktop", name:"Espacios (rombos)", description:"Rombos con contorno; urgente en rojo.", make:() => {
        const l = listDefaults(); l.style = "diamond"; l.size = 16; l.minCount = 5; l.looks.normal = listLook({color:"@icon", stroke:"@border", strokeWidth:1}); l.looks.active = listLook({color:"@accent", stroke:"@text", strokeWidth:1})
        return W("Espacios (rombos)", [element("list", {list:l, width:110, height:18})])
    }},
    {id:"workspaces-bars", group:"desktop", name:"Espacios (barras)", description:"Barras finas; la activa es más larga.", make:() => {
        const l = listDefaults(); l.style = "bar"; l.size = 16; l.minCount = 5; l.looks.normal = listLook({color:"@icon", height:4, width:14, opacity:.6}); l.looks.active = listLook({color:"@accent", width:28, height:4})
        return W("Espacios (barras)", [element("list", {list:l, width:130, height:10})])
    }},
    {id:"workspace-active", group:"desktop", name:"Espacio activo", description:"«Espacio 03».", make:() => W("Espacio activo", [T("Espacio {workspace.active|pad2}", 12)], {actions:acts({up:"workspace:prev", down:"workspace:next"})})},
    {id:"dock", group:"desktop", name:"Dock de aplicaciones", description:"Fijadas y abiertas, indicadores, contador, arrastrar para reordenar.", make:() => {
        const l = listDefaults(); l.source = "apps"; l.style = "icon"; l.size = 32; l.spacing = 6; l.pinned = ["org.kde.dolphin", "firefox"]
        l.looks.normal = listLook({radius:8}); l.looks.active = listLook({fill:"@hover", radius:8}); l.looks.hover = listLook({fill:"@hover", radius:8, scale:1})
        return W("Dock", [element("list", {list:l, width:200, height:40})], {appearance:capsuleLook("@background", .85), padding:6})
    }},
    {id:"open-apps", group:"desktop", name:"Aplicaciones abiertas", description:"Solo las abiertas, agrupadas por aplicación.", make:() => { const l = listDefaults(); l.source = "apps"; l.style = "icon"; l.show = "open"; l.size = 24; return W("Aplicaciones abiertas", [element("list", {list:l, width:160, height:28})]) }},
    {id:"window-title", group:"desktop", name:"Ventana activa", description:"Icono y título de la ventana activa.", make:() => {
        const i = element("image", {name:"Icono de la ventana", width:18, height:18}); i.bind.image = "window.icon"; i.bind.visible = {key:"window.icon", op:"truthy", value:""}
        return W("Ventana activa", [i, T("{window.title}", 12, {bind:Object.assign(bindDefaults(), {text:Object.assign(bindDefaults().text, {fallback:"Escritorio", maxLength:48})})})])
    }},
    {id:"launcher", group:"desktop", name:"Lanzador de aplicaciones", description:"Abre una lista de aplicaciones con búsqueda.", make:() => W("Lanzador", [ico("apps")], {actions:acts({left:"menu:launcher"})})},
    {id:"tray", group:"desktop", name:"Bandeja del sistema", description:"Iconos de la bandeja con sus menús.", make:() => { const l = listDefaults(); l.source = "tray"; l.style = "icon"; l.size = 20; return W("Bandeja", [element("list", {list:l, width:80, height:22})]) }},
    {id:"shortcut", group:"desktop", name:"Acceso directo", description:"Abre la aplicación que elijas (archivo .desktop).", make:() => W("Acceso directo", [button("folder", {do:"launch", arg:"org.kde.dolphin"})])},
    {id:"studio", group:"desktop", name:"Rory Desktop Studio", description:"Abre el Studio.", make:() => W("Rory Desktop Studio", [ico("studio")], {actions:acts({left:"studio:open"})})},
    // ---- Notificaciones y Rory
    {id:"notifications", group:"rory", name:"Centro de notificaciones", description:"Campana con punto si hay pendientes y contador.", make:() => {
        const n = T("{notifications.count}", 9, {name:"Contador", x:13, y:-3, width:14, height:13}); n.text.align = "center"; n.bind.visible = {key:"notifications.pending", op:"truthy", value:""}
        const bg = element("shape", {name:"Fondo del contador", x:13, y:-3, width:14, height:13}); bg.appearance.shape.kind = "capsule"; bg.appearance.fill.color = "#ff6676"; bg.bind.visible = {key:"notifications.pending", op:"truthy", value:""}
        return W("Notificaciones", [autoIco("notifications", {x:2, y:2}), bg, n], {layout:"manual", width:28, height:26, actions:acts({left:"menu:notifications"})})
    }},
    {id:"notification-count", group:"rory", name:"Contador de notificaciones", description:"Número de notificaciones.", make:() => W("Contador de notificaciones", [T("{notifications.count}", 12)], {actions:acts({left:"menu:notifications"})})},
    {id:"notification-dot", group:"rory", name:"Indicador de pendientes", description:"Un punto solo cuando hay notificaciones.", make:() => { const d = element("shape", {width:8, height:8}); d.appearance.shape.kind = "ellipse"; d.appearance.fill.color = "#ff6676"; d.bind.visible = {key:"notifications.pending", op:"truthy", value:""}; return W("Pendientes", [d], {actions:acts({left:"menu:notifications"})}) }},
    {id:"rory-icon", group:"rory", name:"Icono de Rory", description:"Sigilo con el color de su estado emocional y mensajes sin leer.", make:() => W("Rory", [element("rory", {width:22, height:22})], {actions:acts({left:"menu:rory", middle:"rory:chat"})})},
    {id:"rory-emotion", group:"rory", name:"Estado emocional de Rory", description:"Su emoción actual en texto.", make:() => W("Emoción de Rory", [element("rory", {width:18, height:18, rory:Object.assign(roryDefaults(), {badge:false})}), T("{rory.emotionLabel}", 12, {bind:Object.assign(bindDefaults(), {text:Object.assign(bindDefaults().text, {fallback:"Rory no está en marcha"})})})], {actions:acts({left:"menu:rory"})})},
    {id:"rory-unread", group:"rory", name:"Mensajes de Rory pendientes", description:"Número de mensajes sin leer (solo si hay).", make:() => { const t = T("{rory.unread}", 11); t.bind.visible = {key:"rory.pending", op:"truthy", value:""}; return W("Mensajes de Rory", [ico("chat", {width:16, height:16}), t], {actions:acts({left:"menu:rory"})}) }},
    {id:"rory-chat", group:"rory", name:"Chat de Rory", description:"Abre el chat de Rory.", make:() => W("Chat de Rory", [ico("chat")], {actions:acts({left:"rory:chat"})})},
    // ---- Sesión
    {id:"lock", group:"session", name:"Bloquear sesión", description:"Necesita un bloqueador de pantalla instalado.", make:() => W("Bloquear", [ico("lock")], {actions:acts({left:"session:lock"})})},
    {id:"suspend", group:"session", name:"Suspender", description:"Pide confirmación.", make:() => W("Suspender", [ico("moon")], {actions:acts({left:"session:suspend"})})},
    {id:"logout", group:"session", name:"Cerrar sesión", description:"Pide confirmación: se cierran todas las aplicaciones.", make:() => W("Cerrar sesión", [ico("logout")], {actions:acts({left:"session:logout"})})},
    {id:"reboot", group:"session", name:"Reiniciar", description:"Pide confirmación.", make:() => W("Reiniciar", [ico("reboot")], {actions:acts({left:"session:reboot"})})},
    {id:"poweroff", group:"session", name:"Apagar", description:"Pide confirmación.", make:() => W("Apagar", [ico("power")], {actions:acts({left:"session:poweroff"})})},
    {id:"session", group:"session", name:"Grupo de sesión", description:"Los cinco botones juntos, cada uno con su confirmación.", make:() => W("Sesión", [button("lock", "session:lock"), button("moon", "session:suspend"), button("logout", "session:logout"), button("reboot", "session:reboot"), button("power", "session:poweroff")], {spacing:8})},
    // ---- Básicos
    {id:"empty", group:"basic", name:"Módulo vacío", description:"Empieza desde cero: añade elementos y vincúlalos a datos.", make:() => W("Módulo vacío", [], {layout:"manual", width:64, height:28})},
    {id:"custom-button", group:"basic", name:"Botón personalizado", description:"Fondo, icono y texto; elige su acción.", make:() => W("Botón", [ico("star"), T("Botón", 12)], {appearance:capsuleLook("@accent", .9), padding:6, actions:acts({left:"none"})})},
    {id:"decor-pill", group:"basic", name:"Decoración", description:"Forma puramente decorativa (no recibe el puntero).", make:() => { const s = element("shape", {width:36, height:6}); s.appearance.shape.kind = "capsule"; return W("Decoración", [s]) }},
    {id:"label", group:"basic", name:"Etiqueta", description:"Texto libre.", make:() => W("Etiqueta", [T("Rory", 13)])},
    // ---- Controles de menú (fase 5)
    {id:"ctl-button", group:"controls", name:"Botón", description:"Fondo, icono y texto propios; elige su acción.", make:() => W("Botón", [ctl("button", {width:140, height:36, actions:acts({left:"none"})}, {label:"Botón", icon:"star"})])},
    {id:"ctl-wifi", group:"controls", name:"Interruptor de Wi-Fi", description:"Activa o desactiva el Wi-Fi; muestra si la operación sigue pendiente.", make:() => W("Wi-Fi", [ctl("switch", {width:200, height:32}, {label:"Wi-Fi", icon:"wifi-3", value:"wifi.enabled", target:"wifi.enabled"})])},
    {id:"ctl-bluetooth", group:"controls", name:"Interruptor de Bluetooth", description:"Activa o desactiva el Bluetooth.", make:() => W("Bluetooth", [ctl("switch", {width:200, height:32}, {label:"Bluetooth", icon:"bluetooth", value:"bluetooth.enabled", target:"bluetooth.enabled"})])},
    {id:"ctl-check", group:"controls", name:"Casilla (silenciar)", description:"Casilla vinculada al silencio de la salida.", make:() => W("Silencio", [ctl("check", {width:180, height:28}, {label:"Silenciar", value:"audio.muted", target:"audio.muted"})])},
    {id:"ctl-volume", group:"controls", name:"Deslizador de volumen", description:"Horizontal, vinculado al volumen de salida.", make:() => W("Volumen", [ctl("slider", {width:220, height:28}, {icon:"volume-2", value:"audio.volume", target:"audio.volume", showValue:true})])},
    {id:"ctl-brightness-v", group:"controls", name:"Deslizador vertical de brillo", description:"Al estilo de un centro de control de teléfono.", make:() => W("Brillo", [ctl("slider", {width:64, height:150}, {icon:"sun", value:"brightness.percent", target:"brightness.percent", orientation:"vertical", look:{thickness:64, radius:20, thumbSize:0}})])},
    {id:"ctl-knob", group:"controls", name:"Control circular de volumen", description:"Arco que se arrastra; también con la rueda y las flechas.", make:() => W("Volumen circular", [ctl("knob", {width:120, height:120}, {value:"audio.volume", target:"audio.volume", showValue:true, look:{thickness:10}})])},
    {id:"ctl-profiles", group:"controls", name:"Control segmentado (perfil energético)", description:"Ahorro, equilibrado y rendimiento.", make:() => W("Perfil energético", [ctl("segmented", {width:280, height:32}, {value:"power.profile", target:"power.profile",
        options:[{value:"power-saver", label:"Ahorro", icon:"gauge-low", action:{do:"none", arg:""}}, {value:"balanced", label:"Equilibrado", icon:"gauge", action:{do:"none", arg:""}}, {value:"performance", label:"Rendimiento", icon:"gauge-high", action:{do:"none", arg:""}}]})])},
    {id:"ctl-output", group:"controls", name:"Selector de salida de audio", description:"Menú desplegable con las salidas disponibles.", make:() => W("Salida de audio", [ctl("select", {width:240, height:32}, {icon:"headphones", value:"audio.device", target:"audio.device"})])},
    {id:"ctl-search", group:"controls", name:"Campo de búsqueda", description:"Filtra las listas del menú mientras escribes.", make:() => W("Búsqueda", [ctl("search", {width:260, height:34}, {icon:"search", target:"menu.search", placeholder:"Buscar…"})])},
    {id:"ctl-input", group:"controls", name:"Campo de texto", description:"Texto libre (no se guarda ni se envía a ningún sitio).", make:() => W("Campo de texto", [ctl("input", {width:220, height:32}, {placeholder:"Escribe aquí…"})])},
    {id:"ctl-tabs", group:"controls", name:"Pestañas (páginas del menú)", description:"Cambia de página; las pestañas se crean desde las páginas del menú.", make:() => W("Pestañas", [ctl("tabs", {width:280, height:32}, {target:"menu.page"})])},
    {id:"ctl-progress", group:"controls", name:"Barra de progreso", description:"Progreso de la canción; arrastra para avanzar si el reproductor lo permite.", make:() => W("Progreso", [ctl("progress", {width:240, height:8}, {value:"media.progress", target:"media.progress", look:{thickness:6}})])},
    {id:"ctl-separator", group:"controls", name:"Separador", description:"Línea divisoria; puede plegar una sección si le das esa acción.", make:() => W("Separador", [ctl("separator", {width:260, height:10, interactive:false})])},
    {id:"ctl-card", group:"controls", name:"Tarjeta", description:"Fondo redondeado para agrupar controles.", make:() => { const c = element("shape", {name:"Tarjeta", width:260, height:90}); c.appearance = cardLook("@background", .75, 16); return W("Tarjeta", [c], {layout:"manual", width:260, height:90}) }},
    // ---- Contenido dinámico
    {id:"dyn-calendar", group:"dynamic", name:"Calendario", description:"Mes navegable, día actual, selección y fines de semana; todo editable.", make:() => W("Calendario", [element("calendar", {})], {layout:"manual", width:260, height:280})},
    {id:"dyn-wifi", group:"dynamic", name:"Redes Wi-Fi", description:"Una fila por red: señal, nombre y estado. Clic conecta (redes guardadas o abiertas).", make:() => {
        const ic = element("icon", {x:10, y:10, width:20, height:20, icon:Object.assign(iconDefaults(), {mode:"builtin", builtin:"wifi-3", variants:[{when:{key:"item.level", op:"le", value:"1"}, mode:"builtin", builtin:"wifi-1", glyph:"", theme:"", resource:"", color:""}, {when:{key:"item.level", op:"le", value:"2"}, mode:"builtin", builtin:"wifi-2", glyph:"", theme:"", resource:"", color:""}]})})
        const lock = ico("lock", {name:"Protegida", x:224, y:12, width:16, height:16}); lock.bind.visible = {key:"item.secure", op:"truthy", value:""}; lock.opacity = .7
        return W("Redes Wi-Fi", [rep("wifi", rowTemplate(ic, "{item.signal}%", 250).concat([lock]), {width:250, height:200}, {itemHeight:40, sort:"active"})], {layout:"manual", width:250, height:200})
    }},
    {id:"dyn-bluetooth", group:"dynamic", name:"Dispositivos Bluetooth", description:"Emparejados: clic conecta o desconecta.", make:() => W("Dispositivos Bluetooth", [rep("bluetooth", rowTemplate("bluetooth", "{item.detail}", 250), {width:250, height:160}, {itemHeight:40})], {layout:"manual", width:250, height:160})},
    {id:"dyn-outputs", group:"dynamic", name:"Salidas de audio", description:"Elige el altavoz o los auriculares.", make:() => W("Salidas de audio", [rep("outputs", rowTemplate("headphones", "", 250), {width:250, height:130}, {itemHeight:40})], {layout:"manual", width:250, height:130})},
    {id:"dyn-streams", group:"dynamic", name:"Volumen por aplicación", description:"Un deslizador por aplicación que suena.", make:() => {
        const n = itemText("{item.name}", 12, {name:"Aplicación", x:0, y:0, width:240, height:18}); n.bind.text.maxLength = 32
        const sl = ctl("slider", {x:0, y:20, width:240, height:20}, {value:"item.volume", target:"item.volume", look:{thickness:5, thumbSize:12}})
        return W("Volumen por aplicación", [rep("streams", [n, sl], {width:240, height:150}, {itemHeight:44, empty:"Ninguna aplicación suena"})], {layout:"manual", width:240, height:150})
    }},
    {id:"dyn-players", group:"dynamic", name:"Reproductores activos", description:"Elige qué reproductor controlan los botones.", make:() => W("Reproductores", [rep("players", rowTemplate("music", "{item.title}", 250), {width:250, height:100}, {itemHeight:40})], {layout:"manual", width:250, height:100})},
    {id:"dyn-apps", group:"dynamic", name:"Aplicaciones en cuadrícula", description:"Iconos de las aplicaciones instaladas; se filtran con el campo de búsqueda.", make:() => {
        const bg = element("shape", {name:"Fondo", x:0, y:0, width:76, height:76, interactive:true, actions:acts({left:"item:activate"})}); bg.appearance = cardLook("@hover", 0, 14); bg.states = {hover:{"fill.opacity":.6}}
        const ic = element("image", {name:"Icono", x:22, y:8, width:32, height:32}); ic.bind.image = "item.icon"; ic.image.fit = "contain"
        const n = itemText("{item.name}", 10, {name:"Nombre", x:2, y:46, width:72, height:26}); n.text.align = "center"; n.bind.text.maxLength = 18
        return W("Aplicaciones", [rep("apps", [bg, ic, n], {width:330, height:260}, {direction:"grid", columns:4, itemWidth:76, itemHeight:76, spacing:6, sort:"name"})], {layout:"manual", width:330, height:260})
    }},
    {id:"dyn-windows", group:"dynamic", name:"Ventanas abiertas", description:"Clic enfoca la ventana.", make:() => {
        const ic = element("image", {name:"Icono", x:10, y:10, width:20, height:20}); ic.bind.image = "item.icon"
        return W("Ventanas", [rep("windows", rowTemplate(ic, "Espacio {item.workspace}", 260), {width:260, height:160}, {itemHeight:40, sort:"workspace"})], {layout:"manual", width:260, height:160})
    }},
    {id:"dyn-notifications", group:"dynamic", name:"Notificaciones", description:"Tarjeta por notificación con sus acciones anunciadas y cierre individual.", make:() => {
        const w = 300
        const card = element("shape", {name:"Tarjeta", x:0, y:0, width:w, height:84}); card.appearance = cardLook("@background", .8, 14)
        const app = itemText("{item.app} · {item.time}", 10, {name:"Aplicación y hora", x:12, y:6, width:w - 50, height:16}); app.opacity = .7
        const sum = itemText("{item.summary}", 13, {name:"Título", x:12, y:22, width:w - 24, height:20}); sum.bind.text.maxLength = 44
        const body = itemText("{item.body}", 11, {name:"Contenido", x:12, y:42, width:w - 24, height:18}); body.bind.text.maxLength = 56; body.opacity = .85
        const close = ctl("button", {name:"Cerrar", x:w - 30, y:6, width:22, height:22, actions:acts({left:"item:dismiss"})}, {icon:"close", look:{iconSize:12, radius:11}})
        const a0 = ctl("button", {name:"Acción 1", x:12, y:62, width:90, height:18, actions:acts({left:{do:"item:act", arg:"0"}})}, {label:"{item.action0}", look:{textSize:10, radius:9}})
        a0.bind.visible = {key:"item.action0", op:"truthy", value:""}
        const a1 = ctl("button", {name:"Acción 2", x:108, y:62, width:90, height:18, actions:acts({left:{do:"item:act", arg:"1"}})}, {label:"{item.action1}", look:{textSize:10, radius:9}})
        a1.bind.visible = {key:"item.action1", op:"truthy", value:""}
        return W("Notificaciones", [rep("notifications", [card, app, sum, body, close, a0, a1], {width:w, height:300}, {itemHeight:84, spacing:8, sort:"time", empty:"No hay notificaciones"})], {layout:"manual", width:w, height:300})
    }},
    {id:"dyn-workspaces", group:"dynamic", name:"Espacios de trabajo (lista)", description:"Un botón por espacio; clic va a él.", make:() => {
        const b = element("shape", {name:"Fondo", x:0, y:0, width:36, height:36, interactive:true, actions:acts({left:"item:activate"})}); b.appearance = cardLook("@hover", .4, 18); b.states = {hover:{"fill.opacity":.8}}
        const on = element("shape", {name:"Activo", x:0, y:0, width:36, height:36}); on.appearance = cardLook("@accent", 1, 18); on.bind.visible = {key:"item.active", op:"truthy", value:""}
        const n = itemText("{item.number}", 13, {x:0, y:8, width:36, height:20}); n.text.align = "center"
        return W("Espacios", [rep("workspaces", [b, on, n], {width:200, height:36}, {direction:"row", itemWidth:36, itemHeight:36})], {layout:"manual", width:200, height:36})
    }},
    {id:"dyn-eq", group:"dynamic", name:"Perfiles del ecualizador", description:"Perfiles de EasyEffects (si está instalado).", make:() => W("Ecualizador", [rep("eqpresets", rowTemplate("eq", "", 240), {width:240, height:130}, {itemHeight:40, empty:"EasyEffects no está disponible"})], {layout:"manual", width:240, height:130})},
    {id:"dyn-panel", group:"dynamic", name:"Panel existente (Wi-Fi, audio, ecualizador…)", description:"Incrusta uno de los paneles originales tal cual, sin rediseñarlo.", make:() => W("Panel existente", [element("panel", {})], {layout:"manual", width:340, height:360})},
    // ---- Navegación
    {id:"nav-back", group:"menu", name:"Botón volver", description:"Vuelve a la página o al menú anterior.", make:() => W("Volver", [ctl("button", {width:36, height:30, actions:acts({left:"menu:back"})}, {icon:"previous", look:{radius:15}})])},
    {id:"nav-close", group:"menu", name:"Botón cerrar", description:"Cierra el menú.", make:() => W("Cerrar", [ctl("button", {width:30, height:30, actions:acts({left:"menu:close"})}, {icon:"close", look:{radius:15, iconSize:12}})])},
    {id:"nav-submenu", group:"menu", name:"Abrir un submenú", description:"Botón que abre otro menú desde este (elige cuál en sus acciones).", make:() => W("Submenú", [ctl("button", {width:180, height:34, actions:acts({left:{do:"menu:open", arg:""}})}, {label:"Más opciones", icon:"next", look:{align:"start"}})])},
    {id:"nav-fold", group:"menu", name:"Encabezado plegable", description:"Título que pliega o despliega una sección (elige cuál en sus acciones).", make:() => W("Sección", [ctl("button", {width:260, height:28, actions:acts({left:{do:"menu:fold", arg:""}})}, {label:"Sección", icon:"tray", look:{align:"start", inactiveFill:"@background"}})])}
]
function template(id) { return templates.find(t => t.id === id) || null }
function make(id) {
    const t = template(id)
    if (!t) fail("Plantilla desconocida")
    const w = t.make()
    w.template = id
    return w
}

// ---------------------------------------------------------------- dibujo (lienzos)
// Icono vectorial incluido en un lienzo w × h (centrado, proporción 1:1).
function paintIcon(ctx, name, w, h, color, outline) {
    ctx.reset()
    const parts = icons[name] || icons.dot
    const s = Math.min(w, h) / 24
    ctx.save()
    ctx.translate((w - 24 * s) / 2, (h - 24 * s) / 2)
    ctx.scale(s, s)
    ctx.lineCap = "round"; ctx.lineJoin = "round"
    const draw = (stroke, col, extra) => {
        for (const p of parts) {
            ctx.globalAlpha = p.dim ? .28 : 1
            ctx.beginPath()
            ctx.path = p.d
            if (p.mode === "stroke" || stroke) { ctx.strokeStyle = col; ctx.lineWidth = (p.mode === "stroke" ? (p.w || 2) : 0) + extra; ctx.stroke() }
            else { ctx.fillStyle = col; ctx.fill() }
        }
    }
    if (outline && outline.enabled && outline.width > 0) draw(true, outline.color, 2 * outline.width / s)
    draw(false, color, 0)
    ctx.restore()
}
// Indicador: r = 0–1 (null = sin dato), col = color resuelto, track = color de pista.
function paintMeter(ctx, m, w, h, r, col, track, hist, label, font) {
    ctx.reset()
    const t = Math.max(.5, m.thickness)
    const has = r !== null && r !== undefined
    const rr = has ? Math.max(0, Math.min(1, r)) : 0
    const rect = (x, y, rw, rh, rad) => {
        rad = Math.max(0, Math.min(rad, rw / 2, rh / 2))
        ctx.beginPath()
        ctx.moveTo(x + rad, y); ctx.lineTo(x + rw - rad, y); ctx.arcTo(x + rw, y, x + rw, y + rad, rad)
        ctx.lineTo(x + rw, y + rh - rad); ctx.arcTo(x + rw, y + rh, x + rw - rad, y + rh, rad)
        ctx.lineTo(x + rad, y + rh); ctx.arcTo(x, y + rh, x, y + rh - rad, rad)
        ctx.lineTo(x, y + rad); ctx.arcTo(x, y, x + rad, y, rad); ctx.closePath()
    }
    const trackPaint = () => { ctx.globalAlpha = m.trackOpacity; ctx.fillStyle = track }
    switch (m.style) {
    case "hbar": case "vbar": {
        const vert = m.style === "vbar"
        const rad = m.round ? (vert ? w : h) / 2 : 0
        trackPaint(); rect(0, 0, w, h, rad); ctx.fill()
        if (has && rr > 0) { ctx.globalAlpha = 1; ctx.fillStyle = col; if (vert) rect(0, h * (1 - rr), w, h * rr, rad); else rect(0, 0, w * rr, h, rad); ctx.fill() }
        break
    }
    case "segments": {
        const n = Math.max(1, Math.round(m.segments)), gap = m.gap
        const vert = h > w * 1.4
        const on = has ? Math.round(rr * n) : 0
        for (let i = 0; i < n; i++) {
            const len = ((vert ? h : w) - gap * (n - 1)) / n
            const pos = i * (len + gap)
            if (i < on) { ctx.globalAlpha = 1; ctx.fillStyle = col } else trackPaint()
            // Barras de señal: crecen de altura cuando el indicador es más ancho que alto y tiene pocos segmentos.
            const grow = !vert && n <= 6 ? (i + 1) / n : 1
            if (vert) rect(0, h - pos - len, w, len, m.round ? Math.min(len, w) / 4 : 0)
            else rect(pos, h * (1 - grow), len, h * grow, m.round ? Math.min(len, h) / 4 : 0)
            ctx.fill()
        }
        break
    }
    case "ring": case "arc": {
        const sweep = m.style === "ring" ? 360 : Math.min(359.9, m.sweep)
        const start = (m.style === "ring" ? m.start : m.start) * Math.PI / 180
        const cx = w / 2, cy = h / 2, rad = Math.max(1, Math.min(w, h) / 2 - t / 2)
        ctx.lineWidth = t; ctx.lineCap = m.round ? "round" : "butt"
        trackPaint(); ctx.strokeStyle = track; ctx.beginPath(); ctx.arc(cx, cy, rad, start, start + sweep * Math.PI / 180, false); ctx.stroke()
        if (has && rr > 0) { ctx.globalAlpha = 1; ctx.strokeStyle = col; ctx.beginPath(); ctx.arc(cx, cy, rad, start, start + sweep * rr * Math.PI / 180, false); ctx.stroke() }
        break
    }
    case "graph": {
        const pts = hist || []
        trackPaint(); rect(0, 0, w, h, m.round ? 3 : 0); ctx.fill()
        if (pts.length > 1) {
            const lo = m.min, hi = m.max === m.min ? m.min + 1 : m.max
            const n = Math.max(2, Math.min(pts.length, m.history))
            const seg = pts.slice(-n)
            const step = w / (n - 1)
            const yOf = v => { let q = (v - lo) / (hi - lo); q = Math.max(0, Math.min(1, m.invert ? 1 - q : q)); return h - q * (h - t) - t / 2 }
            ctx.globalAlpha = 1; ctx.beginPath()
            seg.forEach((v, i) => { const x = (n - seg.length + i) * step; if (i === 0) ctx.moveTo(x, yOf(v)); else ctx.lineTo(x, yOf(v)) })
            ctx.strokeStyle = col; ctx.lineWidth = Math.min(t, 3); ctx.lineJoin = "round"; ctx.stroke()
            ctx.lineTo(w, h); ctx.lineTo((n - seg.length) * step, h); ctx.closePath(); ctx.globalAlpha = .22; ctx.fillStyle = col; ctx.fill()
        }
        break
    }
    case "color": {
        ctx.globalAlpha = has ? 1 : m.trackOpacity; ctx.fillStyle = has ? col : track
        if (m.round) { ctx.beginPath(); ctx.ellipse(0, 0, w, h); ctx.fill() } else { rect(0, 0, w, h, 0); ctx.fill() }
        break
    }
    case "number": {
        ctx.globalAlpha = has ? 1 : .5; ctx.fillStyle = has ? col : track
        ctx.font = font; ctx.textAlign = "center"; ctx.textBaseline = "middle"
        ctx.fillText(label, w / 2, h / 2)
        break
    }
    }
    ctx.globalAlpha = 1
}
// Visualizador: barras, línea o puntos a partir del espectro existente.
function paintViz(ctx, v, w, h, spectrum, col) {
    ctx.reset()
    const n = Math.max(2, Math.round(v.bands))
    const src = spectrum || []
    const vals = []
    let peak = 1
    for (let i = 0; i < n; i++) {
        let s = 0, c = 0
        const a = Math.floor(i * src.length / n), b = Math.max(a + 1, Math.floor((i + 1) * src.length / n))
        for (let j = a; j < b && j < src.length; j++) { s += src[j]; c++ }
        const x = c ? s / c : 0
        vals.push(x); peak = Math.max(peak, x)
    }
    const norm = Math.max(peak, 300)   // ganancia automática con suelo (silencio = barras bajas)
    ctx.fillStyle = col; ctx.strokeStyle = col
    const bw = (w - v.gap * (n - 1)) / n
    if (v.style === "line") ctx.beginPath()
    vals.forEach((x, i) => {
        const q = Math.max(.06, Math.min(1, x / norm * v.gain))
        const bh = q * h
        const px = i * (bw + v.gap)
        if (v.style === "bars") {
            const y = v.mirror ? (h - bh) / 2 : h - bh
            const r = v.round ? Math.min(bw / 2, 3) : 0
            ctx.beginPath(); ctx.moveTo(px + r, y); ctx.lineTo(px + bw - r, y); ctx.arcTo(px + bw, y, px + bw, y + r, r)
            ctx.lineTo(px + bw, y + bh); ctx.lineTo(px, y + bh); ctx.lineTo(px, y + r); ctx.arcTo(px, y, px + r, y, r); ctx.closePath(); ctx.fill()
        } else if (v.style === "dots") { ctx.beginPath(); ctx.ellipse(px + bw / 2 - 1.5, h - bh, 3, 3); ctx.fill() }
        else { const cx = px + bw / 2; if (i === 0) ctx.moveTo(cx, h - bh); else ctx.lineTo(cx, h - bh) }
    })
    if (v.style === "line") { ctx.lineWidth = 2; ctx.lineJoin = "round"; ctx.stroke() }
}
// Color del indicador según su modo (fijo, umbrales con histéresis o degradado).
function meterColor(m, v, memo, pal) {
    if (v === null || v === undefined || !Number.isFinite(v)) return G.hex(m.color, pal)
    if (m.mode === "thresholds" && m.stops.length) {
        const i = D.thresholdIndex(m.stops, v, memo ? memo.index : undefined, m.hysteresis)
        if (memo) memo.index = i
        return G.hex(i < 0 ? m.color : m.stops[i].color, pal)
    }
    if (m.mode === "gradient" && m.stops.length) return D.gradientColor(m.stops.map(s => ({at:s.at, color:G.hex(s.color, pal)})), v)
    return G.hex(m.color, pal)
}
