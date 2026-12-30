import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Dialogs
ColumnLayout {
    id: r
    spacing: Tema.hueco
    property bool tabla: false
    property string fallo
    property var serie: Serie { segundos: rango.currentValue ?? 300 }
    readonly property var columnas: [["tctl", "Procesador"], ["dgpu_junction", "Gráfica"], ["dgpu_mem", "Memoria"], ["rpm_cpu", "Vent. 1"], ["rpm_gpu", "Vent. 2"]]
    function resumen(k) {
        const L = serie.datos.map(d => d[k]).filter(Tema.hay)
        return L.length ? { min: Math.min(...L), max: Math.max(...L), med: L.reduce((a, b) => a + b, 0) / L.length } : null
    }
    FileDialog { id: guardar; fileMode: FileDialog.SaveFile; defaultSuffix: "csv"; nameFilters: ["Tabla (*.csv)"]; onAccepted: { r.fallo = v.puente.exportar(selectedFile) } }
    Flow {
        Layout.fillWidth: true; spacing: 10
        Lista { id: rango; textRole: "n"; valueRole: "s"; model: [{ n: "Último minuto", s: 60 }, { n: "Últimos 5 minutos", s: 300 }, { n: "Últimos 15 minutos", s: 900 }, { n: "Última hora", s: 3600 }]; currentIndex: 1; Accessible.name: "Periodo" }
        Boton { text: r.tabla ? "Ver gráficas" : "Ver tabla"; icono: r.tabla ? "curva" : "perfiles"; onClicked: r.tabla = !r.tabla }
        Boton { text: "Exportar CSV"; icono: "exportar"; onClicked: guardar.open() }
        Boton { text: "Vaciar"; icono: "basura"; onClicked: v.puente.borrar() }
    }
    Text { visible: r.fallo !== ""; text: r.fallo; color: Tema.texto; font.pixelSize: 13 }
    GridLayout {
        Layout.fillWidth: true; columns: r.width > 760 ? 3 : 1; columnSpacing: Tema.hueco; rowSpacing: Tema.hueco; uniformCellWidths: true
        Repeater {
            model: [["tctl", "Procesador", Tema.cpu], ["dgpu_junction", "Gráfica", Tema.gpu], ["dgpu_mem", "Memoria de la gráfica", Tema.memoria]]
            Tarjeta {
                id: t
                required property var modelData
                readonly property var s: r.resumen(modelData[0])
                Dato { marca: t.modelData[2]; nombre: t.modelData[1]; nota: t.s ? "Mínima " + Tema.temp(t.s.min) + ", media " + Tema.temp(t.s.med) : "Sin lecturas en este periodo"; valor: t.s ? "Máx. " + Tema.temp(t.s.max) : "—" }
            }
        }
    }
    Tarjeta { visible: !r.tabla; titulo: "Temperaturas"; nota: (v.real ? "Lectura real" : "Datos simulados") + " de esta sesión. Cada origen tiene su propio historial."
        Grafica { Layout.fillWidth: true; alto: 220; datos: r.serie.datos; segundos: r.serie.segundos
            series: [{ clave: "tctl", nombre: "Procesador", tono: Tema.cpu }, { clave: "dgpu_junction", nombre: "Gráfica", tono: Tema.gpu }, { clave: "dgpu_mem", nombre: "Memoria", tono: Tema.memoria }] } }
    Tarjeta { visible: !r.tabla; titulo: "Ventiladores"
        Grafica { Layout.fillWidth: true; alto: 160; datos: r.serie.datos; segundos: r.serie.segundos; esTemp: false; minimo: 0; maximo: 6000; paso: 2000
            series: [{ clave: "rpm_cpu", nombre: "Procesador", tono: Tema.cpu }, { clave: "rpm_gpu", nombre: "Gráfica", tono: Tema.gpu }] } }
    Tarjeta {
        visible: r.tabla; titulo: "Lecturas"; nota: "De la más reciente a la más antigua"
        RowLayout { Layout.fillWidth: true
            Text { text: "Hora"; color: Tema.secundario; font.pixelSize: 12; Layout.preferredWidth: 80 }
            Repeater { model: r.columnas; Text { required property var modelData; text: modelData[1]; color: Tema.secundario; font.pixelSize: 12; Layout.fillWidth: true; Layout.preferredWidth: 1; horizontalAlignment: Text.AlignRight } } }
        ListView {
            Layout.fillWidth: true; implicitHeight: 380; clip: true
            model: r.tabla ? r.serie.datos.slice().reverse() : []
            ScrollBar.vertical: ScrollBar {}
            delegate: RowLayout {
                id: fila
                required property var modelData
                width: ListView.view.width; height: 28
                Text { text: fila.modelData.hora; color: Tema.tenue; font.pixelSize: 13; Layout.preferredWidth: 80 }
                Repeater { model: r.columnas; Text { required property var modelData; required property int index; text: index < 3 ? Tema.temp(fila.modelData[modelData[0]]) : Tema.rpm(fila.modelData[modelData[0]]); color: Tema.texto; font.pixelSize: 13; font.features: ({ "tnum": 1 }); Layout.fillWidth: true; Layout.preferredWidth: 1; horizontalAlignment: Text.AlignRight } }
            }
        }
    }
}
