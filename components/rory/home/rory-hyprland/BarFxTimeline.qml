pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "BarFx.js" as F

// Rory Bar Studio · fase 4 · línea de tiempo de una animación: pistas
// (propiedades compatibles del elemento), fotogramas clave que se añaden,
// mueven y borran, cursor de reproducción, reproducir/pausar/reiniciar, paso a
// paso y vista previa de un instante sobre el elemento real (modo de
// previsualización: no cambia el diseño ni genera pasos de deshacer hasta soltar).
ColumnLayout {
    id: tl
    required property var fe                     // BarFxEditor
    required property var anim
    required property int animIndex
    readonly property var ui: fe.ui
    readonly property string base: "anims." + animIndex
    property real u: 0                           // instante (0–1) del cursor
    property bool playing: false
    property int selTrack: -1
    property int selKey: -1
    readonly property var selected: selTrack >= 0 && selTrack < anim.tracks.length && selKey >= 0 && selKey < anim.tracks[selTrack].keys.length ? anim.tracks[selTrack].keys[selKey] : null
    readonly property var run: fe.run
    Layout.fillWidth: true
    spacing: 8
    function setTracks(tracks) { fe.setFx(base + ".tracks", tracks) }
    function tracksCopy() { return F.copy(anim.tracks) }
    function preview() { if (!fe.engine) return; if (!fe.engine.preview) fe.engine.startPreview(); if (run) run.previewAt(anim.id, u) }
    onUChanged: if (playing || dragging) preview()
    property bool dragging: false
    Component.onDestruction: if (run) run.previewAt("", 0)
    Timer {
        interval: 33; repeat: true; running: tl.playing
        property double last: 0
        onRunningChanged: last = Date.now()
        onTriggered: {
            const now = Date.now(), dt = now - last; last = now
            let next = tl.u + dt * tl.anim.speed / Math.max(16, tl.anim.duration)
            if (next >= 1) { if (tl.anim.infinite || tl.anim.loops > 1) next = next % 1; else { next = 1; tl.playing = false } }
            tl.u = next
        }
    }
    // Controles de reproducción
    RowLayout {
        Layout.fillWidth: true
        spacing: 4
        StudioButton { text: tl.playing ? "Pausar" : "Reproducir"; symbol: tl.playing ? "" : "play"; kind: "primary"; onClicked: { if (!tl.playing && tl.u >= 1) tl.u = 0; tl.playing = !tl.playing; tl.preview() } }
        StudioToolButton { text: "⏮"; Accessible.name: "Reiniciar"; onClicked: { tl.u = 0; tl.preview() } }
        StudioToolButton { text: "‹"; Accessible.name: "Retroceder un fotograma"; onClicked: { tl.playing = false; tl.u = Math.max(0, tl.u - 33 / tl.anim.duration); tl.preview() } }
        StudioToolButton { text: "›"; Accessible.name: "Avanzar un fotograma"; onClicked: { tl.playing = false; tl.u = Math.min(1, tl.u + 33 / tl.anim.duration); tl.preview() } }
        Label { Layout.fillWidth: true; horizontalAlignment: Text.AlignRight; text: Math.round(tl.u * tl.anim.duration) + " / " + tl.anim.duration + " ms"; color: tl.ui.muted }
        StudioButton { text: "En la barra"; symbol: "play"; kind: "ghost"; enabled: !!tl.run; onClicked: { if (!tl.fe.engine.preview) tl.fe.engine.startPreview(); tl.run.previewAt("", 0); tl.run.restart(tl.anim.id) } }
    }
    StudioHint { visible: !tl.run; text: "La vista previa sobre la barra necesita que el elemento esté en pantalla (barra visible y con comportamientos)." }
    // Regla de tiempo + pistas
    Item {
        id: board
        Layout.fillWidth: true
        readonly property real labelW: 118
        readonly property real laneW: Math.max(40, width - labelW - 8)
        implicitHeight: 26 + Math.max(1, tl.anim.tracks.length) * 30
        function xOf(t) { return labelW + t * laneW }
        function tOf(x) { return Math.max(0, Math.min(1, (x - labelW) / laneW)) }
        Rectangle { x: board.labelW; y: 0; width: board.laneW; height: 22; radius: 4; color: tl.ui.field; border.color: tl.ui.border
            Repeater {
                model: 11
                delegate: Item {
                    required property int index
                    x: index / 10 * board.laneW; height: 22
                    Rectangle { width: 1; height: index % 5 === 0 ? 10 : 5; color: tl.ui.muted }
                    Text { visible: index % 5 === 0 && index < 10; x: 3; y: 9; text: Math.round(index / 10 * tl.anim.duration) + ""; color: tl.ui.faint; font.pixelSize: 9 }
                }
            }
            MouseArea {   // arrastrar el cursor por la regla
                anchors.fill: parent
                onPressed: mouse => { tl.playing = false; tl.dragging = true; tl.u = board.tOf(mouse.x + board.labelW) }
                onPositionChanged: mouse => tl.u = board.tOf(mouse.x + board.labelW)
                onReleased: { tl.dragging = false; tl.preview() }
            }
        }
        Repeater {
            model: tl.anim.tracks.length
            delegate: Item {
                id: lane
                required property int index
                readonly property var tr: tl.anim.tracks[index]
                y: 26 + index * 30; width: board.width; height: 28
                Text { width: board.labelW - 26; height: 28; verticalAlignment: Text.AlignVCenter; text: F.channels[lane.tr.prop].name; color: tl.ui.text; elide: Text.ElideRight; font.pixelSize: 11 }
                StudioToolButton { x: board.labelW - 26; y: 2; width: 24; height: 24; text: "×"; enabled: !tl.fe.locked; Accessible.name: "Quitar pista"
                    onClicked: { const t = tl.tracksCopy(); t.splice(lane.index, 1); tl.selTrack = -1; tl.selKey = -1; tl.setTracks(t) } }
                Rectangle {
                    x: board.labelW; width: board.laneW; height: 28; radius: 4
                    color: tl.selTrack === lane.index ? tl.ui.selected : tl.ui.field; border.color: tl.ui.border
                    // Doble clic: nuevo fotograma con el valor de ese instante.
                    MouseArea {
                        anchors.fill: parent
                        enabled: !tl.fe.locked
                        onClicked: mouse => { tl.u = board.tOf(mouse.x + board.labelW); tl.selTrack = lane.index; tl.selKey = -1; tl.preview() }
                        onDoubleClicked: mouse => {
                            const t = Math.round(board.tOf(mouse.x + board.labelW) * 1000) / 1000
                            const tracks = tl.tracksCopy(), tr = tracks[lane.index]
                            if (tr.keys.length >= F.limits.keys || tr.keys.some(k => Math.abs(k.t - t) < .005)) return
                            const v = F.sampleTrack(tr, t)
                            tr.keys.push({t: t, v: v === undefined ? F.designValue(tr.prop, tl.fe.lookOf(), tl.fe.sizeOf()) ?? (F.channels[tr.prop].rest ?? 0) : v, ease: "in-out"})
                            tr.keys.sort((a, b) => a.t - b.t)
                            tl.selTrack = lane.index; tl.selKey = tr.keys.findIndex(k => k.t === t)
                            tl.setTracks(tracks)
                        }
                    }
                    Repeater {
                        model: lane.tr.keys.length
                        delegate: Rectangle {
                            id: dia
                            required property int index
                            readonly property var k: lane.tr.keys[index]
                            readonly property bool sel: tl.selTrack === lane.index && tl.selKey === index
                            property real dragT: -1
                            width: 12; height: 12; rotation: 45
                            x: (dragT >= 0 ? dragT : k.t) * board.laneW - 6; y: 8
                            color: sel ? tl.ui.accent : tl.ui.strong
                            border.color: tl.ui.border
                            MouseArea {
                                anchors.fill: parent; anchors.margins: -4
                                enabled: !tl.fe.locked
                                cursorShape: Qt.SizeHorCursor
                                onPressed: { tl.selTrack = lane.index; tl.selKey = dia.index; tl.playing = false }
                                onPositionChanged: mouse => { if (pressed) { const p = mapToItem(board, mouse.x, mouse.y); dia.dragT = board.tOf(p.x) } }
                                onReleased: {
                                    if (dia.dragT < 0) return
                                    const t = Math.round(dia.dragT * 1000) / 1000
                                    dia.dragT = -1
                                    const tracks = tl.tracksCopy(), tr = tracks[lane.index]
                                    tr.keys[dia.index].t = t
                                    const moved = tr.keys[dia.index]
                                    tr.keys.sort((a, b) => a.t - b.t)
                                    tl.selKey = tr.keys.indexOf(moved)
                                    tl.setTracks(tracks)
                                }
                            }
                        }
                    }
                }
            }
        }
        Rectangle {   // cursor de reproducción
            x: board.xOf(tl.u) - 1; y: 0; width: 2; height: board.height
            color: tl.ui.accent
        }
    }
    Label { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: tl.ui.muted; font.pixelSize: 11
        text: "Doble clic en una pista: nuevo fotograma en ese instante. Arrastra los rombos para moverlos; la regla mueve el cursor y previsualiza ese instante." }
    // Pistas nuevas (solo propiedades compatibles con el elemento)
    RowLayout {
        Layout.fillWidth: true
        StudioCombo {
            id: newTrack
            Layout.fillWidth: true
            enabled: !tl.fe.locked
            readonly property var free: F.channelsFor(tl.fe.kind).filter(c => !tl.anim.tracks.some(t => t.prop === c))
            model: free.map(c => F.channels[c].name)
        }
        StudioButton {
            text: "Añadir pista"; symbol: "plus"; kind: "ghost"
            enabled: !tl.fe.locked && newTrack.free.length > 0 && tl.anim.tracks.length < F.limits.tracks
            onClicked: {
                const prop = newTrack.free[newTrack.currentIndex]
                const c = F.channels[prop]
                const d = F.designValue(prop, tl.fe.lookOf(), tl.fe.sizeOf())
                const a = d !== null && d !== undefined ? d : c.type === "color" ? "#e94978" : c.type === "disc" ? c.values[0] : (c.rest ?? 0)
                const b = c.type === "num" ? (c.rel === "mul" ? 1.2 * (a || 1) : c.rel === "add" ? 20 : Math.min(c.range[1], (a || 0) + 10)) : c.type === "color" ? "#5a8cff" : c.values[c.values.length - 1]
                const tracks = tl.tracksCopy()
                tracks.push({prop: prop, keys: [{t: 0, v: a, ease: "in-out"}, {t: 1, v: b, ease: "in-out"}]})
                tl.setTracks(tracks)
            }
        }
    }
    // Fotograma elegido
    ColumnLayout {
        Layout.fillWidth: true
        visible: !!tl.selected
        spacing: 4
        readonly property var tr: tl.selTrack >= 0 && tl.selTrack < tl.anim.tracks.length ? tl.anim.tracks[tl.selTrack] : null
        readonly property var ch: tr ? F.channels[tr.prop] : null
        id: keyBox
        Label { text: keyBox.ch ? "Fotograma · " + keyBox.ch.name : ""; color: tl.ui.label; font.bold: true }
        RowLayout {
            Layout.fillWidth: true
            Label { text: "Instante (ms)"; color: tl.ui.label }
            StudioField {
                Layout.preferredWidth: 90
                enabled: !tl.fe.locked
                text: tl.selected ? String(Math.round(tl.selected.t * tl.anim.duration)) : ""
                onEditingFinished: {
                    const ms = Number(text); if (!Number.isFinite(ms)) return
                    const tracks = tl.tracksCopy(), tr = tracks[tl.selTrack], k = tr.keys[tl.selKey]
                    k.t = Math.max(0, Math.min(1, ms / tl.anim.duration))
                    tr.keys.sort((a, b) => a.t - b.t); tl.selKey = tr.keys.indexOf(k)
                    tl.setTracks(tracks)
                }
            }
            Label { text: "Interpolación"; color: tl.ui.label }
            StudioCombo {
                Layout.fillWidth: true
                enabled: !tl.fe.locked
                readonly property var list: F.easings.filter(e => e !== "bezier" && e !== "spring")
                model: list.map(e => F.easingNames[e])
                currentIndex: tl.selected ? Math.max(0, list.indexOf(tl.selected.ease)) : 0
                onActivated: i => { const tracks = tl.tracksCopy(); tracks[tl.selTrack].keys[tl.selKey].ease = list[i]; tl.setTracks(tracks) }
            }
        }
        VisualizerSlider {
            Layout.fillWidth: true
            visible: !!keyBox.ch && keyBox.ch.type === "num"
            controller: tl.fe.ed.inputs; explanation: ""
            label: "Valor"
            from: keyBox.ch && keyBox.ch.range ? keyBox.ch.range[0] : 0
            to: keyBox.ch && keyBox.ch.range ? Math.min(keyBox.ch.range[1], keyBox.ch.range[1] > 2000 ? 2000 : keyBox.ch.range[1]) : 1
            decimals: keyBox.ch && keyBox.ch.decimals ? keyBox.ch.decimals : 0
            suffix: keyBox.ch ? keyBox.ch.unit || "" : ""
            value: tl.selected && typeof tl.selected.v === "number" ? tl.selected.v : 0
            enabled: !tl.fe.locked
            onValueEdited: v => { const tracks = tl.tracksCopy(); tracks[tl.selTrack].keys[tl.selKey].v = v; tl.fe.setFx(tl.base + ".tracks", tracks, tl.base + "/key") }
        }
        BarColorField {
            Layout.fillWidth: true
            visible: !!keyBox.ch && keyBox.ch.type === "color"
            label: "Color"
            store: tl.fe.store; controller: tl.fe.ed.inputs; colors: tl.fe.ed.colors
            enabled: !tl.fe.locked
            contextKey: "fx/" + tl.anim.id + "/" + tl.selTrack + "/" + tl.selKey
            value: tl.selected && typeof tl.selected.v === "string" ? tl.selected.v : "#ffffff"
            onPicked: v => { if (!/^#[0-9a-f]{6}$/i.test(v)) return; const tracks = tl.tracksCopy(); tracks[tl.selTrack].keys[tl.selKey].v = v; tl.setTracks(tracks) }
        }
        StudioCombo {
            Layout.fillWidth: true
            visible: !!keyBox.ch && keyBox.ch.type === "disc"
            enabled: !tl.fe.locked
            model: keyBox.ch && keyBox.ch.values ? keyBox.ch.values.map(String) : []
            currentIndex: keyBox.ch && keyBox.ch.values && tl.selected ? Math.max(0, keyBox.ch.values.indexOf(tl.selected.v)) : 0
            onActivated: i => { const tracks = tl.tracksCopy(); tracks[tl.selTrack].keys[tl.selKey].v = keyBox.ch.values[i]; tl.setTracks(tracks) }
        }
        StudioButton {
            text: "Eliminar fotograma"; symbol: "trash"; kind: "danger"
            enabled: !tl.fe.locked && !!keyBox.tr && keyBox.tr.keys.length > 1
            onClicked: { const tracks = tl.tracksCopy(); tracks[tl.selTrack].keys.splice(tl.selKey, 1); tl.selKey = -1; tl.setTracks(tracks) }
        }
    }
}
