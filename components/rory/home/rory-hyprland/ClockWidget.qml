pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import "decor"
import "edit"
import "ClockStudio.js" as Studio

PanelWindow {
    id: clock
    required property ShellScreen modelData
    required property ClockSettings settings
    required property WindowCoverage windowCoverage

    property bool displayEnabled:true
    property bool externalWallpaper: false
    // Spectrum already captured by the visualizer (no second CAVA). Read only
    // when the studio design asks for audio.
    property var audioSpectrum: []
    readonly property var studioDoc: settings.studioDoc
    readonly property bool studioActive: studioDoc !== null
    // Theme used by Studio › Decoraciones for this clock's layers.
    property string decorTheme: DecorBus.theme
    screen: modelData
    objectName: "desktopClock"
    readonly property bool editingOnScreen: settings.editorScreen === modelData
    readonly property bool pointerOnScreen: editingOnScreen && settings.pointerEditMode
    // Edición común sobre el escritorio: con cualquier editor de Studio abierto en esta
    // pantalla, los elementos del reloj se pueden pulsar (solo ellos reciben clics).
    readonly property bool deskHere: displayEnabled && EditBus.editing && EditBus.sameScreen(EditBus.screen, modelData) && !pointerOnScreen
    readonly property bool deskActive: deskHere && EditBus.component === "clock"
    property list<Region> deskRegions
    Component { id: regionFactory; Region {} }
    property string deskKey: ""
    function rebuildDesk() {
        let rects = []
        if (deskHere) {
            if (studioActive && studioLoader.item) rects = studioLoader.item.deskRects(34)
            else { const f = faceBounds; rects = [[Math.floor(f.x), Math.floor(f.y), Math.ceil(f.width), Math.ceil(f.height)]] }
        }
        const key = JSON.stringify(rects)
        if (key === deskKey) return
        deskKey = key
        const old = Array.from(deskRegions)
        deskRegions = rects.map(r => regionFactory.createObject(clock, {x: r[0], y: r[1], width: r[2], height: r[3]}))
        for (const r of old) r.destroy()
    }
    onDeskHereChanged: { Qt.callLater(rebuildDesk); if (deskHere && !studioActive) EditBus.register(faceAdapter); else EditBus.unregister(faceAdapter) }
    Component.onDestruction: EditBus.unregister(faceAdapter)
    // Reloj clásico (sin diseño de Studio): todo el reloj es un único elemento.
    QtObject {
        id: faceAdapter
        readonly property string component: "clock"
        readonly property var screen: clock.modelData
        function editItems() { const f = clock.faceBounds; return [{key: "clock:reloj", component: "clock", id: "reloj", name: "Reloj", x: f.x, y: f.y, w: f.width, h: f.height, locked: false, hidden: false}] }
        function selectIds(ids, additive) {}
        function selectedIds() { return [] }
    }
    readonly property string monitorName: Hyprland.monitorFor(modelData)?.name ?? ""
    visible: pointerOnScreen || deskHere || (displayEnabled && ((editingOnScreen && settings.editorOpen) || !windowCoverage.isCovered(monitorName, "clock")))
    anchors { top: true; bottom: true; left: true; right: true }
    exclusiveZone: 0
    color: "transparent"
    WlrLayershell.namespace: "rory-clock"
    WlrLayershell.layer: externalWallpaper ? WlrLayer.Bottom : WlrLayer.Background
    mask: Region {
        // Studio pointer editing may move elements anywhere on the screen.
        // Edición común: solo los elementos (deskRegions), nunca toda la pantalla.
        x: clock.deskHere ? 0 : clock.pointerOnScreen ? (clock.studioActive ? 0 : face.x) : clock.hitBounds.x
        y: clock.deskHere ? 0 : clock.pointerOnScreen ? (clock.studioActive ? 0 : face.y) : clock.hitBounds.y
        width: clock.deskHere ? 0 : clock.pointerOnScreen ? (clock.studioActive ? clock.width : face.width) : clock.hitBounds.width
        height: clock.deskHere ? 0 : clock.pointerOnScreen ? (clock.studioActive ? clock.height : face.height) : clock.hitBounds.height
        regions: clock.deskHere ? clock.deskRegions : []
    }

    property date now: new Date()
    // The original renderer only follows the clock while it is the one on screen.
    property date legacyNow: now
    readonly property real rotatedWidth: Math.abs(Math.cos(settings.clockRotation * Math.PI / 180)) * face.width + Math.abs(Math.sin(settings.clockRotation * Math.PI / 180)) * face.height
    readonly property real rotatedHeight: Math.abs(Math.sin(settings.clockRotation * Math.PI / 180)) * face.width + Math.abs(Math.cos(settings.clockRotation * Math.PI / 180)) * face.height
    readonly property rect faceBounds: Qt.rect(face.x - Math.max(0, rotatedWidth - face.width) / 2,
        face.y - Math.max(0, rotatedHeight - face.height) / 2,
        Math.max(face.width, rotatedWidth), Math.max(face.height, rotatedHeight))
    // An unclipped studio design also receives input (hover, right click) outside the frame.
    readonly property rect hitBounds: {
        const f = faceBounds
        if (!studioActive || studioDoc.clip || !studioLoader.item) return f
        const c = studioLoader.item.contentRect
        if (c.width <= 0 || c.height <= 0) return f
        const x = Math.min(f.x, face.x + c.x), y = Math.min(f.y, face.y + c.y)
        return Qt.rect(x, y, Math.max(f.x + f.width, face.x + c.x + c.width) - x, Math.max(f.y + f.height, face.y + c.y + c.height) - y)
    }

    function dateLabel() {
        let formatted = Qt.locale("es_MX").toString(legacyNow, "dddd, d 'de' MMMM")
        return formatted.length ? formatted.charAt(0).toLocaleUpperCase() + formatted.slice(1) : formatted
    }
    function timeLabel() {
        const referenceSeconds = settings.elementsLayout?.[0]?.referenceSeconds ?? settings.showSeconds
        return Qt.formatDateTime(legacyNow, (settings.use24Hour ? "HH:mm" : "hh:mm")
            + (referenceSeconds ? ":ss" : "") + (settings.use24Hour ? "" : " AP"))
    }

    function hours() {
        const hours = legacyNow.getHours()
        const value = settings.use24Hour ? hours : hours % 12 || 12
        return String(value).padStart(2, "0")
    }

    function initializeElements() {
        if (!editingOnScreen || settings.elementsLayout) return
        const titleX = item => item.effectiveHorizontalAlignment === Text.AlignLeft ? 0
            : item.effectiveHorizontalAlignment === Text.AlignRight ? item.width - item.contentWidth
            : (item.width - item.contentWidth) / 2
        const item = (x, y, label) => ({
            x: Math.round(x), y: Math.round(y), family: label.font.family, size: label.font.pixelSize,
            fill: String(label.fillColor), outline: String(label.outlineInk),
            stroke: label.outlined ? label.strokeWidth : 0
        })
        const x = timeRow.x
        const y = legacy.y + timeRow.y
        settings.elementsData = JSON.stringify([
            Object.assign(item(x, y, legacyTime), {referenceSeconds:settings.showSeconds}),
            item(x + beforeMinutes.advanceWidth, y, legacyTime),
            item(x + beforeSeconds.advanceWidth, y, legacyTime),
            item(titleX(firstTitle), legacy.y + firstTitle.y, firstTitle),
            item(titleX(secondTitle), legacy.y + secondTitle.y, secondTitle)
        ])
    }

    Connections {
        target: clock.settings
        function onEnableFreeLayout() { clock.initializeElements() }
    }
    TextMetrics {
        id: beforeMinutes
        font: legacyTime.font
        text: clock.hours() + ":"
    }
    TextMetrics {
        id: beforeSeconds
        font: legacyTime.font
        text: clock.hours() + ":" + Qt.formatDateTime(clock.legacyNow, "mm:")
    }

    // Wakes up on the next second or minute boundary only. Without seconds on
    // screen (and no per-second studio trigger) the clock refreshes once a minute.
    readonly property int tickUnit: studioActive ? Studio.granularity(studioDoc)
        : (settings.showSeconds || settings.elementsLayout?.[0]?.referenceSeconds) ? 1000 : 60000
    function nextTick() { const t = Date.now(); return tickUnit - t % tickUnit + 15 }
    Timer {
        id: tick
        interval: 1000
        running: clock.visible
        triggeredOnStart: true
        repeat: true
        onTriggered: {
            clock.now = new Date()
            if (!clock.studioActive) clock.legacyNow = clock.now
            interval = clock.nextTick()
        }
    }
    onTickUnitChanged: if (tick.running) { now = new Date(); if (!studioActive) legacyNow = now; tick.interval = nextTick() }
    onStudioActiveChanged: {
        if (!studioActive) legacyNow = now
        Qt.callLater(rebuildDesk)
        if (deskHere && !studioActive) EditBus.register(faceAdapter); else EditBus.unregister(faceAdapter)
    }

    // ---- Rory Clock Studio draft ----------------------------------------
    // Measures the design on screen, so the first studio edit keeps it exact.
    readonly property bool wantsDraft: editingOnScreen && settings.editorOpen && !studioActive
    readonly property string legacySignature: wantsDraft ? JSON.stringify(settings.snapshot()) + legacyNow.getMinutes() : ""
    onLegacySignatureChanged: if (wantsDraft) Qt.callLater(refreshDraft)
    function refreshDraft() { if (wantsDraft) settings.studioDraft = buildStudio() }
    Text { id: probe; visible: false }
    TextMetrics { id: meter }
    function measure(label, text) {
        probe.font = label.font; probe.text = text
        meter.font = label.font; meter.text = text
        return {box: probe.implicitWidth, advance: meter.advanceWidth}
    }
    function buildStudio() {
        // With a studio design on screen the original items are not built: keep the design.
        if (studioActive) return Studio.normalize(Studio.copy(studioDoc))
        const doc = Studio.docDefaults()
        doc.clip = true
        const els = []
        const place = item => item.parent.mapToItem(face, item.x, item.y)
        const align = item => item.horizontalAlignment === Text.AlignLeft ? 0 : item.horizontalAlignment === Text.AlignRight ? 2 : 1
        const look = label => ({
            family: label.font.family, size: label.font.pixelSize, weight: label.font.weight, italic: label.font.italic,
            spacing: label.font.letterSpacing,
            fill: {enabled: true, color: String(label.fillColor)},
            stroke: {enabled: label.outlined, color: String(label.outlineInk), width: label.outlined ? label.strokeWidth : 1}
        })
        const add = (kind, name, props) => {
            const e = Object.assign(Studio.elementDefaults(kind), props, {name: name})
            e.id = Studio.newId(doc, "e"); els.push(e); return e
        }
        // A wide label (title, date) keeps its alignment: x is its anchor point.
        const wide = (kind, name, label, extra) => {
            const p = place(label), a = align(label)
            return add(kind, name, Object.assign(look(label), {x: p.x + label.width * a / 2, y: p.y, align: a, box: label.width, text: label.text}, extra || {}))
        }
        const shape = (name, rect) => {
            const p = place(rect)
            return add("rect", name, {x: p.x, y: p.y, width: rect.width, height: rect.height, radius: rect.radius,
                opacity: rect.opacity, fill: {enabled: true, color: String(rect.color)}})
        }
        // Hours hug the separator (right aligned); minutes and seconds start after it.
        const time = (label, x0, y0, parts) => {
            let text = "", hoursEnd = 0
            for (const part of parts) {
                const m = measure(label, text)
                const x = x0 + m.advance
                if (part.kind === "hours") hoursEnd = x + measure(label, part.text).advance
                add(part.kind, part.name, Object.assign(look(label), part.kind === "hours"
                    ? {x: x + measure(label, part.text).box, align: 2} : {x: x, align: 0}, {y: y0, visible: part.visible !== false,
                        text: part.kind === "sep" ? ":" : ""}))
                text += part.text
            }
            return hoursEnd
        }
        const free = settings.elementsLayout
        const hh = hours(), mm = Qt.formatDateTime(legacyNow, "mm"), ss = Qt.formatDateTime(legacyNow, "ss")
        if (!free) wide("text", "Título", firstTitle)
        if (!free) wide("text", "Firma", secondTitle)
        shape("Línea", legacyRule)
        if (!free) {
            const p = place(legacyTime)
            time(legacyTime, p.x, p.y, [{kind: "hours", name: "Horas", text: hh}, {kind: "sep", name: "Separador 1", text: ":"},
                {kind: "minutes", name: "Minutos", text: mm}, {kind: "sep", name: "Separador 2", text: ":"},
                {kind: "seconds", name: "Segundos", text: ss, visible: settings.showSeconds}])
        }
        const ap = place(legacyAmPm)
        add("ampm", "AM/PM", Object.assign(look(legacyAmPm), {x: ap.x, y: ap.y}))
        wide("date", "Fecha", legacyDate, {visible: settings.showDate, text: ""})
        shape("Adorno izquierdo", ornamentLeft)
        const sp = place(ornamentSymbol)
        add("symbol", "Adorno", {x: sp.x, y: sp.y, rotation: ornamentSymbol.rotation, text: ornamentSymbol.text,
            family: ornamentSymbol.font.family, size: ornamentSymbol.font.pixelSize, weight: ornamentSymbol.font.weight,
            spacing: ornamentSymbol.font.letterSpacing, fill: {enabled: true, color: String(ornamentSymbol.color)}})
        shape("Adorno derecho", ornamentRight)
        if (free) {
            const parts = [0, 1, 2, 3, 4].map(i => freeElements.itemAt(i))
            time(parts[0], free[0].x, free[0].y, [{kind: "hours", name: "Horas", text: hh}, {kind: "sep", name: "Separador 1", text: ":"}])
            time(parts[1], free[1].x, free[1].y, [{kind: "minutes", name: "Minutos", text: mm},
                {kind: "sep", name: "Separador 2", text: ":"}])
            time(parts[2], free[2].x, free[2].y, [{kind: "seconds", name: "Segundos", text: ss, visible: settings.showSeconds}])
            for (const i of [3, 4]) {
                const e = add("text", i === 3 ? "Título" : "Firma", Object.assign(look(parts[i]), {x: free[i].x, y: free[i].y, text: parts[i].text}))
                e.align = 0
            }
        }
        // The second separator follows the seconds (shown and hidden with them).
        const seconds = els.find(e => e.kind === "seconds"), sep2 = els.find(e => e.name === "Separador 2")
        if (seconds && sep2) sep2.follows = seconds.id
        doc.elements = els
        return Studio.normalize(doc)
    }

    Item {
        id: viewport
        anchors.fill: parent

        ClockBackground {
            id: background
            settings: clock.settings
            x: face.x + clock.settings.backgroundX
            y: face.y + clock.settings.backgroundY
            width: clock.settings.backgroundWidth || face.width
            height: clock.settings.backgroundHeight || face.height
        }

        DecorHost {
            x: face.x; y: face.y; width: face.width; height: face.height
            rotation: face.rotation
            component: "clock"; placement: "back"; theme: clock.decorTheme; open: clock.visible
        }

        Item {
            id: face
            objectName: "clockFace"
            x: Math.min(clock.modelData.width * clock.settings.leftPercent,
                Math.max(0, clock.modelData.width - width))
            y: Math.min(clock.modelData.height * clock.settings.topPercent,
                Math.max(0, clock.modelData.height - height))
            width: clock.settings.widgetWidth
            height: clock.settings.widgetHeight
            clip: !clock.studioActive || clock.studioDoc.clip
            rotation: clock.settings.clockRotation
            opacity: clock.settings.widgetOpacity

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.RightButton
                cursorShape: Qt.PointingHandCursor
                onClicked: event => {
                    if (event.button === Qt.RightButton) {
                        clock.settings.pointerEditMode = false
                        clock.settings.editorScreen = clock.modelData
                        clock.settings.editorOpen = true
                    }
                }
            }

            Column {
                id: legacy
                visible: !clock.studioActive
                width: parent.width
                y: clock.settings.verticalAlignment === 1 ? (parent.height - height) / 2
                    : clock.settings.verticalAlignment === 2 ? parent.height - height : 0
                spacing: clock.settings.elementSpacing

                ClockOutlineText {
                    settings: clock.settings
                    width: parent.width
                    id: firstTitle
                    opacity: clock.settings.elementsLayout ? 0 : 1
                    text: clock.settings.title
                    fillColor: clock.settings.accent
                    horizontalAlignment: clock.settings.horizontalAlignment === 0 ? Text.AlignLeft : clock.settings.horizontalAlignment === 2 ? Text.AlignRight : Text.AlignHCenter
                    font.family: clock.settings.fontFamily
                    font.weight: clock.settings.fontWeight
                    font.pixelSize: 20
                    font.letterSpacing: 1.6
                    originalOutline: "#baff174d"
                }

                ClockOutlineText {
                    settings: clock.settings
                    width: parent.width
                    id: secondTitle
                    opacity: clock.settings.elementsLayout ? 0 : 1
                    text: clock.settings.signature
                    fillColor: clock.settings.textColor
                    horizontalAlignment: clock.settings.horizontalAlignment === 0 ? Text.AlignLeft : clock.settings.horizontalAlignment === 2 ? Text.AlignRight : Text.AlignHCenter
                    font.family: clock.settings.fontFamily
                    font.weight: clock.settings.fontWeight
                    font.pixelSize: 12
                    font.letterSpacing: 6
                    originalOutline: "#55ffffff"
                }

                Rectangle {
                    id: legacyRule
                    x: clock.settings.horizontalAlignment === 0 ? 0 : clock.settings.horizontalAlignment === 2 ? parent.width - width : (parent.width - width) / 2
                    width: Math.min(150, parent.width * 0.48)
                    height: 2
                    radius: 1
                    color: clock.settings.accent
                    opacity: 0.9
                }

                Row {
                    id: timeRow
                    x: clock.settings.horizontalAlignment === 0 ? 0 : clock.settings.horizontalAlignment === 2 ? parent.width - width : (parent.width - width) / 2
                    spacing: 8
                    ClockOutlineText {
                        settings: clock.settings
                        id: legacyTime
                        opacity: clock.settings.elementsLayout ? 0 : 1
                        text: clock.timeLabel().replace(/\s?(AM|PM)$/, "")
                        fillColor: clock.settings.textColor
                        font.family: clock.settings.fontFamily
                    font.weight: clock.settings.fontWeight
                        font.pixelSize: clock.settings.timeSize
                        font.letterSpacing: -2
                        originalOutline: "#66ffffff"
                    }
                    ClockOutlineText {
                        id: legacyAmPm
                        settings: clock.settings
                        anchors { bottom: parent.bottom; bottomMargin: 10 }
                        visible: !clock.settings.use24Hour
                        text: Qt.formatDateTime(clock.legacyNow, "AP")
                        fillColor: clock.settings.accent
                        font.family: clock.settings.fontFamily
                    font.weight: clock.settings.fontWeight
                        font.pixelSize: Math.round(clock.settings.timeSize * 0.34)
                        originalOutline: "#baff174d"
                    }
                }

                ClockOutlineText {
                    id: legacyDate
                    settings: clock.settings
                    width: parent.width
                    text: clock.dateLabel()
                    visible: clock.settings.showDate
                    fillColor: clock.settings.textColor
                    horizontalAlignment: clock.settings.horizontalAlignment === 0 ? Text.AlignLeft : clock.settings.horizontalAlignment === 2 ? Text.AlignRight : Text.AlignHCenter
                    font.family: clock.settings.fontFamily
                    font.weight: clock.settings.fontWeight
                    font.pixelSize: 16
                    font.letterSpacing: 2
                    originalOutline: "#55ffffff"
                }

                Row {
                    x: clock.settings.horizontalAlignment === 0 ? 0 : clock.settings.horizontalAlignment === 2 ? parent.width - width : (parent.width - width) / 2
                    spacing: 12
                    Rectangle { id: ornamentLeft; anchors.verticalCenter: parent.verticalCenter; width: 84; height: 1; color: clock.settings.accent }
                    Text { id: ornamentSymbol; text: "❧"; color: clock.settings.accent; font.pixelSize: 26; rotation: 90 }
                    Rectangle { id: ornamentRight; anchors.verticalCenter: parent.verticalCenter; width: 84; height: 1; color: clock.settings.accent }
                }
            }

            Repeater {
                id: freeElements
                model: clock.studioActive ? 0 : clock.settings.elementNames.length
                delegate: ClockOutlineText {
                    id: element
                    required property int index
                    readonly property var configuration: clock.settings.elementsLayout?.[index]
                    settings: clock.settings
                    individual: true
                    x: configuration?.x ?? 0
                    y: configuration?.y ?? 0
                    fillColor: configuration?.fill ?? "white"
                    originalOutline: configuration?.outline ?? "transparent"
                    strokeWidth: configuration?.stroke ?? 0
                    font.family: configuration?.family || clock.settings.fontFamily
                    font.pixelSize: configuration?.size ?? 20
                    font.weight: clock.settings.fontWeight
                    font.letterSpacing: index === 3 ? 1.6 : index === 4 ? 6 : -2
                    visible: !!configuration && (index !== 2 || clock.settings.showSeconds)
                    text: index === 0 ? clock.hours() + ":"
                        : index === 1 ? Qt.formatDateTime(clock.legacyNow, "mm") + (clock.settings.showSeconds ? ":" : "")
                        : index === 2 ? Qt.formatDateTime(clock.legacyNow, "ss")
                        : index === 3 ? clock.settings.title : clock.settings.signature

                    MouseArea {
                        anchors.fill: parent
                        enabled: clock.pointerOnScreen
                        acceptedButtons: Qt.LeftButton
                        preventStealing: true
                        cursorShape: Qt.SizeAllCursor
                        property point start
                        property point origin
                        onPressed: event => {
                            start = mapToItem(face, event.x, event.y)
                            origin = Qt.point(element.x, element.y)
                            clock.settings.selectedElement = element.index
                        }
                        onPositionChanged: event => {
                            if (!pressed) return
                            const point = mapToItem(face, event.x, event.y)
                            clock.settings.editElement(element.index, {
                                x: Math.round(origin.x + point.x - start.x),
                                y: Math.round(origin.y + point.y - start.y)
                            })
                        }
                    }
                }
            }
            Loader {
                id: studioLoader
                objectName: "clockStudioLoader"
                anchors.fill: parent
                active: clock.studioActive
                sourceComponent: ClockStudioLayer {
                    settings: clock.settings
                    doc: clock.studioDoc
                    now: clock.now
                    use24: clock.settings.use24Hour
                    active: clock.visible
                    editing: clock.editingOnScreen && (clock.settings.editorOpen || clock.settings.pointerEditMode)
                    pointerEditing: clock.pointerOnScreen
                    desk: clock.deskHere
                    deskActive: clock.deskActive
                    overlay: deskOverlay
                    screenRef: clock.modelData
                    onRegionsChanged: Qt.callLater(clock.rebuildDesk)
                    spectrum: Studio.needsAudio(clock.studioDoc) ? clock.audioSpectrum : null
                }
            }
        }
        DecorHost {
            x: face.x; y: face.y; width: face.width; height: face.height
            rotation: face.rotation
            component: "clock"; placement: "front"; theme: clock.decorTheme; open: clock.visible
        }
        FrameProbe { surface: "clock" }
        // Cuadros de selección y menú de la edición común (coordenadas de pantalla).
        Item { id: deskOverlay; anchors.fill: parent; z: 50 }
        // Reloj clásico: pulsarlo con otro editor abierto cambia al editor del reloj.
        MouseArea {
            x: clock.faceBounds.x; y: clock.faceBounds.y; width: clock.faceBounds.width; height: clock.faceBounds.height
            enabled: clock.deskHere && !clock.studioActive && !clock.deskActive
            onClicked: EditBus.select("clock", [], false, clock.modelData)
        }

        MouseArea {
            x: face.x; y: face.y; width: face.width; height: face.height
            enabled: clock.pointerOnScreen
            acceptedButtons: Qt.RightButton
            onClicked: clock.settings.editorOpen = true
        }

        ClockPointerEdit {
            id: pointerEdit
            anchors.fill: parent
            screen: clock.modelData
            editing: clock.pointerOnScreen
            settings: clock.settings
            face: face
        }
    }
}
