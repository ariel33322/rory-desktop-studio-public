import QtQuick
import QtQuick.Window
import "StudioIcons.js" as Icons

// Vector icon with a constant visual line weight at every size.
// Rendered as an SVG image (not a Shape): Qt Quick Shapes ignore ancestor
// clipping in Qt 6.11, so icons inside scrolled panels would leak outside them.
Item {
    id: icon
    property string name: ""
    property color color: "#f4e8eb"
    property real size: 18
    property real weight: 1.6
    readonly property bool available: Icons.has(name)
    implicitWidth: size
    implicitHeight: size
    visible: available
    enabled: false

    function rgb(value) {
        return "rgb(" + Math.round(value.r * 255) + "," + Math.round(value.g * 255) + "," + Math.round(value.b * 255) + ")"
    }
    readonly property string svg: {
        if (!available) return ""
        const paint = rgb(color), opacity = Math.round(color.a * 1000) / 1000
        const stroke = Icons.stroke(name), fill = Icons.fill(name)
        const width = Math.round(weight * 24 / Math.max(1, size) * 1000) / 1000
        return "<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 24 24'>"
            + (stroke ? "<path d='" + stroke + "' fill='none' stroke='" + paint + "' stroke-opacity='" + opacity
                + "' stroke-width='" + width + "' stroke-linecap='round' stroke-linejoin='round'/>" : "")
            + (fill ? "<path d='" + fill + "' fill='" + paint + "' fill-opacity='" + opacity + "'/>" : "")
            + "</svg>"
    }
    Image {
        anchors.fill: parent
        source: icon.svg ? "data:image/svg+xml;utf8," + encodeURIComponent(icon.svg) : ""
        sourceSize.width: Math.ceil(icon.size * Math.max(2, Screen.devicePixelRatio))
        sourceSize.height: Math.ceil(icon.size * Math.max(2, Screen.devicePixelRatio))
        fillMode: Image.PreserveAspectFit
        smooth: true
        mipmap: true
    }
}
