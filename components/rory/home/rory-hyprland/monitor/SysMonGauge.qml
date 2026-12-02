pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes

// Circular indicator. "value" is 0-100 (null = not available).
Item {
    id: gauge
    property var value: null
    property string label: ""
    property string caption: ""
    property string text: value === null || value === undefined ? "N/D" : Math.round(value) + "%"
    property color color: "#ff5b9a"
    property color track: "#3a1a2e"
    property color ink: "#ffe6f0"
    property color muted: "#c694af"
    property real thickness: Math.max(5, width * .075)
    // Short transitions: every animated frame redraws the whole window, so
    // they are kept brief and turned off in the Ahorro profile.
    property bool animate: true
    property int animationMs: 160
    implicitWidth: 120
    implicitHeight: width + (label ? 30 : 0)
    property real shown: value === null || value === undefined ? 0 : Math.max(0, Math.min(100, value))
    Behavior on shown { enabled: gauge.animate; NumberAnimation { duration: gauge.animationMs; easing.type: Easing.OutCubic } }
    Behavior on color { enabled: gauge.animate; ColorAnimation { duration: gauge.animationMs } }

    Shape {
        id: ring
        width: gauge.width; height: gauge.width
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: gauge.track; strokeWidth: gauge.thickness; fillColor: "transparent"; capStyle: ShapePath.RoundCap
            PathAngleArc { centerX: ring.width / 2; centerY: ring.height / 2; radiusX: ring.width / 2 - gauge.thickness; radiusY: radiusX; startAngle: 135; sweepAngle: 270 }
        }
        ShapePath {
            strokeColor: gauge.color; strokeWidth: gauge.thickness; fillColor: "transparent"; capStyle: ShapePath.RoundCap
            PathAngleArc { centerX: ring.width / 2; centerY: ring.height / 2; radiusX: ring.width / 2 - gauge.thickness; radiusY: radiusX; startAngle: 135; sweepAngle: Math.max(.1, 270 * gauge.shown / 100) }
        }
        ShapePath {
            strokeColor: Qt.alpha(gauge.color, .35); strokeWidth: 1; fillColor: "transparent"
            PathAngleArc { centerX: ring.width / 2; centerY: ring.height / 2; radiusX: ring.width / 2 - gauge.thickness * 2.1; radiusY: radiusX; startAngle: 135; sweepAngle: 270 }
        }
    }
    Column {
        anchors.centerIn: ring
        spacing: 0
        Text { anchors.horizontalCenter: parent.horizontalCenter; text: gauge.text; color: gauge.ink; font.pixelSize: Math.max(11, gauge.width * .2); font.weight: Font.DemiBold }
        Text { anchors.horizontalCenter: parent.horizontalCenter; visible: gauge.caption !== ""; text: gauge.caption; color: gauge.muted; font.pixelSize: Math.max(9, gauge.width * .095) }
    }
    Text {
        visible: gauge.label !== ""
        anchors.horizontalCenter: parent.horizontalCenter
        y: ring.height + 4
        width: gauge.width + 20
        horizontalAlignment: Text.AlignHCenter
        text: gauge.label; color: gauge.muted; font.pixelSize: 12; elide: Text.ElideRight
    }
}
