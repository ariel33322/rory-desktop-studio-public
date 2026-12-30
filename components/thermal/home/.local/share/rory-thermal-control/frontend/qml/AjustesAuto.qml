import QtQuick
import QtQuick.Layouts
Tarjeta {
    id: r
    readonly property var a: v.taller.ajustes
    titulo: "Cuándo actúa"; nota: "Valores provisionales, a falta de probarlos con tu uso diario"
    acciones: Boton { icono: "deshacer"; ayuda: "Volver a 72 °C, 58 °C y 90 s"; onClicked: v.auto.restablecer() }
    component Fila: RowLayout {
        id: f
        property string nombre
        property string nota
        property string clave
        property string unidad: "°C"
        Layout.fillWidth: true; spacing: 12
        ColumnLayout {
            spacing: 1; Layout.fillWidth: true
            Text { text: f.nombre; color: Tema.texto; font.pixelSize: 14; Layout.fillWidth: true; wrapMode: Text.WordWrap }
            Text { text: f.nota; color: Tema.tenue; font.pixelSize: 12; Layout.fillWidth: true; wrapMode: Text.WordWrap }
        }
        Campo { numero: true; sufijo: f.unidad; implicitWidth: 96; valor: r.a["auto_" + f.clave]; Accessible.name: f.nombre; onConfirmado: t => v.auto.umbral(f.clave, t) }
    }
    Fila { nombre: "Activar Rendimiento a"; nota: "Media de 10 segundos del procesador. Entre 65 y 85 °C"; clave: "inicio" }
    Fila { nombre: "Volver a Equilibrado a"; nota: "Entre 50 y 75 °C, y al menos 8 °C por debajo de activar"; clave: "fin" }
    Fila { nombre: "Tiempo mínimo en Rendimiento"; nota: "Evita arranques y paradas seguidos. Entre 30 y 600 s"; clave: "minimo"; unidad: "s" }
}
