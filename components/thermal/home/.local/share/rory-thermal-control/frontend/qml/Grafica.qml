import QtQuick
import QtQuick.Layouts
// Líneas en el tiempo. series: [{clave, nombre, tono}]. Un dato ausente corta la línea: nunca se dibuja como cero.
// Las pausas de lectura previstas (reposo) unen las dos lecturas reales vecinas.
ColumnLayout {
    id: r
    property var datos: []
    property var series: []
    property int segundos: 60
    property real minimo: 20
    property real maximo: 110
    property real paso: 30
    property bool esTemp: true
    property string unidad: " RPM"
    property int alto: 190
    property var ocultas: ({})
    property real cursor: -1
    readonly property var visibles: series.filter(s => !ocultas[s.clave])
    function valor(v) { return !Tema.hay(v) ? "Sin dato" : esTemp ? Tema.temp(v) : Tema.rpm(v) + unidad }
    function px(hace) { return 44 + (1 + hace / segundos) * (lienzo.width - 60) }
    function py(v) { return 10 + (1 - (v - minimo) / (maximo - minimo)) * (lienzo.height - 34) }
    spacing: 8
    onDatosChanged: lienzo.requestPaint()
    onVisiblesChanged: lienzo.requestPaint()
    Connections { target: Tema; function onFahrenheitChanged() { lienzo.requestPaint() } }
    Flow {
        Layout.fillWidth: true; spacing: 14
        visible: r.series.length > 1
        Repeater {
            model: r.series
            Item {
                id: ley
                required property var modelData
                readonly property bool oculta: !!r.ocultas[modelData.clave]
                width: lf.implicitWidth; height: 22
                activeFocusOnTab: true
                Accessible.role: Accessible.CheckBox; Accessible.name: modelData.nombre; Accessible.checked: !oculta
                function alternar() { const o = Object.assign({}, r.ocultas); o[modelData.clave] = !oculta; r.ocultas = o }
                Keys.onSpacePressed: alternar()
                Rectangle { anchors.fill: parent; anchors.margins: -3; radius: 4; color: "transparent"; border.color: Tema.texto; visible: ley.activeFocus }
                Row {
                    id: lf; spacing: 7; opacity: ley.oculta ? .45 : 1; anchors.verticalCenter: parent.verticalCenter
                    Rectangle { width: 16; height: 3; radius: 1; color: ley.modelData.tono; anchors.verticalCenter: parent.verticalCenter }
                    Text { text: ley.modelData.nombre; color: Tema.secundario; font.pixelSize: 12; font.strikeout: ley.oculta }
                }
                TapHandler { onTapped: ley.alternar() }
                HoverHandler { cursorShape: Qt.PointingHandCursor }
            }
        }
    }
    Item {
        Layout.fillWidth: true; Layout.fillHeight: true
        implicitHeight: r.alto
        Canvas {
            id: lienzo
            anchors.fill: parent
            onWidthChanged: requestPaint(); onHeightChanged: requestPaint()
            onPaint: {
                const c = getContext("2d"); c.reset()
                c.font = "11px 'Noto Sans'"; c.lineWidth = 1; c.textBaseline = "middle"
                for (let v = r.minimo; v <= r.maximo; v += r.paso) {
                    const y = Math.round(r.py(v)) + .5
                    c.strokeStyle = Tema.rejilla; c.beginPath(); c.moveTo(44, y); c.lineTo(width - 16, y); c.stroke()
                    c.fillStyle = Tema.tenue; c.textAlign = "right"
                    c.fillText(r.esTemp ? Tema.temp(v) : Tema.rpm(v), 38, y)
                }
                c.textAlign = "center"
                const n = r.segundos === 300 ? 5 : r.segundos === 900 ? 3 : 4
                for (let i = 0; i <= n; i++) {
                    const h = -r.segundos * (1 - i / n)
                    c.textAlign = i === 0 ? "left" : i === n ? "right" : "center"
                    c.fillText(i === n ? "ahora" : r.segundos >= 300 ? Math.round(-h / 60 * 10) / 10 + " min" : -h + " s", r.px(h), height - 8)
                }
                c.save(); c.beginPath(); c.rect(44, 0, width - 52, height - 20); c.clip()
                c.lineJoin = "round"; c.lineCap = "round"; c.lineWidth = 2
                for (const s of r.visibles) {
                    c.strokeStyle = s.tono; c.beginPath()
                    let abierta = false, fin = null
                    for (const d of r.datos) {
                        const v = d[s.clave]
                        if (!Tema.hay(v)) { if (!d.reposo) abierta = false; continue }
                        const x = r.px(d.hace), y = r.py(v)
                        if (abierta) c.lineTo(x, y); else c.moveTo(x, y)
                        abierta = true; fin = [x, y, d]
                    }
                    c.stroke()
                    if (fin && fin[2] === r.datos[r.datos.length - 1]) {
                        c.fillStyle = Tema.superficie; c.beginPath(); c.arc(fin[0], fin[1], 6, 0, 7); c.fill()
                        c.fillStyle = s.tono; c.beginPath(); c.arc(fin[0], fin[1], 4, 0, 7); c.fill()
                    }
                }
                c.restore()
            }
        }
        Text { anchors.centerIn: parent; visible: !r.datos.length; text: "Todavía no hay datos"; color: Tema.tenue; font.pixelSize: 13 }
        HoverHandler { id: h }
        readonly property var punto: {
            if (!h.hovered || !r.datos.length) return null
            let m = null, dist = 1e9
            for (const d of r.datos) { const e = Math.abs(r.px(d.hace) - h.point.position.x); if (e < dist) { dist = e; m = d } }
            return m
        }
        id: zona
        Rectangle { visible: !!zona.punto; x: zona.punto ? r.px(zona.punto.hace) : 0; y: 8; width: 1; height: parent.height - 30; color: Tema.secundario }
        Rectangle {
            visible: !!zona.punto
            x: { const p = zona.punto ? r.px(zona.punto.hace) : 0; return p + width + 14 > zona.width ? p - width - 10 : p + 10 }
            y: 12; width: tc.implicitWidth + 20; height: tc.implicitHeight + 14; radius: Tema.radio
            color: Tema.elevada; border.color: Tema.borde
            Column {
                id: tc; x: 10; y: 7; spacing: 3
                Text { text: zona.punto ? zona.punto.hora : ""; color: Tema.tenue; font.pixelSize: 11 }
                Repeater {
                    model: r.visibles
                    Row {
                        required property var modelData
                        spacing: 7
                        Rectangle { width: 12; height: 3; color: modelData.tono; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: zona.punto ? r.valor(zona.punto[modelData.clave]) : ""; color: Tema.texto; font.pixelSize: 13; font.weight: Font.DemiBold }
                        Text { text: modelData.nombre; color: Tema.secundario; font.pixelSize: 12; anchors.baseline: parent.children[1].baseline }
                    }
                }
            }
        }
    }
}
