import QtQuick
import QtQuick.Layouts
Tarjeta {
    id: r
    readonly property var lista: (v.auto.datos.eventos ?? []).slice(0, 12)
    titulo: "Activaciones y recuperaciones"; nota: v.auto.datos.fallo_registro || (v.auto.datos.registro ? "Guardado en " + v.auto.datos.registro : "")
    Text { visible: !r.lista.length; text: "Todavía no hay nada registrado."; color: Tema.tenue; font.pixelSize: 13 }
    Repeater {
        model: r.lista
        RowLayout {
            id: f
            required property var modelData
            readonly property string t: modelData.tipo
            Layout.fillWidth: true; spacing: 10
            Icono { nombre: f.t === "activacion" ? "ventilador" : f.t === "aviso" ? "aviso" : f.t === "ajuste" ? "ajustes" : "bien"; color: f.t === "activacion" || f.t === "aviso" ? Tema.aviso : f.t === "ajuste" ? Tema.tenue : Tema.bien; width: 17; height: 17; Layout.alignment: Qt.AlignTop }
            Text { text: (f.modelData.hora ?? "").slice(5, 16); color: Tema.tenue; font.pixelSize: 12; font.features: ({ "tnum": 1 }); Layout.alignment: Qt.AlignTop; Layout.topMargin: 1 }
            Text {
                Layout.fillWidth: true; wrapMode: Text.WordWrap; color: Tema.texto; font.pixelSize: 13
                text: f.modelData.texto + (Tema.hay(f.modelData.duracion) ? ". Duró " + f.modelData.duracion + " s, máximo " + Tema.temp(f.modelData.maximo) : "")
            }
        }
    }
}
