pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "StudioStyle.js" as S

// "Restaurar" with an inline confirmation, so a stray click never discards work.
ColumnLayout {
    id: reset
    required property string text
    property string detail: "Solo se restauran los ajustes de esta categoría."
    property bool asking: false
    signal confirmed()
    readonly property var ui: S.of(palette)
    Layout.fillWidth: true
    Layout.topMargin: 4
    spacing: 6
    onVisibleChanged: if (!visible) asking = false
    StudioButton {
        visible: !reset.asking
        text: reset.text
        symbol: "refresh"
        kind: "ghost"
        onClicked: reset.asking = true
    }
    StudioNotice {
        Layout.fillWidth: true
        visible: reset.asking
        symbol: "refresh"
        title: reset.text + "?"
        text: reset.detail
        StudioButton { text: "Restaurar"; kind: "danger"; onClicked: { reset.asking = false; reset.confirmed() } }
        StudioButton { text: "Cancelar"; kind: "ghost"; onClicked: reset.asking = false }
    }
}
