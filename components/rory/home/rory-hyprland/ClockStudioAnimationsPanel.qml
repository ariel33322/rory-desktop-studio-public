pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import Quickshell.Io
import "ClockStudio.js" as Studio
import "StudioStyle.js" as S

// Rory Clock Studio › Animaciones: assigned animations (library presets or
// custom keyframe animations) with their triggers, the custom library and the
// optional link with music. Nothing plays until the user assigns a trigger.
ColumnLayout {
    id: panel
    required property ClockSettings settings
    required property var manager
    readonly property var ui: S.of(palette)
    readonly property var doc: settings.studioView
    readonly property var controller: manager.controller
    property string assignmentId: ""
    property string animId: ""
    property string fileError: ""
    property bool styleSelectionOnly: false
    readonly property var styleIds: styleSelectionOnly ? settings.selection.filter(id => id !== "clock") : []
    readonly property bool styleReady: !styleSelectionOnly || styleIds.length > 0
    readonly property var assignment: doc && assignmentId ? Studio.find(doc.assignments, assignmentId) : null
    readonly property var custom: doc && animId ? Studio.find(doc.animations, animId) : null
    readonly property var animIds: Studio.PRESETS.map(p => p.id).concat(doc ? doc.animations.map(a => "custom:" + a.id) : [])
    readonly property var animNames: Studio.PRESETS.map(p => p.name).concat(doc ? doc.animations.map(a => a.name + " (propia)") : [])
    readonly property var p: assignment ? assignment.params : Studio.paramsDefaults("fade")
    readonly property var presetInfo: assignment ? Studio.preset(assignment.anim) : null
    readonly property var e: settings.primaryElement
    spacing: 10

    function animName(id) { const i = animIds.indexOf(id); return i >= 0 ? animNames[i] : "Animación no disponible" }
    function targetsName(list) {
        if (!doc) return ""
        return list.map(t => t === "clock" ? "Reloj completo" : (Studio.find(doc.elements, t) || {name: "?"}).name).join(", ")
    }
    function editAssignment(mutator, mergeKey) {
        const id = assignmentId
        settings.editStudio(d => { const a = Studio.find(d.assignments, id); if (!a) return false; return mutator(a, d) }, mergeKey || "")
    }
    function addAssignment() {
        let id = ""
        settings.editStudio(d => {
            id = Studio.newId(d, "s")
            d.assignments.push({id: id, enabled: true, anim: "fade", targets: settings.selection.length ? settings.selection.slice() : ["clock"],
                trigger: "manual", interval: 10, params: Studio.paramsDefaults("fade")})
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
        nameFilters: ["Animación de Rory Clock Studio (*.json)"]
        onAccepted: {
            try { file.path = panel.path(selectedFile); file.setText(Studio.exportAnimation(panel.custom)); panel.fileError = "" }
            catch (err) { panel.fileError = "No se pudo exportar: " + err.message }
        }
    }
    FileDialog {
        id: importer
        title: "Importar animación"
        nameFilters: ["Animación de Rory Clock Studio (*.json)"]
        onAccepted: {
            try {
                file.path = panel.path(selectedFile)
                const text = file.text()
                let added = ""
                panel.settings.editStudio(d => { const a = Studio.importAnimation(text, d); d.animations.push(a); added = a.id }, "")
                panel.animId = added
                panel.fileError = ""
            } catch (err) { panel.fileError = "No se pudo importar: " + err.message }
        }
    }

    // ------------------------------------------------------------ assigned
    StudioChoiceRow {
        objectName: "studioFps"
        title: "Fluidez de las animaciones"
        ids: ["30", "60"]; labels: ["30 fps · ahorro", "60 fps · máxima"]
        current: panel.doc ? String(panel.doc.fps) : "30"
        onChosen: value => panel.settings.editStudio(d => { d.fps = Number(value) }, "")
    }
    StudioHint { text: "Solo afecta mientras una animación se reproduce o la música mueve el reloj. A 30 fps el consumo es aproximadamente la mitad." }
    StudioCaption { text: "Animaciones asignadas" }
    StudioHint { text: "Asigna una animación al reloj completo o a los elementos seleccionados y elige cuándo se reproduce. Al terminar o detenerse, el reloj recupera su aspecto." }
    Repeater {
        model: panel.doc ? panel.doc.assignments.length : 0
        delegate: Rectangle {
            id: row
            required property int index
            readonly property var a: panel.doc.assignments[index]
            Layout.fillWidth: true
            implicitHeight: 36; radius: 6
            color: a.id === panel.assignmentId ? Qt.rgba(1, 0.31, 0.49, 0.18) : "transparent"
            objectName: "studioAssignment_" + a.id
            MouseArea { anchors.fill: parent; onClicked: panel.assignmentId = row.a.id }
            RowLayout {
                anchors.fill: parent; anchors.leftMargin: 6; anchors.rightMargin: 6; spacing: 6
                StudioToggle { text: ""; checked: row.a.enabled; onToggled: { panel.assignmentId = row.a.id; panel.editAssignment(x => { x.enabled = checked }) } }
                Label { Layout.fillWidth: true; elide: Text.ElideRight; color: panel.ui.label; font.pixelSize: 12
                    text: panel.animName(row.a.anim) + " · " + panel.targetsName(row.a.targets) + " · " + (Studio.find(Studio.TRIGGERS, row.a.trigger) || {name: ""}).name }
                StudioToolButton { text: "▶"; Accessible.name: "Probar"; onClicked: panel.settings.studioPlay(row.a.id) }
            }
        }
    }
    Flow {
        Layout.fillWidth: true; spacing: 6
        StudioButton { objectName: "studioAddAnimation"; text: "Asignar animación"; symbol: "plus"; kind: "primary"; onClicked: panel.addAssignment() }
        StudioButton { objectName: "studioStopAnimations"; text: "Detener todas"; onClicked: panel.settings.studioStop() }
    }

    StudioSection {
        objectName: "studioAssignmentEditor"
        visible: !!panel.assignment
        title: "Animación asignada"
        summary: panel.assignment ? panel.animName(panel.assignment.anim) : ""
        symbol: "motion"
        StudioChoiceRow {
            objectName: "studioAssignmentAnim"
            title: "Animación"; ids: panel.animIds; labels: panel.animNames
            current: panel.assignment ? panel.assignment.anim : ""
            onChosen: value => panel.editAssignment(a => { a.anim = value; if (Studio.preset(value)) a.params = Object.assign(Studio.paramsDefaults(value), {intensity: a.params.intensity, speed: a.params.speed, delay: a.params.delay}) })
        }
        Label { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: panel.ui.label; text: "Aplicada a: " + (panel.assignment ? panel.targetsName(panel.assignment.targets) : "") }
        Flow {
            Layout.fillWidth: true; spacing: 6
            StudioButton { text: "Usar la selección actual"; enabled: panel.settings.selection.length > 0; onClicked: panel.editAssignment(a => { a.targets = panel.settings.selection.slice() }) }
            StudioButton { text: "Reloj completo"; onClicked: panel.editAssignment(a => { a.targets = ["clock"] }) }
        }
        StudioChoiceRow {
            objectName: "studioAssignmentTrigger"
            title: "Se reproduce"; ids: Studio.TRIGGERS.map(x => x.id); labels: Studio.TRIGGERS.map(x => x.name)
            current: panel.assignment ? panel.assignment.trigger : "manual"
            onChosen: value => panel.editAssignment(a => { a.trigger = value })
        }
        StudioHint { visible: !!panel.assignment && panel.assignment.trigger === "hover"; text: "El paso del cursor no bloquea el escritorio: el reloj solo observa el puntero, sin capturar clics." }
        StudioHint { visible: !!panel.assignment && panel.assignment.trigger === "audio"; text: "Usa el audio del visualizador; solo funciona mientras el visualizador está activo. La sensibilidad se ajusta en «Vincular con la música»." }
        StudioChoiceRow {
            objectName: "studioAssignmentBand"
            visible: !!panel.assignment && panel.assignment.trigger === "audio"
            title: "Pulsa con"; ids: Studio.BANDS.map(b => b.id); labels: Studio.BANDS.map(b => b.name)
            current: panel.assignment && panel.assignment.band ? panel.assignment.band : "all"
            onChosen: value => panel.editAssignment(a => { a.band = value })
        }
        VisualizerSlider { visible: !!panel.assignment && panel.assignment.trigger === "interval"; Layout.fillWidth: true; controller: panel.controller; label: "Intervalo"; explanation: ""; from: 1; to: 3600; decimals: 0; suffix: " s"
            value: panel.assignment ? panel.assignment.interval : 10; onValueEdited: v => panel.editAssignment(a => { a.interval = v }, "interval") }
        VisualizerSlider { visible: !!panel.presetInfo; objectName: "studioAnimDuration"; Layout.fillWidth: true; controller: panel.controller; label: "Duración"; explanation: ""; from: 50; to: 10000; decimals: 0; suffix: " ms"
            value: panel.p.duration; onValueEdited: v => panel.editAssignment(a => { a.params.duration = v }, "duration") }
        VisualizerSlider { Layout.fillWidth: true; visible: !!panel.presetInfo; controller: panel.controller; label: "Intensidad"; explanation: ""; from: 0; to: 300; decimals: 0; suffix: " %"
            value: panel.p.intensity * 100; onValueEdited: v => panel.editAssignment(a => { a.params.intensity = v / 100 }, "intensity") }
        StudioChoiceRow {
            visible: !!panel.presetInfo && panel.presetInfo.directions.length > 0
            title: "Dirección"
            ids: panel.presetInfo ? panel.presetInfo.directions.map(d => d[0]) : []
            labels: panel.presetInfo ? panel.presetInfo.directions.map(d => d[1]) : []
            current: panel.p.direction
            onChosen: value => panel.editAssignment(a => { a.params.direction = value })
        }
        VisualizerSlider { Layout.fillWidth: true; controller: panel.controller; label: "Velocidad"; explanation: ""; from: 0.1; to: 5; decimals: 2; suffix: " ×"
            value: panel.p.speed; onValueEdited: v => panel.editAssignment(a => { a.params.speed = v }, "speed") }
        VisualizerSlider { Layout.fillWidth: true; controller: panel.controller; label: "Retraso"; explanation: ""; from: 0; to: 10000; decimals: 0; suffix: " ms"
            value: panel.p.delay; onValueEdited: v => panel.editAssignment(a => { a.params.delay = v }, "delay") }
        StudioChoiceRow {
            visible: !!panel.presetInfo
            title: "Curva de interpolación"; ids: Studio.EASES.map(x => x.id); labels: Studio.EASES.map(x => x.name)
            current: panel.p.easing
            onChosen: value => panel.editAssignment(a => { a.params.easing = value })
        }
        Flow {
            Layout.fillWidth: true; spacing: 6
            StudioButton { objectName: "studioTryAnimation"; text: "Probar"; symbol: "play"; kind: "primary"; onClicked: panel.settings.studioPlay(panel.assignmentId) }
            StudioButton {
                text: "Eliminar"; symbol: "trash"; kind: "danger"
                onClicked: { const id = panel.assignmentId; panel.settings.editStudio(d => { d.assignments = d.assignments.filter(a => a.id !== id) }, ""); panel.assignmentId = "" }
            }
        }
    }

    // -------------------------------------------------------- custom library
    StudioSection {
        objectName: "studioAnimationLibrary"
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
                objectName: "studioNewAnimation"; text: "Nueva"; symbol: "plus"
                onClicked: {
                    let id = ""
                    panel.settings.editStudio(d => {
                        id = Studio.newId(d, "a")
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
                    panel.settings.editStudio(d => { const a = Studio.copy(src); a.id = id = Studio.newId(d, "a"); a.name = src.name + " (copia)"; d.animations.push(a) }, "")
                    panel.animId = id
                }
            }
            StudioButton {
                enabled: !!panel.custom; text: "Eliminar"; symbol: "trash"; kind: "danger"
                onClicked: {
                    const id = panel.animId
                    panel.settings.editStudio(d => { d.animations = d.animations.filter(a => a.id !== id); d.assignments = d.assignments.filter(a => a.anim !== "custom:" + id) }, "")
                    panel.animId = ""
                }
            }
            StudioButton { text: "Importar…"; symbol: "import"; onClicked: importer.open() }
            StudioButton { enabled: !!panel.custom; text: "Exportar…"; symbol: "save"; onClicked: exporter.open() }
        }
        Label { Layout.fillWidth: true; visible: panel.fileError !== ""; text: panel.fileError; color: panel.ui.danger; wrapMode: Text.WordWrap }
        Label { visible: !!panel.custom; text: "Nombre"; color: panel.ui.label }
        StudioField { objectName: "studioAnimationName"; visible: !!panel.custom; Layout.fillWidth: true; text: panel.custom ? panel.custom.name : ""
            onTextEdited: { const id = panel.animId, name = text; panel.settings.editStudio(d => { const a = Studio.find(d.animations, id); if (!a || !name.trim()) return false; a.name = name }, "name" + id) } }
        ClockKeyframeEditor {
            objectName: "studioKeyframes"
            Layout.fillWidth: true
            settings: panel.settings
            manager: panel.manager
            animId: panel.animId
        }
    }

    // ------------------------------------------------------------------ audio
    StudioSection {
        objectName: "studioAudio"
        title: "Vincular con la música"
        summary: panel.doc && panel.doc.audio.enabled ? "Activado" : "Desactivado"
        symbol: "wave"
        expanded: false
        StudioToggle {
            objectName: "studioAudioEnabled"
            text: "Integración con audio"
            checked: !!panel.doc && panel.doc.audio.enabled
            onToggled: panel.settings.editStudio(d => { d.audio.enabled = checked }, "")
        }
        StudioHint { text: "Usa el audio que ya captura el visualizador (no inicia otra captura). Solo responde mientras el visualizador está activo." }
        VisualizerSlider {
            objectName: "studioAudioSensitivity"
            Layout.fillWidth: true; controller: panel.controller; label: "Sensibilidad"; explanation: ""; from: 25; to: 400; decimals: 0; suffix: " %"
            value: Math.round(Studio.sensitivity(panel.doc) * 100)
            onValueEdited: v => panel.settings.editStudio(d => { d.audio.sensitivity = v / 100 }, "audioSensitivity")
        }
        StudioHint { text: "Súbela si el reloj apenas reacciona o escuchas a volumen bajo; bájala si pulsa demasiado. Afecta a los pulsos y a los elementos vinculados." }
        StudioCaption { text: "Estilos musicales" }
        StudioChoiceRow {
            objectName: "studioStyleScope"
            title: "Aplicar a"; ids: ["clock", "selection"]; labels: ["Todo el reloj", "Solo la selección"]
            current: panel.styleSelectionOnly ? "selection" : "clock"
            onChosen: value => { panel.styleSelectionOnly = value === "selection" }
        }
        Label { visible: !panel.styleReady; Layout.fillWidth: true; wrapMode: Text.WordWrap; color: panel.ui.muted; text: "Selecciona al menos un elemento." }
        Repeater {
            model: Studio.MUSIC_STYLES
            delegate: RowLayout {
                id: styleRow
                required property var modelData
                Layout.fillWidth: true; spacing: 10
                StudioButton {
                    objectName: "studioMusicStyle_" + styleRow.modelData.id
                    Layout.preferredWidth: 120
                    enabled: panel.styleReady
                    text: styleRow.modelData.name
                    onClicked: panel.settings.editStudio(d => Studio.applyMusicStyle(d, styleRow.modelData.id, panel.styleIds), "")
                }
                StudioHint { Layout.fillWidth: true; text: styleRow.modelData.hint }
            }
        }
        StudioButton {
            objectName: "studioMusicStyleClear"
            enabled: panel.styleReady
            text: "Quitar vínculos con la música"
            onClicked: panel.settings.editStudio(d => { Studio.clearMusicStyle(d, panel.styleIds) }, "")
        }
        StudioHint { text: "Un estilo sustituye los vínculos con la música que hubiera; tus animaciones asignadas a mano se conservan. Puedes deshacerlo con Ctrl+Z." }
        StudioCaption { text: "Ajuste por elemento" }
        Label { visible: !panel.e; Layout.fillWidth: true; wrapMode: Text.WordWrap; color: panel.ui.muted; text: "Selecciona un elemento para vincular sus propiedades." }
        ColumnLayout {
            Layout.fillWidth: true
            visible: !!panel.e && !!panel.doc && panel.doc.audio.enabled
            StudioToggle { objectName: "studioAudioElement"; text: "Este elemento responde a la música"; checked: !!panel.e && panel.e.audio.enabled; onToggled: panel.settings.setElements([panel.e.id], "audio.enabled", checked) }
            StudioChoiceRow { title: "Banda"; ids: Studio.BANDS.map(b => b.id); labels: Studio.BANDS.map(b => b.name); current: panel.e ? panel.e.audio.band : "all"
                onChosen: value => panel.settings.setElements([panel.e.id], "audio.band", value) }
            Repeater {
                model: [["scale", "Escala"], ["opacity", "Opacidad"], ["glow", "Resplandor"], ["offset", "Desplazamiento"], ["color", "Color"]]
                delegate: VisualizerSlider {
                    required property var modelData
                    Layout.fillWidth: true; controller: panel.controller; label: modelData[1]; explanation: ""; from: 0; to: 100; decimals: 0; suffix: " %"
                    value: panel.e ? panel.e.audio[modelData[0]] : 0
                    onValueEdited: v => panel.settings.setElements([panel.e.id], "audio." + modelData[0], v)
                }
            }
            Label { visible: !!panel.e && panel.e.audio.color > 0; text: "Color con la música"; color: panel.ui.label }
            StudioColorEditor { visible: !!panel.e && panel.e.audio.color > 0; Layout.fillWidth: true; controller: panel.controller; contextKey: panel.manager.activeId + "/audioColor"
                value: panel.e ? panel.e.audio.colorTo : "#ffffff"; onColorEdited: c => panel.settings.setElements([panel.e.id], "audio.colorTo", c) }
        }
    }
}
