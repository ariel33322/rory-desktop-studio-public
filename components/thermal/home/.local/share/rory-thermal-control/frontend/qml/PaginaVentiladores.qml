import QtQuick
import QtQuick.Layouts
ColumnLayout {
    id: r
    spacing: Tema.hueco
    property var serie: Serie { segundos: 300 }
    TarjetaAuto { completa: true }
    GridLayout {
        Layout.fillWidth: true; columns: r.width > 860 ? 2 : 1; columnSpacing: Tema.hueco; rowSpacing: Tema.hueco; uniformCellWidths: true
        AjustesAuto { Layout.alignment: Qt.AlignTop }
        RegistroAuto { Layout.alignment: Qt.AlignTop }
    }
    GridLayout {
        Layout.fillWidth: true; columns: r.width > 760 ? 2 : 1; columnSpacing: Tema.hueco; rowSpacing: Tema.hueco; uniformCellWidths: true
        Repeater {
            model: [["cpu", "Ventilador del procesador"], ["gpu", "Ventilador de la gráfica"]]
            Tarjeta {
                id: t
                required property var modelData
                readonly property string rol: modelData[0]
                readonly property color tono: rol === "cpu" ? Tema.cpu : Tema.gpu
                readonly property var curva: v.taller.activo.curvas[rol]
                readonly property var grados: v.temps[curva.sensor]
                titulo: modelData[1]
                RowLayout {
                    spacing: 20; Layout.fillWidth: true
                    Aspas { rpm: v.fans[t.rol]?.rpm; tono: t.tono; implicitWidth: 124; implicitHeight: 124 }
                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 8
                        RowLayout {
                            spacing: 6
                            Text { text: Tema.rpm(v.fans[t.rol]?.rpm); color: Tema.texto; font.pixelSize: 38; font.weight: Font.Light }
                            Text { text: "RPM"; color: Tema.tenue; font.pixelSize: 13; Layout.alignment: Qt.AlignBottom; Layout.bottomMargin: 8 }
                        }
                        Dato { nombre: "Refuerzo leído"; valor: Tema.hay(v.fans[t.rol]?.boost) ? v.fans[t.rol].boost + " de 255" : "—" }
                        Dato { visible: v.real; nombre: "Máximo que declara Dell"; valor: Tema.num(v.fans[t.rol]?.maximo, " RPM") }
                        Dato { nombre: "La curva pediría"; valor: Tema.hay(t.grados) ? Math.round(v.taller.evaluar(t.curva.puntos, t.grados)) + " %" : "—" }
                    }
                }
                Bloqueado { motivo: "El refuerzo directo está en pausa. La ventilación automática no lo necesita." }
            }
        }
    }
    Tarjeta { titulo: "Velocidad"; nota: "Últimos 5 minutos, " + v.nota
        Grafica { Layout.fillWidth: true; alto: 220; datos: r.serie.datos; segundos: 300; esTemp: false; minimo: 0; maximo: 6000; paso: 2000
            series: [{ clave: "rpm_cpu", nombre: "Procesador", tono: Tema.cpu }, { clave: "rpm_gpu", nombre: "Gráfica", tono: Tema.gpu }] } }
    Tarjeta { titulo: "Qué es el refuerzo"
        Text { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: Tema.secundario; font.pixelSize: 13; lineHeight: 1.25
            text: "Es un extra que se suma a la velocidad que ya decide Dell. Con 0 % el control es enteramente de Dell, y eso no significa ventilador parado. Tampoco equivale a unas RPM concretas: esa relación hay que medirla en este equipo." } }
}
