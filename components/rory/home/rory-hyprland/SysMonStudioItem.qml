pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import "SysMonStudio.js" as M
import "decor"

// One element of Rory System Monitor Studio: an indicator (one metric drawn as
// text, bar, arc, needle, history graph…) or a decoration. It reads the
// shared measurements and never changes them; animations arrive as a
// temporary overlay (ov) and never touch the design.
Item {
    id: item
    required property var element
    required property var monitor
    required property var host
    property var ov: null
    property bool selected: false
    property bool editable: false
    property bool pointerWanted: false
    signal pressedOn(var mouse)
    readonly property var e: element
    readonly property bool isMetric: e.kind === "metric"
    readonly property bool graphic: isMetric && e.view !== "text"
    readonly property var o: ov || neutral
    readonly property var neutral: M.overlay()

    // ------------------------------------------------------------- value
    readonly property var res: isMetric ? M.resolve(monitor.sample, e.metric, e.arg, monitor.ctx) : null
    readonly property var parts: isMetric ? M.format(res, e.metric, e) : null
    readonly property string valueString: parts ? M.valueText(parts, e) : ""
    readonly property real value: res && res.state === "ok" && res.v !== null ? res.v : NaN
    readonly property var hist: isMetric && M.isHistory(e.view) ? monitor.history(e) : []
    readonly property int historyRevision: monitor.historyRevision
    readonly property real lo: e.range === "metric" ? 0 : e.min
    readonly property real hi: {
        if (e.range === "fixed") return Math.max(e.min + 1e-9, e.max)
        if (e.range === "metric") return res && res.max ? res.max : Math.max(1e-9, e.max)
        void historyRevision
        let m = isNaN(value) ? 0 : value
        for (const v of hist) m = Math.max(m, v)
        return Math.max(e.history.minScale, m) * 1.15
    }
    readonly property real targetFrac: isNaN(value) ? 0 : Math.max(0, Math.min(1, (value - lo) / Math.max(1e-9, hi - lo)))
    property int bandIndex: -1
    readonly property string stateKey: res ? res.key : ""

    // ------------------------------------------------------------- colours
    readonly property int segmentCount: e.view === "segments" || e.view === "segarc" ? e.segments : e.view === "histogram" ? Math.max(1, hist.length) : 1
    readonly property int colorEpoch: M.epoch(e.color.change, e.color.interval, e.color.change === "sample" ? 0 : host.now, monitor.samples)
    readonly property var colorSet: M.colors(e, segmentCount, colorEpoch)
    readonly property string ruleTarget: {
        if (!res) return e.fill.color
        if (res.state === "ok" && !isNaN(value)) return M.bandColor(e.thresholds, bandIndex, value, e.color.blend) || e.fill.color
        if (res.state === "ok" && res.text) return M.bandColor(e.thresholds, 0, 0, false) || e.fill.color
        if (res.state === "suspended") return e.suspendedColor || e.naColor
        return e.naColor
    }
    readonly property string fillTarget: o.fill !== "" ? o.fill : e.color.mode === "value" ? ruleTarget : colorSet.single
    // Shown colours (smoothly when the design asks for it).
    property string ruleInk: ruleTarget
    property string fillInk: fillTarget
    function tinted(c) { return o.tint > 0 && o.tintColor ? mixHex(c, o.tintColor, o.tint) : c }
    function mixHex(a, b, t) { const x = Qt.color(a), y = Qt.color(b); return Qt.rgba(x.r + (y.r - x.r) * t, x.g + (y.g - x.g) * t, x.b + (y.b - x.b) * t, x.a + (y.a - x.a) * t) + "" }
    readonly property color fillColor: tinted(fillInk)
    readonly property color ruleColor: tinted(ruleInk)
    readonly property color strokeColor: o.stroke !== "" ? o.stroke : e.rules.stroke ? ruleColor : e.stroke.color
    readonly property color trackColor: e.rules.track ? Qt.rgba(ruleColor.r, ruleColor.g, ruleColor.b, 0.25) : e.track.color
    readonly property color neonInk: e.rules.neon ? ruleColor : e.neon.color !== "" ? e.neon.color : fillColor

    // ------------------------------------------------------------- tweens (layer ticker)
    property real frac: targetFrac
    property real fracFrom: 0
    property real fracTo: 0
    property double fracStart: 0
    property bool fracMoving: false
    property string ruleFrom: ""
    property string fillFrom: ""
    property double colorStart: 0
    property bool colorMoving: false
    readonly property bool tweening: fracMoving || colorMoving
    // Counted once per item, whatever order bindings and destruction happen in.
    property bool counted: false
    onTweeningChanged: if (tweening !== counted && host) { host.tweens += tweening ? 1 : -1; counted = tweening }
    Component.onDestruction: if (counted && host) { host.tweens -= 1; counted = false }
    function startFrac() {
        // Changes smaller than half a pixel of the longest side are not animated.
        const px = Math.max(1, Math.max(e.width, e.height) * e.scale * (e.view === "ring" || e.view === "arc" || e.view === "segarc" || e.view === "needle" ? Math.PI : 1))
        if (!(e.transition > 0) || !host.animate || !graphic || M.isHistory(e.view) || Math.abs(targetFrac - frac) * px < 0.5) { fracMoving = false; frac = targetFrac; return }
        fracFrom = frac; fracTo = targetFrac; fracStart = Date.now(); fracMoving = true
    }
    // Whether the threshold colour / the fill colour are drawn at all: colours
    // nobody sees change instantly and never start the ticker.
    readonly property bool usesRule: isMetric && (e.color.mode === "value" || e.rules.stroke || e.rules.bg || e.rules.neon || e.rules.track
        || ["name", "value", "unit", "icon"].some(k => e.labels[k].visible && e.labels[k].rule))
    readonly property bool usesFill: (graphic && e.fill.enabled) || ["rect", "panel", "ellipse", "line"].indexOf(e.kind) >= 0
        || (e.neon.enabled && !e.rules.neon && e.neon.color === "")
    function startColors() {
        const smooth = e.color.transition === "smooth" && e.color.duration > 0 && host.animate
        const ruleMoves = smooth && usesRule && ruleInk !== ruleTarget
        const fillMoves = smooth && usesFill && fillInk !== fillTarget
        if (!ruleMoves && !fillMoves) { colorMoving = false; ruleInk = ruleTarget; fillInk = fillTarget; return }
        ruleFrom = ruleMoves ? ruleInk : ruleTarget; fillFrom = fillMoves ? fillInk : fillTarget
        if (!ruleMoves) ruleInk = ruleTarget
        if (!fillMoves) fillInk = fillTarget
        colorStart = Date.now(); colorMoving = true
    }
    function step(now) {
        if (fracMoving) {
            const t = Math.min(1, (now - fracStart) / e.transition)
            frac = fracFrom + (fracTo - fracFrom) * (1 - Math.pow(1 - t, 3))
            if (t >= 1) fracMoving = false
        }
        if (colorMoving) {
            const t = Math.min(1, (now - colorStart) / e.color.duration)
            ruleInk = mixHex(ruleFrom, ruleTarget, t)
            fillInk = mixHex(fillFrom, fillTarget, t)
            if (t >= 1) { colorMoving = false; ruleInk = ruleTarget; fillInk = fillTarget }
        }
    }
    Connections { target: item.host; enabled: item.tweening; function onFrame(now) { item.step(now) } }
    onTargetFracChanged: startFrac()
    onRuleTargetChanged: startColors()
    onFillTargetChanged: startColors()
    onResChanged: if (res) bandIndex = M.band(e.thresholds, isNaN(value) ? null : value, bandIndex, e.hysteresis)
    onElementChanged: { bandIndex = M.band(e.thresholds, isNaN(value) ? null : value, -1, e.hysteresis); frac = targetFrac; fracMoving = false; colorMoving = false; ruleInk = ruleTarget; fillInk = fillTarget; art.dirty() }

    // ------------------------------------------------------------- geometry
    x: e.x + o.dx
    y: e.y + o.dy
    width: graphic || !isMetric ? e.width : Math.max(1, valueLabel.width)
    height: graphic || !isMetric ? e.height : Math.max(1, valueLabel.height)
    scale: e.scale * o.scale
    rotation: e.rotation + o.rot
    opacity: e.opacity * o.opacity
    transformOrigin: Item.TopLeft
    visible: e.visible
    // Area of the element (graphic, texts and background) in its own coordinates.
    readonly property rect extent: {
        let x0 = 0, y0 = 0, x1 = width, y1 = height
        for (const t of [nameLabel, valueLabel, unitLabel, iconLabel]) {
            if (!t.visible) continue
            x0 = Math.min(x0, t.x); y0 = Math.min(y0, t.y); x1 = Math.max(x1, t.x + t.width); y1 = Math.max(y1, t.y + t.height)
        }
        const p = isMetric && e.bg.enabled ? e.bg.padding : 0
        return Qt.rect(x0 - p, y0 - p, x1 - x0 + 2 * p, y1 - y0 + 2 * p)
    }

    // ------------------------------------------------------------- background
    Rectangle {
        visible: item.isMetric && item.e.bg.enabled
        x: item.extent.x; y: item.extent.y; width: item.extent.width; height: item.extent.height
        radius: item.e.bg.radius
        color: item.e.rules.bg ? Qt.rgba(item.ruleColor.r, item.ruleColor.g, item.ruleColor.b, Qt.color(item.e.bg.color).a) : item.e.bg.color
        border.width: item.e.bg.borderWidth
        border.color: item.e.bg.borderColor
    }

    // ------------------------------------------------------------- decorations
    Rectangle {
        id: box
        visible: item.e.kind === "rect" || item.e.kind === "panel" || item.e.kind === "line"
        width: item.e.width; height: item.e.height
        radius: item.e.kind === "line" ? 0 : Math.min(item.e.corner, Math.min(width, height) / 2)
        color: item.e.fill.enabled && item.e.color.mode !== "gradient" ? item.fillColor : "transparent"
        border.width: item.e.kind === "line" ? 0 : item.e.stroke.enabled ? item.e.stroke.width + item.o.strokeW : 0
        border.color: item.strokeColor
        gradient: item.e.fill.enabled && item.e.color.mode === "gradient" ? stopsGradient : null
        Gradient {
            id: stopsGradient
            orientation: Math.abs(Math.sin(item.e.color.angle * Math.PI / 180)) > 0.7 ? Gradient.Vertical : Gradient.Horizontal
            stops: item.gradientStops
        }
        Loader {
            anchors.fill: parent
            active: item.e.kind === "panel" && item.e.decor && item.visible
            sourceComponent: DecorHost { component: "monitor"; theme: item.monitor.studio ? item.monitor.studio.roryBarTheme : "crimson"; pointerEnabled: false; open: true }
        }
    }
    property list<GradientStop> gradientStops
    Component { id: stopFactory; GradientStop {} }
    readonly property var stopSpec: e.color.mode === "gradient" ? (colorSet.gradient || e.color.gradient) : []
    onStopSpecChanged: {
        const made = []
        for (const s of stopSpec) made.push(stopFactory.createObject(item, {position: s.pos, color: s.color}))
        const old = Array.from(gradientStops)
        gradientStops = made
        for (const g of old) g.destroy()
    }
    Shape {
        visible: item.e.kind === "ellipse"
        width: item.e.width; height: item.e.height
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            fillColor: item.e.fill.enabled ? item.fillColor : "transparent"
            strokeColor: item.e.stroke.enabled ? item.strokeColor : "transparent"
            strokeWidth: item.e.stroke.enabled ? item.e.stroke.width : -1
            PathAngleArc { centerX: item.e.width / 2; centerY: item.e.height / 2; radiusX: Math.max(0.5, item.e.width / 2 - item.e.stroke.width / 2); radiusY: Math.max(0.5, item.e.height / 2 - item.e.stroke.width / 2); startAngle: 0; sweepAngle: 360 }
        }
    }
    Loader {
        active: item.e.kind === "image" && item.e.source !== ""
        width: item.e.width; height: item.e.height
        sourceComponent: Image {
            source: item.e.source
            asynchronous: true
            sourceSize: Qt.size(Math.min(4096, item.e.width * 2), Math.min(4096, item.e.height * 2))
            fillMode: item.e.fit === "cover" ? Image.PreserveAspectCrop : item.e.fit === "stretch" ? Image.Stretch : item.e.fit === "original" ? Image.Pad : Image.PreserveAspectFit
        }
    }

    // ------------------------------------------------------------- graphic
    SysMonStudioFx {
        source: art
        visible: item.graphic
        shadowOn: item.e.shadow.enabled || item.o.shadow > 0
        shadowColor: item.e.shadow.color
        shadowDx: item.e.shadow.dx; shadowDy: item.e.shadow.dy; shadowBlur: item.e.shadow.blur
        shadowOpacity: Math.min(1, (item.e.shadow.enabled ? item.e.shadow.opacity : 0) + item.o.shadow)
        neonLevel: (item.e.neon.enabled ? item.e.neon.intensity : 0) + item.o.neon
        neonColor: item.neonInk
        neonRadius: item.e.neon.radius
    }
    Canvas {
        id: art
        visible: item.graphic
        width: item.e.width; height: item.e.height
        renderStrategy: Canvas.Cooperative
        function dirty() { if (visible && available) requestPaint() }
        onPaint: item.paint(getContext("2d"))
        onAvailableChanged: dirty()
        onVisibleChanged: dirty()
        onWidthChanged: dirty()
        onHeightChanged: dirty()
    }
    // Repaint only when the drawn length moves by at least a quarter of a pixel.
    property real paintedFrac: -1
    readonly property real fracPixels: Math.max(1, Math.max(e.width, e.height) * e.scale * (["ring", "arc", "segarc", "needle"].indexOf(e.view) >= 0 ? Math.PI : 1))
    onFracChanged: if (!M.isHistory(e.view) && (Math.abs(frac - paintedFrac) * fracPixels >= 0.25 || (frac === 0) !== (paintedFrac === 0))) { paintedFrac = frac; art.dirty() }
    onFillColorChanged: if (usesFill) art.dirty()
    onRuleColorChanged: if (usesRule) art.dirty()
    onStrokeColorChanged: art.dirty()
    onColorSetChanged: art.dirty()
    onHistoryRevisionChanged: if (M.isHistory(e.view)) art.dirty()
    onHiChanged: art.dirty()

    function rad(deg) { return (deg - 90) * Math.PI / 180 }
    function segColor(i, n) {
        if (colorSet.chars) return tinted(colorSet.chars[i % colorSet.chars.length])
        if (e.color.mode === "gradient") return tinted(sampleStops(n > 1 ? i / (n - 1) : 0))
        if (e.color.mode === "value") {
            const v = lo + (i + 1) / n * (hi - lo)
            return tinted(M.bandColor(e.thresholds, M.band(e.thresholds, v), v, e.color.blend) || e.fill.color)
        }
        return fillColor + ""
    }
    function sampleStops(t) {
        const stops = colorSet.gradient || e.color.gradient
        if (!stops.length) return fillColor + ""
        if (t <= stops[0].pos) return stops[0].color
        for (let i = 1; i < stops.length; ++i)
            if (t <= stops[i].pos) { const a = stops[i - 1], b = stops[i]; return mixHex(a.color, b.color, (t - a.pos) / Math.max(1e-6, b.pos - a.pos)) }
        return stops[stops.length - 1].color
    }
    function roundRect(ctx, x, y, w, h, r) {
        r = Math.max(0, Math.min(r, w / 2, h / 2))
        ctx.beginPath()
        ctx.moveTo(x + r, y); ctx.lineTo(x + w - r, y); ctx.arcTo(x + w, y, x + w, y + r, r)
        ctx.lineTo(x + w, y + h - r); ctx.arcTo(x + w, y + h, x + w - r, y + h, r)
        ctx.lineTo(x + r, y + h); ctx.arcTo(x, y + h, x, y + h - r, r)
        ctx.lineTo(x, y + r); ctx.arcTo(x, y, x + r, y, r)
        ctx.closePath()
    }
    // Arc in slices so gradients and per-segment colours follow the direction of the sweep.
    function arcSlices(ctx, cx, cy, r, from, sweep, colorAt) {
        const n = e.color.mode === "gradient" || e.color.mode === "value" ? Math.max(1, Math.ceil(Math.abs(sweep) / 6)) : 1
        for (let i = 0; i < n; ++i) {
            const a = from + sweep * i / n, b = from + sweep * (i + 1) / n + (i < n - 1 ? Math.sign(sweep) * 0.6 : 0)
            ctx.strokeStyle = colorAt(n > 1 ? (i + 0.5) / n : 1)
            ctx.beginPath(); ctx.arc(cx, cy, r, rad(a), rad(b), sweep < 0); ctx.stroke()
        }
    }
    function markPositions() { return e.marks.map(m => ({f: Math.max(0, Math.min(1, (m.value - lo) / Math.max(1e-9, hi - lo))), color: m.color, width: m.width})) }
    function paint(ctx) {
        ctx.reset()
        if (!graphic) return
        const w = art.width, h = art.height, view = e.view, th = e.thickness
        const fillAt = t => e.color.mode === "gradient" ? sampleStops(t)
            : e.color.mode === "value" ? M.bandColor(e.thresholds, M.band(e.thresholds, lo + t * frac * (hi - lo)), lo + t * frac * (hi - lo), e.color.blend) || e.fill.color
            : fillColor + ""
        const strokeOn = e.stroke.enabled || o.strokeW > 0, sw = (e.stroke.enabled ? e.stroke.width : 0) + o.strokeW
        if (view === "hbar" || view === "vbar") {
            const horiz = view === "hbar", len = (horiz ? w : h) * frac
            const r = e.rounded ? Math.min(e.corner, (horiz ? h : w) / 2) : 0
            if (e.track.enabled) { ctx.fillStyle = trackColor; roundRect(ctx, 0, 0, w, h, r); ctx.fill() }
            if (len > 0.25) {
                if (e.color.mode === "gradient") {
                    const g = horiz ? ctx.createLinearGradient(e.reverse ? w : 0, 0, e.reverse ? 0 : w, 0)
                        : ctx.createLinearGradient(0, e.reverse ? 0 : h, 0, e.reverse ? h : 0)
                    for (const s of (colorSet.gradient || e.color.gradient)) g.addColorStop(s.pos, tinted(s.color))
                    ctx.fillStyle = g
                } else ctx.fillStyle = e.color.mode === "value" ? ruleColor : fillColor
                if (horiz) roundRect(ctx, e.reverse ? w - len : 0, 0, len, h, r)
                else roundRect(ctx, 0, e.reverse ? 0 : h - len, w, len, r)
                ctx.fill()
            }
            for (const m of markPositions()) {
                ctx.strokeStyle = m.color; ctx.lineWidth = m.width; ctx.beginPath()
                if (horiz) { const x = e.reverse ? w - m.f * w : m.f * w; ctx.moveTo(x, -2); ctx.lineTo(x, h + 2) }
                else { const y = e.reverse ? m.f * h : h - m.f * h; ctx.moveTo(-2, y); ctx.lineTo(w + 2, y) }
                ctx.stroke()
            }
            if (strokeOn) { ctx.strokeStyle = strokeColor; ctx.lineWidth = sw; roundRect(ctx, sw / 2, sw / 2, w - sw, h - sw, r); ctx.stroke() }
            return
        }
        if (view === "segments") {
            const n = e.segments, horiz = w >= h, gap = e.gap
            const segLen = ((horiz ? w : h) - gap * (n - 1)) / n, lit = Math.round(frac * n)
            const r = e.rounded ? Math.min(e.corner, segLen / 2, (horiz ? h : w) / 2) : 0
            for (let i = 0; i < n; ++i) {
                const k = e.reverse ? n - 1 - i : i
                const pos = k * (segLen + gap)
                const on = i < lit
                if (!on && !e.track.enabled) continue
                ctx.fillStyle = on ? segColor(i, n) : trackColor
                if (horiz) roundRect(ctx, pos, 0, segLen, h, r)
                else roundRect(ctx, 0, h - pos - segLen, w, segLen, r)
                ctx.fill()
                if (strokeOn) { ctx.strokeStyle = strokeColor; ctx.lineWidth = sw; ctx.stroke() }
            }
            return
        }
        if (view === "color") {
            ctx.fillStyle = e.color.mode === "value" ? ruleColor : fillColor
            roundRect(ctx, 0, 0, w, h, e.corner); ctx.fill()
            if (strokeOn) { ctx.strokeStyle = strokeColor; ctx.lineWidth = sw; roundRect(ctx, sw / 2, sw / 2, w - sw, h - sw, e.corner); ctx.stroke() }
            return
        }
        if (view === "ring" || view === "arc" || view === "segarc" || view === "needle") {
            const cx = w / 2, cy = h / 2, R = Math.max(1, Math.min(w, h) / 2 - th / 2 - 1)
            const sweep = (view === "ring" ? 360 : e.sweep) * (e.reverse ? -1 : 1), start = e.start
            ctx.lineWidth = th
            ctx.lineCap = e.rounded && view !== "segarc" && view !== "ring" ? "round" : "butt"
            if (view === "segarc") {
                const n = e.segments, gapDeg = e.gap / R * 180 / Math.PI
                const seg = (Math.abs(sweep) - gapDeg * (n - 1)) / n, dir = Math.sign(sweep), lit = Math.round(frac * n)
                for (let i = 0; i < n; ++i) {
                    if (i >= lit && !e.track.enabled) continue
                    ctx.strokeStyle = i < lit ? segColor(i, n) : trackColor
                    const a = start + dir * i * (seg + gapDeg)
                    ctx.beginPath(); ctx.arc(cx, cy, R, rad(a), rad(a + dir * seg), dir < 0); ctx.stroke()
                }
            } else {
                if (e.track.enabled) {
                    ctx.strokeStyle = trackColor
                    ctx.lineWidth = view === "needle" ? Math.max(1, th * 0.5) : th
                    ctx.beginPath(); ctx.arc(cx, cy, R, rad(start), rad(start + sweep), sweep < 0); ctx.stroke()
                    ctx.lineWidth = th
                }
                if (view !== "needle" && frac > 0.001) arcSlices(ctx, cx, cy, R, start, sweep * frac, fillAt)
            }
            for (const m of markPositions()) {
                const a = rad(start + sweep * m.f)
                ctx.strokeStyle = m.color; ctx.lineWidth = m.width; ctx.lineCap = "butt"; ctx.beginPath()
                ctx.moveTo(cx + Math.cos(a) * (R - th / 2 - 2), cy + Math.sin(a) * (R - th / 2 - 2))
                ctx.lineTo(cx + Math.cos(a) * (R + th / 2 + 1), cy + Math.sin(a) * (R + th / 2 + 1))
                ctx.stroke()
            }
            if (view === "needle") {
                const a = rad(start + sweep * frac)
                ctx.strokeStyle = e.color.mode === "value" ? ruleColor : fillColor
                ctx.lineWidth = Math.max(1.5, th / 3); ctx.lineCap = "round"
                ctx.beginPath(); ctx.moveTo(cx, cy); ctx.lineTo(cx + Math.cos(a) * (R - th / 2), cy + Math.sin(a) * (R - th / 2)); ctx.stroke()
                ctx.fillStyle = ctx.strokeStyle
                ctx.beginPath(); ctx.arc(cx, cy, Math.max(2.5, th / 2), 0, Math.PI * 2); ctx.fill()
            }
            if (strokeOn) {
                ctx.strokeStyle = strokeColor; ctx.lineWidth = sw; ctx.lineCap = "butt"
                for (const rr of [R - th / 2, R + th / 2]) { ctx.beginPath(); ctx.arc(cx, cy, rr, rad(start), rad(start + sweep), sweep < 0); ctx.stroke() }
            }
            return
        }
        // History graphs: exactly the original monitor's mapping (inset, fill fade).
        const data = hist, cap = monitor.historyCapacity(e), inset = e.history.inset
        const auto = e.history.scale === "auto"
        let peak = hi, base = auto ? 0 : lo
        if (e.history.grid) {
            ctx.strokeStyle = e.history.gridColor; ctx.lineWidth = 1
            for (let i = 1; i < e.history.gridLines; i++) {
                const gy = Math.round(h * i / e.history.gridLines) + .5
                ctx.beginPath(); ctx.moveTo(0, gy); ctx.lineTo(w, gy); ctx.stroke()
            }
        }
        for (const m of markPositions()) {
            const my = h - inset - m.f * (h - 2 * inset)
            ctx.strokeStyle = m.color; ctx.lineWidth = m.width; ctx.beginPath(); ctx.moveTo(0, my); ctx.lineTo(w, my); ctx.stroke()
        }
        if (data.length < 2 && view !== "histogram") return
        const step = w / Math.max(1, cap - 1), start = w - (data.length - 1) * step
        const yOf = v => h - inset - Math.min(1, Math.max(0, (v - base) / Math.max(1e-9, peak - base))) * (h - 2 * inset)
        const ink = e.color.mode === "value" ? ruleColor + "" : fillColor + ""
        if (view === "histogram") {
            const bw = Math.max(1, step - e.gap)
            for (let i = 0; i < data.length; ++i) {
                const v = data[i], x = start + i * step - bw / 2, y = yOf(v)
                ctx.fillStyle = e.color.mode === "value" ? (M.bandColor(e.thresholds, M.band(e.thresholds, v), v, e.color.blend) || ink) : colorSet.chars ? segColor(i, data.length) : ink
                ctx.fillRect(Math.max(0, x), y, Math.min(bw, w - Math.max(0, x)), h - inset - y)
            }
            return
        }
        const pts = data.map((v, i) => ({x: start + i * step, y: yOf(v)}))
        const trace = () => {
            ctx.beginPath()
            ctx.moveTo(pts[0].x, pts[0].y)
            if (!e.history.smooth || pts.length < 3) { for (let i = 1; i < pts.length; ++i) ctx.lineTo(pts[i].x, pts[i].y); return }
            // Monotone cubic (Fritsch–Carlson): passes through every sample and never overshoots, so peaks stay real.
            const n = pts.length, dx = [], dy = [], m = [], tan = []
            for (let i = 0; i < n - 1; ++i) { dx.push(pts[i + 1].x - pts[i].x); dy.push(pts[i + 1].y - pts[i].y); m.push(dy[i] / dx[i]) }
            tan.push(m[0])
            for (let i = 1; i < n - 1; ++i) tan.push(m[i - 1] * m[i] <= 0 ? 0 : (m[i - 1] + m[i]) / 2)
            tan.push(m[n - 2])
            for (let i = 0; i < n - 1; ++i) {
                if (m[i] === 0) { tan[i] = 0; tan[i + 1] = 0; continue }
                const a = tan[i] / m[i], b = tan[i + 1] / m[i], s = a * a + b * b
                if (s > 9) { const t = 3 / Math.sqrt(s); tan[i] = t * a * m[i]; tan[i + 1] = t * b * m[i] }
            }
            for (let i = 0; i < n - 1; ++i) {
                const d = dx[i] / 3
                ctx.bezierCurveTo(pts[i].x + d, pts[i].y + tan[i] * d, pts[i + 1].x - d, pts[i + 1].y - tan[i + 1] * d, pts[i + 1].x, pts[i + 1].y)
            }
        }
        trace()
        if (view === "area") {
            ctx.save()
            ctx.lineTo(w, h); ctx.lineTo(start, h); ctx.closePath()
            const gradient = ctx.createLinearGradient(0, 0, 0, h)
            gradient.addColorStop(0, Qt.alpha(ink, e.history.fillTop))
            gradient.addColorStop(1, Qt.alpha(ink, e.history.fillBottom))
            ctx.fillStyle = gradient
            ctx.fill()
            ctx.restore()
            trace()
        }
        ctx.strokeStyle = ink
        ctx.lineWidth = th
        ctx.lineJoin = "round"
        ctx.stroke()
        if (strokeOn) { ctx.strokeStyle = strokeColor; ctx.lineWidth = sw; ctx.strokeRect(sw / 2, sw / 2, w - sw, h - sw) }
    }

    // ------------------------------------------------------------- texts
    readonly property bool labelsOn: isMetric
    SysMonStudioText {
        id: nameLabel
        styleSpec: item.isMetric ? item.e.labels.name : item.e.kind === "icon" ? item.e.labels.icon : item.e.labels.name
        visible: (item.isMetric || item.e.kind === "text" || item.e.kind === "icon") && styleSpec.visible && text !== ""
        text: item.isMetric ? (styleSpec.text !== "" ? styleSpec.text : item.e.name)
            : item.e.kind === "icon" ? item.e.glyph
            : item.e.kind === "text" ? M.fillTokens(item.e.text, item.monitor.sample, item.monitor.ctx, item.e) : ""
        ink: styleSpec.rule ? item.ruleColor : styleSpec.color
        extraSpacing: item.o.spacing; extraStroke: item.o.strokeW; extraShadow: item.o.shadow; extraNeon: item.o.neon
        neonOverride: item.e.rules.neon ? item.ruleColor : "transparent"
    }
    SysMonStudioText {
        id: valueLabel
        styleSpec: item.e.labels.value
        visible: item.isMetric && styleSpec.visible && text !== ""
        text: item.valueString
        ink: styleSpec.rule ? item.ruleColor : styleSpec.color
        extraSpacing: item.o.spacing; extraStroke: item.o.strokeW; extraShadow: item.o.shadow; extraNeon: item.o.neon
        neonOverride: item.e.rules.neon ? item.ruleColor : "transparent"
    }
    SysMonStudioText {
        id: unitLabel
        styleSpec: item.e.labels.unit
        visible: item.isMetric && item.e.unitMode === "separate" && styleSpec.visible && text !== ""
        text: item.parts && item.parts.state === "ok" ? item.parts.unit : ""
        ink: styleSpec.rule ? item.ruleColor : styleSpec.color
        extraSpacing: item.o.spacing; extraStroke: item.o.strokeW
    }
    SysMonStudioText {
        id: iconLabel
        styleSpec: item.e.labels.icon
        visible: item.isMetric && styleSpec.visible && text !== ""
        text: styleSpec.text
        ink: styleSpec.rule ? item.ruleColor : styleSpec.color
        extraNeon: item.o.neon
    }

    // ------------------------------------------------------------- pointer
    // Only in edit mode, or for interactions the user enabled (details, right click, hover).
    Rectangle {
        visible: item.selected && item.editable
        x: item.extent.x - 3; y: item.extent.y - 3; width: item.extent.width + 6; height: item.extent.height + 6
        color: "transparent"; radius: 4
        border.width: 1.5 / Math.max(0.1, item.scale); border.color: "#ff5b9a"
    }
    MouseArea {
        x: item.extent.x; y: item.extent.y; width: item.extent.width; height: item.extent.height
        enabled: item.editable || item.pointerWanted
        hoverEnabled: item.pointerWanted || item.editable
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: item.editable ? (item.e.locked ? Qt.ForbiddenCursor : Qt.SizeAllCursor) : Qt.ArrowCursor
        onEntered: item.host.hoverChanged(item, true)
        onExited: item.host.hoverChanged(item, false)
        onPressed: mouse => item.host.pressed(item, mouse, this)
        onPositionChanged: mouse => { if (pressed) item.host.dragged(item, mouse, this) }
        onReleased: mouse => item.host.released(item, mouse, this)
    }
}
