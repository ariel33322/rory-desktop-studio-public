import QtQuick
import "BarMenu.js" as Menu

// Rory Bar Studio · fase 5 · menús personalizados ABIERTOS (solo memoria).
// Un menú abierto es una instancia: qué menú, desde dónde se abrió (rectángulo
// de lo que lo abre, en coordenadas del monitor), su cadena (menús de los que
// cuelga), si usa servicios simulados y si se está cerrando (animación).
// TaskbarHost crea una superficie por instancia y la destruye al terminar el
// cierre: un menú cerrado no existe (sin superficies ocultas ni temporizadores).
QtObject {
    id: mm
    property var store: null
    property var instances: []
    readonly property var openIds: instances.filter(i => !i.closing).map(i => i.id)
    readonly property var allIds: instances.map(i => i.id)
    property int serial: 0
    property string lastNote: ""
    property int opened: 0                   // contadores (pruebas y mediciones)
    property int closed: 0
    property var surfaces: ({})              // id → superficie viva del menú
    function registerSurface(id, s) { const n = Object.assign({}, surfaces); n[id] = s; surfaces = n }
    function unregisterSurface(id, s) { if (surfaces[id] === s) { const n = Object.assign({}, surfaces); delete n[id]; surfaces = n } }

    function note(t) { lastNote = t; console.warn("[RoryMenu] " + t) }
    function doc(id) { return store ? store.docOf(id) : null }
    function canOpen(id) { const d = doc(id); return !!d && !!d.menu }
    function instance(id) { return instances.find(i => i.id === id) ?? null }
    function isOpen(id) { const i = instance(id); return !!i && !i.closing }
    function update(id, changes) { instances = instances.map(i => i.id === id ? Object.assign({}, i, changes) : i) }

    // opts: {origin: "bar"|"menu"|"rule"|"editor", surface, item, fromBar, fromMenu, sim, edit, output}
    function open(id, opts) {
        const o = opts || {}
        const d = doc(id)
        if (!d || !d.menu) { note("El menú «" + id + "» no está en este perfil."); return false }
        // Cadena: los menús de los que cuelga (si se abre desde otro menú).
        const parentId = o.fromMenu || (o.surface && o.surface.menuMode ? o.surface.barId : "")
        const parent = parentId ? instance(parentId) : null
        const chain = parent ? parent.chain.concat([parentId]) : []
        if (id === parentId || Menu.wouldCycle(chain, id)) { note("«" + d.name + "» ya está abierto en esta cadena: no se abre otra vez (evita ciclos)."); return false }
        if (chain.length >= Menu.limits.chain) { note("Demasiados submenús encadenados (máximo " + Menu.limits.chain + ")."); return false }
        if ((o.depth || 0) > 8) { note("Se detuvo una cadena de aperturas demasiado larga."); return false }
        const geo = anchorFor(Object.assign({forId: id}, o), parent)
        const sim = o.sim !== undefined ? !!o.sim : !!(parent && parent.sim)
        const edit = !!o.edit
        const cur = instance(id)
        // Abrirlo otra vez: se queda (o vuelve si se estaba cerrando) y se recoloca.
        if (cur) {
            update(id, {closing: false, anchor: geo.anchor, barRect: geo.bar, output: geo.output || cur.output, chain: chain, sim: sim, edit: edit})
            const s = surfaces[id]
            if (s) s.menuReopen()
            return true
        }
        // «Abrirlo cierra los demás»: todo lo que no sea su propia cadena.
        if (d.menu.exclusive === "close-others") for (const i of instances) if (!i.closing && chain.indexOf(i.id) < 0) close(i.id)
        const live = instances.filter(i => !i.closing)
        if (live.length >= Menu.limits.open) { note("Hay demasiados menús abiertos (máximo " + Menu.limits.open + ")."); return false }
        instances = instances.concat([{id: id, key: ++serial, output: geo.output, anchor: geo.anchor, barRect: geo.bar, chain: chain,
            origin: o.origin || "bar", fromBar: o.fromBar || (o.surface && !o.surface.menuMode ? o.surface.barId : ""), sim: sim, edit: edit, closing: false, pinned: false, at: Date.now()}])
        opened++
        if (store && store.fxEngine) store.fxEngine.emit({type: "menu.open", bar: id, source: "@bar"})
        if (o.duration > 0 && store && store.fxEngine) { const k = serial; store.fxEngine.after(o.duration, () => { const x = mm.instance(id); if (x && x.key === k) mm.close(id, "duración de la regla") }, "menu:" + id) }
        return true
    }
    function toggle(id, opts) { if (isOpen(id)) close(id); else open(id, opts) }
    // Cerrar = animación de cierre y luego se destruye; cierra también sus submenús.
    property string lastClose: ""            // motivo del último cierre (editor y pruebas)
    function close(id, why) {
        const i = instance(id)
        if (!i || i.closing) return
        if (why) lastClose = (doc(id) ? doc(id).name : id) + ": " + why
        for (const c of instances) if (c.chain.indexOf(id) >= 0) close(c.id, why ? why + " (menú padre)" : "")
        update(id, {closing: true})
        if (store && store.fxEngine) store.fxEngine.emit({type: "menu.close", bar: id, source: "@bar"})
        const s = surfaces[id]
        const d = doc(id)
        const ms = s ? s.menuCloseTime() : (d ? Menu.closeTime(d.menu) : 0)
        const k = i.key
        if (ms <= 0 || !store || !store.fxEngine) finish(id, k)
        else store.fxEngine.after(ms, () => mm.finish(id, k), "menu:" + id)
    }
    function finish(id, key) {
        const i = instance(id)
        if (!i || !i.closing || (key !== undefined && i.key !== key)) return
        instances = instances.filter(x => x.id !== id)
        closed++
    }
    // Cierra el menú y toda su cadena (hasta el primero que se abrió).
    function closeChain(id, why) { const i = instance(id); if (!i) return; close(i.chain.length ? i.chain[0] : id, why) }
    function closeAll(instant) {
        for (const i of instances.slice()) close(i.id)
        if (instant) { const n = instances.length; instances = []; closed += n }
    }
    // Lo que se borra del perfil deja de estar abierto.
    function prune() { if (!store) return; const gone = instances.filter(i => !canOpen(i.id)); if (gone.length) instances = instances.filter(i => canOpen(i.id)) }
    property Connections docWatch: Connections { target: mm.store; function onDocumentChanged() { mm.prune() } }
    function pin(id) { const i = instance(id); if (i) update(id, {pinned: !i.pinned}) }

    // ------------------------------------------------------------ dónde se abre
    // Rectángulo de lo que lo abre (módulo, elemento o menú) y de la barra, en
    // coordenadas del monitor. Desde una regla: la barra que la tiene. Sin origen
    // (editor, regla sin barra): sin ancla (se centra o usa su posición propia).
    function anchorFor(o, parent) {
        const s = o.surface ?? null
        if (s && s.itemScreenRect) return {anchor: o.item ? s.itemScreenRect(o.item) : s.screenBarRect(), bar: s.screenBarRect(), output: s.output ? s.output.name : ""}
        const fromId = o.fromMenu || o.fromBar
        const fs = fromId ? (surfaces[fromId] ?? (store ? store.surfaces.find(x => x.barId === fromId) : null)) : null
        if (fs && fs.screenBarRect) { const r = fs.screenBarRect(); return {anchor: r, bar: r, output: fs.output ? fs.output.name : ""} }
        if (o.origin === "editor") {
            // En el editor: la primera barra del perfil que abre este menú (si hay), para verlo donde aparecerá.
            for (const b of store ? store.surfaces : []) if (b.opensMenu && b.opensMenu(o.forId)) return {anchor: b.opensMenuRect(o.forId), bar: b.screenBarRect(), output: b.output ? b.output.name : ""}
        }
        return {anchor: parent ? parent.anchor : null, bar: parent ? parent.barRect : null, output: o.output || (parent ? parent.output : "")}
    }
}
