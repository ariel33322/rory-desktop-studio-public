.pragma library
.import "TaskbarModel.js" as Legacy
.import "BarGraphics.js" as G
.import "BarModules.js" as M
.import "BarFx.js" as F
.import "BarMenu.js" as Menu
.import "RoryBarStyle.js" as RStyle

// Rory Bar Studio · motor modular de barras (fases 1, 2 y 3).
//
// Composición del escritorio = lista de barras. Cada barra:
//   barra → contenedores → (grupos →) módulos funcionales y elementos visuales
//   barra → capas, en orden de abajo arriba: formas, imágenes, textos, grupos y
//           dos capas especiales movibles: «background» (fondo de la barra) y
//           «content» (contenedores y módulos). Por defecto no reciben el puntero.
// Barra, nodos y capas tienen `appearance` (BarGraphics.js): forma, relleno,
// contorno, efectos y recortes no destructivos; y `states` = {estado: {ruta: valor}}
// sobre la apariencia; resolve() los aplica.
// Los perfiles (layouts) guardan composiciones completas; "working" es la
// composición en pantalla, con cambios sin guardar respecto a su perfil.
// Fase 3: nodo «widget» (módulo de composición libre, BarModules.js) con sus
// propios elementos (capas con datos, estados y acciones).

const VERSION = 4
const MAX_DEPTH = 4

// Módulos funcionales: los de TaskbarModule (servicios compartidos) + centro de control.
// Integración de RoryBar: «rory» = una parte nativa de la barra principal (mismo
// dibujo y mismos servicios que RoryBar), utilizable en cualquier barra.
const moduleKinds = Legacy.modules.concat(["center", "rory"])
const moduleNames = {workspaces:"Espacios de trabajo", windows:"Ventanas abiertas", launcher:"Lanzador",
    clock:"Reloj y calendario", audio:"Volumen", battery:"Batería", network:"Red", tray:"Bandeja del sistema",
    media:"Multimedia", center:"Centro de control", rory:"Parte de RoryBar"}
const roryParts = ["workspaces", "separator", "windowIcon", "title", "ornament", "network", "bluetooth", "audio", "battery",
    "notifications", "assistant", "statusSeparator", "clock", "power", "updates", "aiMonitor"]
const roryPartNames = {workspaces:"Espacios de trabajo (RoryBar)", separator:"Separador de espacios (RoryBar)", windowIcon:"Icono de la ventana activa (RoryBar)",
    title:"Título de la ventana (RoryBar)", ornament:"Ornamento central (RoryBar)", network:"Red (RoryBar)", bluetooth:"Bluetooth (RoryBar)",
    audio:"Audio (RoryBar)", battery:"Batería (RoryBar)", notifications:"Notificaciones (RoryBar)", assistant:"Rory: chat y avisos (RoryBar)",
    statusSeparator:"Separador del reloj (RoryBar)", clock:"Hora y fecha (RoryBar)", power:"Energía (RoryBar)", updates:"Actualizaciones (RoryBar)", aiMonitor:"Monitoreo de IA (RoryBar)"}
const visualKinds = ["text", "icon", "spacer", "separator", "image"]
const visualNames = {text:"Texto", icon:"Icono (símbolo)", spacer:"Espacio flexible", separator:"Separador", image:"Imagen"}
const stateNames = ["normal", "hover", "pressed", "expanded", "collapsed", "hidden", "active", "inactive"]
const layerKinds = ["shape", "image", "text", "group"]
const layerNames = {shape:"Forma", image:"Imagen", text:"Texto", group:"Grupo", background:"Fondo de la barra", content:"Contenido (contenedores y módulos)"}
const edges = ["top", "bottom", "left", "right"]
const anchors = ["top-left", "top", "top-right", "left", "center", "right", "bottom-left", "bottom", "bottom-right"]
const stackings = ["below", "above", "top"]
const imagePattern = /^(?:[0-9a-f]{64}|\/[^\0]+\.(?:png|jpe?g|webp|svg|gif|apng))$/i

// Valores visuales que lee TaskbarModule/TaskbarButton (mismos nombres que v1).
function lookDefaults() {
    return {iconColor:"#f4d9e7", textColor:"#f4e6ee", activeColor:"#824259", hoverColor:"#604457",
        iconSize:20, textSize:13, radius:8, duration:170, hoverScale:1, workspaceGap:4}
}
// Apariencia «como la fase 1»: relleno, contorno interior y esquinas iguales.
function simpleLook(fill, fillOpacity, border, borderWidth, radius, opacity) {
    const a = G.appearanceDefaults()
    if (fill) { a.fill.type = "solid"; a.fill.color = fill; a.fill.opacity = fillOpacity === undefined ? 1 : fillOpacity }
    if (border && borderWidth > 0) { a.stroke.enabled = true; a.stroke.color = border; a.stroke.width = borderWidth; a.stroke.align = "inside" }
    a.shape.corners = [radius || 0, radius || 0, radius || 0, radius || 0]
    a.opacity = opacity === undefined ? 1 : opacity
    return a
}
// Opciones propias de cada módulo (independientes entre módulos iguales).
function moduleProps(kind) {
    switch (kind) {
    case "clock": return {date:true, hour24:true, dateFormat:"ddd dd MMM"}
    case "windows": return {groupWindows:true, favorites:""}
    case "launcher": return {launcher:""}
    case "audio": return {volumeStep:5}
    case "battery": return {hideBattery:true}
    case "network": return {network:""}
    case "media": return {hideMedia:true}
    case "center": return {config:Legacy.centerDefaults()}
    case "rory": return {part:"network"}
    default: return {}
    }
}
function visualProps(kind) {
    switch (kind) {
    case "text": return {text:"Texto", size:13, color:"", bold:false}
    case "icon": return {glyph:"●", size:16, color:""}
    case "spacer": return {length:16, flexible:false}
    case "separator": return {length:18, thickness:1, color:""}
    case "image": return {source:"", width:24, height:24}
    default: return {}
    }
}
const numberRanges = {
    width:[1,8192], height:[1,8192], margin:[-200,600], inset:[0,2000], offset:[-4000,4000], x:[-8000,8000], y:[-8000,8000],
    spacing:[0,200], padding:[0,200], fillOpacity:[0,1], borderWidth:[0,20], radius:[0,400], opacity:[0,1],
    iconSize:[8,128], textSize:[6,96], duration:[0,2000], hoverScale:[.5,2], workspaceGap:[0,60],
    size:[4,256], length:[0,2000], thickness:[1,40], volumeStep:[1,25], rotation:[-360,360],
    scaleX:[-20,20], scaleY:[-20,20], originX:[-2,3], originY:[-2,3]
}

let counter = 0
function newId(prefix) { return prefix + "-" + Date.now().toString(36) + (counter++).toString(36) + Math.random().toString(36).slice(2, 6) }
function copy(value) { return JSON.parse(JSON.stringify(value)) }
// Serialización canónica (orden de claves estable) para comparar composiciones.
function canon(v) {
    if (Array.isArray(v)) return "[" + v.map(canon).join(",") + "]"
    if (v && typeof v === "object") return "{" + Object.keys(v).sort().map(k => JSON.stringify(k) + ":" + canon(v[k])).join(",") + "}"
    return JSON.stringify(v)
}
// Atajos (fase 3, rendimiento): misma cadena JSON → iguales; distinta longitud →
// distintos (el orden de las claves no cambia la longitud). Si no, canónica.
function same(a, b) {
    const x = JSON.stringify(a), y = JSON.stringify(b)
    if (x === y) return true
    if (x === undefined || y === undefined || x.length !== y.length) return false
    return canon(a) === canon(b)
}

// ---------------------------------------------------------------- nodos
function node(type, extra) {
    const base = {id:newId("n"), type:type, name:"", enabled:true, locked:false, appearance:G.appearanceDefaults(), states:{}}
    return Object.assign(base, extra || {})
}
function container(slot, extra) {
    return node("container", Object.assign({name:"Contenedor", slot:slot || "start", x:0, y:0, width:0, height:0,
        orientation:"inherit", align:"center", spacing:6, padding:4, children:[]}, extra || {}))
}
function group(children, extra) {
    return node("group", Object.assign({name:"Grupo", orientation:"inherit", spacing:4, padding:0, children:children || []}, extra || {}))
}
function moduleNode(kind, props) {
    return node("module", {name:moduleNames[kind] || kind, module:kind, props:Object.assign(moduleProps(kind), props || {})})
}
function visual(kind, props) {
    return node(kind, {name:visualNames[kind] || kind, props:Object.assign(visualProps(kind), props || {})})
}
// Capa: forma, imagen, texto o grupo, con su transformación propia respecto a la barra.
function layer(kind, extra) {
    const special = kind === "background" || kind === "content"
    const l = {id:special ? kind : newId("l"), type:"layer", name:layerNames[kind] || "Capa", enabled:true, locked:false, kind:kind}
    if (!special) Object.assign(l, {x:0, y:0, width:48, height:48, rotation:0, scaleX:1, scaleY:1, originX:.5, originY:.5,
        flipX:false, flipY:false, opacity:1, clip:false, interactive:false, appearance:G.appearanceDefaults(), states:{}})
    if (kind === "shape") { l.appearance.fill.type = "solid"; l.appearance.fill.color = "#e94978" }
    if (kind === "image") l.image = G.imageDefaults()
    if (kind === "text") { l.text = G.textDefaults(); l.appearance.fill.type = "solid"; l.appearance.fill.color = "@text"; l.width = 120; l.height = 32 }
    if (kind === "group") { l.children = []; l.collapsed = false }
    return Object.assign(l, extra || {})
}
function defaultLayers() { return [layer("background"), layer("content")] }
function bar(name, extra) {
    return Object.assign({
        id:newId("barra"), type:"bar", name:name || "Barra", enabled:true, locked:false,
        output:"", placement:"edge", edge:"bottom", stretch:false, align:"center", offset:0, margin:8, inset:0,
        anchor:"bottom", x:0, y:0, width:720, height:44, orientation:"horizontal",
        reserve:false, stacking:"above", distribution:"auto", spacing:8, padding:6, theme:"crimson",
        appearance:simpleLook("#231820", .94, "#795164", 1, 12, 1), backdrop:{blur:false},
        look:lookDefaults(), states:{}, children:[], layers:defaultLayers()
    }, extra || {})
}

// ---------------------------------------------------------------- menús (fase 5)
// Un menú vacío: una composición con «menu», sin fondo especial, con los
// contenedores apilados (distribución «stack») y que crece con su contenido.
function menuDoc(name, extra) {
    const m = bar(name || "Menú", {placement:"free", anchor:"center", x:0, y:0, width:320, height:220, orientation:"vertical", distribution:"stack",
        spacing:10, padding:14, stacking:"top", appearance:simpleLook("#1f151c", .97, "#795164", 1, 16, 1), menu:Menu.menuDefaults(),
        children:[container("start", {name:"Sección", orientation:"vertical", align:"start", spacing:8, padding:0})]})
    return Object.assign(m, extra || {})
}
function isMenu(b) { return !!(b && b.menu) }

// ---------------------------------------------------------------- barra principal (RoryBar)
// La barra principal es una composición más de cada perfil, con «main»:
//   main.renderer = "original": la dibuja RoryBar.qml tal cual (diseño original,
//                   todas sus funciones). Su árbol es solo un reflejo del diseño
//                   original (mainBar()) que el almacén regenera antes de editarla.
//   main.renderer = "modular":  la dibuja el motor modular (BarSurface) con las
//                   partes nativas de RoryBar («rory») y cualquier otro módulo.
//   main.style    = ajustes del diseño original (RoryBarStyle) de ese perfil, o
//                   null = los ajustes vigentes (sin copia propia todavía).
// «enabled» es el interruptor: apagada no se dibuja con ningún motor y conserva todo.
const MAIN_ID = "rorybar"
const mainRenderers = ["original", "modular"]
function isMain(b) { return !!(b && b.main) }
function normalizeMain(b) {
    const m = b.main
    if (!m || typeof m !== "object" || Array.isArray(m)) fail("Barra principal inválida")
    for (const k in m) if (k !== "renderer" && k !== "style") fail("Propiedad desconocida en la barra principal: " + k)
    if (m.renderer === undefined) m.renderer = "original"
    if (mainRenderers.indexOf(m.renderer) < 0) fail("Motor de la barra principal inválido")
    if (m.style === undefined) m.style = null
    if (m.style !== null) {
        if (typeof m.style !== "object" || Array.isArray(m.style)) fail("Diseño original de la barra principal inválido")
        m.style = RStyle.read(m.style)          // solo claves conocidas y valores válidos
    }
    if (b.menu !== undefined) fail("La barra principal no puede ser un menú")
}
function argb(c) { return {color:"#" + c.slice(3).toLowerCase(), opacity:Math.round(parseInt(c.slice(1, 3), 16) / 255 * 10000) / 10000} }
// Fondo y contorno del diseño original como apariencia editable (degradado vertical de tres paradas).
function mainLook(style, theme) {
    const t = theme === "sakura" ? "sakura" : "crimson"
    const custom = (style.colors && style.colors[t]) || {}
    const a = G.appearanceDefaults()
    const st = RStyle.stops(t, custom.background || "", style.opacity)
    a.fill.type = "linear"; a.fill.angle = 90
    a.fill.stops = st.map((c, i) => Object.assign({at:i / 2}, argb(c)))
    a.shape.corners = [style.radius, style.radius, style.radius, style.radius]
    if (style.borderWidth > 0) {
        a.stroke.enabled = true; a.stroke.align = "inside"; a.stroke.width = style.borderWidth
        a.stroke.color = (custom.border || RStyle.originals[t].border).toLowerCase()
    }
    return a
}
function roryPart(part, enabled, extra) {
    return node("module", Object.assign({id:MAIN_ID + "-" + part, name:roryPartNames[part] || part, module:"rory", props:{part:part}, enabled:enabled !== false}, extra || {}))
}
// Orden de los indicadores como en RoryBar: el de Rory tras la campana y el separador antes del reloj.
function mainStatusOrder(style) {
    const order = (style.order || RStyle.statusModules).filter(id => RStyle.statusModules.indexOf(id) >= 0)
    for (const id of RStyle.statusModules) if (order.indexOf(id) < 0) order.push(id)
    order.splice(order.indexOf("notifications") + 1, 0, "assistant")
    order.splice(order.indexOf("notifications"), 0, "aiMonitor")   // como en RoryBar: IA y actualizaciones antes de la campana
    order.splice(order.indexOf("notifications"), 0, "updates")
    const clockAt = order.indexOf("clock")
    order.splice(clockAt > 0 ? clockAt : 1, 0, "statusSeparator")
    return order
}
// El diseño original expresado como composición del motor (mismas medidas y partes).
// keep = barra principal existente (conserva identidad, nombre, interruptor, bloqueo y motor).
function mainBar(style, theme, keep) {
    style = RStyle.read(style || {})
    const show = {network:style.showNetwork, bluetooth:style.showBluetooth, audio:style.showAudio, battery:style.showBattery,
        notifications:true, assistant:true, statusSeparator:style.showSeparators && style.showClock, clock:style.showClock, power:style.showPower, updates:!!style.showUpdates, aiMonitor:true}
    const arrange = margins => Object.assign(Menu.arrangeDefaults(), {margins:margins})
    const b = bar("Barra principal (RoryBar)", {
        id:MAIN_ID, placement:"edge", edge:"top", stretch:true, inset:style.sideMargin, margin:10, offset:0, align:"center",
        height:style.height, width:720, reserve:style.reserveSpace, stacking:"top", distribution:"auto", spacing:0, padding:0,
        theme:theme === "sakura" ? "sakura" : "crimson", appearance:mainLook(style, theme),
        children:[
            container("start", {id:MAIN_ID + "-start", name:"Izquierda (RoryBar)", align:"start", spacing:9, padding:0, arrange:arrange([0, 0, 0, style.padding]),
                children:[roryPart("workspaces", style.showWorkspaces), roryPart("separator", style.showSeparators && style.showWorkspaces),
                    roryPart("windowIcon", style.showWindowIcon), roryPart("title", style.showWindowTitle)]}),
            container("center", {id:MAIN_ID + "-center", name:"Centro (RoryBar)", spacing:0, padding:0, children:[roryPart("ornament", style.showOrnament)]}),
            container("end", {id:MAIN_ID + "-end", name:"Indicadores (RoryBar)", align:"end", spacing:style.statusSpacing, padding:0, arrange:arrange([0, style.padding, 0, 0]),
                children:mainStatusOrder(style).map(id => roryPart(id, show[id]))})
        ],
        main:{renderer:"original", style:copy(style)}
    })
    if (style.autohide) {
        // Ocultación automática equivalente: aparece desde una franja del borde superior.
        const fx = F.fxDefaults(true)
        fx.visibility.mode = "autohide"
        fx.visibility.showDelay = style.revealDelay; fx.visibility.hideDelay = style.hideDelay; fx.visibility.minVisible = 0
        fx.visibility.anim.kind = style.animate ? (style.fade > 0 ? "slide-fade" : "slide") : "none"
        fx.visibility.anim.duration = style.animate ? Math.round(style.closeMs / Math.max(.1, style.speed)) : 0
        const z = F.zoneDefaults("edge", "top"); z.size = style.sensor; z.id = MAIN_ID + "-zona"   // identidad estable
        fx.zones = [z]
        b.fx = fx
    }
    if (keep) {
        b.name = keep.name || b.name; b.enabled = keep.enabled !== false; b.locked = !!keep.locked
        b.main.renderer = keep.main && keep.main.renderer === "modular" ? "modular" : "original"
    }
    return b
}
// Exactamente una barra principal por composición (la primera; las demás pasan a
// ser barras modulares corrientes, sin perder nada). Si falta, se añade la
// original, encendida, delante (mismo aspecto que antes de la integración).
function ensureMain(list, seed) {
    let seen = false
    for (let i = 0; i < list.length; i++) {
        const b = list[i]
        if (!isMain(b)) continue
        if (seen) { delete b.main; if (b.id === MAIN_ID) b.id = newId("barra"); continue }
        seen = true
        if (b.id !== MAIN_ID && !list.some(x => x.id === MAIN_ID)) b.id = MAIN_ID
    }
    if (!seen) {
        const m = mainPlaceholder(null)
        for (const x of list) if (x.id === MAIN_ID) x.id = newId("barra")   // el identificador es de la principal
        list.unshift(m)
        return true
    }
    return false
}
// Barra principal con el motor original tal como se guarda: su árbol no se dibuja
// (se regenera del diseño vigente al editarla), así que es siempre el mismo.
function mainPlaceholder(keep) {
    const m = mainBar(RStyle.defaults(), "crimson", keep)
    m.main.renderer = "original"
    m.main.style = keep && keep.main && keep.main.style ? RStyle.read(keep.main.style) : null
    return m
}
function mainOf(list) { return (list || []).find(isMain) || null }
// ¿Cambió el diseño? (el interruptor, el nombre, el bloqueo y «main» no cuentan)
function mainDesignChanged(a, b) {
    const strip = x => { const o = copy(x); delete o.enabled; delete o.locked; delete o.name; delete o.main; return o }
    return !same(strip(a), strip(b))
}

// ---------------------------------------------------------------- plantillas (ejemplos editables)
const presets = [
    {id:"traditional", name:"Barra tradicional", description:"Ocupa todo el borde inferior y reserva su espacio."},
    {id:"capsules", name:"Cápsulas independientes", description:"Tres cápsulas sobre una barra transparente; los huecos dejan pasar el puntero."},
    {id:"floating", name:"Barra flotante", description:"Centrada, separada del borde, sin reservar espacio."},
    {id:"side", name:"Barra lateral", description:"Vertical en el borde izquierdo."},
    {id:"dock", name:"Dock", description:"Lanzador y ventanas abiertas, centrado abajo."},
    {id:"empty", name:"Barra vacía", description:"Solo un contenedor, para diseñar desde cero."}
]
function fromPreset(id, name) {
    const plain = simpleLook("", 1, "", 0, 0, 1)
    const capsule = () => simpleLook("#231820", .94, "#795164", 1, 18, 1)
    switch (id) {
    case "traditional": return bar(name, {edge:"bottom", stretch:true, margin:0, height:40, reserve:true,
        appearance:simpleLook("#231820", .96, "#795164", 1, 0, 1),
        children:[container("start", {children:[moduleNode("launcher"), moduleNode("workspaces"), moduleNode("windows")]}),
                  container("center", {children:[moduleNode("media")]}),
                  container("end", {children:[moduleNode("tray"), moduleNode("network"), moduleNode("audio"), moduleNode("battery"), moduleNode("clock"), moduleNode("center")]})]})
    case "capsules": return bar(name, {edge:"bottom", stretch:true, margin:6, inset:8, height:40, appearance:plain,
        children:[container("start", {appearance:capsule(), padding:6, children:[moduleNode("workspaces")]}),
                  container("center", {appearance:capsule(), padding:6, children:[moduleNode("clock")]}),
                  container("end", {appearance:capsule(), padding:6, children:[moduleNode("network"), moduleNode("audio"), moduleNode("battery"), moduleNode("center")]})]})
    case "floating": return bar(name, {placement:"free", anchor:"bottom", y:-24, width:560, height:44,
        appearance:simpleLook("#231820", .92, "#795164", 1, 22, 1),
        children:[container("start", {children:[moduleNode("workspaces")]}), container("center", {children:[moduleNode("clock")]}),
                  container("end", {children:[moduleNode("audio"), moduleNode("battery")]})]})
    case "side": return bar(name, {edge:"left", align:"center", width:48, height:520, orientation:"vertical",
        children:[container("start", {children:[moduleNode("launcher"), moduleNode("workspaces")]}),
                  container("end", {children:[moduleNode("audio"), moduleNode("clock", {date:false})]})]})
    case "dock": return bar(name, {edge:"bottom", align:"center", width:420, height:56, margin:10,
        appearance:simpleLook("#231820", .88, "#795164", 1, 18, 1),
        look:Object.assign(lookDefaults(), {iconSize:30}),
        children:[container("center", {spacing:8, children:[moduleNode("launcher"), visual("separator"), moduleNode("windows")]})]})
    default: return bar(name, {children:[container("start")]})
    }
}

// ---------------------------------------------------------------- recorrido del árbol
function walk(b, fn) {
    const visit = (list, parent, depth) => { for (const n of list) { fn(n, parent, depth); if (Array.isArray(n.children)) visit(n.children, n, depth + 1) } }
    visit(b.children, b, 1)
}
// Capas en profundidad (los grupos contienen capas): fn(capa, grupo|null, lista, índice).
function walkLayers(b, fn) {
    const visit = (list, parent) => list.forEach((l, i) => { fn(l, parent, list, i); if (l.kind === "group") visit(l.children || [], l) })
    visit(b.layers || [], null)
}
// Elementos internos de los módulos de composición libre: fn(elemento, grupo|widget, lista, índice, widget).
function walkElements(b, fn) {
    walk(b, n => { if (n.type === "widget") M.walk(n.elements, (e, parent, list, i) => fn(e, parent || n, list, i, n), null, n) })
}
// Módulo (widget) al que pertenece un elemento interno, o null.
function elementWidget(b, id) {
    let hit = null
    walkElements(b, (e, parent, list, i, w) => { if (!hit && e.id === id) hit = w })
    return hit
}
// Todo lo que tiene recortes: barra, nodos, capas y elementos internos.
function owners(b) {
    const out = [b]
    walk(b, n => out.push(n))
    walkLayers(b, l => { if (l.appearance) out.push(l) })
    walkElements(b, e => out.push(e))
    return out
}
function find(b, id) {
    if (!b || !id) return null
    if (b.id === id) return b
    let hit = null
    walk(b, n => { if (!hit && n.id === id) hit = n })
    if (!hit) walkLayers(b, l => { if (!hit && l.id === id) hit = l })
    if (!hit) walkElements(b, e => { if (!hit && e.id === id) hit = e })
    if (!hit) for (const o of owners(b)) { const c = o.appearance && o.appearance.cuts.find(x => x.id === id); if (c) { hit = c; break } }
    return hit
}
// Dueño (barra, nodo o capa) de un recorte.
function cutOwner(b, id) {
    for (const o of owners(b)) if (o.appearance && o.appearance.cuts.some(x => x.id === id)) return o
    return null
}
// Grupo de capas que contiene una capa (null = la lista de la barra).
function layerParent(b, id) {
    let hit
    walkLayers(b, (l, parent) => { if (hit === undefined && l.id === id) hit = parent })
    return hit === undefined ? undefined : hit
}
function layerList(b, id) {
    let hit = null
    walkLayers(b, (l, parent, list) => { if (!hit && l.id === id) hit = list })
    if (!hit) walkElements(b, (e, parent, list) => { if (!hit && e.id === id) hit = list })
    return hit
}
// Matriz de una capa (con los grupos que la contienen) en coordenadas de la barra.
function layerMatrix(b, id) {
    let hit = null
    const visit = (list, m) => {
        for (const l of list) {
            if (hit) return
            if (l.kind === "background" || l.kind === "content") continue
            const lm = G.multiply(m, G.boxMatrix(l))
            if (l.id === id) { hit = {matrix:lm, parent:m}; return }
            if (l.kind === "group") visit(l.children || [], lm)
        }
    }
    visit(b.layers || [], G.identity())
    return hit
}
function parentOf(b, id) {
    let hit = null
    walk(b, (n, parent) => { if (!hit && n.id === id) hit = parent })
    if (!hit) { const g = layerParent(b, id); if (g !== undefined) hit = g || b }
    if (!hit) walkElements(b, (e, parent) => { if (!hit && e.id === id) hit = parent })
    if (!hit) hit = cutOwner(b, id)
    return hit
}
function ancestors(b, id) {
    const out = []
    let p = parentOf(b, id)
    while (p && p !== b) { out.push(p); p = parentOf(b, p.id) }
    return out
}
// Una barra o nodo bloqueado bloquea también todo lo que contiene.
function isLocked(b, id) {
    if (!b) return true
    if (b.locked) return true
    const n = find(b, id)
    if (!n) return true
    if (n.locked) return true
    if (n.type === "cut") { const o = cutOwner(b, id); return o !== b && isLocked(b, o.id) }
    return ancestors(b, id).some(a => a.locked)
}
function getPath(obj, path) {
    let v = obj
    for (const k of path.split(".")) { if (v === null || v === undefined) return undefined; v = v[k] }
    return v
}
function setPath(obj, path, value) {
    const keys = path.split(".")
    let o = obj
    for (let i = 0; i < keys.length - 1; i++) { if (!o[keys[i]] || typeof o[keys[i]] !== "object") o[keys[i]] = {}; o = o[keys[i]] }
    o[keys[keys.length - 1]] = value
}
// Copia independiente: identificadores nuevos para la barra y todo su contenido.
function reidentify(n, collect) {
    const out = copy(n)
    const map = collect || {}
    const visit = x => {
        if (!(x.type === "layer" && (x.kind === "background" || x.kind === "content"))) {
            const old = x.id
            x.id = newId(x.type === "bar" ? "barra" : x.type === "layer" ? "l" : x.type === "cut" ? "c" : "n")
            map[old] = x.id
        }
        if (x.appearance) x.appearance.cuts.forEach(visit)
        ;(x.children || []).forEach(visit); (x.layers || []).forEach(visit); (x.elements || []).forEach(visit)
    }
    visit(out)
    // Fase 4: las referencias internas (reglas, estados, zonas) siguen a la copia.
    const fix = x => { if (x.fx) F.remapFx(x.fx, map); (x.children || []).forEach(fix); (x.layers || []).forEach(fix); (x.elements || []).forEach(fix) }
    fix(out)
    // Fase 5: las secciones que pliega un botón siguen a la copia.
    const acts = a => { if (!a) return; for (const k in a) if (a[k] && a[k].do === "menu:fold" && map[a[k].arg]) a[k].arg = map[a[k].arg] }
    const node = n => {
        acts(n.actions)
        if (n.type === "widget" && Array.isArray(n.elements)) M.walk(n.elements, e => { acts(e.actions); if (e.control) for (const o of e.control.options) if (o.action.do === "menu:fold" && map[o.action.arg]) o.action.arg = map[o.action.arg] })
        if (Array.isArray(n.children)) n.children.forEach(node)
    }
    if (out.type === "widget" || out.type === "container" || out.type === "group" || out.type === "bar" || Array.isArray(out.children)) node(out)
    return out
}
// Fase 6: un perfil entero como copia independiente (instalar un diseño, importar).
// Cada barra y menú recibe identificadores nuevos y TODAS las referencias entre
// ellos (abrir un menú, mostrar otra barra, reglas, zonas «desde otra barra»,
// condiciones, plegados) apuntan a las copias nuevas, nunca a las originales.
function remapRefs(root, map) {
    const seen = new Set()
    const visit = x => {
        if (!x || typeof x !== "object" || seen.has(x)) return
        seen.add(x)
        if (Array.isArray(x)) { x.forEach(visit); return }
        if (typeof x.do === "string" && typeof x.arg === "string" && map[x.arg]) x.arg = map[x.arg]
        if (x.fx) F.remapFx(x.fx, map)
        for (const k in x) if (k !== "fx" && x[k] && typeof x[k] === "object") visit(x[k])
    }
    visit(root)
}
function reidentifyProfile(bars) {
    const map = {}
    const out = (bars || []).map(b => reidentify(b, map))
    for (const b of out) remapRefs(b, map)
    return out
}
// Apariencia efectiva en un estado (normal + sobrescrituras por ruta).
function resolve(n, state) {
    const a = n.appearance || G.appearanceDefaults()
    const over = state && state !== "normal" && n.states ? n.states[state] : null
    if (!over || !Object.keys(over).length) return a
    const out = copy(a)
    for (const k in over) setPath(out, k, over[k])
    return out
}

// ---------------------------------------------------------------- validación
function fail(message) { throw new Error(message) }
function isColor(v) { return typeof v === "string" && /^#[0-9a-f]{6}$/i.test(v) }
function checkNumber(key, v) {
    const r = numberRanges[key]
    if (!Number.isFinite(v) || (r && (v < r[0] || v > r[1]))) fail("Valor fuera de rango: " + key)
}
function checkColorOrEmpty(key, v) { if (v !== "" && !isColor(v)) fail("Color inválido: " + key) }
function checkName(v) { if (typeof v !== "string" || !v.trim() || v.length > 80) fail("Nombre inválido") }
function fillDefaults(obj, defaults) {
    for (const k in defaults) {
        if (obj[k] === undefined) obj[k] = copy(defaults[k])
        else if (defaults[k] && typeof defaults[k] === "object" && !Array.isArray(defaults[k]) && obj[k] && typeof obj[k] === "object") fillDefaults(obj[k], defaults[k])
    }
    return obj
}
function checkStates(states) {
    if (!states || typeof states !== "object" || Array.isArray(states)) fail("Estados inválidos")
    for (const name in states) {
        if (!/^[a-z][a-zA-Z0-9_-]{0,31}$/.test(name)) fail("Nombre de estado inválido")
        const o = states[name]
        if (!o || typeof o !== "object" || Array.isArray(o)) fail("Estado inválido: " + name)
        for (const k in o) G.checkStatePath(k, o[k])
    }
}
function checkProps(props, defaults) {
    if (!props || typeof props !== "object" || Array.isArray(props)) fail("Opciones inválidas")
    fillDefaults(props, defaults)
    for (const k in props) {
        if (!(k in defaults)) fail("Opción desconocida: " + k)
        const d = defaults[k], v = props[k]
        if (typeof v !== typeof d) fail("Opción inválida: " + k)
        if (typeof v === "number") checkNumber(k, v)
        if (typeof v === "string" && v.length > 400) fail("Texto demasiado largo: " + k)
        if (typeof v === "object" && (v === null || Array.isArray(v))) fail("Opción inválida: " + k)
        if (k === "color") checkColorOrEmpty(k, v)
        if (k === "source" && v !== "" && !imagePattern.test(v)) fail("La imagen debe ser un recurso de la biblioteca o un archivo local (PNG, SVG, JPG, WebP o GIF)")
        if (k === "config") Legacy.validateCenter(v)   // centro de control: mismas reglas que v1
    }
}
function normalizeNode(n, parentType, depth, ids) {
    if (!n || typeof n !== "object") fail("Elemento inválido")
    if (depth > MAX_DEPTH) fail("Demasiados niveles de anidación")
    if (typeof n.id !== "string" || !n.id || ids.has(n.id)) fail("Identificador repetido o inválido")
    ids.add(n.id)
    const allowed = parentType === "bar" ? ["container"] : parentType === "container" ? ["group", "module", "widget"].concat(visualKinds) : ["module", "widget"].concat(visualKinds)
    if (allowed.indexOf(n.type) < 0) fail("Un elemento «" + n.type + "» no puede ir dentro de «" + parentType + "»")
    if (n.type === "widget") {
        M.normalizeWidget(n, ids, {states: checkStates, fx: fx => F.normalizeFx(fx, false)})
        checkName(n.name)
        if (typeof n.enabled !== "boolean" || typeof n.locked !== "boolean") fail("Ajuste inválido")
        G.normalizeAppearance(n.appearance, ids); checkStates(n.states)
        return n
    }
    const defaults = n.type === "container" ? container() : n.type === "group" ? group() : n.type === "module" ? moduleNode(n.module || "clock") : visual(n.type)
    delete defaults.id
    if (n.type === "module" && moduleKinds.indexOf(n.module) < 0) fail("Módulo desconocido: " + n.module)
    fillDefaults(n, defaults)
    checkName(n.name)
    if (typeof n.enabled !== "boolean" || typeof n.locked !== "boolean") fail("Ajuste inválido")
    checkKeys(n, defaults, "el elemento")
    G.normalizeAppearance(n.appearance, ids); checkStates(n.states)
    if (n.type === "container") {
        if (["start", "center", "end"].indexOf(n.slot) < 0) fail("Zona inválida")
        for (const k of ["x", "y", "spacing", "padding"]) checkNumber(k, n[k])
        if (n.width !== 0) checkNumber("width", n.width)
        if (n.height !== 0) checkNumber("height", n.height)
    }
    if (n.type === "container" || n.type === "group") {
        if (["inherit", "horizontal", "vertical"].indexOf(n.orientation) < 0) fail("Orientación inválida")
        if (n.type === "container" && ["start", "center", "end"].indexOf(n.align) < 0) fail("Alineación inválida")
        if (!Array.isArray(n.children)) fail("Contenido inválido")
        for (const c of n.children) normalizeNode(c, n.type, depth + 1, ids)
    } else if (n.type === "module") {
        checkProps(n.props, moduleProps(n.module))
        if (n.module === "rory" && roryParts.indexOf(n.props.part) < 0) fail("Parte de RoryBar desconocida: " + n.props.part)
    }
    else checkProps(n.props, visualProps(n.type))
    return n
}
// «fx» (fase 4, comportamientos) es opcional en barras, nodos y capas.
// Fase 5: «menu» (la composición es un menú) en la barra; «page», «fold» y
// «arrange» (página, plegado y distribución) en contenedores y grupos.
function checkKeys(o, d, what) {
    const extra = o.type === "bar" ? ["menu", "main"] : o.type === "container" || o.type === "group" ? ["page", "fold", "arrange"] : []
    for (const k in o) if (!(k in d) && k !== "id" && k !== "fx" && extra.indexOf(k) < 0) fail("Propiedad desconocida en " + what + ": " + k)
    if (o.fx !== undefined) F.normalizeFx(o.fx, o.type === "bar")
    if (o.menu !== undefined) Menu.normalizeMenu(o.menu)
    if (o.main !== undefined) normalizeMain(o)
    if (o.page !== undefined) Menu.checkPage(o.page)
    if (o.fold !== undefined) Menu.checkFold(o.fold)
    if (o.arrange !== undefined) Menu.normalizeArrange(o.arrange)
}
function normalizeLayer(l, ids, depth, special) {
    if (!l || typeof l.id !== "string" || !l.id || ids.has(l.id)) fail("Capa inválida")
    if (depth > MAX_DEPTH) fail("Demasiados niveles de grupos de capas")
    ids.add(l.id)
    const kinds = depth === 1 ? layerKinds.concat(["background", "content"]) : layerKinds
    if (kinds.indexOf(l.kind) < 0) fail("Tipo de capa inválido: " + l.kind)
    if (l.kind === "background" || l.kind === "content") {
        if (l.id !== l.kind) fail("Capa especial inválida")
        special[l.kind] = (special[l.kind] || 0) + 1
    }
    const d = layer(l.kind); delete d.id
    fillDefaults(l, d)
    checkKeys(l, d, "la capa")
    checkName(l.name)
    if (typeof l.enabled !== "boolean" || typeof l.locked !== "boolean") fail("Capa inválida")
    if (l.kind === "background" || l.kind === "content") return l
    for (const k of ["x", "y", "rotation", "scaleX", "scaleY", "originX", "originY", "opacity"]) checkNumber(k, l[k])
    if (!Number.isFinite(l.width) || !Number.isFinite(l.height) || l.width < 1 || l.height < 1 || l.width > 8192 || l.height > 8192) fail("Tamaño de capa inválido")
    for (const k of ["flipX", "flipY", "clip", "interactive"]) if (typeof l[k] !== "boolean") fail("Capa inválida")
    G.normalizeAppearance(l.appearance, ids); checkStates(l.states)
    if (l.kind === "image") G.normalizeImage(l.image)
    if (l.kind === "text") G.normalizeText(l.text)
    if (l.kind === "group") {
        if (!Array.isArray(l.children) || typeof l.collapsed !== "boolean") fail("Grupo de capas inválido")
        for (const c of l.children) normalizeLayer(c, ids, depth + 1, special)
    }
    return l
}
function normalizeBar(b) {
    if (!b || typeof b !== "object" || typeof b.id !== "string" || !b.id) fail("Barra inválida")
    const d = bar("Barra"); delete d.id
    fillDefaults(b, d)
    if (b.type !== "bar") fail("Barra inválida")
    checkName(b.name)
    if (typeof b.enabled !== "boolean" || typeof b.locked !== "boolean" || typeof b.stretch !== "boolean" || typeof b.reserve !== "boolean") fail("Ajuste de barra inválido")
    if (typeof b.output !== "string" || b.output.length > 64) fail("Monitor inválido")
    if (["edge", "free"].indexOf(b.placement) < 0 || edges.indexOf(b.edge) < 0 || anchors.indexOf(b.anchor) < 0
        || ["start", "center", "end"].indexOf(b.align) < 0 || ["horizontal", "vertical"].indexOf(b.orientation) < 0
        || stackings.indexOf(b.stacking) < 0 || ["auto", "manual", "stack"].indexOf(b.distribution) < 0) fail("Posición de barra inválida")
    for (const k of ["width", "height", "margin", "inset", "offset", "x", "y", "spacing", "padding"]) checkNumber(k, b[k])
    if (b.width < 16 || b.height < 16) fail("Una barra mide al menos 16 × 16 px")
    if (typeof b.theme !== "string" || b.theme.length > 32) fail("Tema inválido")
    checkKeys(b, d, "la barra")
    if (!b.backdrop || typeof b.backdrop.blur !== "boolean" || Object.keys(b.backdrop).length !== 1) fail("Desenfoque inválido")
    for (const k in b.look) {
        const v = b.look[k]
        if (/Color$/.test(k)) { if (!isColor(v)) fail("Color inválido: " + k) } else checkNumber(k, v)
    }
    if (!Array.isArray(b.children) || !Array.isArray(b.layers)) fail("Contenido de barra inválido")
    const ids = new Set([b.id])
    G.normalizeAppearance(b.appearance, ids); checkStates(b.states)
    for (const c of b.children) normalizeNode(c, "bar", 1, ids)
    const special = {}
    for (const l of b.layers) normalizeLayer(l, ids, 1, special)
    if (special.background !== 1 || special.content !== 1) fail("La barra necesita una capa de fondo y una de contenido")
    return b
}
// Un módulo suelto (plantilla de la biblioteca o importado), validado como si estuviera en un contenedor.
function normalizeWidget(w) {
    if (!w || w.type !== "widget") fail("No es un módulo de Rory Bar Studio")
    return normalizeNode(w, "container", 2, new Set())
}
// Recursos de la biblioteca que usa un módulo suelto.
function widgetResources(w) {
    const out = new Set()
    M.refsOf(w, (obj, key) => { const v = obj && obj[key]; if (typeof v === "string" && /^[0-9a-f]{64}$/.test(v)) out.add(v) })
    return Array.from(out)
}
// Fase 6: cada edición valida el documento entero (todas las barras de todos los
// perfiles) y casi todas siguen idénticas. Se recuerda la huella (MD5 del texto)
// del último resultado validado de cada barra: si llega idéntica, ya es válida y se
// deja tal cual, sin recorrerla otra vez. Lo inválido nunca se guarda. Memoria
// mínima: dos huellas por barra (el perfil guardado y la pantalla). Lo que llega de
// fuera (importar) se valida siempre entero: fresh = true.
const normalizedBars = new Map()
function normalizeBars(list, fresh) {
    if (!Array.isArray(list)) fail("Lista de barras inválida")
    const ids = new Set()
    for (let i = 0; i < list.length; i++) {
        const b = list[i]
        let key = ""
        if (b && typeof b === "object" && typeof b.id === "string") { try { key = Qt.md5(JSON.stringify(b)) } catch (e) { key = "" } }
        const known = key ? normalizedBars.get(b.id) : null
        if (fresh || !(known && known.indexOf(key) >= 0)) {
            normalizeBar(b)
            if (key) {
                if (normalizedBars.size > 512 && !known) normalizedBars.clear()
                const out = Qt.md5(JSON.stringify(b))
                normalizedBars.set(b.id, [out].concat((known || []).filter(x => x !== out)).slice(0, 2))
            }
        }
        if (ids.has(list[i].id)) fail("Identificador de barra repetido"); ids.add(list[i].id)
    }
    return list
}

// ---------------------------------------------------------------- documento y migración
function catalog() { return {version:VERSION, layouts:[{id:"global", name:"Global", bars:[]}], working:{profile:"global", bars:[]}} }
// v1 (barra plana, 9 módulos fijos) → v2. Conserva posición, módulos activos,
// colores y el centro de control. El documento v1 se guarda aparte intacto.
function migrateBar(o) {
    const pick = (p, lo, hi) => p < 33 ? lo : p > 66 ? hi : "center"
    const look = lookDefaults()
    for (const k in look) if (typeof o[k] === typeof look[k]) look[k] = o[k]
    const mods = (o.modules || []).filter(m => m && m.enabled && moduleKinds.indexOf(m.id) >= 0).map(m => {
        const props = {}
        for (const k in moduleProps(m.id)) if (o[k] !== undefined && typeof o[k] === typeof moduleProps(m.id)[k]) props[k] = o[k]
        return moduleNode(m.id, props)
    })
    if (!o.center || o.center.enabled) mods.push(moduleNode("center", o.center ? {config:copy(o.center)} : {}))
    const free = o.edge === "free"
    const horizontalEdge = o.edge === "top" || o.edge === "bottom"
    const b = bar(o.name, {
        id:o.id, enabled:!!o.enabled, output:o.output || "", theme:typeof o.theme === "string" ? o.theme : "crimson",
        placement:free ? "free" : "edge", edge:free ? "bottom" : o.edge,
        align:free ? "center" : horizontalEdge ? pick(o.x, "start", "end") : pick(o.y, "start", "end"),
        anchor:free ? ({"start-start":"top-left","start-center":"left","start-end":"bottom-left","center-start":"top","center-center":"center","center-end":"bottom","end-start":"top-right","end-center":"right","end-end":"bottom-right"})[pick(o.x,"start","end") + "-" + pick(o.y,"start","end")] : "bottom",
        margin:Math.min(600, (o.margin || 0) + (o.inset || 0)), width:o.width, height:o.height,
        orientation:o.orientation === "vertical" ? "vertical" : "horizontal", spacing:Math.min(200, o.spacing || 0), padding:Math.min(200, o.padding || 0),
        style:{fill:isColor(o.background) ? o.background : "#231820", fillOpacity:Number.isFinite(o.opacity) ? o.opacity : .94,
            border:isColor(o.border) ? o.border : "", borderWidth:o.borderWidth || 0, radius:o.radius || 0, opacity:1},
        look:look, children:[container("center", {children:mods})]
    })
    return b
}
function migrate(v1) {
    const doc = catalog()
    doc.version = 2
    doc.layouts = v1.layouts.map(p => ({id:p.id, name:p.name, bars:p.bars.map(migrateBar)}))
    const g = doc.layouts.find(p => p.id === "global")
    doc.working = {profile:"global", bars:copy(g.bars)}
    return doc
}
// v2 → v3: el estilo simple pasa a ser una apariencia equivalente (mismo aspecto)
// y las capas «detrás»/«delante» se ordenan alrededor del fondo y del contenido.
function looksFromStyle(s, theme) {
    s = s || {}
    const sakura = theme === "sakura"
    const a = simpleLook(s.fill ? (sakura ? "@background" : s.fill) : "", Number.isFinite(s.fillOpacity) ? s.fillOpacity : 1,
        s.border ? (sakura ? "@border" : s.border) : "", Number.isFinite(s.borderWidth) ? s.borderWidth : 0, Number.isFinite(s.radius) ? s.radius : 0,
        Number.isFinite(s.opacity) ? s.opacity : 1)
    return a
}
function statesFromV2(states) {
    const map = {fill:"fill.color", fillOpacity:"fill.opacity", border:"stroke.color", borderWidth:"stroke.width", opacity:"opacity"}
    const out = {}
    for (const name in states || {}) {
        const o = {}
        for (const k in states[name]) if (map[k] && states[name][k] !== "") o[map[k]] = states[name][k]
        if (o["fill.color"]) o["fill.type"] = "solid"
        if (o["stroke.color"]) o["stroke.enabled"] = true
        out[name] = o
    }
    return out
}
function pathOf(src) { return typeof src === "string" ? decodeURIComponent(src.replace(/^file:\/\//, "")) : "" }
function layerFromV2(l) {
    const out = layer(l.kind === "image" ? "image" : "shape", {id:l.id, name:l.name || "Capa", enabled:l.enabled !== false, locked:!!l.locked,
        x:l.x || 0, y:l.y || 0, width:Math.max(1, l.width || 48), height:Math.max(1, l.height || 48), rotation:l.rotation || 0, opacity:Number.isFinite(l.opacity) ? l.opacity : 1})
    if (l.kind === "image") { out.image.resource = pathOf(l.source); out.image.fit = "contain" }
    else {
        out.appearance.fill.color = isColor(l.fill) ? l.fill : "#e94978"
        if (l.shape === "ellipse") out.appearance.shape.kind = "ellipse"
        else out.appearance.shape.corners = [l.radius || 0, l.radius || 0, l.radius || 0, l.radius || 0]
    }
    return out
}
function nodeFromV2(n, theme) {
    n.appearance = looksFromStyle(n.style, "")
    n.states = statesFromV2(n.states)
    delete n.style
    if (n.type === "image" && n.props) n.props.source = pathOf(n.props.source)
    for (const c of n.children || []) nodeFromV2(c, theme)
    return n
}
function barFromV2(b) {
    b = copy(b)
    b.appearance = looksFromStyle(b.style, b.theme)
    b.states = statesFromV2(b.states)
    delete b.style
    b.backdrop = {blur:false}
    for (const c of b.children || []) nodeFromV2(c, b.theme)
    const old = (b.layers || []).filter(l => l.kind !== "background" && l.kind !== "content")
    b.layers = old.filter(l => l.z === "back").map(layerFromV2).concat(defaultLayers(), old.filter(l => l.z !== "back").map(layerFromV2))
    return b
}
function migrate2(doc) {
    const out = {version:VERSION, layouts:doc.layouts.map(p => ({id:p.id, name:p.name, bars:(p.bars || []).map(barFromV2)}))}
    out.working = doc.working ? {profile:doc.working.profile, bars:(doc.working.bars || []).map(barFromV2)} : undefined
    return out
}
function read(value, seed) {
    if (value && value.version === 1) value = migrate(Legacy.read(value))
    if (value && value.version === 2) value = migrate2(value)
    if (value && value.version === 3) value = Object.assign({}, value, {version: VERSION})   // v3 es válido en v4 (los widgets son nuevos)
    if (!value || value.version !== VERSION || !Array.isArray(value.layouts) || !value.layouts.some(p => p.id === "global")) fail("Catálogo de barras inválido")
    const ids = new Set()
    for (const p of value.layouts) {
        if (!p || typeof p.id !== "string" || !p.id || ids.has(p.id)) fail("Perfil de barras inválido")
        ids.add(p.id)
        checkName(p.name)
        if (!Array.isArray(p.bars)) fail("Perfil de barras inválido")
        ensureMain(p.bars, seed)
        normalizeBars(p.bars)
    }
    if (!value.working || typeof value.working.profile !== "string") value.working = {profile:"global", bars:copy(value.layouts.find(p => p.id === "global").bars)}
    if (!Array.isArray(value.working.bars)) fail("Catálogo de barras inválido")
    ensureMain(value.working.bars, seed)
    normalizeBars(value.working.bars)
    return value
}

// ---------------------------------------------------------------- importar / exportar
function exportProfile(name, bars) { return JSON.stringify({format:"rory-bar-profile", version:VERSION, name:name, bars:bars}, null, 2) }
function readProfile(text) {
    let o
    if (typeof text === "string" && text.length > 64 * 1024 * 1024) fail("El archivo es demasiado grande")
    try { o = typeof text === "string" ? JSON.parse(text) : text } catch (e) { fail("El archivo no es JSON válido") }
    if (!o || o.format !== "rory-bar-profile" || [2, 3, VERSION].indexOf(o.version) < 0) fail("No es un perfil de Rory Bar Studio")
    checkName(o.name)
    const bars = o.version === 2 ? (o.bars || []).map(barFromV2) : copy(o.bars)
    normalizeBars(bars, true)   // de fuera: siempre validación completa, sin caché
    return {name:String(o.name).trim(), bars:bars, sanitized:sanitizeImported(bars)}
}
// Un perfil importado nunca trae órdenes de terminal: las opciones de los
// módulos clásicos que ejecutan una orden (lanzador y red) se vacían.
// Devuelve cuántas se quitaron. Las acciones de los widgets son identificadores.
function sanitizeImported(bars) {
    let n = 0
    for (const b of bars) walk(b, x => {
        if (x.type === "module" && x.props) for (const k of ["launcher", "network"]) if (typeof x.props[k] === "string" && x.props[k].trim()) { x.props[k] = ""; n++ }
    })
    // Fase 6: un perfil importado no puede apuntar a archivos locales (rutas de
    // otra carpeta personal, /etc, ../…): solo a recursos de la biblioteca (SHA-256),
    // que el paquete trae y se verifican. Las rutas se quitan y se cuentan.
    walkAllRefs(bars, (ref, set) => { if (!/^[0-9a-f]{64}$/.test(ref)) { set(""); n++ } })
    return n
}
// Recorre cada referencia a imagen (SHA-256 de la biblioteca o ruta antigua):
// fn(ref, set) — set(nuevo) la sustituye en el sitio.
function walkAllRefs(bars, fn) {
    const at = (obj, key) => { if (obj && typeof obj[key] === "string" && obj[key] !== "") fn(obj[key], v => { obj[key] = v }) }
    const look = a => { if (a && a.fill) at(a.fill, "image") }
    const states = x => { for (const st in x.states || {}) for (const k in x.states[st]) if (/(fill\.image|image\.resource|props\.source)$/.test(k)) at(x.states[st], k) }
    for (const b of bars) {
        look(b.appearance); states(b)
        walk(b, n => { look(n.appearance); if (n.props) at(n.props, "source"); states(n); if (n.type === "widget") M.refsOf(n, at) })
        walkLayers(b, l => { look(l.appearance); if (l.image) at(l.image, "resource"); states(l) })
        walkElements(b, e => states(e))
    }
}
// Recursos gráficos (SHA-256 de la biblioteca) que usa una lista de barras.
function resourcesOf(bars) {
    const out = new Set()
    walkAllRefs(bars, v => { if (/^[0-9a-f]{64}$/.test(v)) out.add(v) })
    return Array.from(out)
}

// ---------------------------------------------------------------- geometría
// Tamaño de lo que sobresale de la barra por sus capas decorativas.
// Lo que sobresale de la barra: capas (con su transformación), uniones de
// recortes y efectos (sombra, resplandor, neón) de la barra y de las capas.
function effectReach(a) {
    if (!a) return 0
    const e = a.effects
    let r = 0
    if (e.shadow.enabled) r = Math.max(r, e.shadow.blur + e.shadow.spread + Math.max(Math.abs(e.shadow.x), Math.abs(e.shadow.y)))
    if (e.glow.enabled) r = Math.max(r, e.glow.blur + e.glow.spread)
    if (e.neon.enabled) r = Math.max(r, e.neon.blur + e.neon.width)
    if (a.stroke.enabled && a.stroke.align !== "inside") r = Math.max(r, a.stroke.width)
    return r
}
function layerBounds(b) {
    const out = []
    const visit = (list, m) => {
        for (const l of list) {
            if (!l.enabled || l.kind === "background" || l.kind === "content") continue
            const lm = G.multiply(m, G.boxMatrix(l))
            if (l.kind === "group") { visit(l.children || [], lm); continue }
            const ub = G.unionBounds(l.appearance, l.width, l.height), r = effectReach(l.appearance)
            const pts = [[ub.x - r, ub.y - r], [ub.x + ub.width + r, ub.y - r], [ub.x + ub.width + r, ub.y + ub.height + r], [ub.x - r, ub.y + ub.height + r]].map(p => G.apply(lm, p[0], p[1]))
            out.push(G.boundsOf([pts]))
        }
    }
    visit(b.layers || [], G.identity())
    return out
}
function overflow(b) {
    const o = {left:0, top:0, right:0, bottom:0}
    const ub = G.unionBounds(b.appearance, b.width, b.height), r = effectReach(b.appearance)
    const boxes = layerBounds(b).concat([{x:ub.x - r, y:ub.y - r, width:ub.width + 2 * r, height:ub.height + 2 * r}])
    for (const bb of boxes) {
        o.left = Math.max(o.left, -bb.x); o.top = Math.max(o.top, -bb.y)
        o.right = Math.max(o.right, bb.x + bb.width - b.width); o.bottom = Math.max(o.bottom, bb.y + bb.height - b.height)
    }
    for (const k in o) o[k] = Math.max(0, Math.min(600, Math.ceil(o[k])))
    return o
}
function clamp(v, lo, hi) { return Math.max(lo, Math.min(hi, v)) }
// Superficie layer-shell de una barra en una pantalla (sw × sh, píxeles lógicos):
//  · borde: franja anclada al borde y a sus dos lados (permite reservar espacio);
//  · libre: rectángulo anclado arriba-izquierda con márgenes.
// Nunca ocupa toda la pantalla. bar = rectángulo de la barra dentro de la superficie.
function surface(b, sw, sh, pad) {
    const ov = overflow(b)
    if (pad > 0) for (const k in ov) ov[k] = Math.max(ov[k], pad)   // modo edición: sitio para los tiradores
    const w = clamp(b.width, 16, sw), h = clamp(b.height, 16, sh)
    if (b.placement === "free") {
        const ax = b.anchor.indexOf("left") >= 0 ? 0 : b.anchor.indexOf("right") >= 0 ? sw - w : (sw - w) / 2
        const ay = b.anchor.indexOf("top") >= 0 ? 0 : b.anchor.indexOf("bottom") >= 0 ? sh - h : (sh - h) / 2
        const bx = clamp(Math.round(ax + b.x), 0, sw - w), by = clamp(Math.round(ay + b.y), 0, sh - h)
        const l = Math.min(ov.left, bx), t = Math.min(ov.top, by)
        const r = Math.min(ov.right, sw - bx - w), bo = Math.min(ov.bottom, sh - by - h)
        return {edge:"", anchors:{top:true, left:true, right:false, bottom:false}, marginLeft:bx - l, marginTop:by - t,
            width:w + l + r, height:h + t + bo, bar:{x:l, y:t, width:w, height:h}, exclusive:0}
    }
    const horizontal = b.edge === "top" || b.edge === "bottom"
    const along = horizontal ? sw : sh
    const len = b.stretch ? Math.max(16, along - 2 * b.inset) : (horizontal ? w : h)
    const pos = b.stretch ? b.inset : b.align === "start" ? b.offset : b.align === "end" ? along - len - b.offset : (along - len) / 2 + b.offset
    const p = clamp(Math.round(pos), 0, Math.max(0, along - len))
    const thick = horizontal ? h : w
    const margin = Math.max(0, b.margin)
    const far = horizontal ? (b.edge === "top" ? ov.bottom : ov.top) : (b.edge === "left" ? ov.right : ov.left)
    const depth = margin + thick + far
    const a = {top:b.edge !== "bottom", bottom:b.edge !== "top", left:b.edge !== "right", right:b.edge !== "left"}
    if (horizontal) { a.left = true; a.right = true } else { a.top = true; a.bottom = true }
    const rect = horizontal
        ? {x:p, y:b.edge === "top" ? margin : far, width:len, height:thick}
        : {x:b.edge === "left" ? margin : far, y:p, width:thick, height:len}
    return {edge:b.edge, anchors:a, marginLeft:0, marginTop:0,
        width:horizontal ? sw : depth, height:horizontal ? depth : sh, bar:rect,
        exclusive:b.reserve ? margin + thick : 0}
}
// Orientación efectiva de un contenedor o grupo.
function orientationOf(n, parentOrientation) { return n.orientation === "inherit" ? parentOrientation : n.orientation }
// Propiedades que reciben TaskbarModule/TaskbarButton: aspecto de la barra + opciones del módulo.
// Ajustes del centro de control que abre la barra (los de su primer módulo «center»).
function centerConfig(b) {
    let hit = null
    walk(b, n => { if (!hit && n.type === "module" && n.module === "center" && n.enabled) hit = n })
    return hit ? hit.props.config : Legacy.centerDefaults()
}
function moduleConfig(b, n, orientation) {
    return Object.assign(Legacy.bar("x", "x"), b.look, n.props || {}, {orientation:orientation, theme:b.theme})
}
