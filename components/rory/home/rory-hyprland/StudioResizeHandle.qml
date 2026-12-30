import QtQuick

// Rory Desktop Studio · tirador de un borde o una esquina de la ventana (StudioFrameControl).
// Archivo propio: Quickshell no carga en caliente componentes internos nuevos.
MouseArea {
    id: handle
    required property var control      // StudioFrameControl
    property bool l: false
    property bool t: false
    property bool r: false
    property bool b: false
    readonly property bool corner: (l || r) && (t || b)
    readonly property real band: 7
    readonly property real cornerSize: 18
    parent: control.card
    visible: control.resizable
    z: corner ? 31 : 30
    x: l ? 0 : r ? parent.width - width : cornerSize
    y: t ? 0 : b ? parent.height - height : cornerSize
    width: corner ? cornerSize : (l || r) ? band : Math.max(0, parent.width - 2 * cornerSize)
    height: corner ? cornerSize : (t || b) ? band : Math.max(0, parent.height - 2 * cornerSize)
    hoverEnabled: true
    preventStealing: true
    property point start
    property var g0: ({x: 0, y: 0, w: 0, h: 0})
    onPressed: event => {
        start = mapToItem(null, event.x, event.y)
        g0 = {x: control.card.x, y: control.card.y, w: control.card.width, h: control.card.height}
        control.activeHandles++
    }
    onPositionChanged: event => {
        if (!pressed) return
        const p = mapToItem(null, event.x, event.y), dx = p.x - start.x, dy = p.y - start.y
        const A = control.area, c = control.card
        if (r) c.width = Math.max(control.minW, Math.min(A.width - g0.x, g0.w + dx))
        if (b) c.height = Math.max(control.minH, Math.min(A.height - g0.y, g0.h + dy))
        if (l) {
            const right = g0.x + g0.w
            const x = Math.max(0, Math.min(right - control.minW, g0.x + dx))
            c.x = x; c.width = right - x
        }
        if (t) {
            const bottom = g0.y + g0.h
            const y = Math.max(control.minimumY, Math.min(bottom - control.minH, g0.y + dy))
            c.y = y; c.height = bottom - y
        }
    }
    onReleased: { control.activeHandles = Math.max(0, control.activeHandles - 1); control.commit() }
    onCanceled: { control.activeHandles = Math.max(0, control.activeHandles - 1); control.commit() }
}
