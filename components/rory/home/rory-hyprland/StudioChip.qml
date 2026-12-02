import QtQuick
import QtQuick.Controls
import "StudioStyle.js" as S

// Small rounded status label: an optional dot or icon, then text.
Rectangle {
    id: chip
    property string text: ""
    property string symbol: ""
    property color dot: "transparent"
    property bool showDot: false
    property string hint: ""
    property bool interactive: false
    signal clicked()
    readonly property var ui: S.of(palette)
    implicitHeight: 26
    implicitWidth: Math.min(maximumWidth, row.implicitWidth + 20)
    property real maximumWidth: 320
    radius: height / 2
    color: mouse.containsMouse && interactive ? ui.hover : S.alpha(ui.surface, .9)
    border.color: mouse.containsMouse && interactive ? ui.borderStrong : ui.border
    Accessible.role: interactive ? Accessible.Button : Accessible.StaticText
    Accessible.name: hint || text
    Behavior on color { ColorAnimation { duration: S.fast } }
    Row {
        id: row
        anchors.centerIn: parent
        spacing: 6
        Rectangle {
            visible: chip.showDot
            anchors.verticalCenter: parent.verticalCenter
            width: 8; height: 8; radius: 4
            color: chip.dot
            Behavior on color { ColorAnimation { duration: S.normal } }
        }
        StudioIcon {
            visible: chip.symbol !== ""
            anchors.verticalCenter: parent.verticalCenter
            name: chip.symbol
            size: 14
            color: chip.ui.accent
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, chip.maximumWidth - 34)
            text: chip.text
            color: chip.ui.text
            font.pixelSize: S.type.caption
            elide: Text.ElideRight
        }
    }
    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        enabled: chip.interactive || chip.hint !== ""
        cursorShape: chip.interactive ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: if (chip.interactive) chip.clicked()
    }
    ToolTip.visible: mouse.containsMouse && hint !== ""
    ToolTip.text: hint
    ToolTip.delay: 450
}
