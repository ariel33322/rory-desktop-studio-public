import QtQuick
import QtQuick.Layouts
import "StudioStyle.js" as S

// Home card for one Studio section.
Item {
    id: card
    property string title: ""
    property string description: ""
    property string symbol: ""
    property string status: ""
    // ok | off | info
    property string statusTone: "info"
    property bool featured: false
    property int appearDelay: 0
    signal clicked()
    readonly property var ui: S.of(palette)
    readonly property bool hot: mouse.containsMouse || activeFocus
    implicitHeight: Math.max(featured ? 182 : 92, grid.implicitHeight + 2 * grid.anchors.margins)
    implicitWidth: featured ? 220 : 260
    activeFocusOnTab: true
    Accessible.role: Accessible.Button
    Accessible.name: title
    Accessible.description: description + (status ? ". " + status : "")
    Keys.onReturnPressed: clicked()
    Keys.onEnterPressed: clicked()
    Keys.onSpacePressed: clicked()

    property real entrance: 1
    function play() { entrance = 0; appear.restart() }
    SequentialAnimation {
        id: appear
        PauseAnimation { duration: card.appearDelay }
        NumberAnimation { target: card; property: "entrance"; to: 1; duration: 220; easing.type: Easing.OutCubic }
    }

    Rectangle {
        id: face
        width: parent.width
        height: parent.height
        y: (card.hot ? -2 : 0) + (1 - card.entrance) * 12
        opacity: card.entrance
        radius: 14
        color: mouse.pressed ? card.ui.selected : card.hot ? card.ui.hover : card.ui.surface
        border.width: card.activeFocus ? 1.5 : 1
        border.color: card.hot ? card.ui.accent : card.ui.border
        Behavior on y { NumberAnimation { duration: S.fast; easing.type: Easing.OutCubic } }
        Behavior on color { ColorAnimation { duration: S.fast } }
        Behavior on border.color { ColorAnimation { duration: S.fast } }

        Rectangle {
            z: -1
            x: 0; y: card.hot ? 6 : 3
            width: parent.width; height: parent.height
            radius: parent.radius
            color: card.hot ? S.alpha(card.ui.accent, .16) : card.ui.shadow
            Behavior on y { NumberAnimation { duration: S.fast } }
        }
        Image {
            id: ornament
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: 5
            width: card.featured ? 40 : 30
            height: width * 108 / 86
            source: S.ornament(card.ui.theme, "floral-corner")
            mirror: true
            transform: Scale { origin.y: ornament.height / 2; yScale: -1 }
            fillMode: Image.PreserveAspectFit
            opacity: card.hot ? .42 : .14
            visible: !card.ui.legacy
            enabled: false
            Behavior on opacity { NumberAnimation { duration: S.normal } }
        }

        GridLayout {
            id: grid
            anchors.fill: parent
            anchors.margins: card.featured ? 16 : 14
            columns: card.featured ? 1 : 2
            columnSpacing: 14
            rowSpacing: 10
            Rectangle {
                Layout.alignment: Qt.AlignTop
                Layout.rowSpan: card.featured ? 1 : 2
                implicitWidth: card.featured ? 46 : 42
                implicitHeight: implicitWidth
                radius: 13
                color: card.hot ? S.alpha(card.ui.accent, .22) : card.ui.accentSoft
                border.color: S.alpha(card.ui.accent, card.hot ? .7 : .35)
                Behavior on color { ColorAnimation { duration: S.fast } }
                StudioIcon {
                    anchors.centerIn: parent
                    name: card.symbol
                    size: card.featured ? 24 : 22
                    color: card.ui.accent
                    scale: card.hot ? 1.08 : 1
                    Behavior on scale { NumberAnimation { duration: S.normal; easing.type: Easing.OutBack } }
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: card.featured
                Layout.minimumWidth: 0
                spacing: 4
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    Text {
                        Layout.fillWidth: true
                        text: card.title
                        color: card.ui.strong
                        font.pixelSize: card.featured ? 16 : 15
                        font.weight: Font.DemiBold
                        wrapMode: Text.WordWrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }
                    StudioIcon {
                        name: "chevron-right"
                        size: 15
                        color: card.hot ? card.ui.accent : card.ui.faint
                        opacity: card.hot ? 1 : .6
                    }
                }
                Text {
                    Layout.fillWidth: true
                    text: card.description
                    color: card.ui.muted
                    font.pixelSize: S.type.small
                    wrapMode: Text.WordWrap
                    maximumLineCount: card.featured ? 3 : 2
                    elide: Text.ElideRight
                    lineHeight: 1.1
                }
                Item { Layout.fillHeight: true; visible: card.featured }
                RowLayout {
                    visible: card.status !== ""
                    Layout.fillWidth: true
                    Layout.topMargin: card.featured ? 0 : 2
                    spacing: 6
                    Rectangle {
                        implicitWidth: 7; implicitHeight: 7; radius: 3.5
                        color: card.statusTone === "ok" ? card.ui.saved : card.statusTone === "off" ? card.ui.none : card.ui.accent
                    }
                    Text {
                        Layout.fillWidth: true
                        text: card.status
                        color: card.ui.text
                        font.pixelSize: S.type.caption
                        elide: Text.ElideRight
                    }
                }
            }
        }
    }
    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: { card.forceActiveFocus(); card.clicked() }
    }
}
