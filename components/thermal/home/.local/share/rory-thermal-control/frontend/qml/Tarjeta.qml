import QtQuick
import QtQuick.Layouts
Item {
    id: r
    property string titulo
    property string nota
    property color trazo: Tema.borde
    default property alias contenido: cuerpo.data
    property alias acciones: extra.data
    Layout.fillWidth: true
    implicitHeight: col.implicitHeight + 2 * Tema.margen
    implicitWidth: 260
    Corte { anchors.fill: parent; trazo: r.trazo }
    // Filigrana del escritorio, detrás del contenido
    Image { visible: Tema.gotico; source: "filigrana.svg"; sourceSize: Qt.size(56, 70); width: 28; height: 35; mirror: true; mirrorVertically: true; opacity: .7; anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 3 }
    ColumnLayout {
        id: col
        anchors.fill: parent; anchors.margins: Tema.margen
        spacing: 12
        RowLayout {
            visible: r.titulo !== ""
            Layout.fillWidth: true
            spacing: 8
            ColumnLayout {
                spacing: 2
                Layout.fillWidth: true
                Text { text: r.titulo; color: Tema.titulo; font.family: Tema.letraTitulo; font.pixelSize: Tema.gotico ? 17 : 15; font.weight: Font.DemiBold; Layout.fillWidth: true; elide: Text.ElideRight }
                Text { visible: r.nota !== ""; text: r.nota; color: Tema.tenue; font.pixelSize: 12; Layout.fillWidth: true; wrapMode: Text.WordWrap }
            }
            RowLayout { id: extra; spacing: 6; Layout.alignment: Qt.AlignTop }
        }
        ColumnLayout { id: cuerpo; spacing: 10; Layout.fillWidth: true; Layout.maximumWidth: Number.POSITIVE_INFINITY; Layout.fillHeight: true }
    }
}
