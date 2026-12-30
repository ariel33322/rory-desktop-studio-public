.pragma library
// Rory Bar Studio · reconocimiento del dock.
// El dock no es un componente aparte: es una barra modular que contiene el módulo
// «Dock de aplicaciones» (plantilla "dock", lista de aplicaciones) o que se creó
// como dock (plantilla de barra «Dock»: lanzador + ventanas abiertas). Aquí solo
// se reconoce; la edición usa las mismas herramientas de siempre.

function appsList(n) {
    return !!n && n.type === "layer" && n.kind === "list" && !!n.list && n.list.source === "apps"
}
function elementsOf(w) {
    const out = []
    const visit = list => { for (const e of list || []) { out.push(e); if (Array.isArray(e.children)) visit(e.children) } }
    visit(w && w.elements)
    return out
}
// Módulo libre que funciona como dock (plantilla «dock» o una lista de aplicaciones fijadas).
function isDockWidget(n) {
    if (!n || n.type !== "widget") return false
    if (n.template === "dock") return true
    return elementsOf(n).some(e => appsList(e) && Array.isArray(e.list.pinned) && e.list.show !== "open")
}
function named(b) { return !!b && /\bdock\b/i.test(String(b.name || "")) }
function walk(b, fn) {
    const visit = (list, parent) => { for (const n of list || []) { fn(n, parent); if (Array.isArray(n.children)) visit(n.children, n) } }
    visit(b && b.children, b)
}
// Nodos del dock dentro de una barra: módulos dock y, si la barra es un dock,
// sus módulos de lanzador y ventanas.
function dockNodes(b) {
    const out = []
    if (!b || b.menu || b.main) return out
    const dockBar = named(b)
    walk(b, n => {
        if (isDockWidget(n)) out.push(n)
        else if (dockBar && n.type === "module" && (n.module === "windows" || n.module === "launcher")) out.push(n)
    })
    return out
}
function isDockBar(b) { return !!b && !b.menu && !b.main && (named(b) || dockNodes(b).length > 0) }
function docks(bars) { return (bars || []).filter(isDockBar) }
// ¿El nodo id pertenece al dock de la barra (es uno de sus nodos o está dentro)?
function inDock(b, id) {
    if (!isDockBar(b) || !id) return false
    const nodes = dockNodes(b)
    for (const n of nodes) {
        if (n.id === id) return true
        if (n.type === "widget" && elementsOf(n).some(e => e.id === id)) return true
    }
    return false
}
// Nodo principal del dock (el que se edita por defecto).
function mainNode(b) {
    const nodes = dockNodes(b)
    return nodes.find(n => n.type === "widget") || nodes.find(n => n.module === "windows") || nodes[0] || null
}
// Elemento al que se aplica la ampliación tipo dock: la lista del módulo dock o el
// contenedor que agrupa los iconos.
function magnifyTarget(b) {
    const n = mainNode(b)
    if (!n) return null
    if (n.type === "widget") return elementsOf(n).find(appsList) || n
    let owner = null
    walk(b, (x, parent) => { if (x.id === n.id && parent && parent !== b) owner = parent })
    return owner
}
