pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Services.UPower
import Quickshell.Services.Mpris
import "DecorKit.js" as Kit

// Shared state of the universal decoration system, one instance per Quickshell
// process (Rory and the phone each have theirs). It watches one JSON document,
// so an edit made in Studio reaches every component, in both processes, live.
// Only Rory's Studio writes; the phone only reads.
Singleton {
    id: bus

    readonly property string path: Quickshell.env("RORY_DECOR_FILE")
        || (Quickshell.env("HOME") + "/rory-hyprland/.rory-decor.json")
    readonly property string folder: path.replace(/[^/]*$/, "")
    readonly property string assetDir: folder + "decor-assets/"
    property var document: Kit.emptyDocument()
    property string error: ""
    property bool loaded: false
    property int revision: 0

    function parse(text) {
        try {
            document = Kit.normalizeDocument(text || "")
            error = ""
        } catch (e) {
            // A damaged file never removes the user's decorations from memory.
            error = "No se pudo leer " + path + ": " + String(e.message || e)
        }
        loaded = true
        revision++
    }
    // Edits apply in memory at once (live preview in this process) and reach
    // the file, and therefore the phone, at most every 120 ms.
    property string pendingText: ""
    property string lastWritten: ""
    function save(next) {
        const doc = Kit.normalizeDocument(next)
        document = doc
        revision++
        pendingText = Kit.serialize(doc)
        writeTimer.restart()
        return true
    }
    function flush() {
        if (!writeTimer.running && !pendingText) return
        writeTimer.stop()
        lastWritten = pendingText
        pendingText = ""
        file.setText(lastWritten)
    }
    Timer { id: writeTimer; interval: 120; onTriggered: bus.flush() }
    function edit(mutator) {
        const next = Kit.copy(document)
        mutator(next)
        return save(next)
    }
    function config(component) {
        return document.components[component] ?? Kit.emptyComponent()
    }
    function assetUrl(id) {
        const entry = document.imports.find(item => item.id === id)
        return entry ? "file://" + assetDir + entry.file : ""
    }
    function importInfo(id) { return document.imports.find(item => item.id === id) ?? null }

    FileView {
        id: file
        path: bus.path
        watchChanges: true
        blockLoading: true
        printErrors: false
        onFileChanged: reload()
        // Our own writes come back through the watcher: ignore them, and ignore
        // anything older while a newer edit is waiting to be written.
        onLoaded: { const t = text(); if (t !== bus.lastWritten && !writeTimer.running) bus.parse(t) }
        onLoadFailed: bus.parse("")
    }

    // ── Runtime state (never saved) ─────────────────────────────────────
    // Default theme of hosts that do not follow a theme of their own (clock,
    // visualizer). Rory binds it to Studio's theme; the phone to its own.
    property string theme: "crimson"
    readonly property bool onBattery: UPower.onBattery
    readonly property bool fullscreen: Hyprland.focusedWorkspace?.hasFullscreen ?? false
    readonly property var perf: Kit.effectivePerformance(document.performance, {onBattery: onBattery, fullscreen: fullscreen})
    // Audio level 0-1 published by Rory from CAVA while a layer reacts to it.
    // Studio › Decoraciones › "Probar animación" replays the real component too.
    signal replayRequested(string component)
    property real audioLevel: 0
    readonly property bool musicPlaying: (Mpris.players?.values ?? []).some(player => player.isPlaying)
    // Components temporarily switched off by the monitor's impact analysis.
    property var suspended: ({})
    function suspend(component, on) {
        const next = Object.assign({}, suspended)
        if (on) next[component] = true
        else delete next[component]
        suspended = next
    }
    // Whether some visible layer needs the audio level right now.
    readonly property bool wantsAudio: perf.audioReactive && !perf.pauseAll && Object.keys(document.components).some(id =>
        document.components[id].enabled && document.components[id].layers.some(layer => layer.enabled
            && (layer.reactive.source === "audio" || layer.kind === "particles" && layer.particle.mode === "reactive")))

    // ── Frame instrumentation (FrameProbe) ────────────────────────────────
    property bool instrument: false
    property var frames: ({})
    function frame(surface) { frames[surface] = (frames[surface] || 0) + 1 }
    function takeFrames() { const taken = frames; frames = {}; return taken }

    // ── Statistics read by Rory System Monitor ───────────────────────────
    // Plain JS object: hosts report without creating bindings.
    property var hosts: ({})
    function report(key, info) { hosts[key] = info }
    function forget(key) { delete hosts[key] }
    function snapshot() {
        const result = {}
        for (const key of Object.keys(hosts)) {
            const h = hosts[key]
            const entry = result[h.component] ?? {component: h.component, hosts: 0, layers: 0, instances: 0, particles: 0, animating: 0}
            entry.hosts++
            entry.layers += h.layers
            entry.instances += h.instances
            entry.particles += h.particles
            entry.animating += h.animating ? 1 : 0
            result[h.component] = entry
        }
        return result
    }
}
