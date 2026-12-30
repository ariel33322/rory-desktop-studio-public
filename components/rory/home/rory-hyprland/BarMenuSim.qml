import QtQuick
import "BarData.js" as D

// Rory Bar Studio · fase 5 · SERVICIOS SIMULADOS para el modo de prueba de los
// menús. Misma interfaz que BarDataHub (datos, listas y órdenes), pero todo
// vive en memoria: nunca toca la red, el audio, el brillo, la multimedia, las
// notificaciones ni la sesión reales. Los escenarios simulan redes, dispositivos,
// batería baja, errores, servicios no disponibles o sin respuesta.
// Las órdenes siguen el mismo ciclo que las reales: «pendiente» hasta que el
// servicio (simulado) confirma, o «error» si no lo hace.
QtObject {
    id: sim
    readonly property var scenarios: [
        {id: "normal", name: "Todo funciona"}, {id: "battery-low", name: "Batería baja"}, {id: "charging", name: "Cargando"},
        {id: "no-network", name: "Sin red (Wi-Fi apagado)"}, {id: "headphones", name: "Auriculares conectados"},
        {id: "no-media", name: "Sin reproductor"}, {id: "many-notifications", name: "Muchas notificaciones"}, {id: "no-notifications", name: "Sin notificaciones"},
        {id: "unavailable", name: "Servicios no disponibles"}, {id: "slow", name: "Servicio lento (pendiente)"}, {id: "errors", name: "Errores (nunca confirma)"}]
    property string scenario: "normal"
    property var state: D.sample()
    property var lists: ({})
    property int revision: 0
    property var log: []                     // órdenes recibidas (para el editor y las pruebas)
    property string lastAction: ""
    readonly property var on: ({})          // compatibilidad con BarDataHub
    readonly property var spectrum: state.spectrum
    readonly property var rory: null
    property int historyRevision: 0
    function series(key) { return [] }
    function acquire(holder, sources, seconds, history) {}
    function release(holder) {}
    function note(t) { log = log.concat([t]).slice(-40); lastAction = t }

    function reset(id) {
        scenario = id || "normal"
        const s = D.sample(), l = {}
        for (const k of D.listIds) l[k] = D.sampleList(k)
        switch (scenario) {
        case "battery-low": Object.assign(s.battery, {percent: 9, low: true, charging: false, time: "18 min"}); break
        case "charging": Object.assign(s.battery, {percent: 54, charging: true, state: "Cargando", time: "1 h 05 min"}); break
        case "no-network":
            Object.assign(s.wifi, {status: "disconnected", enabled: false, connected: false, ssid: null, signal: null, level: 0})
            Object.assign(s.network, {connected: false, name: null, kind: "none", label: "Sin conexión"}); l.wifi = []; break
        case "headphones":
            s.audio.device = "Auriculares Bluetooth"
            l.outputs = l.outputs.map(x => Object.assign({}, x, {active: x.name === "Auriculares Bluetooth"})); break
        case "no-media": s.media = {status: "disconnected", present: false, playing: false, canPlay: false, canNext: false, canPrev: false, canSeek: false}; l.players = []; break
        case "many-notifications": {
            const more = []
            for (let i = 0; i < 24; i++) more.push({status: "ok", id: "notifications-x" + i, index: i, app: ["Correo", "Chat", "Sistema"][i % 3], name: "App", summary: "Aviso " + (i + 1), body: "Contenido de la notificación simulada " + (i + 1) + ".", time: "1" + (i % 10) + ":0" + (i % 6), action0: i % 2 ? "Abrir" : null, action1: null, action2: null, urgent: i % 7 === 0, active: false, pending: false, error: null})
            l.notifications = l.notifications.concat(more); s.notifications.count = l.notifications.length; break
        }
        case "no-notifications": l.notifications = []; Object.assign(s.notifications, {count: 0, pending: false}); break
        case "unavailable":
            for (const k of ["battery", "brightness", "wifi", "bluetooth", "audio", "mic", "media", "power", "notifications"]) s[k] = {status: "unavailable"}
            for (const k of ["wifi", "bluetooth", "outputs", "inputs", "streams", "players", "notifications"]) l[k] = []
            break
        }
        if (s.notifications && s.notifications.status !== "unavailable") Object.assign(s.notifications, {count: (l.notifications || []).length, pending: (l.notifications || []).length > 0})
        state = s; lists = l; revision++
        pendings = ({}); errors = ({}); pendingRevision++
    }
    Component.onCompleted: reset("normal")
    function sourceData(name) { const r = revision; return state[name] ?? null }
    function list(id) { const r = revision; return lists[id] ?? [] }
    function listStatus(id) {
        if (scenario === "unavailable" && ["wifi", "bluetooth", "outputs", "inputs", "streams", "players", "notifications"].indexOf(id) >= 0) return "unavailable"
        if (id === "wifi" && state.wifi && state.wifi.enabled === false) return "disconnected"
        return "ok"
    }

    // ------------------------------------------------------------ órdenes (ciclo pendiente → confirmado / error)
    property var pendings: ({})
    property var errors: ({})
    property int pendingRevision: 0
    function pendingOf(key) { const r = pendingRevision; return !!pendings[key] }
    function errorOf(key) { const r = pendingRevision; return errors[key] || "" }
    property var queue: []
    // El «servicio» confirma tras 300 ms (2,5 s si es lento; nunca con errores).
    function later(key, ms, apply) {
        const p = Object.assign({}, pendings); p[key] = true; pendings = p
        const e = Object.assign({}, errors); delete e[key]; errors = e
        pendingRevision++
        queue = queue.concat([{key: key, at: Date.now() + (scenario === "slow" ? 2500 : 300), fail: scenario === "errors", until: Date.now() + (ms || 4000), apply: apply}])
        tick.start()
    }
    property Timer tick: Timer {
        interval: 100; repeat: true
        onTriggered: {
            const now = Date.now(), rest = []
            let changed = false
            for (const q of sim.queue) {
                if (!q.fail && now >= q.at) { q.apply(); const p = Object.assign({}, sim.pendings); delete p[q.key]; sim.pendings = p; changed = true; sim.revision++ }
                else if (q.fail && now >= q.until) { const p = Object.assign({}, sim.pendings); delete p[q.key]; sim.pendings = p; const e = Object.assign({}, sim.errors); e[q.key] = "El servicio no confirmó el cambio"; sim.errors = e; changed = true }
                else rest.push(q)
            }
            sim.queue = rest
            if (changed) sim.pendingRevision++
            if (!rest.length) stop()
        }
    }
    function put(src, changes) { const s = Object.assign({}, state); s[src] = Object.assign({}, s[src], changes); state = s }
    function putItem(listId, id, changes) { const l = Object.assign({}, lists); l[listId] = (l[listId] || []).map(x => x.id === id ? Object.assign({}, x, changes) : x); lists = l }
    function setValue(target, v, item, ms) {
        note("set " + target + " = " + (typeof v === "object" ? "…" : v))
        if (scenario === "unavailable" && target.indexOf("menu.") !== 0) return "No disponible (simulado)"
        switch (target) {
        case "audio.volume": later(target, ms, () => sim.put("audio", {volume: Math.round(v), level: v === 0 ? 0 : v < 34 ? 1 : v < 67 ? 2 : 3})); return ""
        case "audio.muted": later(target, ms, () => sim.put("audio", {muted: !!v})); return ""
        case "mic.volume": later(target, ms, () => sim.put("mic", {volume: Math.round(v)})); return ""
        case "mic.muted": later(target, ms, () => sim.put("mic", {muted: !!v})); return ""
        case "brightness.percent": later(target, ms, () => sim.put("brightness", {percent: Math.max(1, Math.round(v))})); return ""
        case "wifi.enabled": later(target, ms, () => { sim.put("wifi", {enabled: !!v, status: v ? "ok" : "disconnected", connected: !!v && sim.state.wifi.connected}); }); return ""
        case "bluetooth.enabled": later(target, ms, () => sim.put("bluetooth", {enabled: !!v, status: v ? "ok" : "disconnected"})); return ""
        case "power.profile": later(target, ms, () => sim.put("power", {profile: v, name: ({"power-saver": "Ahorro", balanced: "Equilibrado", performance: "Rendimiento"})[v] || v, performance: v === "performance", saver: v === "power-saver"})); return ""
        case "media.playing": if (!state.media.present) return "No hay reproductor"; later(target, ms, () => sim.put("media", {playing: !!v, state: v ? "playing" : "paused"})); return ""
        case "media.progress": if (!state.media.canSeek) return "El reproductor no permite avanzar"; sim.put("media", {progress: v}); return ""
        case "audio.device": { const hit = (lists.outputs || []).find(x => x.id === v || x.name === v); if (!hit) return "El dispositivo ya no está"
            later(target, ms, () => { sim.put("audio", {device: hit.name}); const l = Object.assign({}, sim.lists); l.outputs = l.outputs.map(x => Object.assign({}, x, {active: x.id === hit.id})); sim.lists = l }); return "" }
        case "mic.device": { const hit = (lists.inputs || []).find(x => x.id === v || x.name === v); if (!hit) return "El dispositivo ya no está"
            later(target, ms, () => { sim.put("mic", {device: hit.name}); const l = Object.assign({}, sim.lists); l.inputs = l.inputs.map(x => Object.assign({}, x, {active: x.id === hit.id})); sim.lists = l }); return "" }
        case "media.player": { const hit = (lists.players || []).find(x => x.id === v || x.name === v); if (!hit) return "El reproductor ya no está"
            const l = Object.assign({}, lists); l.players = l.players.map(x => Object.assign({}, x, {active: x.id === hit.id})); lists = l; revision++; return "" }
        case "eq.preset": { const l = Object.assign({}, lists); l.eqpresets = l.eqpresets.map(x => Object.assign({}, x, {active: x.name === v})); lists = l; revision++; return "" }
        case "item.volume": if (!item) return "No disponible"; later(target + ":" + item.id, ms, () => sim.putItem(sim.listOfItem(item), item.id, {volume: Math.round(v)})); return ""
        case "item.muted": if (!item) return "No disponible"; later(target + ":" + item.id, ms, () => sim.putItem(sim.listOfItem(item), item.id, {muted: !!v})); return ""
        case "item.connected": return itemAction(item, v ? "activate" : "secondary", "")
        }
        return "Este control no puede cambiar eso"
    }
    function listOfItem(item) { const p = String(item.id).split("-"); return p.slice(0, -1).join("-") || p[0] }
    function itemAction(item, kind, arg) {
        if (!item) return "No disponible"
        const listId = listOfItem(item)
        note("item " + kind + " " + listId + " «" + (item.name || item.summary || item.id) + "»")
        switch (listId) {
        case "wifi":
            if (kind === "activate" && !item.connected) {
                if (!item.known && item.secure) return "Red nueva protegida: conéctate desde el panel de Wi-Fi (pide la contraseña)"
                later("item:" + item.id, 15000, () => { const l = Object.assign({}, sim.lists); l.wifi = l.wifi.map(x => Object.assign({}, x, {connected: x.id === item.id, active: x.id === item.id})); sim.lists = l; sim.put("wifi", {ssid: item.name, connected: true}) })
            } else if (kind !== "activate") later("item:" + item.id, 8000, () => { sim.putItem("wifi", item.id, {connected: false, active: false}); sim.put("wifi", {connected: false, ssid: null}) })
            return ""
        case "bluetooth": { const on = kind === "activate" ? !item.connected : false
            later("item:" + item.id, 8000, () => sim.putItem("bluetooth", item.id, {connected: on, active: on, detail: on ? "Conectado" : "Emparejado"})); return "" }
        case "outputs": return kind === "activate" ? setValue("audio.device", item.id, null) : setValue("item.muted", !item.muted, item)
        case "inputs": return kind === "activate" ? setValue("mic.device", item.id, null) : setValue("item.muted", !item.muted, item)
        case "streams": return setValue("item.muted", !item.muted, item)
        case "players": return kind === "activate" ? setValue("media.player", item.id, null) : ""
        case "eqpresets": return setValue("eq.preset", item.name, null)
        case "profiles": return setValue("power.profile", item.detail, null)
        case "notifications":
            if (kind === "dismiss" || kind === "secondary") { const l = Object.assign({}, lists); l.notifications = l.notifications.filter(x => x.id !== item.id); lists = l; put("notifications", {count: l.notifications.length, pending: l.notifications.length > 0}); revision++; return "" }
            if (kind === "act" && !item["action" + arg]) return "La notificación no anuncia esa acción"
            return ""
        case "workspaces": { const l = Object.assign({}, lists); l.workspaces = l.workspaces.map(x => Object.assign({}, x, {active: x.id === item.id})); lists = l; revision++; return "" }
        case "windows": { const l = Object.assign({}, lists); l.windows = l.windows.map(x => Object.assign({}, x, {active: x.id === item.id})); lists = l; revision++; return "" }
        }
        return ""
    }
    function clearNotifications() { note("limpiar notificaciones"); const l = Object.assign({}, lists); l.notifications = []; lists = l; put("notifications", {count: 0, pending: false}); revision++ }
    // Acciones de módulo en modo simulado: se registran; las de sesión nunca se ejecutan.
    function action(id, arg) {
        note("acción " + id + (arg ? " " + arg : ""))
        switch (id) {
        case "toggle:wifi": setValue("wifi.enabled", !state.wifi.enabled, null); break
        case "toggle:bluetooth": setValue("bluetooth.enabled", !state.bluetooth.enabled, null); break
        case "toggle:mute": setValue("audio.muted", !state.audio.muted, null); break
        case "toggle:micmute": setValue("mic.muted", !state.mic.muted, null); break
        case "volume:up": case "volume:down": setValue("audio.volume", Math.max(0, Math.min(100, (state.audio.volume || 0) + (id === "volume:up" ? 5 : -5))), null); break
        case "brightness:up": case "brightness:down": setValue("brightness.percent", Math.max(1, Math.min(100, (state.brightness.percent || 0) + (id === "brightness:up" ? 5 : -5))), null); break
        case "media:toggle": setValue("media.playing", !state.media.playing, null); break
        }
    }
}
