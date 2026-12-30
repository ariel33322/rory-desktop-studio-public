pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import "BarGraphics.js" as G

// Rory Bar Studio · efectos de una capa (imagen o texto) ya dibujada en `source`:
// resplandor detrás y, encima, sombra exterior, desenfoque de la imagen, brillo,
// contraste y saturación (GPU, MultiEffect). Solo existen si están activados.
// No es el desenfoque del escritorio (eso lo hace Hyprland; ver «Desenfoque real»).
Item {
    id: fx
    required property Item source
    required property var effects
    property var colors: G.palette()
    readonly property bool main: effects.shadow.enabled || effects.blur.enabled || effects.adjust.enabled
    readonly property bool any: main || effects.glow.enabled
    enabled: false
    Loader {
        anchors.fill: parent
        active: fx.effects.glow.enabled
        sourceComponent: MultiEffect {
            source: fx.source
            scale: 1 + fx.effects.glow.spread / Math.max(8, Math.min(fx.width, fx.height))
            colorization: 1; colorizationColor: G.hex(fx.effects.glow.color, fx.colors)
            brightness: .25
            blurEnabled: true; blurMax: Math.max(1, Math.round(fx.effects.glow.blur)); blur: 1
            autoPaddingEnabled: true
            opacity: fx.effects.glow.opacity
        }
    }
    Loader {
        anchors.fill: parent
        active: fx.main
        sourceComponent: MultiEffect {
            source: fx.source
            autoPaddingEnabled: true
            readonly property var e: fx.effects
            blurMax: Math.max(1, Math.round(Math.max(e.shadow.enabled ? e.shadow.blur : 0, e.blur.enabled ? e.blur.amount : 0)))
            shadowEnabled: e.shadow.enabled
            shadowColor: G.hex(e.shadow.color, fx.colors)
            shadowOpacity: e.shadow.opacity
            shadowBlur: Math.min(1, e.shadow.blur / Math.max(1, blurMax))
            shadowHorizontalOffset: e.shadow.x
            shadowVerticalOffset: e.shadow.y
            shadowScale: 1 + e.shadow.spread / Math.max(8, Math.min(fx.width, fx.height))
            blurEnabled: e.blur.enabled
            blur: e.blur.enabled ? Math.min(1, e.blur.amount / Math.max(1, blurMax)) : 0
            brightness: e.adjust.enabled ? e.adjust.brightness : 0
            contrast: e.adjust.enabled ? e.adjust.contrast : 0
            saturation: e.adjust.enabled ? e.adjust.saturation : 0
        }
    }
}
