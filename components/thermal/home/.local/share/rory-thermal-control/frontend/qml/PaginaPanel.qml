import QtQuick
import QtQuick.Layouts
ColumnLayout {
    id: r
    spacing: Tema.hueco
    property var serie: Serie { segundos: 120 }
    GridLayout {
        Layout.fillWidth: true
        columns: r.width > 860 ? 4 : 2; columnSpacing: Tema.hueco; rowSpacing: Tema.hueco
        uniformCellWidths: true
        Tarjeta { titulo: "Procesador"; Layout.fillHeight: true; Medidor { valor: v.temps.tctl; elevada: v.elevada("tctl"); aviso: v.marca("tctl"); limite: v.limite("tctl"); tono: Tema.cpu; pie: "Tctl"; Layout.alignment: Qt.AlignHCenter } }
        Tarjeta { titulo: "Gráfica dedicada"; Layout.fillHeight: true
            Medidor { visible: Tema.hay(v.temps.dgpu_junction); valor: v.temps.dgpu_junction; elevada: v.elevada("dgpu_junction"); aviso: v.marca("dgpu_junction"); limite: v.limite("dgpu_junction"); tono: Tema.gpu; anterior: !!v.d.previa; pie: v.d.previa ? "Hace " + v.d.previa.hace + " s" : "Punto más caliente"; Layout.alignment: Qt.AlignHCenter }
            EstadoGpu { visible: !Tema.hay(v.temps.dgpu_junction); Layout.alignment: Qt.AlignHCenter }
            Etiqueta { texto: v.gpuEstado.t; icono: v.gpuEstado.i; tono: v.gpuEstado.c; Layout.alignment: Qt.AlignHCenter }
        }
        Repeater {
            model: [["cpu", "Ventilador del procesador"], ["gpu", "Ventilador de la gráfica"]]
            Tarjeta {
                id: tv
                required property var modelData
                readonly property var rpm: v.fans[modelData[0]]?.rpm
                titulo: modelData[1]; Layout.fillHeight: true
                Aspas { rpm: tv.rpm; tono: tv.modelData[0] === "cpu" ? Tema.cpu : Tema.gpu; Layout.alignment: Qt.AlignHCenter }
                Text { text: Tema.hay(tv.rpm) ? Tema.rpm(tv.rpm) + " RPM" : "Sin dato"; color: Tema.texto; font.pixelSize: 22; font.weight: Font.Light; Layout.alignment: Qt.AlignHCenter }
                Text { text: tv.rpm === 0 ? "Parado o muy lento" : tv.rpm > 0 ? "Girando" : "El sensor no responde"; color: Tema.tenue; font.pixelSize: 12; Layout.alignment: Qt.AlignHCenter; Layout.topMargin: -6 }
            }
        }
    }
    GridLayout {
        Layout.fillWidth: true
        columns: r.width > 860 ? 3 : 1; columnSpacing: Tema.hueco; rowSpacing: Tema.hueco
        Tarjeta {
            Layout.columnSpan: r.width > 860 ? 2 : 1
            Layout.fillHeight: true
            titulo: "Temperaturas"; nota: "Últimos 2 minutos, " + v.nota
            Grafica { Layout.fillWidth: true; Layout.fillHeight: true; alto: 210; datos: r.serie.datos; segundos: 120
                series: [{ clave: "tctl", nombre: "Procesador", tono: Tema.cpu }, { clave: "dgpu_junction", nombre: "Gráfica", tono: Tema.gpu }] }
        }
        TarjetaAuto { Layout.fillHeight: true; Layout.alignment: Qt.AlignTop }
    }
}
