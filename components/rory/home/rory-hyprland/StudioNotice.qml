pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import "StudioStyle.js" as S

// Highlighted message that asks for a decision (unsaved changes, deletions…).
Rectangle {
    id: notice
    property string title: ""
    property string text: ""
    property string symbol: "info"
    default property alias content: actions.data
    readonly property var ui: S.of(palette)
    Layout.fillWidth: true
    implicitHeight: column.implicitHeight + 24
    radius: 10
    color: S.alpha(ui.accentSoft, .9)
    border.color: S.alpha(ui.accent, .5)
    Rectangle {
        x: 0; y: 10
        width: 3; height: parent.height - 20
        radius: 1.5
        color: notice.ui.accent
    }
    ColumnLayout {
        id: column
        x: 16; y: 12
        width: parent.width - 30
        spacing: 8
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            StudioIcon { name: notice.symbol; size: 17; color: notice.ui.accent }
            Text {
                Layout.fillWidth: true
                text: notice.title
                color: notice.ui.strong
                font.pixelSize: S.type.section
                font.weight: Font.DemiBold
                wrapMode: Text.WordWrap
            }
        }
        Text {
            Layout.fillWidth: true
            visible: notice.text !== ""
            text: notice.text
            textFormat: Text.PlainText
            color: notice.ui.text
            font.pixelSize: S.type.small
            wrapMode: Text.WordWrap
        }
        Flow {
            id: actions
            Layout.fillWidth: true
            spacing: 6
        }
    }
}
