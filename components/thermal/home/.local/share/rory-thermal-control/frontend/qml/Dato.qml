import QtQuick
import QtQuick.Layouts
RowLayout {
    id: r
    property string nombre
    property string valor
    property string nota
    property color marca: "transparent"
    Layout.fillWidth: true
    spacing: 8
    Rectangle { visible: r.marca.a > 0; width: 12; height: 3; color: r.marca }
    ColumnLayout {
        spacing: 1; Layout.fillWidth: true
        Text { text: r.nombre; color: Tema.secundario; font.pixelSize: 13; Layout.fillWidth: true; elide: Text.ElideRight }
        Text { visible: r.nota !== ""; text: r.nota; color: Tema.tenue; font.pixelSize: 12; Layout.fillWidth: true; wrapMode: Text.WordWrap }
    }
    Text { text: r.valor; color: Tema.texto; font.pixelSize: 15; font.weight: Font.DemiBold; font.features: ({ "tnum": 1 }) }
}
