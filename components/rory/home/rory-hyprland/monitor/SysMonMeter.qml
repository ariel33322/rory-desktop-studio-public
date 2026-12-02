pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

// Linear indicator with label and value text. "value" is 0-100 or null.
ColumnLayout {
    id: meter
    property string label: ""
    property string detail: ""
    property var value: null
    property color color: "#ff5b9a"
    property color track: "#3a1a2e"
    property color ink: "#f7c7da"
    property color muted: "#c694af"
    property real barHeight: 6
    spacing: 3
    RowLayout {
        Layout.fillWidth: true
        visible: meter.label !== "" || meter.detail !== ""
        Text { Layout.fillWidth: true; text: meter.label; color: meter.ink; font.pixelSize: 12; elide: Text.ElideRight }
        Text { text: meter.detail; color: meter.muted; font.pixelSize: 11 }
    }
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: meter.barHeight
        radius: height / 2
        color: meter.track
        Rectangle {
            height: parent.height; radius: height / 2
            width: meter.value === null || meter.value === undefined ? 0 : parent.width * Math.max(0, Math.min(100, meter.value)) / 100
            color: meter.color
            Behavior on width { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
            Behavior on color { ColorAnimation { duration: 300 } }
        }
    }
}
