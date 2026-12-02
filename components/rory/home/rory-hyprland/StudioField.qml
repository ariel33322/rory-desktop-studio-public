import QtQuick
import QtQuick.Controls
import "StudioStyle.js" as S

TextField {
    id: control
    readonly property var ui: S.of(palette)
    implicitHeight: 34
    implicitWidth: 96
    color: enabled ? (ui.legacy ? "#ece7e9" : ui.text) : (ui.legacy ? "#877e83" : ui.disabled)
    placeholderTextColor: ui.placeholder
    selectionColor: ui.selection
    selectedTextColor: ui.selectionText
    font.pixelSize: 14
    leftPadding: 10
    rightPadding: 10
    hoverEnabled: true
    background: Rectangle {
        radius: control.ui.radius
        color: control.enabled ? control.ui.fieldBg : control.ui.fieldDisabled
        border.width: !control.ui.legacy && control.activeFocus ? 1.5 : 1
        border.color: control.activeFocus ? control.ui.focus
            : !control.ui.legacy && control.hovered && control.enabled ? control.ui.borderStrong : control.ui.fieldBorder
        Behavior on border.color { enabled: !control.ui.legacy; ColorAnimation { duration: S.fast } }
    }
}
