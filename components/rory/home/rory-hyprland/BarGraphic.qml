pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import "BarGraphics.js" as G

// Rory Bar Studio · dibuja una apariencia (forma, relleno, contorno, recortes y
// efectos) en el rectángulo [0, width] × [0, height]. Nunca recibe el puntero.
//  · El lienzo solo se repinta si cambia la apariencia o el tamaño (sin
//    animación continua).
//  · Los efectos (sombra, resplandor, neón, desenfoque de la imagen, brillo,
//    contraste, saturación) se crean solo si están activados: sin efectos no
//    hay coste extra.
//  · Relleno de imagen o GIF: la imagen se enmascara con la silueta recortada.
Item {
    id: g
    required property var spec          // apariencia resuelta (con su estado)
    property var colors: G.palette()
    property var resolveSource: null      // función(ref) → url (biblioteca de recursos)
    property bool playing: true           // GIF/WebP animados: se detienen si no se ven
    property var cutFilter: null          // recortes que afectan a este dibujo
    enabled: false
    readonly property var fx: spec.effects
    readonly property bool imageFill: spec.fill.type === "image" && spec.fill.image !== ""
    readonly property bool hasArt: G.paints(spec)
    readonly property bool needsFx: fx.shadow.enabled || fx.blur.enabled || fx.adjust.enabled
    readonly property real pad: G.margin(spec, width, height)
    readonly property string key: JSON.stringify(spec) + "|" + width + "x" + height + "|" + JSON.stringify(colors)
    onKeyChanged: repaint()
    function repaint() { art.requestPaint() }
    opacity: spec.opacity

    // Resplandor (silueta coloreada y desenfocada) y neón (contorno brillante), detrás.
    Loader {
        active: g.fx.glow.enabled && g.hasArt
        anchors.fill: body
        sourceComponent: MultiEffect {
            source: body
            scale: 1 + g.fx.glow.spread / Math.max(8, Math.min(g.width, g.height))
            colorization: 1; colorizationColor: G.hex(g.fx.glow.color, g.colors)
            brightness: .25
            blurEnabled: true; blurMax: Math.max(1, Math.round(g.fx.glow.blur)); blur: 1
            autoPaddingEnabled: true
            opacity: g.fx.glow.opacity
        }
    }
    Loader {
        id: neonLoader
        active: g.fx.neon.enabled
        anchors.fill: body
        sourceComponent: Item {
            Connections { target: g; function onKeyChanged() { halo.requestPaint(); core.requestPaint() } }
            Canvas {
                id: halo
                anchors.fill: parent
                visible: false
                onPaint: G.paint(getContext("2d"), g.spec, g.width, g.height, g.pad, {mode: "stroke", colors: g.colors, cutFilter: g.cutFilter,
                    strokeColor: G.rgba(g.fx.neon.color, 1, g.colors), strokeWidth: Math.max(1, g.fx.neon.width)})
                Component.onCompleted: requestPaint()
            }
            MultiEffect {
                anchors.fill: parent
                source: halo
                blurEnabled: true; blurMax: Math.max(1, Math.round(g.fx.neon.blur)); blur: 1
                brightness: .4
                autoPaddingEnabled: true
                opacity: g.fx.neon.opacity
            }
            Canvas {   // núcleo nítido del tubo de neón
                id: core
                anchors.fill: parent
                onPaint: G.paint(getContext("2d"), g.spec, g.width, g.height, g.pad, {mode: "stroke", colors: g.colors, cutFilter: g.cutFilter,
                    strokeColor: G.rgba(g.fx.neon.color, g.fx.neon.opacity, g.colors), strokeWidth: Math.max(1, g.fx.neon.width / 2)})
                Component.onCompleted: requestPaint()
            }
        }
    }

    // Cuerpo: relleno de imagen (enmascarado) + lienzo (relleno, contorno, sombra interior).
    Item {
        id: body
        x: -g.pad; y: -g.pad
        width: g.width + 2 * g.pad; height: g.height + 2 * g.pad
        visible: !g.needsFx
        Loader {
            id: fillImage
            active: g.imageFill
            anchors.fill: parent
            sourceComponent: Item {
                Item {
                    id: picture
                    anchors.fill: parent
                    visible: false
                    BarImage {
                        x: g.pad; y: g.pad; width: g.width; height: g.height
                        source: g.resolveSource ? g.resolveSource(g.spec.fill.image) : ""
                        fit: g.spec.fill.fit; tileScale: g.spec.fill.scale
                        tint: g.spec.fill.tint === "" ? "" : G.hex(g.spec.fill.tint, g.colors); tintAmount: g.spec.fill.tintAmount
                        opacityValue: g.spec.fill.opacity
                        playing: g.playing
                    }
                }
                MultiEffect {
                    anchors.fill: parent
                    source: picture
                    maskEnabled: true
                    maskSource: maskSrc
                    maskThresholdMin: .01; maskSpreadAtMin: .2
                }
                ShaderEffectSource { id: maskSrc; sourceItem: maskLoader.item as Item; hideSource: true; visible: false; anchors.fill: parent }
            }
        }
        Loader {
            id: maskLoader
            active: g.imageFill
            anchors.fill: parent
            sourceComponent: Canvas {
                visible: false
                onPaint: G.paint(getContext("2d"), g.spec, g.width, g.height, g.pad, {mode: "mask", cutFilter: g.cutFilter})
                Component.onCompleted: requestPaint()
                id: maskCanvas
                Connections { target: g; function onKeyChanged() { maskCanvas.requestPaint() } }
            }
        }
        Canvas {
            id: art
            anchors.fill: parent
            visible: g.hasArt
            onPaint: G.paint(getContext("2d"), g.spec, g.width, g.height, g.pad, {mode: "full", colors: g.colors, cutFilter: g.cutFilter})
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
        }
    }
    // Sombra exterior, desenfoque de la imagen, brillo, contraste y saturación.
    Loader {
        active: g.needsFx
        anchors.fill: body
        sourceComponent: MultiEffect {
            source: body
            autoPaddingEnabled: true
            shadowEnabled: g.fx.shadow.enabled
            shadowColor: G.hex(g.fx.shadow.color, g.colors)
            shadowOpacity: g.fx.shadow.opacity
            shadowBlur: Math.min(1, g.fx.shadow.blur / Math.max(1, blurMax))
            blurMax: Math.max(1, Math.round(Math.max(g.fx.shadow.enabled ? g.fx.shadow.blur : 0, g.fx.blur.enabled ? g.fx.blur.amount : 0)))
            shadowHorizontalOffset: g.fx.shadow.x
            shadowVerticalOffset: g.fx.shadow.y
            shadowScale: 1 + g.fx.shadow.spread / Math.max(8, Math.min(g.width, g.height))
            blurEnabled: g.fx.blur.enabled
            blur: g.fx.blur.enabled ? Math.min(1, g.fx.blur.amount / Math.max(1, blurMax)) : 0
            brightness: g.fx.adjust.enabled ? g.fx.adjust.brightness : 0
            contrast: g.fx.adjust.enabled ? g.fx.adjust.contrast : 0
            saturation: g.fx.adjust.enabled ? g.fx.adjust.saturation : 0
        }
    }
}
