pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "StudioStyle.js" as S

// Segmented tabs with icons and a sliding indicator. Narrow windows get a
// selector instead, so every category stays reachable.
Item {
    id: tabs
    // [{title, symbol}]
    property var model: []
    property int currentIndex: 0
    property string namePrefix: ""
    property string compactName: ""
    property real compactWidth: 0
    readonly property bool compact: width > 0 && width < compactWidth
    readonly property bool stacked: model.length > 3
    signal activated(int index)
    readonly property var ui: S.of(palette)
    implicitHeight: compact ? 36 : stacked ? 62 : 42

    StudioCombo {
        objectName: tabs.compactName
        anchors.fill: parent
        visible: tabs.compact
        model: tabs.model.map(entry => entry.title)
        symbols: tabs.model.map(entry => entry.symbol)
        currentIndex: tabs.currentIndex
        onActivated: index => { tabs.activated(index); currentIndex = Qt.binding(() => tabs.currentIndex) }
    }

    Rectangle {
        id: track
        anchors.fill: parent
        visible: !tabs.compact
        radius: 12
        color: tabs.ui.field
        border.color: tabs.ui.border

        Rectangle {
            id: indicator
            readonly property Item target: repeater.count > 0 ? repeater.itemAt(Math.max(0, Math.min(tabs.currentIndex, repeater.count - 1))) : null
            x: target ? target.x + row.x : 0
            y: 4
            width: target ? target.width : 0
            height: parent.height - 8
            radius: 9
            color: tabs.ui.selected
            border.color: S.alpha(tabs.ui.accent, .45)
            Behavior on x { NumberAnimation { duration: S.normal; easing.type: Easing.OutCubic } }
            Behavior on width { NumberAnimation { duration: S.normal; easing.type: Easing.OutCubic } }
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 3
                width: Math.min(28, parent.width * .4)
                height: 2
                radius: 1
                color: tabs.ui.accent
            }
        }

        RowLayout {
            id: row
            anchors.fill: parent
            anchors.margins: 4
            spacing: 2
            Repeater {
                id: repeater
                model: tabs.model
                delegate: AbstractButton {
                    id: tab
                    required property var modelData
                    required property int index
                    readonly property bool current: index === tabs.currentIndex
                    objectName: tabs.namePrefix ? tabs.namePrefix + modelData.title : ""
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.minimumWidth: 0
                    checkable: true
                    checked: current
                    hoverEnabled: true
                    text: modelData.title
                    Accessible.name: modelData.title
                    ToolTip.visible: hovered && label.truncated
                    ToolTip.text: modelData.title
                    ToolTip.delay: 450
                    onClicked: { checked = Qt.binding(() => tab.current); tabs.activated(index) }
                    background: Rectangle {
                        radius: 9
                        color: !tab.current && tab.hovered ? S.alpha(tabs.ui.hover, .7) : "transparent"
                        border.width: tab.visualFocus ? 1 : 0
                        border.color: tabs.ui.focus
                        Behavior on color { ColorAnimation { duration: S.fast } }
                    }
                    contentItem: Item {
                        GridLayout {
                            anchors.centerIn: parent
                            width: Math.min(implicitWidth, parent.width - 6)
                            columns: tabs.stacked ? 1 : 2
                            rowSpacing: 3
                            columnSpacing: 7
                            StudioIcon {
                                Layout.alignment: Qt.AlignHCenter
                                name: tab.modelData.symbol ?? ""
                                size: tabs.stacked ? 18 : 16
                                color: tab.current ? tabs.ui.accent : tab.hovered ? tabs.ui.text : tabs.ui.muted
                                Behavior on color { ColorAnimation { duration: S.fast } }
                            }
                            Text {
                                id: label
                                Layout.fillWidth: true
                                Layout.maximumWidth: tab.width - 8
                                horizontalAlignment: Text.AlignHCenter
                                text: tab.modelData.title
                                color: tab.current ? tabs.ui.strong : tab.hovered ? tabs.ui.text : tabs.ui.muted
                                font.pixelSize: tabs.stacked ? S.type.caption : S.type.body
                                font.weight: tab.current ? Font.DemiBold : Font.Normal
                                wrapMode: tabs.stacked ? Text.WordWrap : Text.NoWrap
                                maximumLineCount: tabs.stacked ? 2 : 1
                                lineHeight: .95
                                elide: Text.ElideRight
                                Behavior on color { ColorAnimation { duration: S.fast } }
                            }
                        }
                    }
                }
            }
        }
    }
}
