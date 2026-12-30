import QtQuick

// Iconos dibujados: no dependen de ninguna fuente ni tema instalado.
Canvas {
    id: ic
    property string tipo: ""
    property real nivel: 0
    property color tinta: "white"
    onTipoChanged: requestPaint()
    onNivelChanged: requestPaint()
    onTintaChanged: requestPaint()
    onPaint: {
        const c = getContext("2d"), t = Math.PI * 2
        c.reset()
        c.scale(width / 22, height / 22)
        c.strokeStyle = tinta; c.fillStyle = tinta; c.lineWidth = 1.8; c.lineCap = "round"; c.lineJoin = "round"
        const linea = (...p) => { c.beginPath(); c.moveTo(p[0], p[1]); for (let i = 2; i < p.length; i += 2) c.lineTo(p[i], p[i + 1]); c.stroke() }
        const tacha = () => linea(4, 3, 18, 19)
        if (tipo === "volumen" || tipo === "mudo") {
            c.beginPath(); c.moveTo(2, 8); c.lineTo(6, 8); c.lineTo(11, 4); c.lineTo(11, 18); c.lineTo(6, 14); c.lineTo(2, 14); c.closePath(); c.fill()
            if (tipo === "mudo") { linea(14, 8, 20, 14); linea(20, 8, 14, 14) }
            else for (let i = 0; i < 2; i++) if (nivel > i * .5) { c.beginPath(); c.arc(11, 11, 5 + i * 4, -.8, .8); c.stroke() }
        } else if (tipo === "micro" || tipo === "micro-mudo") {
            c.beginPath(); c.roundedRect(8, 2, 6, 11, 3, 3); c.fill()
            c.beginPath(); c.arc(11, 10, 6, 0, Math.PI); c.stroke(); linea(11, 16, 11, 20)
            if (tipo === "micro-mudo") tacha()
        } else if (tipo === "brillo") {
            c.beginPath(); c.arc(11, 11, 4, 0, t); c.fill()
            for (let i = 0; i < 8; i++) { const a = i * t / 8; linea(11 + 7 * Math.cos(a), 11 + 7 * Math.sin(a), 11 + 9 * Math.cos(a), 11 + 9 * Math.sin(a)) }
        } else if (tipo === "tactil" || tipo === "tactil-no") {
            c.beginPath(); c.roundedRect(2, 4, 18, 14, 3, 3); c.stroke(); linea(3, 14, 19, 14); linea(11, 14, 11, 17)
            if (tipo === "tactil-no") tacha()
        } else if (tipo === "juego") {
            c.beginPath(); c.roundedRect(1, 6, 20, 11, 5, 5); c.stroke(); linea(5, 11.5, 9, 11.5); linea(7, 9.5, 7, 13.5)
            c.beginPath(); c.arc(15, 11.5, 1.6, 0, t); c.fill()
        } else if (tipo === "estudio") {
            linea(11, 6, 11, 18, 3, 16, 3, 4, 11, 6, 19, 4, 19, 16, 11, 18)
        } else if (tipo === "cine") {
            c.beginPath(); c.roundedRect(2, 4, 18, 14, 2, 2); c.stroke()
            c.beginPath(); c.moveTo(9, 7.5); c.lineTo(15, 11); c.lineTo(9, 14.5); c.closePath(); c.fill()
        } else if (tipo === "noche") {
            c.beginPath(); c.arc(10, 12, 8, 0, t); c.fill()
            c.globalCompositeOperation = "destination-out"
            c.beginPath(); c.arc(14, 8.5, 7, 0, t); c.fill()
        } else if (tipo === "lupa") {
            c.beginPath(); c.arc(9, 9, 6, 0, t); c.stroke(); linea(13.5, 13.5, 19, 19)
        } else if (tipo === "archivo") {
            linea(12, 2, 4, 2, 4, 20, 18, 20, 18, 8, 12, 2, 12, 8, 18, 8)
        } else if (tipo === "carpeta") {
            linea(2, 18, 2, 4, 8, 4, 10, 7, 20, 7, 20, 18, 2, 18)
        } else if (tipo === "cuenta") {
            linea(4, 8, 18, 8); linea(4, 14, 18, 14)
        } else if (tipo === "gata") {
            linea(3, 18, 3, 3, 8, 7, 14, 7, 19, 3, 19, 18, 3, 18)
            c.beginPath(); c.arc(8, 12, 1.4, 0, t); c.arc(14, 12, 1.4, 0, t); c.fill()
        } else if (tipo === "aviso") {
            linea(11, 4, 11, 13); c.beginPath(); c.arc(11, 17.5, 1.4, 0, t); c.fill()
        } else if (tipo === "portapapeles") {
            c.beginPath(); c.roundedRect(4, 5, 14, 15, 2, 2); c.stroke()
            c.beginPath(); c.roundedRect(8, 2, 6, 4, 1.5, 1.5); c.fill()
            linea(7, 11, 15, 11); linea(7, 15, 13, 15)
        } else if (tipo === "imagen") {
            c.beginPath(); c.roundedRect(2, 4, 18, 14, 2, 2); c.stroke()
            c.beginPath(); c.arc(7.5, 8.5, 1.6, 0, t); c.fill()
            linea(3, 16, 8, 11, 12, 15, 15, 12, 19, 16)
        } else if (tipo === "video") {
            c.beginPath(); c.roundedRect(2, 5, 13, 12, 2, 2); c.stroke()
            linea(15, 9, 20, 6, 20, 16, 15, 13)
        } else if (tipo === "basura") {
            linea(4, 6, 18, 6); linea(8, 6, 9, 3, 13, 3, 14, 6)
            linea(6, 6, 7, 19, 15, 19, 16, 6); linea(9.5, 10, 9.5, 16); linea(12.5, 10, 12.5, 16)
        } else if (tipo === "abrir") {
            linea(12, 4, 18, 4, 18, 10); linea(18, 4, 10, 12)
            linea(15, 13, 15, 18, 4, 18, 4, 7, 9, 7)
        } else if (tipo === "copiar") {
            c.beginPath(); c.roundedRect(8, 7, 10, 12, 2, 2); c.stroke()
            linea(5, 15, 4, 15, 4, 4, 14, 4, 14, 5)
        } else {
            c.beginPath(); c.moveTo(11, 3); c.lineTo(19, 11); c.lineTo(11, 19); c.lineTo(3, 11); c.closePath(); c.stroke()
        }
    }
}
