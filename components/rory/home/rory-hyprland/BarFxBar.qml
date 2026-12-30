import QtQuick
import "BarFx.js" as F
import "BarEngine.js" as E
import "BarPanelOwnership.js" as PanelOwnership

// Rory Bar Studio · fase 4 · visibilidad avanzada de UNA barra en UN monitor.
// Decide si la barra se muestra (modo + zonas de activación + ocultación
// inteligente + excepciones + reglas + acción manual, por prioridades) y anima
// la ocultación (deslizar, desvanecer, encoger). Sin `fx` o en modo «siempre
// visible» no hace nada (ni temporizadores ni consultas).
//
// Protección contra oscilaciones: retrasos de aparición/ocultación, tiempo
// mínimo visible, tolerancia de solapamiento, bloqueo de 700 ms tras cada
// cambio propio (liberar el espacio reservado mueve las ventanas) y freno si la
// geometría la hace parpadear más de 6 veces en 10 s.
QtObject {
    id: ctl
    property var surface: null
    property var engine: null
    property string barId: ""
    property var bar: null
    property string outputName: ""
    property var screenRect: ({x: 0, y: 0, width: 1920, height: 1080})   // barra en coordenadas del monitor
    property bool pointerInside: false       // puntero sobre la superficie de la barra (o su hueco al borde)
    property bool internalPanelOpen: false   // panel/menú propio registrado en la superficie de origen
    readonly property var fx: bar ? bar.fx ?? null : null
    readonly property var vis: fx ? fx.visibility : null
    readonly property string mode: vis ? vis.mode : "always"
    readonly property bool managed: !!vis && (mode !== "always" || hasExceptions)
    readonly property bool hasExceptions: !!vis && (vis.exceptions.apps.length > 0 || vis.exceptions.maximized !== "ignore" || vis.exceptions.floating !== "ignore" || vis.exceptions.fullscreen === "show")
    readonly property bool needsWindows: !!vis && (mode === "smart" || vis.exceptions.maximized !== "ignore" || vis.exceptions.floating !== "ignore")
    readonly property bool usesZones: ["autohide", "proximity", "hover", "click", "smart", "events", "manual", "rules", "desktop", "apps", "workspaces"].indexOf(mode) >= 0

    // ------------------------------------------------------------ salida
    property bool fxShown: true              // decisión (tras retrasos)
    property real hidden: 0                  // 0 visible … 1 oculta del todo (animado)
    readonly property bool suspended: hidden >= 1 && !fxShown
    readonly property bool moving: ticking
    property bool zoneHot: false             // una zona de activación tiene el puntero
    property var claims: ({})
    property int seq: 0

    // ------------------------------------------------------------ prioridades
    function claimVisible(src, show, prio, duration, onEnd, sim) {
        const old = claims[src]
        if (old && old.due && engine) engine.cancelDue(old.due)
        const c = {show: show, prio: prio, seq: old && old.show === show ? old.seq : ++seq + 1000, sim: !!sim, onEnd: onEnd || "restore", due: 0}
        if (duration > 0 && engine) c.due = engine.after(duration, () => ctl.expire(src, c), "bar:" + barId)
        const next = Object.assign({}, claims); next[src] = c; claims = next
        decide()
    }
    function expire(src, c) {
        if (claims[src] !== c) return
        const next = Object.assign({}, claims); delete next[src]
        if (c.onEnd === "keep") next.manualBase = {show: c.show, prio: 1, seq: ++seq}
        if (c.onEnd === "default") for (const k in next) if (k.indexOf("rule:") === 0) delete next[k]
        claims = next; decide()
    }
    function unclaimVisible(src) {
        let hit = false
        const next = Object.assign({}, claims)
        for (const k in next) if (k === src || k.indexOf(src + ":") === 0) { if (next[k].due && engine) engine.cancelDue(next[k].due); delete next[k]; hit = true }
        if (hit) { claims = next; decide() }
    }
    function dropSimulated() {
        const next = Object.assign({}, claims); let hit = false
        for (const k in next) if (next[k].sim) { delete next[k]; hit = true }
        if (hit) { claims = next; decide() }
    }
    function toggleManual() { claimVisible("manual", !fxShown, 100, 0, "restore", engine && engine.preview) }
    function clearAuto() { const next = {}; claims = next; decide() }

    // ------------------------------------------------------------ modo
    readonly property var desk: engine ? engine.desk : ({})
    readonly property bool onThisMonitor: !desk.monitor || desk.monitor === outputName
    function matchApp(list, app) { const a = String(app || "").toLowerCase(); return a !== "" && list.some(x => a.indexOf(String(x).toLowerCase()) >= 0) }
    // Ventanas del espacio activo de este monitor que tocan la región de la barra.
    readonly property var interfering: {
        if (!needsWindows || !engine) return []
        const ws = desk.workspace, r = screenRect, s = vis.smart
        return engine.windows.filter(w => (!w.monitor || w.monitor === outputName) && w.workspace === ws && (s.floating || !w.floating)
            && (s.scope === "any" || w.active) && F.overlaps(r, w, s.tolerance))
    }
    function baseShown() {
        if (!vis || !engine) return true
        const d = desk
        switch (mode) {
        case "always": return true
        case "autohide": case "proximity": case "hover": case "click": return false
        case "smart": {
            if (vis.smart.emptyShow && !d.windows) return true
            if (matchApp(vis.smart.keepApps, d.app)) return true
            return interfering.length === 0
        }
        case "desktop": return !d.windows
        case "apps": return matchApp(vis.apps, d.app)
        case "workspaces": return vis.workspaces.indexOf(d.workspace) >= 0
        case "monitors": return vis.monitors.indexOf(outputName) >= 0
        case "events": return false
        case "manual": return vis.initial
        case "rules": return F.evalCond(vis.rule, engine.ctxFor(barId))
        default: return true
        }
    }
    // Excepciones (prioridad 60): pantalla completa, maximizadas, flotantes y aplicaciones.
    function exception() {
        if (!vis || !engine) return null
        const e = vis.exceptions, d = desk
        if (!onThisMonitor) return null
        if (d.fullscreen && e.fullscreen !== "ignore" && (mode !== "always" || e.fullscreen === "show")) return e.fullscreen === "show"
        if (matchApp(e.apps, d.app)) return false
        const act = engine.windows.find(w => w.active && w.workspace === d.workspace)
        if (act && act.maximized && e.maximized !== "ignore") return e.maximized === "show"
        if (act && act.floating && e.floating !== "ignore") return e.floating === "show"
        return null
    }
    // ¿Debería verse ahora? (antes de retrasos)
    function want() {
        if (!fx || !engine || engine.paused) return true
        const all = Object.assign({}, claims)
        // El puntero mantiene visible la barra solo en los modos guiados por el
        // puntero (y en el inteligente: no se oculta debajo del cursor). En manual,
        // eventos o reglas, un «ocultar» explícito no queda bloqueado por el cursor.
        const pointerModes = ["autohide", "proximity", "hover", "click", "smart"]
        const pointerReveal = zoneHot || (pointerModes.indexOf(mode) >= 0 && pointerInside && (fxShown || mode === "hover"))
        if (pointerReveal && mode !== "always") all.pointer = {show: true, prio: 50, seq: 1}
        const ex = exception()
        if (ex !== null) all.exception = {show: ex, prio: 60, seq: 2}
        all.base = all.manualBase ? all.manualBase : {show: baseShown(), prio: 0, seq: 0}
        const panelClaim = PanelOwnership.panelHoldClaim(internalPanelOpen)
        if (panelClaim) all.internalPanel = panelClaim
        const best = F.resolveClaims(all)
        return best ? best.show : true
    }

    // ------------------------------------------------------------ retrasos e histéresis
    property double shownAt: 0
    property double lockUntil: 0
    property var flips: []
    property int decideDue: 0
    property bool geometryDriven: false
    function decide(fromGeometry) {
        if (!engine) return
        if (!fx || engine.paused || !vis) { apply(true, true); return }
        const now = Date.now()
        if (fromGeometry && now < lockUntil) { scheduleDecide(lockUntil - now + 10); return }
        const w = want()
        if (w === fxShown) { if (decideDue) { engine.cancelDue(decideDue); decideDue = 0 } return }
        let wait = w ? vis.showDelay : vis.hideDelay
        if (!w && mode === "smart" && fromGeometry) wait = Math.max(wait, vis.smart.delay)
        if (!w) wait = Math.max(wait, shownAt + vis.minVisible - now)
        if (!w && mode === "always" && exception() === false) wait = 0
        if (wait > 0) { scheduleDecide(wait, true); return }
        apply(w, false, fromGeometry)
    }
    function scheduleDecide(ms, confirm) {
        if (decideDue) engine.cancelDue(decideDue)
        decideDue = engine.after(ms, () => { ctl.decideDue = 0; const w = ctl.want(); if (w !== ctl.fxShown) ctl.apply(w, false, false); else ctl.decide(false) }, "bar:" + barId)
    }
    function apply(show, instant, fromGeometry) {
        if (show === fxShown && !instant) return
        const now = Date.now()
        if (fromGeometry) {
            flips = flips.filter(t => now - t < 10000).concat([now])
            if (flips.length > 6) { engine.note("La barra «" + (bar ? bar.name : barId) + "» cambiaba sin parar con las ventanas: se mantiene visible un momento."); flips = []; claimVisible("guard", true, 90, 5000, "restore", false); return }
        }
        const was = fxShown
        fxShown = show
        if (show) shownAt = now
        lockUntil = now + 700
        if (instant || engine.paused || !vis || vis.anim.kind === "none" || vis.anim.duration === 0) { hidden = show ? 0 : 1; sleep() }
        else start()
        if (was !== show && engine) engine.emit({type: show ? "internal.visible" : "internal.hidden", bar: barId, source: "@bar"})
    }

    // ------------------------------------------------------------ animación de ocultación
    property bool ticking: false
    property double t0: 0
    property real fromH: 0
    function start() { fromH = hidden; t0 = Date.now(); if (!ticking && engine) { ticking = true; engine.join(ctl) } }
    function sleep() { if (ticking && engine) engine.leave(ctl); ticking = false }
    readonly property int fps: fx ? fx.fps : 30
    function fxTick(now) {
        const goal = fxShown ? 0 : 1
        const d = Math.max(1, vis ? vis.anim.duration : 200)
        const f = Math.max(0, Math.min(1, (now - t0) / d))
        hidden = fromH + (goal - fromH) * F.ease(vis ? vis.anim.easing : "in-out", f)
        if (f >= 1) { hidden = goal; ticking = false; return false }
        return true
    }
    // Transformación de la ocultación para la superficie.
    readonly property real slide: {
        if (!vis || hidden <= 0) return 0
        const k = vis.anim.kind
        if (k !== "slide" && k !== "slide-fade") return 0
        return hidden
    }
    readonly property real fade: !vis || hidden <= 0 ? 1 : vis.anim.kind === "fade" || vis.anim.kind === "slide-fade" ? 1 - hidden : vis.anim.kind === "scale" ? 1 - hidden * .6 : hidden >= 1 ? 0 : 1
    readonly property real shrink: !vis || hidden <= 0 || vis.anim.kind !== "scale" ? 1 : 1 - .35 * hidden
    // Espacio reservado: se libera solo cuando está oculta del todo (si se pide).
    readonly property bool releaseSpace: !!vis && !vis.keepSpace && suspended

    // ------------------------------------------------------------ disparadores
    readonly property string decideKey: !fx ? "" : JSON.stringify([mode, desk.app, desk.workspace, desk.monitor, desk.fullscreen, desk.windows, interfering.length,
        mode === "rules" && engine ? F.evalCond(vis.rule, engine.ctxFor(barId)) : 0, zoneHot, pointerInside, internalPanelOpen, engine ? engine.paused : false, engine ? engine.revision : 0])
    onDecideKeyChanged: decide(mode === "smart")
    onBarChanged: Qt.callLater(() => { if (ctl) ctl.decide(false) })
    property bool watching: false
    onNeedsWindowsChanged: syncWatch()
    function syncWatch() {
        if (!engine) return
        if (needsWindows && !watching) { engine.watchWindows(true); watching = true }
        else if (!needsWindows && watching) { engine.watchWindows(false); watching = false }
    }
    Component.onCompleted: {
        if (!engine) return
        engine.registerBar(barId, ctl)
        syncWatch()
        const w = want()
        fxShown = w; hidden = w ? 0 : 1
        shownAt = Date.now()
    }
    Component.onDestruction: {
        if (!engine) return
        sleep()
        engine.cancelTag("bar:" + barId)
        if (watching) engine.watchWindows(false)
        engine.unregisterBar(barId, ctl)
    }
    // Para las reglas: acciones de módulo en esta barra (nunca sesión sin clic real).
    function runAction(a, item, w) { if (surface && surface.runAction) surface.runAction(a, item, w) }
    // Activación desde otra barra (zona «desde otra barra»).
    readonly property Connections hoverLink: Connections {
        target: ctl.engine
        function onBarHover(other, on) { if (ctl.fx && ctl.fx.zones.some(z => z.kind === "bar" && z.bar === other)) ctl.zone(on) }
    }
    // Activación por zona: el puntero entra en una zona (tras su permanencia).
    function zone(on) { zoneHot = on }
}
