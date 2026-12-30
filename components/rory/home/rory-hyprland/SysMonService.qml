pragma ComponentBehavior: Bound
import QtQuick
import QtCore
import Quickshell
import Quickshell.Io
import "decor"

// Rory System Monitor: data, history and settings. The sampling process
// (scripts/rory-sysmon.py) only runs while something shows the data (the
// monitor window or its desktop overlay); closing them stops it at once.
Item {
    id: service
    width: 0; height: 0; visible: false
    required property url storagePath
    // Number of visible consumers (monitor window, compact card, overlay).
    property bool monitorShown: false
    property bool overlayShown: false
    // Detailed views (processes, Rory) ask for the costlier process scan.
    property bool wantProcesses: false
    property bool wantRory: false
    // Rory System Monitor Studio on the desktop: a third consumer that asks only
    // for the sensor categories its design shows, each at its own rate.
    property bool studioShown: false
    property var studioNeed: []
    property var studioRates: ({})
    property int studioInterval: 1000
    property var designer: null
    readonly property bool legacyConsumers: monitorShown || overlayShown
    readonly property bool wanted: monitorShown || overlayShown || studioShown
    readonly property bool running: wanted && !disabledByTest
    property bool disabledByTest: Quickshell.env("RORY_SYSMON_DISABLED") === "1"
    // The process follows "running" once bindings settle: swapping one consumer
    // for another (a wallpaper composition for the original overlay) never
    // stops and restarts the collector in between.
    property bool procRunning: false
    function syncRunning() { procRunning = wanted }
    onWantedChanged: Qt.callLater(syncRunning)
    Component.onCompleted: syncRunning()

    readonly property alias settings: prefs
    Settings {
        id: prefs
        location: service.storagePath
        category: "RorySystemMonitor"
        property int interval: 1000
        property bool followProfile: true
        property int historyLength: 120
        property string mode: "full"
        property string tab: "overview"
        property bool overlayEnabled: false
        property string overlayCorner: "top-right"
        property string overlayMetrics: "cpu,mem,gpu,temp,net"
        property real overlayOpacity: .86
        property real overlayScale: 1
        property int overlayMarginX: 24
        property int overlayMarginY: 64
        property bool overlayGraphs: true
        property int warnCpu: 70
        property int critCpu: 90
        property int warnTemp: 75
        property int critTemp: 90
        property int warnMem: 75
        property int critMem: 90
        property int warnGpu: 75
        property int critGpu: 92
        property string colorOk: ""
        property string colorWarn: "#f0b56e"
        property string colorCrit: "#ff5b6e"
        property bool instrument: true
        property bool showPerThread: true
        property int compactX: -1
        property int compactY: -1
        property int fullWidth: 1060
        property int fullHeight: 720
    }

    // Effective interval: the performance profile may slow the graphs down.
    readonly property int interval: !legacyConsumers && studioShown ? studioInterval
        : prefs.followProfile ? Math.max(prefs.interval, DecorBus.perf.graphInterval) : prefs.interval
    readonly property var command: {
        const base = Qt.resolvedUrl("scripts/rory-sysmon.py").toString().replace("file://", "")
        return ["python3", "-u", decodeURIComponent(base), JSON.stringify(service.config())]
    }
    function config() {
        // The original views read everything at their usual pace (need: null).
        const limited = !legacyConsumers && studioShown
        return {interval: interval, procs: wantProcesses, rory: roryNeeded || wantProcesses,
            procEvery: interval >= 2000 ? 1 : 2, gpuEvery: interval >= 2000 ? 1 : 2,
            need: limited ? studioNeed.filter(c => c !== "rory") : null, rates: limited ? studioRates : {}}
    }
    property string lastConfig: ""
    function push() {
        if (!proc.running) return
        const text = JSON.stringify(config())
        if (text === lastConfig) return
        lastConfig = text
        proc.write(text + "\n")
    }
    onIntervalChanged: push()
    onStudioNeedChanged: push()
    onStudioRatesChanged: push()
    onLegacyConsumersChanged: push()
    onWantProcessesChanged: push()
    readonly property bool roryNeeded: wantRory || (overlayShown && prefs.overlayMetrics.split(",").includes("rory"))
        || (studioShown && studioNeed.indexOf("rory") >= 0)
    onRoryNeededChanged: push()

    property var hello: null
    property var sample: null
    property var procs: null
    property var rory: null
    property string error: ""
    property int revision: 0
    property real lastSampleAt: 0
    readonly property bool live: running && sample !== null

    // History: plain arrays mutated in place; "revision" tells graphs to repaint.
    property var history: ({})
    property var longHistory: ({})
    property var longAccumulator: ({})
    property int longCount: 0
    function series(key) { return history[key] ?? [] }
    // Last recorded value. Reading "revision" makes bindings that call it
    // update on every sample (the history arrays are mutated in place).
    function latest(key) { const r = revision; const list = history[key]; return list && list.length ? list[list.length - 1] : null }
    function longSeries(key) { return longHistory[key] ?? [] }
    function record(key, value) {
        if (value === null || value === undefined || !Number.isFinite(value)) return
        const list = history[key] ?? (history[key] = [])
        list.push(value)
        while (list.length > prefs.historyLength) list.shift()
        const acc = longAccumulator[key] ?? (longAccumulator[key] = [0, 0])
        acc[0] += value; acc[1]++
    }
    // One long-term point per 10 samples (≈1 h of history at 1 s).
    function rollLong() {
        if (++longCount < 10) return
        longCount = 0
        for (const key of Object.keys(longAccumulator)) {
            const acc = longAccumulator[key]
            if (!acc[1]) continue
            const list = longHistory[key] ?? (longHistory[key] = [])
            list.push(acc[0] / acc[1])
            while (list.length > 360) list.shift()
            acc[0] = 0; acc[1] = 0
        }
    }
    function clearHistory() { history = {}; longHistory = {}; longAccumulator = {}; longCount = 0; revision++ }

    // Frames presented per surface (FrameProbe) and decoration statistics.
    property var frameRates: ({})
    property var decorStats: ({})
    readonly property bool instrumenting: running && wantRory && prefs.instrument
    onInstrumentingChanged: { DecorBus.instrument = instrumenting; DecorBus.takeFrames(); frameRates = {} }

    function ingest(line) {
        let data
        try { data = JSON.parse(line) } catch (_) { return }
        if (data.type === "hello") { hello = data; return }
        if (data.type !== "sample") return
        const now = Date.now()
        const seconds = lastSampleAt ? Math.max(.25, (now - lastSampleAt) / 1000) : interval / 1000
        lastSampleAt = now
        sample = data
        if (data.procs) procs = data.procs
        if (data.rory) rory = data.rory
        record("cpu", data.cpu.total)
        data.cpu.threads.forEach((v, i) => record("cpu" + i, v))
        const freqs = data.cpu.freq.filter(f => f)
        if (freqs.length) record("freq", freqs.reduce((a, b) => a + b, 0) / freqs.length)
        record("mem", data.mem.total ? data.mem.used / data.mem.total * 100 : null)
        record("swap", data.mem.swapTotal ? data.mem.swapUsed / data.mem.swapTotal * 100 : null)
        for (const t of data.temps) record("temp:" + t.chip + ":" + t.label, t.value)
        const cpuTemp = cpuTemperature()
        if (cpuTemp) record("tempcpu", cpuTemp.value)
        for (const g of data.gpus) {
            record("gpu:" + g.id, g.util)
            record("gputemp:" + g.id, g.temp)
            record("gpupower:" + g.id, g.power)
            record("gpufreq:" + g.id, g.freq)
            if (g.memTotal) record("vram:" + g.id, g.memUsed / g.memTotal * 100)
        }
        const up = data.net.filter(n => n.up)
        record("rx", up.reduce((a, n) => a + n.rx, 0))
        record("tx", up.reduce((a, n) => a + n.tx, 0))
        record("dread", data.disks.reduce((a, d) => a + d.read, 0))
        record("dwrite", data.disks.reduce((a, d) => a + d.write, 0))
        for (const b of data.battery) record("batpower:" + b.name, b.power)
        if (data.rory) {
            record("rory", data.rory.total.cpu)
            for (const g of data.rory.groups) record("rory:" + g.id, g.cpu)
        }
        if (instrumenting) {
            const frames = DecorBus.takeFrames(), rates = {}
            for (const k of Object.keys(frames)) { rates[k] = frames[k] / seconds; record("fps:" + k, rates[k]) }
            frameRates = rates
            decorStats = DecorBus.snapshot()
        }
        rollLong()
        revision++
    }

    function cpuTemperature() {
        if (!sample) return null
        const pick = sample.temps.find(t => ["coretemp", "k10temp", "zenpower"].includes(t.chip) && /package|tctl|tdie/i.test(t.label))
            ?? sample.temps.find(t => ["coretemp", "k10temp", "zenpower"].includes(t.chip))
            ?? sample.temps.find(t => t.chip === "acpitz")
        return pick ?? null
    }
    function level(value, warn, crit) { return value === null || value === undefined ? "none" : value >= crit ? "crit" : value >= warn ? "warn" : "ok" }

    Process {
        id: proc
        command: service.command
        running: service.procRunning && !service.disabledByTest
        stdinEnabled: true
        stdout: SplitParser { onRead: line => service.ingest(line) }
        stderr: StdioCollector { id: errors }
        onStarted: { service.error = ""; service.lastSampleAt = 0; service.lastConfig = JSON.stringify(service.config()) }
        onExited: code => {
            if (service.running && code !== 0) service.error = errors.text.trim().split("\n").pop() || ("El proceso de muestreo terminó con código " + code)
            if (!service.running) { service.sample = null; DecorBus.instrument = false }
        }
    }

    // Phone frames (separate process): asked only while the Rory view is open.
    property var phoneStats: null
    Timer {
        interval: 3000
        repeat: true
        running: service.instrumenting && Quickshell.env("QT_QPA_PLATFORM") !== "offscreen"
        triggeredOnStart: true
        onTriggered: if (!phoneProc.running) phoneProc.running = true
    }
    Process {
        id: phoneProc
        command: ["qs", "ipc", "-p", Quickshell.env("RORY_PHONE_SHELL") || (Quickshell.env("HOME") + "/crimson-noir/shell.qml"), "call", "crimsonNoir", "perfStats"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { service.phoneStats = JSON.parse(text.trim()) } catch (_) { service.phoneStats = null }
            }
        }
    }

    // ── Formatting helpers shared by every view ──────────────────────────
    function bytes(value, perSecond) {
        if (value === null || value === undefined) return "—"
        const units = ["B", "KiB", "MiB", "GiB", "TiB"]
        let v = value, i = 0
        while (v >= 1024 && i < units.length - 1) { v /= 1024; i++ }
        return (v >= 100 || i === 0 ? Math.round(v) : v.toFixed(1)) + " " + units[i] + (perSecond ? "/s" : "")
    }
    function duration(seconds) {
        if (seconds === null || seconds === undefined) return "—"
        const d = Math.floor(seconds / 86400), h = Math.floor(seconds % 86400 / 3600), m = Math.floor(seconds % 3600 / 60)
        return (d ? d + " d " : "") + (d || h ? h + " h " : "") + m + " min"
    }
    function pct(value) { return value === null || value === undefined ? "—" : Math.round(value) + " %" }
}
