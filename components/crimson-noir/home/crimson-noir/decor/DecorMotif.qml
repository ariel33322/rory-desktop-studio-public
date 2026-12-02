pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import "DecorKit.js" as Kit

// One drawing of the catalog (or an imported SVG/PNG) scaled into its box.
// "draw" reveals the drawing progressively: strokes are traced along their
// length and fills fade in following each part's order.
Item {
    id: motif
    property string motifId: "filigree.flourish"
    property string imageUrl: ""
    property real aspect: 0
    property int seed: 7
    property var colors: Kit.palettes.crimson
    property real draw: 1
    property real strokeScale: 1
    property bool mirrorX: false
    property bool mirrorY: false
    // Minimum stroke width on screen, in pixels.
    property real minimumStroke: .6
    property int colorMs: 420

    readonly property bool isImage: imageUrl !== ""
    readonly property var source: isImage ? null : Kit.motif(motifId, {aspect: aspect, seed: seed})
    readonly property real kx: source ? width / source.w : 1
    readonly property real ky: source ? height / source.h : 1
    readonly property real unit: Math.max(.001, Math.min(kx, ky))

    function partProgress(order) {
        return Math.max(0, Math.min(1, (draw - order * .55) / .45))
    }

    Image {
        anchors.fill: parent
        visible: motif.isImage
        source: motif.imageUrl
        sourceSize: Qt.size(Math.max(8, Math.ceil(motif.width * 2)), Math.max(8, Math.ceil(motif.height * 2)))
        fillMode: Image.PreserveAspectFit
        mirror: motif.mirrorX
        mirrorVertically: motif.mirrorY
        opacity: motif.draw
        smooth: true
        asynchronous: true
    }

    Item {
        id: canvas
        visible: !motif.isImage && !!motif.source
        width: motif.source?.w ?? 1
        height: motif.source?.h ?? 1
        transform: Scale {
            origin.x: 0; origin.y: 0
            xScale: motif.kx * (motif.mirrorX ? -1 : 1)
            yScale: motif.ky * (motif.mirrorY ? -1 : 1)
        }
        x: motif.mirrorX ? motif.width : 0
        y: motif.mirrorY ? motif.height : 0

        Repeater {
            model: motif.source ? motif.source.parts.length : 0
            delegate: Shape {
                id: shape
                required property int index
                readonly property var part: motif.source.parts[index]
                readonly property real progress: motif.partProgress(part.order)
                readonly property bool stroked: part.kind === "stroke"
                anchors.fill: parent
                visible: progress > 0
                opacity: (stroked ? Math.min(1, progress * 4) : progress) * part.opacity
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeColor: shape.stroked ? (motif.colors[shape.part.role] ?? "#ffffff") : "transparent"
                    strokeWidth: shape.stroked ? Math.max(shape.part.width * motif.strokeScale, motif.minimumStroke / motif.unit) : -1
                    fillColor: shape.stroked ? "transparent" : (motif.colors[shape.part.role] ?? "#ffffff")
                    capStyle: ShapePath.RoundCap
                    joinStyle: ShapePath.RoundJoin
                    fillRule: ShapePath.WindingFill
                    trim.end: shape.stroked ? shape.progress : 1
                    Behavior on strokeColor { enabled: motif.colorMs > 0; ColorAnimation { duration: motif.colorMs } }
                    Behavior on fillColor { enabled: motif.colorMs > 0; ColorAnimation { duration: motif.colorMs } }
                    PathSvg { path: shape.part.d }
                }
            }
        }
    }
}
