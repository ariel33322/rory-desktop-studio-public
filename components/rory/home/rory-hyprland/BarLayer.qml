pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import "BarEngine.js" as E
import "BarGraphics.js" as G
import "BarFx.js" as F

// Rory Bar Studio · una capa: forma, imagen (también GIF/WebP animado), texto o
// grupo de capas. Transformación propia (posición, tamaño, rotación, escala,
// origen y reflejo) en el mismo orden que el motor (BarGraphics.boxMatrix).
// No recibe el puntero (salvo que la capa lo pida; lo resuelve la región de
// entrada de la barra). Las animaciones se detienen si la capa no se ve.
Item {
    id: deco
    required property var spec
    required property var host
    property real originX: 0
    property real originY: 0
    // Fase 4: estado visual temporal de la capa (solo capas de la barra con `fx`).
    property string fxParent: ""
    property int fxIndex: 0
    readonly property var fv: fxRun ? fxRun.v : null
    // Las animaciones de posición, giro, escala y opacidad leen el vector
    // directamente; la especificación (tamaño y apariencia) solo se recalcula
    // cuando cambian de verdad (clave de texto), sin redibujar en cada fotograma.
    readonly property string shapeKey: F.shapeKey(fv)
    property var s: spec
    property var a: spec.appearance
    function syncSpec() {
        const f = fxRun ? fxRun.v : null
        const n = !f || shapeKey === "" ? spec : Object.assign({}, spec, {
            width: f.width !== null && f.width !== undefined ? f.width : spec.width, height: f.height !== null && f.height !== undefined ? f.height : spec.height,
            appearance: F.applyLook(spec.appearance, f)})
        s = n
        if (n.appearance !== a) a = n.appearance
    }
    onShapeKeyChanged: syncSpec()
    onSpecChanged: syncSpec()
    readonly property real fxDx: fv ? fv.dx || 0 : 0
    readonly property real fxDy: fv ? fv.dy || 0 : 0
    readonly property real fxRot: fv ? fv.rotation || 0 : 0
    readonly property real fxScale: fv && typeof fv.scale === "number" ? fv.scale : 1
    readonly property real fxOpacity: fv ? (typeof fv.opacity === "number" ? fv.opacity : 1) * fv.show : 1
    readonly property bool shown: spec.enabled && host.visible
    x: originX + spec.x + fxDx
    y: originY + spec.y + fxDy
    width: s.width
    height: s.height
    opacity: spec.opacity * fxOpacity
    visible: spec.enabled && (!fv || fv.show > 0)
    property BarFxRun fxRun: null
    readonly property bool wantsFx: !!spec.fx && !!host.fxEngine
    onWantsFxChanged: syncFx()
    Component.onCompleted: syncFx()
    function syncFx() {
        if (wantsFx && !fxRun) fxRun = fxComponent.createObject(deco)
        else if (!wantsFx && fxRun) { fxRun.destroy(); fxRun = null }
    }
    Component {
        id: fxComponent
        BarFxRun {
            engine: deco.host.fxEngine; barId: deco.host.barId; nodeId: deco.spec.id
            parentKey: deco.host.fxEngine ? deco.host.fxEngine.keyOf(deco.host.barId, deco.fxParent) : ""
            kind: "layer"; fx: deco.spec.fx ?? null; look: deco.spec.appearance
            size: ({width: deco.spec.width, height: deco.spec.height}); live: deco.shown; staggerIndex: deco.fxIndex
            fps: deco.host.fxCfg ? deco.host.fxCfg.fps : 30
        }
    }
    enabled: false
    transform: [
        Scale {
            origin.x: deco.s.originX * deco.width; origin.y: deco.s.originY * deco.height
            xScale: deco.s.scaleX * deco.fxScale * (deco.s.flipX ? -1 : 1); yScale: deco.s.scaleY * deco.fxScale * (deco.s.flipY ? -1 : 1)
        },
        Rotation { origin.x: deco.s.originX * deco.width; origin.y: deco.s.originY * deco.height; angle: deco.s.rotation + deco.fxRot }
    ]
    Loader {
        anchors.fill: parent
        sourceComponent: ({shape: shapeView, image: imageView, text: textView, group: groupView})[deco.s.kind] ?? null
    }

    Component {
        id: shapeView
        BarGraphic { spec: deco.a; colors: deco.host.colors; resolveSource: deco.host.resolveSource; playing: deco.shown }
    }

    // Imagen: forma y recortes como máscara (sin rectángulo = sin máscara), contorno y efectos.
    Component {
        id: imageView
        Item {
            id: imageRoot
            readonly property bool masked: deco.a.shape.kind !== "rect" || deco.a.shape.corners.some(r => r > 0) || deco.a.cuts.some(c => c.enabled)
            readonly property real pad: G.margin(deco.a, width, height)
            readonly property var strokeOnly: { const s = E.copy(deco.a); s.fill.type = "none"; s.effects = G.effectsDefaults(); s.opacity = 1; return s }
            Item {
                id: frame
                x: -imageRoot.pad; y: -imageRoot.pad
                width: imageRoot.width + 2 * imageRoot.pad; height: imageRoot.height + 2 * imageRoot.pad
                visible: !imageRoot.masked && !effects.main
                BarImage {
                    id: picture
                    Connections { target: deco.host.store; function onRestartAnimation(id) { if (id === deco.s.id) picture.restart() } }
                    x: imageRoot.pad; y: imageRoot.pad; width: imageRoot.width; height: imageRoot.height
                    source: deco.host.resolveSource(deco.s.image.resource)
                    fit: deco.s.image.fit; crop: deco.s.image.crop
                    tint: deco.s.image.tint === "" ? "" : G.hex(deco.s.image.tint, deco.host.colors); tintAmount: deco.s.image.tintAmount
                    smoothing: deco.s.image.smooth
                    anim: deco.s.image.anim
                    playing: deco.shown
                    opacityValue: deco.a.opacity
                }
            }
            Loader {
                id: maskLoader
                active: imageRoot.masked
                anchors.fill: frame
                sourceComponent: Item {
                    Canvas {
                        id: shapeMask
                        anchors.fill: parent
                        visible: false
                        readonly property string key: JSON.stringify(deco.a.shape) + JSON.stringify(deco.a.cuts) + width + "x" + height
                        onKeyChanged: requestPaint()
                        onPaint: G.paint(getContext("2d"), deco.a, imageRoot.width, imageRoot.height, imageRoot.pad, {mode: "mask"})
                    }
                    MultiEffect {
                        anchors.fill: parent
                        visible: !effects.main
                        source: frame
                        maskEnabled: true
                        maskSource: maskTexture
                        maskThresholdMin: .01; maskSpreadAtMin: .2
                    }
                    ShaderEffectSource { id: maskTexture; sourceItem: shapeMask; hideSource: true; visible: false; anchors.fill: parent }
                }
            }
            BarGraphic {   // contorno de la imagen (si lo tiene)
                anchors.fill: parent
                visible: deco.a.stroke.enabled
                spec: imageRoot.strokeOnly
                colors: deco.host.colors
            }
            BarEffects {
                id: effects
                anchors.fill: frame
                source: imageRoot.masked && maskLoader.item ? maskLoader.item as Item : frame
                effects: deco.a.effects
                colors: deco.host.colors
            }
        }
    }

    // Texto independiente: tipografía, peso, cursiva, espaciado, alineación,
    // relleno (color o degradado), contorno y efectos.
    Component {
        id: textView
        Item {
            id: textRoot
            readonly property real pad: Math.ceil(deco.s.text.size * .6 + (deco.s.text.outline.enabled ? deco.s.text.outline.width : 0) + 2)
            Canvas {
                id: words
                x: -textRoot.pad; y: -textRoot.pad
                width: textRoot.width + 2 * textRoot.pad; height: textRoot.height + 2 * textRoot.pad
                visible: !effects.main
                readonly property string key: JSON.stringify(deco.s.text) + JSON.stringify(deco.a.fill) + width + "x" + height + JSON.stringify(deco.host.colors)
                onKeyChanged: requestPaint()
                onPaint: G.paintText(getContext("2d"), deco.s.text, deco.a, textRoot.width, textRoot.height, textRoot.pad, deco.host.colors)
                opacity: deco.a.opacity
            }
            BarEffects { id: effects; anchors.fill: words; source: words; effects: deco.a.effects; colors: deco.host.colors }
        }
    }

    // Grupo: sus capas se transforman con él.
    Component {
        id: groupView
        Item {
            Repeater {
                model: deco.s.children
                delegate: Loader {
                    required property var modelData
                    required property int index
                    Component.onCompleted: setSource(Qt.resolvedUrl("BarLayer.qml"), {spec: modelData, host: deco.host, fxParent: deco.spec.id, fxIndex: index})
                }
            }
        }
    }
}
