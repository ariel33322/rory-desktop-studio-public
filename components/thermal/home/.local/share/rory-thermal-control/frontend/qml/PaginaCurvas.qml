import QtQuick
import QtQuick.Layouts
ColumnLayout {
    id: r
    spacing: Tema.hueco
    property string vent: "cpu"
    readonly property var perfil: v.taller.activo
    readonly property var curva: perfil.curvas[vent]
    readonly property var otra: perfil.curvas[vent === "cpu" ? "gpu" : "cpu"]
    readonly property color tono: vent === "cpu" ? Tema.cpu : Tema.gpu
    readonly property var grados: v.temps[curva.sensor]
    Flow {
        Layout.fillWidth: true; spacing: 10
        Lista { textRole: "nombre"; valueRole: "id"; model: v.taller.perfiles; currentIndex: v.taller.perfiles.findIndex(p => p.id === r.perfil.id); onActivated: v.taller.activar(currentValue); Accessible.name: "Perfil" }
        Boton { text: "Procesador"; icono: "cpu"; principal: r.vent === "cpu"; onClicked: r.vent = "cpu" }
        Boton { text: "Gráfica"; icono: "gpu"; principal: r.vent === "gpu"; onClicked: r.vent = "gpu" }
        Boton { text: "Copiar al otro"; icono: "copiar"; onClicked: v.taller.copiarCurva(r.perfil.id, r.vent); ayuda: "Copia los puntos de esta curva al otro ventilador" }
        Boton { text: "Deshacer"; icono: "deshacer"; enabled: v.taller.puedeDeshacer; onClicked: v.taller.deshacer(); ayuda: "Ctrl+Z" }
    }
    GridLayout {
        Layout.fillWidth: true; columns: r.width > 860 ? 2 : 1; columnSpacing: Tema.hueco; rowSpacing: Tema.hueco
        Tarjeta {
            Layout.fillHeight: true
            titulo: r.vent === "cpu" ? "Curva del procesador" : "Curva de la gráfica"
            nota: "Arrastra los puntos. Doble clic añade uno y clic derecho lo quita. La línea gris es el otro ventilador."
            EditorCurva {
                id: ed
                Layout.fillWidth: true; Layout.fillHeight: true
                puntos: r.curva.puntos; fantasma: r.otra.puntos; tono: r.tono; actual: r.grados
                onMovido: (k, t, y, m) => v.taller.mover(r.perfil.id, r.vent, k, t, y, m)
                onSoltado: v.taller.soltar()
                onAgregado: (t, y) => { const k = v.taller.agregar(r.perfil.id, r.vent, t, y); if (k >= 0) elegido = k }
                onQuitado: k => v.taller.quitar(r.perfil.id, r.vent, k)
            }
        }
        Tarjeta {
            Layout.fillWidth: r.width <= 860; Layout.preferredWidth: r.width > 860 ? 316 : -1; Layout.fillHeight: true
            titulo: "Puntos"
            acciones: Boton { icono: "mas"; ayuda: "Añadir un punto en el hueco más ancho"
                onClicked: {
                    const P = [[29, r.curva.puntos[0][1]], ...r.curva.puntos, [101, r.curva.puntos[r.curva.puntos.length - 1][1]]]
                    let a = 0; for (let i = 1; i < P.length - 1; i++) if (P[i + 1][0] - P[i][0] > P[a + 1][0] - P[a][0]) a = i
                    const k = v.taller.agregar(r.perfil.id, r.vent, (P[a][0] + P[a + 1][0]) / 2, (P[a][1] + P[a + 1][1]) / 2); if (k >= 0) ed.elegido = k
                } }
            Lista { Layout.fillWidth: true; textRole: "nombre"; valueRole: "id"; model: v.taller.sensores; currentIndex: v.taller.sensores.findIndex(s => s.id === r.curva.sensor); onActivated: v.taller.sensor(r.perfil.id, r.vent, currentValue); Accessible.name: "Sensor de la curva" }
            Repeater {
                model: r.curva.puntos.length
                RowLayout {
                    id: fp
                    required property int index
                    readonly property var p: r.curva.puntos[index] ?? [30, 0]
                    spacing: 6; Layout.fillWidth: true
                    Rectangle { width: 4; height: 24; color: ed.elegido === fp.index ? r.tono : "transparent" }
                    Campo { numero: true; Layout.fillWidth: true; valor: Math.round(Tema.grados(fp.p[0])); sufijo: Tema.unidad; Accessible.name: "Temperatura del punto " + (fp.index + 1)
                        onActiveFocusChanged: if (activeFocus) ed.elegido = fp.index
                        onConfirmado: x => { const n = Number(x.replace(",", ".")); if (x.trim() && isFinite(n)) v.taller.mover(r.perfil.id, r.vent, fp.index, Tema.fahrenheit ? (n - 32) * 5 / 9 : n, fp.p[1], true) } }
                    Campo { numero: true; Layout.fillWidth: true; valor: fp.p[1]; sufijo: "%"; Accessible.name: "Refuerzo del punto " + (fp.index + 1)
                        onActiveFocusChanged: if (activeFocus) ed.elegido = fp.index
                        onConfirmado: x => { const n = Number(x.replace(",", ".")); if (x.trim() && isFinite(n)) v.taller.mover(r.perfil.id, r.vent, fp.index, fp.p[0], n, true) } }
                    Boton { icono: "quitar"; ayuda: "Quitar punto"; enabled: r.curva.puntos.length > 2; onClicked: v.taller.quitar(r.perfil.id, r.vent, fp.index) }
                }
            }
            Item { Layout.fillHeight: true }
        }
    }
    Tarjeta {
        Layout.fillWidth: true
        Dato { marca: r.tono; nombre: v.real ? "Con la temperatura de ahora" : "Con la temperatura simulada de ahora"; nota: Tema.hay(r.grados) ? "A " + Tema.temp(r.grados) + " esta curva pediría:" : "El sensor elegido no tiene dato: una curva así no podría funcionar."
            valor: Tema.hay(r.grados) ? Math.round(v.taller.evaluar(r.curva.puntos, r.grados)) + " %" : "—" }
        Repeater {
            model: v.taller.avisos(r.curva)
            RowLayout { required property string modelData; spacing: 8; Layout.fillWidth: true
                Icono { nombre: "aviso"; color: Tema.aviso; width: 17; height: 17 }
                Text { text: modelData; color: Tema.texto; font.pixelSize: 13; wrapMode: Text.WordWrap; Layout.fillWidth: true } }
        }
        Bloqueado { motivo: "Los cambios se guardan como borrador. El refuerzo es un % sobre la velocidad que decide Dell, no RPM." }
    }
}
