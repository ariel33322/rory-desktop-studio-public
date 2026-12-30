pragma Singleton
import QtQuick
QtObject {
    property string acentoId: "carmesi"
    property bool animaciones: true
    property bool fahrenheit: false
    property bool compacto: false
    // Gótico carmesí: la paleta «Crimson» del escritorio (~/rory-hyprland/StudioStyle.js). Rosa y Sakura conservan la suya.
    readonly property bool gotico: acentoId === "carmesi"
    readonly property color fondo: gotico ? "#0C090D" : "#120B14"
    readonly property color fondoAlto: gotico ? "#1A0B12" : fondo
    readonly property color lateral: gotico ? "#170F13" : "#160D17"
    readonly property color superficie: gotico ? "#211820" : "#1B0F19"
    readonly property color elevada: gotico ? "#2A1D26" : "#25101E"
    readonly property color sobrevolar: gotico ? "#34212A" : "#331A2A"
    readonly property color elegida: gotico ? "#421725" : "#3A1A2B"
    readonly property color campo: gotico ? "#170F13" : fondo
    // Marco doble de los paneles del escritorio: borde vivo fuera, apagado dentro. Los controles llevan el suyo.
    readonly property color marco: gotico ? "#A91836" : "#46263A"
    readonly property color borde: gotico ? "#812237" : "#46263A"
    readonly property color bordeInterior: gotico ? "#652032" : "transparent"
    readonly property color bordeControl: gotico ? "#6B2A3A" : borde
    readonly property color rejilla: gotico ? "#3A2730" : "#33202D"
    readonly property color texto: gotico ? "#F4E8EB" : "#F9E6EE"
    readonly property color titulo: gotico ? "#FFF2F4" : texto
    readonly property color secundario: gotico ? "#C2ABB3" : "#CBA5B7"
    readonly property color tenue: gotico ? "#A9949C" : "#A5808F"
    readonly property color acento: gotico ? "#B1162E" : acentoId === "sakura" ? "#FF9DC3" : "#FF5B9A"
    // El carmesí del acento es demasiado oscuro para iconos y letras: ahí va el rosado de los iconos del escritorio
    readonly property color realce: gotico ? "#E290A4" : acento
    readonly property int radio: gotico ? 9 : 4
    readonly property int radioTarjeta: 14
    readonly property color sobreAcento: gotico ? "#FFF1F4" : "#26101B"
    readonly property string letraTitulo: gotico ? "Liberation Serif" : "Noto Sans"
    // Series de las gráficas: siempre el mismo color para el mismo componente (paleta validada)
    readonly property color cpu: "#E84A86"
    readonly property color gpu: "#1F9BC6"
    readonly property color memoria: "#C08A2E"
    readonly property color general: "#8E6FD8"
    readonly property color bien: "#5CC79A"
    readonly property color aviso: "#F0B56E"
    readonly property color critico: "#FF6676"
    readonly property int hueco: compacto ? 10 : 16
    readonly property int margen: compacto ? 12 : 18
    function ms(n) { return animaciones ? n : 0 }
    function hay(v) { return v !== null && v !== undefined }
    function grados(c) { return fahrenheit ? c * 9 / 5 + 32 : c }
    function temp(c) { return hay(c) ? Math.round(grados(c)) + "°" : "—" }
    function rpm(v) { return hay(v) ? Number(v).toLocaleString(Qt.locale("es_MX"), "f", 0) : "—" }
    function num(x, u) { return hay(x) ? Number(x).toLocaleString(Qt.locale("es_MX"), "f", 0) + u : "—" }
    // Indicadores de limitación: sin dato no es lo mismo que sin límite
    function limites(x) {
        const N = [["termico", "Temperatura"], ["electrico", "Corriente"], ["potencia", "Potencia"]], L = N.filter(n => x?.[n[0]] === true).map(n => n[1])
        return L.length ? L.join(" y ") : N.every(n => x?.[n[0]] === false) ? "Ninguno" : "—"
    }
    readonly property string unidad: fahrenheit ? "°F" : "°C"
}
