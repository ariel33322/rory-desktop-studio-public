import QtQuick
import QtQuick.Controls
import "StudioStyle.js" as S

MenuItem {
    id: control
    readonly property var ui: S.of(control.menu && control.menu.parent ? control.menu.parent.palette : null)
    implicitHeight: 36
    font.pixelSize: 13
    Accessible.name: text
    ToolTip.visible: hovered
    ToolTip.text: text
    contentItem: Text {
        text: control.text
        font: control.font
        color: control.enabled ? control.ui.menuText : control.ui.menuDisabled
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
        leftPadding: 8
        rightPadding: 8
    }
    background: Rectangle {
        radius: control.ui.legacy ? 4 : 6
        color: control.highlighted ? (control.ui.legacy ? "#57323f" : control.ui.hover) : "transparent"
        Behavior on color { enabled: !control.ui.legacy; ColorAnimation { duration: 90 } }
    }
}
