pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Hyprland
import "BarFx.js" as F
import "BarData.js" as D

// Rory Bar Studio · fase 4 · motor de comportamientos compartido (uno para
// todas las barras). Nada de esto se guarda en el catálogo: son estados
// visuales temporales.
//
//  · Planificador ÚNICO de animaciones: un solo temporizador para todo el
//    escritorio, con el tiempo real transcurrido (no depende del refresco);
//    solo corre mientras alguna animación lo pide (en reposo: parado).
//    Límite de 30 FPS (60 si alguna barra lo pide).
//  · Cola de plazos única (retrasos de reglas, duración de estados temporales).
//  · Registro de los motores de cada barra/nodo (BarFxRun) por identificador estable.
//  · Reglas CUANDO/SI/ENTONCES de todas las barras, con prioridad, retraso,
//    enfriamiento, cancelación y protección contra ciclos.
//  · Eventos: datos del BarDataHub (mismas fuentes compartidas), Hyprland
//    (eventos del compositor, sin vigilar el puntero globalmente) y puntero
//    sobre las propias barras.
//  · Previsualización: eventos simulados sin tocar volumen, brillo, batería,
//    red ni sesión; al salir se descarta todo lo simulado.
Item {
    id: engine
    visible: false
    width: 0; height: 0
    property var store: null
    readonly property var hub: store ? store.dataHub : null
    readonly property var bars: store ? (store.allBars ?? store.bars) : []

    // ------------------------------------------------------------ pausa y previsualización
    // Con «Editar en el escritorio» activo las barras muestran su diseño (los
    // tiradores no persiguen animaciones), salvo que se esté previsualizando.
    property bool pauseWhileEditing: true
    property bool manualPause: false
    property bool preview: false
    readonly property bool paused: !preview && (manualPause || (pauseWhileEditing && !!store && store.dragging))
    property var simData: ({})               // datos simulados (solo para las condiciones)
    property int revision: 0                 // cambia al pausar/reanudar o salir de la previsualización
    onPausedChanged: { revision++; if (!paused) for (const b of bars) if (b.fx) emit({type: "internal.load", bar: b.id, source: "@bar"}) }
    function startPreview() { preview = true; revision++ }
    function stopPreview() {
        preview = false
        simData = ({})
        for (const k in runs) runs[k].dropSimulated()
        for (const k in barCtls) barCtls[k].dropSimulated()
        pending = ({})
        revision++
    }
    function simulate(ev, data) {
        if (!preview) startPreview()
        if (data) { const next = Object.assign({}, simData); for (const k in data) next[k] = data[k]; simData = next }
        emit(Object.assign({sim: true}, ev))
    }

    // ------------------------------------------------------------ planificador
    property var clients: []
    property int frames: 0                   // fotogramas emitidos (pruebas y mediciones)
    property double lastTick: 0
    property double tickMs: 0                // tiempo acumulado del motor en los fotogramas (mediciones)
    readonly property int fps: clients.some(c => c.fps === 60) ? 60 : 30
    readonly property bool running: frameTimer.running
    function join(c) { if (clients.indexOf(c) < 0) { clients = clients.concat([c]); lastTick = Date.now() } }
    function leave(c) { if (clients.indexOf(c) >= 0) clients = clients.filter(x => x !== c) }
    Timer {
        id: frameTimer
        interval: Math.round(1000 / engine.fps)
        repeat: true
        running: engine.clients.length > 0
        onTriggered: {
            const now = Date.now()
            engine.frames++
            const c0 = Date.now()
            engine.lastTick = now
            let drop = null
            for (const c of engine.clients) {
                let keep = false
                try { keep = c.fxTick(now) } catch (e) { console.warn("[RoryBarFx] " + e); keep = false }
                if (!keep) (drop = drop || []).push(c)
            }
            if (drop) engine.clients = engine.clients.filter(x => drop.indexOf(x) < 0)
            engine.tickMs += Date.now() - c0
        }
    }
    // Plazos: un solo temporizador reprogramado al más cercano.
    property var dues: []
    property int dueSeq: 0
    function after(ms, fn, tag) {
        const id = ++dueSeq
        dues = dues.concat([{id: id, at: Date.now() + Math.max(0, ms), fn: fn, tag: tag || ""}]).sort((a, b) => a.at - b.at)
        armDue()
        return id
    }
    function cancelDue(id) { dues = dues.filter(d => d.id !== id); armDue() }
    function cancelTag(tag) { dues = dues.filter(d => d.tag !== tag); armDue() }
    function armDue() {
        if (!dues.length) { dueTimer.stop(); return }
        dueTimer.interval = Math.max(1, dues[0].at - Date.now())
        dueTimer.restart()
    }
    Timer {
        id: dueTimer
        onTriggered: {
            const now = Date.now() + 2
            const ready = engine.dues.filter(d => d.at <= now)
            engine.dues = engine.dues.filter(d => d.at > now)
            for (const d of ready) { try { d.fn() } catch (e) { console.warn("[RoryBarFx] " + e) } }
            engine.armDue()
        }
    }

    // ------------------------------------------------------------ registro
    property var runs: ({})                  // "barra/nodo" → BarFxRun
    property var barCtls: ({})               // barra → controlador de visibilidad (BarSurface)
    signal fxStateChanged(string key, string state)
    signal barVisibleChanged(string barId, bool shown)
    signal animEvent(string key, string anim, bool started)
    signal barHover(string barId, bool on)
    // Clic derecho sobre una barra (fuera de la edición): Studio abre las propiedades de
    // la barra principal (TaskbarStore.openMainDock). Se emite aunque ninguna regla lo escuche.
    signal pointerRight(string barId, string source)
    function keyOf(barId, nodeId) { return barId + "/" + (nodeId || "@bar") }
    function register(run) { const next = Object.assign({}, runs); next[run.key] = run; runs = next }
    function unregister(run) { if (runs[run.key] === run) { const next = Object.assign({}, runs); delete next[run.key]; runs = next } }
    function registerBar(barId, ctl) { const next = Object.assign({}, barCtls); next[barId] = ctl; barCtls = next; emitLater({type: "internal.load", bar: barId, source: "@bar"}) }
    function unregisterBar(barId, ctl) { if (barCtls[barId] === ctl) { const next = Object.assign({}, barCtls); delete next[barId]; barCtls = next } }
    // Referencia («self», «@bar», «barra», «barra/nodo», «nodo» de la misma barra) → clave.
    function resolve(ref, barId) {
        if (!ref || ref === "self" || ref === "@bar") return keyOf(barId, "")
        if (ref.indexOf("/") >= 0) { const p = ref.split("/"); return keyOf(p[0], p[1] === "@bar" ? "" : p[1]) }
        if (bars.some(b => b.id === ref)) return keyOf(ref, "")
        return keyOf(barId, ref)
    }
    function barOfRef(ref, barId) { return resolve(ref, barId).split("/")[0] }
    function runAt(ref, barId) { return runs[resolve(ref, barId)] ?? null }
    function stateOf(ref, barId) { const r = runAt(ref, barId); return r ? r.state : "normal" }
    function visibleOf(ref, barId) { const c = barCtls[barOfRef(ref, barId)]; return c ? c.fxShown : bars.some(b => b.id === barOfRef(ref, barId) && b.enabled) }
    // Referencias que no existen ahora (se avisa en el editor; nunca falla).
    function missingRefs(bar) {
        const out = []
        if (!bar || !bar.fx) return out
        for (const r of F.refsOf(bar.fx)) {
            const key = resolve(r.ref, bar.id), barId = key.split("/")[0], node = key.split("/")[1]
            const b = bars.find(x => x.id === barId)
            if (!b) { out.push(r.where + ": la barra «" + r.ref + "» no está en este perfil"); continue }
            if (node !== "@bar" && !findNode(b, node)) out.push(r.where + ": el elemento «" + node + "» ya no existe")
        }
        return out
    }
    function findNode(b, id) {
        let hit = false
        const visit = list => { for (const n of list || []) { if (hit) return; if (n.id === id) { hit = true; return } visit(n.children); visit(n.elements); visit(n.layers) } }
        visit(b.children); visit(b.layers)
        return hit
    }

    // ------------------------------------------------------------ avisos
    property var notes: []
    function note(text) { if (notes.indexOf(text) < 0) notes = notes.concat([text]).slice(-12); console.warn("[RoryBarFx] " + text) }
    function clearNotes() { notes = [] }

    // ------------------------------------------------------------ escritorio (Hyprland)
    readonly property var desk: {
        const ws = Hyprland.focusedWorkspace, t = Hyprland.activeToplevel, mon = Hyprland.focusedMonitor
        const info = t ? t.lastIpcObject : null
        return {app: t ? (t.wayland?.appId || info?.class || info?.initialClass || "") : "", workspace: ws ? ws.id : 0, monitor: mon ? mon.name : "",
            fullscreen: !!ws && ws.hasFullscreen, windows: !!ws && ws.toplevels.values.length > 0, title: t ? t.title : ""}
    }
    property var lastDesk: null
    onDeskChanged: {
        const d = desk, p = lastDesk
        lastDesk = d
        if (!p) return
        if (d.workspace !== p.workspace) emit({type: "desktop.workspace", value: d.workspace})
        if (d.app !== p.app || d.title !== p.title) emit({type: "desktop.window", value: d.app})
        if (d.monitor !== p.monitor) emit({type: "desktop.monitor", value: d.monitor})
        if (d.fullscreen !== p.fullscreen) emit({type: d.fullscreen ? "desktop.fullscreen-on" : "desktop.fullscreen-off"})
        windowsDirty()
    }
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            const n = event.name
            if (n === "openwindow") engine.emit({type: "desktop.open", value: String(event.data).split(",")[2] || ""})
            else if (n === "closewindow") engine.emit({type: "desktop.close"})
            if (["openwindow", "closewindow", "movewindow", "movewindowv2", "changefloatingmode", "fullscreen", "workspace", "workspacev2", "activewindowv2", "resizewindow", "windowtitlev2"].indexOf(n) >= 0) engine.windowsDirty()
        }
    }
    // Geometría de las ventanas (ocultación inteligente y excepciones): solo
    // mientras alguna barra la necesita; por eventos del compositor y, si hay
    // flotantes (Hyprland no avisa al moverlas), una relectura lenta.
    property int windowWatchers: 0
    property var windows: []                 // [{x,y,width,height,floating,fullscreen,maximized,workspace,monitor,app,active}]
    function watchWindows(on) { windowWatchers = Math.max(0, windowWatchers + (on ? 1 : -1)); if (on) windowsDirty() }
    function windowsDirty() { if (windowWatchers > 0 && !refreshTimer.running) refreshTimer.start() }
    Timer { id: refreshTimer; interval: 90; onTriggered: { Hyprland.refreshToplevels(); readTimer.restart() } }
    Timer { id: readTimer; interval: 70; onTriggered: engine.readWindows() }
    Timer { interval: 1500; repeat: true; running: engine.windowWatchers > 0 && engine.windows.some(w => w.floating); onTriggered: engine.windowsDirty() }
    function readWindows() {
        const out = []
        for (const t of Hyprland.toplevels.values) {
            const o = t.lastIpcObject
            if (!o || !o.at || !o.size || o.hidden === true || o.mapped === false) continue
            const mon = Hyprland.monitors.values.find(m => m.id === o.monitor)
            out.push({x: o.at[0] - (mon ? mon.x : 0), y: o.at[1] - (mon ? mon.y : 0), width: o.size[0], height: o.size[1], floating: !!o.floating,
                fullscreen: (o.fullscreen | 0) >= 2, maximized: (o.fullscreen | 0) === 1, workspace: o.workspace ? o.workspace.id : 0,
                monitor: mon ? mon.name : "", app: o.class || o.initialClass || "", active: !!t.activated})
        }
        windows = out
    }

    // ------------------------------------------------------------ datos y eventos de datos
    // Fase 5: las reglas de un menú solo escuchan mientras está abierto.
    readonly property var openMenus: store && store.menuManager ? store.menuManager.openIds : []
    readonly property var ruleBars: bars.filter(b => b.enabled && b.fx && (!b.menu || openMenus.indexOf(b.id) >= 0))
    // Eventos que alguna regla escucha (o usa para cancelarse).
    readonly property var wanted: {
        const o = {}
        for (const b of ruleBars) for (const r of b.fx.rules) if (r.enabled) { o[r.when.event] = true; if (r.cancel.event) o[r.cancel.event] = true }
        return o
    }
    readonly property var watchKeys: {
        const keys = []
        const add = k => { if (k && keys.indexOf(k) < 0) keys.push(k) }
        for (const b of ruleBars) {
            for (const r of b.fx.rules) {
                if (!r.enabled) continue
                const e = F.eventOf(r.when.event)
                for (const k of (e && e.watch) || []) add(k)
                if (r.when.key) add(r.when.key)
                for (const k of F.condKeys(r.if)) add(k)
            }
            if (b.fx.visibility.mode === "rules") for (const k of F.condKeys(b.fx.visibility.rule)) add(k)
        }
        return keys
    }
    readonly property var watchSources: { const out = []; for (const k of watchKeys) { const s = k.split(".")[0]; if (out.indexOf(s) < 0) out.push(s) } return out }
    readonly property string holder: "fx:engine"
    // Audio: lee el espectro del visualizador existente (no inicia ninguna captura).
    readonly property bool audioWanted: { for (const k in runs) { const f = runs[k].fx; if (f && f.audio.length) return true } return false }
    readonly property string audioHolder: "fx:audio"
    onAudioWantedChanged: if (hub) { if (audioWanted) hub.acquire(audioHolder, ["audioviz"], false, []); else hub.release(audioHolder) }
    readonly property var spectrum: audioWanted && hub ? hub.spectrum : []
    onSpectrumChanged: if (spectrum.length) for (const k in runs) { const r = runs[k]; if (r.fx && r.fx.audio.length && !r.ticking) r.wake() }
    onWatchSourcesChanged: if (hub) { if (watchSources.length) hub.acquire(holder, watchSources, false, []); else hub.release(holder) }
    Component.onDestruction: if (hub) { hub.release(holder); hub.release(audioHolder) }
    readonly property var watched: {
        const o = {}
        if (!hub) return o
        for (const s of watchSources) o[s] = hub.sourceData(s)
        return o
    }
    // Datos para las condiciones (los simulados tapan a los reales).
    function dataNow() {
        const o = Object.assign({}, watched)
        for (const k in simData) {
            const s = k.split(".")[0], f = k.split(".")[1]
            o[s] = Object.assign({status: "ok"}, o[s] || {}); o[s][f] = simData[k]
        }
        return o
    }
    property var lastValues: null
    onWatchedChanged: {
        const now = {}
        for (const k of watchKeys) now[k] = D.value(watched, k)
        const prev = lastValues
        lastValues = now
        if (!prev) return
        for (const k of watchKeys) if (prev[k] !== now[k] && k in prev) dataEvent(k, prev[k], now[k])
    }
    function dataEvent(k, a, b) {
        const ev = t => emit({type: t, key: k, value: b})
        if (k === "audio.volume" || k === "audio.muted") ev("system.volume")
        else if (k === "brightness.percent") ev("system.brightness")
        else if (k === "battery.charging") ev(b ? "system.plugged" : "system.unplugged")
        else if (k === "battery.percent") ev("system.battery")
        else if (k === "network.connected" || k === "network.kind") ev("system.network")
        else if (k === "bluetooth.connected") ev(b ? "system.bt-on" : "system.bt-off")
        else if (k === "media.playing") { if (b) ev("media.play"); else ev("media.pause") }
        else if (k === "media.title" && b) ev("media.track")
        else if (k === "media.present" && !b && a) ev("media.end")
        else if (k === "notifications.count") { if ((b || 0) > (a || 0)) ev("notif.new"); ev("notif.count") }
        else if (k === "rory.unread") { if ((b || 0) > (a || 0)) ev("rory.pending") }
        else if (k === "rory.emotion") ev("rory.state")
        ev("system.sensor")
    }

    // ------------------------------------------------------------ reglas
    property var lastCond: ({})              // regla → última evaluación (para «solo al cumplirse»)
    property var lastFire: ({})
    property var fireLog: ({})               // regla → instantes recientes (límite de ritmo)
    property var tripped: ({})               // reglas detenidas por dispararse demasiado
    property var pending: ({})               // regla → plazo de su retraso
    property int budget: 0                   // eventos en el último segundo (corta tormentas)
    property double budgetStart: 0
    readonly property int maxDepth: 8
    function emitLater(ev) { Qt.callLater(() => engine.emit(ev)) }
    function ctxFor(barId) {
        return {data: dataNow(), state: ref => stateOf(ref, barId), visible: ref => visibleOf(ref, barId),
            app: desk.app, workspace: desk.workspace, monitor: desk.monitor, fullscreen: desk.fullscreen, windows: desk.windows}
    }
    // Los eventos de puntero «suben»: una regla sobre la barra recibe los de todo
    // lo que contiene; una regla sobre un nodo, los de sus descendientes.
    function matchesSource(ref, ev, barId) {
        if (ev.source === undefined) return true
        if (!ref) return true
        const key = resolve(ref, barId)
        const evKey = keyOf(ev.bar, ev.source === "@bar" ? "" : ev.source)
        if (key === evKey) return true
        const parts = key.split("/")
        if (parts[0] !== ev.bar || !String(ev.type).startsWith("pointer.")) return false
        if (parts[1] === "@bar") return true
        const b = bars.find(x => x.id === ev.bar)
        return !!b && contains(b, parts[1], ev.source)
    }
    function contains(b, ancestorId, id) {
        let found = false
        const visit = (list, inside) => { for (const n of list || []) { if (found) return; const now = inside || n.id === ancestorId; if (now && n.id === id && n.id !== ancestorId) { found = true; return } visit(n.children, now); visit(n.elements, now) } }
        visit(b.children, false); visit(b.layers, false)
        return found
    }
    function emit(ev) {
        if (paused && !ev.sim) return
        if (!preview && ev.sim) return
        if (ev.type === "internal.visible" || ev.type === "internal.hidden") barVisibleChanged(ev.bar, ev.type === "internal.visible")
        if (ev.type === "pointer.right" && !ev.sim) pointerRight(ev.bar || "", ev.source || "")
        if (!wanted[ev.type]) return             // ninguna regla lo escucha: sin coste
        ev.depth = ev.depth || 0
        if (ev.depth > maxDepth) { note("Se detuvo una cadena de señales demasiado larga (posible ciclo entre barras)."); return }
        const now = Date.now()
        if (now - budgetStart > 1000) { budgetStart = now; budget = 0 }
        if (++budget > 400) { if (budget === 401) note("Demasiados eventos en un segundo: se ignoran durante un instante."); return }
        for (const b of ruleBars) {
            for (const r of b.fx.rules) {
                if (!r.enabled || tripped[r.id]) continue
                if (r.cancel.event === ev.type && matchesSource(r.cancel.source, ev, b.id) && (!r.cancel.name || r.cancel.name === ev.name)) cancelRule(b, r)
                if (r.when.event !== ev.type) continue
                if (!matches(r, ev, b.id)) continue
                consider(b, r, ev)
            }
        }
    }
    function matches(r, ev, barId) {
        const e = F.eventOf(r.when.event)
        if (e.source && !matchesSource(r.when.source, ev, barId)) return false
        if (e.signal && r.when.name !== ev.name) return false
        if (r.when.event === "internal.manual" && r.when.name && r.when.name !== ev.name) return false
        if (e.key && r.when.key && r.when.key !== ev.key) return false
        if (e.state && r.when.state && r.when.state !== ev.value) return false
        if (r.when.event === "pointer.dwell" && ev.ms !== undefined && ev.ms < r.when.ms) return false
        if ((r.when.event === "internal.visible" || r.when.event === "internal.hidden" || r.when.event === "internal.load") && ev.bar !== barId) return false
        return true
    }
    function consider(b, r, ev) {
        const ok = F.evalCond(r.if, ctxFor(b.id))
        const e = F.eventOf(r.when.event)
        const was = !!lastCond[r.id]
        lastCond[r.id] = ok
        if (!ok) return
        if (e.kind === "continuous" && r.edge && was) return
        const now = Date.now()
        if (r.cooldown > 0 && now - (lastFire[r.id] || 0) < r.cooldown) return
        // Límite de ritmo: más de 25 disparos en un segundo = bucle; se detiene la regla.
        const log = (fireLog[r.id] || []).filter(t => now - t < 1000)
        log.push(now); fireLog[r.id] = log
        if (log.length > 25) { const t = Object.assign({}, tripped); t[r.id] = true; tripped = t; note("La regla «" + r.name + "» se detuvo: se disparaba sin parar."); return }
        lastFire[r.id] = now
        if (r.delay > 0) {
            if (pending[r.id]) cancelDue(pending[r.id])
            pending[r.id] = after(r.delay, () => { delete engine.pending[r.id]; if (F.evalCond(r.if, engine.ctxFor(b.id))) engine.execute(b, r, ev) }, "rule:" + r.id)
        } else execute(b, r, ev)
    }
    function cancelRule(b, r) {
        if (pending[r.id]) { cancelDue(pending[r.id]); delete pending[r.id] }
        const src = "rule:" + r.id
        for (const k in runs) runs[k].unclaim(src)
        for (const k in barCtls) barCtls[k].unclaimVisible(src)
    }
    function execute(b, r, ev) {
        const src = "rule:" + r.id
        const explicit = !!(F.eventOf(r.when.event) && F.eventOf(r.when.event).explicit)
        for (const a of r.then) {
            const run = a.do.indexOf("bar.") === 0 || a.do.indexOf("menu.") === 0 || a.do === "signal.emit" || a.do === "action" ? null : runAt(a.target, b.id)
            const prio = a.manual ? 100 : r.priority
            switch (a.do) {
            case "state.set": if (run) run.claim(src, a.state, prio, a.duration, a.onEnd, !!ev.sim); break
            case "state.toggle": if (run) run.claim(src, run.state === a.state ? a.state2 : a.state, prio, a.duration, a.onEnd, !!ev.sim); break
            case "state.clear": if (run) run.clearAuto(); break
            case "expand": if (run) run.claim(src, run.hasState("expanded") ? "expanded" : a.state, prio, a.duration, a.onEnd, !!ev.sim); break
            case "collapse": if (run) { if (run.hasState("compact")) run.claim(src, "compact", prio, a.duration, a.onEnd, !!ev.sim); else run.unclaimAll(["rule:", "manual"]) } break
            case "anim.play": if (run) run.play(a.anim); break
            case "anim.stop": if (run) run.stop(a.anim); break
            case "bar.show": case "bar.hide": case "bar.toggle": {
                const ctl = barCtls[barOfRef(a.target, b.id)]
                if (!ctl) { note("Regla «" + r.name + "»: la barra destinataria no está disponible."); break }
                const show = a.do === "bar.show" ? true : a.do === "bar.hide" ? false : !ctl.fxShown
                ctl.claimVisible(src + ":" + a.target, show, prio, a.duration, a.onEnd, !!ev.sim)
                break
            }
            case "menu.open": case "menu.close": case "menu.toggle": {
                const mm = store ? store.menuManager : null
                if (!mm) break
                if (ev.sim) { lastSimAction = a.do + "|" + a.target; break }
                if (a.do === "menu.close") { mm.close(a.target === "@bar" || a.target === "self" ? b.id : a.target, "regla «" + r.name + "»"); break }
                if (!mm.canOpen(a.target)) { note("Regla «" + r.name + "»: el menú «" + a.target + "» no está en este perfil."); break }
                const opts = {origin: "rule", fromBar: b.menu ? "" : b.id, fromMenu: b.menu ? b.id : "", duration: a.duration, depth: (ev.depth || 0) + 1}
                if (a.do === "menu.toggle") mm.toggle(a.target, opts); else mm.open(a.target, opts)
                break
            }
            case "signal.emit": emit({type: "internal.signal", name: a.name, bar: b.id, source: "@bar", depth: (ev.depth || 0) + 1, sim: ev.sim}); break
            case "action": {
                if (ev.sim) { lastSimAction = a.arg; break }   // simulación: nunca toca el sistema
                const ctl = barCtls[b.id]
                const p = a.arg.split("|")
                if (F.explicitOnlyActions.indexOf(p[0]) >= 0 && !explicit) break
                if (ctl && ctl.runAction) ctl.runAction({do: p[0], arg: p[1] || ""}, null, null)
                break
            }
            }
            if (run === null && ["state.set", "state.toggle", "state.clear", "expand", "collapse", "anim.play", "anim.stop"].indexOf(a.do) >= 0)
                note("Regla «" + r.name + "»: el destinatario «" + a.target + "» no está disponible.")
        }
        firedCount++
        lastFired = r.id
    }
    property int firedCount: 0
    property string lastFired: ""
    property string lastSimAction: ""
    // Temporizadores de las reglas «Temporizador».
    readonly property string timerKey: JSON.stringify(ruleBars.map(b => b.fx.rules.filter(r => r.enabled && r.when.event === "internal.timer").map(r => [b.id, r.id, r.when.ms])))
    onTimerKeyChanged: armTimers()
    function armTimers() {
        cancelTag("timer")
        for (const b of ruleBars) for (const r of b.fx.rules) if (r.enabled && r.when.event === "internal.timer") tickRule(b.id, r.id, r.when.ms)
    }
    function tickRule(barId, ruleId, ms) {
        after(ms, () => {
            const b = engine.ruleBars.find(x => x.id === barId), r = b ? b.fx.rules.find(x => x.id === ruleId) : null
            if (!r || !r.enabled) return
            if (!engine.paused) engine.consider(b, r, {type: "internal.timer"})
            engine.tickRule(barId, ruleId, ms)
        }, "timer")
    }
    // Señal manual (botón «Probar» del editor o acción «fx:signal» de un módulo).
    function sendSignal(name, barId, sim) { emit({type: "internal.signal", name: name, bar: barId || "", source: "@bar", sim: !!sim}) }
}
