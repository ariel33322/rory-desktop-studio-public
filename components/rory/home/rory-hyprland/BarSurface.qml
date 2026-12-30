pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import QtQuick.Effects
import "BarEngine.js" as E
import "BarGraphics.js" as G
import "BarModules.js" as M
import "BarFx.js" as F
import "BarMenu.js" as Menu
import "BarPanelOwnership.js" as PanelOwnership
import "TaskbarModel.js" as Legacy
import "RoryTheme.js" as Theme
import "edit"

// Rory Bar Studio · una barra en una pantalla: una superficie layer-shell del
// tamaño de la barra (franja en su borde o rectángulo libre) más lo que
// sobresalga (capas, uniones, sombras), nunca de pantalla completa.
// Las capas se dibujan en el orden real de la lista (de abajo arriba), con el
// fondo y el contenido como capas movibles. Región de entrada: la silueta
// exacta del fondo (con sus recortes) o, si es transparente, la de cada
// contenedor; más las capas que lo pidan. Lo demás deja pasar el puntero.
PanelWindow {
    id: surface
    required property ShellScreen output
    required property string barKey            // id de la barra (+ «|blur» si usa el desenfoque real)
    readonly property string barId: barKey.split("|")[0]
    required property var store
    required property var studio
    required property var services
    required property var coverage
    // Fase 5: la misma superficie dibuja un menú personalizado abierto (menuId).
    property string menuId: ""
    readonly property bool menuMode: menuId !== ""
    readonly property var inst: menuMode && store.menuManager ? store.menuManager.instance(menuId) : null
    readonly property bool simulating: !!inst && inst.sim
    readonly property bool menuEdit: !!inst && inst.edit
    readonly property var hub: simulating ? store.menuSim : store.dataHub
    // Integración de RoryBar: también la barra principal cuando la dibuja el motor modular.
    readonly property var live: menuMode ? store.docOf(barId) : (store.drawnBars ?? store.bars).find(b => b.id === barId) ?? null
    // Solo se reconstruye el contenido si cambia ESTA barra.
    property var config: null
    property string configKey: ""
    onLiveChanged: syncConfig()
    Component.onCompleted: { syncConfig(); if (menuMode) menuStart(); else store.registerSurface(surface); Qt.callLater(syncFx) }
    function syncConfig() {
        if (!live) return
        const key = E.canon(live)
        if (key !== configKey) { configKey = key; config = E.copy(live) }
    }
    readonly property var bar: preview ?? (menuMode ? menuEff : config) ?? E.bar("Barra")
    readonly property bool editing: !!studio && studio.page === "taskbars" && store.dragging && !bar.locked
        && (menuMode ? studio.barsTarget === "menus" && menuEdit : bar.main ? studio.barsTarget === "rory" : studio.barsTarget === "modular")
    // Edición común sobre el escritorio con OTRO editor abierto (reloj, monitor…): la
    // barra se puede pulsar para pasar a Rory Bar Studio con ella seleccionada. Mientras
    // tanto una capa de captura recibe todos los clics: ningún módulo ejecuta su acción.
    readonly property bool deskHere: EditBus.editing && EditBus.sameScreen(EditBus.screen, output)
    readonly property bool picking: deskHere && !editing && !(menuMode && (!inst || inst.closing))
    onPickingChanged: queueInput()
    onDeskHereChanged: { if (deskHere) EditBus.register(deskAdapter); else EditBus.unregister(deskAdapter) }
    QtObject {
        id: deskAdapter
        readonly property string component: surface.menuMode ? "menus" : surface.bar.main ? "mainbar" : "bars"
        readonly property var screen: surface.output
        readonly property bool current: !!surface.store.bar && surface.store.bar.id === surface.barId
        function editItems() {
            const o = surface.windowOrigin(), out = []
            if (!surface.visible) return out
            out.push({key: component + ":" + surface.barId, component: component, id: surface.barId, name: surface.bar.name,
                x: o.x + surface.barX, y: o.y + surface.barY, w: surface.barW, h: surface.barH, locked: !!surface.bar.locked, hidden: false})
            // Barra principal: también sus partes (como RoryBar en su motor original).
            const visit = (list, deep) => {
                for (const c of list) {
                    const it = surface.nodeItems[c.id]
                    if (!c.enabled || !it || !it.visible || it.width <= 0) continue
                    const r = surface.itemScreenRect(it)
                    out.push({key: component + ":" + c.id, component: component, id: c.id, name: c.name || c.type, x: r.x, y: r.y, w: r.width, h: r.height, locked: false, hidden: false})
                    if (deep && Array.isArray(c.children)) visit(c.children, deep)
                }
            }
            visit(surface.bar.children, !!surface.bar.main)
            return out
        }
        function selectIds(ids, additive) { surface.store.select(surface.barId, ids) }
        function selectedIds() { return current ? surface.store.selection.slice() : [] }
        // Alinear/distribuir: se acumula y se aplica como UN cambio (un paso de deshacer).
        property var pending: null
        function beginBatch() { pending = {} }
        function moveBy(id, dx, dy) { if (pending) pending[id] = {dx: dx, dy: dy} }
        function endBatch() { const m = pending; pending = null; if (m && editLoader.item) editLoader.item.applyMoves(m) }
        function canDo(action, ids) { return false }
    }
    // Los módulos pueden estar dentro de contenedores o grupos.
    function pickNodeAt(x, y, children) {
        const nodes = children ?? bar.children
        for (let i = nodes.length - 1; i >= 0; --i) {
            const c = nodes[i], it = nodeItems[c.id]
            if (!c.enabled || !it || !it.visible) continue
            const p = it.mapFromItem(null, x, y)
            if (p.x < 0 || p.y < 0 || p.x > it.width || p.y > it.height) continue
            return (c.children && pickNodeAt(x, y, c.children)) || c.id
        }
        return children ? "" : barId
    }
    // Fase 4: con comportamientos, la superficie se crea con el tamaño MÁXIMO
    // que alcanzan sus estados (envolvente) y la barra se anima dentro: nunca se
    // reconfigura la superficie en cada fotograma.
    readonly property var fxEngine: store.fxEngine ?? null
    readonly property var fxCfg: fxEngine && bar.fx ? bar.fx : null
    readonly property var magReach: fxCfg ? surface.magnifyReach(bar) : ({w: 0, h: 0})
    readonly property var env: fxCfg ? (() => { const e = F.envelope(fxCfg, bar.width, bar.height); return {width: Math.min(8192, e.width + magReach.w), height: Math.min(8192, e.height + magReach.h)} })() : null
    readonly property var geo: E.surface(env ? Object.assign({}, bar, {width: env.width, height: env.height}) : bar, output.width, output.height, editing ? 28 : 0)
    readonly property var baseGeo: env ? E.surface(bar, output.width, output.height, editing ? 28 : 0) : geo
    readonly property var fv: fxRun ? fxRun.v : null
    // Anclaje de la barra dentro de su envolvente (por dónde crece).
    readonly property real anchorKX: { const a = fxCfg ? fxCfg.anchorX : "auto"; if (a === "start") return 0; if (a === "end") return 1; if (a === "center") return .5
        if (bar.placement === "free") return bar.anchor.indexOf("left") >= 0 ? 0 : bar.anchor.indexOf("right") >= 0 ? 1 : .5
        return bar.edge === "left" ? 0 : bar.edge === "right" ? 1 : bar.align === "start" ? 0 : bar.align === "end" ? 1 : .5 }
    readonly property real anchorKY: { const a = fxCfg ? fxCfg.anchorY : "auto"; if (a === "start") return 0; if (a === "end") return 1; if (a === "center") return .5
        if (bar.placement === "free") return bar.anchor.indexOf("top") >= 0 ? 0 : bar.anchor.indexOf("bottom") >= 0 ? 1 : .5
        return bar.edge === "top" ? 0 : bar.edge === "bottom" ? 1 : bar.align === "start" ? 0 : bar.align === "end" ? 1 : .5 }
    // Tamaño real de la barra (estirada a lo largo del borde si «ocupa todo el borde»).
    readonly property real barW: !env ? geo.bar.width : fv && fv.width !== null && fv.width !== undefined ? Math.min(geo.bar.width, fv.width) : Math.min(geo.bar.width, baseGeo.bar.width)
    readonly property real barH: !env ? geo.bar.height : fv && fv.height !== null && fv.height !== undefined ? Math.min(geo.bar.height, fv.height) : Math.min(geo.bar.height, baseGeo.bar.height)
    readonly property real barX: geo.bar.x + (geo.bar.width - barW) * anchorKX
    readonly property real barY: geo.bar.y + (geo.bar.height - barH) * anchorKY
    // Apariencia en el tamaño real (los recortes se colocan sobre él).
    readonly property var realBar: Object.assign({}, bar, {width: barW, height: barH})
    readonly property bool vertical: bar.orientation === "vertical"
    readonly property var monitor: Hyprland.monitorFor(output)
    readonly property bool selectedHere: !!studio && studio.page === "taskbars" && store.bar?.id === barId
    readonly property var look: Theme.taskbar(Object.assign({theme: bar.theme}, Legacy.bar("x", "x"), bar.look))
    // Estable entre ediciones: solo cambia (y redibuja) si cambian los colores.
    readonly property string colorsKey: JSON.stringify(G.palette(look))
    readonly property var colors: JSON.parse(colorsKey)
    readonly property var resolveSource: ref => store.library ? store.library.url(ref) : (ref && ref.startsWith("/") ? "file://" + ref : "")
    readonly property var backgroundLayer: bar.layers.find(l => l.kind === "background") ?? null
    // La apariencia solo se recalcula cuando cambian sus canales (no en cada fotograma de una transformación).
    readonly property string fxLookKey: F.lookKey(fv)
    property var fxLookV: null
    onFxLookKeyChanged: fxLookV = fxLookKey === "" ? null : fv
    readonly property var faceLook: F.applyLook(E.resolve(bar, faceHover.hovered ? "hover" : "normal"), fxLookV)
    readonly property bool hasFace: !!backgroundLayer && backgroundLayer.enabled && G.paints(faceLook)
    readonly property bool contentShown: bar.layers.some(l => l.kind === "content" && l.enabled)
    // ¿Está el puntero sobre la barra? (solo llega si la región de entrada lo permite)
    readonly property bool pointerInside: faceHover.hovered
    // Retención explícita vinculada a ESTA barra y monitor; no depende del hover
    // ni de detectar las superficies layer-shell como ventanas Hyprland.
    readonly property bool ownsOpenPanel: PanelOwnership.ownsOpenPanel(menuMode,
        services.panelOwner?.visible, services.panelOwner?.sourceSurface, surface,
        store.menuManager?.instances ?? [], barId, output.name, calendarOpen, centerOpen, popups)
    property var preview: null
    property bool calendarOpen: false
    readonly property real crossSize: vertical ? contentWidth : contentHeight

    // Contrato del centro de control carmesí (un solo coordinador compartido).
    readonly property var crimson: store.crimson
    readonly property var crimsonOutput: output
    // La barra principal usa el centro de control de RoryBar (Studio › Barras › Diseño original › Avanzado).
    readonly property var crimsonConfig: bar.main && studio && studio.effectiveRoryCrimson ? studio.effectiveRoryCrimson : E.centerConfig(bar)
    readonly property real crimsonRightInset: bar.main ? Math.max(0, output.width - (geo.bar.x + geo.bar.width)) : 12
    readonly property var controlWindow: crimson?.window ?? null
    // Como en v1: con el centro abierto bajo una barra superior, sus indicadores
    // de audio, batería y red se ocultan (el centro ya los muestra).
    readonly property bool hideUpperStatus: bar.placement === "edge" && bar.edge === "top" && !!crimson?.visible && crimson.output === output
    readonly property real crimsonAnchorY: bar.placement === "edge" && bar.edge === "top" ? geo.bar.y + geo.bar.height : 0
    readonly property bool centerOpen: !!crimson?.visible && crimson.owner === surface
    function toggleCenter(open) {
        if (open && crimson) { calendarOpen = false; crimson.openFor(surface) }
        else if (centerOpen) crimson.close()
    }
    Component.onDestruction: { EditBus.unregister(deskAdapter); crimson?.release(surface); if (menuMode) { if (store.menuManager) store.menuManager.unregisterSurface(menuId, surface) } else store.unregisterSurface(surface) }

    screen: output
    anchors { top: geo.anchors.top; bottom: geo.anchors.bottom; left: geo.anchors.left; right: geo.anchors.right }
    margins { left: geo.marginLeft; top: geo.marginTop }
    implicitWidth: geo.width
    implicitHeight: geo.height
    color: "transparent"
    exclusionMode: bar.reserve && bar.placement === "edge" ? ExclusionMode.Normal : ExclusionMode.Ignore
    // Quickshell pasa a modo Normal en cuanto se asigna exclusiveZone (aunque
    // sea 0): solo se asigna si la barra reserva espacio; si no, Ignore real
    // (se superpone y no la desplazan las zonas de otras barras).
    Binding { target: surface; property: "exclusiveZone"; value: surface.fxBar && surface.fxBar.releaseSpace ? 0 : surface.baseGeo.exclusive; when: surface.bar.reserve && surface.bar.placement === "edge"; restoreMode: Binding.RestoreNone }
    // El desenfoque real lo aplica Hyprland a las superficies «rory-bar-blur-*»
    // (regla de capa con ignore_alpha: solo donde la barra dibuja algo).
    WlrLayershell.namespace: menuMode ? (barKey.indexOf("|blur") >= 0 ? "rory-bar-blur-menu-" : "rory-menu-") + barId : (barKey.indexOf("|blur") >= 0 ? "rory-bar-blur-" : "rory-bar-") + barId
    // Relación con las ventanas (capas reales de layer-shell):
    //   below = detrás de las ventanas normales · above = encima · top = también sobre pantalla completa.
    readonly property string layerName: bar.stacking === "below" ? "bottom" : bar.stacking === "top" ? "overlay" : "top"
    WlrLayershell.layer: layerName === "bottom" ? WlrLayer.Bottom : layerName === "overlay" ? WlrLayer.Overlay : WlrLayer.Top
    // Un menú abierto (el último de su cadena) recibe el teclado mientras está abierto.
    WlrLayershell.keyboardFocus: menuMode && !editing && config && config.menu.keyboard && menuTop && !inst.closing ? WlrKeyboardFocus.Exclusive : menuMode && editing ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    // ------------------------------------------------------------ nodos y región de entrada
    property var nodeItems: ({})
    function registerNode(id, item) { nodeItems[id] = item; queueInput() }
    function unregisterNode(id, item) { if (nodeItems[id] === item) delete nodeItems[id]; queueInput() }
    // Como máximo 30 ms después de la primera petición (no se reinicia: una
    // ráfaga de cambios no puede retrasar la región indefinidamente).
    function queueInput() { if (!inputTimer.running) inputTimer.start() }
    function refreshInput() { queueInput() }
    Timer { id: inputTimer; interval: 30; onTriggered: surface.rebuildInput() }
    property var inputRects: []
    // Silueta de un nodo en coordenadas de la superficie.
    function nodeRects(n, item) {
        const p = item.mapToItem(stack.parent, 0, 0)
        const a = n.appearance
        const shaped = a.shape.kind !== "rect" || a.cuts.some(c => c.enabled)
        if (!shaped) return [{x: Math.floor(p.x), y: Math.floor(p.y), width: Math.ceil(item.width), height: Math.ceil(item.height)}]
        return G.regionRects(G.primitives(a, item.width, item.height, G.translate(p.x, p.y)), 2, 300)
    }
    // Fase 3: un contenedor transparente con módulos de composición libre solo
    // recibe el puntero donde lo pide cada módulo (sus elementos con acciones,
    // listas o el módulo entero si tiene acciones); lo decorativo (aunque tenga fondo) lo deja
    // pasar. Los contenedores sin esos módulos se comportan como antes.
    function hasWidgets(c) { let hit = false; E.walk({children: [c]}, n => { if (n.type === "widget") hit = true }); return hit }
    function widgetRects(list) {
        let out = []
        for (const n of list) {
            if (!n.enabled) continue
            const it = nodeItems[n.id]
            if (!it || !it.visible || it.width <= 0) continue
            if (n.type === "group") { out = out.concat(G.paints(n.appearance) ? nodeRects(n, it) : widgetRects(n.children)); continue }
            if (n.type !== "widget") { out = out.concat(nodeRects(n, it)); continue }
            const w = it.leafItem
            if (M.hasActions(n.actions) || fxHot(n.id)) out = out.concat(nodeRects(n, it))
            else if (w && w.hitRects) out = out.concat(w.hitRects(stack))
        }
        return out
    }
    function rebuildInput() {
        if (editing) { inputRects = [{x: 0, y: 0, width: Math.ceil(width), height: Math.ceil(height)}]; return }
        if (picking) { inputRects = [{x: Math.floor(barX), y: Math.floor(barY), width: Math.ceil(barW), height: Math.ceil(barH)}]; return }
        // Fase 4: oculta del todo = sin región (las zonas de activación son superficies
        // aparte); durante una animación, la envolvente (sin rehacer la región en cada fotograma).
        if (fxBar && fxBar.suspended) { inputRects = []; return }
        // Fase 5: un menú que se está cerrando deja pasar el puntero; con un desplegable abierto, toda la superficie.
        if (menuMode && inst && inst.closing) { inputRects = []; return }
        if (menuMode && popups > 0) { inputRects = [{x: 0, y: 0, width: Math.ceil(width), height: Math.ceil(height)}]; return }
        if (fxMoving) { inputRects = [fxUnion()]; return }
        let out = []
        if (fxBar && fxBar.managed && fxBar.usesZones && bar.placement === "edge") out.push(gapRect())
        if (hasFace) out = out.concat(G.regionRects(G.primitives(faceLook, barW, barH, fxMatrix()), 2, 400))
        else if (contentShown) {
            for (const c of bar.children) {
                const it = nodeItems[c.id]
                if (!c.enabled || !it || !it.visible || it.width <= 0) continue
                if (!G.paints(c.appearance) && hasWidgets(c) && !fxHot(c.id)) out = out.concat(widgetRects(c.children))
                else out = out.concat(nodeRects(c, it))
            }
        }
        // Capas que piden recibir el puntero (por defecto, ninguna).
        const visit = (list, m) => {
            for (const l of list) {
                if (!l.enabled || l.kind === "background" || l.kind === "content") continue
                const lm = G.multiply(m, G.boxMatrix(l))
                if (l.kind === "group") { visit(l.children, lm); continue }
                if (l.interactive) out = out.concat(G.regionRects(G.primitives(l.appearance, l.width, l.height, lm), 2, 200))
            }
        }
        visit(bar.layers, G.translate(barX, barY))
        inputRects = out
    }
    onEditingChanged: { if (!editing) preview = null; queueInput() }
    // Cualquier cambio de geometría o de silueta rehace la región de entrada.
    onGeoChanged: queueInput()
    onFaceLookChanged: queueInput()
    onBarChanged: queueInput()
    onContentShownChanged: queueInput()
    onConfigChanged: { queueInput(); if (menuMode) Qt.callLater(measureStack) }
    onHasFaceChanged: queueInput()
    onFxMovingChanged: queueInput()
    readonly property bool fxSuspended: !!fxBar && fxBar.suspended
    onFxSuspendedChanged: queueInput()
    Instantiator {
        id: inputRegions
        model: surface.inputRects
        delegate: Region { required property var modelData; x: modelData.x; y: modelData.y; width: modelData.width; height: modelData.height }
        onObjectAdded: surface.regionsChanged()
        onObjectRemoved: surface.regionsChanged()
    }
    signal regionsChanged()
    property var regionList: []
    onRegionsChanged: { const r = []; for (let i = 0; i < inputRegions.count; i++) r.push(inputRegions.objectAt(i)); regionList = r }
    mask: Region { regions: surface.regionList }

    // ------------------------------------------------------------ máscaras de la barra
    // Recortes «a todo»: enmascaran también el contenido. Capas «recortadas por la
    // barra»: se enmascaran con la silueta completa del fondo.
    readonly property bool contentClipped: bar.appearance.cuts.some(c => c.enabled && c.target === "all")
    readonly property bool anyClippedLayer: { let hit = false; E.walkLayers(bar, l => { if (l.clip && l.enabled) hit = true }); return hit }
    readonly property real maskPad: G.margin(bar.appearance, barW, barH)
    Loader {
        id: contentMaskLoader
        active: surface.contentClipped
        sourceComponent: Canvas {
            width: surface.barW + 2 * surface.maskPad; height: surface.barH + 2 * surface.maskPad
            visible: false
            readonly property string key: JSON.stringify(surface.bar.appearance.shape) + JSON.stringify(surface.bar.appearance.cuts) + width + "x" + height
            onKeyChanged: requestPaint()
            onPaint: G.paint(getContext("2d"), surface.bar.appearance, surface.barW, surface.barH, surface.maskPad, {mode: "mask", cutFilter: c => c.target === "all"})
        }
    }
    Loader {
        id: layerMaskLoader
        active: surface.anyClippedLayer
        sourceComponent: Canvas {
            width: surface.barW + 2 * surface.maskPad; height: surface.barH + 2 * surface.maskPad
            visible: false
            readonly property string key: JSON.stringify(surface.bar.appearance.shape) + JSON.stringify(surface.bar.appearance.cuts) + width + "x" + height
            onKeyChanged: requestPaint()
            onPaint: G.paint(getContext("2d"), surface.bar.appearance, surface.barW, surface.barH, surface.maskPad, {mode: "mask"})
        }
    }

    // ------------------------------------------------------------ capas en orden
    Item {
        id: stack
        anchors.fill: parent
        // Fase 4: estado visual de la barra (desplazamiento, escala, giro,
        // opacidad) y animación de ocultación; todo transformación (sin redibujar).
        visible: !surface.fxSuspended
        opacity: (surface.fv ? surface.fv.opacity * surface.fv.show : 1) * (surface.fxBar ? surface.fxBar.fade : 1) * (surface.menuMode && surface.wantsFx && !surface.fxRun ? 0 : 1)
        transform: [
            Scale { origin.x: surface.barX + surface.barW / 2; origin.y: surface.barY + surface.barH / 2
                xScale: (surface.fv ? surface.fv.scale : 1) * (surface.fxBar ? surface.fxBar.shrink : 1); yScale: xScale },
            Rotation { origin.x: surface.barX + surface.barW / 2; origin.y: surface.barY + surface.barH / 2; angle: surface.fv ? surface.fv.rotation : 0 },
            Translate { x: (surface.fv ? surface.fv.dx : 0) + surface.hideShift.x; y: (surface.fv ? surface.fv.dy : 0) + surface.hideShift.y }
        ]
        // Puntero sobre la barra (estado «hover»): en el contenedor común, que lo
        // recibe también a través de los módulos y capas que tiene encima.
        HoverHandler { id: stackHover }
        TapHandler {
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            enabled: !!surface.fxEngine && !surface.editing
            gesturePolicy: TapHandler.DragThreshold
            grabPermissions: PointerHandler.CanTakeOverFromAnything | PointerHandler.ApprovesTakeOverByAnything
            onPressedChanged: if (surface.fxRun) surface.fxRun.pointer("pressed", pressed && faceHover.hovered)
            onTapped: (point, button) => surface.fxPointer(button === Qt.RightButton ? "pointer.right" : button === Qt.MiddleButton ? "pointer.middle" : tapCount === 2 ? "pointer.double" : "pointer.click", surface.pickNode(point.position))
        }
        Item {
            id: barArea
            x: surface.barX; y: surface.barY; width: surface.barW; height: surface.barH
            QtObject {
                id: faceHover
                readonly property point at: stackHover.point.position
                readonly property bool hovered: stackHover.hovered && at.x >= barArea.x && at.y >= barArea.y && at.x < barArea.x + barArea.width && at.y < barArea.y + barArea.height
            }
        }
        Repeater {
            model: surface.bar.layers
            delegate: Item {
                id: slot
                required property var modelData
                anchors.fill: parent
                visible: modelData.enabled
                z: 1
                Loader {
                    anchors.fill: parent
                    active: slot.modelData.kind === "background" || slot.modelData.kind === "content"
                    sourceComponent: slot.modelData.kind === "background" ? faceComponent : contentComponent
                }
                // Capa decorativa (con máscara de la barra si debe quedar recortada por ella).
                Item {
                    id: holder
                    anchors.fill: parent
                    visible: slot.modelData.kind !== "background" && slot.modelData.kind !== "content" && !slot.modelData.clip
                    Loader {   // sin tamaño propio: la capa conserva su ancho y alto
                        active: slot.modelData.kind !== "background" && slot.modelData.kind !== "content"
                        sourceComponent: BarLayer { spec: slot.modelData; host: surface; originX: surface.barX; originY: surface.barY }
                    }
                }
                Loader {
                    active: !!slot.modelData.clip && slot.modelData.kind !== "background" && slot.modelData.kind !== "content" && !!layerMaskLoader.item
                    x: surface.barX - surface.maskPad; y: surface.barY - surface.maskPad
                    width: surface.barW + 2 * surface.maskPad; height: surface.barH + 2 * surface.maskPad
                    sourceComponent: Item {
                        ShaderEffectSource { id: clipMask; sourceItem: layerMaskLoader.item; hideSource: true; visible: false; anchors.fill: parent }
                        ShaderEffectSource { id: clipBody; sourceItem: holder; visible: false; anchors.fill: parent
                            sourceRect: Qt.rect(surface.barX - surface.maskPad, surface.barY - surface.maskPad, width, height) }
                        MultiEffect { anchors.fill: parent; source: clipBody; maskEnabled: true; maskSource: clipMask; maskThresholdMin: .01; maskSpreadAtMin: .2 }
                    }
                }
            }
        }
    }
    Component {
        id: faceComponent
        Item {
            BarGraphic {
                id: face
                objectName: "barFace"
                x: surface.barX; y: surface.barY
                width: surface.barW; height: surface.barH
                spec: surface.faceLook
                colors: surface.colors
                resolveSource: surface.resolveSource
                playing: surface.visible
            }
            // Barra principal: borde interior, esquinas florales y decoraciones de RoryBar.
            Loader {
                active: !!surface.bar.main
                x: surface.barX; y: surface.barY
                width: surface.barW; height: surface.barH
                sourceComponent: RoryBarFrameDetails { studio: surface.studio; radius: surface.bar.appearance.shape.corners[0] }
            }
        }
    }
    Component {
        id: contentComponent
        Item {
            Item {
                id: contentBox
                x: surface.barX; y: surface.barY; width: surface.barW; height: surface.barH
                visible: !surface.contentClipped
                // Fase 5: canal «contenido» del menú (aparece después de la forma al surgir de una cápsula).
                opacity: surface.menuMode && surface.fv && typeof surface.fv.content === "number" ? surface.fv.content : 1
                Item {
                    id: content
                    anchors.fill: parent
                    anchors.margins: Math.min(surface.bar.padding, (Math.min(parent.width, parent.height) - 1) / 2)
                    readonly property bool auto: surface.bar.distribution === "auto"
                    readonly property bool stack: surface.bar.distribution === "stack"
                    Component.onCompleted: surface.contentArea = content
                    // Distribución automática: zonas inicio, centro y final.
                    // Fase 5: contenedores apilados (columna o fila) con desplazamiento si no caben.
                    Flickable {
                        id: stackFlick
                        visible: content.stack
                        anchors.fill: parent
                        clip: contentWidth > width + 1 || contentHeight > height + 1
                        contentWidth: stackCol.implicitWidth; contentHeight: stackCol.implicitHeight
                        interactive: !surface.editing && (contentHeight > height + 1 || contentWidth > width + 1)
                        boundsBehavior: Flickable.StopAtBounds
                        Component.onCompleted: { surface.stackArea = stackCol; Qt.callLater(surface.measureStack) }
                        GridLayout {
                            id: stackCol
                            columns: surface.vertical ? 1 : 999
                            columnSpacing: surface.bar.spacing; rowSpacing: surface.bar.spacing
                            width: surface.vertical ? Math.max(implicitWidth, stackFlick.width) : implicitWidth
                            BarKeyed { id: stackKeyed; values: content.stack ? surface.bar.children.filter(c => c.enabled) : [] }
                            Repeater {
                                model: stackKeyed.model
                                delegate: BarNode {
                                    required property string json
                                    required property int index
                                    node: JSON.parse(json); host: surface; orientation: surface.bar.orientation; fxIndex: index
                                    // Ancho común: el del contenedor más ancho (o el del menú si su tamaño es fijo).
                                    crossSize: surface.vertical ? Math.max(surface.stackNatural.w, stackFlick.width) : 0
                                    Layout.fillWidth: surface.vertical
                                    // Fase 6: avisa al medir (antes, un temporizador sondeaba cada 250 ms).
                                    onNaturalWChanged: Qt.callLater(surface.measureStack)
                                    onVisibleChanged: Qt.callLater(surface.measureStack)
                                }
                            }
                        }
                    }
                    BarSlot { id: startSlot; slot: "start"; host: surface; visible: content.auto
                        x: 0; y: 0
                        anchors.verticalCenter: surface.vertical ? undefined : parent.verticalCenter
                        anchors.horizontalCenter: surface.vertical ? parent.horizontalCenter : undefined }
                    BarSlot { id: centerSlot; slot: "center"; host: surface; visible: content.auto
                        anchors.centerIn: parent }
                    BarSlot { id: endSlot; slot: "end"; host: surface; visible: content.auto
                        x: surface.vertical ? (parent.width - width) / 2 : parent.width - width
                        y: surface.vertical ? parent.height - height : (parent.height - height) / 2 }
                    // Distribución manual: cada contenedor en su X/Y.
                    BarKeyed { id: manualKeyed; values: content.auto || content.stack ? [] : surface.bar.children.filter(c => c.enabled) }
                    Repeater {
                        model: manualKeyed.model
                        delegate: BarNode {
                            required property string json
                            node: JSON.parse(json); host: surface; orientation: surface.bar.orientation
                            x: node.x; y: node.y
                            crossSize: surface.vertical ? content.width : content.height
                        }
                    }
                }
            }
            Loader {
                active: surface.contentClipped && !!contentMaskLoader.item
                x: surface.barX - surface.maskPad; y: surface.barY - surface.maskPad
                width: surface.barW + 2 * surface.maskPad; height: surface.barH + 2 * surface.maskPad
                sourceComponent: Item {
                    ShaderEffectSource { id: cMask; sourceItem: contentMaskLoader.item; hideSource: true; visible: false; anchors.fill: parent }
                    ShaderEffectSource { id: cBody; sourceItem: contentBox; visible: false; anchors.fill: parent
                        sourceRect: Qt.rect(-surface.maskPad, -surface.maskPad, width, height) }
                    MultiEffect { anchors.fill: parent; source: cBody; maskEnabled: true; maskSource: cMask; maskThresholdMin: .01; maskSpreadAtMin: .2 }
                }
            }
        }
    }
    property Item contentArea: null

    // ------------------------------------------------------------ comportamientos (fase 4)
    // Motor de la barra (estados, animaciones, audio) y visibilidad avanzada.
    // Solo se crean si la barra tiene `fx`; sin él la barra es exactamente la de antes.
    property BarFxRun fxRun: null
    property BarFxBar fxBar: null
    readonly property bool wantsFx: !!fxCfg
    onWantsFxChanged: syncFx()
    function syncFx() {
        if (wantsFx && !fxRun) {
            fxRun = fxRunComponent.createObject(surface)
            fxBar = fxBarComponent.createObject(surface)
        } else if (!wantsFx && fxRun) { fxRun.destroy(); fxBar.destroy(); fxRun = null; fxBar = null }
    }
    Component {
        id: fxRunComponent
        BarFxRun {
            engine: surface.fxEngine; barId: surface.barId; nodeId: ""; kind: "bar"
            fx: surface.fxCfg; look: surface.bar.appearance
            size: ({width: surface.baseGeo.bar.width, height: surface.baseGeo.bar.height, spacing: surface.bar.spacing})
            live: surface.visible && !surface.fxSuspended; fps: surface.fxCfg ? surface.fxCfg.fps : 30
        }
    }
    Component {
        id: fxBarComponent
        BarFxBar {
            surface: surface; engine: surface.fxEngine; barId: surface.barId; bar: surface.bar; outputName: surface.output.name
            screenRect: surface.baseScreenRect
            pointerInside: stackHover.hovered
            internalPanelOpen: !surface.menuMode && surface.ownsOpenPanel
            onPointerInsideChanged: if (!pointerInside && zoneHot && mode === "click") zone(false)
        }
    }
    // Rectángulo de la barra en reposo, en coordenadas del monitor (ocultación inteligente y zonas).
    readonly property var baseScreenRect: {
        const free = bar.placement === "free"
        const sx = free ? geo.marginLeft : bar.edge === "right" ? output.width - geo.width : 0
        const sy = free ? geo.marginTop : bar.edge === "bottom" ? output.height - geo.height : 0
        const w = baseGeo.bar.width, h = baseGeo.bar.height
        return {x: sx + geo.bar.x + (geo.bar.width - w) * anchorKX, y: sy + geo.bar.y + (geo.bar.height - h) * anchorKY, width: w, height: h}
    }
    readonly property bool fxMoving: (!!fxRun && fxRun.animating) || (!!fxBar && fxBar.moving)
    onFvChanged: if (!fxMoving) queueInput()
    // Desplazamiento de la animación de ocultación (hacia su borde).
    readonly property point hideShift: {
        if (!fxBar || fxBar.slide <= 0) return Qt.point(0, 0)
        const k = fxBar.slide, far = bar.placement === "edge" ? bar.margin + 6 : 24
        if (bar.placement === "free") return Qt.point(0, (barH + far) * k)
        return bar.edge === "top" ? Qt.point(0, -(barY + barH + 6) * k) : bar.edge === "bottom" ? Qt.point(0, (height - barY + 6) * k)
            : bar.edge === "left" ? Qt.point(-(barX + barW + 6) * k, 0) : Qt.point((width - barX + 6) * k, 0)
    }
    // Matriz del estado visual de la barra (para la región de entrada).
    function fxMatrix() {
        const cx = barX + barW / 2, cy = barY + barH / 2
        const s = fv ? fv.scale : 1, r = fv ? fv.rotation : 0, dx = (fv ? fv.dx : 0) + hideShift.x, dy = (fv ? fv.dy : 0) + hideShift.y
        return G.multiply(G.translate(cx + dx, cy + dy), G.multiply(G.rotate(r), G.multiply(G.scale(s, s), G.translate(barX - cx, barY - cy))))
    }
    // Rectángulo que cubre la barra en cualquier punto de su animación.
    function fxUnion() {
        const pad = 6, s = Math.max(1, fv ? fv.scale : 1)
        const w = geo.bar.width * s + 2 * pad, h = geo.bar.height * s + 2 * pad
        const dx = fv ? fv.dx : 0, dy = fv ? fv.dy : 0
        return {x: Math.floor(Math.max(0, geo.bar.x + geo.bar.width / 2 - w / 2 + Math.min(0, dx))), y: Math.floor(Math.max(0, geo.bar.y + geo.bar.height / 2 - h / 2 + Math.min(0, dy))),
            width: Math.ceil(w + Math.abs(dx)), height: Math.ceil(h + Math.abs(dy))}
    }
    // Hueco entre la barra y el borde: el puntero en él la mantiene visible.
    function gapRect() {
        if (bar.edge === "bottom") return {x: Math.floor(barX), y: Math.floor(barY), width: Math.ceil(barW), height: Math.ceil(height - barY)}
        if (bar.edge === "top") return {x: Math.floor(barX), y: 0, width: Math.ceil(barW), height: Math.ceil(barY + barH)}
        if (bar.edge === "left") return {x: 0, y: Math.floor(barY), width: Math.ceil(barX + barW), height: Math.ceil(barH)}
        return {x: Math.floor(barX), y: Math.floor(barY), width: Math.ceil(width - barX), height: Math.ceil(barH)}
    }
    // Lo que puede crecer la barra por la ampliación tipo dock de su contenido.
    function magnifyReach(b) {
        let w = 0, h = 0
        const thick = b.orientation === "vertical" ? b.width : b.height
        const look = m => { if (!m || !m.enabled) return; w = Math.max(w, (m.max - 1) * thick * (m.count + 1)); h = Math.max(h, (m.max - 1) * thick + m.lift) }
        E.walk(b, n => { if (n.fx) look(n.fx.magnify) })
        E.walkElements(b, e => { if (e.fx) look(e.fx.magnify) })
        return b.orientation === "vertical" ? {w: h, h: w} : {w: w, h: h}
    }
    // Nodos que deben recibir el puntero por sus comportamientos (estados hover/
    // presionado o reglas con eventos de puntero sobre ellos).
    readonly property var fxHotIds: {
        const out = []
        if (!fxEngine) return out
        const own = x => { if (x.fx && x.fx.states.some(st => st.id === "hover" || st.id === "pressed")) out.push(x.id) }
        E.walk(bar, own); E.walkElements(bar, own)
        for (const b of store.bars) if (b.fx) for (const r of b.fx.rules) {
            const ev = F.eventOf(r.when.event)
            if (!r.enabled || !ev || !ev.source || r.when.source === "" || r.when.source === "@bar") continue
            const key = fxEngine.resolve(r.when.source, b.id).split("/")
            if (key[0] === barId) out.push(key[1])
        }
        return out
    }
    function fxHot(id) { return fxHotIds.indexOf(id) >= 0 }
    // Eventos del puntero hacia el motor (solo los que llegan a la barra).
    function fxPointer(type, nodeId) { if (fxEngine && !editing) fxEngine.emit({type: type, bar: barId, source: nodeId || "@bar"}) }
    function pickNode(pos) {
        for (const id of fxHotIds) {
            const it = nodeItems[id]
            if (!it || !it.visible) continue
            const p = it.mapFromItem(stack, pos.x, pos.y)
            if (p.x >= 0 && p.y >= 0 && p.x < it.width && p.y < it.height) return id
        }
        return "@bar"
    }
    readonly property bool fxPointerIn: faceHover.hovered
    onFxPointerInChanged: { fxPointer(fxPointerIn ? "pointer.enter" : "pointer.leave", "@bar"); if (fxRun) fxRun.pointer("hover", fxPointerIn); if (fxEngine) fxEngine.barHover(barId, stackHover.hovered) }
    // Zonas de activación (superficies propias; solo mientras hacen falta).
    // Se cargan bajo demanda (como los menús): sin zonas no hay ninguna superficie extra.
    Loader {
        id: zonesLoader
        readonly property bool want: !!surface.fxBar && !surface.editing && ((surface.fxBar.managed && surface.fxBar.usesZones) || surface.showZones)
        onWantChanged: if (want) setSource(Qt.resolvedUrl("BarFxZones.qml"), {ctl: surface.fxBar, screen: surface.output}); else source = ""
        Binding { target: zonesLoader.item; property: "showing"; value: surface.showZones; when: !!zonesLoader.item }
    }
    readonly property bool showZones: !!fxBar && !!store.fxShowZones && store.fxShowZones === barId
    readonly property real contentWidth: contentArea ? contentArea.width : 0
    readonly property real contentHeight: contentArea ? contentArea.height : 0

    // ------------------------------------------------------------ edición directa
    Loader {
        id: editLoader
        anchors.fill: parent
        z: 10
        active: surface.editing
        sourceComponent: BarEditOverlay { surface: surface; store: surface.store }
    }

    // Captura de clics del modo «elegir» (otro editor abierto): por encima de todo.
    MouseArea {
        objectName: "barPickArea"
        x: surface.barX; y: surface.barY; width: surface.barW; height: surface.barH
        z: 100
        visible: surface.picking
        enabled: surface.picking
        hoverEnabled: true
        acceptedButtons: Qt.AllButtons
        cursorShape: Qt.PointingHandCursor
        onClicked: mouse => {
            if (mouse.button !== Qt.LeftButton) return
            const p = mapToItem(null, mouse.x, mouse.y)
            EditBus.select(deskAdapter.component, [surface.pickNodeAt(p.x, p.y)], false, surface.output, deskAdapter)
        }
        onWheel: wheel => wheel.accepted = true
    }

    // ------------------------------------------------------------ acciones de los módulos (fase 3)
    // Vocabulario cerrado (BarModules.actions): nunca órdenes de terminal.
    property bool menuUsed: false
    readonly property var menuHost: menuLoader.item
    // Se carga bajo demanda (la primera vez que un módulo abre un menú).
    Loader { id: menuLoader; active: surface.menuUsed; Component.onCompleted: setSource(Qt.resolvedUrl("BarMenuHost.qml"), {surface: surface}) }
    function openMenu(page, item) {
        menuUsed = true
        if (menuLoader.item) menuLoader.item.open(page, item)
    }
    function stepWorkspace(delta) {
        const list = Hyprland.workspaces.values.filter(w => w.id > 0 && (!monitor || w.monitor === monitor)).sort((a, b) => a.id - b.id)
        const cur = Hyprland.focusedWorkspace
        const i = list.findIndex(w => w === cur)
        const next = list[i + delta]
        if (next) next.activate()
        else if (delta > 0 && cur) Hyprland.dispatch("hl.dsp.focus({ workspace = " + (cur.id + 1) + " })")
    }
    function goWorkspace(n) {
        const w = Hyprland.workspaces.values.find(x => x.id === n)
        if (w) w.activate(); else Hyprland.dispatch("hl.dsp.focus({ workspace = " + n + " })")
    }
    property string lastAction: ""      // para las pruebas
    property int actionCount: 0
    function runAction(a, item, w) {
        if (!a || a.do === "none" || editing || picking) return
        lastAction = a.do + (a.arg ? ":" + a.arg : ""); actionCount++
        // Fase 5: menús personalizados, navegación y listas.
        if (menuAction(a, item)) return
        // Servicios simulados: nada llega al sistema (se registra la acción y se simula su efecto).
        if (simulating) { if (store.menuSim) store.menuSim.action(a.do, a.arg); afterAction(a); return }
        const hub = store.dataHub, step = w && w.settings ? w.settings.step : 5
        const audio = services ? services.audio : null, mic = services ? services.microphone : null
        const id = a.do
        if (id.indexOf("menu:") === 0) {
            const page = id.slice(5)
            if (page === "center") { toggleCenter(!centerOpen); return }
            openMenu(page, item)
            return
        }
        if (id.indexOf("session:") === 0) { menuUsed = true; if (menuLoader.item) menuLoader.item.confirm(id, item); return }
        switch (id) {
        case "toggle:wifi": if (services) services.toggleWifi(); break
        case "toggle:bluetooth": if (services) services.toggleBluetooth(); break
        case "toggle:mute": if (audio) audio.muted = !audio.muted; break
        case "toggle:micmute": if (mic) mic.muted = !mic.muted; break
        case "volume:up": case "volume:down": if (audio) audio.volume = Math.max(0, Math.min(1, audio.volume + (id === "volume:up" ? step : -step) / 100)); break
        case "mic:up": case "mic:down": if (mic) mic.volume = Math.max(0, Math.min(1, mic.volume + (id === "mic:up" ? step : -step) / 100)); break
        case "brightness:up": case "brightness:down": if (hub) hub.setBrightness(id === "brightness:up" ? step : -step); break
        case "power:next": if (hub) hub.nextProfile(); break
        case "updates:check": if (services && services.updates) services.updates.check(); break
        case "workspace:next": stepWorkspace(1); break
        case "workspace:prev": stepWorkspace(-1); break
        case "workspace:go": if (/^[1-9][0-9]{0,2}$/.test(a.arg)) goWorkspace(Number(a.arg)); break
        case "media:toggle": case "media:next": case "media:prev": if (hub) hub.mediaAction(id.slice(6)); break
        case "rory:chat": if (store.rory && store.rory.openChat) store.rory.openChat(); break
        case "eq:open": Quickshell.execDetached(["easyeffects"]); break
        case "studio:open": if (studio && studio.home) studio.home(null); break
        case "bar:toggle": if (a.arg) store.toggleRuntimeHidden(a.arg); break
        case "fx:signal": if (fxEngine && a.arg) fxEngine.sendSignal(a.arg, barId, false); break
        case "launch": { const d = a.arg ? DesktopEntries.byId(a.arg) ?? DesktopEntries.heuristicLookup(a.arg) : null; if (d) d.execute(); break }
        }
        afterAction(a)
    }

    // ------------------------------------------------------------ menús personalizados (fase 5)
    readonly property var menuManager: store.menuManager ?? null
    // Abrir/cerrar menús personalizados (desde barras y menús), páginas, plegado y listas.
    function menuAction(a, item) {
        const id = a.do
        const mm = menuManager
        switch (id) {
        case "menu:open": case "menu:toggle":
            if (!mm || !a.arg) return true
            if (id === "menu:toggle") mm.toggle(a.arg, {surface: surface, item: item}); else mm.open(a.arg, {surface: surface, item: item})
            return true
        case "menu:close": if (menuMode && mm) mm.close(barId, "acción «cerrar»"); return true
        case "menu:close-all": if (mm) { if (menuMode) mm.closeChain(barId, "acción «cerrar todo»"); else mm.closeAll(false) } return true
        case "menu:back": menuBack(); return true
        case "menu:page": setPage(a.arg, true); return true
        case "menu:fold": if (a.arg) toggleFold(a.arg); return true
        case "menu:pin": if (menuMode && mm) mm.pin(barId); return true
        case "notifications:clear": if (simulating) store.menuSim.clearNotifications(); else if (store.dataHub) store.dataHub.clearNotifications(); afterAction(a); return true
        }
        if (id.indexOf("item:") === 0) return true    // solo dentro de una plantilla de lista (BarRepeat)
        if (simulating && (id.indexOf("menu:") === 0 || id.indexOf("session:") === 0)) { if (store.menuSim) store.menuSim.action(id, a.arg); return true }
        return false
    }
    // «Cerrar tras una acción»: tras una acción real (no la navegación del propio menú).
    function afterAction(a) {
        if (!menuMode || !config || !config.menu.close.afterAction || !menuManager) return
        if (a && /^menu:(back|page|fold|pin)$/.test(a.do)) return
        if (inst && inst.pinned) return
        menuManager.closeChain(barId, "tras una acción")
    }
    // Controles: valor nuevo hacia el servicio (real o simulado). "" = enviado.
    function setControl(target, v, item, ms) {
        if (editing) return ""
        if (target === "menu.page") { setPage(String(v), true); return "" }
        if (target === "menu.search") { menuSearch = String(v).slice(0, 200); return "" }
        if (!hub || !hub.setValue) return "No disponible"
        const r = hub.setValue(target, v, item, ms)
        if (!r && target !== "media.progress") afterControl()
        return r
    }
    function afterControl() {}
    // Elemento de una lista dinámica: activar, acción secundaria, descartar, acción anunciada.
    function itemAction(kind, item, arg, listId) {
        if (editing || !hub || !hub.itemAction) return
        const r = hub.itemAction(item, kind, arg)
        if (r) { lastItemError = r; itemErrorTimer.restart(); return }
        if (fxEngine) fxEngine.emit({type: "menu.item", bar: barId, source: "@bar", value: listId, sim: simulating})
        afterAction({do: "item:" + kind})
    }
    property string lastItemError: ""
    Timer { id: itemErrorTimer; interval: 4000; onTriggered: surface.lastItemError = "" }
    // Estado en memoria del menú abierto (nunca se guarda).
    property string menuPageOwn: ""
    readonly property string menuPage: menuEdit && store.menuEditPage && config && config.menu.pages.some(p => p.id === store.menuEditPage) ? store.menuEditPage
        : menuPageOwn || (config && config.menu ? config.menu.start : "")
    readonly property var menuPages: config && config.menu ? config.menu.pages : []
    property var pageHistory: []
    property string menuSearch: ""
    property var folds: ({})
    function setPage(id, remember) {
        if (!config || !config.menu || !config.menu.pages.some(p => p.id === id) || id === menuPage) return
        if (remember) pageHistory = pageHistory.concat([menuPage]).slice(-12)
        menuPageOwn = id
    }
    function menuBack() {
        if (pageHistory.length) { const p = pageHistory[pageHistory.length - 1]; pageHistory = pageHistory.slice(0, -1); menuPageOwn = p; return }
        if (menuMode && inst && inst.chain.length && menuManager) menuManager.close(barId, "volver")
    }
    function isFolded(id, defClosed) { return folds[id] !== undefined ? folds[id] : defClosed }
    function toggleFold(id) {
        const n = config ? E.find(config, id) : null
        if (!n) return
        const next = Object.assign({}, folds); next[id] = !isFolded(id, n.fold === "closed"); folds = next
        queueInput()
    }
    property int popups: 0                    // desplegables abiertos (toda la superficie recibe el puntero)
    onPopupsChanged: queueInput()

    // Colocación: tamaño según el contenido, junto a lo que lo abrió, dentro de la zona útil.
    property Item stackArea: null
    // Medida diferida (no es un binding): el tamaño del menú depende del contenido
    // y el contenido del ancho del menú; medir tras cada cambio evita el bucle.
    property var stackNatural: ({w: 0, h: 0, iw: 0})
    function measureStack() {
        if (!stackArea) return
        let w = 0
        for (let i = 0; i < stackArea.children.length; i++) { const it = stackArea.children[i]; if (it.visible && it.naturalW !== undefined) w = Math.max(w, it.naturalW) }
        const n = {w: Math.ceil(w), h: Math.ceil(stackArea.implicitHeight), iw: Math.ceil(stackArea.implicitWidth)}
        if (n.w !== stackNatural.w || n.h !== stackNatural.h || n.iw !== stackNatural.iw) stackNatural = n
    }
    Connections {
        target: surface.stackArea
        function onImplicitHeightChanged() { Qt.callLater(surface.measureStack) }
        function onImplicitWidthChanged() { Qt.callLater(surface.measureStack) }
        function onChildrenChanged() { Qt.callLater(surface.measureStack) }
    }
    // Fase 6: sin sondeo continuo; una medida extra al hacerse visible y otra al cambiar el contenido.
    onVisibleChanged: if (visible && menuMode) Qt.callLater(measureStack)
    readonly property var contentNatural: !config ? null : config.distribution === "stack"
        ? (config.orientation === "vertical" ? {w: stackNatural.w + 2 * config.padding, h: stackNatural.h + 2 * config.padding} : {w: stackNatural.iw + 2 * config.padding, h: stackNatural.h + 2 * config.padding})
        : {w: config.width, h: config.height}
    readonly property var reservedArea: { const r = monitor && monitor.lastIpcObject ? monitor.lastIpcObject.reserved : null; return Array.isArray(r) ? r : [0, 0, 0, 0] }
    readonly property var usable: Menu.usableArea(output.width, output.height, reservedArea)
    readonly property var menuSize: menuMode && config && config.menu ? Menu.fitSize(config, contentNatural, usable) : ({w: 0, h: 0, scroll: false})
    readonly property var menuPlace: menuMode && config && config.menu && inst ? Menu.place(config.menu, menuSize, inst.anchor, inst.barRect, usable, config.anchor, {x: config.x, y: config.y}) : null
    readonly property var menuEff: {
        if (!menuMode || !config || !config.menu) return null
        const p = menuPlace || {x: 0, y: 0, place: "screen-center"}
        const out = Object.assign({}, config, {placement: "free", anchor: "top-left", x: p.x, y: p.y, width: menuSize.w, height: menuSize.h, stacking: "top", reserve: false})
        if (!menuEdit) out.fx = Menu.openFx(config, inst ? inst.anchor : null, menuSize, p.place)
        else delete out.fx
        return out
    }
    // Edición en el escritorio: lo que se mueve se guarda como desplazamiento del menú.
    function toDoc(b) {
        if (!menuMode || !config) return b
        const d = E.copy(config), eff = menuEff
        for (const k in b) if (["placement", "anchor", "x", "y", "width", "height", "stacking", "reserve", "fx"].indexOf(k) < 0) d[k] = E.copy(b[k])
        d.x = config.x + Math.round(b.x - eff.x); d.y = config.y + Math.round(b.y - eff.y)
        if (b.width !== eff.width || b.height !== eff.height) { d.width = Math.round(b.width); d.height = Math.round(b.height); if (d.menu.size.mode === "content") d.menu.size.mode = "fixed" }
        return d
    }
    // ¿Es el último menú abierto de su cadena? (recibe el teclado, el clic exterior y Esc)
    readonly property bool menuTop: menuMode && !!menuManager && !menuManager.instances.some(i => !i.closing && i.chain.indexOf(barId) >= 0)
    // Apertura y cierre con el motor de la fase 4 (interrumpibles desde el valor visible).
    function menuStart() {
        if (menuManager) menuManager.registerSurface(menuId, surface)
        Qt.callLater(menuOpenFx)
    }
    function menuOpenFx() {
        if (!fxRun) { if (menuMode && wantsFx) Qt.callLater(menuOpenFx); return }
        fxRun.recompute(true)
        fxRun.unclaim("menu:close")
        fxRun.claim("menu:open", "normal", 5, 0, "restore", false)
    }
    function menuReopen() { if (fxRun) { fxRun.unclaim("menu:close"); fxRun.claim("menu:open", "normal", 5, 0, "restore", false) } leaveTimer.stop() }
    function menuCloseTime() { return config && config.menu && fxRun ? Menu.closeTime(config.menu) : 0 }
    readonly property bool menuClosing: !!inst && inst.closing
    onMenuClosingChanged: if (menuClosing && fxRun) { fxRun.unclaim("menu:open"); fxRun.claim("menu:close", Menu.closedState, 1000, 0, "restore", false) }
    // Cierre por clic exterior: el último menú de la cadena agarra el foco con su
    // cadena y la barra de origen; un clic en cualquier otro sitio cierra la cadena.
    readonly property var grabWindows: {
        if (!menuMode || !menuManager || !inst) return [surface]
        const out = [surface]
        for (const id of inst.chain) { const s = menuManager.surfaces[id]; if (s) out.push(s) }
        const from = inst.fromBar ? store.surfaces.find(x => x.barId === inst.fromBar && x.output === output) : null
        if (from) out.push(from)
        return out
    }
    // Al cerrarse un submenú (que tenía el teclado), el compositor devuelve el foco
    // y puede limpiar la captura recién activada del menú padre: esa limpieza
    // inmediata no es un clic exterior; se ignora y la captura se vuelve a armar.
    property bool regrab: false
    property real grabSince: 0
    HyprlandFocusGrab {
        id: focusGrab
        windows: surface.grabWindows
        active: surface.menuMode && !!surface.config && surface.config.menu.close.outside && surface.menuTop && !!surface.inst && !surface.inst.closing && !surface.inst.pinned && !surface.editing && surface.visible && !surface.regrab
        onActiveChanged: if (active) surface.grabSince = Date.now()
        onCleared: {
            if (!surface.menuManager || !surface.inst || surface.inst.closing) return
            if (Date.now() - surface.grabSince < 400) {
                surface.menuManager.note("Captura de foco limpiada al activarse (cambio de foco del compositor): se vuelve a armar.")
                surface.regrab = true
                Qt.callLater(() => surface.regrab = false)
                return
            }
            surface.menuManager.closeChain(surface.barId, "clic exterior (captura de foco)")
        }
    }
    Shortcut {
        sequence: "Escape"
        context: Qt.WindowShortcut
        enabled: surface.menuMode && !!surface.config && surface.config.menu.close.escape && surface.menuTop && !surface.editing
        onActivated: if (surface.menuManager) surface.menuManager.close(surface.barId, "Esc")
    }
    // Retirar el puntero: se cierra tras el retraso de cierre, salvo que vuelva (o
    // esté sobre lo que lo abrió): el puntero puede viajar del módulo al menú.
    readonly property bool pointerOnMenu: stackHover.hovered
    property bool triggerHovered: false
    onPointerOnMenuChanged: { if (!menuMode) return; if (pointerOnMenu) leaveTimer.stop(); else if (config && config.menu.close.leave && !triggerHovered) leaveTimer.restart() }
    Timer {
        id: leaveTimer
        interval: surface.config && surface.config.menu ? Math.max(120, surface.config.menu.delays.close) : 300
        onTriggered: if (surface.menuMode && !surface.pointerOnMenu && surface.inst && !surface.inst.pinned && surface.menuManager) surface.menuManager.close(surface.barId, "puntero fuera")
    }
    // Lo que abrió el menú avisa de que el puntero salió de él (acción «puntero encima»).
    function triggerLeft(a) {
        if (!a || (a.do !== "menu:open" && a.do !== "menu:toggle") || !menuManager) return
        const s = menuManager.surfaces[a.arg]
        if (s && s.leaveFromTrigger) s.leaveFromTrigger()
    }
    function leaveFromTrigger() { if (menuMode && config && config.menu.close.leave && !pointerOnMenu) leaveTimer.restart() }
    // Cierre automático (temporizador) mientras no tenga el puntero encima.
    Timer {
        interval: surface.config && surface.config.menu ? Math.max(500, surface.config.menu.close.timeout) : 1000
        running: surface.menuMode && !!surface.config && surface.config.menu.close.timeout > 0 && !surface.pointerOnMenu && !!surface.inst && !surface.inst.closing && !surface.inst.pinned && !surface.editing
        onTriggered: if (surface.menuManager) surface.menuManager.close(surface.barId, "tiempo de cierre")
    }
    // Fondo modal (opcional): oscurece la pantalla y recibe sus clics (cerrar).
    // Es una superficie VISIBLE a pantalla completa: solo con «modal» activado.
    Loader {
        id: modalLoader
        readonly property bool want: surface.menuMode && !!surface.config && surface.config.menu.modal && !surface.editing
        onWantChanged: if (want) setSource(Qt.resolvedUrl("BarMenuBackdrop.qml"), {surface: surface}); else source = ""
        Component.onCompleted: if (want) setSource(Qt.resolvedUrl("BarMenuBackdrop.qml"), {surface: surface})
    }
    // Coordenadas en el monitor (para colocar menús junto a lo que los abre).
    function windowOrigin() {
        if (bar.placement === "free") return Qt.point(geo.marginLeft, geo.marginTop)
        return Qt.point(bar.edge === "right" ? output.width - geo.width : 0, bar.edge === "bottom" ? output.height - geo.height : 0)
    }
    function itemScreenRect(item) {
        if (!item || !item.mapToItem) return screenBarRect()
        const o = windowOrigin(), p = item.mapToItem(stack, 0, 0)
        return {x: o.x + p.x, y: o.y + p.y, width: item.width, height: item.height}
    }
    function screenBarRect() { const o = windowOrigin(); return {x: o.x + barX, y: o.y + barY, width: barW, height: barH} }
    function opensMenu(id) { return Menu.menuRefs(bar).indexOf(id) >= 0 }
    function opensMenuRect(id) {
        let hit = null
        const look = acts => !!acts && Object.keys(acts).some(k => acts[k] && (acts[k].do === "menu:open" || acts[k].do === "menu:toggle") && acts[k].arg === id)
        E.walk(bar, n => { if (!hit && look(n.actions) && nodeItems[n.id]) hit = nodeItems[n.id] })
        if (!hit) E.walkElements(bar, e => { if (!hit && look(e.actions) && nodeItems[e.id]) hit = nodeItems[e.id] })
        return hit ? itemScreenRect(hit) : screenBarRect()
    }

    // Calendario del módulo de reloj: ventana emergente real, no una superficie grande.
    PopupWindow {
        id: calendar
        visible: surface.calendarOpen
        anchor.item: barArea
        readonly property int side: surface.bar.placement === "edge" ? ({top: Edges.Bottom, bottom: Edges.Top, left: Edges.Right, right: Edges.Left})[surface.bar.edge] : Edges.Top
        anchor.edges: side
        anchor.gravity: side
        implicitWidth: 292; implicitHeight: 250
        color: "transparent"
        Rectangle {
            anchors.fill: parent
            color: "#261b23"; border.color: surface.look.border; radius: 9
            property date date: new Date()
            id: cal
            function navigate(delta) { date = new Date(date.getFullYear(), date.getMonth() + delta, 1) }
            ColumnLayout {
                anchors.fill: parent; anchors.margins: 8
                RowLayout {
                    StudioToolButton { text: "‹"; onClicked: cal.navigate(-1) }
                    Label { Layout.fillWidth: true; text: Qt.formatDate(cal.date, "MMMM yyyy"); color: surface.look.textColor }
                    StudioToolButton { text: "›"; onClicked: cal.navigate(1) }
                    StudioToolButton { text: "×"; onClicked: surface.calendarOpen = false }
                }
                DayOfWeekRow { Layout.fillWidth: true; delegate: Label { required property string shortName; text: shortName; color: surface.look.textColor; horizontalAlignment: Text.AlignHCenter } }
                MonthGrid {
                    Layout.fillWidth: true; Layout.fillHeight: true
                    month: cal.date.getMonth(); year: cal.date.getFullYear()
                    delegate: Label {
                        required property var model
                        text: model.day
                        color: model.today ? "#ff98b7" : surface.look.textColor
                        opacity: model.month === cal.date.getMonth() ? 1 : .45
                        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                    }
                }
            }
        }
    }
}
