pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "ClockStudio.js" as Studio
import "StudioStyle.js" as S

// Rory System Monitor Studio keyframe editor, derived from Rory Clock Studio's
// (ClockKeyframeEditor.qml, typed for the clock's own store and left untouched).
// Same timeline, keys, interpolations and animation format.
// Every edit goes through the design history; the desktop is the preview and
// previews are temporary offsets that never change the design.
ColumnLayout {
    id: editor
    required property var monitor
    required property var controller
    property string animId: ""
    readonly property var ui: S.of(palette)
    readonly property var doc: monitor.view
    readonly property var anim: doc && animId ? Studio.find(doc.animations, animId) : null
    property real t: 0
    property bool playing: false
    property int track: 0
    property int key: -1
    readonly property var currentTrack: anim && anim.tracks[track] ? anim.tracks[track] : null
    readonly property var currentKey: currentTrack && key >= 0 && currentTrack.keys[key] ? currentTrack.keys[key] : null
    readonly property var prop: currentTrack ? Studio.property(currentTrack.prop) : null
    readonly property var previewTargets: monitor.selection.length ? monitor.selection : []
    readonly property var targetIds: [""].concat(doc ? doc.elements.map(e => e.id) : [])
    readonly property var targetNames: ["Indicadores asignados"].concat(doc ? doc.elements.map(e => e.name) : [])
    spacing: 8

    function targetName(id) { const i = targetIds.indexOf(id); return i >= 0 ? targetNames[i] : id }
    function edit(mutator, mergeKey) {
        const id = animId
        return monitor.editStudio(d => { const a = Studio.find(d.animations, id); if (!a) return false; return mutator(a, d) }, mergeKey || "")
    }
    function updatePreview() {
        monitor.preview = anim && visible ? {anim: anim, targets: previewTargets, t: t} : null
    }
    onAnimChanged: { if (track >= (anim ? anim.tracks.length : 0)) { track = 0; key = -1 } updatePreview() }
    onTChanged: updatePreview()
    onVisibleChanged: { if (!visible) playing = false; updatePreview() }
    onPreviewTargetsChanged: updatePreview()
    Component.onDestruction: if (monitor.preview) monitor.preview = null

    FrameAnimation {
        running: editor.playing && editor.visible && !!editor.anim
        onTriggered: {
            let next = editor.t + frameTime * 1000 / editor.anim.duration
            if (next >= 1) {
                if (editor.anim.loop) next = next % 1
                else { next = 1; editor.playing = false }
            }
            editor.t = next
        }
    }

    function valueAt(tr, at) {
        const p = Studio.property(tr.prop)
        const v = Studio.sampleTrack(tr, at, !!(p && p.color))
        return v === null ? (p ? p.neutral : 0) : v
    }
    function addKey() {
        if (!currentTrack) return
        const at = Math.round(t * 1000) / 1000, value = valueAt(currentTrack, at), index = track
        edit(a => {
            const tr = a.tracks[index]
            tr.keys = tr.keys.filter(k => Math.abs(k.t - at) > 0.0005).concat([{t: at, v: value, ease: "smooth"}])
            tr.keys.sort((x, y) => x.t - y.t)
        })
        key = currentTrack ? currentTrack.keys.findIndex(k => Math.abs(k.t - at) < 0.0005) : -1
    }
    function setKey(changes, mergeKey) {
        if (!currentKey) return
        const index = track, ki = key, at = changes.t
        edit(a => {
            const tr = a.tracks[index], k = tr.keys[ki]
            if (!k) return false
            Object.assign(k, changes)
            tr.keys.sort((x, y) => x.t - y.t)
        }, mergeKey)
        if (at !== undefined && currentTrack) key = currentTrack.keys.findIndex(k => Math.abs(k.t - at) < 0.0005)
    }

    Label {
        Layout.fillWidth: true; wrapMode: Text.WordWrap; color: editor.ui.muted; font.pixelSize: 12
        visible: !editor.anim
        text: "Crea o selecciona una animación de la biblioteca para editar sus fotogramas clave."
    }
    ColumnLayout {
        Layout.fillWidth: true; spacing: 8
        visible: !!editor.anim

        RowLayout {
            Layout.fillWidth: true; spacing: 6
            StudioButton { objectName: "kfPlay"; text: editor.playing ? "Pausa" : "Reproducir"; symbol: "play"; kind: "primary"
                onClicked: { if (!editor.playing && editor.t >= 1) editor.t = 0; editor.playing = !editor.playing } }
            StudioButton { objectName: "kfRestart"; text: "Reiniciar"; symbol: "refresh"; onClicked: { editor.t = 0; editor.playing = true } }
            StudioButton { text: "Detener"; onClicked: { editor.playing = false; editor.t = 0 } }
            Item { Layout.fillWidth: true }
            Label { color: editor.ui.label; font.pixelSize: 12
                text: editor.anim ? (editor.t * editor.anim.duration / 1000).toFixed(2) + " / " + (editor.anim.duration / 1000).toFixed(2) + " s" : "" }
        }
        StudioToggle { objectName: "kfLoop"; text: "Reproducción en bucle"; checked: !!editor.anim && editor.anim.loop; onToggled: editor.edit(a => { a.loop = checked }) }
        VisualizerSlider { objectName: "kfDuration"; Layout.fillWidth: true; controller: editor.controller; label: "Duración"; explanation: ""; from: 50; to: 20000; decimals: 0; suffix: " ms"
            value: editor.anim ? editor.anim.duration : 1000; onValueEdited: v => editor.edit(a => { a.duration = v }, "kf-duration") }

        // ------------------------------------------------------------ timeline
        Item {
            id: timeline
            objectName: "kfTimeline"
            Layout.fillWidth: true
            readonly property real labelWidth: 132
            readonly property real lane: Math.max(40, width - labelWidth - 8)
            readonly property int rows: editor.anim ? editor.anim.tracks.length : 0
            implicitHeight: 24 + Math.max(1, rows) * 28
            function xFor(t) { return labelWidth + t * lane }
            function tFor(x) { return Math.max(0, Math.min(1, (x - labelWidth) / lane)) }
            Rectangle { x: timeline.labelWidth; width: timeline.lane; height: parent.height; radius: 6; color: Qt.rgba(1, 1, 1, 0.04); border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.08) }
            Repeater {
                model: 11
                delegate: Rectangle {
                    required property int index
                    x: timeline.xFor(index / 10); y: 0; width: 1; height: index % 5 === 0 ? 10 : 6
                    color: editor.ui.faint
                }
            }
            MouseArea {
                // Scrub: click or drag on the ruler or an empty lane.
                x: timeline.labelWidth; width: timeline.lane; height: parent.height
                onPressed: mouse => { editor.playing = false; editor.t = timeline.tFor(mouse.x + timeline.labelWidth) }
                onPositionChanged: mouse => { if (pressed) editor.t = timeline.tFor(mouse.x + timeline.labelWidth) }
            }
            Repeater {
                model: timeline.rows
                delegate: Item {
                    id: lane
                    required property int index
                    readonly property var tr: editor.anim.tracks[index]
                    y: 22 + index * 28; width: timeline.width; height: 26
                    Rectangle { anchors.fill: parent; radius: 5; color: lane.index === editor.track ? Qt.rgba(1, 0.31, 0.49, 0.12) : "transparent" }
                    Label {
                        width: timeline.labelWidth - 6; x: 4; anchors.verticalCenter: parent.verticalCenter
                        elide: Text.ElideRight; font.pixelSize: 11; color: editor.ui.label
                        text: editor.targetName(lane.tr.target) + " · " + (Studio.property(lane.tr.prop) || {name: lane.tr.prop}).name
                        MouseArea { anchors.fill: parent; onClicked: { editor.track = lane.index; editor.key = -1 } }
                    }
                    Repeater {
                        model: lane.tr.keys.length
                        delegate: Rectangle {
                            id: diamond
                            required property int index
                            readonly property var k: lane.tr.keys[index]
                            readonly property bool chosen: lane.index === editor.track && index === editor.key
                            objectName: "kfKey_" + lane.index + "_" + index
                            x: timeline.xFor(k.t) - 7; anchors.verticalCenter: parent.verticalCenter
                            width: 14; height: 14; rotation: 45; radius: k.ease === "step" ? 0 : 3
                            color: chosen ? "#ff4f7d" : (Studio.property(lane.tr.prop) || {}).color ? k.v : "#e8d6dd"
                            border.width: chosen ? 2 : 1; border.color: chosen ? "#ffffff" : "#6d5562"
                            MouseArea {
                                anchors.fill: parent; anchors.margins: -4
                                preventStealing: true
                                property real startT: 0
                                property real startX: 0
                                onPressed: mouse => { editor.playing = false; editor.track = lane.index; editor.key = diamond.index; startT = diamond.k.t; startX = mapToItem(timeline, mouse.x, mouse.y).x; editor.t = diamond.k.t }
                                onPositionChanged: mouse => {
                                    if (!pressed) return
                                    const nt = Math.max(0, Math.min(1, Math.round((startT + (mapToItem(timeline, mouse.x, mouse.y).x - startX) / timeline.lane) * 1000) / 1000))
                                    editor.setKey({t: nt}, "kf-move")
                                    editor.t = nt
                                }
                            }
                        }
                    }
                }
            }
            Rectangle { objectName: "kfPlayhead"; x: timeline.xFor(editor.t); width: 2; height: parent.height; color: "#36d6ff" }
        }
        VisualizerSlider { objectName: "kfScrub"; Layout.fillWidth: true; controller: editor.controller; label: "Posición en la línea de tiempo"; explanation: ""; from: 0; to: 100; decimals: 1; suffix: " %"
            value: editor.t * 100; onValueEdited: v => { editor.playing = false; editor.t = v / 100 } }

        // -------------------------------------------------------------- tracks
        StudioCaption { text: "Pistas" }
        StudioChoiceRow { id: newTarget; title: "Elemento"; ids: editor.targetIds; labels: editor.targetNames; current: chosenId; property string chosenId: ""; onChosen: value => chosenId = value }
        StudioChoiceRow { id: newProp; title: "Propiedad"; ids: Studio.PROPERTIES.map(p => p.id); labels: Studio.PROPERTIES.map(p => p.name); current: chosenId; property string chosenId: "x"; onChosen: value => chosenId = value }
        Flow {
            Layout.fillWidth: true; spacing: 6
            StudioButton {
                objectName: "kfAddTrack"; text: "Añadir pista"; symbol: "plus"
                onClicked: {
                    const target = newTarget.chosenId, propId = newProp.chosenId, p = Studio.property(propId)
                    let added = -1
                    editor.edit(a => {
                        if (a.tracks.some(tr => tr.target === target && tr.prop === propId)) return false
                        a.tracks.push({target: target, prop: propId, keys: [{t: 0, v: p.neutral, ease: "smooth"}, {t: 1, v: p.neutral, ease: "smooth"}]})
                        added = a.tracks.length - 1
                    })
                    if (added >= 0) { editor.track = added; editor.key = 0 }
                }
            }
            StudioButton { objectName: "kfAddKey"; enabled: !!editor.currentTrack; text: "Añadir fotograma aquí"; symbol: "plus"; onClicked: editor.addKey() }
            StudioButton {
                enabled: !!editor.currentTrack; text: "Eliminar pista"; symbol: "trash"; kind: "danger"
                onClicked: { const i = editor.track; editor.edit(a => { a.tracks.splice(i, 1) }); editor.track = 0; editor.key = -1 }
            }
        }

        // ------------------------------------------------------- selected key
        StudioSection {
            objectName: "kfKeyEditor"
            visible: !!editor.currentKey
            title: "Fotograma clave"
            summary: editor.currentKey ? Math.round(editor.currentKey.t * 1000) / 10 + " % · " + (Studio.find(Studio.EASES, editor.currentKey.ease) || {name: ""}).name : ""
            symbol: "motion"
            VisualizerSlider { objectName: "kfKeyTime"; Layout.fillWidth: true; controller: editor.controller; label: "Tiempo"; explanation: ""; from: 0; to: 100; decimals: 1; suffix: " %"
                value: editor.currentKey ? editor.currentKey.t * 100 : 0; onValueEdited: v => { editor.setKey({t: Math.round(v * 10) / 1000}, "kf-time"); editor.t = Math.round(v * 10) / 1000 } }
            VisualizerSlider {
                objectName: "kfKeyValue"
                visible: !!editor.prop && !editor.prop.color
                Layout.fillWidth: true; controller: editor.controller
                label: editor.prop ? editor.prop.name : "Valor"; explanation: ""
                from: editor.prop && !editor.prop.color ? editor.prop.min : 0; to: editor.prop && !editor.prop.color ? editor.prop.max : 1
                decimals: editor.prop && !editor.prop.color ? editor.prop.decimals : 0; suffix: editor.prop && editor.prop.unit ? editor.prop.unit : ""
                value: editor.currentKey && typeof editor.currentKey.v === "number" ? editor.currentKey.v : 0
                onValueEdited: v => { editor.setKey({v: v}, "kf-value"); editor.updatePreview() }
            }
            StudioColorEditor {
                visible: !!editor.prop && !!editor.prop.color
                Layout.fillWidth: true; controller: editor.controller; showRgb: true
                contextKey: "monitor/kf/" + editor.animId + "/" + editor.track + "/" + editor.key
                value: editor.currentKey && typeof editor.currentKey.v === "string" ? editor.currentKey.v : "#ffffff"
                onColorEdited: c => editor.setKey({v: c}, "kf-color")
            }
            StudioChoiceRow { title: "Interpolación hasta el siguiente"; ids: Studio.EASES.map(x => x.id); labels: Studio.EASES.map(x => x.name)
                current: editor.currentKey ? editor.currentKey.ease : "smooth"; onChosen: value => editor.setKey({ease: value}) }
            Flow {
                Layout.fillWidth: true; spacing: 6
                StudioButton {
                    objectName: "kfDuplicateKey"; text: "Duplicar"; symbol: "copy"
                    onClicked: {
                        const k = editor.currentKey, index = editor.track
                        const at = Math.abs(editor.t - k.t) > 0.001 ? Math.round(editor.t * 1000) / 1000 : Math.min(1, Math.round((k.t + 0.1) * 1000) / 1000)
                        editor.edit(a => { const tr = a.tracks[index]; tr.keys = tr.keys.filter(x => Math.abs(x.t - at) > 0.0005).concat([{t: at, v: k.v, ease: k.ease}]); tr.keys.sort((x, y) => x.t - y.t) })
                        editor.key = editor.currentTrack.keys.findIndex(x => Math.abs(x.t - at) < 0.0005)
                        editor.t = at
                    }
                }
                StudioButton {
                    objectName: "kfDeleteKey"; text: "Eliminar"; symbol: "trash"; kind: "danger"
                    onClicked: { const index = editor.track, ki = editor.key; editor.edit(a => { a.tracks[index].keys.splice(ki, 1) }); editor.key = -1 }
                }
            }
        }
        StudioHint { text: "Las animaciones no cambian el diseño ni los datos medidos: al terminar, detenerse o cerrar el editor, los indicadores vuelven a su aspecto. Desplazamientos, escala y opacidad se suman a los valores del diseño. Vista previa sobre: " + (editor.monitor.selection.length ? "la selección actual" : "todos los indicadores") + "." }
    }
}
