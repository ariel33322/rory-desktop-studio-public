import QtQuick
Rectangle {
    id: r
    property string texto
    property string icono
    property color tono: Tema.secundario
    implicitWidth: f.implicitWidth + 16; implicitHeight: 24; radius: Tema.gotico ? 8 : 4
    color: Qt.alpha(tono, .12); border.color: Qt.alpha(tono, .55)
    Row {
        id: f
        anchors.centerIn: parent; spacing: 5
        Icono { visible: r.icono !== ""; nombre: r.icono; color: r.tono; width: 14; height: 14; anchors.verticalCenter: parent.verticalCenter }
        Text { text: r.texto; color: Tema.texto; font.pixelSize: 12; font.weight: Font.Medium; anchors.verticalCenter: parent.verticalCenter }
    }
}
