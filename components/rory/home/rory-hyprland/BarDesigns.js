.pragma library
.import "BarEngine.js" as E
.import "BarGraphics.js" as G
.import "BarFx.js" as F
.import "BarModules.js" as M
.import "BarMenu.js" as Menu

// Rory Bar Studio · fase 6 · biblioteca final de diseños preestablecidos.
// Cada diseño es un PERFIL completo (barras + menús + comportamientos) creado con
// las mismas funciones del editor: todo es editable. Instalar = añadir una copia
// independiente al catálogo (identificadores nuevos); nunca se activa solo, no
// cambia el fondo, ni asociaciones, ni favoritos, ni servicios reales.
// Estética: geometría, diagonales, rombos, cadenas, transparencias y contraste.
// Sin flores, hojas, decoraciones vegetales ni ornamentación asiática.
// Las barras se crean sin reservar espacio (reserve: false), salvo donde el
// diseño lo pide expresamente (se indica en su descripción).

// ---------------------------------------------------------------- ayudas
function sh(fill, op, stroke, sw, radius) {
    const a = G.appearanceDefaults()
    if (fill) { a.fill.type = "solid"; a.fill.color = fill; a.fill.opacity = op === undefined ? 1 : op }
    if (stroke) { a.stroke.enabled = true; a.stroke.color = stroke; a.stroke.width = sw || 1; a.stroke.opacity = 1 }
    const r = radius || 0; a.shape.corners = [r, r, r, r]
    return a
}
function bevel(a, r, which) { a.shape.corners = which || [r, r, r, r]; a.shape.cornerStyles = ["bevel", "bevel", "bevel", "bevel"]; return a }
function notch(a, r) { a.shape.corners = [r, r, r, r]; a.shape.cornerStyles = ["notch", "notch", "notch", "notch"]; return a }
function capsuleA(fill, op, stroke, sw) { const a = sh(fill, op, stroke, sw, 0); a.shape = G.shapeDefaults("capsule"); return a }
function gradient(a, c1, c2, angle, o1, o2) { a.fill.type = "linear"; a.fill.stops = [{at: 0, color: c1, opacity: o1 === undefined ? 1 : o1}, {at: 1, color: c2, opacity: o2 === undefined ? 1 : o2}]; a.fill.angle = angle || 0; return a }
function palette(text, icon, accent, hover, extra) { return Object.assign(E.lookDefaults(), {textColor: text, iconColor: icon, activeColor: accent, hoverColor: hover}, extra || {}) }
function box(slot, children, extra) { return E.container(slot, Object.assign({children: children}, extra || {})) }
function cbox(slot, children, appearance, extra) { return E.container(slot, Object.assign({children: children, appearance: appearance, padding: 6}, extra || {})) }
function mod(kind, props) { return E.moduleNode(kind, props) }
function w(id, fn) { const x = M.make(id); if (fn) fn(x, x.elements[0]); return x }
// Tipografía de todos los textos de un widget.
function font(x, family, extra) { M.walk(x.elements, e => { if (e.kind === "text" && e.text) { e.text.family = family; Object.assign(e.text, extra || {}) } }); return x }
function label(text, size, color, family, extra) {
    return w("label", (x, e) => { e.text.text = text; e.text.size = size; e.height = Math.round(size * 1.7); e.width = Math.max(24, Math.round(text.length * size * .72));
        e.appearance.fill.color = color; if (family) e.text.family = family; Object.assign(e.text, extra || {}) })
}
function opens(x, menuId) { x.actions = M.acts({left: {do: "menu:toggle", arg: menuId}}); return x }
function layerShape(name, kind, x, y, wd, ht, color, extra) {
    const a = G.appearanceDefaults(); a.shape = G.shapeDefaults(kind); a.fill.type = "solid"; a.fill.color = color
    return E.layer("shape", Object.assign({name: name, x: x, y: y, width: wd, height: ht, appearance: a}, extra || {}))
}
function layerText(name, text, x, y, wd, ht, color, family, size, extra) {
    const l = E.layer("text", {name: name, x: x, y: y, width: wd, height: ht})
    Object.assign(l.text, {text: text, family: family || "", size: size || 14, weight: 700, spacing: 3})
    l.appearance.fill.color = color
    return Object.assign(l, extra || {})
}
function layers(extra) { return [E.layer("background"), E.layer("content")].concat(extra || []) }
function fx(isBar, extra) { return Object.assign(F.fxDefaults(isBar), extra || {}) }
function state(id, name, props, hide) { return {id: id, name: name, props: props || {}, hide: hide || []} }
function tr(from, to, duration, easing, extra) {
    const t = F.transitionDefaults(from, to)
    t.duration = duration; t.easing = Object.assign(F.easingDefaults(), typeof easing === "string" ? {type: easing} : easing)
    return Object.assign(t, extra || {})
}
function rule(name, event, then, extra) {
    const r = F.ruleDefaults(name)
    r.when.event = event
    r.then = then.map(a => Object.assign(F.actionDefaults(a.do), a))
    return Object.assign(r, extra || {})
}
function anim(preset, extra) { return Object.assign(F.animDefaults(preset), extra || {}) }
function showIn(states) { return Object.assign(F.fxDefaults(false), {showIn: {scope: "bar", states: states}}) }
function hover(props, ms) { return {states: [state("hover", "Hover", props)], transitions: [tr("normal", "hover", ms || 180, "out"), tr("hover", "normal", ms || 180, "in-out")]} }
function cut(preset, wd, ht, extra) { return Object.assign(G.cut(preset, wd, ht), extra || {}) }
function menu(name, description, children, extra, menuExtra) {
    const m = E.menuDoc(name, Object.assign({children: children}, extra || {}))
    m.menu.category = "other"; m.menu.description = description
    Object.assign(m.menu, menuExtra || {})
    return m
}
function mbox(name, children, extra) { return E.container("start", Object.assign({name: name, orientation: "vertical", align: "start", spacing: 8, padding: 0, children: children}, extra || {})) }
function mrow(name, children, extra) { return E.container("start", Object.assign({name: name, orientation: "horizontal", align: "center", spacing: 8, padding: 0, children: children}, extra || {})) }
function ctl(id, width, look, fn) { return w(id, (x, e) => { if (width) e.width = width; if (look && e.control) Object.assign(e.control.look, look); if (fn) fn(x, e) }) }

const SANS = "DejaVu Sans"
const SERIF = "Noto Serif"
const MONO = "DejaVu Sans Mono"

// ---------------------------------------------------------------- 1 · Crimson Geometry
function crimsonGeometry() {
    const red = "#d0103a", ink = "#0a0a0a", white = "#f2f2f2"
    const ctlMenu = menu("Crimson Geometry · control", "Interruptores, volumen y energía con esquinas en diagonal.", [
        mbox("Título", [label("CONTROL", 12, red, SANS, {spacing: 5})]),
        mbox("Conectividad", [ctl("ctl-wifi", 260, {fill: red, track: white, trackOpacity: .25, text: white, radius: 0}), ctl("ctl-bluetooth", 260, {fill: red, track: white, trackOpacity: .25, text: white, radius: 0})]),
        mbox("Volumen", [ctl("ctl-volume", 260, {fill: white, track: red, trackOpacity: .5, thumb: red, thumbSize: 12, radius: 0, text: white})]),
        mbox("Energía", [ctl("ctl-profiles", 260, {radius: 0, activeFill: red, inactiveFill: "#000000", text: white, textSize: 11})])
    ], {width: 300, height: 290, padding: 18, appearance: bevel(sh(ink, .97, red, 1.5), 18, [0, 18, 0, 18])},
    {anim: Object.assign(Menu.menuDefaults().anim, {preset: "drop", duration: 200})})
    const calMenu = menu("Crimson Geometry · calendario", "Calendario con bordes rectos.", [mbox("Calendario", [w("dyn-calendar")])],
        {width: 300, height: 290, appearance: bevel(sh(ink, .97, white, 1), 14, [14, 0, 14, 0])})
    const seg = (fill, stroke) => bevel(sh(fill, .96, stroke, 1), 12, [0, 12, 0, 12])
    const left = cbox("start", [w("workspaces-diamonds")], seg(ink, red), {name: "Espacios"})
    const mid = cbox("center", [opens(font(w("clock-date"), SANS, {weight: 600}), calMenu.id)], seg(ink, white), {name: "Hora", padding: 10})
    const right = cbox("end", [opens(w("wifi"), ctlMenu.id), w("volume"), w("battery-capsule"), opens(font(w("label", (x, e) => { e.text.text = "◆"; e.text.size = 14; e.appearance.fill.color = red }), SANS), ctlMenu.id)], seg(ink, red), {name: "Sistema", spacing: 10})
    for (const c of [left, mid, right]) c.fx = fx(false, hover({strokeColor: red, strokeWidth: 2}, 160))
    const stripe = layerShape("Diagonal carmesí", "rect", -30, -20, 26, 90, red, {rotation: 30, clip: true, opacity: .85})
    const stripe2 = layerShape("Diagonal blanca", "rect", -6, -20, 6, 90, white, {rotation: 30, clip: true, opacity: .6})
    const b = E.bar("Crimson Geometry", {placement: "free", anchor: "top", y: 8, width: 1100, height: 40, appearance: sh("", 1), spacing: 10, padding: 0,
        look: palette(white, white, red, "#3a0a16", {textSize: 13, iconSize: 18}), children: [left, mid, right], layers: layers([stripe, stripe2])})
    b.fx = fx(true, {anims: [anim("fade", {name: "Entrada", autoplay: "load", duration: 260})]})
    return [b, ctlMenu, calMenu]
}

// ---------------------------------------------------------------- 2 · Gothic Noir
function gothicNoir() {
    const red = "#7a0c1e", deep = "#050405", bone = "#e8e0d8", line = "#5a1420"
    const menuA = sh(deep, .97, line, 1); notch(menuA, 12)
    const gMenu = menu("Gothic Noir · grimorio", "Fecha en serif, reproducción y espacios en rombos, contornos finos.", [
        mbox("Título", [label("NOCTURNO", 14, bone, SERIF, {spacing: 6, weight: 600})]),
        mbox("Fecha", [font(w("clock-date"), SERIF)]),
        mbox("Reproducción", [font(w("media-player"), SERIF)]),
        mbox("Espacios", [w("workspaces-diamonds")])
    ], {width: 320, height: 300, padding: 20, appearance: menuA}, {anim: Object.assign(Menu.menuDefaults().anim, {preset: "fade", duration: 260})})
    const t = font(w("clock"), SERIF, {weight: 500, spacing: 2})
    opens(t, gMenu.id)
    const diamonds = [0, 1, 2].map(i => layerShape("Rombo " + (i + 1), "diamond", 12 + i * 14, 13, 10, 10, i === 1 ? red : bone, {opacity: i === 1 ? 1 : .55}))
    const diamondsR = [0, 1, 2].map(i => layerShape("Rombo derecho " + (i + 1), "diamond", 958 + i * 14, 13, 10, 10, i === 1 ? red : bone, {opacity: i === 1 ? 1 : .55}))
    const spikeL = layerShape("Punta izquierda", "triangle", -14, 4, 14, 28, line, {rotation: -90})
    const spikeR = layerShape("Punta derecha", "triangle", 1000, 4, 14, 28, line, {rotation: 90})
    const rule1 = layerShape("Filo superior", "line", 60, 2, 880, 1, red, {opacity: .7})
    const a = sh(deep, .95, line, 1); notch(a, 8)
    const b = E.bar("Gothic Noir", {placement: "free", anchor: "top", y: 10, width: 1000, height: 36, appearance: a, padding: 4,
        look: palette(bone, bone, red, "#2a0a10", {textSize: 13, iconSize: 17}),
        children: [box("start", [w("workspaces-diamonds")], {padding: 52}), box("center", [t]), box("end", [w("volume"), w("battery-icon"), w("wifi-signal")], {padding: 52, spacing: 10})],
        layers: layers(diamonds.concat(diamondsR, [spikeL, spikeR, rule1]))})
    b.fx = fx(true, Object.assign(hover({strokeColor: red}, 300), {anims: [anim("fade", {name: "Aparición", autoplay: "load", duration: 500})]}))
    return [b, gMenu]
}

// ---------------------------------------------------------------- 3 · Minimal Black
function minimalBlack() {
    const m = menu("Minimal Black · fecha", "Calendario compacto.", [mbox("Calendario", [w("dyn-calendar")])],
        {width: 260, height: 250, padding: 10, appearance: sh("#000000", .9, "", 0, 10)})
    const b = E.bar("Minimal Black", {placement: "free", anchor: "top", y: 6, width: 360, height: 26, appearance: sh("#000000", .55, "", 0, 8), padding: 4, spacing: 12,
        look: palette("#d8d8d8", "#d8d8d8", "#ffffff", "#2a2a2a", {textSize: 11, iconSize: 14}),
        children: [box("start", [w("workspaces-dots")]), box("center", [opens(font(w("clock"), SANS), m.id)]), box("end", [w("battery-icon"), w("wifi-signal")], {spacing: 8})]})
    b.fx = fx(true)
    return [b, m]
}

// ---------------------------------------------------------------- 4 · Minimal White
function minimalWhite() {
    const black = "#111111", white = "#f7f7f7", grey = "#c8c8c8"
    const m = menu("Minimal White · ajustes", "Volumen, Wi-Fi y calendario sobre blanco.", [
        mbox("Volumen", [ctl("ctl-volume", 240, {fill: black, track: grey, trackOpacity: 1, thumb: black, text: black})]),
        mbox("Wi-Fi", [ctl("ctl-wifi", 240, {fill: black, track: grey, trackOpacity: 1, text: black})]),
        mbox("Separador", [w("ctl-separator")]),
        mbox("Calendario", [w("dyn-calendar")])
    ], {width: 280, height: 380, padding: 16, appearance: sh(white, .98, grey, 1, 12)},
    {anim: Object.assign(Menu.menuDefaults().anim, {preset: "fade", duration: 320})})
    const sep = () => E.visual("separator")
    const b = E.bar("Minimal White", {placement: "free", anchor: "top", y: 8, width: 720, height: 32, appearance: sh(white, .96, grey, 1, 6), padding: 6, spacing: 14,
        look: palette(black, black, "#555555", "#e6e6e6", {textSize: 12, iconSize: 16}),
        children: [box("start", [w("workspaces-numbers"), sep(), w("window-title")], {spacing: 10}), box("center", [font(w("clock-date"), SANS)]),
            box("end", [opens(w("volume"), m.id), sep(), w("battery-icon")], {spacing: 10})]})
    b.fx = fx(true, Object.assign(hover({strokeColor: "#888888"}, 320), {anims: [anim("fade", {name: "Entrada suave", autoplay: "load", duration: 400})]}))
    return [b, m]
}

// ---------------------------------------------------------------- 5 · Glass Desktop
function glassDesktop() {
    const glass = (op, r) => { const a = sh("#ffffff", op, "#ffffff", 1, r); a.stroke.opacity = .35; return a }
    const cc = menu("Glass Desktop · centro de control", "Mosaicos translúcidos: Wi-Fi, Bluetooth, brillo, volumen y reproducción.", [
        mrow("Mosaicos", [E.group([ctl("ctl-wifi", 140), ctl("ctl-bluetooth", 140)], {name: "Conectividad", orientation: "vertical", spacing: 8}), w("ctl-knob")], {spacing: 12}),
        mbox("Brillo y volumen", [ctl("ctl-brightness-v", 300, null, (x, e) => { e.control.orientation = "horizontal"; e.height = 28 }), ctl("ctl-volume", 300)]),
        mbox("Reproducción", [w("media-player")])
    ], {width: 340, height: 330, padding: 16, appearance: glass(.22, 22), backdrop: {blur: true}},
    {open: Object.assign(Menu.menuDefaults().open, {place: "below", align: "end"}), anim: Object.assign(Menu.menuDefaults().anim, {preset: "fade-scale", duration: 220})})
    const top = E.bar("Glass · barra superior", {edge: "top", stretch: true, margin: 0, height: 30, appearance: glass(.18, 0), backdrop: {blur: true}, padding: 8,
        look: palette("#ffffff", "#ffffff", "#9fc4ff", "#ffffff", {textSize: 12, iconSize: 16}),
        children: [box("start", [w("studio"), w("window-title")], {spacing: 14}), box("center", [w("clock-date")]),
            box("end", [w("wifi"), w("volume"), w("battery-icon"), opens(w("label", (x, e) => { e.text.text = "◐"; e.text.size = 15 }), cc.id)], {spacing: 12})]})
    top.fx = fx(true)
    const row = box("center", [mod("launcher"), mod("windows"), E.visual("separator"), w("studio")], {name: "Iconos", spacing: 10})
    row.fx = fx(false, {magnify: Object.assign(F.magnifyDefaults(), {enabled: true, max: 1.6, radius: 120, count: 3, mode: "push"})})
    const dock = E.bar("Glass · dock", {placement: "free", anchor: "bottom", y: -10, width: 480, height: 58, appearance: glass(.2, 18), backdrop: {blur: true},
        look: palette("#ffffff", "#ffffff", "#9fc4ff", "#ffffff", {iconSize: 30, radius: 12}), children: [row]})
    dock.fx = fx(true)
    return [top, dock, cc]
}

// ---------------------------------------------------------------- 6 · Dynamic Islands
function dynamicIslands() {
    const ink = "#0c0c0f", red = "#e0274f"
    // Isla multimedia: compacta ↔ expandida (clic manual o al cambiar de pista: regla desactivable).
    const compact = box("center", [E.visual("icon", {glyph: "♫", size: 14}), font(w("clock"), SANS)], {name: "Compacta", spacing: 8})
    compact.fx = showIn(["normal"])
    const full = box("center", [w("media-full")], {name: "Expandida", spacing: 12})
    full.fx = showIn(["expanded"])
    const media = E.bar("Isla · multimedia", {placement: "free", anchor: "top", y: 8, width: 180, height: 34, appearance: capsuleA(ink, .97, "#ffffff", 1), children: [compact, full]})
    media.appearance.stroke.opacity = .25
    media.fx = fx(true, {
        states: [state("expanded", "Expandida", {width: 470, height: 74})],
        transitions: [tr("normal", "expanded", 420, "spring", {order: "content-last"}), tr("expanded", "normal", 320, "in-out", {order: "content-first"})],
        rules: [
            rule("Clic: expandir o contraer (manual)", "pointer.click", [{do: "state.toggle", state: "expanded", state2: "normal"}]),
            rule("Pista nueva: expandir 5 s (automático)", "media.track", [{do: "state.set", state: "expanded", duration: 5000, onEnd: "restore"}], {priority: 40, cooldown: 1500}),
            rule("Señal «islas»: expandir o contraer", "internal.signal", [{do: "state.toggle", state: "expanded", state2: "normal"}])
        ],
        anchorX: "center", anchorY: "start"})
    media.fx.rules[2].when.name = "islas"
    // Isla de notificaciones: se expande sola al llegar una notificación (simulable en el editor).
    const idle = box("center", [w("notifications")], {name: "Reposo"}); idle.fx = showIn(["normal"])
    const note = box("center", [w("notification-count"), w("label", (x, e) => { e.text.text = "Notificación"; e.text.size = 12 })], {name: "Aviso", spacing: 8}); note.fx = showIn(["alert"])
    const notif = E.bar("Isla · notificaciones", {placement: "free", anchor: "top-right", x: -16, y: 8, width: 44, height: 34, appearance: capsuleA(ink, .97, red, 1), children: [idle, note]})
    notif.fx = fx(true, {
        states: [state("alert", "Notificación", {width: 220, strokeWidth: 2})],
        transitions: [tr("normal", "alert", 360, "back-out", {order: "content-last"})],
        rules: [rule("Nueva notificación: mostrar 4 s (automático)", "notif.new", [{do: "state.set", state: "alert", duration: 4000, onEnd: "restore"}], {priority: 60, cooldown: 500})],
        anchorX: "end", anchorY: "start"})
    // Isla de sistema: su clic envía la señal «islas» a la multimedia (comunicación entre cápsulas).
    const sysIsland = E.bar("Isla · sistema", {placement: "free", anchor: "top-left", x: 16, y: 8, width: 210, height: 34, appearance: capsuleA(ink, .97, "#ffffff", 1),
        look: palette("#f0f0f0", "#f0f0f0", red, "#24242a", {textSize: 12, iconSize: 15}),
        children: [box("center", [w("workspaces-dots"), w("battery-icon"), w("wifi-signal"), w("volume")], {spacing: 10})]})
    sysIsland.appearance.stroke.opacity = .25
    sysIsland.fx = fx(true, {
        states: [state("active", "Activa", {strokeColor: red, strokeWidth: 2})],
        rules: [rule("Clic central: avisar a la isla multimedia", "pointer.middle", [{do: "signal.emit", name: "islas"}, {do: "state.toggle", state: "active", state2: "normal"}])]})
    for (const b of [media, notif, sysIsland]) b.look = palette("#f0f0f0", "#f0f0f0", red, "#24242a", {textSize: 12, iconSize: 15})
    return [sysIsland, media, notif]
}

// ---------------------------------------------------------------- 7 · Floating Modules
function floatingModules() {
    const ink = "#121014", red = "#d7264c", white = "#f1ecef"
    const look = palette(white, white, red, "#2a2026", {textSize: 13, iconSize: 18})
    const calMenu = menu("Flotantes · calendario", "Calendario del reloj circular.", [mbox("Calendario", [w("dyn-calendar")])], {width: 280, height: 270, appearance: sh(ink, .96, red, 1, 140 / 10)})
    const sndMenu = menu("Flotantes · sonido", "Volumen y salida de audio.", [mbox("Sonido", [ctl("ctl-volume", 240), w("ctl-output")])], {width: 280, height: 160, appearance: sh(ink, .96, white, 1, 18)})
    const sysMenu = menu("Flotantes · sistema", "Uso de CPU, memoria y temperatura.", [mbox("Sistema", [w("cpu-graph"), w("ram"), w("temps")])], {width: 260, height: 170, appearance: bevel(sh(ink, .96, red, 1), 14)})
    const circle = sh(ink, .95, red, 2); circle.shape = G.shapeDefaults("ellipse")
    const clock = E.bar("Flotante · reloj circular", {placement: "free", anchor: "top-right", x: -24, y: 24, width: 96, height: 96, appearance: circle, look: look,
        children: [box("center", [opens(font(w("clock"), SANS, {size: 18}), calMenu.id)])]})
    const dia = sh(ink, .95, white, 1); dia.shape = G.shapeDefaults("diamond")
    const ws = E.bar("Flotante · espacios en rombo", {placement: "free", anchor: "left", x: 18, y: 0, width: 120, height: 120, appearance: dia, look: look,
        children: [box("center", [w("workspace-active")])]})
    const pill = E.bar("Flotante · sonido", {placement: "free", anchor: "bottom-left", x: 24, y: -24, width: 170, height: 40, appearance: capsuleA(ink, .95, red, 1), look: look,
        children: [box("center", [opens(w("volume-bar"), sndMenu.id)])]})
    const hexA = sh(ink, .95, red, 1); hexA.shape = G.shapeDefaults("polygon"); hexA.shape.sides = 6
    const hex = E.bar("Flotante · sistema hexagonal", {placement: "free", anchor: "bottom-right", x: -24, y: -24, width: 110, height: 100, appearance: hexA, look: look,
        children: [box("center", [opens(w("cpu"), sysMenu.id)])]})
    const tri = sh(red, .9); tri.shape = G.shapeDefaults("trapezoid")
    const batt = E.bar("Flotante · batería", {placement: "free", anchor: "top", y: 10, width: 140, height: 30, appearance: tri, look: look, children: [box("center", [w("battery-icon")])]})
    for (const b of [clock, ws, pill, hex, batt]) b.fx = fx(true, hover({scale: 1.04}, 160))
    return [clock, ws, pill, hex, batt, calMenu, sndMenu, sysMenu]
}

// ---------------------------------------------------------------- 8 · Adaptive Desktop
function adaptiveDesktop() {
    const ink = "#16121a", red = "#e0274f"
    const look = palette("#eee6ea", "#eee6ea", red, "#2c2230", {textSize: 12, iconSize: 17})
    // Barra superior: ocultación inteligente; se oculta con ventanas a pantalla completa.
    const top = E.bar("Adaptable · barra superior", {edge: "top", stretch: true, margin: 0, height: 30, appearance: sh(ink, .94), look: look,
        children: [box("start", [w("workspaces-numbers"), w("window-title")], {spacing: 12}), box("center", [w("clock-date")]), box("end", [w("wifi"), w("volume"), w("battery-capsule")], {spacing: 10})]})
    top.fx = fx(true, {
        states: [state("web", "Navegador", {strokeColor: "#5a8cff", strokeWidth: 1})],
        transitions: [tr("*", "*", 260, "in-out")]})
    Object.assign(top.fx.visibility, {mode: "smart", hideDelay: 400, minVisible: 600, keepSpace: false})
    top.fx.visibility.exceptions.fullscreen = "hide"
    const web = rule("Navegador activo: estado «Navegador»", "desktop.window", [{do: "state.set", state: "web"}])
    web.if.items = [{type: "app", not: false, value: "firefox"}]; web.edge = false
    const other = rule("Otra aplicación: volver", "desktop.window", [{do: "state.clear"}])
    other.if.items = [{type: "app", not: true, value: "firefox"}]; other.edge = false
    top.fx.rules = [web, other]
    // Dock: aparece al llevar el puntero al borde inferior (zona de activación).
    const row = box("center", [mod("launcher"), mod("windows")], {name: "Dock", spacing: 10})
    row.fx = fx(false, {magnify: Object.assign(F.magnifyDefaults(), {enabled: true, max: 1.5, radius: 110, count: 2})})
    const dock = E.bar("Adaptable · dock", {placement: "free", anchor: "bottom", y: -8, width: 460, height: 54, appearance: sh(ink, .92, red, 1, 16), look: Object.assign({}, look, {iconSize: 28}), children: [row]})
    dock.fx = fx(true)
    Object.assign(dock.fx.visibility, {mode: "autohide", hideDelay: 700, anim: {kind: "slide", duration: 260, easing: F.easingDefaults()}})
    dock.fx.zones = [Object.assign(F.zoneDefaults("edge", "bottom"), {size: 2, dwell: 120})]
    // Lateral: por proximidad.
    const side = E.bar("Adaptable · lateral", {edge: "left", align: "center", width: 50, height: 360, margin: 6, orientation: "vertical", appearance: sh(ink, .94, red, 1, 14), look: look,
        children: [box("start", [w("workspaces-diamonds")]), box("end", [w("cpu-segments"), w("ram")])]})
    side.fx = fx(true)
    Object.assign(side.fx.visibility, {mode: "proximity", hideDelay: 700, anim: {kind: "slide", duration: 280, easing: F.easingDefaults()}})
    side.fx.zones = [Object.assign(F.zoneDefaults("proximity"), {distance: 60})]
    return [top, dock, side]
}

// ---------------------------------------------------------------- 9 · Audio Reactive
function audioReactive() {
    const ink = "#0e0a10", red = "#e0274f", pink = "#ffc2d4"
    const player = menu("Audio Reactive · reproductor", "Reproductor, ecualizador y dispositivos de salida.", [
        mbox("Reproductor", [w("media-player")]), mbox("Ecualizador", [w("dyn-eq")]), mbox("Salida", [w("ctl-output")])
    ], {width: 340, height: 360, padding: 16, appearance: sh(ink, .97, red, 1, 16)})
    const glow = layerShape("Línea de energía", "capsule", 20, 36, 860, 3, red)
    glow.fx = fx(false, {audio: [Object.assign(F.audioDefaults("opacity"), {band: "bass", min: .2, max: 1}), Object.assign(F.audioDefaults("scale"), {band: "bass", min: 1, max: 1.04})]})
    const bars = [0, 1, 2, 3, 4, 5, 6].map(i => {
        const d = layerShape("Barra " + (i + 1), "rect", 380 + i * 18, 6, 8, 26, i % 2 ? pink : red, {opacity: .9})
        d.fx = fx(false, {audio: [Object.assign(F.audioDefaults("scale"), {band: ["bass", "low-mid", "mid", "treble", "mid", "low-mid", "bass"][i], min: .3, max: 1.2, smoothing: .5})]})
        return d
    })
    const halo = layerShape("Halo", "diamond", 345, 10, 22, 22, red)
    halo.fx = fx(false, {audio: [Object.assign(F.audioDefaults("color"), {band: "mid", color: red, color2: pink}), Object.assign(F.audioDefaults("rotation"), {band: "treble", min: 0, max: 45})]})
    const b = E.bar("Audio Reactive", {placement: "free", anchor: "bottom", y: -12, width: 940, height: 42, appearance: sh(ink, .95, "", 0, 10),
        look: palette("#f5e9ee", "#f5e9ee", red, "#2a1a22", {textSize: 12, iconSize: 17}),
        children: [box("start", [opens(w("media-full"), player.id)]), box("end", [w("audio-viz"), w("volume"), w("clock")], {spacing: 12})],
        layers: layers([glow].concat(bars, [halo]))})
    b.fx = fx(true, {rules: [rule("Reproducción: contorno carmesí", "media.play", [{do: "state.set", state: "playing"}]), rule("Pausa: volver", "media.pause", [{do: "state.clear"}])],
        states: [state("playing", "Reproduciendo", {strokeColor: red, strokeWidth: 1, neon: .35})], transitions: [tr("*", "*", 300, "in-out")]})
    return [b, player]
}

// ---------------------------------------------------------------- 10 · System Command Center
function commandCenter() {
    const ink = "#0d0f12", cyan = "#5ad1ff", red = "#e0274f", white = "#e9eef2"
    const look = palette(white, white, cyan, "#1d232b", {textSize: 12, iconSize: 16})
    const panel = (a) => bevel(sh(ink, .97, cyan, 1), 12, a)
    const stats = menu("Centro de mando · sistema", "CPU, GPU, memoria, temperaturas, red y almacenamiento.", [
        mrow("Procesador", [w("cpu-graph"), w("cpu-segments")]), mrow("Gráficos y memoria", [w("gpu"), w("ram")]),
        mrow("Temperaturas", [w("temps")]), mrow("Red", [w("net-speed"), w("connection")]), mrow("Almacenamiento", [w("storage"), w("uptime")])
    ], {width: 380, height: 330, padding: 16, appearance: panel([12, 0, 12, 0])})
    const control = menu("Centro de mando · control", "Conectividad, brillo, volumen, perfiles de energía y sesión (con confirmación).", [
        mrow("Conectividad", [ctl("ctl-wifi", 160), ctl("ctl-bluetooth", 160)]),
        mbox("Niveles", [ctl("ctl-brightness-v", 330, null, (x, e) => { e.control.orientation = "horizontal"; e.height = 28 }), ctl("ctl-volume", 330)]),
        mbox("Energía", [ctl("ctl-profiles", 330)]),
        mrow("Sesión (pide confirmación)", [w("lock"), w("suspend"), w("logout"), w("reboot"), w("poweroff")], {spacing: 14})
    ], {width: 380, height: 330, padding: 16, appearance: panel([0, 12, 0, 12])})
    const b = E.bar("System Command Center", {edge: "top", stretch: true, margin: 0, height: 34, appearance: sh(ink, .96, "", 0), padding: 4, spacing: 8, distribution: "auto",
        look: look,
        children: [
            box("start", [opens(w("cpu-graph"), stats.id), w("gpu"), w("ram"), w("temps")], {spacing: 12}),
            box("center", [w("clock-date")]),
            box("end", [w("net-speed"), w("storage"), w("battery-capsule"), opens(w("label", (x, e) => { e.text.text = "⏻"; e.text.size = 15; e.appearance.fill.color = red }), control.id)], {spacing: 12})
        ],
        layers: layers([layerShape("Línea de estado", "line", 0, 33, 4000, 1, cyan, {opacity: .5})])})
    b.fx = fx(true, {rules: [rule("Batería baja: contorno rojo", "system.battery", [{do: "state.set", state: "warn"}])], states: [state("warn", "Aviso", {strokeColor: red, strokeWidth: 1})]})
    b.fx.rules[0].if.items = [F.condDefaults("data")]   // batería < 15 %
    return [b, stats, control]
}

// ---------------------------------------------------------------- 11 · Creative Layers
// res: {sticker, gif, stripes} = identificadores de la biblioteca (o "" si no se pudieron importar).
function creativeLayers(res) {
    const ink = "#120d14", red = "#e0274f", white = "#f6eef2"
    const r = res || {}
    const img = (name, ref, x, y, wd, ht, extra) => { const l = E.layer("image", Object.assign({name: name, x: x, y: y, width: wd, height: ht}, extra || {})); l.image.resource = ref || ""; return l }
    const stickers = [
        img("Sticker geométrico", r.sticker, 8, -14, 56, 56, {rotation: -12}),
        img("Recurso animado", r.gif, 690, -8, 48, 48),
        img("Textura transparente", r.stripes, 120, 0, 420, 46, {opacity: .35, clip: true})
    ].filter(l => !!l.image.resource)
    const diamonds = [0, 1, 2, 3].map(i => {
        const s = layerShape("Rombo flotante " + (i + 1), "diamond", 400 + i * 26, 14, 14, 14, [red, white, red, white][i], {opacity: .9})
        const a = anim("empty", {name: "Órbita", duration: 2600, infinite: true, autoplay: "loop-visible", stagger: 160})
        a.tracks = [{prop: "dy", keys: [{t: 0, v: 0, ease: "in-out"}, {t: .5, v: -5, ease: "in-out"}, {t: 1, v: 0, ease: "in-out"}]},
            {prop: "rotation", keys: [{t: 0, v: 0, ease: "linear"}, {t: 1, v: 180, ease: "linear"}]}]
        s.fx = fx(false, {anims: [a]})
        return s
    })
    const chain = E.layer("group", {name: "Cadena", x: 260, y: 40, width: 200, height: 8})
    chain.children = [0, 1, 2, 3, 4, 5, 6].map(i => layerShape("Eslabón " + (i + 1), "ellipse", i * 26, 0, 22, 8, "#000000",
        {appearance: (() => { const a = sh("", 0, white, 1.5); a.shape = G.shapeDefaults("ellipse"); return a })()}))
    const a = sh(ink, .93, red, 1, 14)
    a.cuts = [cut("diagonal", 760, 46, {x: 730, y: -30, width: 30, height: 110}), cut("circle", 760, 46, {x: -14, y: 10, width: 28, height: 28})]
    const b = E.bar("Creative Layers", {placement: "free", anchor: "bottom", y: -18, width: 760, height: 46, appearance: a,
        look: palette(white, white, red, "#2c1c26", {textSize: 13, iconSize: 18}),
        children: [box("start", [w("workspaces-diamonds")], {padding: 60}), box("end", [w("clock"), w("battery-icon")], {padding: 70, spacing: 10})],
        layers: layers(stickers.concat(diamonds, [chain]))})
    const intro = anim("slide", {name: "Entrada", autoplay: "load", duration: 500})
    b.fx = fx(true, {anims: [intro], states: [state("hover", "Hover", {cuts: false})], transitions: [tr("normal", "hover", 240, "out")]})
    return [b]
}

// ---------------------------------------------------------------- 12 · Rory Signature
function rorySignature() {
    const ink = "#08080a", red = "#c8102e", white = "#f4f1f2", ash = "#8a8287"
    const look = palette(white, white, red, "#26161c", {textSize: 12, iconSize: 16})
    const roryMenu = menu("Rory Signature · Rory", "Chat, notificaciones, controles y reproducción con la identidad de Rory.", [
        mbox("Firma", [label("RORY", 18, white, SERIF, {spacing: 10, weight: 600}), label("DESKTOP STUDIO", 9, red, SANS, {spacing: 4})], {spacing: 2}),
        mrow("Rory", [w("rory-chat"), w("rory-emotion"), w("rory-unread")], {spacing: 12}),
        mbox("Controles", [ctl("ctl-volume", 300, {fill: red, track: white, trackOpacity: .25, thumb: white, radius: 0}), ctl("ctl-wifi", 300, {fill: red, radius: 0})]),
        mbox("Reproducción", [font(w("media-player"), SANS)])
    ], {width: 340, height: 360, padding: 20, appearance: bevel(sh(ink, .97, red, 1), 20, [20, 0, 20, 0])},
    {anim: Object.assign(Menu.menuDefaults().anim, {preset: "drop", duration: 260})})
    const calMenu = menu("Rory Signature · fecha", "Calendario con la paleta de Rory.", [mbox("Calendario", [w("dyn-calendar")])],
        {width: 290, height: 280, padding: 14, appearance: bevel(sh(ink, .97, white, 1), 14, [0, 14, 0, 14])})
    const stripe = layerShape("Franja carmesí", "trapezoid", 0, 0, 170, 40, red)
    stripe.appearance.shape.inset = .18
    const name = layerText("Firma", "RORY", 26, 6, 110, 28, white, SERIF, 15, {text: Object.assign(G.textDefaults(), {text: "RORY", family: SERIF, size: 15, weight: 600, spacing: 8})})
    const diam = [0, 1, 2].map(i => layerShape("Rombo de firma " + (i + 1), "diamond", 182 + i * 12, 16, 8, 8, i === 1 ? red : white, {opacity: i === 1 ? 1 : .7}))
    const hair = layerShape("Línea fina", "line", 170, 39, 1000, 1, ash, {opacity: .5})
    const a = sh(ink, .96, "", 0); bevel(a, 14, [0, 0, 14, 0])
    const rory = opens(w("rory-icon"), roryMenu.id)
    const b = E.bar("Rory Signature", {placement: "free", anchor: "top", y: 0, width: 1200, height: 40, appearance: a, padding: 6,
        look: look,
        children: [box("start", [w("workspaces-diamonds")], {padding: 196}), box("center", [opens(font(w("clock-date"), SERIF, {weight: 500}), calMenu.id)]),
            box("end", [w("wifi-signal"), w("volume"), w("battery-capsule"), rory], {spacing: 12, padding: 14})],
        layers: layers([stripe, name, hair].concat(diam))})
    const sweep = anim("empty", {name: "Brillo de firma", duration: 900, autoplay: "load"})
    sweep.tracks = [{prop: "opacity", keys: [{t: 0, v: 0, ease: "out"}, {t: 1, v: 1, ease: "out"}]}, {prop: "dx", keys: [{t: 0, v: -30, ease: "out"}, {t: 1, v: 0, ease: "out"}]}]
    stripe.fx = fx(false, {anims: [sweep]})
    b.fx = fx(true, Object.assign(hover({neon: .25, strokeColor: red}, 220), {anims: [anim("fade", {name: "Entrada", autoplay: "load", duration: 360})]}))
    b.fx.states[0].props.strokeWidth = 1
    return [b, roryMenu, calMenu]
}

// ---------------------------------------------------------------- catálogo
// tags: para filtrar en la biblioteca. tools: herramientas de las fases que usa.
// cost: coste aproximado medido o estimado (se documenta en el informe y la guía).
const list = [
    {id: "crimson-geometry", name: "Crimson Geometry", tags: ["geométrico", "carmesí", "oscuro"], build: crimsonGeometry,
        description: "Negro, blanco y carmesí. Tres contenedores independientes con esquinas biseladas en diagonal, franjas diagonales recortadas por la silueta, menús geométricos de control y calendario, hover discreto.",
        tools: ["Contenedores con apariencia propia", "Esquinas biseladas", "Capas recortadas", "Menús", "Estados de hover", "Animación de entrada"]},
    {id: "gothic-noir", name: "Gothic Noir", tags: ["gótico", "serif", "oscuro"], build: gothicNoir,
        description: "Negro profundo y carmesí oscuro. Tipografía serif, esquinas cóncavas, rombos, puntas angulares y filo superior fino. Menú «grimorio» con fecha, reproducción y espacios.",
        tools: ["Esquinas cóncavas", "Capas de forma", "Tipografía por elemento", "Menús", "Transición de contorno"]},
    {id: "minimal-black", name: "Minimal Black", tags: ["minimalista", "oscuro", "compacto"], build: minimalBlack,
        description: "Barra pequeña semitransparente con lo esencial: espacios, hora, batería y señal. Menú compacto de calendario.",
        tools: ["Barra libre", "Módulos funcionales", "Menú compacto"]},
    {id: "minimal-white", name: "Minimal White", tags: ["minimalista", "claro"], build: minimalWhite,
        description: "Blanco y negro con separadores limpios y contraste legible. Menú claro con volumen, Wi-Fi y calendario; entradas y hover suaves.",
        tools: ["Separadores", "Menú con controles", "Animaciones suaves"]},
    {id: "glass-desktop", name: "Glass Desktop", tags: ["translúcido", "dock", "desenfoque"], build: glassDesktop,
        description: "Inspirado en macOS: barra superior translúcida con desenfoque real del compositor, dock inferior con ampliación progresiva y centro de control de mosaicos.",
        tools: ["Desenfoque del fondo", "Ampliación del dock", "Centro de control", "Menús translúcidos"]},
    {id: "dynamic-islands", name: "Dynamic Islands", tags: ["islas", "cápsulas", "multimedia", "notificaciones"], build: dynamicIslands,
        description: "Tres cápsulas: sistema, multimedia (compacta ↔ expandida con clic o al cambiar de pista) y notificaciones (se expande sola). El clic central en la isla de sistema avisa a la multimedia mediante una señal. Las reglas automáticas se pueden desactivar una a una.",
        tools: ["Estados compacto/expandido", "Reglas manuales y automáticas", "Señales entre barras", "Mostrar según estado"]},
    {id: "floating-modules", name: "Floating Modules", tags: ["flotante", "formas", "libre"], build: floatingModules,
        description: "Sin barra continua: reloj circular, espacios en rombo, sonido en cápsula, sistema hexagonal y batería trapezoidal, cada uno con su menú. Se colocan libremente.",
        tools: ["Formas de barra", "Posición libre", "Menús individuales", "Hover"]},
    {id: "adaptive-desktop", name: "Adaptive Desktop", tags: ["inteligente", "dock", "lateral", "reglas"], build: adaptiveDesktop,
        description: "Barra superior con ocultación inteligente que desaparece a pantalla completa y cambia según la aplicación; dock que aparece desde el borde inferior; lateral por proximidad. Transiciones interrumpibles.",
        tools: ["Ocultación inteligente", "Zonas de activación", "Reglas por aplicación", "Excepción de pantalla completa", "Ampliación"]},
    {id: "audio-reactive", name: "Audio Reactive", tags: ["audio", "visualizador", "multimedia"], build: audioReactive,
        description: "Línea de energía, barras y halo que reaccionan al espectro del visualizador existente (escala, opacidad, color y rotación). Reproductor personalizado con ecualizador y salida; contorno carmesí al reproducir.",
        tools: ["Reacción al audio", "Visualizador integrado", "Reglas multimedia", "Menú reproductor"]},
    {id: "command-center", name: "System Command Center", tags: ["sistema", "monitor", "control"], build: commandCenter,
        description: "Monitorización de CPU, GPU, RAM, temperaturas, red y almacenamiento; menú de estadísticas y centro de control completo con energía y sesión (siempre con confirmación).",
        tools: ["Módulos de sistema", "Menús de control", "Reglas por valor", "Esquinas biseladas"]},
    {id: "creative-layers", name: "Creative Layers", tags: ["capas", "imágenes", "GIF", "stickers"], build: creativeLayers, resources: true,
        description: "Sticker geométrico, recurso animado y textura transparente (recursos propios de las demostraciones), rombos con fotogramas clave, una cadena de eslabones y recortes no destructivos que desaparecen con el hover.",
        tools: ["Imágenes y GIF", "Grupos de capas", "Recortes no destructivos", "Fotogramas clave", "Stickers fuera de la barra"]},
    {id: "rory-signature", name: "Rory Signature", tags: ["rory", "firma", "carmesí"], build: rorySignature,
        description: "La identidad de Rory Desktop Studio: negro, blanco y carmesí; franja trapezoidal con la firma «RORY» en serif, rombos, línea fina, menú propio de Rory (chat, emoción, avisos, controles y reproducción) y entrada cuidada.",
        tools: ["Capas de texto y forma", "Esquinas biseladas", "Menú propio", "Fotogramas clave", "Neón suave en hover"]}
]
const resourceFiles = {sticker: "bit-sticker.png", gif: "orbe.gif", stripes: "rayas.png"}
// Diseños listos para instalar (barras + menús validados). res: recursos de la biblioteca.
// Los menús de un diseño usan la paleta de su barra principal (textos, iconos,
// activo y hover coherentes), salvo que el diseño les dé una propia.
function build(d, res) {
    const docs = d.build(res)
    const main = docs.find(b => !b.menu)
    for (const m of docs) if (m.menu && main && !m.ownLook) m.look = Object.assign(E.copy(main.look), {iconSize: Math.min(main.look.iconSize, 20)})
    for (const m of docs) delete m.ownLook
    return E.normalizeBars(docs)
}
function designs(res) { return list.map(d => ({id: d.id, name: d.name, tags: d.tags, description: d.description, tools: d.tools, resources: !!d.resources, bars: build(d, res)})) }
function design(id, res) { const d = list.find(x => x.id === id); return d ? {id: d.id, name: d.name, tags: d.tags, description: d.description, tools: d.tools, resources: !!d.resources, bars: build(d, res)} : null }
function catalog() { return list.map(d => ({id: d.id, name: d.name, tags: d.tags, description: d.description, tools: d.tools, resources: !!d.resources})) }
