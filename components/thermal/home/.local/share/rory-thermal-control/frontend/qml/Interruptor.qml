import QtQuick
import QtQuick.Controls.Basic
Switch {
    id: r
    padding: 0; spacing: 10
    font.pixelSize: 13
    indicator: Rectangle {
        x: 0; anchors.verticalCenter: parent.verticalCenter
        width: 38; height: 21; radius: 11
        color: r.checked ? Tema.acento : Tema.gotico ? Tema.campo : Tema.elevada
        border.color: r.visualFocus ? Tema.texto : r.checked ? Tema.acento : Tema.tenue; border.width: r.visualFocus ? 2 : 1
        Rectangle {
            width: 15; height: 15; radius: 8; y: 3
            x: r.checked ? 20 : 3; color: r.checked ? Tema.sobreAcento : Tema.secundario
            Behavior on x { NumberAnimation { duration: Tema.ms(140); easing.type: Easing.OutCubic } }
        }
    }
    contentItem: Text { leftPadding: r.text ? 48 : 38; text: r.text; color: Tema.texto; font: r.font; verticalAlignment: Text.AlignVCenter; wrapMode: Text.WordWrap }
}
