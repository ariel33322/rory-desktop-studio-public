pragma ComponentBehavior: Bound
import QtQuick
import "DecorKit.js" as Kit

// Particle layer: petals, sparkles, butterflies or any motif of the catalog.
// "burst" plays once when the component opens; "ambient" loops while the
// component is visible; "reactive" loops with the audio level. Every particle
// is a pure function of a clock, so nothing runs while the host is idle.
Item {
    id: field
    required property var spec
    required property var host
    anchors.fill: parent
    opacity: spec.opacity
    readonly property var p: spec.particle
    readonly property int count: Math.max(0, Math.min(p.count, host.bus.perf.particleLimit))
    readonly property var colors: Kit.colorsFor(host.theme, spec.colors)
    readonly property bool looping: p.mode !== "burst"
    readonly property real level: p.mode === "reactive" ? (host.reactiveAllowed ? host.bus.audioLevel : 0) : 1
    readonly property var seeds: {
        const random = Kit.rng(spec.seed * 13 + 1)
        return Array.from({length: count}, () => [random(), random(), random(), random(), random()])
    }
    readonly property real clockMs: looping ? host.time * 1000 : host.entryElapsed
    visible: count > 0 && (looping ? host.ambientAllowed || p.mode === "reactive" : host.entryElapsed < host.entryMs)

    Repeater {
        model: field.count
        delegate: DecorMotif {
            id: particle
            required property int index
            readonly property var u: field.seeds[index] ?? [0, 0, 0, 0, 0]
            readonly property real life: field.p.life * (.75 + u[2] * .5)
            readonly property real delay: field.looping ? 0 : u[4] * Math.min(900, field.p.life * .45)
            readonly property real phi: field.looping
                ? ((field.clockMs * field.p.speed * (1 + field.level * .8) / life + u[0]) % 1)
                : (field.clockMs - delay) / life
            readonly property real k: Math.max(0, Math.min(1, phi))
            readonly property real dist: (70 + u[2] * 70) * field.p.speed * Math.max(.4, field.p.life / 2600)
            readonly property real cx: field.width / 2
            readonly property real cy: field.height / 2
            readonly property var origin: {
                const w = field.width, h = field.height, s = field.p.spread
                switch (field.p.area) {
                case "inside": return [u[0] * w, u[1] * h]
                case "above": return [w * (1 - s) / 2 + u[0] * w * s, 0]
                case "around": {
                    const t = u[0] * 2 * (w + h)
                    return t < w ? [t, 0] : t < w + h ? [w, t - w] : t < 2 * w + h ? [2 * w + h - t, h] : [0, 2 * (w + h) - t]
                }
                }
                return [w * (1 - s) / 2 + u[0] * w * s, h]
            }
            readonly property var pos: {
                const ph = u[3] * 6.28, wind = field.p.wind * (30 + u[3] * 30)
                switch (field.p.flow) {
                case "rise": return [origin[0] + wind * k + Math.sin(k * 5 + ph) * 8, origin[1] - dist * k]
                case "drift": return [origin[0] + ((u[3] - .5) * 2 + field.p.wind) * dist * k, origin[1] + Math.sin(k * 6 + ph) * 12]
                case "radial": {
                    const a = u[0] * 6.283
                    return [cx + Math.cos(a) * dist * k * 1.4, cy + Math.sin(a) * dist * k * 1.4]
                }
                case "orbit": {
                    const a = u[0] * 6.283 + k * 6.283, r = Math.min(field.width, field.height) / 2 * field.p.spread + 8 + u[1] * 14
                    return [cx + Math.cos(a) * r, cy + Math.sin(a) * r * .9]
                }
                }
                return [origin[0] + wind * k + Math.sin(k * 5 + ph) * 8, origin[1] + dist * (.42 * k + .58 * k * k)]
            }
            readonly property real size: field.p.size * (.6 + u[1] * .8)
            width: size
            height: size
            x: pos[0] - width / 2
            y: pos[1] - height / 2
            visible: phi > 0 && phi < 1
            opacity: Math.min(1, k * 10, (1 - k) * 4) * (field.p.mode === "reactive" ? Math.min(1, .15 + field.level * 1.6) : 1)
            rotation: (u[4] - .5) * 360 * field.p.spin * k + Math.sin(k * 7 + u[3] * 6) * 14 * field.p.spin
            motifId: field.p.sprite
            seed: index + 1
            colors: field.colors
            colorMs: 0
            minimumStroke: .4
        }
    }
}
