pragma ComponentBehavior: Bound
import QtQuick
import "DecorKit.js" as Kit

// Drop one of these into any component to give it the decorations configured
// in Studio › Decoraciones. The component tells the host when it opens and
// closes ("open"), which theme it uses and, optionally, a 0-1 "panelPulse".
// Layers whose placement is "back" go in a host placed behind the content and
// "front" ones in a host above it ("all" draws both).
//
// Cost model: with no layers the host is invisible and runs nothing. Entry and
// exit clocks only run during those transitions. The ambient clock runs only
// while the component is open, its window visible and some layer needs it.
Item {
    id: host
    required property string component
    property string placement: "all"
    property bool open: true
    property string theme: DecorBus.theme
    property real panelPulse: 0
    property bool pointerEnabled: true
    property int colorMs: 420
    // Optional override of the configured layers (Studio previews).
    property var layersOverride: null
    readonly property var bus: DecorBus
    readonly property var cfg: bus.config(component)
    readonly property bool allowed: layersOverride !== null
        || (bus.document.enabled && cfg.enabled && !bus.perf.pauseAll && !bus.suspended[component])
    readonly property var layers: {
        const source = layersOverride ?? (allowed ? cfg.layers : [])
        return source.filter(l => l.enabled && (placement === "all" || l.placement === placement))
    }
    readonly property bool hasLayers: layers.length > 0

    // ── Entry / exit clocks ─────────────────────────────────────────────
    property real entryElapsed: 1e9
    property real exitProgress: 1
    property bool exiting: false
    function approxCount(l) {
        const sym = l.symmetry === "both" ? 4 : l.symmetry === "none" ? 1 : 2
        return (l.distribution === "corners" ? 4 : l.distribution === "frame" ? l.count * 4 : l.count) * sym
    }
    readonly property int entryMs: {
        let ms = 0
        for (const l of layers) {
            if (l.kind === "particles") { if (l.particle.mode === "burst") ms = Math.max(ms, l.particle.life * 1.25 + 900) }
            else ms = Math.max(ms, Kit.entrySpan(l, approxCount(l)))
        }
        return Math.round(ms)
    }
    readonly property int exitMs: layers.reduce((ms, l) => l.kind === "particles" || l.exit.type === "none" ? ms : Math.max(ms, l.exit.duration), 0)
    function play() {
        exitAnim.stop()
        exiting = false
        exitProgress = 1
        if (entryMs <= 0) { entryElapsed = 1e9; return }
        entryElapsed = 0
        entryAnim.restart()
    }
    function leave() {
        entryAnim.stop()
        if (exitMs <= 0 || !hasLayers) { exiting = true; exitProgress = 0; return }
        exiting = true
        exitProgress = 1
        exitAnim.restart()
    }
    // Studio's "Probar animación".
    function replay() { leave(); exitAnim.stop(); play() }
    onOpenChanged: open ? play() : leave()
    Connections {
        target: host.layersOverride === null ? host.bus : null
        function onReplayRequested(id) { if (id === host.component && host.open) host.replay() }
    }
    Component.onCompleted: if (open) play(); else { exiting = true; exitProgress = 0 }
    NumberAnimation { id: entryAnim; target: host; property: "entryElapsed"; from: 0; to: host.entryMs; duration: host.entryMs }
    NumberAnimation { id: exitAnim; target: host; property: "exitProgress"; from: 1; to: 0; duration: host.exitMs }

    // ── Ambient clock ───────────────────────────────────────────────────
    readonly property bool ambientAllowed: bus.perf.ambient
    readonly property bool reactiveAllowed: bus.perf.audioReactive
    readonly property bool needsClock: layers.some(l => l.kind === "particles" ? l.particle.mode !== "burst"
        : l.ambient.type !== "none" || l.reactive.source === "music" || l.reactive.type === "shake")
    readonly property bool windowShown: host.Window.window ? host.Window.window.visible : true
    readonly property bool clockRunning: hasLayers && needsClock && open && visible
        && (ambientAllowed || layers.some(l => l.reactive.source !== "none" || l.kind === "particles" && l.particle.mode === "reactive"))
        && (windowShown || !bus.perf.suspendHidden)
    property real time: 0
    readonly property int frameCap: bus.perf.frameCap
    FrameAnimation {
        running: host.clockRunning && host.frameCap === 0
        onTriggered: host.time += Math.min(.1, frameTime)
    }
    Timer {
        interval: host.frameCap > 0 ? Math.round(1000 / host.frameCap) : 1000
        repeat: true
        running: host.clockRunning && host.frameCap > 0
        onTriggered: host.time += interval / 1000
    }

    // ── Pointer ─────────────────────────────────────────────────────────
    readonly property bool wantsPointer: pointerEnabled && layers.some(l => l.kind !== "particles" && l.interaction.type !== "none")
    readonly property bool hovered: hover.hovered
    readonly property point pointer: hover.point.position
    enabled: wantsPointer
    HoverHandler { id: hover; enabled: host.wantsPointer }

    visible: hasLayers && (open || exitAnim.running)

    Repeater {
        model: host.layers.length
        delegate: Loader {
            id: slot
            required property int index
            readonly property var spec: host.layers[index]
            anchors.fill: parent
            sourceComponent: spec && spec.kind === "particles" ? particleComponent : layerComponent
            Component { id: layerComponent; DecorLayer { spec: slot.spec; host: host } }
            Component { id: particleComponent; DecorParticles { spec: slot.spec; host: host } }
        }
    }

    // ── Statistics for Rory System Monitor ──────────────────────────────
    readonly property string statsKey: component + "/" + placement + "/" + Math.random().toString(36).slice(2, 8)
    function publish() {
        let instances = 0, particles = 0
        for (const l of layers) {
            if (l.kind === "particles") particles += Math.min(l.particle.count, bus.perf.particleLimit)
            else instances += approxCount(l)
        }
        bus.report(statsKey, {component: component, layers: layers.length, instances: instances, particles: particles,
            animating: clockRunning || entryAnim.running || exitAnim.running})
    }
    onLayersChanged: publish()
    onClockRunningChanged: publish()
    Component.onDestruction: bus.forget(statsKey)
}
