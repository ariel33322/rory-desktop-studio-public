.pragma library
// Apariencia de los estados emocionales que publica Rory Assistant. Solo representa los datos recibidos: no deduce
// emociones por su cuenta.

const LOOK = {
    tranquila:  {icon: "◇", color: "#9aa3b5"},
    alegre:     {icon: "✦", color: "#d9ad55"},
    juguetona:  {icon: "❖", color: "#d77aa3"},
    curiosa:    {icon: "◉", color: "#6fb0c4"},
    aburrida:   {icon: "○", color: "#857c84"},
    impaciente: {icon: "◔", color: "#d4893c"},
    irritada:   {icon: "▲", color: "#d65a3e"},
    enfadada:   {icon: "✸", color: "#e0213f"},
    cansada:    {icon: "☾", color: "#7b7fa6"}
}
const TREND = {aumentando: "↑ aumentando", estable: "→ estable", recuperandose: "↓ recuperándose"}

function look(state) { return LOOK[state] || {icon: "◆", color: "#c9a3ae"} }
function trend(t) { return TREND[t] || "" }

function ago(seconds) {
    if (seconds === null || seconds === undefined || seconds < 0) return ""
    if (seconds < 60) return "ahora"
    if (seconds < 3600) return "hace " + Math.round(seconds / 60) + " min"
    if (seconds < 86400) return "hace " + Math.round(seconds / 3600) + " h"
    const d = Math.round(seconds / 86400)
    return "hace " + d + (d === 1 ? " día" : " días")
}
