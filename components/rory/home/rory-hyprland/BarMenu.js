.pragma library
.import "BarGraphics.js" as G
.import "BarData.js" as D
.import "BarFx.js" as F

// Rory Bar Studio · fase 5 · Rory Menu Studio (lógica pura, sin estado).
//
// Un menú es una composición del MISMO catálogo que las barras (apariencia,
// capas, contenedores, módulos con elementos, comportamientos) con una clave
// `menu` que dice cómo se abre, se coloca y se cierra. Por eso reutiliza sin
// cambios el motor gráfico (fase 2), los módulos y datos compartidos (fase 3) y
// los estados, animaciones y reglas (fase 4), y viaja con los perfiles.
//
//   menu.open    dónde aparece respecto a lo que lo abre (debajo, encima, lados,
//                centrado en el módulo, en la barra o en la pantalla, posición propia)
//   menu.size    crece con su contenido (con desplazamiento interno al llegar al
//                límite de la pantalla) o tamaño fijo
//   menu.close   Esc, clic exterior, retirar el puntero, tras una acción, temporizador
//   menu.anim    apertura y cierre (estados del motor de la fase 4, interrumpibles)
//   menu.pages   páginas; los contenedores eligen en cuál se ven (page = "" → en todas)
// El estado de un menú abierto (página, historial, plegados, cadena) vive solo en
// memoria y nunca se guarda en el catálogo.

const VERSION = 1
const limits = {pages:12, chain:6, open:8}
function copy(v) { return v === undefined ? undefined : JSON.parse(JSON.stringify(v)) }
function fail(m) { throw new Error(m) }
function clamp(v, lo, hi) { return Math.max(lo, Math.min(hi, v)) }
const idPattern = /^[a-z][a-z0-9_-]{0,31}$/
const refPattern = /^[A-Za-z0-9-]{1,64}$/
let counter = 0
function newId(prefix) { return prefix + "-" + Date.now().toString(36) + (counter++).toString(36) + Math.random().toString(36).slice(2, 5) }

// ---------------------------------------------------------------- opciones
const places = ["below", "above", "left", "right", "module-center", "bar-center", "screen-center", "custom"]
const placeNames = {below:"Debajo de lo que lo abre", above:"Encima", left:"A la izquierda", right:"A la derecha", "module-center":"Centrado en el módulo",
    "bar-center":"Centrado respecto a la barra", "screen-center":"Centrado en la pantalla", custom:"Posición propia (anclaje y X/Y del menú)"}
const aligns = ["center", "start", "end"]
const alignNames = {center:"Centrado", start:"Al inicio (izquierda / arriba)", end:"Al final (derecha / abajo)"}
const anchorTos = ["trigger", "bar", "screen"]
const anchorToNames = {trigger:"Lo que lo abre (módulo, elemento o menú)", bar:"Otra barra", screen:"La pantalla"}
const sizeModes = ["content", "fixed"]
const sizeModeNames = {content:"Crecer con el contenido (desplazamiento interno al llegar al límite)", fixed:"Tamaño fijo (ancho y alto del menú; desplazamiento interno)"}
const exclusives = ["close-others", "keep"]
const exclusiveNames = {"close-others":"Abrirlo cierra los demás menús (salvo su propia cadena)", keep:"Los demás menús siguen abiertos"}
const animPresets = ["fade-scale", "fade", "drop", "grow", "island", "none"]
const animNames = {"fade-scale":"Aparecer y escalar", fade:"Aparecer gradualmente", drop:"Caer suavemente desde lo que lo abre",
    grow:"Crecer desde lo que lo abre", island:"Surgir de la cápsula (Dynamic Island)", none:"Sin animación"}

function pageDefaults(id, name) { return {id:id || "main", name:name || "Principal"} }
function menuDefaults() {
    return {v:VERSION, category:"", description:"",
        open:{place:"below", align:"center", gap:8, anchorTo:"trigger", bar:"", follow:false, flip:true},
        size:{mode:"content", maxWidth:0, maxHeight:0},
        close:{escape:true, outside:true, leave:false, afterAction:false, timeout:0},
        delays:{open:0, close:300},
        modal:false, exclusive:"close-others", keyboard:true,
        anim:{preset:"fade-scale", duration:180, easing:Object.assign(F.easingDefaults(), {type:"out"})},
        pages:[pageDefaults()], start:"main"}
}
const categories = [{id:"control", name:"Centros de control"}, {id:"connectivity", name:"Conectividad"}, {id:"audio", name:"Audio y multimedia"},
    {id:"system", name:"Sistema"}, {id:"desktop", name:"Escritorio y aplicaciones"}, {id:"time", name:"Fecha y hora"},
    {id:"notifications", name:"Notificaciones y Rory"}, {id:"session", name:"Sesión"}, {id:"other", name:"Otros"}]
const categoryIds = categories.map(c => c.id)

// ---------------------------------------------------------------- validación
function fillIn(o, d) {
    for (const k in d) {
        if (o[k] === undefined) o[k] = copy(d[k])
        else if (d[k] && typeof d[k] === "object" && !Array.isArray(d[k]) && o[k] && typeof o[k] === "object" && !Array.isArray(o[k])) fillIn(o[k], d[k])
    }
    return o
}
function only(o, d, what) { for (const k in o) if (!(k in d)) fail("Propiedad desconocida en " + what + ": " + k) }
function num(v, lo, hi, what) { if (typeof v !== "number" || !Number.isFinite(v) || v < lo || v > hi) fail("Valor fuera de rango: " + what); return v }
function bool(v, what) { if (typeof v !== "boolean") fail("Ajuste inválido: " + what); return v }
function oneOf(v, list, what) { if (list.indexOf(v) < 0) fail("Opción inválida: " + what); return v }
function normalizeMenu(m) {
    if (!m || typeof m !== "object" || Array.isArray(m)) fail("Ajustes de menú inválidos")
    const d = menuDefaults()
    fillIn(m, d); only(m, d, "el menú")
    for (const k of ["open", "size", "close", "delays", "anim"]) { if (!m[k] || typeof m[k] !== "object" || Array.isArray(m[k])) fail("Ajustes de menú inválidos: " + k); only(m[k], d[k], "el menú (" + k + ")") }
    num(m.v, 1, VERSION, "versión del menú")
    if (typeof m.category !== "string" || (m.category !== "" && categoryIds.indexOf(m.category) < 0)) fail("Categoría de menú inválida")
    if (typeof m.description !== "string" || m.description.length > 200) fail("Descripción demasiado larga")
    oneOf(m.open.place, places, "colocación"); oneOf(m.open.align, aligns, "alineación"); oneOf(m.open.anchorTo, anchorTos, "anclaje")
    num(m.open.gap, -200, 400, "separación"); bool(m.open.follow, "acompañar a la barra"); bool(m.open.flip, "dar la vuelta")
    if (typeof m.open.bar !== "string" || (m.open.bar !== "" && !refPattern.test(m.open.bar))) fail("Barra de anclaje inválida")
    oneOf(m.size.mode, sizeModes, "tamaño"); num(m.size.maxWidth, 0, 8192, "ancho máximo"); num(m.size.maxHeight, 0, 8192, "alto máximo")
    for (const k of ["escape", "outside", "leave", "afterAction"]) bool(m.close[k], "cierre")
    num(m.close.timeout, 0, 600000, "cierre automático")
    num(m.delays.open, 0, 5000, "retraso de apertura"); num(m.delays.close, 0, 5000, "retraso de cierre")
    bool(m.modal, "modal"); bool(m.keyboard, "teclado"); oneOf(m.exclusive, exclusives, "otros menús")
    oneOf(m.anim.preset, animPresets, "animación"); num(m.anim.duration, 0, 3000, "duración"); F.checkEasing(m.anim.easing, "la apertura")
    if (!Array.isArray(m.pages) || m.pages.length < 1 || m.pages.length > limits.pages) fail("Un menú tiene entre 1 y " + limits.pages + " páginas")
    const ids = {}
    for (const p of m.pages) {
        if (!p || typeof p !== "object") fail("Página inválida")
        fillIn(p, pageDefaults("x", "x")); only(p, pageDefaults(), "la página")
        if (!idPattern.test(p.id) || ids[p.id]) fail("Identificador de página inválido o repetido: " + p.id)
        ids[p.id] = true
        if (typeof p.name !== "string" || !p.name.trim() || p.name.length > 60) fail("Nombre de página inválido")
    }
    if (!ids[m.start]) fail("La página inicial no existe")
    return m
}
// Opciones de contenedor propias de los menús (opcionales en cualquier composición).
const arrangeModes = ["line", "grid", "flow", "overlay", "radial"]
const arrangeNames = {line:"En línea (horizontal o vertical)", grid:"Cuadrícula (filas y columnas)", flow:"Adaptable (salta de línea)", overlay:"Superpuesta", radial:"Radial"}
const scrolls = ["none", "vertical", "horizontal"]
function arrangeDefaults() { return {mode:"line", columns:2, scroll:"none", maxWidth:0, maxHeight:0, minWidth:0, minHeight:0, radius:80, startAngle:-90, sweep:360, stretch:false, margins:[0, 0, 0, 0]} }
function normalizeArrange(a) {
    if (!a || typeof a !== "object" || Array.isArray(a)) fail("Distribución inválida")
    const d = arrangeDefaults()
    fillIn(a, d); only(a, d, "la distribución")
    oneOf(a.mode, arrangeModes, "distribución"); oneOf(a.scroll, scrolls, "desplazamiento")
    num(a.columns, 1, 24, "columnas"); for (const k of ["maxWidth", "maxHeight", "minWidth", "minHeight"]) num(a[k], 0, 8192, k)
    num(a.radius, 0, 2000, "radio"); num(a.startAngle, -360, 360, "ángulo inicial"); num(a.sweep, 1, 360, "recorrido"); bool(a.stretch, "estirar")
    if (!Array.isArray(a.margins) || a.margins.length !== 4) fail("Márgenes inválidos")
    a.margins.forEach(v => num(v, 0, 400, "margen"))
    return a
}
const folds = ["none", "open", "closed"]
const foldNames = {none:"No se pliega", open:"Plegable (empieza abierta)", closed:"Plegable (empieza plegada)"}
function checkPage(v) { if (typeof v !== "string" || (v !== "" && !idPattern.test(v))) fail("Página inválida") }
function checkFold(v) { if (folds.indexOf(v) < 0) fail("Plegado inválido") }

// ---------------------------------------------------------------- colocación
// size = {w, h} del menú; anchor = rectángulo de lo que lo abre (coordenadas de la
// pantalla); bar = rectángulo de la barra de origen; usable = zona útil (sin los
// espacios reservados por otras barras). Devuelve la esquina superior izquierda
// del menú, dentro de la zona útil (con 6 px de margen) y la colocación final.
function place(menu, size, anchor, bar, usable, docAnchor, offset) {
    const o = menu.open, g = o.gap, w = size.w, h = size.h, m = 6
    const a = anchor || {x:usable.x + usable.width / 2, y:usable.y + usable.height / 2, width:0, height:0}
    const along = (start, len, aw) => o.align === "start" ? start : o.align === "end" ? start + aw - len : start + aw / 2 - len / 2
    let p = o.place, x = 0, y = 0
    if (!anchor && (p === "below" || p === "above" || p === "left" || p === "right" || p === "module-center")) p = "screen-center"
    const fitsBelow = a.y + a.height + g + h <= usable.y + usable.height - m
    const fitsAbove = a.y - g - h >= usable.y + m
    const fitsRight = a.x + a.width + g + w <= usable.x + usable.width - m
    const fitsLeft = a.x - g - w >= usable.x + m
    if (o.flip) {
        if (p === "below" && !fitsBelow && fitsAbove) p = "above"
        else if (p === "above" && !fitsAbove && fitsBelow) p = "below"
        else if (p === "right" && !fitsRight && fitsLeft) p = "left"
        else if (p === "left" && !fitsLeft && fitsRight) p = "right"
    }
    switch (p) {
    case "below": x = along(a.x, w, a.width); y = a.y + a.height + g; break
    case "above": x = along(a.x, w, a.width); y = a.y - g - h; break
    case "right": x = a.x + a.width + g; y = along(a.y, h, a.height); break
    case "left": x = a.x - g - w; y = along(a.y, h, a.height); break
    case "module-center": x = a.x + a.width / 2 - w / 2; y = a.y + a.height / 2 - h / 2; break
    case "bar-center": {
        const b = bar || a
        const vertical = b.height > b.width
        if (vertical) { x = b.x + b.width / 2 < usable.x + usable.width / 2 ? b.x + b.width + g : b.x - g - w; y = b.y + b.height / 2 - h / 2 }
        else { x = b.x + b.width / 2 - w / 2; y = b.y + b.height / 2 < usable.y + usable.height / 2 ? b.y + b.height + g : b.y - g - h }
        break
    }
    case "custom": {
        const an = docAnchor || "center"
        x = an.indexOf("left") >= 0 ? usable.x + m : an.indexOf("right") >= 0 ? usable.x + usable.width - w - m : usable.x + (usable.width - w) / 2
        y = an.indexOf("top") >= 0 ? usable.y + m : an.indexOf("bottom") >= 0 ? usable.y + usable.height - h - m : usable.y + (usable.height - h) / 2
        break
    }
    default: x = usable.x + (usable.width - w) / 2; y = usable.y + (usable.height - h) / 2
    }
    x += offset ? offset.x : 0; y += offset ? offset.y : 0
    const cx = clamp(Math.round(x), usable.x + m, Math.max(usable.x + m, usable.x + usable.width - w - m))
    const cy = clamp(Math.round(y), usable.y + m, Math.max(usable.y + m, usable.y + usable.height - h - m))
    return {x:cx, y:cy, place:p, clamped:cx !== Math.round(x) || cy !== Math.round(y)}
}
// Tamaño final del menú: con «crecer con el contenido», el del contenido entre el
// tamaño del diseño (mínimo) y el máximo; nunca mayor que la zona útil.
function fitSize(menuDoc, content, usable) {
    const s = menuDoc.menu.size, m = 12
    const maxW = Math.min(usable.width - m, s.maxWidth > 0 ? s.maxWidth : 8192), maxH = Math.min(usable.height - m, s.maxHeight > 0 ? s.maxHeight : 8192)
    let w = menuDoc.width, h = menuDoc.height
    if (s.mode === "content" && content) { w = Math.max(16, content.w); h = Math.max(16, content.h) }
    return {w:Math.round(clamp(w, 16, Math.max(16, maxW))), h:Math.round(clamp(h, 16, Math.max(16, maxH))), scroll:s.mode === "content" ? (content && (content.h > maxH || content.w > maxW)) : !!content && (content.h > h || content.w > w)}
}
// Zona útil de un monitor: pantalla menos los espacios reservados (Hyprland
// «reserved» = [izquierda, arriba, derecha, abajo]).
function usableArea(sw, sh, reserved) {
    const r = Array.isArray(reserved) && reserved.length === 4 ? reserved.map(v => Math.max(0, Number(v) || 0)) : [0, 0, 0, 0]
    return {x:r[0], y:r[1], width:Math.max(32, sw - r[0] - r[2]), height:Math.max(32, sh - r[1] - r[3])}
}

// ---------------------------------------------------------------- apertura y cierre (motor de la fase 4)
// Comportamiento efectivo de un menú abierto: el suyo (si tiene) más un estado
// reservado «menu-closed» y sus transiciones. Abrir = salir de ese estado; cerrar =
// volver a él (interrumpible: sale del valor que se ve en ese momento).
const closedState = "menu-closed"
function closedProps(menu, anchor, size, place) {
    const a = menu.anim
    switch (a.preset) {
    case "fade": return {opacity:0}
    case "drop": return {opacity:0, dy:place === "above" ? 10 : place === "left" ? 0 : place === "right" ? 0 : -10, dx:place === "left" ? 10 : place === "right" ? -10 : 0}
    case "grow": return {opacity:0, scale:.6}
    case "island": {
        const w = anchor ? clamp(Math.round(anchor.width), 1, 8192) : Math.round(size.w * .4)
        const h = anchor ? clamp(Math.round(anchor.height), 1, 8192) : 36
        return {width:Math.min(size.w, w), height:Math.min(size.h, h), radius:Math.round(h / 2), content:0}
    }
    case "none": return {opacity:0}
    default: return {opacity:0, scale:.94}
    }
}
function openFx(doc, anchor, size, place) {
    const menu = doc.menu
    const fx = doc.fx ? copy(doc.fx) : F.fxDefaults(true)
    fx.states = fx.states.filter(s => s.id !== closedState).concat([{id:closedState, name:"Menú cerrado", props:closedProps(menu, anchor, size, place), hide:[]}])
    const dur = menu.anim.preset === "none" ? 1 : menu.anim.duration
    const island = menu.anim.preset === "island"
    fx.transitions = fx.transitions.filter(t => t.from !== closedState && t.to !== closedState).concat([
        Object.assign(F.transitionDefaults(closedState, "*"), {id:"menu-open", duration:Math.max(1, dur), easing:copy(menu.anim.easing), order:island ? "content-last" : "together", reverse:"own"}),
        Object.assign(F.transitionDefaults("*", closedState), {id:"menu-close", duration:Math.max(1, Math.round(dur * .8)), easing:Object.assign(F.easingDefaults(), {type:"in-out"}), order:island ? "content-first" : "together", reverse:"own"})])
    fx.initial = closedState
    if (island) { fx.anchorX = "center"; fx.anchorY = place === "module-center" || place === "screen-center" ? "center" : place === "above" ? "end" : "start" }
    else { fx.anchorX = "center"; fx.anchorY = "center" }
    if (!fx.visibility) Object.assign(fx, {visibility:F.visibilityDefaults(), zones:[], rules:[], fps:30})
    fx.visibility.mode = "always"; fx.zones = []
    if (fx.visibility.exceptions) Object.assign(fx.visibility.exceptions, {apps:[], fullscreen:"ignore", maximized:"ignore", floating:"ignore"})
    return fx
}
function closeTime(menu) { return menu.anim.preset === "none" ? 0 : Math.round(menu.anim.duration * .8) + 40 }

// ---------------------------------------------------------------- referencias
// Menús que abre una composición (acciones «menu:open» de sus módulos y elementos).
function menuRefs(doc) {
    const out = []
    const look = acts => { if (!acts) return; for (const k in acts) { const a = acts[k]; if (a && (a.do === "menu:open" || a.do === "menu:toggle") && a.arg && out.indexOf(a.arg) < 0) out.push(a.arg) } }
    const visitEl = list => { for (const e of list || []) { look(e.actions); if (e.control && e.control.options) for (const o of e.control.options) if (o.action && (o.action.do === "menu:open" || o.action.do === "menu:toggle") && o.action.arg && out.indexOf(o.action.arg) < 0) out.push(o.action.arg); visitEl(e.children); if (e.repeat) visitEl(e.repeat.template) } }
    const visit = list => { for (const n of list || []) { look(n.actions); visitEl(n.elements); visit(n.children) } }
    visit(doc.children)
    if (doc.fx) for (const r of doc.fx.rules || []) for (const a of r.then) {
        if ((a.do === "menu.open" || a.do === "menu.toggle" || a.do === "bar.show" || a.do === "bar.toggle") && a.target && refPattern.test(a.target) && out.indexOf(a.target) < 0) out.push(a.target)
        if (a.do === "action" && /^menu:(open|toggle)\|/.test(a.arg)) { const id = a.arg.split("|")[1]; if (id && out.indexOf(id) < 0) out.push(id) }
    }
    return out
}
// ¿Abrir «child» desde «parent» crearía un ciclo? chain = ids de la cadena abierta.
function wouldCycle(chain, child) { return chain.indexOf(child) >= 0 }

// ---------------------------------------------------------------- calendario
const weekdayNames = ["domingo", "lunes", "martes", "miércoles", "jueves", "viernes", "sábado"]
const monthNames = ["enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto", "septiembre", "octubre", "noviembre", "diciembre"]
function leapYear(y) { return (y % 4 === 0 && y % 100 !== 0) || y % 400 === 0 }
function daysIn(y, m) { return [31, leapYear(y) ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][((m % 12) + 12) % 12] }
// Mes normalizado (m puede salirse de 0–11: cambia de año).
function monthOf(y, m) { const t = y * 12 + m; return {year:Math.floor(t / 12), month:((t % 12) + 12) % 12} }
// Celdas de un mes: 6 filas × 7 columnas, empezando en el primer día de la semana
// elegido (0 = domingo, 1 = lunes). Cada celda: {y, m, d, other, weekend, today, key}.
function monthCells(year, month, firstDay, today, weekend) {
    const n = monthOf(year, month)
    const first = new Date(n.year, n.month, 1).getDay()
    const lead = ((first - firstDay) % 7 + 7) % 7
    const prev = monthOf(n.year, n.month - 1), next = monthOf(n.year, n.month + 1)
    const dim = daysIn(n.year, n.month), pdim = daysIn(prev.year, prev.month)
    const wk = weekend || [0, 6]
    const out = []
    for (let i = 0; i < 42; i++) {
        let y = n.year, m = n.month, d = i - lead + 1, other = false
        if (d < 1) { y = prev.year; m = prev.month; d = pdim + d; other = true }
        else if (d > dim) { y = next.year; m = next.month; d = d - dim; other = true }
        const wd = (firstDay + i) % 7
        const t = today && today.getFullYear() === y && today.getMonth() === m && today.getDate() === d
        out.push({y:y, m:m, d:d, other:other, weekend:wk.indexOf(wd) >= 0, today:!!t, key:y + "-" + (m + 1) + "-" + d, weekday:wd})
    }
    return out
}
// Nombres de los días en el orden de la semana elegida.
function weekdayLabels(firstDay, style) {
    const out = []
    for (let i = 0; i < 7; i++) {
        const n = weekdayNames[(firstDay + i) % 7]
        out.push(style === "long" ? n.charAt(0).toUpperCase() + n.slice(1) : style === "letter" ? n.charAt(0).toUpperCase() : n.slice(0, 2).charAt(0).toUpperCase() + n.slice(1, 2))
    }
    return out
}
function monthLabel(year, month, style, yearStyle) {
    const n = monthOf(year, month), name = monthNames[n.month]
    const m = style === "short" ? name.slice(0, 3) : style === "number" ? String(n.month + 1).padStart(2, "0") : name
    const y = yearStyle === "short" ? String(n.year % 100).padStart(2, "0") : yearStyle === "none" ? "" : String(n.year)
    const cap = m.charAt(0).toUpperCase() + m.slice(1)
    return y ? cap + " " + y : cap
}

// ---------------------------------------------------------------- comprobaciones de un menú
// Avisos (no errores): referencias a menús o barras que no existen, ciclos directos.
function warnings(doc, all) {
    const out = []
    const ids = (all || []).map(b => b.id)
    for (const r of menuRefs(doc)) {
        if (r === doc.id) out.push("El menú se abre a sí mismo: la acción no hará nada.")
        else if (ids.indexOf(r) < 0) out.push("Abre un menú que no está en este perfil («" + r + "»).")
    }
    if (doc.menu && doc.menu.open.anchorTo === "bar" && doc.menu.open.bar && ids.indexOf(doc.menu.open.bar) < 0) out.push("La barra de anclaje no está en este perfil.")
    return out
}
