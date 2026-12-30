pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io

// Rory AI Monitor (v2): servicio único. Lee ai-monitor/monitor.py en un proceso corto cada `interval` segundos y solo
// mientras el monitor está activado. Las cuotas son por proveedor (no por terminal): cerrar Claude Code o Codex con
// Ctrl+C no quita el indicador; se conserva la última lectura, con su fecha, marcada como desactualizada.
Item {
    id: monitor
    visible: false
    readonly property string script: Quickshell.shellPath("ai-monitor/monitor.py")
    property var config: ({})
    property var names: ({})
    property var catalog: ({})                 // proveedores (incluidos los preparados: Gemini, Ollama)
    property var snapshotAI: ({sessions:[], providers:{}, history:[]})
    property var claudeLink: ({linked:false, other:false})
    property string failure: ""
    property string notice: ""
    property real now: Date.now() / 1000
    property var pending: []
    property var current: []
    property var alerts: []
    property bool panelOpen: false             // mientras se ve el panel, el reloj de cuenta atrás avanza cada segundo
    readonly property bool active: config.enabled === true
    readonly property var look: config.look || ({})
    readonly property var sessions: active ? snapshotAI.sessions || [] : []
    readonly property var paletteAI: ["#ee7892","#66d8c0","#a69bff","#f6bb68"]
    readonly property var words: ({working:"Trabajando", testing:"Ejecutando pruebas", approval:"Esperando autorización", done:"Tarea terminada", error:"Error", idle:"Inactivo", exhausted:"Cuota agotada", offline:"Cerrada", unknown:"Sin información"})
    // Conexión (¿llegan datos?) y vigencia de los datos (¿son recientes?) son cosas distintas: aquí solo la conexión.
    readonly property var connWords: ({ok:"Conectado", error:"Sin conexión", waiting:"Esperando", idle:"Sin sesión",
        unlinked:"Desconectado", local:"Solo local", pending:"Consultando", missing:"Sin CLI", signin:"Sin sesión", unknown:"No verificable"})
    readonly property var connTips: ({ok:"Recibiendo datos ahora.", error:"La última consulta falló; se conserva la lectura anterior.",
        waiting:"Hay una sesión abierta; Claude Code publica las cuotas tras su primera respuesta.",
        idle:"Integración activa, pero no hay ninguna sesión de Claude Code abierta: se conserva la última lectura.",
        unlinked:"Claude Code no está enviando sus cuotas: falta su línea de estado.", local:"La consulta a Codex está desactivada.",
        pending:"Primera consulta en curso.", missing:"No se encuentra la CLI del proveedor."})
    readonly property var dayNames: ["dom","lun","mar","mié","jue","vie","sáb"]
    readonly property var monthNames: ["ene","feb","mar","abr","may","jun","jul","ago","sep","oct","nov","dic"]
    readonly property var supported: Object.keys(catalog).filter(p => catalog[p].ready)
    readonly property var providers: supported.filter(p => config[p])
    readonly property var badges: providers.filter(p => config.display === "both" || config.display === p)
    readonly property var claude: describe("claude")
    readonly property var antigravity: describe("antigravity")
    readonly property var codex: describe("codex")
    readonly property var combined: ({status:"ok", count:active && !failure ? sessions.filter(r => r.alive).length : null,
        busy:claude.busy || codex.busy,
        label: !active ? "Monitor desactivado" : failure ? "Sin conexión con el lector" : providers.map(p => title(p) + ": " + describe(p).label).join(" · ")})
    readonly property var items: sessions.filter(r => r.alive).map(r => ({id:"ai:"+r.id, name:(r.project || "Sin proyecto")+" · "+r.id.slice(0,5),
        app:title(r.provider), category:r.provider, detail:(r.model || title(r.provider))+" · "+stateText(r), active:true,
        pending:r.state === "approval", ref:null}))
    signal openRequested()
    function title(p) { return catalog[p] ? catalog[p].name : p === "claude" ? "Claude Code" : p === "codex" ? "OpenAI Codex" : p }
    function info(p) { return active && snapshotAI.providers ? snapshotAI.providers[p] || null : null }
    function old(r) { return !!failure || r.stale }
    function stateText(r) { return (r.estimated ? "≈ " : "") + (words[r.state] || words.unknown) }
    function two(n) { return (n < 10 ? "0" : "") + n }
    // Fechas en español sin depender del idioma del sistema: «hoy 21:40», «mañana 16:00», «sáb 19 dic 16:00».
    function date(t) {
        if (!t) return "—"
        const d = new Date(t*1000), today = new Date(now*1000)
        const day = x => new Date(x.getFullYear(), x.getMonth(), x.getDate()).getTime()
        const diff = Math.round((day(d) - day(today)) / 86400000)
        const hm = two(d.getHours()) + ":" + two(d.getMinutes())
        if (diff === 0) return "hoy " + hm
        if (diff === 1) return "mañana " + hm
        if (diff === -1) return "ayer " + hm
        return dayNames[d.getDay()] + " " + d.getDate() + " " + monthNames[d.getMonth()] + (d.getFullYear() !== today.getFullYear() ? " " + d.getFullYear() : "") + " " + hm
    }
    function icon(p) {
        const own = look[p + "Icon"]
        return own ? "file://" + own : p === "antigravity" ? "file:///usr/share/icons/hicolor/512x512/apps/antigravity.png" : Qt.resolvedUrl("assets/ai-icons/" + (p === "claude" ? "claude.svg" : "codex.svg"))
    }
    function ago(t) {
        if (!t) return "nunca"
        const n = Math.max(0, Math.round(now - t))
        return n < 60 ? "hace " + n + " s" : n < 3600 ? "hace " + Math.floor(n/60) + " min" : n < 86400 ? "hace " + Math.floor(n/3600) + " h " + Math.floor(n%3600/60) + " min" : "hace " + Math.floor(n/86400) + " d"
    }
    function remaining(t) {
        if (!t) return "—"
        const n = Math.ceil(t-now)
        if (n<=0) return "ya restablecida"
        const d=Math.floor(n/86400), h=Math.floor(n/3600)%24, m=Math.floor(n/60)%60
        return d ? d+" d "+h+" h" : h ? h+" h "+m+" min" : m ? m+" min" : n+" s"
    }
    // Lectura «vigente» = reciente y dentro de su ventana. Si no, el valor se conserva pero se marca desactualizado.
    function limits(p) { const i = info(p); return i ? i.limits || [] : [] }
    function quota(p, kind) {
        if (p !== "antigravity") return limits(p).find(q => q.id === kind) || null
        return summary(p).find(q => q.kind === kind) || null
    }
    // Antigravity publica una cuota por familia de modelos (Gemini; Claude y GPT). El resumen lleva la más gastada de cada ventana.
    function summary(p) {
        if (p !== "antigravity") return limits(p)
        return ["session","week"].map(k => limits(p).filter(q => q.kind === k).sort((a,b) => !!a.resetPassed-!!b.resetPassed || b.used-a.used || (b.reset||0)-(a.reset||0))[0]).filter(q => q)
    }
    function valid(q) { return !failure && !!q && q.fresh && !q.resetPassed }
    function describe(p) {
        const i = info(p), list = sessions.filter(r => r.provider === p && r.alive)
        const first = list.find(r => r.state === "approval") || list.find(r => ["working","testing"].includes(r.state)) || list[0] || {}
        const a = quota(p,"session"), b = quota(p,"week")
        const known = q => !!q && !q.resetPassed            // último valor conocido de la ventana actual (vigente o no)
        const conn = i ? i.conn.state : "unknown"
        const state = i && i.exhausted ? "exhausted" : first.state || (list.length ? "idle" : "unknown")
        const busy = ["working","testing"].includes(state)
        const metrics = !!first.metricsAt && !first.metricsStale
        return {status: i ? "ok" : "unavailable", state:state, conn:conn, stale: !!i && (!!failure || !(valid(a) || valid(b))),
            label: !active ? "Desactivado" : failure ? "Sin conexión" : !i ? "Sin datos" : connWords[conn] || conn,
            count: active && !failure && config[p] && p !== "antigravity" ? list.length : null, busy:busy, pulse:busy && config.animate && Math.floor(now)%2===0,
            project:first.project, model:(i && i.model) || first.model, plan:i ? i.plan : null,
            tokens:metrics ? first.total : null, cached:metrics ? first.cached : null, context:metrics ? first.context : null, cost:metrics ? first.cost : null,
            progress:first.progress ? first.progress.percent : null,
            used:known(a) ? a.used : null, left:known(a) ? a.remaining : null, weekly:known(b) ? b.used : null, weekLeft:known(b) ? b.remaining : null,
            session:known(a) ? a.used : null, week:known(b) ? b.used : null,
            timer:known(a) ? remaining(a.reset) : null, weekTimer:known(b) ? remaining(b.reset) : null,
            reset:known(a) ? date(a.reset) : null, weekReset:known(b) ? date(b.reset) : null,
            lastOk: i && i.conn.lastOk ? ago(i.conn.lastOk) : "nunca"}
    }
    // Colores del indicador según el consumo (umbrales) o fijos/degradados (Studio › Monitoreo de IA › Indicador).
    function usageColor(v, p) {
        const L = look
        if (L.colorMode === "usage") return v == null ? (L.low || "#8fd18b") : v >= (L.highAt||90) ? L.high : v >= (L.midAt||75) ? L.mid : L.low
        if (L.perProvider) return L[p + "Color"] || "#87bcff"
        return L.color || "#75dfce"
    }
    function enqueue(args) {
        if (args[0]==="poll" && (!active || current[0]==="poll" || pending.some(x=>x[0]==="poll"))) return
        pending=pending.concat([args])
        next()
    }
    function next() {
        if (proc.running || current.length || !pending.length) return
        current=pending[0]
        pending=pending.slice(1)
        proc.command=["/usr/bin/python3","-IB",script].concat(current)
        proc.running=true
    }
    function set(key,value) { enqueue(["set",key,JSON.stringify(value)]) }
    function setLook(key,value) { const l=Object.assign({}, look); l[key]=value; set("look", l) }
    function setAlert(p,key,value) {
        const a=JSON.parse(JSON.stringify(config.alerts || {}))
        a[p]=Object.assign({}, a[p] || {}); a[p][key]=value
        set("alerts", a)
    }
    function refreshAntigravity() { if (active && config.antigravity) enqueue(["refresh-antigravity"]) }
    function refresh() { if (active) enqueue(["refresh"]) }
    function linkClaude(on) { enqueue(["claude-link", on ? "on" : "off"]) }
    function clearHistory() { enqueue(["clear"]) }
    Component.onCompleted: { enqueue(["get"]); enqueue(["claude-link","status"]) }
    // Segundero solo mientras alguien lo mira (panel o Studio); en la barra basta con el minuto.
    Timer { running: monitor.active; repeat:true; interval: monitor.panelOpen ? 1000 : 30000; onTriggered: monitor.now=Date.now()/1000 }
    Timer { running:monitor.active; repeat:true; interval:(monitor.config.interval||30)*1000; onTriggered: monitor.enqueue(["poll"]) }
    Process {
        id:proc
        stdout: StdioCollector {id:result}
        onExited: code => {
            const op=monitor.current[0], arg=monitor.current[1]
            monitor.current=[]
            try {
                const r=JSON.parse(result.text)
                if (code!==0 || r.error) throw new Error(r && r.message ? r.message : "response")
                if (op !== "claude-link") monitor.failure=""
                if (r.names) monitor.names=r.names
                if (r.providers && op==="get") monitor.catalog=r.providers
                if (op==="claude-link") {
                    monitor.claudeLink=r
                    if (arg!=="status") { monitor.notice=r.linked ? "Claude Code conectado: las sesiones nuevas publicarán sus cuotas." : "Integración con Claude Code retirada; tu configuración anterior está restaurada."; monitor.enqueue(["poll"]) }
                } else if (r.settings) {
                    monitor.config=r.settings
                    if (!monitor.active) {
                        monitor.alerts=[]
                        monitor.snapshotAI={providers:{},sessions:[],history:[]}
                    } else {
                        monitor.now=Date.now()/1000
                        monitor.enqueue(["poll"])
                    }
                } else if ((op==="poll" || op==="refresh" || op==="refresh-antigravity") && monitor.active) {
                    monitor.snapshotAI=r
                    monitor.now=Date.now()/1000
                    monitor.alerts=monitor.alerts.concat(r.alerts || []).slice(-32)
                } else if (r.cleared) monitor.snapshotAI=Object.assign({},monitor.snapshotAI,{history:[]})
            } catch(e) {
                if (op==="claude-link") monitor.notice="No se pudo cambiar la integración con Claude Code: "+(e.message||"error")
                else monitor.failure=op==="set" ? "Ajuste no válido o no guardado." : "Lector local no disponible."
            }
            Qt.callLater(monitor.next)
        }
    }
}
