import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "StudioStyle.js" as S

// On/off setting. Themed surfaces draw a switch; the legacy look keeps the checkbox.
CheckBox {
    id: control
    readonly property var ui: S.of(palette)
    implicitHeight: Math.max(34, contentItem.implicitHeight + 8)
    implicitWidth: text.length ? 180 : (ui.legacy ? 28 : 40)
    Layout.minimumWidth: 0
    Layout.fillWidth: text.length > 0
    spacing: 8
    font.pixelSize: 13
    leftPadding: 0
    rightPadding: 0
    hoverEnabled: true

    indicator: Item {
        x: control.leftPadding
        y: (control.height - height) / 2
        width: control.ui.legacy ? 20 : 36
        height: 20
        Rectangle {
            visible: control.ui.legacy
            anchors.fill: parent
            radius: 5
            color: control.checked ? control.ui.toggleOn : control.ui.toggleOff
            border.color: control.visualFocus ? "#bc7186" : control.ui.toggleBorder
            Text {
                anchors.centerIn: parent
                text: control.checked ? "✓" : ""
                font.pixelSize: 14
                color: control.enabled ? control.ui.check : "#93828b"
            }
        }
        Rectangle {
            id: track
            visible: !control.ui.legacy
            anchors.fill: parent
            radius: height / 2
            opacity: control.enabled ? 1 : .45
            color: control.checked ? control.ui.toggleOn : control.ui.toggleOff
            border.color: control.visualFocus ? control.ui.strong : control.checked ? control.ui.accent2
                : control.hovered ? control.ui.borderStrong : control.ui.toggleBorder
            Behavior on color { ColorAnimation { duration: S.fast } }
            Rectangle {
                width: 14; height: 14; radius: 7
                y: 3
                x: control.checked ? track.width - width - 3 : 3
                color: control.checked ? control.ui.onAccent : control.ui.muted
                Behavior on x { NumberAnimation { duration: S.normal; easing.type: Easing.OutCubic } }
                Behavior on color { ColorAnimation { duration: S.fast } }
            }
        }
    }
    contentItem: Text {
        text: control.text
        font: control.font
        color: control.enabled ? (control.ui.legacy ? "#ded5da" : control.ui.text) : (control.ui.legacy ? "#877b83" : control.ui.disabled)
        leftPadding: control.ui.legacy ? 28 : 46
        verticalAlignment: Text.AlignVCenter
        wrapMode: Text.WordWrap
    }
}
