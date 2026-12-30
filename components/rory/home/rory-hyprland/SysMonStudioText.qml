pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes

// One text of an indicator (name, value, unit, icon) or a text decoration:
// installed font, size, weight, italic, spacing, rotation, colour, outline,
// shadow and neon. Plain Text when there is no outline wider than 1 px.
Item {
    id: root
    required property var styleSpec
    property string text: ""
    property color ink: styleSpec.color
    property real extraSpacing: 0
    property real extraStroke: 0
    property real extraShadow: 0
    property real extraNeon: 0
    property color strokeOverride: "transparent"
    property color neonOverride: "transparent"
    readonly property var st: styleSpec
    readonly property real strokeWidth: (st.stroke.enabled ? st.stroke.width : 0) + extraStroke
    readonly property color strokeInk: strokeOverride.a > 0 ? strokeOverride : st.stroke.color
    readonly property bool vector: strokeWidth > 0 && Math.abs(strokeWidth - 1) > 0.001
    x: st.dx - (st.align === "center" ? width / 2 : st.align === "right" ? width : 0)
    y: st.dy
    width: label.implicitWidth
    height: label.implicitHeight
    rotation: st.rotation
    transformOrigin: Item.TopLeft
    visible: st.visible && text !== ""

    SysMonStudioFx {
        source: label
        shadowOn: root.st.shadow.enabled || root.extraShadow > 0
        shadowColor: root.st.shadow.color
        shadowDx: root.st.shadow.dx; shadowDy: root.st.shadow.dy
        shadowBlur: root.st.shadow.blur
        shadowOpacity: Math.min(1, (root.st.shadow.enabled ? root.st.shadow.opacity : 0) + root.extraShadow)
        neonLevel: (root.st.neon.enabled ? root.st.neon.intensity : 0) + root.extraNeon
        neonColor: root.neonOverride.a > 0 ? root.neonOverride : root.st.neon.color !== "" ? root.st.neon.color : root.ink
        neonRadius: root.st.neon.radius
    }
    Text {
        id: label
        text: root.text
        color: root.vector ? "transparent" : root.ink
        style: root.strokeWidth > 0 && !root.vector ? Text.Outline : Text.Normal
        styleColor: root.strokeInk
        font.family: root.st.family !== "" ? root.st.family : Qt.application.font.family
        font.pixelSize: root.st.size
        font.weight: root.st.weight
        font.italic: root.st.italic
        font.letterSpacing: root.st.spacing + root.extraSpacing
        Loader {
            anchors.fill: parent
            active: root.vector
            sourceComponent: Shape {
                preferredRendererType: Shape.CurveRenderer
                // PathText puts the glyph tops at y: align it with Text through the tight bounds.
                TextMetrics { id: glyphs; font: label.font; text: label.text }
                ShapePath {
                    fillColor: root.ink
                    strokeColor: root.strokeInk
                    strokeWidth: root.strokeWidth
                    joinStyle: ShapePath.RoundJoin
                    PathText { x: 0; y: label.baselineOffset + glyphs.tightBoundingRect.y; text: label.text; font: label.font }
                }
            }
        }
    }
}
