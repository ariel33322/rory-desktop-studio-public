import QtQuick
import QtQuick.Controls.Basic
ComboBox {
    id: r
    implicitHeight: 34; implicitWidth: 190
    font.pixelSize: 13
    leftPadding: 10
    contentItem: Text { text: r.displayText; color: Tema.texto; font: r.font; verticalAlignment: Text.AlignVCenter; elide: Text.ElideRight; rightPadding: 24 }
    indicator: Icono { nombre: "bajar"; width: 15; height: 15; x: r.width - 24; anchors.verticalCenter: parent.verticalCenter }
    background: Rectangle { radius: Tema.radio; color: r.hovered ? Tema.sobrevolar : Tema.gotico ? Tema.campo : Tema.elevada; border.width: r.visualFocus ? 2 : 1; border.color: r.visualFocus ? Tema.texto : r.popup.visible && Tema.gotico ? Tema.marco : Tema.bordeControl }
    delegate: ItemDelegate {
        id: fila
        required property var modelData
        required property int index
        width: ListView.view.width; height: 34
        highlighted: r.highlightedIndex === index
        contentItem: Text { text: fila.modelData[r.textRole] ?? fila.modelData; color: Tema.texto; font.pixelSize: 13; font.weight: r.currentIndex === fila.index ? Font.Bold : Font.Normal; verticalAlignment: Text.AlignVCenter; elide: Text.ElideRight }
        background: Rectangle {
            radius: Tema.gotico ? 6 : 0; color: fila.highlighted ? Tema.gotico ? Tema.elegida : Tema.borde : "transparent"
            Rectangle { visible: Tema.gotico && r.currentIndex === fila.index; x: 2; width: 3; height: 16; radius: 2; color: Tema.acento; anchors.verticalCenter: parent.verticalCenter }
        }
    }
    popup: Popup {
        y: r.height + 4; width: r.width; padding: 4
        implicitHeight: Math.min(contentItem.implicitHeight + 8, 300)
        contentItem: ListView { clip: true; implicitHeight: contentHeight; model: r.popup.visible ? r.delegateModel : null; currentIndex: r.highlightedIndex }
        background: Rectangle { color: Tema.gotico ? Tema.superficie : Tema.elevada; border.color: Tema.borde; radius: Tema.radio }
    }
}
