pragma ComponentBehavior: Bound
import QtQuick
import "BarEngine.js" as E
import "BarGraphics.js" as G
import "BarModules.js" as M

// Rory Bar Studio · fase 3 · un módulo de composición libre en una barra.
// Sus elementos se dibujan con el motor de la fase 2 (BarLayer, BarGraphic,
// BarImage, BarEffects) más iconos, indicadores, listas, Rory y visualizador.
// Los datos llegan del BarDataHub compartido: el módulo solo declara qué
// fuentes usa (acquire) y las suelta al desaparecer (release).
// Distribución: manual (cada elemento en su X/Y dentro de ancho × alto) o
// automática en fila/columna (X/Y desplazan el elemento desde su sitio).
Item {
    id: w
    required property var node
    required property var host                 // BarSurface (o la vista previa del editor)
    property string orientation: "horizontal"
    property var nodeFx: null                   // fase 4: estado visual del módulo (distribución, separación, capas ocultas)
    readonly property var fxHide: nodeFx ? nodeFx.hide : []
    readonly property var hub: host && host.hub ? host.hub : host && host.store ? host.store.dataHub : null
    readonly property var sources: M.sourcesOf(node)
    // Fijo durante toda la vida del módulo (las ediciones no lo cambian).
    property string holder: ""
    // Datos de todas sus fuentes (se reevalúa solo cuando cambia alguna de ellas).
    readonly property var values: {
        const o = {}
        if (!hub) return o
        for (const s of sources) o[s] = hub.sourceData(s)
        return o
    }
    readonly property bool hovered: hover.hovered
    readonly property var st: E.resolve(node, hovered ? "hover" : "normal")
    readonly property string layoutNow: nodeFx && ["row", "column", "manual"].indexOf(nodeFx.layout) >= 0 ? nodeFx.layout : node.layout
    readonly property bool manual: layoutNow === "manual"
    readonly property bool column: layoutNow === "column"
    readonly property real pad: node.padding
    readonly property bool interactive: M.hasActions(node.actions)
    // Para BarLayer (capas de la fase 2) dentro del módulo.
    readonly property QtObject layerHost: QtObject {
        readonly property var colors: w.host.colors
        readonly property bool visible: w.host.visible
        readonly property var store: w.host.store
        // Imágenes dinámicas (portada, icono de ventana): su URL tal cual.
        readonly property var resolveSource: ref => typeof ref === "string" && /^(?:file|https?|image):/.test(ref) ? ref : w.host.resolveSource(ref)
    }
    implicitWidth: manual ? node.width : Math.max(node.width, flow.implicitWidth + 2 * pad)
    implicitHeight: manual ? node.height : Math.max(node.height, flow.implicitHeight + 2 * pad)
    width: implicitWidth; height: implicitHeight
    // Fuentes que usa: se vuelven a declarar si una edición las cambia.
    readonly property string needKey: JSON.stringify([sources, M.needsSeconds(node), M.historyKeys(node)])
    onNeedKeyChanged: if (hub && done) hub.acquire(holder, sources, M.needsSeconds(node), M.historyKeys(node))
    property bool done: false
    Component.onCompleted: {
        holder = "w:" + node.id + ":" + Math.random().toString(36).slice(2)
        if (hub) hub.acquire(holder, sources, M.needsSeconds(node), M.historyKeys(node))
        done = true
    }
    BarKeyed { id: flowKeyed; values: w.manual ? [] : w.node.elements }
    BarKeyed { id: freeKeyed; values: w.manual ? w.node.elements : [] }
    Component.onDestruction: if (hub) hub.release(holder)

    HoverHandler { id: hover }
    Loader {   // fondo, contorno y efectos propios del módulo (ninguno por defecto)
        anchors.fill: parent
        active: G.paints(w.st) || w.st.effects.glow.enabled || w.st.effects.neon.enabled
        sourceComponent: BarGraphic { spec: w.st; colors: w.host.colors; resolveSource: w.host.resolveSource; playing: w.host.visible }
    }
    // Acciones del módulo entero (debajo de los elementos que tengan las suyas).
    BarActionArea {
        anchors.fill: parent
        actions: w.node.actions
        active: w.interactive
        onTriggered: (slot, action) => w.run(action, w)
        onPointerLeft: if (w.host && w.host.triggerLeft) w.host.triggerLeft(w.node.actions.hover)
    }
    function run(action, item) { if (host && host.runAction) host.runAction(action, item, node) }
    // Zonas que reciben el puntero (elementos con acciones y listas), en coordenadas de target.
    function hitRects(target) {
        const out = []
        const visit = list => { for (let i = 0; i < list.length; i++) { const c = list[i]; if (c && c.hitRect) { const r = c.hitRect(target); if (r) out.push(r) } } }
        visit(flow.children); visit(free.children)
        return out
    }
    function queueInput() { if (host && host.queueInput) host.queueInput() }

    // Fila o columna automática.
    Grid {
        id: flow
        visible: !w.manual
        x: w.pad + (w.node.align === "start" || w.column ? 0 : w.node.align === "end" ? w.width - 2 * w.pad - implicitWidth : (w.width - 2 * w.pad - implicitWidth) / 2)
        y: w.pad + (w.height - 2 * w.pad - implicitHeight) / 2
        columns: w.column ? 1 : 999
        spacing: w.nodeFx && w.nodeFx.spacing !== null && w.nodeFx.spacing !== undefined ? w.nodeFx.spacing : w.node.spacing
        verticalItemAlignment: w.node.align === "start" ? Grid.AlignTop : w.node.align === "end" ? Grid.AlignBottom : Grid.AlignVCenter
        horizontalItemAlignment: w.node.align === "start" ? Grid.AlignLeft : w.node.align === "end" ? Grid.AlignRight : Grid.AlignHCenter
        Repeater {
            model: flowKeyed.model
            delegate: BarElement { required property string json; required property int index; spec: JSON.parse(json); view: w; flowing: true; fxParent: w.node.id; fxIndex: index }
        }
    }
    // Distribución manual.
    Item {
        id: free
        visible: w.manual
        anchors.fill: parent
        Repeater {
            model: freeKeyed.model
            delegate: BarElement { required property string json; required property int index; spec: JSON.parse(json); view: w; flowing: false; fxParent: w.node.id; fxIndex: index }
        }
    }
}
