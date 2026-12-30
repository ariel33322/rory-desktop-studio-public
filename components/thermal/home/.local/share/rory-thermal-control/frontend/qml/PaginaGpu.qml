import QtQuick
import QtQuick.Layouts
ColumnLayout {
    id: r
    spacing: Tema.hueco
    property var serie: Serie { segundos: 300 }
    GridLayout {
        Layout.fillWidth: true; columns: r.width > 760 ? 3 : 1; columnSpacing: Tema.hueco; rowSpacing: Tema.hueco
        Tarjeta { titulo: "Punto más caliente"; Layout.fillHeight: true; Layout.preferredWidth: 1
            Medidor { visible: Tema.hay(v.temps.dgpu_junction); valor: v.temps.dgpu_junction; elevada: v.elevada("dgpu_junction"); aviso: v.marca("dgpu_junction"); limite: v.limite("dgpu_junction"); tono: Tema.gpu; anterior: !!v.d.previa; pie: v.d.previa ? "Hace " + v.d.previa.hace + " s" : "Gráfica dedicada"; Layout.alignment: Qt.AlignHCenter }
            EstadoGpu { visible: !Tema.hay(v.temps.dgpu_junction); Layout.alignment: Qt.AlignHCenter } }
        Tarjeta { titulo: "Lecturas"; nota: v.gpuEstado.m; Layout.fillHeight: true; Layout.preferredWidth: 2; Layout.columnSpan: r.width > 760 ? 2 : 1
            acciones: Etiqueta { texto: v.gpuEstado.t; icono: v.gpuEstado.i; tono: v.gpuEstado.c }
            Dato { marca: Tema.gpu; nombre: "Punto más caliente"; valor: Tema.temp(v.temps.dgpu_junction) }
            Dato { marca: Tema.general; nombre: "Temperatura general"; valor: Tema.temp(v.temps.dgpu_edge) }
            Dato { marca: Tema.memoria; nombre: "Memoria"; valor: Tema.temp(v.temps.dgpu_mem) }
            Dato { nombre: "Ventilador de la gráfica"; valor: Tema.hay(v.fans.gpu?.rpm) ? Tema.rpm(v.fans.gpu.rpm) + " RPM" : "—" }
            Dato { visible: v.real; nombre: "Frecuencia"; valor: Tema.num(v.eq.dgpu?.mhz, " MHz") }
            Dato { visible: v.real; nombre: "Uso"; valor: Tema.num(v.eq.dgpu?.uso, " %") }
            Dato { visible: v.real; nombre: "Potencia de la gráfica"; nota: "También está dentro de la potencia conjunta del procesador"; valor: Tema.num(v.eq.dgpu?.w, " W") }
            Dato { visible: v.real; nombre: "Límites activos"; nota: "Avisos de la propia gráfica en esta lectura. Son normales con mucha carga"; valor: Tema.limites(v.d.limitacion?.dgpu) }
        }
    }
    Tarjeta { titulo: "Temperaturas de la gráfica"; nota: "Últimos 5 minutos, " + v.nota
        Grafica { Layout.fillWidth: true; alto: 250; datos: r.serie.datos; segundos: 300
            series: [{ clave: "dgpu_junction", nombre: "Punto más caliente", tono: Tema.gpu }, { clave: "dgpu_mem", nombre: "Memoria", tono: Tema.memoria }, { clave: "dgpu_edge", nombre: "General", tono: Tema.general }] } }
    Tarjeta { visible: v.real; titulo: "Uso de la gráfica"; nota: "Últimos 5 minutos, " + v.nota
        Grafica { Layout.fillWidth: true; alto: 150; datos: r.serie.datos; segundos: 300; esTemp: false; unidad: " %"; minimo: 0; maximo: 100; paso: 50; series: [{ clave: "uso_dgpu", nombre: "Uso", tono: Tema.gpu }] } }
}
