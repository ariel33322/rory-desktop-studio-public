import QtQuick
import QtQuick.Layouts
// Dos cosas distintas: el aviso lo elige el usuario, el límite lo fija el fabricante y no se puede tocar
Tarjeta {
    id: r
    readonly property var a: v.taller.ajustes
    readonly property var nombres: ({ tctl: "Procesador", dgpu_edge: "Gráfica, general", dgpu_junction: "Gráfica, punto más caliente", dgpu_mem: "Memoria de la gráfica", subida: "Sube con los ventiladores al máximo" })
    titulo: "Avisos de temperatura"; nota: "Solo informan. No apagan el equipo, no cierran programas y no cambian la ventilación"
    trazo: v.enLimite ? Tema.critico : v.hayAltas ? Tema.aviso : Tema.borde
    acciones: [
        Boton { icono: "deshacer"; ayuda: "Volver a los avisos iniciales"; onClicked: v.alertas.restablecer() },
        Interruptor { Accessible.name: "Avisos de temperatura"; checked: r.a.alertas; onToggled: { v.taller.ajustar("alertas", checked); checked = Qt.binding(() => r.a.alertas) } }
    ]
    Repeater {
        model: ["tctl", "dgpu_edge", "dgpu_junction", "dgpu_mem"]
        RowLayout {
            id: f
            required property string modelData
            readonly property string n: r.nombres[modelData]
            Layout.fillWidth: true; spacing: 12
            Icono { nombre: v.elevada(f.modelData) ? "aviso" : "bien"; color: v.elevada(f.modelData) ? Tema.aviso : Tema.tenue; width: 18; height: 18; opacity: v.real && Tema.hay(v.temps[f.modelData]) ? 1 : 0 }
            ColumnLayout {
                spacing: 1; Layout.fillWidth: true
                Text { text: f.n; color: Tema.texto; font.pixelSize: 14; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                Text { text: (v.real ? "Ahora " + Tema.temp(v.temps[f.modelData]) + ". " : "") + (f.modelData === "tctl" ? "Máximo de AMD para este procesador: " : "Crítico según el controlador de AMD: ") + Tema.temp(v.alertas.limites[f.modelData]); color: Tema.tenue; font.pixelSize: 12; Layout.fillWidth: true; wrapMode: Text.WordWrap }
            }
            Text { text: "Avisar a"; color: Tema.secundario; font.pixelSize: 13 }
            Campo { enabled: r.a.alertas; numero: true; sufijo: "°C"; implicitWidth: 96; valor: r.a["alerta_" + f.modelData]; Accessible.name: "Avisar: " + f.n; onConfirmado: t => v.alertas.umbral(f.modelData, t) }
        }
    }
    Text { text: "También avisa si la temperatura sigue subiendo con los dos ventiladores al máximo. Mientras simulas no se vigila el equipo."; color: Tema.tenue; font.pixelSize: 12; wrapMode: Text.WordWrap; Layout.fillWidth: true }
    Text { visible: v.alertas.error !== ""; text: v.alertas.error; color: Tema.critico; font.pixelSize: 13; wrapMode: Text.WordWrap; Layout.fillWidth: true }
    Boton { text: "Probar notificación"; icono: "aviso"; onClicked: v.alertas.probar() }
    Text { visible: v.alertas.recientes.length > 0; text: "Últimos avisos"; color: Tema.texto; font.pixelSize: 14; font.weight: Font.DemiBold; Layout.topMargin: 4 }
    Repeater {
        model: v.alertas.recientes.slice(0, 8)
        Dato {
            required property var modelData
            nombre: r.nombres[modelData.sensor] ?? modelData.sensor
            nota: (modelData.hora ?? "").slice(0, 16).replace("T", " ") + (Tema.hay(modelData.duracion) ? ". Duró " + (modelData.duracion < 60 ? Math.round(modelData.duracion) + " s" : Math.floor(modelData.duracion / 60) + " min " + Math.round(modelData.duracion % 60) + " s") : ". Sigue activo")
            valor: Tema.hay(modelData.maximo) ? "Máx. " + Tema.temp(modelData.maximo) : ""
        }
    }
}
