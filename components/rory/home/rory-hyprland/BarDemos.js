.pragma library
.import "BarEngine.js" as E
.import "BarGraphics.js" as G

// Rory Bar Studio · perfiles de demostración (fase 2). Son SOLO datos creados con
// las mismas funciones que usa el editor (formas, recortes, capas, apariencia):
// no hay código especial para ninguno y todos se pueden editar por completo.
// Recursos propios (assets/bar-studio-demo): sticker geométrico «Bit», orbe GIF
// animado y textura de rayas. Se instalan como perfiles; no se activan solos.

const files = ["bit-sticker.png", "orbe.gif", "rayas.png"]

function look(fill, opacity, stroke, width, radius) {
    const a = G.appearanceDefaults()
    if (fill) { a.fill.type = "solid"; a.fill.color = fill; a.fill.opacity = opacity }
    if (stroke) { a.stroke.enabled = true; a.stroke.color = stroke; a.stroke.width = width || 1 }
    a.shape.corners = [radius || 0, radius || 0, radius || 0, radius || 0]
    return a
}
function gradient(type, a, b, angle) {
    const f = G.fillDefaults()
    f.type = type; f.stops = [{at: 0, color: a, opacity: 1}, {at: 1, color: b, opacity: 1}]; f.angle = angle || 0
    return f
}
function shapeLayer(name, kind, x, y, w, h, fill, extra) {
    const a = G.appearanceDefaults()
    a.shape = G.shapeDefaults(kind)
    if (typeof fill === "string") { a.fill.type = "solid"; a.fill.color = fill } else if (fill) a.fill = fill
    return E.layer("shape", Object.assign({name: name, x: x, y: y, width: w, height: h, appearance: a}, extra || {}))
}
function imageLayer(name, res, x, y, w, h, extra) {
    const l = E.layer("image", Object.assign({name: name, x: x, y: y, width: w, height: h}, extra || {}))
    l.image.resource = res
    return l
}
function textLayer(name, text, x, y, w, h, size, fill) {
    const l = E.layer("text", {name: name, x: x, y: y, width: w, height: h})
    l.text.text = text; l.text.size = size; l.text.weight = 700
    if (fill) l.appearance.fill = fill
    return l
}
// Capas en orden: [detrás…], fondo, contenido, [delante…]
function stack(back, front) { return back.concat([E.layer("background"), E.layer("content")], front) }
function m(kind, props) { return E.moduleNode(kind, props) }
function box(slot, children, extra) { return E.container(slot, Object.assign({children: children}, extra || {})) }

function minimal() {
    const a = look("#ffffff", .16, "#ffffff", 1, 0)
    a.stroke.opacity = .18; a.stroke.sides = {top: false, right: false, bottom: true, left: false}
    return [E.bar("Minimalista translúcida", {edge: "top", stretch: true, margin: 0, height: 30, reserve: false, stacking: "above",
        appearance: a, backdrop: {blur: true},
        look: Object.assign(E.lookDefaults(), {iconColor: "#ffffff", textColor: "#ffffff", activeColor: "#6b6470", hoverColor: "#4a4550", iconSize: 16, textSize: 12, radius: 6}),
        children: [box("start", [m("workspaces")]), box("center", [m("clock")]), box("end", [m("tray"), m("network"), m("audio"), m("battery"), m("center")])]})]
}
function dock() {
    const a = look("", 1, "#ffffff", 1, 0)
    a.shape = G.shapeDefaults("capsule")
    a.fill = gradient("linear", "#3a2134", "#1d1420", 90); a.fill.opacity = .92
    a.stroke.opacity = .22
    a.effects.shadow.enabled = true; a.effects.shadow.blur = 18; a.effects.shadow.y = 6; a.effects.shadow.opacity = .55
    return [E.bar("Dock flotante", {placement: "free", anchor: "bottom", y: -14, width: 460, height: 62, appearance: a,
        look: Object.assign(E.lookDefaults(), {iconSize: 32, radius: 14}),
        children: [box("center", [m("launcher"), E.visual("separator", {length: 30}), m("windows")], {spacing: 10})]})]
}
function fragmented() {
    const a = look("", 1, "#ff9bbf", 2, 6)
    a.fill = gradient("linear", "#2a1826", "#4a2340", 0)
    a.stroke.gradient = true; a.stroke.stops = [{at: 0, color: "#ff9bbf", opacity: 1}, {at: 1, color: "#36d6ff", opacity: 1}]
    for (const x of [.25, .5, .75]) {
        const c = G.cut("diagonal", 1600, 40)
        c.x = Math.round(1600 * x - 7); c.y = -20; c.width = 14; c.height = 80; c.rotation = 28
        c.name = "Corte diagonal " + Math.round(x * 100) + " %"
        a.cuts.push(c)
    }
    return [E.bar("Barra fragmentada", {edge: "bottom", stretch: true, margin: 6, inset: 160, height: 40, appearance: a,
        children: [box("start", [m("workspaces"), m("windows")]), box("center", [m("media")]), box("end", [m("network"), m("audio"), m("battery"), m("clock"), m("center")])]})]
}
function stickers(r) {
    const a = look("#231820", .9, "#ff9bbf", 1, 14)
    a.fill.type = "image"; a.fill.image = r["rayas.png"] || ""; a.fill.fit = "tile"; a.fill.opacity = .95
    return [E.bar("Stickers", {placement: "free", anchor: "bottom", y: -18, width: 640, height: 46, appearance: a,
        layers: stack([], [
            imageLayer("Bit se asoma", r["bit-sticker.png"] || "", 18, -58, 76, 76, {rotation: -8}),
            imageLayer("Bit en el extremo", r["bit-sticker.png"] || "", 592, -10, 56, 56, {flipX: true, rotation: 12})
        ]),
        children: [box("start", [m("workspaces")], {padding: 4}), box("center", [m("clock")]), box("end", [m("audio"), m("battery")], {padding: 4})]})]
}
function irregular() {
    const a = look("", 1, "#ffd36e", 2, 0)
    a.shape = G.shapeDefaults("trapezoid"); a.shape.inset = .06; a.shape.round = 10
    a.fill = gradient("radial", "#7b3a63", "#1c1220"); a.fill.radius = .7
    a.stroke.style = "dashed"; a.stroke.dash = 10; a.stroke.gap = 6; a.stroke.align = "center"
    a.effects.inner.enabled = true; a.effects.inner.color = "#000000"; a.effects.inner.opacity = .6; a.effects.inner.blur = 8
    const star = shapeLayer("Estrella", "polygon", -26, -10, 52, 52, gradient("conic", "#ffd36e", "#e94978"))
    star.appearance.shape.sides = 5; star.appearance.shape.star = .5
    star.appearance.stroke.enabled = true; star.appearance.stroke.color = "#1c1220"; star.appearance.stroke.width = 2
    const blob = shapeLayer("Forma libre", "path", 680, -14, 64, 58, gradient("linear", "#36d6ff", "#5a2a6e", 45))
    blob.appearance.shape.points = [{x: .1, y: .2, ix: 0, iy: 0, ox: .3, oy: -.3}, {x: .9, y: .1, ix: -.1, iy: -.2, ox: .1, oy: .3}, {x: .8, y: .9, ix: .2, iy: 0, ox: -.3, oy: .1}, {x: .15, y: .8, ix: .1, iy: .2, ox: -.15, oy: -.3}]
    blob.appearance.stroke.enabled = true; blob.appearance.stroke.color = "#ffffff"; blob.appearance.stroke.width = 1.5; blob.appearance.stroke.align = "outside"
    const ring = shapeLayer("Anillo", "ellipse", 360, -8, 20, 20, "#ffd36e")
    ring.appearance.cuts.push(Object.assign(G.cut("circle", 20, 20), {x: 5, y: 5, width: 10, height: 10, name: "Agujero"}))
    return [E.bar("Formas irregulares", {placement: "free", anchor: "bottom", y: -20, width: 720, height: 48, appearance: a,
        layers: stack([], [star, blob, ring]),
        children: [box("start", [m("workspaces")]), box("center", [m("clock")]), box("end", [m("network"), m("audio"), m("battery")])]})]
}
function animated(r) {
    const a = look("#1d1420", .94, "#e94978", 1, 22)
    a.effects.glow.enabled = true; a.effects.glow.color = "#e94978"; a.effects.glow.blur = 14; a.effects.glow.opacity = .5
    return [E.bar("GIF animado", {placement: "free", anchor: "bottom", y: -18, width: 520, height: 44, appearance: a,
        layers: stack([], [imageLayer("Orbe animado", r["orbe.gif"] || "", 470, -30, 64, 64)]),
        children: [box("start", [m("workspaces")]), box("center", [m("clock")]), box("end", [m("audio")], {padding: 4})]})]
}
function composition(r) {
    const top = look("#141018", .85, "", 0, 0)
    const side = look("", 1, "#36d6ff", 1, 16)
    side.fill = gradient("linear", "#1a2a33", "#2a1630", 90); side.fill.opacity = .9
    const bottom = look("#1d1420", .95, "#ff3f8e", 1.5, 0)
    bottom.shape = G.shapeDefaults("capsule")
    bottom.effects.neon.enabled = true; bottom.effects.neon.color = "#ff3f8e"; bottom.effects.neon.blur = 10
    return [
        E.bar("Franja superior", {edge: "top", stretch: true, margin: 0, height: 26, appearance: top,
            look: Object.assign(E.lookDefaults(), {iconSize: 15, textSize: 11}),
            layers: stack([], [textLayer("Título", "RORY", 12, 3, 80, 20, 13, gradient("linear", "#ff9bbf", "#36d6ff"))]),
            children: [box("center", [m("clock")]), box("end", [m("network"), m("audio"), m("battery")])]}),
        E.bar("Lateral", {edge: "left", align: "center", width: 52, height: 420, margin: 8, orientation: "vertical", appearance: side,
            children: [box("start", [m("launcher"), m("workspaces")]), box("end", [m("clock", {date: false})])]}),
        E.bar("Cápsula neón", {placement: "free", anchor: "bottom", y: -16, width: 360, height: 42, appearance: bottom,
            children: [box("center", [m("windows")])]})
    ]
}
const list = [
    {id: "minimal", name: "Demostración · Minimalista translúcida", build: minimal},
    {id: "dock", name: "Demostración · Dock flotante", build: dock},
    {id: "fragmented", name: "Demostración · Barra fragmentada", build: fragmented},
    {id: "stickers", name: "Demostración · Imágenes y stickers", build: stickers},
    {id: "irregular", name: "Demostración · Formas irregulares", build: irregular},
    {id: "gif", name: "Demostración · GIF animado", build: animated},
    {id: "multi", name: "Demostración · Composición múltiple", build: composition}
]
// res: {nombre de archivo → SHA-256 en la biblioteca}
function profiles(res) { return list.map(d => ({id: d.id, name: d.name, bars: E.normalizeBars(d.build(res || {}))})) }
