pragma ComponentBehavior: Bound
import QtQuick

// History graph drawn once per sample (no continuous animation). Several
// series share the same axis; the first one is filled.
Canvas {
    id: graph
    required property var service
    property var keys: ["cpu"]
    property var colors: ["#ff5b9a"]
    property bool longTerm: false
    // Fixed maximum (e.g. 100 for percentages) or 0 to scale automatically.
    property real maximum: 100
    property real minimumScale: 1
    property color grid: "#33ffffff"
    property bool fill: true
    property real lineWidth: 1.6
    property int points: longTerm ? 360 : service.settings.historyLength
    readonly property real peak: {
        void service.revision
        if (maximum > 0) return maximum
        let m = minimumScale
        for (const key of keys) for (const v of (longTerm ? service.longSeries(key) : service.series(key))) m = Math.max(m, v)
        return m * 1.15
    }
    renderStrategy: Canvas.Cooperative
    onPaint: {
        const ctx = getContext("2d")
        ctx.reset()
        const w = width, h = height
        ctx.strokeStyle = grid
        ctx.lineWidth = 1
        for (let i = 1; i < 4; i++) {
            const y = Math.round(h * i / 4) + .5
            ctx.beginPath(); ctx.moveTo(0, y); ctx.lineTo(w, y); ctx.stroke()
        }
        keys.forEach((key, index) => {
            const data = longTerm ? service.longSeries(key) : service.series(key)
            if (data.length < 2) return
            const color = colors[index % colors.length]
            const step = w / Math.max(1, points - 1)
            const start = w - (data.length - 1) * step
            ctx.beginPath()
            data.forEach((v, i) => {
                const x = start + i * step, y = h - 2 - Math.min(1, v / peak) * (h - 4)
                if (i === 0) ctx.moveTo(x, y); else ctx.lineTo(x, y)
            })
            if (fill && index === 0) {
                ctx.save()
                ctx.lineTo(w, h); ctx.lineTo(start, h); ctx.closePath()
                const gradient = ctx.createLinearGradient(0, 0, 0, h)
                gradient.addColorStop(0, Qt.alpha(color, .38))
                gradient.addColorStop(1, Qt.alpha(color, .02))
                ctx.fillStyle = gradient
                ctx.fill()
                ctx.restore()
                ctx.beginPath()
                data.forEach((v, i) => {
                    const x = start + i * step, y = h - 2 - Math.min(1, v / peak) * (h - 4)
                    if (i === 0) ctx.moveTo(x, y); else ctx.lineTo(x, y)
                })
            }
            ctx.strokeStyle = color
            ctx.lineWidth = lineWidth
            ctx.lineJoin = "round"
            ctx.stroke()
        })
    }
    Connections { target: graph.service; function onRevisionChanged() { if (graph.visible) graph.requestPaint() } }
    onVisibleChanged: if (visible) requestPaint()
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()
}
