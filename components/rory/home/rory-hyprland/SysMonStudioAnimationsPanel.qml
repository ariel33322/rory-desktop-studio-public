pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import Quickshell.Io
import "SysMonStudio.js" as M
import "ClockStudio.js" as Clock
import "StudioStyle.js" as S

// Rory System Monitor Studio › Animaciones: assigned animations (presets or
// custom keyframe animations) with their triggers, and the custom library.
// Animations never change the design nor the measured values.
ColumnLayout {
    id: panel
    required property var monitor
    readonly property var ui: S.of(palette)
    readonly property var doc: monitor.view
    readonly property var inputs: monitor.studio ? monitor.studio.roryCrimsonInputs : null
    property string assignmentId: ""
    property string animId: ""
    property string fileError: ""
    readonly property var assignment: doc && assignmentId ? M.find(doc.assignments, assignmentId) : null
    readonly property var custom: doc && animId ? M.find(doc.animations, animId) : null
    readonly property var animIds: M.PRESETS.map(p => p.id).concat(doc ? doc.animations.map(a => "custom:" + a.id) : [])
    readonly property var animNames: M.PRESETS.map(p => p.name).concat(doc ? doc.animations.map(a => a.name + " (propia)") : [])
    readonly property var p: assignment ? assignment.params : M.paramsDefaults("fade")
    readonly property var presetInfo: assignment ? M.find(M.PRESETS, assignment.anim) : null
    readonly property var directions: presetInfo && presetInfo.clock ? (Clock.preset(presetInfo.id) || {directions: []}).directions : []
    readonly property bool valueTrigger: !!assignment && ["change", "above", "below", "state"].indexOf(assignment.trigger) >= 0
    readonly property var metricIds: doc ? doc.elements.filter(e => e.kind === "metric").map(e => e.id) : []
    readonly property var metricNames: doc ? doc.elements.filter(e => e.kind === "metric").map(e => e.name) : []
    readonly property var sourceElement: assignment && doc ? M.find(doc.elements, assignment.source || (assignment.targets.length ? assignment.targets[0] : "")) : null
    spacing: 10

    function animName(id) { const i = animIds.indexOf(id); return i >= 0 ? animNames[i] : "Animación no disponible" }
    function targetsName(list) {
        if (!doc) return ""
        return list.length ? list.map(t => (M.find(doc.elements, t) || {name: "?"}).name).join(", ") : "Todos los indicadores"
    }
    function editAssignment(mutator, mergeKey) {
        const id = assignmentId
        monitor.editStudio(d => { const a = M.find(d.assignments, id); if (!a) return false; return mutator(a, d) }, mergeKey || "")
    }
    function addAssignment() {
        let id = ""
        monitor.editStudio(d => {
            id = M.newId(d, "s")
            d.assignments.push({id: id, enabled: true, anim: "pulse", targets: monitor.selection.slice(), source: "",
                trigger: "manual", interval: 10, params: M.paramsDefaults("pulse")})
        }, "")
        assignmentId = id
    }
    function path(url) { return decodeURIComponent(String(url).replace(/^file:\/\//, "")) }

    FileView { id: file; blockLoading: true; printErrors: false; atomicWrites: true }
    FileDialog {
        id: exporter
        title: "Exportar animación"
        fileMode: FileDialog.SaveFile
        defaultSuffix: "json"
        nameFilters: ["Animación de Rory (*.json)"]
        onAccepted: {
            try { file.path = panel.path(selectedFile); file.setText(M.exportAnimation(panel.custom)); panel.fileError = "" }
            catch (err) { panel.fileError = "No se pudo exportar: " + err.message }
        }
    }
    FileDialog {
        id: importer
        title: "Importar animación"
        nameFilters: ["Animación de Rory (*.json)"]
        onAccepted: {
            try {
                file.path = panel.path(selectedFile)
                const text = file.text()
                let added = ""
                panel.monitor.editStudio(d => { const a = M.importAnimation(text, d); d.animations.push(a); added = a.id }, "")
                panel.animId = added
                panel.fileError = ""
            } catch (err) { panel.fileError = "No se pudo importar: " + err.message }
        }
    }

    StudioChoiceRow {
        objectName: "monitorFps"
        title: "Fluidez de las animaciones"
        ids: ["30", "60"]; labels: ["30 fps · ahorro", "60 fps · máxima"]
        current: panel.doc ? String(panel.doc.fps) : "30"
        onChosen: value => panel.monitor.editStudio(d => { d.fps = Number(value) }, "")
    }
    StudioHint { text: "Solo cuenta mientras algo se anima o cambia de color gradualmente; el resto del tiempo el monitor no se redibuja." }
    StudioCaption { text: "Animaciones asignadas" }
    StudioHint { text: "Asigna una animación a los indicadores seleccionados (o a todos) y elige cuándo se reproduce. Las animaciones de cambio de valor y umbral observan las mediciones reales, nunca las animadas." }
    Repeater {
        model: panel.doc ? panel.doc.assignments.length : 0
        delegate: Rectangle {
            id: row
            required property int index
            readonly property var a: panel.doc.assignments[index]
            Layout.fillWidth: true
            implicitHeight: 36; radius: 6
            color: a.id === panel.assignmentId ? Qt.rgba(1, 0.31, 0.49, 0.18) : "transparent"
            objectName: "monitorAssignment_" + a.id
            MouseArea { anchors.fill: parent; onClicked: panel.assignmentId = row.a.id }
            RowLayout {
                anchors.fill: parent; anchors.leftMargin: 6; anchors.rightMargin: 6; spacing: 6
                StudioToggle { text: ""; checked: row.a.enabled; onToggled: { panel.assignmentId = row.a.id; panel.editAssignment(x => { x.enabled = checked }) } }
                Label { Layout.fillWidth: true; elide: Text.ElideRight; color: panel.ui.label; font.pixelSize: 12
                    text: panel.animName(row.a.anim) + " · " + panel.targetsName(row.a.targets) + " · " + (M.find(M.TRIGGERS, row.a.trigger) || {name: ""}).name }
                StudioToolButton { text: "▶"; Accessible.name: "Probar"; onClicked: panel.monitor.play(row.a.id) }
            }
        }
    }
    Flow {
        Layout.fillWidth: true; spacing: 6
        StudioButton { objectName: "monitorAddAnimation"; text: "Asignar animación"; symbol: "plus"; kind: "primary"; onClicked: panel.addAssignment() }
        StudioButton { objectName: "monitorStopAnimations"; text: "Detener todas"; onClicked: panel.monitor.stopAll() }
    }

    StudioSection {
        objectName: "monitorAssignmentEditor"
        visible: !!panel.assignment
        title: "Animación asignada"
        summary: panel.assignment ? panel.animName(panel.assignment.anim) : ""
        symbol: "motion"
        StudioChoiceRow {
            objectName: "monitorAssignmentAnim"
            title: "Animación"; ids: panel.animIds; labels: panel.animNames
            current: panel.assignment ? panel.assignment.anim : ""
            onChosen: value => panel.editAssignment(a => {
                a.anim = value
                if (M.find(M.PRESETS, value)) a.params = Object.assign(M.paramsDefaults(value), {intensity: a.params.intensity, speed: a.params.speed, delay: a.params.delay, threshold: a.params.threshold, delta: a.params.delta})
            })
        }
        Label { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: panel.ui.label; text: "Aplicada a: " + (panel.assignment ? panel.targetsName(panel.assignment.targets) : "") }
        Flow {
            Layout.fillWidth: true; spacing: 6
            StudioButton { text: "Usar la selección actual"; enabled: panel.monitor.selection.length > 0; onClicked: panel.editAssignment(a => { a.targets = panel.monitor.selection.slice() }) }
            StudioButton { text: "Todos los indicadores"; onClicked: panel.editAssignment(a => { a.targets = [] }) }
        }
        StudioChoiceRow {
            objectName: "monitorAssignmentTrigger"
            title: "Se reproduce"; ids: M.TRIGGERS.map(x => x.id); labels: M.TRIGGERS.map(x => x.name)
            current: panel.assignment ? panel.assignment.trigger : "manual"
            onChosen: value => panel.editAssignment(a => { a.trigger = value })
        }
        StudioChoiceRow {
            visible: panel.valueTrigger
            title: "Medición que lo dispara"
            ids: [""].concat(panel.metricIds); labels: ["La del primer indicador asignado"].concat(panel.metricNames)
            current: panel.assignment ? panel.assignment.source : ""
            onChosen: value => panel.editAssignment(a => { a.source = value })
        }
        VisualizerSlider { visible: !!panel.assignment && (panel.assignment.trigger === "above" || panel.assignment.trigger === "below")
            objectName: "monitorTriggerThreshold"; Layout.fillWidth: true; controller: panel.inputs; explanation: ""
            label: "Umbral" + (panel.sourceElement ? " (" + (M.metric(panel.sourceElement.metric) || {unit: ""}).unit + ")" : ""); from: 0; to: 10000; decimals: 1
            value: panel.p.threshold; onValueEdited: v => panel.editAssignment(a => { a.params.threshold = v }, "threshold") }
        VisualizerSlider { visible: !!panel.assignment && panel.assignment.trigger === "change"; Layout.fillWidth: true; controller: panel.inputs; explanation: ""
            label: "Cambio mínimo"; from: 0; to: 1000; decimals: 1
            value: panel.p.delta; onValueEdited: v => panel.editAssignment(a => { a.params.delta = v }, "delta") }
        SysMonStudioKit.Num { visible: !!panel.assignment && (panel.assignment.trigger === "above" || panel.assignment.trigger === "below") && !!panel.sourceElement
            monitor: panel.monitor; target: panel.sourceElement; targetIds: panel.sourceElement ? [panel.sourceElement.id] : []; path: "hysteresis"
            label: "Histéresis (de «" + (panel.sourceElement ? panel.sourceElement.name : "") + "»)"; from: 0; to: 50; decimals: 1 }
        StudioHint { visible: !!panel.assignment && (panel.assignment.trigger === "above" || panel.assignment.trigger === "below")
            text: "Se dispara al cruzar el umbral y no vuelve a hacerlo hasta que la medición regresa más allá del umbral menos la histéresis." }
        StudioHint { visible: !!panel.assignment && panel.assignment.trigger === "hover"; text: "Para detectar el cursor, esos indicadores reciben el puntero: sobre ellos los clics no llegan al escritorio." }
        VisualizerSlider { visible: !!panel.assignment && panel.assignment.trigger === "interval"; Layout.fillWidth: true; controller: panel.inputs; label: "Intervalo"; explanation: ""; from: 1; to: 3600; decimals: 0; suffix: " s"
            value: panel.assignment ? panel.assignment.interval : 10; onValueEdited: v => panel.editAssignment(a => { a.interval = v }, "interval") }
        VisualizerSlider { visible: !!panel.presetInfo; objectName: "monitorAnimDuration"; Layout.fillWidth: true; controller: panel.inputs; label: "Duración"; explanation: ""; from: 50; to: 10000; decimals: 0; suffix: " ms"
            value: panel.p.duration; onValueEdited: v => panel.editAssignment(a => { a.params.duration = v }, "duration") }
        VisualizerSlider { Layout.fillWidth: true; visible: !!panel.presetInfo; controller: panel.inputs; label: "Intensidad"; explanation: ""; from: 0; to: 300; decimals: 0; suffix: " %"
            value: panel.p.intensity * 100; onValueEdited: v => panel.editAssignment(a => { a.params.intensity = v / 100 }, "intensity") }
        StudioChoiceRow {
            visible: panel.directions.length > 0
            title: "Dirección"
            ids: panel.directions.map(d => d[0]); labels: panel.directions.map(d => d[1])
            current: panel.p.direction
            onChosen: value => panel.editAssignment(a => { a.params.direction = value })
        }
        ColumnLayout {
            Layout.fillWidth: true
            visible: !!panel.presetInfo && (panel.presetInfo.id === "colorShift" || panel.presetInfo.id === "glow")
            Label { text: "Color"; color: panel.ui.label }
            StudioColorEditor { Layout.fillWidth: true; controller: panel.inputs; contextKey: "monitor/anim/" + panel.assignmentId
                value: typeof panel.p.color === "string" ? panel.p.color : "#ff1a1a"; onColorEdited: c => panel.editAssignment(a => { a.params.color = c }, "color") }
        }
        VisualizerSlider { Layout.fillWidth: true; controller: panel.inputs; label: "Velocidad"; explanation: ""; from: 0.1; to: 5; decimals: 2; suffix: " ×"
            value: panel.p.speed; onValueEdited: v => panel.editAssignment(a => { a.params.speed = v }, "speed") }
        VisualizerSlider { Layout.fillWidth: true; controller: panel.inputs; label: "Retraso"; explanation: ""; from: 0; to: 10000; decimals: 0; suffix: " ms"
            value: panel.p.delay; onValueEdited: v => panel.editAssignment(a => { a.params.delay = v }, "delay") }
        StudioChoiceRow {
            visible: !!panel.presetInfo
            title: "Curva de interpolación"; ids: Clock.EASES.map(x => x.id); labels: Clock.EASES.map(x => x.name)
            current: panel.p.easing
            onChosen: value => panel.editAssignment(a => { a.params.easing = value })
        }
        Flow {
            Layout.fillWidth: true; spacing: 6
            StudioButton { objectName: "monitorTryAnimation"; text: "Probar"; symbol: "play"; kind: "primary"; onClicked: panel.monitor.play(panel.assignmentId) }
            StudioButton {
                text: "Duplicar"; symbol: "copy"
                onClicked: { let id = ""; const src = panel.assignment; panel.monitor.editStudio(d => { const a = M.copy(src); a.id = id = M.newId(d, "s"); d.assignments.push(a) }, ""); panel.assignmentId = id }
            }
            StudioButton {
                text: "Eliminar"; symbol: "trash"; kind: "danger"
                onClicked: { const id = panel.assignmentId; panel.monitor.editStudio(d => { d.assignments = d.assignments.filter(a => a.id !== id) }, ""); panel.assignmentId = "" }
            }
        }
    }

    StudioSection {
        objectName: "monitorAnimationLibrary"
        title: "Animaciones personalizadas"
        summary: (panel.doc ? panel.doc.animations.length : 0) + " guardadas · editor de fotogramas clave"
        symbol: "motion"
        expanded: false
        Repeater {
            model: panel.doc ? panel.doc.animations.length : 0
            delegate: StudioButton {
                required property int index
                readonly property var a: panel.doc.animations[index]
                Layout.fillWidth: true; alignLeft: true
                text: a.name + " · " + (a.duration / 1000).toFixed(2) + " s · " + a.tracks.length + " pistas"
                kind: a.id === panel.animId ? "primary" : "normal"
                onClicked: panel.animId = a.id
            }
        }
        Flow {
            Layout.fillWidth: true; spacing: 6
            StudioButton {
                objectName: "monitorNewAnimation"; text: "Nueva"; symbol: "plus"
                onClicked: {
                    let id = ""
                    panel.monitor.editStudio(d => {
                        id = M.newId(d, "a")
                        d.animations.push({id: id, name: "Animación " + (d.animations.length + 1), duration: 1000, loop: false,
                            tracks: [{target: "", prop: "scale", keys: [{t: 0, v: 1, ease: "smooth"}, {t: 0.5, v: 1.15, ease: "smooth"}, {t: 1, v: 1, ease: "smooth"}]}]})
                    }, "")
                    panel.animId = id
                }
            }
            StudioButton {
                enabled: !!panel.custom; text: "Duplicar"; symbol: "copy"
                onClicked: {
                    let id = ""; const src = panel.custom
                    panel.monitor.editStudio(d => { const a = M.copy(src); a.id = id = M.newId(d, "a"); a.name = src.name + " (copia)"; d.animations.push(a) }, "")
                    panel.animId = id
                }
            }
            StudioButton {
                enabled: !!panel.custom; text: "Eliminar"; symbol: "trash"; kind: "danger"
                onClicked: {
                    const id = panel.animId
                    panel.monitor.editStudio(d => { d.animations = d.animations.filter(a => a.id !== id); d.assignments = d.assignments.filter(a => a.anim !== "custom:" + id) }, "")
                    panel.animId = ""
                }
            }
            StudioButton { text: "Importar…"; symbol: "import"; onClicked: importer.open() }
            StudioButton { enabled: !!panel.custom; text: "Exportar…"; symbol: "save"; onClicked: exporter.open() }
        }
        StudioHint { text: "Admite también las animaciones exportadas desde Rory Clock Studio. Los archivos se validan: solo se leen datos, nunca código." }
        Label { Layout.fillWidth: true; visible: panel.fileError !== ""; text: panel.fileError; color: panel.ui.danger; wrapMode: Text.WordWrap }
        Label { visible: !!panel.custom; text: "Nombre"; color: panel.ui.label }
        StudioField { objectName: "monitorAnimationName"; visible: !!panel.custom; Layout.fillWidth: true; text: panel.custom ? panel.custom.name : ""
            onTextEdited: { const id = panel.animId, name = text; panel.monitor.editStudio(d => { const a = M.find(d.animations, id); if (!a || !name.trim()) return false; a.name = name }, "name" + id) } }
        SysMonKeyframeEditor {
            objectName: "monitorKeyframes"
            Layout.fillWidth: true
            monitor: panel.monitor
            controller: panel.inputs
            animId: panel.animId
        }
    }
}
