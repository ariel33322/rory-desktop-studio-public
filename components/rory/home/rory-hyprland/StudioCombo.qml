pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import "StudioStyle.js" as S

ComboBox {
    id: control
    readonly property var ui: S.of(palette)
    // Optional StudioIcon names, parallel to the model entries.
    property var symbols: []
    function symbolAt(index) { return control.ui.legacy || index < 0 ? "" : String(symbols[index] ?? "") }
    implicitHeight: 36
    implicitWidth: 160
    leftPadding: symbolAt(currentIndex) !== "" ? 36 : 10
    rightPadding: 30
    font.pixelSize: 13
    hoverEnabled: true

    contentItem: Text {
        text: control.displayText
        font: control.font
        color: control.enabled ? (control.ui.legacy ? "#e8dfe4" : control.ui.text) : (control.ui.legacy ? "#887981" : control.ui.disabled)
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
    }
    StudioIcon {
        x: 11
        anchors.verticalCenter: parent.verticalCenter
        visible: control.symbolAt(control.currentIndex) !== ""
        name: control.symbolAt(control.currentIndex)
        size: 17
        color: control.ui.accent
    }
    indicator: Item {
        x: control.width - width - 8
        y: (control.height - height) / 2
        width: 18
        height: 18
        Text {
            anchors.centerIn: parent
            visible: control.ui.legacy
            text: "▾"
            color: control.ui.indicator
            font.pixelSize: 14
        }
        StudioIcon {
            anchors.centerIn: parent
            visible: !control.ui.legacy
            name: "chevron-down"
            size: 16
            color: control.popup.visible ? control.ui.accent : control.ui.indicator
            rotation: control.popup.visible ? 180 : 0
            Behavior on rotation { NumberAnimation { duration: S.normal; easing.type: Easing.OutCubic } }
        }
    }
    background: Rectangle {
        radius: control.ui.radius
        color: control.down ? control.ui.comboDown : !control.ui.legacy && control.hovered && control.enabled ? control.ui.controlHover : control.ui.comboBg
        border.color: control.visualFocus || (!control.ui.legacy && control.popup.visible) ? control.ui.focus
            : !control.ui.legacy && control.hovered ? control.ui.borderStrong : control.ui.comboBorder
        Behavior on color { enabled: !control.ui.legacy; ColorAnimation { duration: S.fast } }
        Behavior on border.color { enabled: !control.ui.legacy; ColorAnimation { duration: S.fast } }
    }
    delegate: ItemDelegate {
        id: entry
        required property var modelData
        required property int index
        width: control.ui.legacy || !ListView.view ? control.width : ListView.view.width
        height: 34
        text: control.textRole ? String(modelData[control.textRole]) : String(modelData)
        highlighted: control.highlightedIndex === index
        leftPadding: control.symbolAt(index) !== "" ? 36 : 12
        contentItem: Text {
            text: entry.text
            color: control.ui.legacy ? "#eee5ea" : entry.index === control.currentIndex ? control.ui.strong : control.ui.text
            font.pixelSize: 13
            font.weight: !control.ui.legacy && entry.index === control.currentIndex ? Font.DemiBold : Font.Normal
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
        }
        StudioIcon {
            x: 11
            anchors.verticalCenter: parent.verticalCenter
            visible: control.symbolAt(entry.index) !== ""
            name: control.symbolAt(entry.index)
            size: 16
            color: entry.index === control.currentIndex ? control.ui.accent : control.ui.muted
        }
        background: Rectangle {
            radius: control.ui.legacy ? 4 : 6
            color: entry.highlighted ? control.ui.itemHover : control.ui.itemBg
            Rectangle {
                visible: !control.ui.legacy && entry.index === control.currentIndex
                x: 2; width: 3; radius: 1.5
                height: parent.height - 14
                anchors.verticalCenter: parent.verticalCenter
                color: control.ui.accent
            }
        }
    }
    popup: Popup {
        y: control.height + 4
        width: control.width
        padding: 5
        implicitHeight: Math.min(contentItem.implicitHeight + 10, 250)
        contentItem: ListView {
            clip: true
            implicitHeight: contentHeight
            model: control.popup.visible ? control.delegateModel : null
            currentIndex: control.highlightedIndex
            highlightMoveDuration: 0
            ScrollBar.vertical: ScrollBar {}
        }
        background: Rectangle {
            radius: control.ui.legacy ? 7 : 10
            color: control.ui.popup
            border.color: control.ui.popupBorder
            Rectangle {
                visible: !control.ui.legacy
                z: -1; x: 0; y: 4
                width: parent.width; height: parent.height
                radius: parent.radius
                color: control.ui.shadow
            }
        }
        enter: Transition {
            enabled: !control.ui.legacy
            NumberAnimation { property: "opacity"; from: 0; to: 1; duration: S.fast; easing.type: Easing.OutCubic }
            NumberAnimation { property: "scale"; from: .97; to: 1; duration: S.fast; easing.type: Easing.OutCubic }
        }
        exit: Transition {
            enabled: !control.ui.legacy
            NumberAnimation { property: "opacity"; to: 0; duration: 90; easing.type: Easing.InCubic }
        }
    }
}
