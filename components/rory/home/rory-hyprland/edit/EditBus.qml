pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import "../StudioSnap.js" as Snap

// Rory Desktop Studio · sistema común de edición sobre el escritorio.
// Una sola instancia por proceso. NO es una segunda fuente de verdad: cada motor
// (reloj, visualizador, monitor, barras, menús) sigue siendo dueño de sus datos y
// de su dibujo. Aquí solo viven:
//   - las preferencias compartidas de edición (guías, cuadrícula, ajuste…);
//   - la geometría común de la ventana de Studio;
//   - el registro de adaptadores (qué se puede seleccionar y dónde está);
//   - el enrutado de la selección entre componentes (cambia de editor solo si hace falta);
//   - la sesión de arrastre (guías y distancias que dibuja la capa de guías).
// Un adaptador es un objeto con: component, screen, editItems(), selectIds(ids, additive)
// y, si los admite, moveBy(id, dx, dy), canDo(action, ids), doAction(action, ids).
Singleton {
    id: bus

    // Lo fijan shell.qml (y los arneses de prueba).
    property var studio: null
    property var store: null                       // Settings {prefs, frame} de StudioController

    // ------------------------------------------------------------ preferencias
    function parse(t) { try { return t ? JSON.parse(t) : null } catch (e) { return null } }
    property var initialPrefs: null
    onStoreChanged: initialPrefs = null
    readonly property var prefs: Snap.prefs(parse(store ? store.prefs : "") || initialPrefs)
    function writePrefs(p) { if (store) store.prefs = JSON.stringify(Snap.prefs(p)) }
    // setPref("grid.size", 24) · setPref("snap", false)
    function setPref(path, value) {
        const p = Snap.prefs(prefs), parts = String(path).split(".")
        let o = p
        for (let i = 0; i < parts.length - 1; ++i) { if (!o[parts[i]] || typeof o[parts[i]] !== "object") return false; o = o[parts[i]] }
        o[parts[parts.length - 1]] = value
        writePrefs(p)
        return true
    }
    // Primera vez que se abre un editor: los valores que el usuario tenía en el monitor
    // (referencia) o el reloj. Se guardan solo al cambiar una preferencia.
    onComponentChanged: {
        selection = {component: component, ids: []}
        if (component !== "") Qt.callLater(seed)
    }
    function seed() {
        if (!store || store.prefs !== "" || !studio) return
        const d = (studio.monitorDesigner && studio.monitorDesigner.doc) || (studio.clockSettings && studio.clockSettings.studioDoc)
        if (!d || !d.snap || !d.grid) return
        const p = Snap.prefs({})
        p.snap = d.snap.enabled !== false
        if (isFinite(d.snap.threshold)) p.threshold = d.snap.threshold
        p.grid.show = d.grid.show === true; p.grid.snap = d.grid.snap === true
        if (isFinite(d.grid.size)) p.grid.size = d.grid.size
        if (d.guides === false) { p.screenGuides = false; p.itemGuides = false; p.crossGuides = false }
        initialPrefs = p
    }
    function resetPrefs() { const keep = prefs.guides; const p = Snap.prefs({}); p.guides = keep; writePrefs(p) }
    // Guías manuales por coordenadas.
    function addGuide(axis, pos) {
        const p = Snap.prefs(prefs)
        let n = 1; while (p.guides.some(g => g.id === "guia-" + n)) n++
        p.guides.push({id: "guia-" + n, axis: axis === "y" ? "y" : "x", pos: Math.round(Number(pos) || 0), locked: false})
        writePrefs(p)
        return "guia-" + n
    }
    function editGuide(id, changes) {
        const p = Snap.prefs(prefs), g = p.guides.find(x => x.id === id)
        if (!g) return false
        if (g.locked && changes.pos !== undefined) return false     // bloqueada: no se mueve
        Object.assign(g, changes)
        writePrefs(p)
        return true
    }
    function removeGuide(id) {
        const p = Snap.prefs(prefs), g = p.guides.find(x => x.id === id)
        if (!g || g.locked) return false
        p.guides = p.guides.filter(x => x.id !== id)
        writePrefs(p)
        return true
    }

    // ------------------------------------------------------------ ventana de Studio
    // Posición y tamaño comunes a todos los editores (se conservan al cambiar de uno a
    // otro y tras reiniciar). Siempre dentro de la pantalla que la muestra.
    // Versión 2 (ventana amplia): una geometría guardada sin «v: 2» es la del panel
    // estrecho acoplado a la derecha; se sustituye una vez por el tamaño inicial amplio.
    readonly property int frameVersion: 2
    readonly property var frame: parse(store ? store.frame : "")
    readonly property real frameMinW: 640
    readonly property real frameMinH: 440
    function frameRect(sw, sh, def) {
        return clampFrame(sw, sh, frame && isFinite(frame.w) && frame.v === frameVersion ? frame : def)
    }
    function clampFrame(sw, sh, f) {
        const w = Math.max(Math.min(frameMinW, sw - 16), Math.min(sw - 16, f.w))
        const h = Math.max(Math.min(frameMinH, sh - 16), Math.min(sh - 16, f.h))
        const x = Math.max(0, Math.min(sw - w, f.x)), y = Math.max(0, Math.min(sh - h, f.y))
        return {x: Math.round(x), y: Math.round(y), w: Math.round(w), h: Math.round(h)}
    }
    // Tamaño inicial: amplio y centrado, sin ocupar toda la pantalla (1320 × 860 en 1920 × 1080).
    function defaultFrame(sw, sh) {
        const w = Math.max(1, Math.min(1320, sw - 64)), h = Math.max(1, Math.min(860, sh - 64))
        return {x: Math.round((sw - w) / 2), y: Math.round((sh - h) / 2), w: w, h: h}
    }
    function resetFrame(sw, sh) { const d = defaultFrame(sw, sh); setFrame(d.x, d.y, d.w, d.h, sw, sh) }
    function setFrame(x, y, w, h, sw, sh) {
        if (!store) return
        const r = clampFrame(sw, sh, {x: x, y: y, w: w, h: h})
        r.v = frameVersion
        store.frame = JSON.stringify(r)
    }

    // ------------------------------------------------------------ editor abierto
    readonly property string component: (!studio ? ""
        : studio.clockSettings && studio.clockSettings.editorOpen ? "clock"
        : studio.wallpaperSettings && studio.wallpaperSettings.visualizerEditorOpen ? "audio"
        : studio.monitorStudioOpen ? "monitor"
        : studio.page === "taskbars" ? (studio.barsTarget === "menus" ? "menus" : studio.barsTarget === "modular" ? "bars" : "mainbar")
        : studio.page === "phone" ? "phone" : "") || ""
    // «mainbar» = la barra principal (RoryBar), integrada en Rory Bar Studio.
    readonly property var desktopComponents: ["clock", "audio", "monitor", "bars", "menus", "mainbar"]
    // Edición sobre el escritorio: activa con un editor de un componente del escritorio
    // abierto y la preferencia «desktop» encendida (botón de la barra de herramientas).
    // Barras y menús: además, su «Editar en el escritorio» (TaskbarStore.dragging), que
    // es el mismo botón de la barra de herramientas común en ese editor.
    property var barStore: null
    readonly property bool barEditor: component === "bars" || component === "menus" || component === "mainbar"
    readonly property bool desktopReady: !!studio && !!store && desktopComponents.indexOf(component) >= 0
        && (!barEditor || !!barStore)
    readonly property bool editing: desktopReady && prefs.desktop && (!barEditor || barStore.dragging)
    function setDesktop(on) {
        if (!desktopReady) return
        if (barEditor) {
            barStore.dragging = on
            if (on && !prefs.desktop) setPref("desktop", true)
        } else setPref("desktop", on)
    }
    readonly property bool desktopOn: editing
    Connections {
        target: bus.barStore
        function onSelectionChanged() {
            if (bus.barEditor) bus.noteSelection(bus.component, bus.barStore.selection)
        }
    }
    readonly property var screen: studio ? studio.targetScreen : null
    function sameScreen(a, b) { return !a || !b || a === b || (a.name !== undefined && a.name === b.name) }

    // ------------------------------------------------------------ geometría
    // Marco real de `ext` (rect en coordenadas de `item`) dentro de `target`: sirve para
    // cualquier motor (gire desde el centro o desde la esquina, con escala o sin ella).
    function frameOf(item, ext, target) {
        if (!item || !target) return null
        const p0 = item.mapToItem(target, ext.x, ext.y), p1 = item.mapToItem(target, ext.x + ext.width, ext.y)
        const p2 = item.mapToItem(target, ext.x + ext.width, ext.y + ext.height), p3 = item.mapToItem(target, ext.x, ext.y + ext.height)
        const xs = [p0.x, p1.x, p2.x, p3.x], ys = [p0.y, p1.y, p2.y, p3.y]
        const x0 = Math.min(...xs), y0 = Math.min(...ys)
        return {ox: p0.x, oy: p0.y, w: Math.hypot(p1.x - p0.x, p1.y - p0.y), h: Math.hypot(p3.x - p0.x, p3.y - p0.y),
            angle: Math.atan2(p1.y - p0.y, p1.x - p0.x) * 180 / Math.PI,
            cx: (p0.x + p2.x) / 2, cy: (p0.y + p2.y) / 2,
            x: x0, y: y0, bw: Math.max(...xs) - x0, bh: Math.max(...ys) - y0}
    }
    // Herramienta: "move" (pulsar selecciona y arrastrar mueve) o "select" (solo selecciona).
    property string tool: "move"

    // ------------------------------------------------------------ registro
    property var adapters: []
    property int revision: 0                        // sube cuando cambia la geometría registrada
    function register(a) { if (adapters.indexOf(a) < 0) adapters = adapters.concat([a]) }
    function unregister(a) { if (adapters.indexOf(a) >= 0) adapters = adapters.filter(x => x !== a) }
    function touch() { revision++ }
    function adapterFor(component, screen) {
        for (const a of adapters) if (a.component === component && a.current === true && sameScreen(a.screen, screen)) return a
        for (const a of adapters) if (a.component === component && sameScreen(a.screen, screen)) return a
        for (const a of adapters) if (a.component === component) return a
        return null
    }
    // Todos los elementos seleccionables de una pantalla (todos los componentes).
    function items(screen) {
        const out = []
        for (const a of adapters) {
            if (screen && !sameScreen(a.screen, screen)) continue
            const list = a.editItems ? a.editItems() : []
            for (const it of list) out.push(it)
        }
        return out
    }

    // ------------------------------------------------------------ selección
    readonly property var pages: ({clock: "clock", audio: "audio", monitor: "monitorStudio", bars: "taskbars", menus: "taskbars", mainbar: "taskbars"})
    property var selection: ({component: "", ids: []})
    signal selected(string component, var ids)
    // Selecciona en el componente indicado; si su editor no está abierto, Studio cambia
    // a él (misma ventana, misma posición y tamaño) y conserva la categoría si existe.
    function select(component, ids, additive, screen, adapter) {
        ids = Array.isArray(ids) ? ids : (ids ? [ids] : [])
        const a = adapter || adapterFor(component, screen || bus.screen)
        if (!a) return false
        const categoryGroup = group
        if (component !== bus.component && studio && pages[component]) {
            if (component === "bars" || component === "menus" || component === "mainbar") {
                if (barStore) barStore.dragging = false
                studio.barsTarget = component === "menus" ? "menus" : component === "mainbar" ? "rory" : "modular"
            }
            studio.open(pages[component], a.screen || screen || null)
            switches++
        }
        // Se llega desde la edición sobre el escritorio: en barras y menús sigue activa.
        if (a.selectIds) a.selectIds(ids, additive === true)
        if ((component === "bars" || component === "menus" || component === "mainbar") && barStore && prefs.desktop && !barStore.dragging) barStore.dragging = true
        selection = {component: component, ids: a.selectedIds ? a.selectedIds() : ids}
        selected(component, ids)
        pendingCategory = component
        pendingCategoryGroup = categoryGroup
        Qt.callLater(applyCategory, component)
        return true
    }
    property int switches: 0                         // cambios de editor por selección (pruebas)
    // Los adaptadores avisan cuando su motor cambia la selección (lista, capas, teclado…).
    function noteSelection(component, ids) {
        if (component !== bus.component) return
        const list = Array.from(ids || [])
        if (selection.component === component && JSON.stringify(selection.ids) === JSON.stringify(list)) return
        selection = {component: component, ids: list}
    }
    // Portapapeles de estilo: solo se pega en elementos del mismo componente y tipo, y
    // solo las propiedades que el destino también tiene con el mismo tipo de valor.
    property var styleClip: null
    function copyStyle(component, kind, props) { styleClip = {component: component, kind: kind, props: JSON.parse(JSON.stringify(props))} }
    function canPasteStyle(component, kind) { return !!styleClip && styleClip.component === component && styleClip.kind === kind }
    function pasteInto(target, skip) {
        if (!styleClip) return false
        let changed = false
        for (const k in styleClip.props) {
            if (skip.indexOf(k) >= 0 || !(k in target)) continue
            const v = styleClip.props[k]
            if (typeof v !== typeof target[k] || Array.isArray(v) !== Array.isArray(target[k])) continue
            target[k] = JSON.parse(JSON.stringify(v)); changed = true
        }
        return changed
    }
    function clearSelection() {
        const a = adapterFor(bus.component, bus.screen)
        if (a && a.selectIds) a.selectIds([], false)
        selection = {component: bus.component, ids: []}
    }

    // ------------------------------------------------------------ categorías
    // Cada editor registra sus categorías [{id, group}] y cómo abrir una. Al pasar de
    // un editor a otro se conserva el grupo (Apariencia → Apariencia); si no existe,
    // la última usada en ese editor o la más parecida.
    property string group: ""
    property var lastCategory: ({})
    property var categoryHandlers: ({})
    property string pendingCategoryGroup: ""
    property string pendingCategory: ""             // editor recién abierto que aún no registró sus categorías
    function registerCategories(component, cats, setter) {
        const h = Object.assign({}, categoryHandlers); h[component] = {cats: cats, set: setter}; categoryHandlers = h
        if (pendingCategory === component) applyCategory(component)
    }
    function unregisterCategories(component, setter) {
        if (!categoryHandlers[component] || categoryHandlers[component].set !== setter) return
        const h = Object.assign({}, categoryHandlers); delete h[component]; categoryHandlers = h
    }
    function categoryShown(component, id, group) {
        const l = Object.assign({}, lastCategory); l[component] = id; lastCategory = l
        if (group) bus.group = group
    }
    function applyCategory(component) {
        const h = categoryHandlers[component]
        if (!h) return
        if (pendingCategory !== component) return
        pendingCategory = ""
        const id = Snap.pickCategory(h.cats, pendingCategoryGroup, lastCategory[component] || "")
        if (id) h.set(id)
    }

    // ------------------------------------------------------------ arrastre
    // Una sesión por arrastre: las referencias se calculan UNA vez al empezar (no en
    // cada movimiento) y las guías solo existen mientras dura.
    // Clave de historial única por gesto: todo el gesto es un paso de deshacer.
    property int gestureSerial: 0
    function gestureKey() { return "gesture-" + (++gestureSerial) }
    property string dragComponent: ""
    property var dragScreen: null
    property var dragTargets: []
    property var sticky: null
    property var guides: []
    property var distances: []
    readonly property bool dragging: dragComponent !== ""
    function beginDrag(component, movingIds, screen) {
        const moving = {}
        for (const id of movingIds || []) moving[component + ":" + id] = true
        dragTargets = items(screen || bus.screen).filter(i => !moving[i.key])
        dragComponent = component
        dragScreen = screen || bus.screen
        sticky = null
    }
    function screenSize() {
        const s = dragScreen || bus.screen
        return s ? {w: s.width, h: s.height} : {w: 1920, h: 1080}
    }
    function snapMove(rect, dx, dy, free) {
        if (!dragComponent) return {dx: dx, dy: dy}
        const r = Snap.move({rect: rect, dx: dx, dy: dy, items: dragTargets, screen: screenSize(), prefs: prefs,
            component: dragComponent, free: free === true, sticky: sticky})
        sticky = r.sticky
        guides = r.guides
        distances = r.distances
        return r
    }
    function snapResize(rect, edges, dx, dy, free, keepRatio, min) {
        if (!dragComponent) return {rect: rect}
        const r = Snap.resize({rect: rect, edges: edges, dx: dx, dy: dy, items: dragTargets, screen: screenSize(), prefs: prefs,
            component: dragComponent, free: free === true, keepRatio: keepRatio === true, min: min, sticky: sticky})
        sticky = r.sticky
        guides = r.guides
        distances = []
        return r
    }
    function endDrag() {
        dragComponent = ""; dragTargets = []; sticky = null
        if (guides.length) guides = []
        if (distances.length) distances = []
    }
    // Sin ajuste mientras se mantiene Alt (no choca con los atajos existentes).
    function freeDrag(modifiers) { return (modifiers & Qt.AltModifier) !== 0 }

    // ------------------------------------------------------------ alinear y distribuir
    // Solo dentro de un componente: mover a la vez elementos de motores distintos no se
    // puede deshacer como una sola acción, así que no se simula.
    function arrange(component, mode) {
        const a = adapterFor(component, bus.screen)
        if (!a || !a.moveBy || !a.selectedIds) return "Este editor no admite alinear desde aquí."
        const ids = a.selectedIds()
        const list = (a.editItems ? a.editItems() : []).filter(i => ids.indexOf(i.id) >= 0 && !i.locked)
        let moves = {}
        if (mode === "distribute-x" || mode === "distribute-y") {
            if (list.length < 3) return "Selecciona al menos tres elementos para distribuir."
            moves = Snap.distribute(list, mode === "distribute-x" ? "x" : "y")
        } else {
            if (!list.length) return "Selecciona algún elemento."
            moves = Snap.align(list, mode, list.length > 1 ? "selection" : "screen", screenSize())
        }
        if (a.beginBatch) a.beginBatch()
        for (const it of list) { const m = moves[it.key]; if (m && (m.dx || m.dy)) a.moveBy(it.id, m.dx, m.dy) }
        if (a.endBatch) a.endBatch()
        return ""
    }
}
