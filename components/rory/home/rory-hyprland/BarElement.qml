pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import Quickshell
import "BarEngine.js" as E
import "BarGraphics.js" as G
import "BarData.js" as D
import "BarModules.js" as M
import "BarFx.js" as F

// Rory Bar Studio · fase 3 · un elemento dentro de un módulo.
// Resuelve sus datos (texto con variables, condición de visibilidad, vínculos
// valor → propiedad, iconos según el estado) y lo dibuja:
//   forma, imagen y texto → BarLayer (fase 2: forma, relleno, contorno, efectos, recortes)
//   grupo                 → sus elementos, con la transformación del grupo
//   icono, indicador, lista, Rory y visualizador → dibujo propio + apariencia de la fase 2
// Solo recibe el puntero si «recibe el puntero» está activo y tiene acciones
// (las listas, además, sus propias interacciones). Lo decorativo lo deja pasar.
Item {
    id: el
    required property var spec
    required property var view                  // BarWidget
    property bool flowing: false                // en fila/columna: X/Y desplazan desde su sitio
    property string fxParent: ""                // módulo o grupo que lo contiene (herencia de estados)
    property int fxIndex: 0
    readonly property var fv: fxRun ? fxRun.v : null
    readonly property var values: view.values
    readonly property var colors: view.host.colors
    // Controles multimedia que el reproductor no admite: ocultos (o atenuados).
    readonly property var mediaCaps: ({"media:toggle": "canPlay", "media:next": "canNext", "media:prev": "canPrev"})
    readonly property bool unsupported: {
        for (const s of M.actionSlots) {
            const cap = mediaCaps[spec.actions[s].do]
            if (cap && !D.value(values, "media." + cap)) return true
        }
        return false
    }
    readonly property bool shown: spec.enabled && D.test(spec.bind.visible, values) && !(unsupported && spec.bind.hideUnsupported)
        && (!fv || fv.show > 0) && (!view.fxHide || view.fxHide.indexOf(spec.id) < 0)
    // Fase 5: controles, calendario, listas dinámicas y paneles reciben el puntero por sí mismos.
    readonly property bool selfInput: ["control", "calendar", "repeat", "panel"].indexOf(spec.kind) >= 0 && !(spec.kind === "control" && spec.control.type === "separator" && !M.hasActions(spec.actions))
    readonly property bool hot: spec.interactive && (M.hasActions(spec.actions) || selfInput) && !unsupported
    property string ctlState: ""                // estado del control (hover, pressed, active, disabled, focus, pending, error)
    property var memo: ({})
    // Fase 4: la transformación animada se aplica sin recalcular el elemento;
    // tamaño y apariencia solo cuando cambian (clave de texto).
    readonly property string fxShapeKey: F.shapeKey(fv)
    property var fxShapeV: null
    onFxShapeKeyChanged: fxShapeV = fxShapeKey === "" ? null : fv
    readonly property real fxDx: fv ? fv.dx || 0 : 0
    readonly property real fxDy: fv ? fv.dy || 0 : 0
    readonly property real fxRot: fv ? fv.rotation || 0 : 0
    readonly property real fxScale: fv && typeof fv.scale === "number" ? fv.scale : 1
    readonly property real fxOpacity: fv ? (typeof fv.opacity === "number" ? fv.opacity : 1) * fv.show * (typeof fv.content === "number" ? fv.content : 1) : 1
    // Elemento resuelto: estado (puntero encima) + vínculos + texto.
    readonly property var rs: {
        const hovered = spec.interactive ? ownHover.hovered : view.hovered
        const f = fxShapeV
        const cs = ctlState && spec.states[ctlState] ? ctlState : ""
        const needs = spec.bind.props.length || spec.kind === "text" || spec.bind.image || (hovered && spec.states.hover) || f || cs
        if (!needs) return spec
        const o = E.copy(spec)
        if (f) {   // fase 4: tamaño y apariencia temporales (la transformación va aparte)
            if (f.width !== null && f.width !== undefined) o.width = f.width
            if (f.height !== null && f.height !== undefined) o.height = f.height
            o.appearance = F.applyLook(o.appearance, f)
        }
        if (hovered && spec.states.hover) o.appearance = F.applyLook(E.resolve(spec, "hover"), f)
        if (cs) o.appearance = F.applyLook(E.resolve(spec, cs), f)
        spec.bind.props.forEach((b, i) => {
            const m = el.memo[i] || (el.memo[i] = {})
            const v = D.bindValue(b, values, m)
            if (v !== undefined) E.setPath(o, b.target, v)
        })
        if (spec.kind === "text") o.text.text = D.format(spec.text.text, values, spec.bind.text)
        if (spec.bind.image && o.image) o.image.resource = D.value(values, spec.bind.image) || ""
        if (unsupported) o.opacity = o.opacity * .35
        return o
    }
    // Ancho del texto medido (texto con ancho automático en fila/columna).
    TextMetrics {
        id: metrics
        font.family: el.spec.kind === "text" ? el.spec.text.family : ""
        font.pixelSize: el.spec.kind === "text" ? el.rs.text.size : 12
        font.weight: el.spec.kind === "text" ? el.spec.text.weight : 400
        font.italic: el.spec.kind === "text" && el.spec.text.italic
        font.letterSpacing: el.spec.kind === "text" ? el.spec.text.spacing : 0
        text: el.spec.kind === "text" ? el.rs.text.text.split("\n").reduce((a, b) => a.length >= b.length ? a : b, "") : ""
    }
    readonly property bool autoText: flowing && spec.kind === "text" && spec.bind.text.autoWidth
    readonly property real boxW: autoText ? Math.ceil(metrics.advanceWidth + 2) : rs.width
    readonly property real boxH: rs.height
    // En fila/columna el hueco que ocupa; en manual, toda la superficie del módulo.
    visible: shown
    implicitWidth: flowing ? boxW : 0
    implicitHeight: flowing ? boxH : 0
    width: flowing ? boxW : view.width
    height: flowing ? boxH : view.height
    readonly property var drawSpec: autoText ? Object.assign({}, rs, {width: boxW}) : rs
    // Zona de entrada (solo si recibe el puntero): rectángulo envolvente del elemento transformado.
    readonly property bool fxHot: !!view.host.fxHot && view.host.fxHot(spec.id)
    function hitRect(target) {
        if (!visible || !(hot || fxHot || (spec.kind === "list" && spec.enabled))) return null
        const m = G.multiply(G.translate(0, 0), G.boxMatrix(drawSpec))
        const pts = [[0, 0], [drawSpec.width, 0], [drawSpec.width, drawSpec.height], [0, drawSpec.height]].map(p => { const q = G.apply(m, p[0], p[1]); return mapToItem(target, q[0], q[1]) })
        const xs = pts.map(p => p.x), ys = pts.map(p => p.y)
        let x = Math.floor(Math.min.apply(null, xs)), y = Math.floor(Math.min.apply(null, ys))
        let w = Math.ceil(Math.max.apply(null, xs)) - x, h = Math.ceil(Math.max.apply(null, ys)) - y
        // Lista con ampliación tipo dock: los iconos crecen fuera del elemento.
        const mg = spec.fx && spec.fx.magnify && spec.fx.magnify.enabled ? spec.fx.magnify : null
        if (mg && spec.kind === "list") {
            const grow = Math.ceil((mg.max - 1) * spec.list.size + mg.lift), side = Math.ceil((mg.max - 1) * spec.list.size * (mg.count + 1) / 2)
            x -= side; w += 2 * side; y -= grow; h += 2 * grow
        }
        return {x: x, y: y, width: w, height: h}
    }
    // Registro en la superficie para el editor del escritorio (marcos y selección).
    readonly property var surfaceHost: view && view.host && view.host.registerNode ? view.host : null
    Component.onCompleted: { if (surfaceHost) surfaceHost.registerNode(spec.id, el); syncFx() }
    Component.onDestruction: if (surfaceHost) surfaceHost.unregisterNode(spec.id, el)
    onVisibleChanged: view.queueInput()
    onHotChanged: view.queueInput()

    Item {   // zona propia del elemento (puntero encima)
        x: el.rs.x + el.fxDx; y: el.rs.y + el.fxDy; width: el.rs.width; height: el.rs.height
        HoverHandler { id: ownHover; enabled: el.spec.interactive || el.fxHot; onHoveredChanged: el.fxHover(hovered) }
        TapHandler {
            enabled: el.fxHot && !el.view.host.editing
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            grabPermissions: PointerHandler.ApprovesTakeOverByAnything
            onPressedChanged: { if (el.fxRun) el.fxRun.pointer("pressed", pressed); el.view.host.fxPointer(pressed ? "pointer.press" : "pointer.release", el.spec.id) }
            onTapped: (point, button) => el.view.host.fxPointer(button === Qt.RightButton ? "pointer.right" : button === Qt.MiddleButton ? "pointer.middle" : tapCount === 2 ? "pointer.double" : "pointer.click", el.spec.id)
        }
    }
    function fxHover(on) {
        if (fxRun) fxRun.pointer("hover", on)
        if (fxHot && view.host.fxPointer) view.host.fxPointer(on ? "pointer.enter" : "pointer.leave", spec.id)
    }
    // ------------------------------------------------------------ comportamiento (fase 4)
    property BarFxRun fxRun: null
    readonly property bool wantsFx: !!spec.fx && !!view.host.fxEngine
    onWantsFxChanged: syncFx()
    function syncFx() {
        if (wantsFx && !fxRun) fxRun = fxComponent.createObject(el)
        else if (!wantsFx && fxRun) { fxRun.destroy(); fxRun = null }
    }
    Component {
        id: fxComponent
        BarFxRun {
            engine: el.view.host.fxEngine; barId: el.view.host.barId; nodeId: el.spec.id
            parentKey: el.view.host.fxEngine ? el.view.host.fxEngine.keyOf(el.view.host.barId, el.fxParent) : ""
            kind: "element"; fx: el.spec.fx ?? null; look: el.spec.appearance
            size: ({width: el.spec.width, height: el.spec.height}); live: el.visible && el.view.host.visible; staggerIndex: el.fxIndex
            fps: el.view.host.fxCfg ? el.view.host.fxCfg.fps : 30
        }
    }
    // Capas de la fase 2 tal cual (con su propia transformación).
    Loader {
        active: ["shape", "image", "text"].indexOf(el.spec.kind) >= 0
        sourceComponent: BarLayer { spec: el.drawSpec; host: el.view.layerHost; originX: 0; originY: 0 }
    }
    // Resto: caja con la misma transformación que BarLayer.
    Item {
        id: box
        visible: ["shape", "image", "text"].indexOf(el.spec.kind) < 0
        x: el.rs.x + el.fxDx; y: el.rs.y + el.fxDy; width: el.rs.width; height: el.rs.height
        opacity: el.rs.opacity * el.fxOpacity
        transform: [
            Scale { origin.x: el.rs.originX * box.width; origin.y: el.rs.originY * box.height
                xScale: el.rs.scaleX * el.fxScale * (el.rs.flipX ? -1 : 1); yScale: el.rs.scaleY * el.fxScale * (el.rs.flipY ? -1 : 1) },
            Rotation { origin.x: el.rs.originX * box.width; origin.y: el.rs.originY * box.height; angle: el.rs.rotation + el.fxRot }
        ]
        Loader {   // fondo, contorno y recortes del elemento (ninguno por defecto)
            anchors.fill: parent
            active: !box.visible ? false : G.paints(el.rs.appearance) || el.rs.appearance.effects.neon.enabled
            sourceComponent: BarGraphic { spec: el.rs.appearance; colors: el.colors; resolveSource: el.view.host.resolveSource; playing: el.view.host.visible }
        }
        Item {
            id: art
            anchors.fill: parent
            visible: !fx.main || el.selfInput     // los controles reciben el puntero: se dibujan directamente
            Loader {
                anchors.fill: parent
                active: box.visible
                sourceComponent: ({icon: iconView, meter: meterView, list: listView, rory: roryView, viz: vizView, group: groupView,
                    control: controlView, calendar: calendarView, repeat: repeatView, panel: panelView})[el.spec.kind] ?? null
            }
        }
        BarEffects { id: fx; anchors.fill: parent; source: art; effects: el.rs.appearance.effects; colors: el.colors; visible: box.visible && !el.selfInput }
    }
    // Acciones propias del elemento.
    BarActionArea {
        x: el.rs.x + el.fxDx; y: el.rs.y + el.fxDy; width: el.rs.width; height: el.rs.height
        actions: el.spec.actions
        active: el.hot && el.shown && !el.selfInput
        onTriggered: (slot, action) => el.view.run(action, el)
        onPointerLeft: if (el.view.host && el.view.host.triggerLeft) el.view.host.triggerLeft(el.spec.actions.hover)
    }

    // ------------------------------------------------------------ icono
    // Variante: la primera cuya condición se cumple sustituye al icono base.
    readonly property var iconNow: {
        if (spec.kind !== "icon") return null
        const i = rs.icon
        for (const v of i.variants) if (v.when.key && D.test(v.when, values)) return {mode: v.mode, builtin: v.builtin, glyph: v.glyph, theme: v.theme, resource: v.resource, color: v.color || i.color}
        if (i.mode === "auto") return {mode: "builtin", builtin: M.autoIcon(i.auto, values), color: i.color}
        return {mode: i.mode, builtin: i.builtin, glyph: i.glyph, theme: i.theme, resource: i.resource, color: i.color}
    }
    Component {
        id: iconView
        Item {
            id: ic
            readonly property var n: el.iconNow
            readonly property color tint: G.hex(n.color, el.colors)
            Canvas {
                anchors.fill: parent
                visible: ic.n.mode === "builtin"
                readonly property string key: ic.n.builtin + "|" + ic.tint + "|" + JSON.stringify(el.rs.icon.outline) + "|" + width + "x" + height + JSON.stringify(el.colors)
                onKeyChanged: requestPaint()
                onPaint: M.paintIcon(getContext("2d"), ic.n.builtin, width, height, String(ic.tint), {enabled: el.rs.icon.outline.enabled, width: el.rs.icon.outline.width, color: G.hex(el.rs.icon.outline.color, el.colors)})
            }
            Text {
                anchors.centerIn: parent
                visible: ic.n.mode === "glyph"
                text: ic.n.glyph || ""
                color: ic.tint
                font.family: el.rs.icon.family
                font.pixelSize: Math.max(4, Math.min(ic.width, ic.height) * .92)
                style: el.rs.icon.outline.enabled ? Text.Outline : Text.Normal
                styleColor: G.hex(el.rs.icon.outline.color, el.colors)
            }
            Image {
                id: themed
                anchors.fill: parent
                visible: ic.n.mode === "theme" && !el.rs.icon.recolor
                source: ic.n.mode === "theme" && ic.n.theme ? Quickshell.iconPath(ic.n.theme, true) : ""
                sourceSize.width: Math.ceil(width * 2); sourceSize.height: Math.ceil(height * 2)
                fillMode: Image.PreserveAspectFit; asynchronous: true; smooth: true
            }
            MultiEffect {   // icono del tema recoloreado
                anchors.fill: themed
                visible: ic.n.mode === "theme" && el.rs.icon.recolor
                source: themed
                colorization: 1; colorizationColor: ic.tint; brightness: .2
            }
            BarImage {
                anchors.fill: parent
                visible: ic.n.mode === "resource"
                source: ic.n.mode === "resource" ? el.view.layerHost.resolveSource(ic.n.resource) : ""
                fit: "contain"
                tint: el.rs.icon.recolor ? String(ic.tint) : ""
                tintAmount: el.rs.icon.recolor ? 1 : 0
                playing: el.view.host.visible && el.shown
            }
        }
    }
    // ------------------------------------------------------------ indicador
    readonly property real meterValue: {
        if (spec.kind !== "meter") return NaN
        const r = D.read(values, rs.meter.key)
        if (r.status !== "ok" || r.value === null) return NaN
        return typeof r.value === "boolean" ? (r.value ? 1 : 0) : Number(r.value)
    }
    property var meterMemo: ({})
    Component {
        id: meterView
        Canvas {
            id: mc
            readonly property var m: el.rs.meter
            readonly property bool ok: Number.isFinite(el.meterValue)
            readonly property var bool_: D.fieldOf(m.key) && D.fieldOf(m.key).type === "bool"
            readonly property real ratio: !ok ? -1 : bool_ ? el.meterValue : D.ratio(el.meterValue, m.min, m.max, m.invert)
            readonly property string col: M.meterColor(m, ok ? el.meterValue : null, el.meterMemo, el.colors)
            readonly property var hist: m.style === "graph" && el.view.hub ? el.view.hub.series(m.key) : []
            readonly property string label: !ok ? "—" : D.formatValue(m.key, el.meterValue, [String(m.decimals)].concat(m.unit ? ["unit"] : [])) || "—"
            readonly property string key: JSON.stringify(m) + "|" + ratio + "|" + col + "|" + width + "x" + height + "|" + label + "|" + (m.style === "graph" ? el.view.hub.historyRevision : 0) + JSON.stringify(el.colors)
            onKeyChanged: requestPaint()
            onPaint: M.paintMeter(getContext("2d"), m, width, height, ok ? ratio : null, col, G.hex(m.track, el.colors), hist, label,
                "600 " + Math.max(6, Math.round(height * .62)) + "px sans-serif")
        }
    }
    // ------------------------------------------------------------ lista
    Component {
        id: listView
        BarListView { spec: el.rs; view: el.view; colors: el.colors; magnify: el.spec.fx ? el.spec.fx.magnify : null }
    }
    // ------------------------------------------------------------ Rory
    Component {
        id: roryView
        Item {
            id: ry
            readonly property var link: el.view.hub ? el.view.hub.rory : null
            readonly property var info: link && link.available ? link.info : null
            readonly property var emo: info ? info.emotion : null
            readonly property int unread: link ? link.unread : 0
            RoryAssistantEmblem {
                anchors.centerIn: parent
                width: Math.min(ry.width, ry.height); height: width
                compact: true
                emotion: ry.emo && el.rs.rory.emotion ? ry.emo.state : ""
                intensity: ry.emo ? ry.emo.intensity : 0
                ink: el.rs.rory.color
                animate: el.rs.rory.animate && el.shown && el.view.host.visible && !(ry.emo && ry.emo.paused) && !(ry.info && ry.info.quiet && ry.info.quiet.length)
                gain: .8; speed: 1; cueEvery: 45000
                opacity: ry.info ? 1 : .55
            }
            Rectangle {
                visible: el.rs.rory.badge && ry.unread > 0
                x: ry.width / 2 + 2; y: -2
                width: Math.max(12, cnt.implicitWidth + 6); height: 12; radius: 6
                color: el.rs.rory.color
                Text { id: cnt; anchors.centerIn: parent; text: ry.unread > 9 ? "9+" : ry.unread; color: "#fff4f6"; font.pixelSize: 8; font.bold: true }
            }
            Rectangle {
                visible: el.rs.rory.badge && ry.unread === 0 && !!(ry.info && ry.info.wants_talk)
                x: ry.width / 2 + 4; y: 0; width: 6; height: 6; radius: 3
                color: el.rs.rory.color; border.color: "#1a0d13"
            }
        }
    }
    // ------------------------------------------------------------ visualizador
    Component {
        id: vizView
        Canvas {
            readonly property var sp: el.view.hub ? el.view.hub.spectrum : []
            readonly property string col: G.hex(el.rs.viz.color, el.colors)
            onSpChanged: if (el.shown) requestPaint()
            onColChanged: requestPaint()
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            onPaint: M.paintViz(getContext("2d"), el.rs.viz, width, height, sp, col)
        }
    }
    // ------------------------------------------------------------ fase 5: controles, calendario, listas, paneles
    Component { id: controlView; BarControl { el: el } }
    Component { id: calendarView; BarCalendar { el: el } }
    // Por URL (BarRepeat dibuja sus filas con BarElement: sin dependencia circular de tipos).
    Component { id: repeatView; Loader { Component.onCompleted: setSource(Qt.resolvedUrl("BarRepeat.qml"), {el: el}) } }
    Component {
        id: panelView
        Loader {
            // Un panel original tal cual (sin rediseñarlo). En modo de prueba con
            // servicios simulados no se carga: nunca toca los servicios reales.
            readonly property var surf: el.view.host
            active: !!surf.services && !surf.simulating && el.shown
            sourceComponent: ControlCard {
                page: el.rs.panel.page
                services: surf.services
                wallpaperSettings: surf.store ? surf.store.wallpaperSettings : null
                theme: "crimson"
                notificationSource: surf.store ? surf.store.notifications ?? null : null
                notificationOptions: surf.store && surf.store.studio ? surf.store.studio.notificationOptions : null
                availablePanelWidth: el.rs.width
                maximumHeight: el.rs.height
                width: el.rs.width; height: Math.min(implicitHeight, el.rs.height)
            }
            Text {
                visible: !parent.active
                anchors.centerIn: parent; width: parent.width - 20; wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter
                text: "Panel original «" + (M.panelNames[el.rs.panel.page] || el.rs.panel.page) + "»" + (parent.surf.simulating ? " (no se carga con servicios simulados)" : "")
                color: String(G.hex("@text", el.colors)); opacity: .6; font.pixelSize: 12
            }
        }
    }
    // ------------------------------------------------------------ grupo
    Component {
        id: groupView
        Item {
            id: grp
            BarKeyed { id: groupKeyed; values: el.rs.children }
            Repeater {
                model: groupKeyed.model
                delegate: Loader {
                    required property string json
                    readonly property var s: JSON.parse(json)
                    required property int index
                    Component.onCompleted: setSource(Qt.resolvedUrl("BarElement.qml"), {spec: s, view: el.view, flowing: false, fxParent: el.spec.id, fxIndex: index})
                    onSChanged: if (item) item.spec = s
                }
            }
        }
    }
}
