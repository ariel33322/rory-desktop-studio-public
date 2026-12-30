import QtQuick
// Arrastra puntos, haz doble clic para añadir, Supr para quitar y flechas para ajuste fino.
Item {
    id: r
    property var puntos: []
    property var fantasma: []
    property color tono: Tema.cpu
    property var actual: null
    property int elegido: 0
    signal movido(int k, real t, real y, bool marcar)
    signal soltado()
    signal agregado(real t, real y)
    signal quitado(int k)
    implicitHeight: 330
    activeFocusOnTab: true
    Accessible.role: Accessible.Chart
    Accessible.name: "Editor de curva. Flechas para mover el punto, Re Pág y Av Pág para elegir otro, Supr para quitarlo."
    function px(t) { return 46 + (t - 30) / 70 * (width - 66) }
    function py(y) { return 14 + (1 - y / 100) * (height - 48) }
    function at(x) { return 30 + (x - 46) / (width - 66) * 70 }
    function ay(y) { return 100 * (1 - (y - 14) / (height - 48)) }
    function dentro(t) { return Math.max(30, Math.min(100, t)) }
    onPuntosChanged: { elegido = Math.min(elegido, puntos.length - 1); c.requestPaint() }
    onFantasmaChanged: c.requestPaint()
    onTonoChanged: c.requestPaint()
    Connections { target: Tema; function onFahrenheitChanged() { c.requestPaint() } }
    Keys.onPressed: e => {
        const p = puntos[elegido], n = e.modifiers & Qt.ShiftModifier ? 5 : 1
        if (!p) return
        if (e.key === Qt.Key_Left) movido(elegido, p[0] - n, p[1], true)
        else if (e.key === Qt.Key_Right) movido(elegido, p[0] + n, p[1], true)
        else if (e.key === Qt.Key_Up) movido(elegido, p[0], p[1] + n, true)
        else if (e.key === Qt.Key_Down) movido(elegido, p[0], p[1] - n, true)
        else if (e.key === Qt.Key_PageUp) elegido = Math.min(puntos.length - 1, elegido + 1)
        else if (e.key === Qt.Key_PageDown) elegido = Math.max(0, elegido - 1)
        else if (e.key === Qt.Key_Delete) quitado(elegido)
        else return
        e.accepted = true
    }
    Rectangle { anchors.fill: parent; color: Tema.campo; radius: Tema.radio; border.color: r.activeFocus ? Tema.texto : Tema.gotico ? Tema.bordeControl : Tema.rejilla }
    Canvas {
        id: c
        anchors.fill: parent
        onWidthChanged: requestPaint(); onHeightChanged: requestPaint()
        function traza(g, P) {
            g.beginPath(); g.moveTo(r.px(30), r.py(P[0][1]))
            for (const p of P) g.lineTo(r.px(p[0]), r.py(p[1]))
            g.lineTo(r.px(100), r.py(P[P.length - 1][1]))
        }
        onPaint: {
            const g = getContext("2d"); g.reset(); g.font = "11px 'Noto Sans'"; g.textBaseline = "middle"; g.lineWidth = 1
            for (let y = 0; y <= 100; y += 25) {
                g.strokeStyle = Tema.rejilla; g.beginPath(); g.moveTo(46, Math.round(r.py(y)) + .5); g.lineTo(width - 20, Math.round(r.py(y)) + .5); g.stroke()
                g.fillStyle = Tema.tenue; g.textAlign = "right"; g.fillText(y + " %", 40, r.py(y))
            }
            g.textAlign = "center"
            for (let t = 30; t <= 100; t += 10) {
                g.strokeStyle = Tema.rejilla; g.beginPath(); g.moveTo(Math.round(r.px(t)) + .5, 14); g.lineTo(Math.round(r.px(t)) + .5, height - 34); g.stroke()
                g.fillText(Tema.temp(t), r.px(t), height - 18)
            }
            if (!r.puntos.length) return
            g.lineJoin = "round"
            if (r.fantasma.length) { g.strokeStyle = Tema.tenue; g.lineWidth = 1.5; traza(g, r.fantasma); g.stroke() }
            traza(g, r.puntos); g.strokeStyle = r.tono; g.lineWidth = 2; g.stroke()
            g.lineTo(r.px(100), r.py(0)); g.lineTo(r.px(30), r.py(0)); g.closePath(); g.fillStyle = Qt.alpha(r.tono, .1); g.fill()
        }
    }
    TapHandler {
        onTapped: r.forceActiveFocus()
        onDoubleTapped: ev => r.agregado(r.dentro(r.at(ev.position.x)), Math.max(0, Math.min(100, r.ay(ev.position.y))))
    }
    // temperatura simulada de ahora
    Item {
        visible: Tema.hay(r.actual)
        x: r.px(r.dentro(r.actual ?? 30)); y: 14; width: 1; height: r.height - 48
        Behavior on x { NumberAnimation { duration: Tema.ms(500); easing.type: Easing.OutCubic } }
        Rectangle { width: 1; height: parent.height; color: Tema.secundario }
        Text { text: "Ahora " + Tema.temp(r.actual); color: Tema.secundario; font.pixelSize: 11; y: 2; x: parent.x > r.width - 110 ? -width - 6 : 6 }
    }
    Repeater {
        model: r.puntos.length
        Item {
            id: asa
            required property int index
            readonly property var p: r.puntos[index] ?? [30, 0]
            x: r.px(p[0]) - 16; y: r.py(p[1]) - 16; width: 32; height: 32; z: r.elegido === index ? 2 : 1
            Rectangle {
                anchors.centerIn: parent
                width: r.elegido === asa.index ? 16 : 12; height: width; radius: width / 2
                color: r.elegido === asa.index ? Tema.texto : r.tono; border.width: 2; border.color: r.elegido === asa.index ? r.tono : Tema.fondo
                Behavior on width { NumberAnimation { duration: Tema.ms(120) } }
            }
            Rectangle {
                visible: m.pressed || m.containsMouse
                anchors.bottom: parent.top; anchors.horizontalCenter: parent.horizontalCenter
                width: tt.implicitWidth + 14; height: 24; radius: Tema.gotico ? 8 : 4; color: Tema.elevada; border.color: Tema.borde
                Text { id: tt; anchors.centerIn: parent; text: Tema.temp(asa.p[0]) + "  ·  " + asa.p[1] + " %"; color: Tema.texto; font.pixelSize: 12 }
            }
            MouseArea {
                id: m
                anchors.fill: parent; hoverEnabled: true; preventStealing: true
                cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                property bool primero: false
                onReleased: if (!primero) r.soltado()
                onCanceled: if (!primero) r.soltado()
                onPressed: ev => { r.forceActiveFocus(); r.elegido = asa.index; primero = true; if (ev.button === Qt.RightButton) r.quitado(asa.index) }
                onPositionChanged: ev => {
                    if (!(pressedButtons & Qt.LeftButton)) return
                    const q = mapToItem(r, ev.x, ev.y)
                    r.movido(asa.index, r.at(q.x), r.ay(q.y), primero); primero = false
                }
            }
        }
    }
}
