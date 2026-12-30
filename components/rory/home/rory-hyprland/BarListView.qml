pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.SystemTray
import "BarGraphics.js" as G
import "BarModules.js" as M

// Rory Bar Studio · fase 3 · lista de un módulo: espacios de trabajo,
// aplicaciones (fijadas y abiertas: base del dock), bandeja o ventanas.
// Datos de Hyprland, DesktopEntries y SystemTray (los mismos objetos que usa
// el resto del escritorio; nada se consulta dos veces). Cada estado (activo,
// ocupado, vacío, urgente, puntero encima) tiene su aspecto.
//   espacios  : clic = ir a él · rueda = siguiente/anterior
//   apps      : clic = activar (o abrir si no está abierta; repetir = siguiente ventana)
//               clic central = abrir otra · clic derecho = fijar/quitar · arrastrar = reordenar fijadas
//   bandeja   : clic = activar · derecho = su menú · central = acción secundaria · rueda
//   ventanas  : clic = activar esa ventana
Item {
    id: lv
    required property var spec
    required property var view
    property var colors: G.palette()
    // Fase 4: ampliación tipo dock (fx.magnify del elemento lista).
    property var magnify: null
    readonly property bool magOn: !!magnify && magnify.enabled && !!view.host.fxEngine
    HoverHandler { id: listHover; enabled: lv.magOn }
    readonly property BarFxMagnify mag: BarFxMagnify {
        engine: lv.view.host.fxEngine ?? null
        cfg: lv.magOn ? lv.magnify : null
        pointer: lv.magOn && listHover.hovered ? (lv.vertical ? listHover.point.position.y - grid.y : listHover.point.position.x - grid.x) : null
        centers: lv.magOn ? lv.cellCenters : []
        sizes: lv.magOn ? lv.cellSizes : []
    }
    property var cellCenters: []
    property var cellSizes: []
    function measure() {
        if (!magOn) return
        const c = [], z = []
        for (let i = 0; i < grid.children.length; i++) {
            const it = grid.children[i]
            if (it.it === undefined) continue
            c.push(vertical ? it.y + it.height / 2 : it.x + it.width / 2)
            z.push(vertical ? it.height : it.width)
        }
        cellCenters = c; cellSizes = z
    }
    onMagOnChanged: Qt.callLater(measure)
    // Crece hacia fuera de la barra (abajo → arriba).
    readonly property string edge: view.host.bar && view.host.bar.placement === "edge" ? view.host.bar.edge : "bottom"
    readonly property var l: spec.list
    readonly property bool vertical: l.direction === "column"
    readonly property var monitor: view.host.monitor ?? null
    function desktop(id) {
        if (!id) return null
        const clean = String(id).replace(/\.desktop$/i, "")
        return DesktopEntries.byId(clean) ?? DesktopEntries.heuristicLookup(clean)
    }
    function iconOf(name) {
        if (!name) return ""
        if (name.startsWith("/")) return "file://" + name
        return Quickshell.iconPath(name, true) || ""
    }
    function custom(key) { return l.custom.find(c => c.key === String(key)) ?? null }
    function appOf(t) { return t.wayland?.appId || t.lastIpcObject?.class || t.lastIpcObject?.initialClass || "?" }
    function sameApp(a, b) {
        const x = String(a).toLowerCase().replace(/\.desktop$/, ""), y = String(b).toLowerCase().replace(/\.desktop$/, "")
        if (x === y) return true
        const d = desktop(b)
        return !!d && String(d.id).toLowerCase().replace(/\.desktop$/, "") === x
    }

    // ------------------------------------------------------------ modelo
    readonly property var items: {
        if (l.source === "workspaces") {
            const list = Hyprland.workspaces.values.filter(w => w.id > 0 && (!l.thisMonitor || !lv.monitor || w.monitor === lv.monitor)).sort((a, b) => a.id - b.id)
            const out = []
            const ids = list.map(w => w.id)
            const last = Math.max(l.minCount, ids.length ? ids[ids.length - 1] : 0)
            for (let n = 1; n <= last; n++) {
                const w = list.find(x => x.id === n)
                if (!w && n > l.minCount) continue
                const occupied = !!w && w.toplevels.values.length > 0
                if (!l.showEmpty && !occupied && !(w && w.active)) continue
                out.push({kind: "ws", key: String(n), label: w ? (w.name || String(n)) : String(n), number: n, ws: w ?? null,
                    state: w && (w.active || w.focused) ? "active" : w && w.urgent ? "urgent" : occupied ? "occupied" : "empty", count: w ? w.toplevels.values.length : 0})
            }
            for (const w of list) if (w.id > last) out.push({kind: "ws", key: String(w.id), label: w.name || String(w.id), number: w.id, ws: w, state: w.active ? "active" : "occupied", count: w.toplevels.values.length})
            return out
        }
        if (l.source === "apps" || l.source === "windows") {
            const tops = Hyprland.toplevels.values
            if (l.source === "windows") return tops.map(t => ({kind: "win", key: t.address, label: t.title || lv.appOf(t), app: lv.appOf(t), windows: [t],
                state: t.activated ? "active" : t.urgent ? "urgent" : "occupied", count: 1}))
            const out = []
            const used = []
            if (l.show !== "open") for (const id of l.pinned) {
                const wins = tops.filter(t => lv.sameApp(id, lv.appOf(t)))
                wins.forEach(t => used.push(t))
                if (l.show === "both" || l.show === "pinned") out.push({kind: "app", key: id, label: lv.desktop(id)?.name ?? id, app: id, pinned: true, windows: wins,
                    state: wins.some(t => t.activated) ? "active" : wins.some(t => t.urgent) ? "urgent" : wins.length ? "occupied" : "empty", count: wins.length})
            }
            if (l.show !== "pinned") {
                const rest = tops.filter(t => used.indexOf(t) < 0)
                const groups = []
                for (const t of rest) {
                    const app = lv.appOf(t)
                    const g = l.group ? groups.find(x => x.app === app) : null
                    if (g) g.windows.push(t); else groups.push({app: app, windows: [t]})
                }
                if (groups.length && out.length && l.separator) out.push({kind: "sep", key: "sep", label: "", state: "normal", count: 0})
                for (const g of groups) out.push({kind: "app", key: g.app + (l.group ? "" : ":" + g.windows[0].address), label: lv.desktop(g.app)?.name ?? g.app, app: g.app, pinned: false, windows: g.windows,
                    state: g.windows.some(t => t.activated) ? "active" : g.windows.some(t => t.urgent) ? "urgent" : "occupied", count: g.windows.length})
            }
            return out
        }
        if (l.source === "tray") return SystemTray.items.values.map(t => ({kind: "tray", key: t.id || t.title, label: t.tooltipTitle || t.title, tray: t, state: "normal", count: 0}))
        return []
    }
    // Aspecto de un estado sobre el normal (color/relleno/contorno vacíos = heredan).
    function look(state, hovered) {
        const n = l.looks.normal, s = l.looks[state] ?? n
        const out = Object.assign({}, n, s)
        for (const k of ["color", "fill", "stroke"]) if (!s[k]) out[k] = n[k]
        if (hovered && l.actions.left) { const h = l.looks.hover; for (const k in h) if (k === "color" || k === "fill" || k === "stroke" ? h[k] : h[k] !== M.listLook()[k]) out[k] = h[k] }
        return out
    }

    // ------------------------------------------------------------ acciones
    function goWorkspace(it) {
        if (it.ws) it.ws.activate()
        else Hyprland.dispatch("hl.dsp.focus({ workspace = " + it.number + " })")
    }
    function stepWorkspace(delta) {
        const ws = items.filter(i => i.kind === "ws")
        const i = ws.findIndex(x => x.state === "active")
        const next = ws[Math.max(0, Math.min(ws.length - 1, i + delta))]
        if (next && next.state !== "active") goWorkspace(next)
    }
    function focus(t) {
        if (t.wayland) t.wayland.activate()
        else if (/^(?:0x)?[0-9a-f]+$/i.test(t.address)) Hyprland.dispatch("hl.dsp.focus({ window = \"address:" + (t.address.startsWith("0x") ? t.address : "0x" + t.address) + "\" })")
    }
    function activateApp(it) {
        if (it.windows.length) {
            const i = it.windows.findIndex(t => t.activated)
            focus(it.windows[(i + 1) % it.windows.length])
        } else launch(it.app)
    }
    function launch(id) { const d = desktop(id); if (d) d.execute() }
    function togglePin(it) {
        const store = view.host.store, barId = view.host.barId
        if (!store || !store.setPathIn || !barId) return
        const id = desktop(it.app)?.id ?? it.app
        const clean = String(id).replace(/\.desktop$/i, "")
        const next = l.pinned.indexOf(clean) >= 0 || l.pinned.indexOf(it.key) >= 0 ? l.pinned.filter(p => p !== clean && p !== it.key) : l.pinned.concat([clean])
        if (/^[A-Za-z0-9._+-]{1,120}$/.test(clean)) store.setPathIn(barId, spec.id, "list.pinned", next)
    }
    function movePinned(from, to) {
        const store = view.host.store, barId = view.host.barId
        if (!store || !store.setPathIn || from === to || from < 0 || to < 0) return
        const next = l.pinned.slice()
        const [x] = next.splice(from, 1); next.splice(Math.min(to, next.length), 0, x)
        store.setPathIn(barId, spec.id, "list.pinned", next)
    }
    function trayMenu(it, item) {
        if (!it.tray.hasMenu) return
        const at = item.mapToItem(null, 0, item.height)
        it.tray.display(view.host, Math.round(at.x), Math.round(at.y))
    }
    WheelHandler {
        enabled: lv.l.actions.wheel && lv.l.source === "workspaces"
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onWheel: event => lv.stepWorkspace((event.angleDelta.y || event.angleDelta.x) > 0 ? -1 : 1)
    }

    // ------------------------------------------------------------ dibujo
    Grid {
        id: grid
        columns: lv.vertical ? 1 : 999
        spacing: lv.l.spacing
        verticalItemAlignment: Grid.AlignVCenter
        horizontalItemAlignment: Grid.AlignHCenter
        x: lv.vertical ? (lv.width - implicitWidth) / 2 : 0
        y: lv.vertical ? 0 : (lv.height - implicitHeight) / 2
        onImplicitWidthChanged: Qt.callLater(lv.measure)
        onImplicitHeightChanged: Qt.callLater(lv.measure)
        Repeater {
            model: lv.items
            delegate: Item {
                id: cell
                required property var modelData
                required property int index
                readonly property var it: modelData
                readonly property bool sep: it.kind === "sep"
                readonly property var lk: lv.look(it.state, hit.containsMouse)
                readonly property real magScale: lv.magOn ? lv.mag.at(lv.mag.scale, index, 1) : 1
                readonly property real magShift: lv.magOn ? lv.mag.at(lv.mag.shift, index, 0) : 0
                readonly property real magLift: lv.magOn ? lv.mag.at(lv.mag.lift, index, 0) : 0
                readonly property real base: lv.l.size
                readonly property real cw: sep ? (lv.vertical ? base : 1) : lk.width > 0 ? lk.width : lv.l.style === "dot" ? base * .5 : lv.l.style === "name" || lv.l.style === "text" ? Math.max(base, label.implicitWidth + 10) : base
                readonly property real ch: sep ? (lv.vertical ? 1 : base * .7) : lk.height > 0 ? lk.height : lv.l.style === "dot" ? base * .5 : base
                implicitWidth: lv.l.style === "bar" || lv.l.style === "dot" ? cw : Math.max(cw, cw * lk.scale)
                implicitHeight: Math.max(ch, ch * lk.scale)
                opacity: lk.opacity
                Rectangle {   // separador
                    visible: cell.sep
                    anchors.centerIn: parent
                    width: cell.cw; height: cell.ch
                    color: G.hex("@border", lv.colors)
                }
                Item {
                    id: face
                    visible: !cell.sep
                    anchors.centerIn: parent
                    anchors.horizontalCenterOffset: (hit.drag.active && !lv.vertical ? ghost.x : 0) + (lv.vertical ? (lv.edge === "right" ? -cell.magLift : cell.magLift) : cell.magShift)
                    anchors.verticalCenterOffset: (hit.drag.active && lv.vertical ? ghost.y : 0) + (lv.vertical ? cell.magShift : (lv.edge === "top" ? cell.magLift : -cell.magLift))
                    z: hit.drag.active ? 5 : cell.magScale > 1.01 ? 2 : 0
                    width: cell.cw; height: cell.ch
                    scale: cell.lk.scale * cell.magScale
                    transformOrigin: cell.magScale === 1 ? Item.Center : lv.vertical ? (lv.edge === "right" ? Item.Right : Item.Left) : (lv.edge === "top" ? Item.Top : Item.Bottom)
                    readonly property string ink: cell.lk.color ? G.hex(cell.lk.color, lv.colors) : G.hex("@icon", lv.colors)
                    readonly property bool round: ["dot", "circle"].indexOf(lv.l.style) >= 0
                    Rectangle {   // fondo / forma del estado
                        anchors.fill: parent
                        visible: !!cell.lk.fill || cell.lk.strokeWidth > 0 || ["dot", "circle", "bar"].indexOf(lv.l.style) >= 0
                        rotation: lv.l.style === "diamond" ? 45 : 0
                        scale: lv.l.style === "diamond" ? .72 : 1
                        radius: face.round ? width / 2 : lv.l.style === "bar" ? height / 2 : cell.lk.radius
                        color: cell.lk.fill ? G.rgba(cell.lk.fill, cell.lk.fillOpacity, lv.colors) : ["dot", "circle", "bar"].indexOf(lv.l.style) >= 0 ? face.ink : "transparent"
                        border.width: cell.lk.strokeWidth
                        border.color: cell.lk.stroke ? G.hex(cell.lk.stroke, lv.colors) : "transparent"
                    }
                    Rectangle {   // rombo sin relleno: dibujado con el color del estado
                        anchors.fill: parent
                        visible: lv.l.style === "diamond" && !cell.lk.fill
                        rotation: 45; scale: .72
                        color: face.ink
                        border.width: cell.lk.strokeWidth
                        border.color: cell.lk.stroke ? G.hex(cell.lk.stroke, lv.colors) : "transparent"
                    }
                    readonly property var cust: cell.it.kind === "ws" ? lv.custom(cell.it.key) : cell.it.kind === "app" ? lv.custom(cell.it.app) : null
                    Text {
                        id: label
                        anchors.centerIn: parent
                        visible: ["number", "name", "text"].indexOf(lv.l.style) >= 0 || (lv.l.style === "icon" && cell.it.kind === "ws" && !icon.visible) || (lv.l.style === "image" && !pic.visible && cell.it.kind === "ws")
                        text: lv.l.style === "number" ? (cell.it.kind === "ws" ? String(cell.it.number) : String(cell.index + 1))
                            : lv.l.style === "text" ? (face.cust && face.cust.text ? face.cust.text : cell.it.label)
                            : lv.l.style === "icon" ? (face.cust && face.cust.glyph ? face.cust.glyph : String(cell.it.number ?? ""))
                            : (face.cust && face.cust.text ? face.cust.text : cell.it.label)
                        color: face.ink
                        font.family: lv.l.font.family
                        font.pixelSize: lv.l.font.size
                        font.weight: lv.l.font.weight
                        elide: Text.ElideRight
                    }
                    Image {   // icono de la aplicación o de la bandeja
                        id: icon
                        anchors.fill: parent
                        anchors.margins: Math.max(0, parent.width * .08)
                        visible: lv.l.style === "icon" && cell.it.kind !== "ws" && status === Image.Ready
                        source: cell.it.kind === "tray" ? cell.it.tray.icon
                            : (cell.it.kind === "app" || cell.it.kind === "win") ? lv.iconOf(lv.desktop(cell.it.app)?.icon || cell.it.app) : ""
                        sourceSize.width: Math.ceil(width * 2); sourceSize.height: Math.ceil(height * 2)
                        fillMode: Image.PreserveAspectFit; asynchronous: true; smooth: true
                    }
                    Text {   // sin icono: iniciales
                        anchors.centerIn: parent
                        visible: lv.l.style === "icon" && cell.it.kind !== "ws" && !icon.visible
                        text: String(cell.it.app || cell.it.label || "?").replace(/^.*\./, "").slice(0, 2).toUpperCase()
                        color: face.ink; font.pixelSize: Math.max(7, cell.ch * .38); font.bold: true
                    }
                    BarImage {   // imagen propia (por espacio o aplicación)
                        id: pic
                        anchors.fill: parent
                        visible: lv.l.style === "image" && !!face.cust && face.cust.resource !== ""
                        source: visible ? lv.view.layerHost.resolveSource(face.cust.resource) : ""
                        fit: "contain"
                        playing: lv.view.host.visible
                    }
                }
                Rectangle {   // indicador de aplicación abierta (punto o barra)
                    visible: cell.it.kind === "app" && cell.it.windows.length > 0 && lv.l.indicator !== "none"
                    readonly property bool bar: lv.l.indicator === "bar"
                    width: bar ? (cell.it.state === "active" ? cell.cw * .55 : cell.cw * .3) : 4; height: bar ? 2.5 : 4; radius: height / 2
                    color: cell.it.state === "active" ? G.hex("@accent", lv.colors) === G.hex("@background", lv.colors) ? "#ffffff" : G.hex(lv.l.looks.active.color || "@text", lv.colors) : G.hex("@icon", lv.colors)
                    x: lv.vertical ? -2 : (cell.width - width) / 2
                    y: lv.vertical ? (cell.height - height) / 2 : cell.height - height + 1
                }
                Rectangle {   // contador de ventanas
                    visible: lv.l.counter && cell.it.count > 1 && cell.it.kind === "app"
                    x: cell.width - width + 2; y: -2
                    width: Math.max(11, cnt.implicitWidth + 5); height: 11; radius: 5.5
                    color: G.hex("@accent", lv.colors)
                    Text { id: cnt; anchors.centerIn: parent; text: cell.it.count > 9 ? "9+" : cell.it.count; color: "#ffffff"; font.pixelSize: 8; font.bold: true }
                }
                MouseArea {
                    id: hit
                    anchors.fill: parent
                    enabled: !cell.sep
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                    // Reordenar las fijadas arrastrando (solo en el dock y si está permitido).
                    drag.target: cell.it.kind === "app" && cell.it.pinned && lv.l.actions.drag ? ghost : null
                    drag.axis: lv.vertical ? Drag.YAxis : Drag.XAxis
                    drag.threshold: 8
                    property bool dragged: false
                    onPressed: dragged = false
                    onPositionChanged: if (drag.active) dragged = true
                    onReleased: {
                        if (!dragged) return
                        const pos = mapToItem(grid, mouseX, mouseY)
                        let to = 0
                        for (let i = 0; i < grid.children.length; i++) {
                            const c = grid.children[i]
                            if (!c.it || c.it.kind !== "app" || !c.it.pinned) continue
                            if ((lv.vertical ? pos.y > c.y + c.height / 2 : pos.x > c.x + c.width / 2)) to = lv.l.pinned.indexOf(c.it.key) + (c === cell ? 0 : 1)
                        }
                        const from = lv.l.pinned.indexOf(cell.it.key)
                        lv.movePinned(from, Math.max(0, to > from ? to - 1 : to))
                        ghost.x = 0; ghost.y = 0
                    }
                    onClicked: mouse => {
                        if (dragged) return
                        const it = cell.it
                        if (mouse.button === Qt.LeftButton && lv.l.actions.left) {
                            if (it.kind === "ws") lv.goWorkspace(it)
                            else if (it.kind === "app") lv.activateApp(it)
                            else if (it.kind === "win") lv.focus(it.windows[0])
                            else if (it.kind === "tray") { if (it.tray.onlyMenu) lv.trayMenu(it, cell); else it.tray.activate() }
                        } else if (mouse.button === Qt.MiddleButton && lv.l.actions.middle) {
                            if (it.kind === "app") lv.launch(it.app)
                            else if (it.kind === "tray") it.tray.secondaryActivate()
                        } else if (mouse.button === Qt.RightButton && lv.l.actions.right) {
                            if (it.kind === "app") lv.togglePin(it)
                            else if (it.kind === "tray") lv.trayMenu(it, cell)
                        }
                    }
                    onWheel: wheel => {
                        if (cell.it.kind === "tray" && lv.l.actions.wheel) cell.it.tray.scroll(wheel.angleDelta.y || wheel.angleDelta.x, !wheel.angleDelta.y)
                        else wheel.accepted = false
                    }
                    Item { id: ghost }
                }
            }
        }
    }
}
