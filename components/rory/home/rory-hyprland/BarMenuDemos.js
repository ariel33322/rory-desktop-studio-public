.pragma library
.import "BarEngine.js" as E
.import "BarModules.js" as M
.import "BarMenu.js" as Menu

// Rory Bar Studio · fase 5 · doce menús de demostración. Se instalan en la
// biblioteca de menús como PLANTILLAS: no crean menús, no se asignan a ninguna
// barra y no se activan solos. Estética geométrica (formas, líneas, contornos);
// sin flores, hojas ni ornamentación asiática.

function look(fill, op, border, bw, radius) { return E.simpleLook(fill, op, border || "#000000", bw || 0, radius === undefined ? 14 : radius, 1) }
function box(name, children, extra) { return E.container("start", Object.assign({name: name, orientation: "vertical", align: "start", spacing: 8, padding: 0, children: children}, extra || {})) }
function row(name, children, extra) { return E.container("start", Object.assign({name: name, orientation: "horizontal", align: "center", spacing: 8, padding: 0, children: children}, extra || {})) }
function grp(name, children, extra) { return E.group(children, Object.assign({name: name}, extra || {})) }
function mk(id, fn) { const w = M.make(id); if (fn) fn(w, w.elements[0]); return w }
function card(w, fill, op, radius) { w.appearance = look(fill || "#2a1d25", op === undefined ? .85 : op, "#000000", 0, radius === undefined ? 14 : radius); w.padding = 10; return w }
function menu(name, category, description, children, extra, menuExtra) {
    const m = E.menuDoc(name, Object.assign({children: children}, extra || {}))
    m.menu.category = category; m.menu.description = description
    Object.assign(m.menu, menuExtra || {})
    return m
}
function ctlLook(e, l) { Object.assign(e.control.look, l); return e }
function text(t, size, extra) { const e = M.T(t, size, extra); return e }

// 1 · Centro de control al estilo de un escritorio clásico (mosaicos + deslizadores).
function controlClassic() {
    const tile = (id, name) => card(mk(id, (w, e) => { e.width = 150; e.height = 34 }), "#33242d", .9, 12)
    const sl = (id, icon) => card(mk(id, (w, e) => { e.width = 300; e.control.icon = icon; e.control.showValue = true }), "#33242d", .9, 12)
    return menu("Centro de control clásico", "control", "Mosaicos de Wi-Fi y Bluetooth, brillo, volumen y reproducción.", [
        box("Conectividad", [grp("Mosaicos", [tile("ctl-wifi"), tile("ctl-bluetooth")], {orientation: "horizontal", spacing: 8})], {arrange: Object.assign(Menu.arrangeDefaults(), {mode: "line"})}),
        box("Deslizadores", [sl("ctl-brightness-v", "sun"), sl("ctl-volume", "volume-2")].map(w => { const e = w.elements[0]; e.control.orientation = "horizontal"; e.width = 300; e.height = 28; e.control.look.thickness = 6; e.control.look.thumbSize = 16; e.control.look.radius = 8; return w })),
        box("Multimedia", [card(mk("media-player"), "#33242d", .9, 12)])
    ], {width: 340, height: 300, appearance: look("#1e161b", .96, "#5d4352", 1, 18)}, {open: Object.assign(Menu.menuDefaults().open, {place: "below", align: "end"})})
}
// 2 · Centro de control de teléfono: deslizadores verticales anchos y botones redondos.
function controlPhone() {
    const round = (id, icon) => { const w = mk("ctl-button"); const e = w.elements[0]; e.width = 56; e.height = 56; e.control.icon = icon; e.control.label = ""; ctlLook(e, {radius: 28, iconSize: 22, inactiveFill: "#3a2a33", activeFill: "#e94978"})
        if (id) { e.control.target = id; e.control.value = id } return w }
    const vs = (target, icon) => mk("ctl-brightness-v", (w, e) => { e.control.target = target; e.control.value = target; e.control.icon = icon; e.width = 72; e.height = 170; ctlLook(e, {thickness: 72, radius: 22, thumbSize: 0, track: "#3a2a33", trackOpacity: 1, fill: "#f2f2f2", thumb: "#1e161b"}) })
    return menu("Centro de control vertical", "control", "Deslizadores verticales de brillo y volumen y botones redondos.", [
        row("Superior", [grp("Botones", [round("wifi.enabled", "wifi-3"), round("bluetooth.enabled", "bluetooth"), round("audio.muted", "volume-muted"), round("", "moon")], {orientation: "horizontal", spacing: 10})]),
        row("Deslizadores", [vs("brightness.percent", "sun"), vs("audio.volume", "volume-2"), card(mk("media-player"), "#2b2027", .9, 22)], {align: "start", spacing: 12})
    ], {width: 360, height: 300, appearance: look("#141014", .92, "#000000", 0, 28)})
}
// 3 · Geométrico negro, blanco y carmesí: esquinas rectas, cortes en diagonal, contornos finos.
function controlGeometric() {
    const a = look("#0b0b0b", .97, "#e3173e", 2, 0)
    a.shape.corners = [0, 22, 0, 22]
    const sw = id => mk(id, (w, e) => { e.width = 280; ctlLook(e, {fill: "#e3173e", track: "#ffffff", trackOpacity: .3, text: "#ffffff", radius: 0}) })
    const sl = (id, icon) => mk(id, (w, e) => { e.width = 280; e.control.icon = icon; ctlLook(e, {fill: "#ffffff", track: "#e3173e", trackOpacity: .6, thumb: "#e3173e", thumbSize: 12, radius: 0, text: "#ffffff"}) })
    const title = mk("label", (w, e) => { e.text.text = "CONTROL"; e.text.size = 12; e.text.spacing = 4; e.appearance.fill.color = "#e3173e" })
    const prof = mk("ctl-profiles", (w, e) => { e.width = 280; ctlLook(e, {radius: 0, activeFill: "#e3173e", inactiveFill: "#000000", text: "#ffffff", textSize: 11}) })
    return menu("Control geométrico carmesí", "control", "Negro, blanco y carmesí con esquinas rectas y cortes diagonales.", [
        box("Encabezado", [title]), box("Interruptores", [sw("ctl-wifi"), sw("ctl-bluetooth")]),
        box("Deslizadores", [sl("ctl-volume", "volume-2"), (() => { const w = sl("ctl-volume", "sun"); w.elements[0].control.target = "brightness.percent"; w.elements[0].control.value = "brightness.percent"; return w })()]),
        box("Energía", [prof])
    ], {width: 320, height: 320, padding: 18, appearance: a})
}
// 4 · Wi-Fi y Bluetooth en un solo panel.
function connectivity() {
    const head = (id) => mk(id, (w, e) => { e.width = 260 })
    return menu("Wi-Fi y Bluetooth", "connectivity", "Interruptores y listas de redes y dispositivos (conectar las guardadas).", [
        box("Wi-Fi", [head("ctl-wifi"), mk("dyn-wifi")]),
        box("Separador", [mk("ctl-separator")]),
        box("Bluetooth", [head("ctl-bluetooth"), mk("dyn-bluetooth")])
    ], {width: 290, height: 460, appearance: look("#1d151a", .97, "#6b4a5b", 1, 16)}, {size: {mode: "content", maxWidth: 0, maxHeight: 520}})
}
// 5 · Reproductor avanzado.
function mediaAdvanced() {
    const cover = M.element("image", {name: "Portada", x: 0, y: 0, width: 96, height: 96}); cover.bind.image = "media.art"; cover.image.fit = "cover"; cover.appearance.shape.corners = [12, 12, 12, 12]
    const t = text("{media.title}", 15, {name: "Título", x: 108, y: 8, width: 190, height: 24}); t.bind.text.maxLength = 30; t.bind.text.autoWidth = false; t.bind.text.fallback = "Nada sonando"
    const ar = text("{media.artist}", 12, {name: "Artista", x: 108, y: 34, width: 190, height: 20}); ar.opacity = .7; ar.bind.text.autoWidth = false
    const al = text("{media.album}", 11, {name: "Álbum", x: 108, y: 54, width: 190, height: 18}); al.opacity = .5; al.bind.text.autoWidth = false
    const info = M.W("Pista", [cover, t, ar, al], {layout: "manual", width: 300, height: 96})
    const prog = mk("ctl-progress", (w, e) => { e.width = 300 })
    const times = M.W("Tiempos", [text("{media.positionText}", 11), M.element("shape", {name: "Hueco", width: 220, height: 2, opacity: 0}), text("{media.lengthText}", 11)], {spacing: 8})
    const btn = (icon, act, size) => { const w = mk("ctl-button"); const e = w.elements[0]; e.width = size; e.height = size; e.control.icon = icon; e.control.label = ""; e.actions = M.acts({left: act}); ctlLook(e, {radius: size / 2, iconSize: size * .42}); return w }
    const play = btn("play", "media:toggle", 52); play.elements[0].control.target = "media.playing"; play.elements[0].control.value = "media.playing"
    return menu("Reproductor avanzado", "audio", "Portada, título, artista, álbum, progreso, controles y selección de reproductor.", [
        box("Pista", [info]), box("Progreso", [prog, times], {spacing: 2}),
        row("Controles", [btn("previous", "media:prev", 40), play, btn("next", "media:next", 40)], {spacing: 18}),
        box("Reproductores", [mk("dyn-players")])
    ], {width: 330, height: 360, appearance: look("#191216", .97, "#4b3542", 1, 20)})
}
// 6 · Audio con control circular.
function audioKnob() {
    return menu("Audio con control circular", "audio", "Volumen en un arco, salida, micrófono y volumen por aplicación.", [
        row("Volumen", [mk("ctl-knob", (w, e) => { e.width = 130; e.height = 130; e.control.icon = "volume-2" }), grp("Silencios", [mk("ctl-check"), (() => { const w = mk("ctl-check"); const e = w.elements[0]; e.control.label = "Silenciar micrófono"; e.control.value = "mic.muted"; e.control.target = "mic.muted"; return w })()], {orientation: "vertical"})]),
        box("Salida", [mk("ctl-output", (w, e) => { e.width = 280 })]),
        box("Micrófono", [mk("ctl-volume", (w, e) => { e.width = 280; e.control.icon = "mic"; e.control.value = "mic.volume"; e.control.target = "mic.volume" })]),
        box("Aplicaciones", [mk("dyn-streams")])
    ], {width: 310, height: 440, appearance: look("#1c1419", .97, "#6b4a5b", 1, 18)})
}
// 7 · Calendario minimalista.
function calendarMinimal() {
    const clock = mk("clock", w => { for (const e of w.elements) if (e.kind === "text") { e.text.size = 30; e.text.weight = 300 } })
    const date = mk("date")
    const cal = mk("dyn-calendar", (w, e) => { e.calendar.shape = "rounded"; e.calendar.looks.today.fill = "#ffffff"; e.calendar.looks.today.color = "#111111"; e.calendar.looks.weekend.color = "" })
    return menu("Calendario minimalista", "time", "Hora, fecha y mes navegable (sin eventos).", [box("Hora", [clock, date], {align: "center", spacing: 0}), box("Mes", [cal])],
        {width: 290, height: 380, appearance: look("#101010", .94, "#2a2a2a", 1, 16)})
}
// 8 · Centro de notificaciones con tarjetas propias.
function notificationsCenter() {
    const head = M.W("Encabezado", [text("Notificaciones", 15), M.element("shape", {name: "Hueco", width: 90, height: 2, opacity: 0}), text("{notifications.count}", 13)], {spacing: 8})
    const clear = mk("ctl-button", (w, e) => { e.control.label = "Limpiar todo"; e.control.icon = "close"; e.width = 130; e.height = 28; e.actions = M.acts({left: "notifications:clear"}) })
    return menu("Centro de notificaciones", "notifications", "Contador, tarjetas con acciones anunciadas, cierre individual y limpiar.", [
        row("Encabezado", [head, clear], {align: "center"}), box("Tarjetas", [mk("dyn-notifications")])
    ], {width: 340, height: 420, appearance: look("#1a1317", .97, "#5d4352", 1, 18)}, {open: Object.assign(Menu.menuDefaults().open, {place: "below", align: "end"})})
}
// 9 · Lanzador en cuadrícula.
function launcherGrid() {
    return menu("Lanzador en cuadrícula", "desktop", "Búsqueda y aplicaciones instaladas en cuadrícula; se cierra al abrir una.", [
        box("Búsqueda", [mk("ctl-search", (w, e) => { e.width = 330 })]), box("Aplicaciones", [mk("dyn-apps")])
    ], {width: 360, height: 340, appearance: look("#181216", .96, "#5d4352", 1, 22)}, {close: Object.assign(Menu.menuDefaults().close, {afterAction: true})})
}
// 10 · Menú lateral con páginas (pestañas).
function sidePages() {
    const m = menu("Menú lateral con páginas", "system", "Tres páginas con pestañas: sistema, conectividad y Rory.", [], {width: 300, height: 380, appearance: look("#1b1418", .97, "#6b4a5b", 1, 16)},
        {open: Object.assign(Menu.menuDefaults().open, {place: "right", align: "start"}), pages: [{id: "sistema", name: "Sistema"}, {id: "red", name: "Red"}, {id: "rory", name: "Rory"}], start: "sistema",
         anim: Object.assign(Menu.menuDefaults().anim, {preset: "drop"})})
    const tabs = box("Pestañas", [mk("ctl-tabs", (w, e) => { e.width = 270 })])
    const sys = box("Sistema", [mk("cpu-graph"), mk("ram"), mk("temps"), mk("storage"), mk("uptime")], {page: "sistema"})
    const net = box("Red", [mk("ctl-wifi", (w, e) => { e.width = 260 }), mk("dyn-wifi"), mk("net-speed")], {page: "red"})
    const rory = box("Rory", [mk("rory-emotion"), mk("rory-unread"), mk("rory-chat"), mk("studio")], {page: "rory"})
    m.children = [tabs, sys, net, rory]
    return m
}
// 11 · Sesión minimalista (las confirmaciones originales se conservan).
function sessionMinimal() {
    const b = (icon, label, act) => mk("ctl-button", (w, e) => { e.control.icon = icon; e.control.label = label; e.width = 200; e.height = 34; e.actions = M.acts({left: act}); ctlLook(e, {align: "start", radius: 8}) })
    return menu("Sesión minimalista", "session", "Bloquear, suspender, cerrar sesión, reiniciar y apagar, siempre con confirmación.", [
        box("Acciones", [b("lock", "Bloquear", "session:lock"), b("moon", "Suspender", "session:suspend"), b("logout", "Cerrar sesión", "session:logout"), b("reboot", "Reiniciar", "session:reboot"), b("power", "Apagar", "session:poweroff")], {spacing: 4})
    ], {width: 230, height: 220, appearance: look("#141014", .96, "#3a2a33", 1, 12)})
}
// 12 · Menú que surge de una cápsula (transición tipo Dynamic Island).
function islandEmerge() {
    const media = card(mk("media-player"), "#000000", 0, 0)
    const clock = mk("clock-date")
    return menu("Surge de la isla dinámica", "control", "Se abre desde la cápsula que lo abre: crece en ancho, alto y radio; el contenido aparece después.", [
        row("Superior", [clock, mk("battery-capsule")], {align: "center", spacing: 16}), box("Multimedia", [media]), box("Controles", [mk("ctl-volume", (w, e) => { e.width = 300 })])
    ], {width: 340, height: 220, appearance: look("#000000", 1, "#000000", 0, 30)},
        {open: Object.assign(Menu.menuDefaults().open, {place: "module-center", gap: 0}), anim: Object.assign(Menu.menuDefaults().anim, {preset: "island", duration: 320})})
}

function demos() {
    return [controlClassic(), controlPhone(), controlGeometric(), connectivity(), mediaAdvanced(), audioKnob(), calendarMinimal(),
        notificationsCenter(), launcherGrid(), sidePages(), sessionMinimal(), islandEmerge()].map(m => ({name: m.name, menu: m}))
}
