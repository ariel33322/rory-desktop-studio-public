import QtQuick
import QtQuick.Layouts
ColumnLayout {
    id: r
    spacing: Tema.hueco
    property var serie: Serie { segundos: 300 }
    GridLayout {
        Layout.fillWidth: true; columns: r.width > 760 ? 3 : 1; columnSpacing: Tema.hueco; rowSpacing: Tema.hueco
        Tarjeta { titulo: "Temperatura"; Layout.fillHeight: true; Layout.preferredWidth: 1; Medidor { valor: v.temps.tctl; elevada: v.elevada("tctl"); aviso: v.marca("tctl"); limite: v.limite("tctl"); tono: Tema.cpu; pie: "Tctl"; Layout.alignment: Qt.AlignHCenter } }
        Tarjeta { titulo: "Lecturas"; Layout.fillHeight: true; Layout.preferredWidth: 2; Layout.columnSpan: r.width > 760 ? 2 : 1
            Dato { marca: Tema.cpu; nombre: "Procesador (Tctl)"; nota: "Valor de control de AMD: cambia en segundos"; valor: Tema.temp(v.temps.tctl) }
            Dato { visible: v.real; marca: Tema.gpu; nombre: "Placa, sensor «CPU» de Dell"; nota: "Reacciona despacio: se queda atrás cuando el procesador se calienta de golpe"; valor: Tema.temp(v.temps.dell_cpu) }
            Dato { visible: v.real; marca: Tema.memoria; nombre: "Zona térmica ACPI"; valor: Tema.temp(v.temps.acpitz) }
            Dato { nombre: "Gráfica integrada"; nota: "Está en el mismo chip"; valor: Tema.temp(v.temps.igpu_edge) }
            Dato { nombre: "Ventilador del procesador"; valor: Tema.hay(v.fans.cpu?.rpm) ? Tema.rpm(v.fans.cpu.rpm) + " RPM" : "—" }
            Dato { visible: v.real; nombre: "Frecuencia media"; valor: Tema.num(v.eq.cpu?.mhz, " MHz") }
            Dato { visible: v.real; nombre: "Uso"; valor: Tema.num(v.eq.cpu?.uso, " %") }
            Dato { visible: v.real; nombre: "Potencia del procesador"; nota: "Solo los núcleos"; valor: Tema.num(v.d.energia?.cpu, " W") }
            Dato { visible: v.real; nombre: "Potencia del SoC"; nota: "Otros circuitos del mismo chip"; valor: Tema.num(v.d.energia?.soc, " W") }
            Dato { visible: v.real; nombre: "Potencia conjunta"; nota: "Procesador, SoC y gráfica dedicada juntos. Ya los incluye: no se suma a las otras cifras"; valor: Tema.num(v.d.energia?.ppt, " W") }
            Dato { visible: v.real; nombre: "Límites activos"; nota: "Avisos del propio chip en esta lectura. Son normales con mucha carga"; valor: Tema.limites(v.d.limitacion?.apu) }
        }
    }
    Tarjeta { titulo: "Temperatura del procesador"; nota: "Últimos 5 minutos, " + v.nota
        Grafica { Layout.fillWidth: true; alto: 250; datos: r.serie.datos; segundos: 300
            series: v.real ? [{ clave: "tctl", nombre: "Procesador (Tctl)", tono: Tema.cpu }, { clave: "dell_cpu", nombre: "Placa, sensor de Dell", tono: Tema.gpu }, { clave: "acpitz", nombre: "ACPI", tono: Tema.memoria }]
                           : [{ clave: "tctl", nombre: "Tctl", tono: Tema.cpu }] } }
    Tarjeta { visible: v.real; titulo: "Uso del procesador"; nota: "Últimos 5 minutos, " + v.nota
        Grafica { Layout.fillWidth: true; alto: 150; datos: r.serie.datos; segundos: 300; esTemp: false; unidad: " %"; minimo: 0; maximo: 100; paso: 50; series: [{ clave: "uso_cpu", nombre: "Uso", tono: Tema.cpu }] } }
}
