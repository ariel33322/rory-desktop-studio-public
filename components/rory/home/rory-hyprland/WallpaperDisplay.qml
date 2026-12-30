pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import "AudioLayers.js" as AudioLayers
import "StudioSnap.js" as Snap
import "edit"

PanelWindow {
    id: wallpaper
    required property ShellScreen modelData
    required property WallpaperSettings settings
    required property WindowCoverage windowCoverage
    screen: modelData
    readonly property var hyprMonitor: Hyprland.monitorFor(modelData)
    anchors { top: true; bottom: true; left: true; right: true }
    exclusiveZone: 0
    color: settings.externalWallpaper ? "transparent" : "#10090d"
    WlrLayershell.namespace: "rory-wallpaper"
    WlrLayershell.layer: settings.externalWallpaper ? WlrLayer.Bottom : WlrLayer.Background
    // Sin entrada, salvo en la edición común sobre el escritorio: entonces solo las capas
    // del visualizador (y el cuadro y el menú de la selección) reciben clics.
    mask: Region { width: 0; height: 0; regions: wallpaper.deskRegions }
    property var history: null

    // ------------------------------------------------ edición común (visualizador)
    readonly property var spectrum: visualizer.spectrum
    readonly property bool deskHere: !!history && EditBus.editing && EditBus.sameScreen(EditBus.screen, modelData) && !!spectrum
    readonly property bool deskActive: deskHere && EditBus.component === "audio"
    readonly property string selectedId: history ? history.selectedLayerId : ""
    property var frames: []
    // Identificadores de las capas con zona de selección. Es el modelo de las zonas de
    // pulsación: sólo cambia si se añaden o quitan capas, nunca al mover una (si cambiara,
    // el Repeater destruiría la zona pulsada en mitad del arrastre).
    property var frameIds: []
    function refreshFrames() {
        frames = deskHere && spectrum ? spectrum.layerFrames() : []
        refreshTilt()
        const ids = frames.map(f => f.id)
        if (ids.join("\n") !== frameIds.join("\n")) frameIds = ids
        rebuildDesk()
    }
    onDeskActiveChanged: Qt.callLater(refreshFrames)
    onDeskHereChanged: { refreshFrames(); if (deskHere) EditBus.register(adapter); else { ctxMenu.close(); EditBus.unregister(adapter) } }
    Component.onDestruction: EditBus.unregister(adapter)
    Connections {
        target: wallpaper.spectrum
        enabled: wallpaper.deskHere
        function onGeometryCacheChanged() { Qt.callLater(wallpaper.refreshFrames) }
        function onEntriesChanged() { Qt.callLater(wallpaper.refreshFrames) }
    }
    Connections {
        target: wallpaper.history
        function onSelectedLayerIdChanged() { Qt.callLater(wallpaper.refreshFrames); if (wallpaper.deskActive) EditBus.noteSelection("audio", [wallpaper.selectedId]) }
    }
    property list<Region> deskRegions
    Component { id: regionFactory; Region {} }
    property string deskKey: ""
    function rebuildDesk() {
        const rects = []
        if (deskHere) {
            for (const f of frames) {
                const pad = deskActive && f.id === selectedId ? 34 : 0
                rects.push([Math.floor(f.x - pad), Math.floor(f.y - pad), Math.ceil(f.w + 2 * pad), Math.ceil(f.h + 2 * pad)])
            }
            if (tiltKnob.visible) rects.push([Math.floor(tiltKnob.x - 4), Math.floor(tiltKnob.y - 4), Math.ceil(tiltKnob.width + 8), Math.ceil(tiltKnob.height + 8)])
            if (ctxMenu.visible) rects.push([Math.floor(ctxMenu.x), Math.floor(ctxMenu.y), Math.ceil(ctxMenu.width), Math.ceil(ctxMenu.height)])
        }
        const key = JSON.stringify(rects)
        if (key === deskKey) return
        deskKey = key
        const old = Array.from(deskRegions)
        deskRegions = rects.map(r => regionFactory.createObject(wallpaper, {x: r[0], y: r[1], width: r[2], height: r[3]}))
        for (const r of old) r.destroy()
    }
    // Tirador de inclinación de las barras de la capa seleccionada (BarTilt.js): gira la dirección
    // de crecimiento de cada barra alrededor de su base, sin girar la capa. Mayús: pasos de 15°.
    property var tiltAnchor: null
    property var tiltDrag: null
    function refreshTilt() {
        const l = deskActive ? layerOf(selectedId) : null
        tiltAnchor = l && l.type === "bars" && spectrum ? spectrum.tiltHandle(selectedId) : null
    }
    function tiltPoint(angle) {
        const a = tiltAnchor, r = angle * Math.PI / 180, c = Math.cos(r), n = Math.sin(r)
        return {x: a.x + (a.ux * c - a.uy * n) * a.radius, y: a.y + (a.ux * n + a.uy * c) * a.radius}
    }
    function tiltAngleAt(scene, mods) {
        const a = tiltDrag, vx = scene.x - a.x, vy = scene.y - a.y
        if (Math.hypot(vx, vy) < 4) return null
        let angle = Math.atan2(a.ux * vy - a.uy * vx, a.ux * vx + a.uy * vy) * 180 / Math.PI
        angle = (mods & Qt.ShiftModifier) ? Math.round(angle / 15) * 15 : Math.round(angle * 10) / 10
        return Math.max(-180, Math.min(180, angle))
    }
    function tiltStart() { if (!tiltAnchor) return; tiltDrag = Object.assign({id: selectedId}, tiltAnchor); history.beginTransaction() }
    function tiltMove(scene, mods) {
        if (!tiltDrag) return
        const angle = tiltAngleAt(scene, mods)
        if (angle !== null) history.editBarTilt(tiltDrag.id, {angle: angle})
    }
    function tiltEnd() { if (tiltDrag) { tiltDrag = null; history.endTransaction(); Qt.callLater(refreshFrames) } }
    function frameFor(id) { return frames.find(f => f.id === id) || null }
    function layerOf(id) { return history && history.document ? AudioLayers.findV2(history.document, id) : null }
    readonly property real imageScale: spectrum ? spectrum.imageScale : 1
    // Arrastre de una capa: mueve su posición (common.x / common.y, en unidades de imagen).
    property var drag: null
    function pressLayer(id, mouse, area) {
        const scene = area.mapToItem(null, mouse.x, mouse.y)
        if (!deskActive) { if (mouse.button === Qt.LeftButton) EditBus.select("audio", [id], false, modelData); return }
        history.selectedLayerId = id
        if (mouse.button === Qt.RightButton) {
            ctxMenu.popup(scene.x, scene.y, adapter, [id], Snap.hits(EditBus.items(modelData), scene.x, scene.y))
            return
        }
        ctxMenu.close()
        const f = frameFor(id), layer = layerOf(id)
        if (EditBus.tool !== "move" || !f || !layer) return
        drag = {id: id, start: scene, x0: layer.common.x, y0: layer.common.y, rect: {x: f.x, y: f.y, w: f.w, h: f.h}}
        history.beginTransaction()
        EditBus.beginDrag("audio", [id], modelData)
    }
    function moveLayer(mouse, area) {
        if (!drag) return
        const p = area.mapToItem(null, mouse.x, mouse.y)
        const r = EditBus.snapMove(drag.rect, p.x - drag.start.x, p.y - drag.start.y, EditBus.freeDrag(mouse.modifiers))
        const k = Math.max(0.01, imageScale)
        history.editCommon(drag.id, "x", Math.round(drag.x0 + r.dx / k))
        history.editCommon(drag.id, "y", Math.round(drag.y0 + r.dy / k))
    }
    function releaseLayer() { if (drag) { drag = null; history.endTransaction(); EditBus.endDrag() } }
    // Tiradores: escala y giro de la capa (desde el centro de la figura).
    property var tf: null
    function transformStart(kind, edges, scene) {
        const layer = layerOf(selectedId), f = frameFor(selectedId)
        if (!layer || !f) return
        tf = {kind: kind, frame: {ox: f.x, oy: f.y, w: f.w, h: f.h, angle: 0, cx: f.x + f.w / 2, cy: f.y + f.h / 2}, start: scene,
            s0: layer.common.scale, r0: layer.common.rotation, pivot: "center", min: 0.1, max: 4, id: selectedId}
        history.beginTransaction()
    }
    function transformMove(kind, edges, scene, mods) {
        if (!tf) return
        const v = Snap.transform(tf, scene, mods)
        if (tf.kind === "scale") history.editCommon(tf.id, "scale", v.scale)
        else if (tf.kind === "rotate") history.editCommon(tf.id, "rotation", v.rotation)
    }
    function transformEnd() { if (tf) { tf = null; history.endTransaction() } }
    QtObject {
        id: adapter
        readonly property string component: "audio"
        readonly property var screen: wallpaper.modelData
        function editItems() {
            return wallpaper.frames.map(f => ({key: "audio:" + f.id, component: "audio", id: f.id, name: "Visualizador · " + f.name,
                x: f.x, y: f.y, w: f.w, h: f.h, locked: false, hidden: false}))
        }
        function selectIds(ids, additive) { if (wallpaper.history && ids.length) wallpaper.history.selectedLayerId = ids[0] }
        function selectedIds() { return wallpaper.selectedId ? [wallpaper.selectedId] : [] }
        property bool open: false
        function beginBatch() { wallpaper.history.beginTransaction() }
        function endBatch() { wallpaper.history.endTransaction() }
        function moveBy(id, dx, dy) {
            const l = wallpaper.layerOf(id), k = Math.max(0.01, wallpaper.imageScale)
            if (!l) return
            wallpaper.history.editCommon(id, "x", Math.round(l.common.x + dx / k))
            wallpaper.history.editCommon(id, "y", Math.round(l.common.y + dy / k))
        }
        function canDo(action, ids) {
            const l = wallpaper.layerOf(ids[0])
            if (!l) return false
            switch (action) {
            case "duplicate": return wallpaper.history.document.layers.length < 4     // límite del motor
            case "delete": return ids[0] !== "main" && wallpaper.history.document.layers.length > 1
            case "hide": return true
            case "resetTransform": return l.common.x !== 0 || l.common.y !== 0 || l.common.scale !== 1 || l.common.rotation !== 0
            case "raise": case "lower": return wallpaper.history.document.order.length > 1
            default: return false          // bloquear y copiar estilo: el motor de capas no los tiene
            }
        }
        function doAction(action, ids) {
            const h = wallpaper.history, id = ids[0]
            if (action === "duplicate") { const n = h.addLayer(id); if (n) h.selectedLayerId = n }
            else if (action === "delete") { h.removeLayer(id); h.selectedLayerId = "main" }
            else if (action === "hide") { h.setLayerEnabled(id, false); h.selectedLayerId = "main" }
            else if (action === "resetTransform") { h.beginTransaction(); for (const k of ["x", "y", "rotation"]) h.editCommon(id, k, 0); h.editCommon(id, "scale", 1); h.endTransaction() }
            else if (action === "raise" || action === "lower") { const o = h.document.order, i = o.indexOf(id); h.moveLayer(id, action === "raise" ? o.length - 1 - i : -i) }
        }
    }
    Item {
        id: deskOverlay
        anchors.fill: parent
        z: 50
        visible: wallpaper.deskHere
        Repeater {
            model: wallpaper.deskHere ? wallpaper.frameIds : []
            delegate: MouseArea {
                required property string modelData
                readonly property var f: wallpaper.frameFor(modelData) || ({x: 0, y: 0, w: 0, h: 0})
                objectName: "vizLayerHit_" + modelData
                x: f.x; y: f.y; width: f.w; height: f.h
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                preventStealing: true
                cursorShape: wallpaper.deskActive ? Qt.SizeAllCursor : Qt.PointingHandCursor
                onPressed: mouse => wallpaper.pressLayer(modelData, mouse, this)
                onPositionChanged: mouse => { if (pressed) wallpaper.moveLayer(mouse, this) }
                onReleased: wallpaper.releaseLayer()
                onCanceled: wallpaper.releaseLayer()
            }
        }
        EditSelectionBox {
            readonly property var f: wallpaper.frameFor(wallpaper.selectedId)
            visible: wallpaper.deskActive && !!f
            frame: f ? {ox: f.x, oy: f.y, w: f.w, h: f.h, angle: 0} : ({ox: 0, oy: 0, w: 0, h: 0, angle: 0})
            label: f ? "Visualizador · " + f.name : ""
            canResize: false
            onStarted: (kind, edges, p) => wallpaper.transformStart(kind, edges, p)
            onMoved: (kind, edges, p, mods) => wallpaper.transformMove(kind, edges, p, mods)
            onEnded: wallpaper.transformEnd()
        }
        // Tirador de inclinación: línea desde la base de una barra representativa hasta el pomo.
        Canvas {
            id: tiltGuide
            anchors.fill: parent
            visible: tiltKnob.visible
            readonly property var a: wallpaper.tiltAnchor
            onAChanged: requestPaint()
            onVisibleChanged: requestPaint()
            onPaint: {
                const ctx = getContext("2d"); ctx.clearRect(0, 0, width, height)
                if (!visible || !a) return
                const k = wallpaper.tiltPoint(a.angle), z = wallpaper.tiltPoint(0)
                ctx.lineWidth = 1; ctx.strokeStyle = "#ffffff"; ctx.globalAlpha = .35; ctx.setLineDash([4, 4])
                ctx.beginPath(); ctx.moveTo(a.x, a.y); ctx.lineTo(z.x, z.y); ctx.stroke(); ctx.setLineDash([])
                ctx.globalAlpha = .9; ctx.lineWidth = 2; ctx.strokeStyle = "#ff6f9a"
                ctx.beginPath(); ctx.moveTo(a.x, a.y); ctx.lineTo(k.x, k.y); ctx.stroke()
                ctx.fillStyle = "#ff6f9a"; ctx.beginPath(); ctx.ellipse(a.x - 3, a.y - 3, 6, 6); ctx.fill()
            }
        }
        Rectangle {
            id: tiltKnob
            objectName: "vizTiltHandle"
            readonly property var p: wallpaper.tiltAnchor ? wallpaper.tiltPoint(wallpaper.tiltAnchor.angle) : ({x: 0, y: 0})
            visible: wallpaper.deskActive && EditBus.tool === "move" && !!wallpaper.tiltAnchor
            width: 18; height: 18; radius: 9
            x: p.x - width / 2; y: p.y - height / 2
            color: tiltArea.pressed ? "#ffffff" : "#ff6f9a"
            border.color: "#2a0d18"; border.width: 2
            onVisibleChanged: Qt.callLater(wallpaper.rebuildDesk)
            Text {
                visible: tiltArea.containsMouse || tiltArea.pressed
                anchors.left: parent.right; anchors.leftMargin: 6; anchors.verticalCenter: parent.verticalCenter
                text: "Inclinación " + (wallpaper.tiltAnchor ? wallpaper.tiltAnchor.angle.toFixed(1) : "0") + "°"
                color: "#ffffff"; style: Text.Outline; styleColor: "#2a0d18"; font.pixelSize: 12
            }
            MouseArea {
                id: tiltArea
                anchors.fill: parent; anchors.margins: -4
                hoverEnabled: true
                preventStealing: true
                cursorShape: Qt.CrossCursor
                onPressed: wallpaper.tiltStart()
                onPositionChanged: mouse => { if (pressed) wallpaper.tiltMove(mapToItem(null, mouse.x, mouse.y), mouse.modifiers) }
                onReleased: wallpaper.tiltEnd()
                onCanceled: wallpaper.tiltEnd()
                onDoubleClicked: { wallpaper.history.editBarTilt(wallpaper.selectedId, {angle: 0}); Qt.callLater(wallpaper.refreshFrames) }
            }
        }
        EditContextMenu { id: ctxMenu; onVisibleChanged: Qt.callLater(wallpaper.rebuildDesk) }
    }

    Image {
        anchors.fill: parent
        source: wallpaper.settings.externalWallpaper ? "" : wallpaper.settings.imageUrl
        fillMode: wallpaper.settings.fitMode === "fit" ? Image.PreserveAspectFit
            : wallpaper.settings.fitMode === "center" ? Image.Pad : Image.PreserveAspectCrop
        horizontalAlignment: Image.AlignHCenter
        verticalAlignment: Image.AlignVCenter
        asynchronous: true
        cache: false
        smooth: true
    }
    Rectangle { anchors.fill: parent; visible: !wallpaper.settings.externalWallpaper; color: "black"; opacity: wallpaper.settings.dim }
    RoryAudioVisualizer {
        id: visualizer
        settings: wallpaper.settings
        windowCoverage: wallpaper.windowCoverage
        monitorName: wallpaper.hyprMonitor?.name ?? ""
        keepEditGeometry: !!wallpaper.history && EditBus.editing && EditBus.sameScreen(EditBus.screen, wallpaper.modelData)
    }
}
