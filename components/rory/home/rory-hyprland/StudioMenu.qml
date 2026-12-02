import QtQuick
import QtQuick.Controls
import "StudioStyle.js" as S

Menu {
    id: menu
    readonly property var ui: S.of(parent ? parent.palette : null)
    padding: 5
    margins: 6
    width: Math.min(implicitWidth, Math.max(160, parent ? parent.width - 12 : implicitWidth))
    background: Rectangle {
        color: menu.ui.legacy ? "#29232a" : menu.ui.popup
        radius: menu.ui.legacy ? 7 : 10
        border.color: menu.ui.legacy ? "#704653" : menu.ui.popupBorder
        Rectangle {
            visible: !menu.ui.legacy
            z: -1; y: 4
            width: parent.width; height: parent.height
            radius: parent.radius
            color: menu.ui.shadow
        }
    }
    enter: Transition {
        enabled: !menu.ui.legacy
        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: S.fast; easing.type: Easing.OutCubic }
        NumberAnimation { property: "scale"; from: .96; to: 1; duration: S.fast; easing.type: Easing.OutCubic }
    }
    exit: Transition {
        enabled: !menu.ui.legacy
        NumberAnimation { property: "opacity"; to: 0; duration: 90; easing.type: Easing.InCubic }
    }
}
