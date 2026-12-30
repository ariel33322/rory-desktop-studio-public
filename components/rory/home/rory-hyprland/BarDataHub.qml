pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Networking
import Quickshell.Bluetooth
import Quickshell.Services.Mpris
import Quickshell.Services.UPower
import Quickshell.Services.Pipewire
import Quickshell.Services.SystemTray
import Quickshell.Services.Notifications
import "BarData.js" as D

// Rory Bar Studio · fase 3 · fuente de datos ÚNICA para todos los módulos.
//
// Cada módulo (en cualquier barra) declara las fuentes que usa con acquire()
// y las suelta con release(). Una fuente solo trabaja mientras tiene algún
// consumidor: sin consumidores no hay temporizadores, procesos ni consultas.
// Al soltarla se espera 1,5 s (rehacer una barra no apaga y enciende nada).
// No duplica servicios: reutiliza SystemState (UPower, PipeWire, red,
// Bluetooth), Hyprland, MPRIS, las notificaciones y el enlace de Rory ya
// existentes, y el recolector del monitor de rendimiento (como un consumidor
// más; nunca despierta la GPU dedicada). El audio en vivo es el espectro que
// ya produce el visualizador: no inicia otra captura.
Item {
    id: hub
    visible: false
    width: 0; height: 0
    property var services: null          // SystemState
    property var notifications: null     // RoryNotificationSource
    property var notificationOptions: null
    property var rory: null              // RoryAssistantLink
    property var wallpaperSettings: null // espectro del visualizador
    property var sysmon: null            // SysMonService (solo lectura)

    // ------------------------------------------------------------ consumidores
    property var holders: ({})           // id → {sources, seconds, history}
    property var counts: ({})
    property var on: ({})                // fuentes activas (con margen al soltar)
    property bool secondsWanted: false
    property var historyKeys: []
    readonly property int consumers: Object.keys(holders).length
    function acquire(holder, sources, seconds, history) {
        const next = Object.assign({}, holders)
        next[holder] = {sources: (sources || []).filter(s => (D.sources[s] && !D.sources[s].hidden) || (s.indexOf("list:") === 0 && D.lists[s.slice(5)])), seconds: !!seconds, history: history || []}
        holders = next
        recount()
    }
    function release(holder) {
        if (!holders[holder]) return
        const next = Object.assign({}, holders)
        delete next[holder]
        holders = next
        recount()
    }
    function recount() {
        const c = {}, keys = []
        let sec = false
        for (const h in holders) {
            for (const s of holders[h].sources) c[s] = (c[s] || 0) + 1
            if (holders[h].seconds) sec = true
            for (const k of holders[h].history) if (keys.indexOf(k) < 0) keys.push(k)
        }
        counts = c
        historyKeys = keys
        // Encender al momento; apagar con margen.
        const grow = Object.keys(c).some(s => !on[s]) || (sec && !secondsWanted)
        if (grow) { const o = Object.assign({}, on); for (const s in c) o[s] = true; on = o; if (sec) secondsWanted = true }
        offTimer.restart()
    }
    Timer {
        id: offTimer
        interval: 1500
        onTriggered: {
            const o = {}
            for (const s in hub.counts) o[s] = true
            if (JSON.stringify(Object.keys(o).sort()) !== JSON.stringify(Object.keys(hub.on).sort())) hub.on = o
            let sec = false
            for (const h in hub.holders) if (hub.holders[h].seconds) sec = true
            hub.secondsWanted = sec
            for (const k in hub.history) if (hub.historyKeys.indexOf(k) < 0) delete hub.history[k]
        }
    }

    // ------------------------------------------------------------ recolector del monitor
    // Categorías que pide la barra (shell.qml las une a las del monitor).
    readonly property var sysmonNeed: D.sysmonNeeds(Object.keys(on))
    readonly property bool sysmonWanted: sysmonNeed.length > 0
    readonly property var sysmonRates: { const r = {}; for (const c of sysmonNeed) r[c] = c === "fs" ? 20000 : c === "system" ? 30000 : 2000; return r }
    readonly property int sysmonInterval: 2000
    readonly property var sample: sysmon && sysmonWanted ? sysmon.sample : null
    readonly property string sysmonStatus: !sysmon || sysmon.disabledByTest ? "unavailable" : sample ? "ok" : "waiting"
    function stat(present) { return sysmonStatus !== "ok" ? sysmonStatus : present ? "ok" : "unavailable" }
    function rootFs() { return sample && sample.fs ? (sample.fs.find(f => f.mount === "/") ?? sample.fs[0] ?? null) : null }
    function mainGpu() {
        if (!sample || !sample.gpus || !sample.gpus.length) return null
        return sample.gpus.find(g => g.state !== "suspended" && g.util !== null) ?? sample.gpus[0]
    }

    // ------------------------------------------------------------ fuentes
    // Reloj: los minutos los da SystemState (ya existe); los segundos, un reloj
    // propio que solo funciona si algún texto los muestra.
    SystemClock { id: secondsClock; enabled: hub.secondsWanted && !!hub.on.clock; precision: SystemClock.Seconds }
    readonly property date now: secondsWanted && secondsClock.enabled ? secondsClock.date : (services ? services.now : new Date())
    readonly property var clock: !on.clock ? null : ({status: "ok", now: now, time: D.formatDate(now, "HH:mm"), date: D.formatDate(now, "dd/MM/yyyy"),
        weekday: D.formatDate(now, "dddd"), day: now.getDate(), month: D.formatDate(now, "MMMM"), year: now.getFullYear(),
        hours: now.getHours(), minutes: now.getMinutes(), seconds: now.getSeconds()})

    readonly property var battery: {
        if (!on.battery) return null
        const b = services ? services.battery : null
        if (!b || !services.batteryReady) return {status: b ? "waiting" : "unavailable"}
        const p = Math.round(b.percentage * 100)
        const charging = b.state === UPowerDeviceState.Charging || b.state === UPowerDeviceState.PendingCharge
        const full = b.state === UPowerDeviceState.FullyCharged
        const secs = charging ? b.timeToFull : b.timeToEmpty
        return {status: "ok", percent: p, charging: charging, full: full, low: !charging && p <= 20, state: services.batteryState,
            time: secs > 0 ? D.durationText(secs) : null, rate: Number.isFinite(b.changeRate) ? Math.abs(b.changeRate) : null}
    }

    // Brillo: lectura directa de sysfs cada 2 s (solo con consumidores) y ajuste
    // con brightnessctl (ya instalado; lo usa también el centro de control).
    property string backlight: ""
    property int lightMax: 0
    property int lightNow: -1
    property string lightError: ""
    Process {
        id: lightFind
        command: ["sh", "-c", "for d in /sys/class/backlight/*; do [ -r \"$d/brightness\" ] && { echo \"$d\"; cat \"$d/max_brightness\"; break; }; done"]
        stdout: StdioCollector { onStreamFinished: { const l = text.trim().split("\n"); if (l.length === 2) { hub.backlight = l[0]; hub.lightMax = Number(l[1]) || 0 } } }
    }
    FileView { id: lightFile; path: hub.backlight && hub.on.brightness ? hub.backlight + "/brightness" : ""; blockLoading: true; printErrors: false
        onLoaded: hub.lightNow = Number(text().trim()) }
    Timer { interval: 2000; repeat: true; running: !!hub.on.brightness && hub.backlight !== ""; triggeredOnStart: true; onTriggered: lightFile.reload() }
    onOnChanged: {
        if (on.brightness && !backlight && !lightFind.running) lightFind.running = true
        if (on["list:eqpresets"] && easyEffects && !eqList.running) eqList.running = true
    }
    Process { id: lightSet; stderr: StdioCollector { id: lightErr }
        onExited: code => { hub.lightError = code === 0 ? "" : (lightErr.text.trim() || "No se pudo ajustar el brillo"); lightFile.reload() } }
    readonly property var brightness: !on.brightness ? null : backlight === "" ? {status: lightFind.running ? "waiting" : "unavailable"}
        : lightNow < 0 || lightMax <= 0 ? {status: "waiting"} : {status: "ok", percent: Math.round(lightNow / lightMax * 100)}
    function setBrightness(delta) {
        if (!backlight || lightSet.running) return
        lightSet.command = ["brightnessctl", "-q", "set", Math.abs(delta) + "%" + (delta >= 0 ? "+" : "-")]
        lightSet.running = true
    }

    readonly property var power: {
        if (!on.power) return null
        const p = PowerProfiles.profile
        const id = p === PowerProfile.PowerSaver ? "power-saver" : p === PowerProfile.Performance ? "performance" : "balanced"
        return {status: "ok", profile: id, name: ({"power-saver": "Ahorro", balanced: "Equilibrado", performance: "Rendimiento"})[id],
            performance: id === "performance", saver: id === "power-saver"}
    }
    Process { id: profileSet }
    function nextProfile() {
        if (profileSet.running) return
        const order = PowerProfiles.hasPerformanceProfile ? ["power-saver", "balanced", "performance"] : ["power-saver", "balanced"]
        const cur = power ? power.profile : "balanced"
        profileSet.command = ["powerprofilesctl", "set", order[(order.indexOf(cur) + 1) % order.length]]
        profileSet.running = true
    }

    readonly property var cpu: !on.cpu ? null : !sample ? {status: sysmonStatus}
        : {status: stat(sample.cpu && sample.cpu.total !== null), usage: sample.cpu ? sample.cpu.total : null,
           freq: sample.cpu && sample.cpu.freq.filter(f => f).length ? sample.cpu.freq.filter(f => f).reduce((a, b) => a + b, 0) / sample.cpu.freq.filter(f => f).length : null,
           temp: sysmon.cpuTemperature() ? sysmon.cpuTemperature().value : null}
    readonly property var gpu: {
        if (!on.gpu) return null
        if (!sample) return {status: sysmonStatus}
        const g = mainGpu()
        if (!g) return {status: stat(false)}
        const asleep = g.state === "suspended"
        return {status: asleep ? "suspended" : "ok", usage: asleep ? null : g.util, temp: asleep ? null : g.temp, power: asleep ? null : g.power,
            vram: !asleep && g.memTotal ? g.memUsed / g.memTotal * 100 : null, state: asleep ? "En reposo" : "Activa", suspended: asleep, name: g.name || ""}
    }
    readonly property var ram: !on.ram ? null : !sample ? {status: sysmonStatus}
        : {status: stat(sample.mem && sample.mem.total > 0), usage: sample.mem.total ? sample.mem.used / sample.mem.total * 100 : null, used: sample.mem.used * 1024,
           total: sample.mem.total * 1024, swap: sample.mem.swapTotal ? sample.mem.swapUsed / sample.mem.swapTotal * 100 : 0}
    readonly property var temp: {
        if (!on.temp) return null
        if (!sample) return {status: sysmonStatus}
        const c = sysmon.cpuTemperature(), g = mainGpu()
        const vals = (sample.temps || []).map(t => t.value).filter(v => Number.isFinite(v))
        return {status: stat(vals.length > 0), cpu: c ? c.value : null, gpu: g && g.state !== "suspended" ? g.temp : null, max: vals.length ? Math.max.apply(null, vals) : null}
    }
    readonly property var disk: {
        if (!on.disk) return null
        if (!sample) return {status: sysmonStatus}
        const f = rootFs()
        return {status: stat(!!f), usage: f && f.total ? f.used / f.total * 100 : null, used: f ? f.used : null, free: f ? f.total - f.used : null, total: f ? f.total : null,
            read: (sample.disks || []).reduce((a, d) => a + d.read, 0), write: (sample.disks || []).reduce((a, d) => a + d.write, 0)}
    }
    readonly property var net: { if (!on.net) return null; if (!sample) return {status: sysmonStatus}; const up = (sample.net || []).filter(n => n.up)
        return {status: "ok", down: up.reduce((a, n) => a + n.rx, 0), up: up.reduce((a, n) => a + n.tx, 0)} }
    readonly property var uptime: !on.uptime ? null : !sample ? {status: sysmonStatus}
        : {status: stat(Number.isFinite(sample.uptime)), seconds: sample.uptime, text: D.durationText(sample.uptime)}

    readonly property var wifi: {
        if (!on.wifi) return null
        const w = services ? services.wifi : null
        if (!w) return {status: "unavailable"}
        const net = (w.networks?.values ?? []).find(n => n.connected) ?? null
        const sig = net ? Math.round((net.signalStrength ?? 0) * 100) : null
        const enabled = Networking.wifiEnabled
        return {status: enabled ? "ok" : "disconnected", enabled: enabled, connected: !!net, ssid: net ? net.name : null, signal: sig,
            level: sig === null ? 0 : sig >= 75 ? 4 : sig >= 50 ? 3 : sig >= 25 ? 2 : 1}
    }
    readonly property var ethernet: {
        if (!on.ethernet) return null
        const devs = services ? services.interfaces.filter(d => d.type === DeviceType.Wired) : []
        if (!devs.length) return {status: "unavailable"}
        const c = devs.find(d => d.connected) ?? null
        return {status: c ? "ok" : "disconnected", connected: !!c, name: c ? c.name : devs[0].name}
    }
    readonly property var bluetooth: {
        if (!on.bluetooth) return null
        const a = services ? services.adapter : null
        if (!a) return {status: "unavailable"}
        const conn = services.bluetoothConnections
        return {status: a.enabled && a.state !== BluetoothAdapterState.Blocked ? "ok" : "disconnected", enabled: a.enabled, connected: conn.length > 0, count: conn.length,
            devices: conn.length ? conn.map(d => d.name).join(", ") : null, label: services.bluetoothLabel}
    }
    readonly property var network: {
        if (!on.network) return null
        if (!services) return {status: "unavailable"}
        const devs = services.interfaces
        const wired = devs.find(d => d.connected && d.type === DeviceType.Wired)
        const any = devs.find(d => d.connected)
        return {status: devs.length ? "ok" : "unavailable", connected: !!any, name: services.activeNetwork?.name ?? (wired ? wired.name : null),
            kind: wired ? "ethernet" : any ? "wifi" : "none", label: services.networkLabel}
    }
    readonly property var audio: {
        if (!on.audio) return null
        if (services && services.output && !services.audio) return {status: "waiting"}
        const a = services ? services.audio : null
        if (!a) return {status: services && services.output ? "waiting" : "unavailable"}
        const v = Math.round(a.volume * 100)
        return {status: "ok", volume: v, muted: a.muted, device: services.output.description || services.output.nickname || services.output.name,
            level: a.muted || v === 0 ? 0 : v < 34 ? 1 : v < 67 ? 2 : 3}
    }
    readonly property var mic: {
        if (!on.mic) return null
        const m = services ? services.microphone : null
        if (!m) return {status: services && services.input ? "waiting" : "unavailable"}
        return {status: "ok", volume: Math.round(m.volume * 100), muted: m.muted, device: services.input.description || services.input.nickname || services.input.name}
    }
    property bool easyEffects: false
    Process { id: eqProbe; command: ["sh", "-c", "command -v easyeffects"]; onExited: code => hub.easyEffects = code === 0 }
    readonly property var eq: !on.eq ? null : {status: easyEffects ? "ok" : "unavailable", available: easyEffects}
    Component.onCompleted: eqProbe.running = true

    // Multimedia: el reproductor que suena (o el primero). La posición solo se
    // actualiza cada segundo mientras suena y algún módulo la muestra.
    // Fase 5: el reproductor elegido en un menú (solo en esta sesión) tiene preferencia.
    property string chosenPlayer: ""
    readonly property var player: on.media || on["list:players"] ? (Mpris.players.values.find(p => chosenPlayer && p.identity === chosenPlayer) ?? Mpris.players.values.find(p => p.isPlaying) ?? Mpris.players.values[0] ?? null) : null
    Timer { interval: 1000; repeat: true; running: !!hub.player && hub.player.isPlaying && hub.player.positionSupported; onTriggered: hub.player.positionChanged() }
    readonly property var media: {
        if (!on.media) return null
        const p = player
        if (!p) return {status: "disconnected", present: false, playing: false, canPlay: false, canNext: false, canPrev: false, canSeek: false}
        const len = p.lengthSupported && p.length > 0 ? p.length : null
        const pos = p.positionSupported ? p.position : null
        return {status: "ok", present: true, playing: p.isPlaying, title: p.trackTitle || null, artist: p.trackArtist || null, album: p.trackAlbum || null,
            art: p.trackArtUrl || null, position: pos, length: len, progress: len && pos !== null ? Math.min(100, pos / len * 100) : null,
            positionText: D.clockText(pos), lengthText: D.clockText(len), player: p.identity || "",
            state: p.isPlaying ? "playing" : p.playbackState === MprisPlaybackState.Paused ? "paused" : "stopped",
            canPlay: p.canTogglePlaying, canNext: p.canGoNext, canPrev: p.canGoPrevious, canSeek: p.canSeek}
    }
    function mediaAction(what) {
        const p = player ?? Mpris.players.values.find(x => x.isPlaying) ?? Mpris.players.values[0]
        if (!p) return false
        if (what === "toggle" && p.canTogglePlaying) { p.togglePlaying(); return true }
        if (what === "next" && p.canGoNext) { p.next(); return true }
        if (what === "prev" && p.canGoPrevious) { p.previous(); return true }
        return false
    }

    // Audio en vivo: el espectro del visualizador existente (vacío si su captura no está en marcha).
    readonly property var spectrum: on.audioviz && wallpaperSettings ? (wallpaperSettings.spectrum ?? []) : []
    readonly property var audioviz: {
        if (!on.audioviz) return null
        const s = spectrum
        if (!s || !s.length) return {status: "disconnected", active: false, level: 0}
        let sum = 0; for (const v of s) sum += v
        return {status: "ok", active: true, level: Math.min(100, sum / s.length / 4)}
    }

    readonly property var workspace: {
        if (!on.workspace) return null
        const w = Hyprland.focusedWorkspace
        const all = Hyprland.workspaces.values.filter(x => x.id > 0)
        return {status: w ? "ok" : "waiting", active: w ? w.id : null, name: w ? w.name : null, count: all.length, occupied: all.filter(x => x.toplevels.values.length).length}
    }
    readonly property var window: {
        if (!on.window) return null
        const t = Hyprland.activeToplevel
        if (!t) return {status: "ok", present: false, title: null, app: null, icon: null}
        const info = t.lastIpcObject
        const app = t.wayland?.appId || info?.class || info?.initialClass || ""
        const entry = app ? DesktopEntries.heuristicLookup(app) : null
        const icon = entry?.icon || app
        return {status: "ok", present: true, title: t.title || null, app: entry?.name || app || null,
            icon: icon ? (icon.startsWith("/") ? "file://" + icon : Quickshell.iconPath(icon, true) || null) : null}
    }
    readonly property var notificationsData: {
        if (!on.notifications) return null
        if (!notifications) return {status: "unavailable"}
        const n = (notifications.notifications ?? []).length
        return {status: "ok", count: n, pending: n > 0, quiet: !!notificationOptions?.quiet}
    }
    readonly property var roryData: {
        if (!on.rory) return null
        if (!rory) return {status: "unavailable"}
        if (!rory.available || !rory.info) return {status: "disconnected", available: false, unread: 0, pending: false, wantsTalk: false}
        const i = rory.info, e = i.emotion ?? null
        return {status: "ok", available: true, emotion: e ? e.state : null, emotionLabel: e ? (e.label || e.state) : null,
            intensity: e && Number.isFinite(e.intensity) ? Math.round(e.intensity * 100) : null, unread: rory.unread, pending: rory.unread > 0, wantsTalk: !!i.wants_talk}
    }
    // Rory Update Center: el servicio único (SystemState.updates); aquí solo se lee.
    readonly property var updates: !on.updates ? null : services && services.updates ? services.updates.barData : {status: "unavailable"}
    // Los nombres «notifications» y «rory» son los objetos enlazados: los datos van aparte.
    function sourceData(name) {
        if (["aimonitor","claude","codex"].includes(name))
            return services && services.aiMonitor ? services.aiMonitor[name==="aimonitor"?"combined":name] : {status:"unavailable"}
        return name === "notifications" ? notificationsData : name === "rory" ? roryData : (hub[name] ?? null) }

    // ------------------------------------------------------------ listas dinámicas (fase 5)
    // Solo se calculan mientras algún menú abierto las muestra («list:<id>»).
    // Cada elemento lleva un id estable (las filas no se rehacen al cambiar).
    function sig(v) { return v === null || v === undefined ? 0 : Math.round(v * 100) }
    function iconUrl(icon) { return !icon ? "" : icon.startsWith("/") ? "file://" + icon : (Quickshell.iconPath(icon, true) || "") }
    readonly property var wifiList: {
        if (!on["list:wifi"]) return []
        const w = services ? services.wifi : null
        if (!w) return []
        return (w.networks?.values ?? []).filter(n => n.name && n.name.length).map(n => {
            const s = sig(n.signalStrength)
            return {id: "wifi:" + n.name, name: n.name, signal: s, level: s >= 75 ? 4 : s >= 50 ? 3 : s >= 25 ? 2 : 1, connected: n.connected, active: n.connected, known: !!n.known,
                secure: n.security !== WifiSecurityType.Open && n.security !== WifiSecurityType.Owe, pending: !!n.stateChanging, detail: n.connected ? "Conectada" : n.known ? "Guardada" : "", ref: n}
        })
    }
    readonly property var btList: {
        if (!on["list:bluetooth"] || !services || !services.adapter) return []
        return (services.pairedDevices ?? []).filter(d => d.paired || d.connected).map(d => ({id: "bt:" + (d.address || d.dbusPath || d.name), name: d.name || d.address, connected: d.connected, active: d.connected,
            battery: d.batteryAvailable ? Math.round(d.battery * 100) : null, pending: d.state === BluetoothDeviceState.Connecting || d.state === BluetoothDeviceState.Disconnecting,
            detail: (d.connected ? "Conectado" : "Emparejado") + (d.batteryAvailable ? " · " + Math.round(d.battery * 100) + " %" : ""), ref: d}))
    }
    readonly property var audioNodes: on["list:outputs"] || on["list:inputs"] ? Pipewire.nodes.values.filter(n => !n.isStream && (n.type & PwNodeType.Audio)) : []
    function nodeName(n) { return n.description || n.nickname || n.name || "Dispositivo" }
    readonly property var outputsList: !on["list:outputs"] ? [] : audioNodes.filter(n => n.isSink).map(n => ({id: "out:" + n.id, name: nodeName(n), active: !!services && services.output === n,
        volume: n.audio && n.ready ? Math.round(n.audio.volume * 100) : null, muted: n.audio && n.ready ? n.audio.muted : null, ref: n}))
    readonly property var inputsList: !on["list:inputs"] ? [] : audioNodes.filter(n => !n.isSink && (n.type & PwNodeType.Source)).map(n => ({id: "in:" + n.id, name: nodeName(n), active: !!services && services.input === n,
        volume: n.audio && n.ready ? Math.round(n.audio.volume * 100) : null, muted: n.audio && n.ready ? n.audio.muted : null, ref: n}))
    // Volumen por aplicación: flujos de reproducción (se enlazan solo mientras se muestran).
    readonly property var streamNodes: on["list:streams"] ? Pipewire.nodes.values.filter(n => n.isStream && n.isSink && (n.type & PwNodeType.Audio)) : []
    PwObjectTracker { objects: hub.streamNodes.concat(hub.on["list:outputs"] ? hub.audioNodes.filter(n => n.isSink) : []).concat(hub.on["list:inputs"] ? hub.audioNodes.filter(n => !n.isSink) : []) }
    readonly property var streamsList: streamNodes.map(n => {
        const app = n.properties ? (n.properties["application.name"] || n.properties["media.name"] || "") : ""
        const icon = n.properties ? n.properties["application.icon-name"] || n.properties["application.process.binary"] || "" : ""
        return {id: "st:" + n.id, name: app || n.name || "Aplicación", app: app, icon: iconUrl(icon), volume: n.audio && n.ready ? Math.round(n.audio.volume * 100) : null, muted: n.audio && n.ready ? n.audio.muted : null, ref: n}
    })
    readonly property var playersList: !on["list:players"] ? [] : Mpris.players.values.map(p => ({id: "pl:" + (p.dbusName || p.identity), name: p.identity || "Reproductor", title: p.trackTitle || "", artist: p.trackArtist || "",
        image: p.trackArtUrl || "", playing: p.isPlaying, active: player === p, ref: p}))
    property var eqPresetNames: []
    property string eqCurrent: ""
    Process { id: eqList; command: ["python3", Qt.resolvedUrl("scripts/easyeffects.py").toString().replace("file://", ""), "status"]
        stdout: StdioCollector { onStreamFinished: { try { const o = JSON.parse(text); hub.eqPresetNames = (o.presets || []).filter(n => typeof n === "string").slice(0, 60); hub.eqCurrent = String(o.preset || o.lastPreset || "") } catch (e) { hub.eqPresetNames = [] } } } }
    readonly property var eqpresetsList: !on["list:eqpresets"] || !easyEffects ? [] : eqPresetNames.map(n => ({id: "eq:" + n, name: n, active: n === eqCurrent}))
    readonly property var profilesList: !on["list:profiles"] ? [] : ["power-saver", "balanced"].concat(PowerProfiles.hasPerformanceProfile ? ["performance"] : []).map(id => ({id: "pp:" + id, name: ({"power-saver": "Ahorro", balanced: "Equilibrado", performance: "Rendimiento"})[id],
        detail: id, value: id, active: (PowerProfiles.profile === PowerProfile.PowerSaver ? "power-saver" : PowerProfiles.profile === PowerProfile.Performance ? "performance" : "balanced") === id}))
    readonly property var appsList: !on["list:apps"] ? [] : DesktopEntries.applications.values.filter(a => !a.noDisplay && a.name).map(a => ({id: "app:" + a.id, key: a.id, name: a.name, detail: a.comment || a.genericName || "",
        icon: iconUrl(a.icon), category: (a.categories || [])[0] || "", ref: a}))
    readonly property var windowsList: !on["list:windows"] ? [] : Hyprland.toplevels.values.map(t => {
        const info = t.lastIpcObject, app = t.wayland?.appId || info?.class || ""
        const e = app ? DesktopEntries.heuristicLookup(app) : null
        return {id: "win:" + t.address, name: t.title || app, app: e?.name || app, icon: iconUrl(e?.icon || app), workspace: t.workspace ? t.workspace.id : 0, active: t.activated, urgent: t.urgent, ref: t}
    })
    readonly property var workspacesList: !on["list:workspaces"] ? [] : Hyprland.workspaces.values.filter(w => w.id > 0).sort((a, b) => a.id - b.id).map(w => ({id: "ws:" + w.id, name: w.name || String(w.id), number: w.id,
        active: Hyprland.focusedWorkspace === w, count: w.toplevels.values.length, ref: w}))
    readonly property var notificationsList: !on["list:notifications"] || !notifications ? [] : (notifications.notifications ?? []).slice().reverse().map(n => {
        const t = notifications.timeFor ? notifications.timeFor(n) : null
        const acts = (n.actions || []).filter(a => a.identifier !== "default")
        return {id: "nt:" + n.id, name: n.appName || "Aplicación", app: n.appName || "Aplicación", summary: n.summary || "", body: n.body || "", image: n.image || "",
            icon: iconUrl(n.appIcon || n.desktopEntry), time: t ? D.formatDate(t, "HH:mm") : "", urgent: n.urgency === NotificationUrgency.Critical,
            action0: acts[0] ? acts[0].text : null, action1: acts[1] ? acts[1].text : null, action2: acts[2] ? acts[2].text : null, ref: n}
    })
    readonly property var updatesList: !on["list:updates"] || !services || !services.updates ? [] : services.updates.updates.slice(0, 300).map(u => ({id: "up:" + u.id,
        name: u.displayName || u.name, detail: (u.from || "?") + " → " + u.to, category: u.category, app: u.repo || u.source, pending: !!services.updates.txRunning, ref: null}))
    readonly property var trayList: !on["list:tray"] ? [] : SystemTray.items.values.map(t => ({id: "tray:" + (t.id || t.title), name: t.tooltipTitle || t.title || t.id, icon: t.icon || "", ref: t}))
    function list(id) {
        switch (id) {
        case "wifi": return wifiList
        case "bluetooth": return btList
        case "outputs": return outputsList
        case "inputs": return inputsList
        case "streams": return streamsList
        case "players": return playersList
        case "eqpresets": return eqpresetsList
        case "profiles": return profilesList
        case "apps": return appsList
        case "windows": return windowsList
        case "workspaces": return workspacesList
        case "notifications": return notificationsList
        case "tray": return trayList
        case "aisessions": return services && services.aiMonitor ? services.aiMonitor.items : []
        case "updates": return updatesList
        }
        return []
    }
    function listStatus(id) {
        if (!services && ["wifi", "bluetooth", "outputs", "inputs"].indexOf(id) >= 0) return "unavailable"
        if (id === "wifi") return !services.wifi ? "unavailable" : Networking.wifiEnabled ? "ok" : "disconnected"
        if (id === "bluetooth") return !services.adapter ? "unavailable" : services.adapter.enabled ? "ok" : "disconnected"
        if (id === "eqpresets") return easyEffects ? "ok" : "unsupported"
        if (id === "notifications") return notifications ? "ok" : "unavailable"
        return "ok"
    }

    // ------------------------------------------------------------ órdenes de los controles (fase 5)
    // Nada se da por hecho: cada orden queda «pendiente» hasta que el servicio
    // muestra el valor nuevo; si no llega a tiempo, «error» (nunca un éxito falso).
    property var pendings: ({})               // clave → {want, until}
    property var errors: ({})                 // clave → texto
    property int pendingRevision: 0
    function pendingOf(key) { const r = pendingRevision; return !!pendings[key] }
    function errorOf(key) { const r = pendingRevision; return errors[key] || "" }
    function expect(key, want, ms, read) {
        const p = Object.assign({}, pendings); p[key] = {want: want, until: Date.now() + (ms || 4000), read: read}
        pendings = p
        const e = Object.assign({}, errors); delete e[key]; errors = e
        pendingRevision++
        pendingTimer.start()
    }
    function fault(key, text) { const e = Object.assign({}, errors); e[key] = text; errors = e; const p = Object.assign({}, pendings); delete p[key]; pendings = p; pendingRevision++; errorClear.restart() }
    Timer { id: errorClear; interval: 6000; onTriggered: { hub.errors = ({}); hub.pendingRevision++ } }
    Timer {
        id: pendingTimer
        interval: 200; repeat: true
        onTriggered: {
            const now = Date.now(), p = Object.assign({}, hub.pendings), e = Object.assign({}, hub.errors)
            let changed = false
            for (const k in p) {
                let cur
                try { cur = p[k].read ? p[k].read() : undefined } catch (x) { cur = undefined }
                const ok = typeof p[k].want === "number" ? cur !== undefined && cur !== null && Math.abs(cur - p[k].want) <= 1.5 : cur === p[k].want
                if (ok) { delete p[k]; changed = true }
                else if (now > p[k].until) { delete p[k]; e[k] = "El servicio no confirmó el cambio"; changed = true }
            }
            if (changed) { hub.pendings = p; hub.errors = e; hub.pendingRevision++; if (Object.keys(e).length) errorClear.restart() }
            if (!Object.keys(p).length) stop()
        }
    }
    Process { id: lightAbs; onExited: code => { if (code !== 0) hub.fault("brightness.percent", "No se pudo ajustar el brillo"); lightFile.reload() } }
    Process { id: profileAbs; onExited: code => { if (code !== 0) hub.fault("power.profile", "No se pudo cambiar el perfil energético") } }
    Process { id: eqLoad; onExited: code => { if (code !== 0) hub.fault("eq.preset", "EasyEffects no cargó el perfil"); else eqList.running = true } }
    readonly property bool canBrightness: backlight !== ""
    // target = clave de BarData.setters; v = valor; item = elemento de lista (o null); ms = espera máxima.
    // Devuelve "" si se envió, o el motivo por el que no se puede.
    function setValue(target, v, item, ms) {
        const a = services ? services.audio : null, m = services ? services.microphone : null
        switch (target) {
        case "audio.volume": if (!a) return "No hay salida de audio"; a.volume = Math.max(0, Math.min(1.5, v / 100)); expect(target, Math.round(v), ms, () => Math.round(services.audio.volume * 100)); return ""
        case "audio.muted": if (!a) return "No hay salida de audio"; a.muted = !!v; expect(target, !!v, ms, () => services.audio.muted); return ""
        case "mic.volume": if (!m) return "No hay micrófono"; m.volume = Math.max(0, Math.min(1.5, v / 100)); expect(target, Math.round(v), ms, () => Math.round(services.microphone.volume * 100)); return ""
        case "mic.muted": if (!m) return "No hay micrófono"; m.muted = !!v; expect(target, !!v, ms, () => services.microphone.muted); return ""
        case "brightness.percent": {
            if (!backlight) return "No hay control de brillo"
            if (lightAbs.running) return "Ajustando el brillo…"
            const pct = Math.max(1, Math.min(100, Math.round(v)))
            lightAbs.command = ["brightnessctl", "-q", "set", pct + "%"]; lightAbs.running = true
            expect(target, pct, ms, () => hub.lightMax > 0 && hub.lightNow >= 0 ? Math.round(hub.lightNow / hub.lightMax * 100) : null)
            return ""
        }
        case "wifi.enabled": if (!services || !services.wifi) return "El Wi-Fi no está disponible"; if (Networking.wifiEnabled !== !!v) services.toggleWifi(); expect(target, !!v, ms, () => Networking.wifiEnabled); return ""
        case "bluetooth.enabled": if (!services || !services.adapter) return "El Bluetooth no está disponible"; if (services.adapter.enabled !== !!v) services.toggleBluetooth(); expect(target, !!v, ms, () => services.adapter.enabled); return ""
        case "power.profile": {
            if (["power-saver", "balanced", "performance"].indexOf(v) < 0) return "Perfil desconocido"
            if (v === "performance" && !PowerProfiles.hasPerformanceProfile) return "Este equipo no ofrece el perfil de rendimiento"
            if (profileAbs.running) return "Cambiando el perfil…"
            profileAbs.command = ["powerprofilesctl", "set", v]; profileAbs.running = true
            expect(target, v, ms, () => PowerProfiles.profile === PowerProfile.PowerSaver ? "power-saver" : PowerProfiles.profile === PowerProfile.Performance ? "performance" : "balanced")
            return ""
        }
        case "media.playing": { const p = player; if (!p || !p.canTogglePlaying) return "No hay reproductor"; if (p.isPlaying !== !!v) p.togglePlaying(); expect(target, !!v, ms, () => hub.player ? hub.player.isPlaying : null); return "" }
        case "media.progress": { const p = player; if (!p || !p.canSeek || !p.lengthSupported || !(p.length > 0)) return "El reproductor no permite avanzar"; p.position = Math.max(0, Math.min(1, v / 100)) * p.length; return "" }
        case "audio.device": case "mic.device": {
            const list = target === "audio.device" ? outputsList : inputsList
            const hit = list.find(x => x.id === v || x.name === v)
            if (!hit) return "El dispositivo ya no está"
            if (target === "audio.device") Pipewire.preferredDefaultAudioSink = hit.ref; else Pipewire.preferredDefaultAudioSource = hit.ref
            expect(target, hit.ref, ms, () => target === "audio.device" ? services.output : services.input)
            return ""
        }
        case "media.player": { const hit = playersList.find(x => x.id === v || x.name === v); if (!hit) return "El reproductor ya no está"; chosenPlayer = hit.name; return "" }
        case "eq.preset": {
            if (!easyEffects) return "EasyEffects no está disponible"
            const name = String(v)
            if (eqPresetNames.indexOf(name) < 0 || name.length > 100 || name.indexOf("\n") >= 0) return "Perfil desconocido"
            if (eqLoad.running) return "Cargando…"
            eqLoad.command = ["python3", Qt.resolvedUrl("scripts/easyeffects.py").toString().replace("file://", ""), "load", name]; eqLoad.running = true
            return ""
        }
        case "item.volume": case "item.muted": {
            const n = item && item.ref
            if (!n || !n.audio || !n.ready) return "No disponible"
            if (target === "item.volume") { n.audio.volume = Math.max(0, Math.min(1.5, v / 100)); expect(target + ":" + item.id, Math.round(v), ms, () => Math.round(n.audio.volume * 100)) }
            else { n.audio.muted = !!v; expect(target + ":" + item.id, !!v, ms, () => n.audio.muted) }
            return ""
        }
        case "item.connected": return itemAction(item, v ? "activate" : "secondary", "")
        }
        return "Este control no puede cambiar eso"
    }
    // Activar / acción secundaria / descartar / acción anunciada de un elemento de lista.
    function itemAction(item, kind, arg) {
        if (!item || !item.id) return "No disponible"
        const r = item.ref, key = "item:" + item.id
        const type = item.id.split(":")[0]
        switch (type) {
        case "wifi":
            if (kind === "activate") {
                if (r.connected) return ""
                // Solo redes guardadas o abiertas: las contraseñas se piden en el panel original (nunca se guardan aquí).
                if (!r.known && r.security !== WifiSecurityType.Open && r.security !== WifiSecurityType.Owe) return "Red nueva protegida: conéctate desde el panel de Wi-Fi (pide la contraseña)"
                r.connect(); expect(key, true, 15000, () => r.connected); return ""
            }
            if (r.connected) { r.disconnect(); expect(key, false, 8000, () => r.connected) }
            return ""
        case "bt":
            if (kind === "activate" && !r.connected) { r.connect(); expect(key, true, 15000, () => r.connected) }
            else if (r.connected) { r.disconnect(); expect(key, false, 8000, () => r.connected) }
            return ""
        case "out": return kind === "activate" ? setValue("audio.device", item.id, null) : setValue("item.muted", !item.muted, item)
        case "in": return kind === "activate" ? setValue("mic.device", item.id, null) : setValue("item.muted", !item.muted, item)
        case "st": return setValue("item.muted", !item.muted, item)
        case "pl": if (kind === "activate") return setValue("media.player", item.id, null); if (r.canTogglePlaying) r.togglePlaying(); return ""
        case "eq": return setValue("eq.preset", item.name, null)
        case "pp": return setValue("power.profile", item.value, null)
        case "app": if (r) r.execute(); return ""
        case "win": if (r.wayland) r.wayland.activate(); else if (/^(?:0x)?[0-9a-f]+$/i.test(r.address)) Hyprland.dispatch("hl.dsp.focus({ window = \"address:" + (r.address.startsWith("0x") ? r.address : "0x" + r.address) + "\" })"); return ""
        case "ws": r.activate(); return ""
        case "tray": if (kind === "activate") r.activate(); else r.secondaryActivate(); return ""
        case "ai": if (kind==="activate" && services && services.aiMonitor) services.aiMonitor.openRequested(); return ""
        case "up": if (kind === "activate" && services && services.openUpdates) services.openUpdates(); return ""
        case "nt": {
            if (kind === "dismiss" || kind === "secondary") { r.dismiss(); return "" }
            const acts = (r.actions || [])
            const pick = kind === "act" ? acts.filter(a => a.identifier !== "default")[Number(arg)] : acts.find(a => a.identifier === "default")
            if (!pick) return "La notificación no anuncia esa acción"
            pick.invoke()
            return ""
        }
        }
        return "No disponible"
    }
    function clearNotifications() { if (notifications && notifications.clear) notifications.clear() }

    // ------------------------------------------------------------ historial (gráficas)
    // Solo para las claves que dibuja alguna gráfica; cada serie tiene un tope.
    property var history: ({})
    property int historyRevision: 0
    readonly property int historyLimit: 240
    function series(key) { const r = historyRevision; return history[key] ?? [] }
    function record(source) {
        let changed = false
        for (const k of historyKeys) {
            if (k.split(".")[0] !== source) continue
            const v = D.value({[source]: sourceData(source)}, k)
            if (v === null || !Number.isFinite(v)) continue
            const list = history[k] ?? (history[k] = [])
            list.push(v)
            while (list.length > historyLimit) list.shift()
            changed = true
        }
        if (changed) historyRevision++
    }
    onCpuChanged: record("cpu")
    onGpuChanged: record("gpu")
    onRamChanged: record("ram")
    onTempChanged: record("temp")
    onDiskChanged: record("disk")
    onNetChanged: record("net")
    onBatteryChanged: record("battery")
    onAudiovizChanged: record("audioviz")
}
