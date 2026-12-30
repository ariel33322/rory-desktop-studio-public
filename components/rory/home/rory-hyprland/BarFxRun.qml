import QtQuick
import "BarFx.js" as F

// Rory Bar Studio · fase 4 · comportamiento EN EJECUCIÓN de un objeto (barra,
// contenedor, grupo, módulo, elemento interno o capa). Solo existe si el
// objeto tiene `fx`. Calcula el vector visual temporal `v` (desplazamiento,
// tamaño, escala, giro, opacidad, color, contorno, radio, sombra, neón,
// desenfoque, contenido…) a partir de:
//   estado resuelto por prioridades → transición desde el valor ACTUAL (una
//   interrupción nunca salta al inicio) → animaciones con fotogramas → audio.
// Nada de esto toca el diseño guardado ni el historial de deshacer.
// En reposo (sin transición, animación ni audio) se sale del planificador.
QtObject {
    id: run
    property var engine: null
    property string barId: ""
    property string nodeId: ""               // "" = la barra
    property string parentKey: ""            // padre con estados (herencia)
    property string kind: "layer"
    property var fx: null
    property var look: null                  // apariencia del diseño (valores de reposo)
    property var size: null                  // {width, height, spacing} del diseño
    property bool live: true                 // se ve (las animaciones sin fin se suspenden si no)
    property int staggerIndex: 0
    property int fps: 30
    readonly property string key: engine ? engine.keyOf(barId, nodeId) : ""

    // ------------------------------------------------------------ salida
    property var v: null                     // vector visual (null = el diseño tal cual)
    property string state: "normal"
    property real show: 1                    // «solo en ciertos estados»: 0–1
    readonly property bool animating: ticking
    property var hide: []                    // capas/elementos ocultos en este estado

    // ------------------------------------------------------------ estado interno
    property var claims: ({})
    property int seq: 0
    property var cur: null                   // vector actual (resuelto)
    property var from: null
    property var target: null
    property double t0: 0
    property real dur: 0
    property real delay: 0
    property var easing: null
    property bool moving: false
    property var anims: []                   // [{anim, t0}]
    property var audioVals: []
    property double showT0: 0
    property real showFrom: 1
    property real showTo: 1
    property real showDelay: 0
    property real showDur: 160
    property bool ticking: false
    property double pausedAt: 0
    property var scrub: null                 // {anim, u}: vista previa de un instante (línea de tiempo)
    property var lastTransition: null
    property bool ready: false
    readonly property bool paused: !engine || engine.paused

    function hasState(id) { return id === "normal" || (!!fx && fx.states.some(s => s.id === id)) }
    // Valores del diseño por canal (se recalculan solo si cambia el diseño).
    readonly property var designs: { const o = {}; for (const k of F.channelOrder) o[k] = F.designValue(k, look, size); return o }
    function design(ch) { return designs[ch] }
    function resolved(state) {
        const sv = F.stateVector(fx, state), out = {}
        for (const k of F.channelOrder) out[k] = sv[k] === null || sv[k] === undefined ? design(k) : sv[k]
        return out
    }
    function stateHide(id) { const s = fx ? fx.states.find(x => x.id === id) : null; return s ? s.hide : [] }

    // ------------------------------------------------------------ prioridades
    function baseClaim() { return {state: fx && hasState(fx.initial) ? fx.initial : "normal", prio: 0, seq: 0} }
    function recompute(instant) {
        if (!fx) return
        const all = Object.assign({base: claims.base || baseClaim()}, claims)
        const best = F.resolveClaims(all)
        const next = best && hasState(best.state) ? best.state : "normal"
        if (next === state && cur && !instant) return
        const prev = state
        state = next
        transition(prev, next, instant || !cur)
        if (engine && ready) {
            engine.fxStateChanged(key, next)
            if (prev !== next) engine.emit({type: "internal.state", bar: barId, source: nodeId || "@bar", value: next})
        }
    }
    function claim(src, st, prio, duration, onEnd, sim) {
        if (!hasState(st)) { if (engine) engine.note("El estado «" + st + "» no existe en «" + (nodeId || barId) + "»."); return }
        const old = claims[src]
        if (old && old.due && engine) engine.cancelDue(old.due)
        const c = {state: st, prio: prio, seq: old && old.state === st ? old.seq : ++seq + 1000, sim: !!sim, onEnd: onEnd || "restore", due: 0}
        if (duration > 0 && engine) c.due = engine.after(duration, () => run.expire(src, c), "run:" + key)
        const next = Object.assign({}, claims); next[src] = c; claims = next
        recompute(false)
    }
    function expire(src, c) {
        if (claims[src] !== c) return
        const next = Object.assign({}, claims)
        delete next[src]
        if (c.onEnd === "keep") next.base = {state: c.state, prio: 0, seq: 0}
        if (c.onEnd === "default") { for (const k in next) if (k.indexOf("rule:") === 0 && next[k].prio <= c.prio) delete next[k]; delete next.base }
        claims = next
        recompute(false)
    }
    function unclaim(src) {
        let hit = false
        const next = Object.assign({}, claims)
        for (const k in next) if (k === src || k.indexOf(src + ":") === 0) { if (next[k].due && engine) engine.cancelDue(next[k].due); delete next[k]; hit = true }
        if (hit) { claims = next; recompute(false) }
    }
    function unclaimAll(prefixes) {
        const next = Object.assign({}, claims)
        for (const k in next) if (prefixes.some(p => k.indexOf(p) === 0)) { if (next[k].due && engine) engine.cancelDue(next[k].due); delete next[k] }
        claims = next; recompute(false)
    }
    // Cancelar los comportamientos automáticos: vuelve al estado predeterminado.
    function clearAuto() { unclaimAll(["rule:", "manual", "inherit", "base"]) }
    function dropSimulated() {
        const next = Object.assign({}, claims)
        let hit = false
        for (const k in next) if (next[k].sim) { delete next[k]; hit = true }
        if (hit) { claims = next; recompute(false) }
        scrub = null
    }
    // Estado elegido a mano (editor, «Probar»): prioridad máxima, sin plazo.
    function setManual(st) { if (st === "") unclaim("manual"); else claim("manual", st, 100, 0, "restore", engine && engine.preview) }
    // Puntero (hover/presionado) sobre el objeto.
    function pointer(which, on) {
        if (!fx) return
        const p = fx.pointer
        if (which === "hover" && p.hover && hasState("hover")) { if (on) claim("hover", "hover", p.hoverPriority, 0, "restore", false); else unclaim("hover") }
        if (which === "pressed" && p.pressed && hasState("pressed")) { if (on) claim("pressed", "pressed", p.pressedPriority, 0, "restore", false); else unclaim("pressed") }
    }

    // ------------------------------------------------------------ transiciones
    function transition(prev, next, instant) {
        const tv = resolved(next)
        hide = stateHide(next)
        if (instant || paused) { cur = tv; from = tv; target = tv; moving = false; publish(); return }
        const found = F.findTransition(fx, prev, next)
        const tr = found.t
        from = cur ? Object.assign({}, cur) : resolved(prev)
        target = tv
        t0 = Date.now()
        dur = Math.max(1, tr.duration)
        delay = tr.delay + (tr.order === "content-first" && prev !== next ? 140 : 0)
        easing = tr.easing
        moving = true
        lastTransition = {order: tr.order, stagger: tr.stagger, duration: tr.duration, from: prev, to: next}
        if (tr.anim) play(tr.anim)
        wake()
    }
    // «Solo en ciertos estados»: el objeto aparece o desaparece con su padre/barra.
    function scopeChanged(st, parentRun) {
        if (!fx || !fx.showIn.states.length) { show = 1; return }
        const want = fx.showIn.states.indexOf(st) >= 0 ? 1 : 0
        if (want === showTo && ready) return
        const t = parentRun && parentRun.lastTransition ? parentRun.lastTransition : {order: "together", stagger: 0, duration: 200}
        showFrom = show
        showTo = want
        showT0 = Date.now()
        showDur = want ? Math.max(120, t.duration * .7) : 120
        showDelay = (want && t.order === "content-last" ? t.duration : 0) + (want ? staggerIndex * t.stagger : 0)
        if (paused || !ready) { show = want; return }
        wake()
    }

    // ------------------------------------------------------------ animaciones
    function play(id) {
        const a = fx ? fx.anims.find(x => x.id === id) : null
        if (!a) return
        anims = anims.filter(x => x.anim.id !== id).concat([{anim: a, t0: Date.now() + staggerIndex * a.stagger}])
        if (engine) engine.animEvent(key, id, true)
        if (engine) engine.emit({type: "internal.anim-start", bar: barId, source: nodeId || "@bar", value: id})
        wake()
    }
    function stop(id) {
        const had = anims.some(x => x.anim.id === id)
        anims = anims.filter(x => x.anim.id !== id)
        if (had && engine) { engine.animEvent(key, id, false); engine.emit({type: "internal.anim-end", bar: barId, source: nodeId || "@bar", value: id}) }
        wake()
    }
    function restart(id) { stop(id); play(id) }
    function previewAt(id, u) {
        const a = fx ? fx.anims.find(x => x.id === id) : null
        scrub = a ? {anim: a, u: Math.max(0, Math.min(1, u))} : null
        publish()
    }

    // ------------------------------------------------------------ planificador
    function wake() { if (!engine || paused || ticking) { publish(); return } ticking = true; engine.join(run); publish() }
    function sleep() { if (ticking && engine) engine.leave(run); ticking = false }
    // Llamado por el planificador compartido; devuelve si sigue habiendo movimiento.
    function fxTick(now) {
        if (paused) { ticking = false; return false }
        let busy = false
        if (moving) {
            const f = Math.max(0, Math.min(1, (now - t0 - delay) / dur))
            const e = F.ease(easing, f)
            const next = {}
            for (const k of F.channelOrder) {
                const c = F.channels[k]
                next[k] = c.type === "disc" ? (f >= .5 ? target[k] : from[k]) : F.lerp(k, from[k], target[k], e)
            }
            cur = next
            if (f >= 1) { moving = false; cur = target } else busy = true
        }
        if (show !== showTo) {
            const f = Math.max(0, Math.min(1, (now - showT0 - showDelay) / Math.max(1, showDur)))
            show = showFrom + (showTo - showFrom) * F.ease("in-out", f)
            if (f >= 1) show = showTo; else busy = true
        }
        if (anims.length) {
            const keep = []
            for (const x of anims) {
                const p = F.progress(x.anim, now - x.t0)
                if (p.done) { if (engine) { engine.animEvent(key, x.anim.id, false); engine.emit({type: "internal.anim-end", bar: barId, source: nodeId || "@bar", value: x.anim.id}) }
                    if (x.anim.fill === "forwards" || x.anim.fill === "both") { x.hold = F.sampleAnim(x.anim, p.u); keep.push(x) } }
                else { keep.push(x); if (!x.anim.infinite || live) busy = true }
                if (!p.done) x.vals = F.sampleAnim(x.anim, p.u)
            }
            anims = keep
        }
        if (fx && fx.audio.length) busy = tickAudio(now) || busy
        publish()
        if (!busy) ticking = false
        return busy
    }
    property double lastAudio: 0
    function tickAudio(now) {
        const hub = engine ? engine.hub : null
        const sp = hub && live ? hub.spectrum : []
        const dt = Math.min(100, now - (lastAudio || now)); lastAudio = now
        const vals = audioVals.slice()
        let moving_ = false
        fx.audio.forEach((b, i) => {
            const level = F.bandLevel(sp, b.band)
            const prev = vals[i] || 0
            const a = 1 - Math.pow(b.smoothing, Math.max(1, dt) / 33)
            const nv = prev + (level - prev) * a
            vals[i] = nv < .002 && level === 0 ? 0 : nv
            if (vals[i] > 0 || level > 0) moving_ = true
        })
        audioVals = vals
        return moving_ || (sp && sp.length > 0)
    }
    // Vector final = estado (transición) ⊕ animaciones ⊕ audio ⊕ vista previa.
    function publish() {
        if (!fx || paused) { v = null; return }
        const base = cur || resolved(state)
        const out = Object.assign({}, base)
        const add = vals => { for (const k in vals) out[k] = F.combine(k, out[k], vals[k]) }
        for (const x of anims) add(x.vals || x.hold || {})
        if (fx.audio.length) fx.audio.forEach((b, i) => {
            const val = F.audioValue(b, audioVals[i] || 0)
            if (b.prop === "color") out.color = val
            else if (b.prop === "scale" || b.prop === "opacity" || b.prop === "content") out[b.prop] = (out[b.prop] === null ? 1 : out[b.prop]) * val
            else if (F.channels[b.prop].rel === "add") out[b.prop] = (out[b.prop] || 0) + val
            else out[b.prop] = val
        })
        if (scrub) add(F.sampleAnim(scrub.anim, scrub.u))
        // Los canales de apariencia iguales al diseño no se aplican (sin copias inútiles).
        let rest = show === 1 && !hide.length
        for (const k of F.channelOrder) {
            const d = design(k)
            if (out[k] === d || (typeof out[k] === "number" && typeof d === "number" && Math.abs(out[k] - d) < 1e-4)) out[k] = F.lookChannels.indexOf(k) >= 0 || k === "width" || k === "height" || k === "spacing" ? null : out[k]
            const restVal = F.channels[k].rest
            if (out[k] !== null && out[k] !== undefined && !(restVal !== undefined && Math.abs(out[k] - restVal) < 1e-4)) rest = false
        }
        out.show = show
        out.hide = hide
        v = rest ? null : out
    }

    // ------------------------------------------------------------ ciclo de vida
    readonly property Connections parentLink: Connections {
        target: run.engine
        function onFxStateChanged(k, st) {
            if (!run.fx) return
            if (k === run.parentKey && run.fx.inherit) {
                if (st !== "normal" && run.hasState(st)) run.claim("inherit", st, 10, 0, "restore", false)
                else if (run.claims.inherit) run.unclaim("inherit")
            }
            const scope = run.fx.showIn.scope === "parent" ? run.parentKey : run.engine.keyOf(run.barId, "")
            if (k === scope && k !== run.key) run.scopeChanged(st, run.engine.runs[k])
        }
        function onRevisionChanged() { run.sleep(); run.cur = null; run.recompute(true); run.syncScope(); run.autoplay() }
    }
    function syncScope() {
        if (!engine || !fx || !fx.showIn.states.length) { show = 1; showTo = 1; return }
        const scope = fx.showIn.scope === "parent" ? parentKey : engine.keyOf(barId, "")
        const r = engine.runs[scope]
        scopeChanged(r ? r.state : "normal", r)
    }
    function autoplay() {
        if (!fx || paused) return
        for (const a of fx.anims) if ((a.autoplay === "load" || (a.autoplay === "loop-visible" && live)) && !anims.some(x => x.anim.id === a.id)) play(a.id)
    }
    // Fase 6: «live» depende de la visibilidad del nodo, que depende del propio
    // vector visual (fv.show): reaccionar dentro del aviso formaba un bucle de
    // enlace. Se atiende justo después, con el valor vigente.
    onLiveChanged: if (fx) Qt.callLater(liveUpdate)
    property bool wasLive: true
    function liveUpdate() {
        if (!fx || live === wasLive) return
        wasLive = live
        if (!live) { pausedAt = Date.now(); for (const x of anims) if (x.anim.autoplay === "loop-visible") stop(x.anim.id); return }
        autoplay(); wake()
    }
    onFxChanged: {
        if (!ready) return
        // Edición en el editor: conserva el valor actual y va al nuevo destino sin saltos.
        const keepIds = fx ? fx.anims.map(a => a.id) : []
        anims = anims.filter(x => keepIds.indexOf(x.anim.id) >= 0).map(x => ({anim: fx.anims.find(a => a.id === x.anim.id), t0: x.t0}))
        if (!hasState(state)) state = "normal"
        target = null
        recompute(false)
        if (cur) { from = cur; target = resolved(state); t0 = Date.now(); dur = 180; delay = 0; easing = "out"; moving = true; wake() }
        syncScope()
    }
    onLookChanged: if (ready && !moving && !anims.length) { cur = resolved(state); publish() }
    // Fase 6: el tamaño de diseño depende del propio vector visual (espaciado,
    // distribución, ocultos): publicar dentro del aviso formaba un bucle de enlace
    // (fv → tamaño → publish → fv). Solo se reacciona a un cambio real, y después.
    property string sizeKey: ""
    onSizeChanged: {
        const k = size ? [size.width, size.height, size.spacing].join("|") : ""
        if (k === sizeKey) return
        sizeKey = k
        if (ready) Qt.callLater(resized)
    }
    function resized() { if (ready && !moving && !paused) { cur = resolved(state); publish() } }
    Component.onCompleted: {
        wasLive = live
        if (!engine) return
        engine.register(run)
        const p = engine.runs[parentKey]
        if (fx && fx.inherit && p && p.state !== "normal" && hasState(p.state)) claims = ({inherit: {state: p.state, prio: 10, seq: 1}})
        recompute(true)
        ready = true
        syncScope()
        autoplay()
    }
    Component.onDestruction: {
        if (!engine) return
        sleep()
        engine.cancelTag("run:" + key)
        engine.unregister(run)
    }
}
