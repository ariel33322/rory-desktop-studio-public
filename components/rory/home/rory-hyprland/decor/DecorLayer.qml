pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import "DecorKit.js" as Kit

// One decoration layer: a motif repeated following its distribution and
// symmetry, with entry/exit, ambient, interaction and reactive animations.
// All motion is computed from the host's clocks, so a layer costs nothing
// while its host is closed or hidden.
Item {
    id: layerItem
    required property var spec
    required property var host
    anchors.fill: parent
    clip: spec.clip
    opacity: spec.opacity
    readonly property bool isImage: spec.motif === "image"
    readonly property var importInfo: isImage ? host.bus.importInfo(spec.image) : null
    readonly property string imageUrl: isImage ? host.bus.assetUrl(spec.image) : ""
    readonly property var base: isImage ? {w: importInfo?.width ?? 100, h: importInfo?.height ?? 100}
        : (Kit.motif(spec.motif, {aspect: spec.aspect, seed: spec.seed}) ?? {w: 100, h: 100})
    readonly property bool stretch: !isImage && Kit.stretchable.includes(spec.motif)
    readonly property var items: Kit.instances(spec, width, height, base.w, base.h)
    readonly property var colors: Kit.colorsFor(host.theme, spec.colors)
    readonly property real ambientAmount: host.ambientAllowed ? spec.ambient.amount : 0
    readonly property real react: {
        if (!host.reactiveAllowed) return 0
        switch (spec.reactive.source) {
        case "audio": return host.bus.audioLevel
        case "music": return host.bus.musicPlaying ? .5 + .5 * Math.sin(host.time * 6.6) : 0
        case "panel": return host.panelPulse
        }
        return 0
    }
    readonly property bool glowing: spec.glow > 0 && host.bus.perf.quality !== "low"
    layer.enabled: glowing && visible
    layer.effect: MultiEffect {
        shadowEnabled: true
        shadowColor: layerItem.colors.accent
        shadowBlur: Math.min(1, layerItem.spec.glow * (layerItem.spec.reactive.type === "glow" ? 1 + layerItem.react : 1))
        shadowOpacity: .9
        shadowHorizontalOffset: 0
        shadowVerticalOffset: 0
        blurMax: layerItem.host.bus.perf.quality === "high" ? 32 : 16
    }

    Repeater {
        model: layerItem.items.length
        delegate: Item {
            id: piece
            required property int index
            readonly property var inst: layerItem.items[index] ?? {x: 0, y: 0, w: 1, h: 1, rotation: 0, index: 0}
            readonly property real phase: inst.index * 1.37 + layerItem.spec.seed * .11
            readonly property bool exiting: layerItem.host.exiting
            readonly property real p: Kit.instanceProgress(layerItem.spec, inst.index, layerItem.items.length,
                exiting ? layerItem.host.exitProgress : layerItem.host.entryElapsed / Math.max(1, Kit.entrySpan(layerItem.spec, layerItem.items.length)), exiting)
            readonly property string fx: exiting ? layerItem.spec.exit.type : layerItem.spec.entry.type
            readonly property real t: layerItem.host.time * layerItem.spec.ambient.speed
            readonly property string ambient: layerItem.spec.ambient.type
            readonly property real amt: layerItem.ambientAmount
            // Cursor proximity (0 far, 1 on top of the piece).
            readonly property real near: {
                if (layerItem.spec.interaction.type === "none" || !layerItem.host.hovered) return 0
                const dx = layerItem.host.pointer.x - (x + width / 2), dy = layerItem.host.pointer.y - (y + height / 2)
                return Math.max(0, 1 - Math.hypot(dx, dy) / Math.max(90, width * 1.5))
            }
            readonly property real ia: layerItem.spec.interaction.amount
            readonly property real ra: layerItem.spec.reactive.amount * layerItem.react
            x: inst.x; y: inst.y; width: Math.max(1, inst.w); height: Math.max(1, inst.h)
            visible: p > 0.001
            opacity: {
                let o = fx === "none" ? 1 : fx === "draw" || fx === "undraw" ? Math.min(1, p * 3) : p
                if (ambient === "twinkle") o *= 1 - amt * .65 * (.5 + .5 * Math.sin(t * 4 + phase * 2.3))
                else if (ambient === "breathe") o *= 1 - amt * .25 * (.5 + .5 * Math.sin(t * 1.4 + phase))
                else if (ambient === "shimmer") o *= 1 - amt * .45 * (.5 + .5 * Math.sin(t * 3 - x / 40))
                if (layerItem.spec.interaction.type === "glow") o = Math.min(1, o * (1 + near * ia))
                if (layerItem.spec.reactive.type === "glow") o = Math.min(1, o * (.75 + .25 * (1 + ra)))
                return o
            }
            transform: [
                Scale {
                    origin.x: piece.width / 2
                    origin.y: piece.height / 2
                    readonly property real entry: piece.fx === "grow" ? .2 + .8 * piece.p : piece.fx === "bloom" ? .4 + .6 * piece.p
                        : piece.fx === "spin" ? .5 + .5 * piece.p : piece.fx === "shrink" ? piece.p : 1
                    readonly property real ambient: piece.ambient === "pulse" ? 1 + .07 * piece.amt * Math.sin(piece.t * 3 + piece.phase)
                        : piece.ambient === "breathe" ? 1 + .04 * piece.amt * Math.sin(piece.t * 1.4 + piece.phase) : 1
                    readonly property real reactive: layerItem.spec.reactive.type === "pulse" ? 1 + .25 * piece.ra
                        : layerItem.spec.reactive.type === "scale" || layerItem.spec.reactive.type === "bloom" ? 1 + .5 * piece.ra : 1
                    readonly property real hover: layerItem.spec.interaction.type === "glow" ? 1 + .08 * piece.near * piece.ia : 1
                    readonly property real flap: piece.ambient === "flutter" ? 1 - piece.amt * .72 * (.5 + .5 * Math.sin(piece.t * 11 + piece.phase)) : 1
                    xScale: entry * ambient * reactive * hover * flap
                    yScale: entry * ambient * reactive * hover
                },
                Rotation {
                    origin.x: piece.width / 2
                    origin.y: piece.ambient === "sway" ? piece.height : piece.height / 2
                    angle: piece.inst.rotation
                        + (piece.fx === "spin" ? (1 - piece.p) * (piece.exiting ? 120 : -180) : piece.fx === "bloom" ? (1 - piece.p) * -25 : 0)
                        + (piece.ambient === "sway" ? Math.sin(piece.t * 1.6 + piece.phase) * 9 * piece.amt
                            : piece.ambient === "spin" ? piece.t * 30 * piece.amt : 0)
                        + (layerItem.spec.interaction.type === "spin" && layerItem.spec.interaction.type !== "none"
                            ? (layerItem.host.pointer.x - piece.x - piece.width / 2) * .25 * piece.ia * (piece.near > 0 ? 1 : 0) : 0)
                        + (layerItem.spec.reactive.type === "shake" ? Math.sin(layerItem.host.time * 40 + piece.phase) * 10 * piece.ra : 0)
                },
                Translate {
                    readonly property real slide: (piece.fx === "slide" || piece.fx === "stagger") ? (1 - piece.p) * 22 : 0
                    readonly property string dir: layerItem.spec.entry.direction
                    readonly property real px: layerItem.spec.interaction.type === "parallax" && layerItem.host.hovered
                        ? (layerItem.host.pointer.x - layerItem.width / 2) * .04 * piece.ia : 0
                    readonly property real py: layerItem.spec.interaction.type === "parallax" && layerItem.host.hovered
                        ? (layerItem.host.pointer.y - layerItem.height / 2) * .04 * piece.ia : 0
                    readonly property var away: {
                        if (layerItem.spec.interaction.type !== "repel" || piece.near <= 0) return [0, 0]
                        const dx = piece.x + piece.width / 2 - layerItem.host.pointer.x, dy = piece.y + piece.height / 2 - layerItem.host.pointer.y
                        const len = Math.max(1, Math.hypot(dx, dy))
                        return [dx / len * 22 * piece.near * piece.ia, dy / len * 22 * piece.near * piece.ia]
                    }
                    x: (dir === "left" ? slide : dir === "right" ? -slide : 0) + px + away[0]
                    y: (dir === "up" ? slide : dir === "down" ? -slide : 0) + py + away[1]
                        + (piece.ambient === "float" ? Math.sin(piece.t * 1.2 + piece.phase) * 6 * piece.amt : 0)
                        - (layerItem.spec.interaction.type === "lift" ? piece.near * 7 * piece.ia : 0)
                }
            ]
            DecorMotif {
                anchors.fill: parent
                motifId: layerItem.spec.motif
                imageUrl: layerItem.imageUrl
                aspect: layerItem.stretch ? piece.width / Math.max(1, piece.height) : layerItem.spec.aspect
                seed: layerItem.spec.seed
                colors: layerItem.colors
                strokeScale: layerItem.spec.strokeScale * layerItem.spec.intensity
                mirrorX: piece.inst.mirrorX
                mirrorY: piece.inst.mirrorY
                draw: piece.fx === "draw" || piece.fx === "undraw" ? piece.p : 1
                colorMs: layerItem.host.colorMs
            }
        }
    }
}
