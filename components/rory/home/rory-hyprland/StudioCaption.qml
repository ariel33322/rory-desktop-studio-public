import QtQuick
import QtQuick.Layouts
import "StudioStyle.js" as S

// Small uppercase label that separates essential and advanced blocks.
RowLayout {
    id: caption
    property string text: ""
    property string hint: ""
    readonly property var ui: S.of(palette)
    Layout.fillWidth: true
    Layout.topMargin: 4
    spacing: 8
    Text {
        text: caption.text.toUpperCase()
        color: caption.ui.accent
        font.pixelSize: 11
        font.weight: Font.DemiBold
        font.letterSpacing: 1.6
    }
    Rectangle {
        Layout.fillWidth: true
        Layout.alignment: Qt.AlignVCenter
        implicitHeight: 1
        color: caption.ui.border
    }
    Text {
        visible: caption.hint !== ""
        text: caption.hint
        color: caption.ui.faint
        font.pixelSize: 11
    }
}
