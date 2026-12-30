import QtQuick
import QtQuick.Controls.Basic
TextField {
    id: r
    property bool numero: false
    property string sufijo
    signal confirmado(string valor)
    property string valor
    text: valor
    implicitHeight: 34; implicitWidth: 160
    leftPadding: 10; rightPadding: 10 + (sufijo ? suf.implicitWidth + 4 : 0)
    color: enabled ? Tema.texto : Tema.tenue
    placeholderTextColor: Tema.tenue
    selectionColor: Tema.acento; selectedTextColor: Tema.sobreAcento
    font.pixelSize: 13; selectByMouse: true
    verticalAlignment: TextInput.AlignVCenter
    inputMethodHints: numero ? Qt.ImhFormattedNumbersOnly : Qt.ImhNone
    onTextChanged: if (!activeFocus) cursorPosition = 0
    onActiveFocusChanged: if (!activeFocus) cursorPosition = 0
    onEditingFinished: { if (text !== valor) confirmado(text); text = Qt.binding(() => r.valor) }
    Keys.onEscapePressed: { text = Qt.binding(() => r.valor); focus = false }
    background: Rectangle { radius: Tema.radio; color: Tema.campo; border.width: r.activeFocus ? 2 : 1; border.color: r.activeFocus ? Tema.gotico ? Tema.realce : Tema.acento : Tema.bordeControl }
    Text { id: suf; text: r.sufijo; color: Tema.tenue; font.pixelSize: 12; anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter }
}
