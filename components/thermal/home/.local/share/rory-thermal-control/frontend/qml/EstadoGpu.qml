import QtQuick
import QtQuick.Layouts
// Sustituye al medidor cuando no hay temperatura que enseñar: nunca un cero ni una aguja en el mínimo
Item {
    implicitWidth: 168; implicitHeight: 150
    ColumnLayout {
        anchors.fill: parent; spacing: 10
        Item { Layout.fillHeight: true }
        Icono { nombre: v.gpuEstado.i; color: v.gpuEstado.c; width: 46; height: 46; Layout.preferredWidth: 46; Layout.preferredHeight: 46; Layout.alignment: Qt.AlignHCenter }
        Text { text: "Sin temperatura"; color: Tema.secundario; font.pixelSize: 13; Layout.alignment: Qt.AlignHCenter }
        Item { Layout.fillHeight: true }
    }
}
