import QtQuick
import "BarFx.js" as F

// Rory Bar Studio · fase 4 · ampliación tipo dock de una fila de elementos.
// Compara el puntero con la disposición BASE (sin ampliar), así el elemento
// señalado no cambia mientras crecen los demás (sin parpadeos de selección).
// Se suaviza en el planificador compartido y se detiene al llegar al reposo.
QtObject {
    id: mag
    property var engine: null
    property var cfg: null                   // fx.magnify
    property var centers: []                 // centros base a lo largo de la fila
    property var sizes: []                   // tamaños base
    property var pointer: null               // posición del puntero a lo largo de la fila (null = fuera)
    property int fps: 30
    readonly property bool enabled: !!cfg && cfg.enabled && !!engine && !engine.paused
    property var scale: []
    property var shift: []
    property var lift: []
    property real extra: 0
    property var goal: ({scale: [], shift: [], lift: [], extra: 0})
    property bool ticking: false
    property double last: 0
    function at(list, i, rest) { return i < list.length ? list[i] : rest }
    function retarget() {
        if (!enabled) { scale = []; shift = []; lift = []; extra = 0; return }
        goal = F.magnifyRow(cfg, centers, sizes, pointer)
        if (!ticking && engine) { ticking = true; last = Date.now(); engine.join(mag) }
    }
    onPointerChanged: retarget()
    onCentersChanged: retarget()
    onCfgChanged: retarget()
    onEnabledChanged: retarget()
    function fxTick(now) {
        const dt = Math.min(80, now - last); last = now
        const k = 1 - Math.exp(-cfg.response * dt / 1000)
        const n = goal.scale.length
        const s = [], sh = [], l = []
        let done = true
        for (let i = 0; i < n; i++) {
            const a = at(scale, i, 1), b = goal.scale[i]
            const x = Math.abs(b - a) < .002 ? b : a + (b - a) * k
            const c = at(shift, i, 0), d = goal.shift[i]
            const y = Math.abs(d - c) < .2 ? d : c + (d - c) * k
            const e = at(lift, i, 0), f = goal.lift[i]
            const z = Math.abs(f - e) < .2 ? f : e + (f - e) * k
            if (x !== b || y !== d || z !== f) done = false
            s.push(x); sh.push(y); l.push(z)
        }
        scale = s; shift = sh; lift = l
        extra = Math.abs(goal.extra - extra) < .3 ? goal.extra : extra + (goal.extra - extra) * k
        if (extra !== goal.extra) done = false
        if (done) { ticking = false; return false }
        return true
    }
    Component.onDestruction: if (ticking && engine) engine.leave(mag)
}
