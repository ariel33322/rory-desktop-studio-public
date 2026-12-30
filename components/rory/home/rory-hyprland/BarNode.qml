pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import "BarEngine.js" as E
import "BarGraphics.js" as G
import "RoryTheme.js" as Theme
import "BarFx.js" as F
import "BarMenu.js" as Menu

// Rory Bar Studio · un nodo de la barra: contenedor, grupo, módulo funcional o
// elemento visual, o módulo de composición libre (fase 3, BarWidget). Cada uno tiene su propia apariencia (forma, relleno,
// contorno, efectos y recortes; no hereda la del contenedor) y estados (hover).
Item {
    id: view
    required property var node
    required property var host
    required property string orientation
    property real crossSize: 0
    property string fxParent: ""                 // nodo padre (herencia de estados); "" = la barra
    property int fxIndex: 0                      // posición entre sus hermanos (aparición escalonada)
    property real magScale: 1                    // ampliación tipo dock que le aplica su contenedor
    property real magShift: 0
    property real magLift: 0
    readonly property bool box: node.type === "container" || node.type === "group"
    // Fase 4: estado visual temporal (null = el diseño tal cual).
    readonly property var fv: fxRun ? fxRun.v : null
    readonly property string dir: box ? (fv && (fv.layout === "horizontal" || fv.layout === "vertical") ? fv.layout : E.orientationOf(node, orientation)) : orientation
    readonly property bool barVertical: host.vertical
    readonly property string fxLookKey: F.lookKey(fv)
    property var fxLookV: null
    onFxLookKeyChanged: fxLookV = fxLookKey === "" ? null : fv
    // Al módulo solo le llega lo que usa (distribución, separación, ocultos), no cada fotograma.
    readonly property string widgetFxKey: !fv ? "" : [fv.layout, fv.spacing, fv.hide.join(",")].join("|")
    property var widgetFx: null
    onWidgetFxKeyChanged: widgetFx = widgetFxKey === "" ? null : {layout: fv.layout, spacing: fv.spacing, hide: fv.hide}
    readonly property var st: F.applyLook(E.resolve(node, hover.hovered ? "hover" : "normal"), fxLookV)
    // Recortes «a todo el contenido»: el contenido se enmascara con la silueta.
    readonly property bool clipsContent: node.type !== "widget" && st.cuts.some(c => c.enabled && c.target === "all")
    readonly property real pad: box ? node.padding : 0
    // Fase 5 (opcional; sin estas claves el nodo es exactamente el de antes):
    // distribución avanzada, página del menú y sección plegable.
    readonly property var arr: box && node.arrange ? node.arrange : null
    readonly property string mode: arr ? arr.mode : "line"
    readonly property var mg: arr ? arr.margins : [0, 0, 0, 0]          // arriba, derecha, abajo, izquierda
    readonly property bool onPage: !node.page || !host.menuMode || host.menuPage === node.page
    readonly property bool folded: box && !!node.fold && node.fold !== "none" && !!host.isFolded && host.isFolded(node.id, node.fold === "closed")
    readonly property real naturalW: box && node.width > 0 ? node.width : innerW
    readonly property real naturalH: box && node.height > 0 ? node.height : innerH
    readonly property bool scrollsY: !!arr && arr.scroll === "vertical" && arr.maxHeight > 0
    readonly property bool scrollsX: !!arr && arr.scroll === "horizontal" && arr.maxWidth > 0
    property real scrollPos: 0
    readonly property real scrollMax: scrollsY ? Math.max(0, innerH - arr.maxHeight) : scrollsX ? Math.max(0, innerW - arr.maxWidth) : 0
    onScrollMaxChanged: if (scrollPos > scrollMax) scrollPos = scrollMax
    function clampSize(v, lo, hi) { return Math.max(lo || 0, hi > 0 ? Math.min(hi, v) : v) }
    readonly property Item leafItem: leaf.item as Item
    readonly property real innerW: (box ? (mode === "radial" ? radial.implicitWidth : lay.implicitWidth) : (leafItem ? leafItem.implicitWidth : 0)) + 2 * pad + mg[1] + mg[3]
    readonly property real innerH: (box ? (mode === "radial" ? radial.implicitHeight : lay.implicitHeight) : (leafItem ? leafItem.implicitHeight : 0)) + 2 * pad + mg[0] + mg[2]
    readonly property bool fillCross: node.type === "container" && crossSize > 0
    // Un módulo sin datos (p. ej. batería ausente) no ocupa sitio. Se usa
    // «available», no «visible», para no quedar oculto para siempre.
    readonly property TaskbarModule moduleItem: leaf.item as TaskbarModule
    // Integración de RoryBar: una parte nativa sin nada que mostrar no ocupa sitio.
    readonly property RoryBarPart partItem: leaf.item as RoryBarPart
    visible: node.enabled && (!moduleItem || moduleItem.available) && (!partItem || partItem.available)
        && !(host.hideUpperStatus && node.type === "module" && ["audio", "battery", "network"].indexOf(node.module) >= 0)
        && (!fv || fv.show > 0) && onPage
    readonly property real designW: { const w = box && node.width > 0 ? node.width : barVertical && fillCross ? crossSize : innerW
        return !arr ? w : clampSize(w, arr.minWidth, scrollsX ? arr.maxWidth : arr.maxWidth) }
    readonly property real designH: { const h = box && node.height > 0 ? node.height : !barVertical && fillCross ? crossSize : innerH
        return !arr ? h : clampSize(h, arr.minHeight, scrollsY ? arr.maxHeight : arr.maxHeight) }
    implicitWidth: fv && fv.width !== null && fv.width !== undefined ? fv.width : designW
    implicitHeight: fv && fv.height !== null && fv.height !== undefined ? fv.height : designH
    opacity: fv ? fv.opacity * fv.show : 1
    // Origen de la ampliación tipo dock: el borde de la barra (crece hacia fuera).
    readonly property string barEdge: host.bar ? (host.bar.placement === "edge" ? host.bar.edge : "bottom") : "bottom"
    transform: [
        Scale {
            origin.x: view.barEdge === "left" ? 0 : view.barEdge === "right" ? view.width : view.width / 2
            origin.y: view.magScale !== 1 ? (view.barEdge === "top" ? 0 : view.barEdge === "bottom" ? view.height : view.height / 2) : view.height / 2
            xScale: (view.fv ? view.fv.scale : 1) * view.magScale; yScale: xScale
        },
        Rotation { origin.x: view.width / 2; origin.y: view.height / 2; angle: view.fv ? view.fv.rotation : 0 },
        Translate {
            x: (view.fv ? view.fv.dx : 0) + (view.barVertical ? (view.barEdge === "right" ? -view.magLift : view.magLift) : view.magShift)
            y: (view.fv ? view.fv.dy : 0) + (view.barVertical ? view.magShift : (view.barEdge === "top" ? view.magLift : -view.magLift))
        }
    ]
    width: implicitWidth; height: implicitHeight
    Layout.fillWidth: node.type === "spacer" && node.props.flexible && !barVertical
    Layout.fillHeight: node.type === "spacer" && node.props.flexible && barVertical
    HoverHandler { id: hover; onHoveredChanged: view.fxHover(hovered) }
    function fxHover(on) {
        if (fxRun) fxRun.pointer("hover", on)
        if (fxHot && host.fxPointer) host.fxPointer(on ? "pointer.enter" : "pointer.leave", node.id)
        if (on && fxHot && host.fxEngine) { dwellStart = Date.now(); dwellTimer.restart() } else dwellTimer.stop()
    }
    readonly property bool fxHot: !!host.fxHot && host.fxHot(node.id)
    property double dwellStart: 0
    Timer { id: dwellTimer; interval: 250; repeat: true; onTriggered: if (view.host.fxEngine) view.host.fxEngine.emit({type: "pointer.dwell", bar: view.host.barId, source: view.node.id, ms: Date.now() - view.dwellStart}) }
    // Clics para las reglas y el estado «presionado» (sin quitar el clic a los módulos de debajo).
    TapHandler {
        enabled: view.fxHot && !view.host.editing
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        grabPermissions: PointerHandler.ApprovesTakeOverByAnything
        onPressedChanged: { if (view.fxRun) view.fxRun.pointer("pressed", pressed); if (view.host.fxPointer) view.host.fxPointer(pressed ? "pointer.press" : "pointer.release", view.node.id) }
        onTapped: (point, button) => view.host.fxPointer(button === Qt.RightButton ? "pointer.right" : button === Qt.MiddleButton ? "pointer.middle" : tapCount === 2 ? "pointer.double" : "pointer.click", view.node.id)
    }
    WheelHandler {
        enabled: view.fxHot && !view.host.editing
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onWheel: event => { view.host.fxPointer("pointer.wheel", view.node.id); event.accepted = false }
    }
    // ------------------------------------------------------------ comportamiento (fase 4)
    property BarFxRun fxRun: null
    readonly property bool wantsFx: !!node.fx && !!host.fxEngine
    onWantsFxChanged: syncFx()
    function syncFx() {
        if (wantsFx && !fxRun) fxRun = fxComponent.createObject(view)
        else if (!wantsFx && fxRun) { fxRun.destroy(); fxRun = null }
    }
    Component {
        id: fxComponent
        BarFxRun {
            engine: view.host.fxEngine; barId: view.host.barId; nodeId: view.node.id
            parentKey: view.host.fxEngine ? view.host.fxEngine.keyOf(view.host.barId, view.fxParent) : ""
            kind: view.node.type; fx: view.node.fx ?? null; look: view.node.appearance
            size: ({width: view.designW, height: view.designH, spacing: view.box ? view.node.spacing : 0})
            live: view.visible && view.host.visible; staggerIndex: view.fxIndex; fps: view.host.fxCfg ? view.host.fxCfg.fps : 30
        }
    }
    // Ampliación tipo dock de los nodos que contiene (contenedores y grupos).
    readonly property bool magnifies: box && !!node.fx && node.fx.magnify.enabled && !!host.fxEngine
    HoverHandler { id: magHover; enabled: view.magnifies }
    // Al activar la ampliación con la barra ya dibujada hay que medir los elementos ya.
    onMagnifiesChanged: if (magnifies) Qt.callLater(measureChildren)
    readonly property BarFxMagnify mag: BarFxMagnify {
        engine: view.host.fxEngine ?? null
        cfg: view.magnifies ? view.node.fx.magnify : null
        pointer: view.magnifies && magHover.hovered ? (view.dir === "vertical" ? magHover.point.position.y - lay.y : magHover.point.position.x - lay.x) : null
        centers: view.magnifies ? view.childCenters : []
        sizes: view.magnifies ? view.childSizes : []
    }
    property var childCenters: []
    property var childSizes: []
    function measureChildren() {
        if (!magnifies) return
        const c = [], z = []
        for (let i = 0; i < lay.children.length; i++) {
            const it = lay.children[i]
            if (!it.visible || it.width <= 0 || it.json === undefined) continue
            c.push(dir === "vertical" ? it.y + it.height / 2 : it.x + it.width / 2)
            z.push(dir === "vertical" ? it.height : it.width)
        }
        childCenters = c; childSizes = z
    }
    function queue() { if (host) host.queueInput() }
    Component.onCompleted: { host.registerNode(node.id, view); syncFx() }
    Component.onDestruction: if (host) host.unregisterNode(node.id, view)
    onXChanged: queue()
    onYChanged: queue()
    onWidthChanged: queue()
    onHeightChanged: queue()
    onVisibleChanged: queue()
    Loader {
        // Con ampliación tipo dock y «adaptar el fondo», el fondo crece con lo que crecen sus elementos.
        x: view.magnifies && view.node.fx.magnify.background && view.dir !== "vertical" ? -view.mag.extra / 2 : 0
        y: view.magnifies && view.node.fx.magnify.background && view.dir === "vertical" ? -view.mag.extra / 2 : 0
        width: view.width + (view.magnifies && view.node.fx.magnify.background && view.dir !== "vertical" ? view.mag.extra : 0)
        height: view.height + (view.magnifies && view.node.fx.magnify.background && view.dir === "vertical" ? view.mag.extra : 0)
        active: view.node.type !== "widget" && (G.paints(view.st) || view.st.effects.glow.enabled || view.st.effects.neon.enabled)
        sourceComponent: BarGraphic { spec: view.st; colors: view.host.colors; resolveSource: view.host.resolveSource; playing: view.host.visible }
    }
    // Revelado por recorte (fase 4): el contenido aparece de izquierda a derecha.
    // Fase 5: con tamaño máximo o desplazamiento interno, el contenido se recorta.
    clip: (!!fv && fv.reveal < 1) || scrollsX || scrollsY || (!!arr && (arr.maxWidth > 0 || arr.maxHeight > 0))
    WheelHandler {
        enabled: (view.scrollsX || view.scrollsY) && view.scrollMax > 0 && !view.host.editing
        onWheel: event => { const d = event.angleDelta.y || event.angleDelta.x; view.scrollPos = Math.max(0, Math.min(view.scrollMax, view.scrollPos - d / 2)); event.accepted = true }
    }
    Rectangle {   // indicador del desplazamiento interno
        z: 5
        visible: view.scrollMax > 0
        readonly property real k: view.scrollsY ? view.height / Math.max(1, view.innerH) : view.width / Math.max(1, view.innerW)
        x: view.scrollsY ? view.width - 4 : view.scrollPos * k; y: view.scrollsY ? view.scrollPos * k : view.height - 4
        width: view.scrollsY ? 3 : view.width * k; height: view.scrollsY ? view.height * k : 3
        radius: 1.5; color: view.host.look ? view.host.look.textColor : "#ffffff"; opacity: .35
    }
    Item {
        id: body
        anchors.fill: parent
        visible: !view.clipsContent
        opacity: view.fv ? view.fv.content : 1
        x: view.fv && view.fv.reveal < 1 ? -(1 - view.fv.reveal) * view.width : 0

    // Contenido de contenedores y grupos.
    GridLayout {
        id: lay
        visible: view.box && view.mode !== "radial"
        columns: view.mode === "grid" ? view.arr.columns : view.mode === "flow" ? view.flowColumns : view.mode === "overlay" ? 1 : view.dir === "vertical" ? 1 : 999
        columnSpacing: view.box ? (view.fv && view.fv.spacing !== null && view.fv.spacing !== undefined ? view.fv.spacing : view.node.spacing) : 0
        rowSpacing: columnSpacing
        onWidthChanged: Qt.callLater(view.measureChildren)
        onHeightChanged: Qt.callLater(view.measureChildren)
        x: (view.fv ? view.fv.scroll : 0) - (view.scrollsX ? view.scrollPos : 0) + view.mg[3] + view.pad + (view.node.align === "start" || view.dir === "vertical" && view.node.align !== "end" && view.node.type !== "container" ? 0
            : view.node.align === "end" ? view.width - 2 * view.pad - implicitWidth : (view.width - 2 * view.pad - implicitWidth) / 2)
        y: view.scrollsY ? view.mg[0] + view.pad - view.scrollPos : view.mg[0] + view.pad + (view.width >= 0 ? (view.height - 2 * view.pad - view.mg[0] - view.mg[2] - implicitHeight) / 2 : 0)
        // Plegada: solo el primer hijo (el encabezado). Radial: los coloca otro repetidor.
        BarKeyed { id: childKeyed; values: view.box && view.mode !== "radial" ? view.node.children.filter(c => c.enabled).slice(0, view.folded ? 1 : 999) : [] }
        Repeater {
            model: childKeyed.model
            delegate: Loader {
                id: child
                required property string json
                required property int index
                readonly property var n: JSON.parse(json)
                // Capas/elementos ocultos en el estado actual del contenedor (fase 4).
                visible: !(view.fv && view.fv.hide.indexOf(n.id) >= 0)
                Layout.fillWidth: (n.type === "spacer" && n.props.flexible && view.dir !== "vertical") || (!!view.arr && view.arr.stretch && (view.dir === "vertical" || view.mode === "grid"))
                Layout.fillHeight: n.type === "spacer" && n.props.flexible && view.dir === "vertical"
                Layout.row: view.mode === "overlay" ? 0 : -1
                Layout.column: view.mode === "overlay" ? 0 : -1
                Layout.alignment: view.mode === "overlay" ? Qt.AlignCenter : 0
                Component.onCompleted: setSource(Qt.resolvedUrl("BarNode.qml"), {node: n, host: view.host, orientation: view.dir, fxParent: view.node.id, fxIndex: index})
                onNChanged: if (item) item.node = n
                onLoaded: Qt.callLater(view.measureChildren)
                Binding { target: child.item; property: "orientation"; value: view.dir; when: !!child.item }
                Binding { target: child.item; property: "fxIndex"; value: child.index; when: !!child.item }
                readonly property int magAt: view.magnifies ? view.childOrder(child) : -1
                Binding { target: child.item; property: "magScale"; value: child.magAt >= 0 ? view.mag.at(view.mag.scale, child.magAt, 1) : 1; when: !!child.item }
                Binding { target: child.item; property: "magShift"; value: child.magAt >= 0 ? view.mag.at(view.mag.shift, child.magAt, 0) : 0; when: !!child.item }
                Binding { target: child.item; property: "magLift"; value: child.magAt >= 0 ? view.mag.at(view.mag.lift, child.magAt, 0) : 0; when: !!child.item }
            }
        }
    }

    // Fase 5: distribución radial (los hijos en un arco alrededor del centro).
    Item {
        id: radial
        visible: view.box && view.mode === "radial"
        readonly property real rad: view.arr ? view.arr.radius : 0
        implicitWidth: 2 * rad + maxChild; implicitHeight: implicitWidth
        property real maxChild: 0
        x: view.mg[3] + view.pad; y: view.mg[0] + view.pad
        BarKeyed { id: radialKeyed; values: view.box && view.mode === "radial" ? view.node.children.filter(c => c.enabled) : [] }
        Repeater {
            model: radialKeyed.model
            delegate: Loader {
                id: rc
                required property string json
                required property int index
                readonly property var n: JSON.parse(json)
                readonly property int count: radialKeyed.model.count
                readonly property real ang: (view.arr.startAngle + (view.arr.sweep >= 360 ? 360 / Math.max(1, count) : view.arr.sweep / Math.max(1, count - 1)) * index) * Math.PI / 180
                x: radial.implicitWidth / 2 + Math.cos(ang) * radial.rad - width / 2
                y: radial.implicitHeight / 2 + Math.sin(ang) * radial.rad - height / 2
                width: item ? item.implicitWidth : 0; height: item ? item.implicitHeight : 0
                onWidthChanged: if (width > radial.maxChild) radial.maxChild = width
                Component.onCompleted: setSource(Qt.resolvedUrl("BarNode.qml"), {node: n, host: view.host, orientation: view.dir, fxParent: view.node.id, fxIndex: index})
                onNChanged: if (item) item.node = n
            }
        }
    }
    // Adaptable: tantas columnas como quepan en el ancho máximo (o el del diseño).
    readonly property int flowColumns: {
        if (mode !== "flow") return 1
        const avail = (arr.maxWidth > 0 ? arr.maxWidth : node.width > 0 ? node.width : 320) - 2 * pad - mg[1] - mg[3]
        let widest = 1
        for (let i = 0; i < lay.children.length; i++) { const it = lay.children[i]; if (it.visible && it.item) widest = Math.max(widest, it.item.implicitWidth) }
        return Math.max(1, Math.floor((avail + node.spacing) / (widest + node.spacing)))
    }
    // Módulos y elementos visuales.
    Loader {
        id: leaf
        active: !view.box
        anchors.centerIn: parent
        onLoaded: view.host.queueInput()
        sourceComponent: view.node.type === "module" ? (view.node.module === "center" ? centerButton : view.node.module === "rory" ? roryPartView : moduleView)
            : ({text: textView, icon: iconView, spacer: spacerView, separator: separatorView, image: imageView, widget: widgetView})[view.node.type] ?? null
    }
    }
    Loader {
        active: view.clipsContent
        anchors.fill: parent
        sourceComponent: Item {
            id: clipper
            readonly property real pad: G.margin(view.st, view.width, view.height)
            Canvas {
                id: contentMask
                x: -clipper.pad; y: -clipper.pad; width: view.width + 2 * clipper.pad; height: view.height + 2 * clipper.pad
                visible: false
                readonly property string key: JSON.stringify(view.st.shape) + JSON.stringify(view.st.cuts) + width + "x" + height
                onKeyChanged: requestPaint()
                onPaint: G.paint(getContext("2d"), view.st, view.width, view.height, clipper.pad, {mode: "mask", cutFilter: c => c.target === "all"})
            }
            ShaderEffectSource { id: maskTexture; sourceItem: contentMask; hideSource: true; visible: false; anchors.fill: contentMask }
            ShaderEffectSource { id: bodyTexture; sourceItem: body; visible: false; sourceRect: Qt.rect(-clipper.pad, -clipper.pad, contentMask.width, contentMask.height); anchors.fill: contentMask }
            MultiEffect {
                anchors.fill: contentMask
                source: bodyTexture
                maskEnabled: true; maskSource: maskTexture
                maskThresholdMin: .01; maskSpreadAtMin: .2
            }
        }
    }
    readonly property var moduleLook: Theme.taskbar(E.moduleConfig(host.bar, node, dir))
    Component {
        id: moduleView
        TaskbarModule {
            objectName: "bar-module-" + view.node.module
            kind: view.node.module
            config: view.moduleLook
            services: view.host.services
            monitor: view.host.monitor
            panel: view.host
        }
    }
    Component {
        id: centerButton
        TaskbarButton {
            objectName: "bar-module-center"
            config: view.moduleLook
            glyph: "☷"
            selected: view.host.centerOpen
            description: "Centro de control"
            onClicked: view.host.toggleCenter(!view.host.centerOpen)
        }
    }
    Component { id: roryPartView; RoryBarPart { part: view.node.props.part; host: view.host } }
    // Fase 3: módulo de composición libre (sus elementos, datos y acciones).
    Component { id: widgetView; BarWidget { node: view.node; host: view.host; orientation: view.dir; nodeFx: view.widgetFx } }
    // Posición de un hijo entre los visibles (para la ampliación).
    function childOrder(child) {
        const cc = childCenters
        let k = 0
        for (let i = 0; i < lay.children.length; i++) {
            const it = lay.children[i]
            if (!it.visible || it.width <= 0 || it.json === undefined) continue
            if (it === child) return k
            k++
        }
        return -1
    }
    Component { id: textView; Text { text: view.node.props.text; font.pixelSize: view.node.props.size; font.bold: view.node.props.bold; color: view.node.props.color || view.host.look.textColor } }
    Component { id: iconView; Text { text: view.node.props.glyph; font.pixelSize: view.node.props.size; color: view.node.props.color || view.host.look.iconColor } }
    Component { id: spacerView; Item { implicitWidth: view.barVertical ? 1 : view.node.props.length; implicitHeight: view.barVertical ? view.node.props.length : 1 } }
    Component {
        id: separatorView
        Rectangle {
            implicitWidth: view.dir === "vertical" ? view.node.props.length : view.node.props.thickness
            implicitHeight: view.dir === "vertical" ? view.node.props.thickness : view.node.props.length
            color: view.node.props.color || view.host.look.border
        }
    }
    Component {
        id: imageView
        Item {
            readonly property string src: view.node.props.source
            implicitWidth: view.node.props.width; implicitHeight: view.node.props.height
            BarImage {
                anchors.fill: parent
                source: view.host.resolveSource(parent.src)
                fit: "contain"
                playing: view.host.visible
            }
        }
    }

    // Selección en Studio (fuera del modo de edición; en él la dibuja la superficie).
    Rectangle {
        anchors.fill: parent
        anchors.margins: -2
        visible: view.host.selectedHere && !view.host.editing && view.host.store.selectedNode === view.node.id
        color: "transparent"; radius: 4
        border.color: "#ff9bbf"; border.width: 2
    }
}
