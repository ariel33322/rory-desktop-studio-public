pragma ComponentBehavior: Bound
import QtQuick
import "BarGraphics.js" as G
import "BarData.js" as D
import "BarModules.js" as M

// Rory Bar Studio · fase 5 · lista dinámica con plantilla visual.
// Cada elemento de la lista (red, dispositivo, aplicación, ventana,
// notificación…) se dibuja con la misma plantilla de elementos de la fase 3,
// cuyas variables {item.*} toman sus valores. Identificadores estables: al
// cambiar una red solo se actualiza su fila; ListView/GridView solo crean las
// filas visibles (listas largas sin coste). Filtrar, buscar, ordenar, agrupar,
// favoritos primero y cantidad visible.
Item {
    id: rep
    required property var el                   // BarElement
    readonly property var r: el.rs.repeat
    readonly property var view: el.view
    readonly property var host: view.host
    readonly property var hub: view.hub
    readonly property bool editing: !!host.editing
    readonly property string search: String(host.menuSearch ?? "").trim().toLowerCase()
    readonly property var raw: hub && hub.list ? hub.list(r.source) : []
    readonly property string status: hub && hub.listStatus ? hub.listStatus(r.source) : "ok"
    function groupOf(x) { return r.group === "app" ? (x.app || x.name || "") : r.group === "category" ? (x.category || "Otras") : r.group === "workspace" ? "Espacio " + (x.workspace || 0) : "" }
    // Lista final (sin copiar los objetos del servicio: «ref» viaja aparte).
    readonly property var items: {
        let list = raw.slice()
        if (r.filter.key) list = list.filter(x => D.test(r.filter, {item: Object.assign({status: "ok"}, x)}))
        if (r.search && search) list = list.filter(x => [x.name, x.detail, x.app, x.summary, x.body, x.title, x.artist, x.category].some(v => v && String(v).toLowerCase().indexOf(search) >= 0))
        const pins = r.pinned
        if (r.pinnedOnly && pins.length) list = list.filter(x => pins.indexOf(x.key || x.name) >= 0)
        const by = {name: (a, b) => String(a.name).localeCompare(String(b.name)), active: (a, b) => (b.active ? 1 : 0) - (a.active ? 1 : 0), signal: (a, b) => (b.signal || 0) - (a.signal || 0),
            time: () => 0, number: (a, b) => (a.number || 0) - (b.number || 0), workspace: (a, b) => (a.workspace || 0) - (b.workspace || 0), category: (a, b) => String(a.category).localeCompare(String(b.category))}
        if (r.sort !== "default" && by[r.sort]) list = list.map((x, i) => [x, i]).sort((a, b) => by[r.sort](a[0], b[0]) || a[1] - b[1]).map(p => p[0])
        if (r.reverse) list.reverse()
        if (pins.length && !r.pinnedOnly) list = list.filter(x => pins.indexOf(x.key || x.name) >= 0).concat(list.filter(x => pins.indexOf(x.key || x.name) < 0))
        if (r.group !== "none") list = list.map((x, i) => [x, i]).sort((a, b) => groupOf(a[0]).localeCompare(groupOf(b[0])) || a[1] - b[1]).map(p => p[0])
        if (r.max > 0) list = list.slice(0, r.max)
        return list
    }
    // Modelo por identificador: solo cambia la fila cuyo contenido cambió.
    property var byId: ({})
    readonly property ListModel model: ListModel {}
    onItemsChanged: sync()
    Component.onCompleted: sync()
    function plain(x, i) { const o = {}; for (const k in x) if (k !== "ref") o[k] = x[k]; o.index = i; o.status = "ok"; return o }
    function sync() {
        const m = model, next = {}, want = []
        items.forEach((x, i) => { const id = String(x.id); if (next[id]) return; next[id] = x; want.push(id) })
        byId = next
        const keys = []
        for (let i = 0; i < m.count; i++) keys.push(m.get(i).key)
        for (let i = keys.length - 1; i >= 0; i--) if (want.indexOf(keys[i]) < 0) { m.remove(i); keys.splice(i, 1) }
        for (let i = 0; i < want.length; i++) {
            const id = want[i], x = next[id], json = JSON.stringify(plain(x, i)), grp = groupOf(x)
            const j = keys.indexOf(id, i)
            if (j < 0) { m.insert(i, {key: id, json: json, grp: grp}); keys.splice(i, 0, id); continue }
            if (j !== i) { m.move(j, i, 1); keys.splice(i, 0, keys.splice(j, 1)[0]) }
            if (m.get(i).json !== json) m.setProperty(i, "json", json)
            if (m.get(i).grp !== grp) m.setProperty(i, "grp", grp)
        }
    }
    readonly property bool grid: r.direction === "grid"
    readonly property real itemW: r.itemWidth > 0 ? r.itemWidth : (r.direction === "row" ? r.itemHeight : width)
    readonly property real itemH: r.itemHeight

    // Anfitrión de las plantillas: el de la superficie sin registro de nodos ni
    // comportamientos (los ids de la plantilla se repiten en cada fila).
    readonly property QtObject proxyHost: QtObject {
        readonly property var colors: rep.host.colors
        readonly property bool visible: rep.host.visible
        readonly property var store: rep.host.store
        readonly property var hub: rep.hub
        readonly property var popupHost: rep.host
        readonly property bool simulating: !!rep.host.simulating
        readonly property var services: rep.host.services
        readonly property string barId: rep.host.barId
        readonly property bool editing: rep.editing
        readonly property var fxEngine: null
        readonly property var fxCfg: null
        readonly property var fxHot: null
        readonly property var resolveSource: rep.host.resolveSource
        readonly property var menuPage: rep.host.menuPage ?? ""
        readonly property var menuPages: rep.host.menuPages ?? []
        readonly property var menuSearch: rep.host.menuSearch ?? ""
        function fxPointer(t, id) {}
        function queueInput() { if (rep.host.queueInput) rep.host.queueInput() }
        function runAction(a, item, w) { if (rep.host.runAction) rep.host.runAction(a, item, w) }
        function setControl(target, v, item, ms) { return rep.host.setControl ? rep.host.setControl(target, v, item, ms) : "No disponible" }
        function triggerLeft(a) { if (rep.host.triggerLeft) rep.host.triggerLeft(a) }
    }
    BarKeyed { id: tplKeyed; values: rep.r.template }

    Component {
        id: rowDelegate
        Item {
            id: row
            required property string key
            required property string json
            required property int index
            width: rep.itemW; height: rep.itemH
            // Lo que espera BarElement de su «vista».
            readonly property var data_: JSON.parse(json)
            readonly property var source: rep.byId[key] ?? null
            readonly property var values: Object.assign({}, rep.view.values, {item: data_})
            readonly property var host: rep.proxyHost
            readonly property var hub: rep.hub
            readonly property var layerHost: rep.view.layerHost
            readonly property bool hovered: rowHover.hovered
            readonly property var fxHide: []
            HoverHandler { id: rowHover }
            function queueInput() { rep.proxyHost.queueInput() }
            // Acciones de la plantilla: las de lista (item:*) sobre ESTE elemento; el resto, como siempre.
            function run(action, it) {
                if (!action || rep.editing) return
                if (action.do.indexOf("item:") === 0) { if (rep.host.itemAction) rep.host.itemAction(action.do.slice(5), Object.assign({}, data_, {ref: source ? source.ref : null}), action.arg, rep.r.source); return }
                rep.proxyHost.runAction(action, it, null)
            }
            Repeater {
                model: tplKeyed.model
                delegate: BarElement { required property string json; required property int index; spec: JSON.parse(json); view: row; flowing: false; fxIndex: index }
            }
        }
    }
    ListView {
        id: list
        visible: !rep.grid
        anchors.fill: parent
        clip: true
        orientation: rep.r.direction === "row" ? ListView.Horizontal : ListView.Vertical
        spacing: rep.r.spacing
        model: rep.grid ? null : rep.model
        delegate: rowDelegate
        cacheBuffer: 120
        reuseItems: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: !rep.editing && contentHeight > height + 1
        section.property: rep.r.group !== "none" ? "grp" : ""
        section.delegate: Text {
            required property string section
            width: list.width; height: 22; verticalAlignment: Text.AlignBottom
            text: section; color: String(G.hex("@text", rep.el.colors)); opacity: .6; font.pixelSize: 11; font.weight: 600
        }
    }
    GridView {
        id: gridView
        visible: rep.grid
        anchors.fill: parent
        clip: true
        model: rep.grid ? rep.model : null
        delegate: rowDelegate
        cellWidth: rep.itemW + rep.r.spacing
        cellHeight: rep.itemH + rep.r.spacing
        cacheBuffer: 160
        reuseItems: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: !rep.editing && contentHeight > height + 1
    }
    // Lista vacía o servicio no disponible (nunca se inventan elementos).
    Text {
        visible: rep.model.count === 0
        anchors.centerIn: parent; width: parent.width - 16
        horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
        text: rep.status === "unavailable" ? "Servicio no disponible" : rep.status === "unsupported" ? "No compatible con este equipo" : rep.status === "disconnected" ? "Desactivado" : rep.r.empty
        color: String(G.hex(rep.r.emptyColor, rep.el.colors)); opacity: .65; font.pixelSize: 12
    }
}
