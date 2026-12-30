import QtQuick
import QtQuick.Layouts
ColumnLayout {
    id: r
    spacing: Tema.hueco
    readonly property var faltan: Object.keys(v.temps).filter(k => !Tema.hay(v.temps[k]) && !((v.gpuDormida || v.gpuReposo) && k.startsWith("dgpu")))
    component Punto: RowLayout {
        id: p
        property int nivel: 0
        property string titulo
        property string detalle
        spacing: 12; Layout.fillWidth: true
        Icono { nombre: ["bien", "aviso", "aviso", "candado"][p.nivel]; color: [Tema.bien, Tema.aviso, Tema.critico, Tema.aviso][p.nivel]; width: 22; height: 22; Layout.alignment: Qt.AlignTop }
        ColumnLayout { spacing: 2; Layout.fillWidth: true
            Text { text: p.titulo; color: Tema.texto; font.pixelSize: 14; font.weight: Font.DemiBold; wrapMode: Text.WordWrap; Layout.fillWidth: true }
            Text { text: p.detalle; color: Tema.secundario; font.pixelSize: 13; wrapMode: Text.WordWrap; Layout.fillWidth: true } }
    }
    Tarjeta {
        trazo: v.estado.c
        Punto { nivel: v.estado.i === "bien" ? 0 : v.estado.c === Tema.aviso ? 1 : 2; titulo: v.estado.t; detalle: v.estado.m + (v.real ? "." : ". Es un estado simulado y no describe tu equipo.") }
    }
    TarjetaAlertas {}
    Tarjeta {
        titulo: "Comprobaciones"
        Punto { nivel: v.hayDatos ? 0 : 2; titulo: v.hayDatos ? "El backend responde" : "El backend no responde"; detalle: v.hayDatos ? (v.real ? "Telemetría real de solo lectura" : "Simulación") + ". Cada respuesta se valida antes de mostrarla." : v.puente.error }
        Punto { nivel: !v.hayDatos ? 2 : r.faltan.length ? 1 : 0; titulo: !v.hayDatos ? "Sensores sin comprobar" : r.faltan.length ? "Faltan sensores" : "Sensores completos"
            detalle: r.faltan.length ? r.faltan.map(k => v.taller.sensores.find(s => s.id === k)?.nombre ?? ({ dell_cpu: "Sensor CPU de Dell", dell_gpu: "Sensor GPU de Dell", acpitz: "ACPI" })[k]).join(", ") : v.gpuDormida ? "La gráfica dedicada está suspendida, y es normal que no dé lecturas." : v.hayDatos ? "Todas las temperaturas del contrato tienen dato." : "Hace falta que el backend responda." }
        Punto { visible: v.real; nivel: v.alertas.vigila ? 0 : 1; titulo: v.alertas.vigila ? "Avisos de temperatura en marcha" : "Avisos de temperatura parados"; detalle: "Solo avisan: no apagan el equipo ni cierran programas. Las protecciones de Dell y AMD siguen activas y no dependen de esta aplicación." }
        Punto { nivel: 3; titulo: "Refuerzo directo en pausa"; detalle: "La aplicación no escribe en los ventiladores. Solo puede pedir los perfiles oficiales al servicio de energía." }
        Punto { nivel: v.auto.error ? 1 : 0; titulo: v.auto.error ? "Ventilación automática no disponible" : "Ventilación automática lista"; detalle: v.auto.error ? "Motivo: " + v.auto.error + ". La Dell gestiona los ventiladores." : "Si la aplicación se cierra o falla, el servicio de energía suelta el perfil y la Dell vuelve a Equilibrado." }
        Punto { nivel: 0; titulo: "Sin permisos de administrador"; detalle: "La interfaz se niega a abrirse como root." }
    }
    Tarjeta {
        titulo: "Para habilitar el refuerzo directo"; nota: "Cada paso depende del anterior"
        Repeater {
            model: ["Comprobar en este equipo que el refuerzo funciona y se puede deshacer.", "Medir qué velocidad da cada nivel y si los ventiladores son independientes.", "Tener un supervisor que devuelva el control a Dell ante cualquier fallo.", "Acordar la API de escritura y que tú la autorices."]
            RowLayout { required property string modelData; required property int index; spacing: 12; Layout.fillWidth: true
                Text { text: index + 1; color: Tema.realce; font.pixelSize: 16; font.weight: Font.DemiBold; Layout.preferredWidth: 22; horizontalAlignment: Text.AlignHCenter }
                Text { text: modelData; color: Tema.texto; font.pixelSize: 13; wrapMode: Text.WordWrap; Layout.fillWidth: true } }
        }
    }
}
