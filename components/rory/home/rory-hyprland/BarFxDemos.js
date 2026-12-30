.pragma library
.import "BarEngine.js" as E
.import "BarGraphics.js" as G
.import "BarFx.js" as F
.import "BarModules.js" as M

// Rory Bar Studio · fase 4 · diez perfiles de demostración de comportamientos y
// animaciones. Solo datos creados con las mismas funciones del editor: todo se
// puede editar, nada se activa al instalarlos (se eligen en «Cambiar a…»).
// Estética geométrica (cápsulas, líneas, rombos, círculos); sin motivos florales,
// hojas ni ornamentación oriental.

function look(fill, opacity, stroke, radius) {
    const a = G.appearanceDefaults()
    a.fill.type = "solid"; a.fill.color = fill; a.fill.opacity = opacity
    if (stroke) { a.stroke.enabled = true; a.stroke.color = stroke; a.stroke.width = 1; a.stroke.opacity = .5 }
    a.shape.corners = [radius, radius, radius, radius]
    return a
}
function capsule(fill, opacity, stroke) { const a = look(fill, opacity, stroke, 0); a.shape = G.shapeDefaults("capsule"); return a }
function m(kind, props) { return E.moduleNode(kind, props) }
function box(slot, children, extra) { return E.container(slot, Object.assign({children: children}, extra || {})) }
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
function shape(name, kind, x, y, w, h, color, extra) {
    const a = G.appearanceDefaults()
    a.shape = G.shapeDefaults(kind)
    a.fill.type = "solid"; a.fill.color = color
    return E.layer("shape", Object.assign({name: name, x: x, y: y, width: w, height: h, appearance: a}, extra || {}))
}
function anim(preset, extra) { return Object.assign(F.animDefaults(preset), extra || {}) }
function showIn(states) { return Object.assign(F.fxDefaults(false), {showIn: {scope: "bar", states: states}}) }

// 1 · Isla multimedia (expansión manual con clic)
function mediaIsland() {
    const compact = box("center", [E.visual("icon", {glyph: "♫", size: 16}), E.visual("text", {text: "Multimedia", size: 12})], {name: "Compacto"})
    compact.fx = showIn(["normal"])
    const full = box("center", [m("media", {hideMedia: false}), m("clock", {date: false})], {name: "Expandido", spacing: 14})
    full.fx = showIn(["expanded"])
    const b = E.bar("Isla multimedia", {placement: "free", anchor: "top", y: 8, width: 190, height: 36, appearance: capsule("#0e0b10", .96, "#ffffff"),
        children: [compact, full]})
    b.fx = fx(true, {
        states: [state("expanded", "Expandido", {width: 460, height: 64})],
        transitions: [tr("normal", "expanded", 420, "spring", {order: "content-last"})],
        rules: [rule("Clic: expandir o contraer", "pointer.click", [{do: "state.toggle", state: "expanded", state2: "normal"}])],
        anchorX: "center", anchorY: "start"
    })
    return [b]
}
// 2 · Isla de notificaciones (se expande sola y vuelve)
function notificationIsland() {
    const idle = box("center", [m("clock", {date: false})], {name: "Reposo"})
    idle.fx = showIn(["normal"])
    const note = box("center", [M.make("notification-count"), m("clock")], {name: "Aviso"})
    note.fx = showIn(["alert"])
    const b = E.bar("Isla de notificaciones", {placement: "free", anchor: "top", y: 8, width: 150, height: 34, appearance: capsule("#120d12", .96, "#e94978"),
        children: [idle, note]})
    b.fx = fx(true, {
        states: [state("alert", "Notificación pendiente", {width: 380, height: 54, strokeColor: "#e94978", strokeWidth: 2})],
        transitions: [tr("normal", "alert", 380, "back-out", {order: "content-last"})],
        rules: [
            rule("Nueva notificación: mostrar 4 s", "notif.new", [{do: "state.set", state: "alert", duration: 4000, onEnd: "restore"}], {priority: 60, cooldown: 500}),
            rule("Mensaje de Rory: mostrar 4 s", "rory.pending", [{do: "state.set", state: "alert", duration: 4000, onEnd: "restore"}], {priority: 60, cooldown: 500})
        ],
        anchorX: "center", anchorY: "start"
    })
    return [b]
}
// 3 · Dock con ampliación
function appleDock() {
    const row = box("center", [m("launcher"), m("windows"), m("clock", {date: false}), m("audio"), m("network"), m("battery")], {name: "Iconos", spacing: 10})
    row.fx = fx(false, {magnify: Object.assign(F.magnifyDefaults(), {enabled: true, max: 1.8, radius: 130, count: 3, mode: "push"})})
    const b = E.bar("Dock con ampliación", {placement: "free", anchor: "bottom", y: -12, width: 520, height: 58, appearance: look("#1a1420", .9, "#ffffff", 18),
        look: Object.assign(E.lookDefaults(), {iconSize: 30, radius: 12}), children: [row]})
    b.fx = fx(true)
    return [b]
}
// 4 · Barra tradicional con ocultación inteligente
function smartHide() {
    const b = E.bar("Tradicional inteligente", {edge: "bottom", stretch: true, margin: 0, height: 38, reserve: true, appearance: look("#1b1419", .95, "", 0),
        children: [box("start", [m("launcher"), m("workspaces")]), box("center", [m("windows")]), box("end", [m("tray"), m("audio"), m("network"), m("battery"), m("clock")])]})
    b.fx = fx(true)
    Object.assign(b.fx.visibility, {mode: "smart", hideDelay: 400, minVisible: 600, keepSpace: false})
    return [b]
}
// 5 · Lateral por proximidad
function sideProximity() {
    const b = E.bar("Lateral por proximidad", {edge: "left", align: "center", width: 52, height: 420, margin: 6, orientation: "vertical", appearance: look("#18121a", .94, "#ffffff", 14),
        children: [box("start", [m("launcher"), m("workspaces")]), box("end", [m("clock", {date: false})])]})
    b.fx = fx(true)
    Object.assign(b.fx.visibility, {mode: "proximity", hideDelay: 700, anim: {kind: "slide", duration: 280, easing: F.easingDefaults()}})
    const z = F.zoneDefaults("proximity"); z.distance = 60
    b.fx.zones = [z]
    return [b]
}
// 6 · Cápsulas comunicadas (una abre a la otra con una señal)
function capsules() {
    const a = E.bar("Cápsula · control", {placement: "free", anchor: "bottom", x: -200, y: -14, width: 120, height: 40, appearance: capsule("#1c1420", .95, "#5a8cff"),
        children: [box("center", [E.visual("icon", {glyph: "◆", size: 16}), E.visual("text", {text: "Panel", size: 12, bold: true})])]})
    const b = E.bar("Cápsula · panel", {placement: "free", anchor: "bottom", x: 120, y: -14, width: 420, height: 40, appearance: capsule("#1c1420", .95, "#5a8cff"),
        children: [box("center", [m("audio"), m("network"), M.make("bluetooth"), m("battery")])]})
    a.fx = fx(true, {
        states: [state("active", "Activo", {strokeColor: "#5a8cff", strokeWidth: 2, neon: .6})],
        rules: [rule("Clic: abrir o cerrar el panel", "pointer.click", [{do: "signal.emit", name: "panel"}, {do: "state.toggle", state: "active", state2: "normal"}])]
    })
    b.fx = fx(true, {rules: [rule("Señal «panel»: mostrar u ocultar", "internal.signal", [{do: "bar.toggle", target: "@bar", manual: true}])]})
    b.fx.rules[0].when.name = "panel"
    Object.assign(b.fx.visibility, {mode: "manual", initial: false, anim: {kind: "scale", duration: 240, easing: Object.assign(F.easingDefaults(), {type: "back-out"})}})
    return [a, b]
}
// 7 · Barra reactiva al audio
function audioReactive() {
    const glow = shape("Línea de energía", "capsule", 20, 34, 680, 4, "#e94978")
    glow.fx = fx(false, {audio: [Object.assign(F.audioDefaults("opacity"), {band: "bass", min: .25, max: 1}), Object.assign(F.audioDefaults("scale"), {band: "bass", min: 1, max: 1.06})]})
    const dots = [0, 1, 2, 3, 4].map(i => {
        const d = shape("Punto " + (i + 1), "ellipse", 300 + i * 26, 4, 10, 10, "#ffd0e0")
        d.fx = fx(false, {audio: [Object.assign(F.audioDefaults("dy"), {band: ["bass", "low-mid", "mid", "low-mid", "treble"][i], min: 0, max: -6, smoothing: .5})]})
        return d
    })
    const b = E.bar("Reactiva al audio", {placement: "free", anchor: "bottom", y: -12, width: 720, height: 40, appearance: look("#140f14", .94, "", 10),
        children: [box("start", [m("media")]), box("end", [m("audio"), m("clock")])],
        layers: [E.layer("background"), E.layer("content"), glow].concat(dots)})
    b.fx = fx(true)   // el brillo lo da la «Línea de energía» (opacidad y escala: no redibuja la barra)
    return [b]
}
// 8 · Transiciones geométricas (cápsula ↔ barra recta al pasar el puntero)
function geometric() {
    const b = E.bar("Transiciones geométricas", {placement: "free", anchor: "bottom", y: -14, width: 320, height: 44, appearance: look("#1b1522", .95, "#ff9bbf", 22),
        children: [box("start", [m("workspaces")]), box("end", [m("clock")])]})
    b.fx = fx(true, {
        states: [state("hover", "Hover", {width: 720, radius: 4, strokeWidth: 2, color: "#251a2e"})],
        transitions: [tr("normal", "hover", 520, {type: "bezier", bezier: [.2, .9, .1, 1]}, {stagger: 40})],
        anchorX: "center"
    })
    return [b]
}
// 9 · Estado según la aplicación activa
function appState() {
    const b = E.bar("Según la aplicación", {edge: "top", stretch: true, margin: 0, height: 32, appearance: look("#1a1418", .94, "", 0),
        children: [box("start", [m("workspaces")]), box("center", [m("clock")]), box("end", [m("audio"), m("battery")])]})
    const web = rule("Navegador: estado «Web»", "desktop.window", [{do: "state.set", state: "web"}])
    web.if.items = [{type: "app", not: false, value: "firefox"}]
    web.edge = false
    const other = rule("Otra aplicación: volver", "desktop.window", [{do: "state.clear"}])
    other.if.items = [{type: "app", not: true, value: "firefox"}]
    other.edge = false
    b.fx = fx(true, {
        states: [state("web", "Web", {color: "#14202e", strokeColor: "#5a8cff", strokeWidth: 1})],
        transitions: [tr("*", "*", 300, "in-out")],
        rules: [web, other]
    })
    return [b]
}
// 10 · Composición con fotogramas clave
function keyframes() {
    const bits = [0, 1, 2, 3].map(i => {
        const s = shape("Rombo " + (i + 1), "diamond", 24 + i * 34, 10, 20, 20, ["#e94978", "#ff9bbf", "#5a8cff", "#ffd0e0"][i])
        const a = anim("empty", {name: "Órbita", duration: 2400, infinite: true, autoplay: "loop-visible", stagger: 150})
        a.tracks = [
            {prop: "dy", keys: [{t: 0, v: 0, ease: "in-out"}, {t: .5, v: -6, ease: "in-out"}, {t: 1, v: 0, ease: "in-out"}]},
            {prop: "rotation", keys: [{t: 0, v: 0, ease: "linear"}, {t: 1, v: 180, ease: "linear"}]},
            {prop: "opacity", keys: [{t: 0, v: .5, ease: "in-out"}, {t: .5, v: 1, ease: "in-out"}, {t: 1, v: .5, ease: "in-out"}]}
        ]
        s.fx = fx(false, {anims: [a]})
        return s
    })
    const line = shape("Barrido", "capsule", 0, 38, 120, 2, "#ff9bbf")
    const sweep = anim("empty", {name: "Barrido", duration: 3200, infinite: true, autoplay: "loop-visible", direction: "alternate"})
    sweep.tracks = [{prop: "dx", keys: [{t: 0, v: 0, ease: "in-out"}, {t: 1, v: 520, ease: "in-out"}]}]
    line.fx = fx(false, {anims: [sweep]})
    const b = E.bar("Composición con fotogramas", {placement: "free", anchor: "bottom", y: -14, width: 640, height: 40, appearance: look("#151017", .95, "#ff9bbf", 12),
        children: [box("end", [m("clock")])],
        layers: [E.layer("background"), E.layer("content")].concat(bits, [line])})
    const intro = anim("slide", {name: "Entrada", autoplay: "load", duration: 600})
    b.fx = fx(true, {anims: [intro]})
    return [b]
}

const list = [
    {id: "fx-media", name: "Demostración · Isla multimedia", build: mediaIsland},
    {id: "fx-notify", name: "Demostración · Isla de notificaciones", build: notificationIsland},
    {id: "fx-dock", name: "Demostración · Dock con ampliación", build: appleDock},
    {id: "fx-smart", name: "Demostración · Barra con ocultación inteligente", build: smartHide},
    {id: "fx-side", name: "Demostración · Lateral por proximidad", build: sideProximity},
    {id: "fx-capsules", name: "Demostración · Cápsulas comunicadas", build: capsules},
    {id: "fx-audio", name: "Demostración · Reactiva al audio", build: audioReactive},
    {id: "fx-geometric", name: "Demostración · Transiciones geométricas", build: geometric},
    {id: "fx-app", name: "Demostración · Estado según la aplicación", build: appState},
    {id: "fx-keyframes", name: "Demostración · Composición con fotogramas clave", build: keyframes}
]
function profiles() { return list.map(d => ({id: d.id, name: d.name, bars: E.normalizeBars(d.build())})) }
