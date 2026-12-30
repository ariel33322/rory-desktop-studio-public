pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import "AudioLayers.js" as Layers
import "WaveEngine.js" as Waves
import "ParticleEngine.js" as Particles
import "StudioStyle.js" as S

// Selectable miniature of a visualizer effect or look. Waves and particles are drawn by the real
// engines with a synthetic spectrum; it only animates under the pointer or with keyboard focus.
Rectangle {
    id: card
    required property string label
    // Layers as in the V2 document, back to front.
    required property var layers
    property string hint: ""
    property bool selected: false
    // Overrides the layers' colour when set.
    property string tint: ""
    readonly property var ui: S.of(palette)
    readonly property bool playing: visible && (mouse.containsMouse || activeFocus)
    signal clicked()

    implicitWidth: 104
    implicitHeight: 92
    radius: ui.radius
    color: selected ? ui.selected : mouse.containsMouse ? ui.hover : ui.field
    border.width: selected || activeFocus ? 2 : 1
    border.color: activeFocus ? ui.focus : selected ? ui.accent : mouse.containsMouse ? ui.borderStrong : ui.border
    Behavior on color { enabled: !card.ui.legacy; ColorAnimation { duration: S.fast } }
    activeFocusOnTab: true
    Accessible.role: Accessible.Button
    Accessible.name: label + (selected ? ", seleccionado" : "")
    Accessible.description: hint
    Keys.onReturnPressed: card.clicked()
    Keys.onEnterPressed: card.clicked()
    Keys.onSpacePressed: card.clicked()
    ToolTip.visible: hint !== "" && mouse.containsMouse
    ToolTip.text: hint
    ToolTip.delay: 450
    onLayersChanged: canvas.reset()
    onTintChanged: canvas.requestPaint()

    Canvas {
        id: canvas
        objectName: "effectPreview"
        anchors { left: parent.left; right: parent.right; top: parent.top; bottom: caption.top; margins: 4 }
        property var engineStates: null
        property var ringPoints: null
        property var barPoints: null
        property real cachedScale: 1
        property var levels: Array(64).fill(0)
        property real time: 0
        property var peaks: Array(40).fill(0)
        function reset() { engineStates = null; ringPoints = null; barPoints = null; requestPaint() }
        function advance(dt) {
            if (!engineStates || !card.layers || !card.layers.length) return
            time += dt
            const beat = Math.pow(Math.max(0, Math.sin(time * 6.2)), 6)
            let energy = 0
            for (let i = 0; i < 64; ++i) {
                const x = i / 63
                const v = (.32 + .55 * beat) * Math.exp(-x * 4.2) + .3 * Math.pow(.5 + .5 * Math.sin(x * 19 + time * 3.1), 2) * (1 - x * .55)
                levels[i] += (Math.min(1, v) - levels[i]) * Math.min(1, dt * 14)
                energy += levels[i] / 64
            }
            for (let i = 0; i < card.layers.length; ++i) {
                const layer = card.layers[i], state = engineStates[i]
                if (!state) continue
                if (layer.type === "waves") Waves.step(state, state.params, levels, energy, dt)
                else if (layer.type === "particles") Particles.step(state, state.params, state.route, state.scale, energy, .7, dt)
            }
            for (let i = 0; i < peaks.length; ++i) peaks[i] = Math.max(Waves.sample(levels, i / peaks.length, true), peaks[i] - .5 * dt)
        }
        function circle(count) {
            const r = Math.min(width, height) * .27, points = []
            for (let i = 0; i < count; ++i) {
                const a = -Math.PI / 2 + i / count * 2 * Math.PI
                points.push({x: width / 2 + r * Math.cos(a), y: height / 2 + r * Math.sin(a), nx: Math.cos(a), ny: Math.sin(a)})
            }
            return points
        }
        function drawBars(ctx, layer, points, scale, color) {
            const p = layer.params.bars, style = layer.styles.bars, width = Math.max(1, p.thickness * scale * .8)
            ctx.strokeStyle = color; ctx.fillStyle = color; ctx.lineWidth = width
            ctx.lineCap = style === "rounded" || style === "peaks" ? "round" : "butt"
            ctx.globalAlpha = layer.common.opacity / 100
            ctx.beginPath()
            for (let i = 0; i < points.length; ++i) {
                const a = points[i], length = (4 + p.length * Math.sqrt(Waves.sample(levels, i / points.length, true))) * scale
                const x = a.x + a.nx * length, y = a.y + a.ny * length
                if (style === "dots") ctx.ellipse(x - width * .8, y - width * .8, width * 1.6, width * 1.6)
                else if (style === "segmented") for (let d = 0; d < length; d += 3.2) {
                    const e = Math.min(length, d + 2)
                    ctx.moveTo(a.x + a.nx * d, a.y + a.ny * d); ctx.lineTo(a.x + a.nx * e, a.y + a.ny * e)
                }
                else { ctx.moveTo(a.x, a.y); ctx.lineTo(x, y) }
                if (style === "peaks") {
                    const top = (6 + p.length * Math.sqrt(peaks[i])) * scale + 1.5, px = a.x + a.nx * top, py = a.y + a.ny * top
                    ctx.moveTo(px - a.ny * width * .6, py + a.nx * width * .6); ctx.lineTo(px + a.ny * width * .6, py - a.nx * width * .6)
                }
            }
            if (style === "dots") ctx.fill()
            else ctx.stroke()
        }
        onWidthChanged: reset()
        onHeightChanged: reset()
        onPaint: {
            const ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            if (width < 8 || height < 8 || !card.layers || !card.layers.length) return
            if (!engineStates) {
                ringPoints = circle(72)
                barPoints = circle(40)
                cachedScale = Math.min(width, height) * .27 / 130
                // Fixed seeds and a short warm-up: a still card shows the effect already formed.
                engineStates = card.layers.map(layer => layer.type === "waves"
                    ? Object.assign(Waves.create(), {params: Object.assign({}, layer.params.waves, {representation: layer.styles.waves})})
                    : layer.type === "particles" ? Object.assign(Particles.create(layer.params.particles.maximum, layer.params.particles.mode, 7),
                        {params: Layers.particleConfig(layer), route: Particles.path(ringPoints), scale: cachedScale}) : {})
                time = 0; levels.fill(0); peaks.fill(0)
                for (let i = 0; i < 34; ++i) advance(.045)
            }
            const main = card.tint || card.layers[0].common.color
            for (let i = 0; i < card.layers.length; ++i) {
                const layer = card.layers[i], state = engineStates[i], color = card.tint || layer.common.color
                ctx.save()
                if (layer.type === "waves") Waves.draw(ctx, state, state.params, ringPoints, cachedScale * 1.25, color, layer.common.opacity)
                else if (layer.type === "particles") {
                    state.params.color = card.tint || layer.common.color
                    Particles.draw(ctx, state, state.params, main, cachedScale * 1.9)
                } else drawBars(ctx, layer, barPoints, cachedScale, color)
                ctx.restore()
            }
        }
        Timer {
            interval: 33; repeat: true; running: card.playing && canvas.engineStates !== null
            onTriggered: { canvas.advance(.033); canvas.requestPaint() }
        }
    }
    Text {
        id: caption
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 5 }
        horizontalAlignment: Text.AlignHCenter
        text: card.label
        color: card.selected ? card.ui.strong : card.ui.text
        font.pixelSize: S.type.caption
        font.weight: card.selected ? Font.DemiBold : Font.Normal
        elide: Text.ElideRight
    }
    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: card.clicked()
    }
}
