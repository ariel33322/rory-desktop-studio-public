pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import "../StudioStyle.js" as S

// Information card of the monitor, in Studio's visual language.
Rectangle {
    id: card
    property string title: ""
    property string symbol: ""
    property string note: ""
    property var ui: S.tokens("sakura")
    default property alias content: body.data
    property real padding: 12
    implicitHeight: body.implicitHeight + head.implicitHeight + padding * 2 + (head.visible ? 8 : 0)
    radius: 14
    color: S.alpha(ui.surface, .82)
    border.color: ui.border
    Rectangle { anchors.fill: parent; anchors.margins: 3; radius: 11; color: "transparent"; border.color: S.alpha(card.ui.accent, .08) }
    RowLayout {
        id: head
        visible: card.title !== ""
        x: card.padding; y: card.padding
        width: card.width - card.padding * 2
        spacing: 7
        Text { visible: card.symbol !== ""; text: card.symbol; color: card.ui.accent; font.pixelSize: 14 }
        Text { Layout.fillWidth: true; text: card.title; color: card.ui.strong; font.pixelSize: 13; font.weight: Font.DemiBold; elide: Text.ElideRight }
        Text { visible: card.note !== ""; text: card.note; color: card.ui.faint; font.pixelSize: 11; elide: Text.ElideLeft; Layout.maximumWidth: card.width * .55 }
    }
    ColumnLayout {
        id: body
        x: card.padding
        y: head.visible ? head.y + head.height + 8 : card.padding
        width: card.width - card.padding * 2
        spacing: 8
    }
}
