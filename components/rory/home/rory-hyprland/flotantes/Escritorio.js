.pragma library
// Lógica sin interfaz del buscador y del selector de ventanas (se prueba en tests/tst_flotantes.qml).

const MODOS = [
    {id: "normal", nombre: "Normal", detalle: "Todo como lo tienes configurado", icono: "◇", palabras: "restaurar quitar salir"},
    {id: "juego", nombre: "Juego", detalle: "Sin efectos ni avisos; solo la barra", icono: "◈", palabras: "gaming jugar rendimiento"},
    {id: "estudio", nombre: "Estudio", detalle: "Sin avisos ni visualizador; atenúa lo que no usas", icono: "✎", palabras: "trabajo concentracion enfoque"},
    {id: "cine", nombre: "Cine", detalle: "Oculta barra, reloj y visualizador; oscurece el resto", icono: "▶", palabras: "pelicula video"},
    {id: "noche", nombre: "Noche", detalle: "Colores cálidos y sin avisos", icono: "☾", palabras: "dormir descanso calido"}
]
function modo(id) { return MODOS.find(m => m.id === id) || MODOS[0] }

function llano(t) { return String(t || "").normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase().trim() }

// 0 = no coincide. Cada palabra escrita debe aparecer en el nombre o en las palabras extra.
function puntos(consulta, nombre, extra) {
    const q = llano(consulta), n = llano(nombre), x = llano(extra)
    if (!q) return 0
    if (n === q) return 100
    if (n.startsWith(q)) return 90
    if (n.split(/[\s\-_.]+/).some(p => p.startsWith(q))) return 75
    if (n.includes(q)) return 60
    let total = 0
    for (const p of q.split(/\s+/)) {
        if (n.includes(p)) total += 50
        else if (x.includes(p)) total += 30
        else return 0
    }
    return total / q.split(/\s+/).length
}

// Cuentas con + - * / % ^ y paréntesis. Devuelve null si no es una cuenta. Nunca evalúa código.
function cuenta(texto) {
    const s = String(texto).replace(/^=/, "").replace(/×/g, "*").replace(/÷/g, "/").replace(/,/g, ".").replace(/\s+/g, "")
    if (!/^[\d.+\-*/%^()]+$/.test(s) || !/\d/.test(s) || !/[+\-*/%^]/.test(s.slice(1))) return null
    let i = 0
    function numero() {
        if (s[i] === "-") { i++; return -potencia() }
        if (s[i] === "+") { i++; return potencia() }
        if (s[i] === "(") { i++; const v = suma(); if (s[i++] !== ")") throw 0; return v }
        const m = /^(\d+\.?\d*|\.\d+)/.exec(s.slice(i))
        if (!m) throw 0
        i += m[0].length
        return Number(m[0])
    }
    function potencia() { const b = numero(); if (s[i] !== "^") return b; i++; return Math.pow(b, potencia()) }
    function producto() {
        let v = potencia()
        while (s[i] === "*" || s[i] === "/" || s[i] === "%") { const o = s[i++], b = potencia(); v = o === "*" ? v * b : o === "/" ? v / b : v % b }
        return v
    }
    function suma() {
        let v = producto()
        while (s[i] === "+" || s[i] === "-") { const o = s[i++], b = producto(); v = o === "+" ? v + b : v - b }
        return v
    }
    try {
        const v = suma()
        return i === s.length && isFinite(v) ? String(Number(v.toPrecision(12))) : null
    } catch (e) { return null }
}

// Patrón para fd: las palabras en orden, con cualquier cosa entre medio.
function patron(q) { return String(q).trim().split(/\s+/).map(p => p.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")).join(".*") }

function direccion(t) { const a = String(t && t.address || ""); return a.startsWith("0x") ? a : "0x" + a }

// Más recientes primero: el historial propio y, para lo anterior a él, el de Hyprland.
function ordenar(ventanas, historial) {
    const nota = t => { const i = historial.indexOf(direccion(t)); return i >= 0 ? i : 1000 + ((t.lastIpcObject || {}).focusHistoryID ?? 999) }
    return ventanas.slice().sort((a, b) => nota(a) - nota(b))
}

// Órdenes de Hyprland para ir a una ventana. En el lienzo infinito, si quedó fuera de la
// pantalla, mueve juntas las flotantes de su escritorio para centrarla (como Super+flechas).
function irA(t, todas, pantalla) {
    const id = direccion(t)
    if (!/^0x[0-9a-f]+$/i.test(id)) return []
    const o = t.lastIpcObject || {}, salida = []
    if (o.floating && !o.pinned && o.at && o.size && pantalla) {
        const cx = o.at[0] + o.size[0] / 2, cy = o.at[1] + o.size[1] / 2
        if (cx < pantalla.x || cy < pantalla.y || cx >= pantalla.x + pantalla.width || cy >= pantalla.y + pantalla.height) {
            const dx = Math.round(pantalla.x + pantalla.width / 2 - cx), dy = Math.round(pantalla.y + pantalla.height / 2 - cy)
            for (const v of todas) {
                const w = v.lastIpcObject || {}
                if (!w.floating || w.pinned || !w.at || !w.workspace || w.workspace.id !== o.workspace.id) continue
                salida.push(`hl.dsp.window.move({ window = "address:${direccion(v)}", x = ${w.at[0] + dx}, y = ${w.at[1] + dy}, relative = false })`)
            }
        }
    }
    salida.push(`hl.dsp.focus({ window = "address:${id}" })`)
    return salida
}
