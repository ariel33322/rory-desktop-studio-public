import QtQuick

Canvas {
    id: wave
    property var levels: []
    onLevelsChanged: requestPaint()
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()

    onPaint: {
        const ctx = getContext("2d")
        ctx.clearRect(0, 0, width, height)
        if (levels.length < 2 || width <= 0 || height <= 0)
            return
        const mid = height / 2
        const step = width / (levels.length - 1)
        ctx.beginPath()
        for (let i = 0; i < levels.length; ++i) {
            const level = Math.min(100, Math.max(0, Number(levels[i]) || 0)) / 100
            const y = mid + (i % 2 ? 1 : -1) * level * mid * 0.95
            if (i === 0) ctx.moveTo(0, y)
            else ctx.lineTo(i * step, y)
        }
        ctx.strokeStyle = "#b94e70"
        ctx.lineWidth = 2
        ctx.stroke()
    }
}
