.pragma library

// Rory Bar Studio · fase 3 · fuentes de datos de los módulos (lógica pura).
//
// Un módulo (widget) no consulta nada por su cuenta: declara qué fuentes usa
// (BarDataHub las comparte entre todas las barras e instancias) y aquí se
// interpretan sus valores sin ejecutar código:
//   · textos con variables  «CPU — {cpu.usage|0} %», «{clock.now|HH:mm}»;
//   · condiciones simples   {key:"audio.muted", op:"truthy"};
//   · vínculos visuales     valor → opacidad, ángulo, color (rangos, umbrales,
//                           degradados, inversión e histéresis).
// Cada fuente lleva `status`: ok · unavailable (no existe el hardware o el
// servicio) · disconnected (existe pero no está conectado/activo) · suspended
// (dispositivo dormido, p. ej. la GPU dedicada) · waiting (arrancando).
// Un valor 0 es un dato; null significa «sin dato».

const statusNames = {ok:"Disponible", unavailable:"No disponible", disconnected:"Desconectado", suspended:"En reposo", waiting:"Esperando datos"}

// type: number (unit), percent (0–100), bool, text, bytes, rate (B/s), seconds, image, date
const sources = {
    clock: {name:"Reloj y fecha", group:"system", fields:{
        now:{type:"date", label:"Fecha y hora (con formato)"}, time:{type:"text", label:"Hora (HH:mm)"}, date:{type:"text", label:"Fecha corta"},
        weekday:{type:"text", label:"Día de la semana"}, day:{type:"number", label:"Día del mes"}, month:{type:"text", label:"Mes"},
        year:{type:"number", label:"Año"}, hours:{type:"number", label:"Horas"}, minutes:{type:"number", label:"Minutos"}, seconds:{type:"number", label:"Segundos"}}},
    battery: {name:"Batería", group:"system", fields:{
        percent:{type:"percent", label:"Carga"}, charging:{type:"bool", label:"Cargando"}, full:{type:"bool", label:"Carga completa"},
        low:{type:"bool", label:"Batería baja"}, state:{type:"text", label:"Estado de carga"}, time:{type:"text", label:"Tiempo restante"},
        rate:{type:"number", unit:"W", label:"Consumo"}}},
    brightness: {name:"Brillo", group:"system", fields:{percent:{type:"percent", label:"Brillo"}}},
    power: {name:"Perfil energético", group:"system", fields:{profile:{type:"text", label:"Perfil (identificador)"}, name:{type:"text", label:"Perfil"},
        performance:{type:"bool", label:"Rendimiento"}, saver:{type:"bool", label:"Ahorro"}}},
    cpu: {name:"CPU", group:"system", sysmon:["cpu"], fields:{usage:{type:"percent", label:"Uso"}, freq:{type:"number", unit:"MHz", label:"Frecuencia media"},
        temp:{type:"number", unit:"°C", label:"Temperatura"}}},
    gpu: {name:"GPU", group:"system", sysmon:["gpu"], fields:{usage:{type:"percent", label:"Uso"}, temp:{type:"number", unit:"°C", label:"Temperatura"},
        vram:{type:"percent", label:"Memoria de vídeo"}, power:{type:"number", unit:"W", label:"Consumo"}, state:{type:"text", label:"Estado"},
        suspended:{type:"bool", label:"En reposo"}, name:{type:"text", label:"Nombre"}}},
    ram: {name:"Memoria RAM", group:"system", sysmon:["mem"], fields:{usage:{type:"percent", label:"Uso"}, used:{type:"bytes", label:"En uso"},
        total:{type:"bytes", label:"Total"}, swap:{type:"percent", label:"Intercambio (swap)"}}},
    temp: {name:"Temperaturas", group:"system", sysmon:["temps", "gpu"], fields:{cpu:{type:"number", unit:"°C", label:"CPU"},
        gpu:{type:"number", unit:"°C", label:"GPU"}, max:{type:"number", unit:"°C", label:"La más alta"}}},
    disk: {name:"Almacenamiento", group:"system", sysmon:["fs", "disk"], fields:{usage:{type:"percent", label:"Uso de la raíz"},
        used:{type:"bytes", label:"Usado"}, free:{type:"bytes", label:"Libre"}, total:{type:"bytes", label:"Total"},
        read:{type:"rate", label:"Lectura"}, write:{type:"rate", label:"Escritura"}}},
    net: {name:"Actividad de red", group:"connectivity", sysmon:["net"], fields:{down:{type:"rate", label:"Bajada"}, up:{type:"rate", label:"Subida"}}},
    uptime: {name:"Tiempo de actividad", group:"system", sysmon:["system"], fields:{seconds:{type:"seconds", label:"Segundos"}, text:{type:"text", label:"Tiempo de actividad"}}},
    wifi: {name:"Wi-Fi", group:"connectivity", fields:{enabled:{type:"bool", label:"Activado"}, connected:{type:"bool", label:"Conectado"},
        ssid:{type:"text", label:"Nombre de la red"}, signal:{type:"percent", label:"Intensidad de señal"}, level:{type:"number", label:"Nivel de señal (0–4)"}}},
    ethernet: {name:"Ethernet", group:"connectivity", fields:{connected:{type:"bool", label:"Conectado"}, name:{type:"text", label:"Interfaz"}}},
    bluetooth: {name:"Bluetooth", group:"connectivity", fields:{enabled:{type:"bool", label:"Activado"}, connected:{type:"bool", label:"Algún dispositivo conectado"},
        count:{type:"number", label:"Dispositivos conectados"}, devices:{type:"text", label:"Nombres de los dispositivos"}, label:{type:"text", label:"Estado"}}},
    network: {name:"Estado de conexión", group:"connectivity", fields:{connected:{type:"bool", label:"Conectado"}, name:{type:"text", label:"Red"},
        kind:{type:"text", label:"Tipo (wifi, ethernet, none)"}, label:{type:"text", label:"Descripción"}}},
    audio: {name:"Volumen de salida", group:"media", fields:{volume:{type:"percent", label:"Volumen"}, muted:{type:"bool", label:"Silenciado"},
        device:{type:"text", label:"Dispositivo de salida"}, level:{type:"number", label:"Nivel (0–3)"}}},
    mic: {name:"Micrófono", group:"media", fields:{volume:{type:"percent", label:"Volumen"}, muted:{type:"bool", label:"Silenciado"},
        device:{type:"text", label:"Dispositivo de entrada"}}},
    eq: {name:"Ecualizador", group:"media", fields:{available:{type:"bool", label:"EasyEffects instalado"}}},
    media: {name:"Reproducción multimedia", group:"media", fields:{present:{type:"bool", label:"Hay un reproductor"}, playing:{type:"bool", label:"Reproduciendo"},
        title:{type:"text", label:"Canción"}, artist:{type:"text", label:"Artista"}, album:{type:"text", label:"Álbum"}, art:{type:"image", label:"Portada"},
        position:{type:"seconds", label:"Tiempo transcurrido"}, length:{type:"seconds", label:"Duración"}, progress:{type:"percent", label:"Progreso"},
        positionText:{type:"text", label:"Transcurrido (m:ss)"}, lengthText:{type:"text", label:"Duración (m:ss)"}, player:{type:"text", label:"Reproductor"},
        state:{type:"text", label:"Estado (playing, paused, stopped)"}, canPlay:{type:"bool", label:"Admite reproducir/pausar"},
        canNext:{type:"bool", label:"Admite siguiente"}, canPrev:{type:"bool", label:"Admite anterior"}, canSeek:{type:"bool", label:"Admite avanzar"}}},
    audioviz: {name:"Audio en vivo (visualizador)", group:"media", fields:{level:{type:"percent", label:"Nivel"}, active:{type:"bool", label:"Captura activa"}}},
    workspace: {name:"Espacios de trabajo", group:"desktop", fields:{active:{type:"number", label:"Espacio activo (número)"}, name:{type:"text", label:"Nombre del activo"},
        count:{type:"number", label:"Espacios existentes"}, occupied:{type:"number", label:"Espacios con ventanas"}}},
    window: {name:"Ventana activa", group:"desktop", fields:{present:{type:"bool", label:"Hay ventana activa"}, title:{type:"text", label:"Título"},
        app:{type:"text", label:"Aplicación"}, icon:{type:"image", label:"Icono"}}},
    notifications: {name:"Notificaciones", group:"rory", fields:{count:{type:"number", label:"Cantidad"}, pending:{type:"bool", label:"Hay pendientes"},
        quiet:{type:"bool", label:"No molestar"}}},
    updates: {name:"Actualizaciones (Rory Update Center)", group:"system", fields:{state:{type:"text", label:"Estado (updated, available, checking, downloading, installing, error, reboot)"},
        label:{type:"text", label:"Estado en texto"}, count:{type:"number", label:"Actualizaciones disponibles"}, available:{type:"bool", label:"Hay actualizaciones"},
        busy:{type:"bool", label:"Comprobando o actualizando"}, reboot:{type:"bool", label:"Reinicio recomendado"}, error:{type:"bool", label:"Error"},
        progress:{type:"percent", label:"Progreso de la actualización"}, phase:{type:"text", label:"Fase de la actualización"}, size:{type:"bytes", label:"Tamaño de la descarga"},
        checked:{type:"date", label:"Última comprobación"}}},
    rory: {name:"Rory", group:"rory", fields:{available:{type:"bool", label:"Rory en marcha"}, emotion:{type:"text", label:"Emoción (identificador)"},
        emotionLabel:{type:"text", label:"Estado emocional"}, intensity:{type:"percent", label:"Intensidad de la emoción"},
        unread:{type:"number", label:"Mensajes sin leer"}, pending:{type:"bool", label:"Tiene mensajes pendientes"}, wantsTalk:{type:"bool", label:"Quiere hablar"}}}
}
const aiFields = {count:{type:"number",label:"Sesiones activas"},label:{type:"text",label:"Estado"},busy:{type:"bool",label:"Trabajando"}}
sources.aimonitor={name:"Monitoreo de IA",group:"system",fields:aiFields}
for (const p of ["claude","codex"]) {
    const fields=Object.assign({},aiFields)
    const labels={session:"Cuota de 5 horas (última lectura)",week:"Cuota semanal (última lectura)",stale:"Lectura desactualizada",conn:"Conexión (ok, error, idle…)",plan:"Plan",lastOk:"Última lectura correcta",state:"Estado interno",pulse:"Pulso",project:"Proyecto",model:"Modelo",tokens:"Tokens",cached:"Caché leída",cost:"Coste estimado USD",context:"Contexto (aprox. en Codex)",progress:"Pasos completados",used:"Sesión usada",left:"Sesión restante",weekly:"Semana usada",weekLeft:"Semana restante",timer:"Cuenta atrás de sesión",weekTimer:"Cuenta atrás semanal",reset:"Reinicio de sesión",weekReset:"Reinicio semanal"}
    for (const k of Object.keys(labels)) fields[k]={type:["used","weekly","context","left","weekLeft","progress","session","week"].includes(k)?"percent":["tokens","cached","cost"].includes(k)?"number":["pulse","stale"].includes(k)?"bool":"text",label:labels[k]}
    sources[p]={name:p==="claude"?"Claude Code":"OpenAI Codex",group:"system",fields:fields}
}
// Fase 5: campos de cada elemento de una lista dinámica (plantillas de filas y
// tarjetas). Solo existen dentro de una plantilla: {item.name}, {item.signal}…
sources.item = {name:"Elemento de la lista", group:"lists", hidden:true, fields:{
    name:{type:"text", label:"Nombre"}, detail:{type:"text", label:"Detalle"}, icon:{type:"image", label:"Icono"}, image:{type:"image", label:"Imagen"},
    active:{type:"bool", label:"Activo / seleccionado"}, connected:{type:"bool", label:"Conectado"}, known:{type:"bool", label:"Conocido (guardado)"},
    secure:{type:"bool", label:"Protegido"}, signal:{type:"percent", label:"Señal"}, level:{type:"number", label:"Nivel (0–4)"},
    volume:{type:"percent", label:"Volumen"}, muted:{type:"bool", label:"Silenciado"}, battery:{type:"percent", label:"Batería"},
    playing:{type:"bool", label:"Reproduciendo"}, title:{type:"text", label:"Título"}, artist:{type:"text", label:"Artista"},
    app:{type:"text", label:"Aplicación"}, summary:{type:"text", label:"Resumen"}, body:{type:"text", label:"Contenido"}, time:{type:"text", label:"Hora"},
    urgent:{type:"bool", label:"Urgente"}, workspace:{type:"number", label:"Espacio de trabajo"}, number:{type:"number", label:"Número"},
    count:{type:"number", label:"Cantidad"}, category:{type:"text", label:"Categoría"}, pending:{type:"bool", label:"Operación en curso"},
    error:{type:"text", label:"Error"}, action0:{type:"text", label:"Acción 1"}, action1:{type:"text", label:"Acción 2"}, action2:{type:"text", label:"Acción 3"},
    index:{type:"number", label:"Posición"}}}
// Listas dinámicas: de dónde salen sus elementos y qué hace «activar» cada uno.
const lists = {
    aisessions:{name:"Sesiones de IA", group:"system", activate:"Abrir Rory AI Monitor", secondary:"", sort:["name","app","category"]},
    wifi:{name:"Redes Wi-Fi", group:"connectivity", activate:"Conectar (redes guardadas o abiertas)", secondary:"Desconectar", sort:["signal", "name", "active"]},
    bluetooth:{name:"Dispositivos Bluetooth (emparejados)", group:"connectivity", activate:"Conectar o desconectar", secondary:"Desconectar", sort:["name", "active"]},
    outputs:{name:"Salidas de audio", group:"media", activate:"Usar esta salida", secondary:"Silenciar", sort:["name", "active"]},
    inputs:{name:"Entradas de audio", group:"media", activate:"Usar esta entrada", secondary:"Silenciar", sort:["name", "active"]},
    streams:{name:"Volumen por aplicación", group:"media", activate:"Silenciar o activar", secondary:"Silenciar o activar", sort:["name"]},
    players:{name:"Reproductores multimedia", group:"media", activate:"Elegir este reproductor", secondary:"Reproducir o pausar", sort:["name", "active"]},
    eqpresets:{name:"Perfiles del ecualizador (EasyEffects)", group:"media", activate:"Cargar el perfil", secondary:"", sort:["name"]},
    profiles:{name:"Perfiles energéticos", group:"system", activate:"Usar este perfil", secondary:"", sort:["default"]},
    apps:{name:"Aplicaciones instaladas", group:"desktop", activate:"Abrir", secondary:"", sort:["name", "category"]},
    windows:{name:"Ventanas abiertas", group:"desktop", activate:"Enfocar", secondary:"", sort:["workspace", "name"]},
    workspaces:{name:"Espacios de trabajo", group:"desktop", activate:"Ir al espacio", secondary:"", sort:["number"]},
    notifications:{name:"Notificaciones", group:"rory", activate:"Acción predeterminada", secondary:"Descartar", sort:["time", "app"]},
    tray:{name:"Bandeja del sistema", group:"desktop", activate:"Activar", secondary:"Menú del elemento", sort:["default"]},
    updates:{name:"Actualizaciones pendientes", group:"system", activate:"Abrir el centro de actualizaciones", secondary:"", sort:["name", "category"]}
}
const listIds = Object.keys(lists)
// Propiedades que un control puede cambiar (vocabulario cerrado: nunca código).
// kind: number (0–100), bool, choice (de una lista), seek (porcentaje), page, text
const setters = {
    "audio.volume":{kind:"number", name:"Volumen de salida", value:"audio.volume"},
    "audio.muted":{kind:"bool", name:"Silenciar la salida", value:"audio.muted"},
    "mic.volume":{kind:"number", name:"Volumen del micrófono", value:"mic.volume"},
    "mic.muted":{kind:"bool", name:"Silenciar el micrófono", value:"mic.muted"},
    "brightness.percent":{kind:"number", name:"Brillo", value:"brightness.percent", min:1},
    "wifi.enabled":{kind:"bool", name:"Activar el Wi-Fi", value:"wifi.enabled"},
    "bluetooth.enabled":{kind:"bool", name:"Activar el Bluetooth", value:"bluetooth.enabled"},
    "power.profile":{kind:"choice", name:"Perfil energético", value:"power.profile", list:"profiles"},
    "media.playing":{kind:"bool", name:"Reproducir o pausar", value:"media.playing"},
    "media.progress":{kind:"seek", name:"Posición de la canción", value:"media.progress"},
    "audio.device":{kind:"choice", name:"Salida de audio", value:"audio.device", list:"outputs"},
    "mic.device":{kind:"choice", name:"Entrada de audio", value:"mic.device", list:"inputs"},
    "media.player":{kind:"choice", name:"Reproductor activo", value:"media.player", list:"players"},
    "eq.preset":{kind:"choice", name:"Perfil del ecualizador", value:"", list:"eqpresets"},
    "menu.page":{kind:"page", name:"Página del menú", value:""},
    "menu.search":{kind:"text", name:"Búsqueda de las listas del menú", value:""},
    "item.volume":{kind:"number", name:"Volumen del elemento (lista)", value:"item.volume"},
    "item.muted":{kind:"bool", name:"Silencio del elemento (lista)", value:"item.muted"},
    "item.connected":{kind:"bool", name:"Conexión del elemento (lista)", value:"item.connected"}
}
const setterIds = Object.keys(setters)
const groups = [{id:"system", name:"Sistema"}, {id:"connectivity", name:"Conectividad"}, {id:"media", name:"Audio y multimedia"},
                {id:"desktop", name:"Escritorio y aplicaciones"}, {id:"rory", name:"Notificaciones y Rory"}]
const sourceIds = Object.keys(sources)

function fieldOf(key) {
    const p = String(key || "").split(".")
    const s = sources[p[0]]
    return s && p.length === 2 ? s.fields[p[1]] || null : null
}
function isKey(key) { return !!fieldOf(key) }
function keyLabel(key) { const f = fieldOf(key); return f ? sources[key.split(".")[0]].name + " · " + f.label : key }
function numericKey(key) { const f = fieldOf(key); return !!f && ["number", "percent", "bytes", "rate", "seconds"].indexOf(f.type) >= 0 }
// Todas las claves (para los selectores), opcionalmente solo numéricas.
function keys(numericOnly, withItem) {
    const out = []
    for (const s of sourceIds) { if (sources[s].hidden && !withItem) continue; for (const f in sources[s].fields) { const k = s + "." + f; if (!numericOnly || numericKey(k)) out.push(k) } }
    return out
}
// Rango natural de una clave numérica (para indicadores).
function rangeOf(key) {
    const f = fieldOf(key)
    if (!f) return [0, 100]
    if (f.type === "percent") return [0, 100]
    if (f.unit === "°C") return [20, 100]
    if (key === "wifi.level") return [0, 4]
    if (key === "audio.level") return [0, 3]
    if (f.type === "rate") return [0, 10 * 1024 * 1024]
    return [0, 100]
}

// ---------------------------------------------------------------- lectura
// data = {fuente: objeto de BarDataHub}; devuelve {value, status}.
function read(data, key) {
    const p = String(key || "").split(".")
    const s = data ? data[p[0]] : null
    if (!s) return {value:null, status:"waiting"}
    const st = s.status || "ok"
    const v = s[p[1]]
    return {value:v === undefined ? null : v, status:st}
}
function value(data, key) { return read(data, key).value }

// ---------------------------------------------------------------- formato
const months = ["enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto", "septiembre", "octubre", "noviembre", "diciembre"]
const days = ["domingo", "lunes", "martes", "miércoles", "jueves", "viernes", "sábado"]
function pad(n, w) { let s = String(Math.abs(Math.trunc(n))); while (s.length < w) s = "0" + s; return (n < 0 ? "-" : "") + s }
// Formato de fecha propio (no depende de la configuración regional): HH H hh h mm m ss s AP ap dddd ddd dd d MMMM MMM MM M yyyy yy
function formatDate(d, fmt) {
    if (!(d instanceof Date) || isNaN(d.getTime())) return ""
    const h = d.getHours(), h12 = h % 12 || 12
    const map = {HH:pad(h, 2), H:String(h), hh:pad(h12, 2), h:String(h12), mm:pad(d.getMinutes(), 2), m:String(d.getMinutes()),
        ss:pad(d.getSeconds(), 2), s:String(d.getSeconds()), AP:h < 12 ? "AM" : "PM", ap:h < 12 ? "am" : "pm",
        dddd:days[d.getDay()], ddd:days[d.getDay()].slice(0, 3), dd:pad(d.getDate(), 2), d:String(d.getDate()),
        MMMM:months[d.getMonth()], MMM:months[d.getMonth()].slice(0, 3), MM:pad(d.getMonth() + 1, 2), M:String(d.getMonth() + 1),
        yyyy:String(d.getFullYear()), yy:pad(d.getFullYear() % 100, 2)}
    return String(fmt).replace(/'([^']*)'|HH|H|hh|h|mm|m|ss|s|AP|ap|dddd|ddd|dd|d|MMMM|MMM|MM|M|yyyy|yy/g, (t, lit) => lit !== undefined ? lit : map[t])
}
function usesSeconds(text) { return /\{clock\.seconds[^}]*\}|\{clock\.now\|[^}]*s/.test(String(text || "")) }
function bytes(v, perSecond) {
    if (v === null || v === undefined || !Number.isFinite(v)) return null
    const units = ["B", "KiB", "MiB", "GiB", "TiB"]
    let x = Math.abs(v), i = 0
    while (x >= 1024 && i < units.length - 1) { x /= 1024; i++ }
    return (x >= 100 || i === 0 ? Math.round(x) : x.toFixed(1)) + " " + units[i] + (perSecond ? "/s" : "")
}
function clockText(seconds) {
    if (seconds === null || !Number.isFinite(seconds) || seconds < 0) return null
    const s = Math.floor(seconds), h = Math.floor(s / 3600), m = Math.floor(s % 3600 / 60)
    return (h ? h + ":" + pad(m, 2) : String(m)) + ":" + pad(s % 60, 2)
}
function durationText(seconds) {
    if (seconds === null || !Number.isFinite(seconds) || seconds < 0) return null
    const d = Math.floor(seconds / 86400), h = Math.floor(seconds % 86400 / 3600), m = Math.floor(seconds % 3600 / 60)
    return (d ? d + " d " : "") + (d || h ? h + " h " : "") + m + " min"
}
const caseModes = ["none", "upper", "lower", "title"]
function applyCase(s, mode) {
    if (mode === "upper") return s.toUpperCase()
    if (mode === "lower") return s.toLowerCase()
    if (mode === "title") return s.replace(/(^|\s)(\S)/g, (m, a, b) => a + b.toUpperCase())
    return s
}
// Un valor con sus opciones «|…»: 0–3 (decimales), pad2/pad3, bytes, upper,
// lower, title, unit, yes/no=Sí|No, maxN; las demás se toman como formato de fecha.
function formatValue(key, v, opts) {
    const f = fieldOf(key) || {type:"text"}
    if (v === null || v === undefined || (typeof v === "number" && !Number.isFinite(v))) return null
    let out = null, unit = false, kase = "none", max = 0, yes = null
    let decimals = f.type === "number" && (f.unit === "W") ? 1 : 0, padTo = 0, asBytes = f.type === "bytes" || f.type === "rate", dateFmt = ""
    for (const o of opts) {
        if (/^[0-3]$/.test(o)) decimals = Number(o)
        else if (/^pad[1-6]$/.test(o)) padTo = Number(o.slice(3))
        else if (o === "bytes") asBytes = true
        else if (o === "raw") asBytes = false
        else if (o === "unit") unit = true
        else if (caseModes.indexOf(o) > 0) kase = o
        else if (/^max\d{1,3}$/.test(o)) max = Number(o.slice(3))
        else if (/^[^=]{0,40}=[^=]{0,40}$/.test(o) && f.type === "bool") yes = o.split("=")
        else if (f.type === "date") dateFmt = o
    }
    if (f.type === "date") out = formatDate(v instanceof Date ? v : new Date(v), dateFmt || "HH:mm")
    else if (f.type === "bool" || typeof v === "boolean") out = yes ? (v ? yes[0] : yes[1]) : (v ? "Sí" : "No")
    else if (typeof v === "number") {
        if (asBytes) out = bytes(v, f.type === "rate")
        else if (f.type === "seconds" && opts.indexOf("raw") < 0 && opts.indexOf("0") < 0) out = key === "uptime.seconds" ? durationText(v) : clockText(v)
        else {
            out = padTo ? pad(Math.round(v), padTo) : decimals > 0 ? v.toFixed(decimals) : String(Math.round(v))
            if (decimals > 0) out = out.replace(".", ",")
            if (unit && f.unit) out += " " + f.unit
            if (unit && f.type === "percent") out += " %"
        }
    } else out = String(v)
    out = applyCase(out, kase)
    if (max > 0 && out.length > max) out = out.slice(0, Math.max(1, max - 1)) + "…"
    return out
}
// Variables de un texto: [{key, opts}] (sin duplicados).
const varPattern = /\{([a-z]+\.[a-zA-Z][a-zA-Z0-9]*)((?:\|[^|{}]{0,40}){0,6})\}/g
function variables(text) {
    const out = [], seen = {}
    String(text || "").replace(varPattern, (m, key, rest) => { if (isKey(key) && !seen[key]) { seen[key] = true; out.push(key) } return m })
    return out
}
// Texto final. opts: {fallback, maxLength, ellipsis, case}. Si falta algún dato y
// hay texto alternativo, se usa ese; si no, la variable muestra «—».
// Si faltan TODOS los datos se usa el texto alternativo (o «—» en su lugar);
// si solo falta alguno, se omite junto con su separador («Canción — Artista»
// sin artista queda «Canción»).
function format(text, data, opts) {
    opts = opts || {}
    let total = 0, found = 0
    const gap = "\u0000"
    let out = String(text || "").replace(varPattern, (m, key, rest) => {
        if (!isKey(key)) return m
        total++
        const r = read(data, key)
        const s = r.status === "ok" ? formatValue(key, r.value, rest ? rest.slice(1).split("|") : []) : null
        if (s === null || s === "") return gap
        found++
        return s
    })
    if (total > 0 && found === 0) out = opts.fallback ? opts.fallback : out.split(gap).join("—")
    else if (found < total) {
        const sep = "\\s*[—–·|,/-]\\s*"
        out = out.replace(new RegExp(sep + gap, "g"), "").replace(new RegExp(gap + sep, "g"), "").split(gap).join("").trim()
    }
    out = out.replace(/\\n/g, "\n")
    out = applyCase(out, opts.case || "none")
    const max = opts.maxLength || 0
    if (max > 0 && out.length > max) out = opts.ellipsis === false ? out.slice(0, max) : out.slice(0, Math.max(1, max - 1)) + "…"
    return out
}

// ---------------------------------------------------------------- condiciones
const ops = ["truthy", "falsy", "eq", "ne", "gt", "ge", "lt", "le", "available", "unavailable"]
const opNames = {truthy:"es verdadero / tiene valor", falsy:"es falso / vacío", eq:"es igual a", ne:"es distinto de", gt:"es mayor que",
    ge:"es mayor o igual que", lt:"es menor que", le:"es menor o igual que", available:"tiene datos", unavailable:"no tiene datos"}
function test(cond, data) {
    if (!cond || !cond.key) return true
    const r = read(data, cond.key)
    const ok = r.status === "ok" && r.value !== null
    if (cond.op === "available") return ok
    if (cond.op === "unavailable") return !ok
    if (!ok) return false
    const v = r.value
    const n = Number(cond.value)
    switch (cond.op) {
    case "truthy": return !!v && v !== "0"
    case "falsy": return !v
    case "eq": return typeof v === "number" ? v === n : String(v) === String(cond.value)
    case "ne": return typeof v === "number" ? v !== n : String(v) !== String(cond.value)
    case "gt": return Number(v) > n
    case "ge": return Number(v) >= n
    case "lt": return Number(v) < n
    case "le": return Number(v) <= n
    default: return true
    }
}

// ---------------------------------------------------------------- vínculos
function clamp(v, lo, hi) { return Math.max(lo, Math.min(hi, v)) }
// Posición 0–1 de un valor en [min, max] (invertida si se pide).
function ratio(v, min, max, invert) {
    if (v === null || !Number.isFinite(v)) return null
    const r = max === min ? 0 : clamp((v - min) / (max - min), 0, 1)
    return invert ? 1 - r : r
}
function hexRgb(h) { return [parseInt(h.slice(1, 3), 16), parseInt(h.slice(3, 5), 16), parseInt(h.slice(5, 7), 16)] }
function mix(a, b, t) {
    if (!/^#[0-9a-f]{6}$/i.test(a) || !/^#[0-9a-f]{6}$/i.test(b)) return t < .5 ? a : b
    const x = hexRgb(a), y = hexRgb(b)
    return "#" + [0, 1, 2].map(i => Math.round(x[i] + (y[i] - x[i]) * t).toString(16).padStart(2, "0")).join("")
}
// Umbral activo con histéresis: el índice solo cambia cuando el valor cruza el
// límite más allá de `hyst` (evita parpadeos en un valor que oscila).
// stops = [{at, value}] en orden; devuelve -1 por debajo del primero.
function thresholdIndex(stops, v, prev, hyst) {
    if (v === null || !Number.isFinite(v)) return -1
    let idx = -1
    for (let i = 0; i < stops.length; i++) if (v >= stops[i].at) idx = i
    if (hyst > 0 && prev !== undefined && prev !== null && prev !== idx && prev >= -1 && prev < stops.length) {
        if (idx > prev && v < stops[idx].at + hyst) idx = prev               // subiendo: aún no supera el margen
        else if (idx < prev && prev >= 0 && v > stops[prev].at - hyst) idx = prev   // bajando: aún dentro del margen
    }
    return idx
}
// Color en un degradado de paradas [{at, color}] (at en unidades del valor).
function gradientColor(stops, v) {
    if (!stops.length) return null
    if (v === null || !Number.isFinite(v)) return null
    if (v <= stops[0].at) return stops[0].color
    for (let i = 1; i < stops.length; i++) if (v <= stops[i].at) {
        const a = stops[i - 1], b = stops[i]
        return mix(a.color, b.color, b.at === a.at ? 1 : (v - a.at) / (b.at - a.at))
    }
    return stops[stops.length - 1].color
}
// Destinos que se pueden vincular a un dato y su tipo.
const bindTargets = {opacity:"number", rotation:"number", scaleX:"number", scaleY:"number", x:"number", y:"number", width:"number", height:"number",
    "appearance.opacity":"number", "appearance.fill.color":"color", "appearance.stroke.color":"color", "appearance.stroke.width":"number",
    "appearance.effects.glow.opacity":"number", "appearance.effects.neon.opacity":"number", "icon.color":"color", "meter.color":"color",
    "image.resource":"resource", "text.size":"number"}
const bindTargetNames = {opacity:"Opacidad", rotation:"Rotación", scaleX:"Escala horizontal", scaleY:"Escala vertical", x:"Posición X", y:"Posición Y",
    width:"Ancho", height:"Alto", "appearance.opacity":"Opacidad del dibujo", "appearance.fill.color":"Color de relleno / texto",
    "appearance.stroke.color":"Color del contorno", "appearance.stroke.width":"Grosor del contorno", "appearance.effects.glow.opacity":"Intensidad del resplandor",
    "appearance.effects.neon.opacity":"Intensidad del neón", "icon.color":"Color del icono", "meter.color":"Color del indicador",
    "image.resource":"Imagen", "text.size":"Tamaño del texto"}
const bindModes = ["range", "thresholds", "gradient"]
const bindModeNames = {range:"Rango (proporcional)", thresholds:"Umbrales (por tramos)", gradient:"Degradado de colores"}
// Valor de un vínculo. b = {target, key, mode, min, max, from, to, invert, stops:[{at, value}], hysteresis}
// memo = {index} guarda el tramo anterior (histéresis). Devuelve undefined si no aplica.
function bindValue(b, data, memo) {
    const r = read(data, b.key)
    if (r.status !== "ok" || r.value === null) return undefined
    let v = typeof r.value === "boolean" ? (r.value ? 1 : 0) : Number(r.value)
    if (!Number.isFinite(v)) return undefined
    const type = bindTargets[b.target]
    if (b.mode === "thresholds") {
        const i = thresholdIndex(b.stops, v, memo ? memo.index : undefined, b.hysteresis || 0)
        if (memo) memo.index = i
        return i < 0 ? undefined : b.stops[i].value
    }
    if (b.invert) v = b.max - (v - b.min)
    if (b.mode === "gradient" && type === "color") {
        return gradientColor(b.stops.map(s => ({at:s.at, color:s.value})), v)
    }
    const t = ratio(v, b.min, b.max, false)
    if (type === "color") return mix(String(b.from), String(b.to), t)
    if (type === "number") return Number(b.from) + (Number(b.to) - Number(b.from)) * t
    return undefined
}

// ---------------------------------------------------------------- fuentes que usa un módulo
// (variables de textos, condiciones, vínculos, indicadores, iconos automáticos y acciones)
function sourceOf(key) { const s = String(key || "").split(".")[0]; return sources[s] ? s : "" }
// Categorías del recolector del monitor de rendimiento que necesitan unas fuentes.
function sysmonNeeds(list) {
    const out = []
    for (const s of list) for (const c of (sources[s] && sources[s].sysmon) || []) if (out.indexOf(c) < 0) out.push(c)
    return out
}

// ---------------------------------------------------------------- datos de ejemplo
// Para las vistas previas de la biblioteca (sin consultar nada del sistema).
function sample() {
    const now = new Date()
    const spec = []
    for (let i = 0; i < 24; i++) spec.push(220 + 180 * Math.sin(i * .7) + 90 * Math.cos(i * 1.9))
    return {
        clock:{status:"ok", now:now, time:formatDate(now, "HH:mm"), date:formatDate(now, "dd/MM/yyyy"), weekday:formatDate(now, "dddd"), day:now.getDate(), month:formatDate(now, "MMMM"), year:now.getFullYear(), hours:now.getHours(), minutes:now.getMinutes(), seconds:now.getSeconds()},
        battery:{status:"ok", percent:76, charging:false, full:false, low:false, state:"En batería", time:"3 h 12 min", rate:8.4},
        brightness:{status:"ok", percent:60}, power:{status:"ok", profile:"balanced", name:"Equilibrado", performance:false, saver:false},
        claude:{status:"ok", state:"idle", conn:"ok", stale:false, session:38, week:64, used:38, weekly:64, label:"Conectado", count:1, busy:false, pulse:false},
        codex:{status:"ok", state:"idle", conn:"ok", stale:false, session:45, week:7, used:45, weekly:7, label:"Conectado", count:0, busy:false, pulse:false},
        cpu:{status:"ok", usage:24, freq:2400, temp:52}, gpu:{status:"suspended", state:"En reposo", suspended:true, name:"GPU"},
        ram:{status:"ok", usage:48, used:7.6e9, total:16e9, swap:0}, temp:{status:"ok", cpu:52, gpu:null, max:55},
        disk:{status:"ok", usage:61, used:300e9, free:190e9, total:490e9, read:0, write:12000}, net:{status:"ok", down:1.2e6, up:84000},
        uptime:{status:"ok", seconds:18500, text:durationText(18500)},
        wifi:{status:"ok", enabled:true, connected:true, ssid:"Mi red", signal:72, level:3}, ethernet:{status:"disconnected", connected:false, name:"enp3s0"},
        bluetooth:{status:"ok", enabled:true, connected:true, count:1, devices:"Auriculares", label:"Auriculares"},
        network:{status:"ok", connected:true, name:"Mi red", kind:"wifi", label:"Mi red"},
        audio:{status:"ok", volume:65, muted:false, device:"Altavoces", level:2}, mic:{status:"ok", volume:80, muted:false, device:"Micrófono interno"},
        eq:{status:"ok", available:true},
        media:{status:"ok", present:true, playing:true, title:"Canción", artist:"Artista", album:"Álbum", art:null, position:84, length:212, progress:40,
            positionText:"1:24", lengthText:"3:32", player:"Reproductor", state:"playing", canPlay:true, canNext:true, canPrev:true, canSeek:true},
        audioviz:{status:"ok", active:true, level:40}, workspace:{status:"ok", active:3, name:"3", count:4, occupied:3},
        window:{status:"ok", present:true, title:"Documento — Editor", app:"Editor", icon:null},
        notifications:{status:"ok", count:2, pending:true, quiet:false},
        updates:{status:"ok", state:"available", label:"3 actualizaciones disponibles", count:3, available:true, busy:false, reboot:false, error:false, progress:null, phase:"", size:182e6, checked:now},
        rory:{status:"ok", available:true, emotion:"alegre", emotionLabel:"Alegre", intensity:60, unread:1, pending:true, wantsTalk:false},
        spectrum:spec,
        item:{status:"ok", name:"Elemento", detail:"Detalle", active:true, connected:true, known:true, secure:true, signal:72, level:3, volume:60, muted:false,
            battery:80, playing:true, title:"Canción", artist:"Artista", app:"Aplicación", summary:"Aviso", body:"Contenido de la notificación", time:"12:30",
            urgent:false, workspace:1, number:1, count:1, category:"Utilidades", pending:false, error:null, action0:"Abrir", action1:null, action2:null, index:0}
    }
}

// ---------------------------------------------------------------- listas de ejemplo (fase 5)
// Vistas previas del editor y modo de prueba con servicios simulados: nunca se
// consulta ni se cambia nada del sistema.
function sampleList(id) {
    const it = (o, i) => Object.assign({status:"ok", id:id + "-" + i, index:i, active:false, pending:false, error:null}, o)
    switch (id) {
    case "wifi": return [it({name:"Mi red", signal:82, level:4, connected:true, known:true, secure:true, active:true}, 0), it({name:"Oficina", signal:61, level:3, known:true, secure:true}, 1),
        it({name:"Café", signal:40, level:2, secure:false}, 2), it({name:"Vecinos 5G", signal:22, level:1, secure:true}, 3)]
    case "bluetooth": return [it({name:"Auriculares", connected:true, active:true, battery:76, detail:"Conectado · 76 %"}, 0), it({name:"Teclado", connected:false, detail:"Emparejado"}, 1),
        it({name:"Altavoz", connected:false, detail:"Emparejado"}, 2)]
    case "outputs": return [it({name:"Altavoces internos", active:true, volume:62}, 0), it({name:"Auriculares Bluetooth", volume:40}, 1), it({name:"HDMI", volume:100}, 2)]
    case "inputs": return [it({name:"Micrófono interno", active:true, volume:80}, 0), it({name:"Micrófono de los auriculares", volume:70}, 1)]
    case "streams": return [it({name:"Navegador", app:"Navegador", volume:70}, 0), it({name:"Reproductor", app:"Reproductor", volume:45}, 1), it({name:"Juego", app:"Juego", volume:90, muted:true}, 2)]
    case "players": return [it({name:"Reproductor", title:"Canción", artist:"Artista", playing:true, active:true}, 0), it({name:"Navegador", title:"Vídeo", playing:false}, 1)]
    case "eqpresets": return [it({name:"Plano", active:true}, 0), it({name:"Graves", active:false}, 1), it({name:"Voz", active:false}, 2)]
    case "profiles": return [it({name:"Ahorro", detail:"power-saver"}, 0), it({name:"Equilibrado", detail:"balanced", active:true}, 1), it({name:"Rendimiento", detail:"performance"}, 2)]
    case "apps": return ["Archivos", "Navegador", "Terminal", "Editor de texto", "Música", "Ajustes", "Calculadora", "Imágenes", "Correo"].map((n, i) => it({name:n, category:["Sistema", "Internet", "Sistema", "Utilidades", "Multimedia", "Sistema", "Utilidades", "Gráficos", "Internet"][i], detail:""}, i))
    case "windows": return [it({name:"Documento — Editor", app:"Editor", workspace:1, active:true}, 0), it({name:"Página — Navegador", app:"Navegador", workspace:1}, 1), it({name:"Terminal", app:"Terminal", workspace:2}, 2)]
    case "workspaces": return [1, 2, 3, 4].map(n => it({name:String(n), number:n, active:n === 1, count:n < 3 ? 2 : 0}, n - 1))
    case "notifications": return [it({app:"Correo", name:"Correo", summary:"Mensaje nuevo", body:"Tienes un mensaje nuevo en la bandeja de entrada.", time:"12:30", action0:"Abrir", action1:"Archivar"}, 0),
        it({app:"Rory", name:"Rory", summary:"Rory", body:"¿Quieres que repasemos la agenda?", time:"12:10", action0:"Responder"}, 1),
        it({app:"Sistema", name:"Sistema", summary:"Batería baja", body:"Queda un 15 % de batería.", time:"11:55", urgent:true}, 2)]
    case "tray": return [it({name:"Aplicación"}, 0)]
    case "updates": return [it({name:"linux612", detail:"6.12.60-1 → 6.12.61-1", category:"Sistema base", app:"core"}, 0), it({name:"firefox", detail:"146.0-1 → 146.0.1-1", category:"Aplicaciones", app:"extra"}, 1),
        it({name:"mesa", detail:"25.3.1-1 → 25.3.2-1", category:"Escritorio", app:"extra"}, 2)]
    default: return []
    }
}
