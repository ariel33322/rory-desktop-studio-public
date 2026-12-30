pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes

Text {
    id: label
    required property ClockSettings settings
    required property color fillColor
    required property color originalOutline
    property bool individual: false
    property real strokeWidth: settings.outlineWidth
    readonly property bool outlined: individual ? strokeWidth > 0 : settings.outlineEnabled && settings.outlineOpacity > 0
    // Optional linear gradient fill (Rory Clock Studio): [{pos, color}] and angle in degrees.
    property var fillStops: null
    property real gradientAngle: 0
    readonly property bool gradientFill: !!fillStops && fillStops.length > 0
    readonly property bool vectorOutline: (outlined && strokeWidth !== 1) || gradientFill
    property list<GradientStop> stopObjects
    Component { id: stopFactory; GradientStop {} }
    onFillStopsChanged: {
        const made = []
        for (const stop of (fillStops || [])) made.push(stopFactory.createObject(label, {position: stop.pos, color: stop.color}))
        const old = Array.from(stopObjects)
        stopObjects = made
        for (const item of old) item.destroy()
    }
    readonly property color outlineInk: {
        if (individual) return originalOutline
        const ink = settings.outlineColor === "" ? originalOutline : Qt.color(settings.outlineColor)
        return Qt.rgba(ink.r, ink.g, ink.b, ink.a * settings.outlineOpacity)
    }

    color: vectorOutline ? "transparent" : fillColor
    style: outlined && !vectorOutline ? Text.Outline : Text.Normal
    styleColor: outlineInk

    Loader {
        anchors.fill: parent
        active: label.vectorOutline
        sourceComponent: Shape {
            preferredRendererType: Shape.CurveRenderer
            // PathText places the top of the glyphs at y, Text places its line box:
            // align both through the tight glyph bounds measured from the baseline.
            TextMetrics { id: glyphs; font: label.font; text: label.text }
            LinearGradient {
                id: gradient
                readonly property real a: label.gradientAngle * Math.PI / 180
                readonly property real cx: label.width / 2
                readonly property real cy: label.height / 2
                readonly property real r: (Math.abs(Math.cos(a)) * label.width + Math.abs(Math.sin(a)) * label.height) / 2
                x1: cx - Math.cos(a) * r; y1: cy - Math.sin(a) * r
                x2: cx + Math.cos(a) * r; y2: cy + Math.sin(a) * r
                stops: label.stopObjects
            }
            ShapePath {
                fillRule: ShapePath.WindingFill
                fillColor: label.fillColor
                fillGradient: label.gradientFill ? gradient : null
                strokeColor: label.outlined ? label.outlineInk : "transparent"
                strokeWidth: label.outlined ? label.strokeWidth : -1
                joinStyle: ShapePath.RoundJoin
                PathText {
                    x: label.effectiveHorizontalAlignment === Text.AlignHCenter ? (label.width - label.contentWidth) / 2
                        : label.effectiveHorizontalAlignment === Text.AlignRight ? label.width - label.contentWidth : 0
                    y: label.baselineOffset + glyphs.tightBoundingRect.y
                    text: label.text
                    font: label.font
                }
            }
        }
    }
}
