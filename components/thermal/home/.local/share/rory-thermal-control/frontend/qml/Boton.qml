import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
Button {
    id: r
    property string icono
    property bool principal: false
    property string ayuda
    implicitHeight: 34
    leftPadding: text ? 12 : 8; rightPadding: leftPadding; topPadding: 0; bottomPadding: 0
    hoverEnabled: true
    Accessible.name: text || ayuda
    ToolTip.visible: ayuda !== "" && (hovered || visualFocus); ToolTip.text: ayuda; ToolTip.delay: 500
    readonly property color tinta: !enabled ? Tema.tenue : principal ? Tema.sobreAcento : Tema.texto
    contentItem: Row {
        spacing: 7
        Icono { visible: r.icono !== ""; nombre: r.icono; color: r.tinta; width: 17; height: 17; anchors.verticalCenter: parent.verticalCenter }
        Text { visible: r.text !== ""; text: r.text; color: r.tinta; font.pixelSize: 13; font.weight: Font.Medium; anchors.verticalCenter: parent.verticalCenter }
    }
    background: Rectangle {
        radius: Tema.radio
        color: !r.enabled ? "transparent" : r.principal ? Qt.lighter(Tema.acento, r.hovered ? 1.12 : 1) : r.down ? Tema.gotico ? Tema.elegida : Tema.borde : r.hovered ? Tema.sobrevolar : Tema.elevada
        border.width: r.visualFocus ? 2 : 1
        border.color: r.visualFocus ? Tema.texto : r.principal && r.enabled ? Tema.acento : r.hovered && r.enabled && Tema.gotico ? Tema.marco : Tema.bordeControl
        Behavior on color { ColorAnimation { duration: Tema.ms(120) } }
    }
}
