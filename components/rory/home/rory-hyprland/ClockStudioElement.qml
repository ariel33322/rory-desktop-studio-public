pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import QtQuick.Effects
import "ClockStudio.js" as Studio

// One element of a Rory Clock Studio design. Base values come from `element`;
// `ov` / `clockOv` are temporary animation and audio offsets that never touch it.
// Effects (shadow, neon) create layers only while they are visible.
Item {
    id: el
    required property var element
    required property ClockSettings settings
    property string text: ""
    property var ov: null
    property var clockOv: null
    property real colorEpoch: 0
    property bool use24: false
    property bool followShown: true
    property bool selected: false
    property bool hoverWanted: false
    property bool editable: false
    property var controller: null
    signal hoverEntered()

    readonly property var e: element
    readonly property bool isText: Studio.isText(e.kind)
    readonly property real alignF: e.align === 1 ? 0.5 : e.align === 2 ? 1 : 0
    readonly property var chars: isText ? Array.from(text) : []
    readonly property var colorSet: Studio.colors(e, chars.length, colorEpoch)
    readonly property string overrideFill: (ov && (ov.glitch || ov.fill)) || (clockOv && (clockOv.glitch || clockOv.fill)) || ""
    readonly property string fillInk: overrideFill || colorSet.single
    readonly property var gradientStops: overrideFill === "" ? colorSet.gradient : null
    readonly property string strokeInk: (ov && ov.stroke) || (clockOv && clockOv.stroke) || e.stroke.color
    readonly property real strokeAdd: (ov ? ov.strokeW : 0) + (clockOv ? clockOv.strokeW : 0)
    readonly property real strokeWidth: {
        const w = (e.stroke.enabled ? e.stroke.width : 0) + strokeAdd
        // Text.Outline paints a solid blob under a transparent fill: hollow text uses the vector path.
        return w === 1 && !e.fill.enabled ? 1.001 : w
    }
    readonly property real reveal: Math.min(ov ? ov.reveal : 1, clockOv ? clockOv.reveal : 1)
    readonly property bool perChar: isText && ((overrideFill === "" && colorSet.chars !== null) || reveal < 1)
    readonly property int revealCount: Math.ceil(reveal * chars.length)
    readonly property real spacing: e.spacing + (ov ? ov.spacing : 0) + (clockOv ? clockOv.spacing : 0)
    readonly property real neonLevel: (e.neon.enabled ? e.neon.intensity : 0) + (ov ? ov.neon : 0) + (clockOv ? clockOv.neon : 0)
    readonly property string neonInk: e.neon.color || fillInk || "#ffffff"
    readonly property real shadowLevel: (e.shadow.enabled ? e.shadow.opacity : 0) + (ov ? ov.shadow : 0) + (clockOv ? clockOv.shadow : 0)
    readonly property bool smooth: e.color.transition === "smooth" && e.color.mode !== "uniform"

    visible: e.visible && followShown && !(e.kind === "ampm" && use24)
    width: body.implicitWidth
    height: body.implicitHeight
    x: e.x + (ov ? ov.dx : 0) - width * alignF
    y: e.y + (ov ? ov.dy : 0)
    opacity: e.opacity * (ov ? ov.opacity : 1)
    rotation: e.rotation + (ov ? ov.rot : 0)
    scale: e.scale * (ov ? ov.scale : 1)
    // Identity transforms still disable glyph snapping: add rotations only while flipping.
    readonly property bool flipping: !!ov && (ov.flipX !== 0 || ov.flipY !== 0)
    Rotation { id: flipX; origin.x: el.width / 2; origin.y: el.height / 2; axis { x: 1; y: 0; z: 0 } angle: el.ov ? el.ov.flipX : 0 }
    Rotation { id: flipY; origin.x: el.width / 2; origin.y: el.height / 2; axis { x: 0; y: 1; z: 0 } angle: el.ov ? el.ov.flipY : 0 }
    transform: flipping ? [flipX, flipY] : []

    property list<GradientStop> stopObjects
    Component { id: stopFactory; GradientStop {} }
    onGradientStopsChanged: {
        const made = []
        if (!isText) for (const stop of (gradientStops || [])) made.push(stopFactory.createObject(el, {position: stop.pos, color: stop.color}))
        const old = Array.from(stopObjects)
        stopObjects = made
        for (const s of old) s.destroy()
    }

    // Neon: a blurred silhouette in the neon colour under the element. The
    // silhouette is captured off screen (hideSource) and exists only while lit.
    Loader {
        id: glow
        active: el.neonLevel > 0
        width: el.width; height: el.height
        sourceComponent: Item {
            id: glowRoot
            Content { id: silhouette; host: el; ink: el.neonInk }
            ShaderEffectSource { id: capture; sourceItem: silhouette; hideSource: true; visible: false; width: silhouette.implicitWidth; height: silhouette.implicitHeight }
            Repeater {
                model: Math.ceil(Math.min(2, el.neonLevel))
                delegate: MultiEffect {
                    required property int index
                    source: capture
                    width: capture.width; height: capture.height
                    autoPaddingEnabled: true
                    blurEnabled: true
                    blurMax: 64
                    blur: el.e.neon.enabled ? Math.max(0.05, el.e.neon.radius) : 0.5
                    opacity: Math.min(1, el.neonLevel - index)
                }
            }
        }
    }
    Content {
        id: body
        host: el
        layer.enabled: el.shadowLevel > 0
        layer.effect: MultiEffect {
            autoPaddingEnabled: true
            shadowEnabled: true
            shadowColor: el.e.shadow.color
            shadowHorizontalOffset: el.e.shadow.dx
            shadowVerticalOffset: el.e.shadow.dy
            shadowBlur: el.e.shadow.blur
            shadowOpacity: Math.min(1, el.shadowLevel)
        }
    }

    Rectangle {
        visible: el.selected
        x: -3; y: -3; width: el.width + 6; height: el.height + 6
        color: "transparent"
        border.width: 1
        border.color: el.e.locked ? "#9a8a90" : "#ff4f7d"
        opacity: 0.85
    }
    HoverHandler {
        enabled: el.hoverWanted
        onHoveredChanged: if (hovered) el.hoverEntered()
    }
    MouseArea {
        anchors.fill: parent
        // En la edición común los elementos bloqueados se seleccionan (no se mueven).
        readonly property bool desk: el.controller !== null && el.controller.desk === true
        enabled: el.editable && el.controller !== null && (!el.e.locked || desk)
        acceptedButtons: desk ? Qt.LeftButton | Qt.RightButton : Qt.LeftButton
        preventStealing: true
        cursorShape: el.e.locked ? Qt.PointingHandCursor : Qt.SizeAllCursor
        onPressed: mouse => el.controller.beginDrag(el.e.id, mapToItem(el.controller, mouse.x, mouse.y), mouse.modifiers, mouse.button, mapToItem(null, mouse.x, mouse.y))
        onPositionChanged: mouse => { if (pressed) el.controller.dragTo(mapToItem(el.controller, mouse.x, mouse.y), mouse.modifiers, mapToItem(null, mouse.x, mouse.y)) }
        onReleased: el.controller.endDrag()
        onCanceled: el.controller.endDrag()
    }

    component Content: Item {
        id: content
        required property var host
        property string ink: ""
        readonly property var e: host.e
        readonly property string fill: ink || (e.fill.enabled ? host.fillInk : "transparent")
        readonly property string outline: ink || host.strokeInk
        // A text box (box > 0) aligns its text inside, like the original centred labels.
        readonly property real box: host.isText && e.box > 0 ? e.box : 0
        implicitWidth: host.isText ? (box || (host.perChar ? row.implicitWidth : single.implicitWidth))
            : e.kind === "image" ? (e.width || picture.implicitWidth) : e.width
        implicitHeight: host.isText ? (host.perChar ? row.implicitHeight : single.implicitHeight)
            : e.kind === "image" ? (e.height || picture.implicitHeight) : e.height

        ClockOutlineText {
            id: single
            visible: content.host.isText && !content.host.perChar
            width: content.box || implicitWidth
            horizontalAlignment: !content.box ? Text.AlignLeft : content.e.align === 1 ? Text.AlignHCenter : content.e.align === 2 ? Text.AlignRight : Text.AlignLeft
            settings: content.host.settings
            individual: true
            text: visible ? content.host.text : ""
            fillColor: content.fill
            originalOutline: content.outline
            strokeWidth: content.host.strokeWidth
            fillStops: content.ink === "" && content.e.fill.enabled ? content.host.gradientStops : null
            gradientAngle: content.e.color.angle
            font.family: content.e.family
            font.pixelSize: content.e.size
            font.weight: content.e.weight
            font.italic: content.e.italic
            font.letterSpacing: content.host.spacing
            font.features: content.e.tabular ? ({tnum: 1}) : ({})
            Behavior on fillColor { enabled: content.host.smooth && content.ink === ""; ColorAnimation { duration: content.e.color.duration } }
        }
        Row {
            id: row
            visible: content.host.perChar
            x: content.box ? (content.box - implicitWidth) * content.host.alignF : 0
            Repeater {
                model: row.visible ? content.host.chars : []
                delegate: ClockOutlineText {
                    required property string modelData
                    required property int index
                    settings: content.host.settings
                    individual: true
                    text: modelData
                    opacity: index < content.host.revealCount ? 1 : 0
                    fillColor: content.ink || (!content.e.fill.enabled ? "transparent"
                        : content.host.overrideFill || (content.host.colorSet.chars ? content.host.colorSet.chars[index] || content.host.fillInk : content.host.fillInk))
                    originalOutline: content.outline
                    strokeWidth: content.host.strokeWidth
                    font.family: content.e.family
                    font.pixelSize: content.e.size
                    font.weight: content.e.weight
                    font.italic: content.e.italic
                    font.letterSpacing: content.host.spacing
                    font.features: content.e.tabular ? ({tnum: 1}) : ({})
                    Behavior on fillColor { enabled: content.host.smooth && content.ink === ""; ColorAnimation { duration: content.e.color.duration } }
                }
            }
        }
        Rectangle {
            visible: (content.e.kind === "rect" || content.e.kind === "line") && !content.host.gradientStops
            width: content.e.width; height: content.e.height
            radius: content.e.radius
            color: content.fill
            border.width: content.e.stroke.enabled || content.host.strokeAdd > 0 ? content.host.strokeWidth : 0
            border.color: content.outline
            Behavior on color { enabled: content.host.smooth && content.ink === ""; ColorAnimation { duration: content.e.color.duration } }
        }
        Shape {
            visible: content.e.kind === "circle" || ((content.e.kind === "rect" || content.e.kind === "line") && !!content.host.gradientStops)
            width: content.e.width; height: content.e.height
            preferredRendererType: Shape.CurveRenderer
            LinearGradient {
                id: shapeGradient
                readonly property real a: content.e.color.angle * Math.PI / 180
                x1: content.e.width / 2 - Math.cos(a) * content.e.width / 2; y1: content.e.height / 2 - Math.sin(a) * content.e.height / 2
                x2: content.e.width / 2 + Math.cos(a) * content.e.width / 2; y2: content.e.height / 2 + Math.sin(a) * content.e.height / 2
                stops: content.host.stopObjects
            }
            ShapePath {
                fillColor: content.fill
                fillGradient: content.ink === "" && content.e.fill.enabled && content.host.gradientStops ? shapeGradient : null
                strokeColor: content.e.stroke.enabled || content.host.strokeAdd > 0 ? content.outline : "transparent"
                strokeWidth: content.e.stroke.enabled || content.host.strokeAdd > 0 ? content.host.strokeWidth : -1
                PathRectangle {
                    x: 0; y: 0
                    width: content.e.width; height: content.e.height
                    radius: content.e.kind === "circle" ? Math.min(content.e.width, content.e.height) / 2 : content.e.radius
                }
            }
        }
        Image {
            id: picture
            visible: content.e.kind === "image" && content.e.source !== ""
            source: visible ? content.e.source : ""
            asynchronous: true
            cache: true
            mipmap: true
            width: content.e.width || implicitWidth
            height: content.e.height || implicitHeight
            fillMode: content.e.fit === "cover" ? Image.PreserveAspectCrop : content.e.fit === "stretch" ? Image.Stretch
                : content.e.fit === "original" ? Image.Pad : Image.PreserveAspectFit
            layer.enabled: content.ink !== ""
            layer.effect: MultiEffect { colorization: 1; colorizationColor: content.ink; brightness: 1 }
        }
    }
}
