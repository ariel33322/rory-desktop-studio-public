pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects

// Shadow and neon of one item, drawn behind it as coloured, blurred copies of
// its silhouette. Nothing of this exists while both are off.
Item {
    id: fx
    required property Item source
    property bool shadowOn: false
    property color shadowColor: "#000000"
    property real shadowDx: 3
    property real shadowDy: 3
    property real shadowBlur: 0.4
    property real shadowOpacity: 0.7
    property real neonLevel: 0
    property color neonColor: "#ff5b9a"
    property real neonRadius: 0.5
    readonly property bool needed: shadowOn || neonLevel > 0.001
    x: source ? source.x : 0
    y: source ? source.y : 0
    width: source ? source.width : 0
    height: source ? source.height : 0
    Loader {
        anchors.fill: parent
        active: fx.needed && !!fx.source && fx.source.width > 0
        sourceComponent: Item {
            ShaderEffectSource { id: capture; sourceItem: fx.source; visible: false; width: fx.width; height: fx.height; live: true }
            MultiEffect {
                visible: fx.shadowOn
                source: capture
                x: fx.shadowDx; y: fx.shadowDy; width: fx.width; height: fx.height
                autoPaddingEnabled: true
                blurEnabled: fx.shadowBlur > 0
                blurMax: 48
                blur: fx.shadowBlur
                brightness: 1; colorization: 1; colorizationColor: fx.shadowColor
                opacity: fx.shadowOpacity
            }
            Repeater {
                model: Math.ceil(Math.min(2, fx.neonLevel))
                delegate: MultiEffect {
                    required property int index
                    source: capture
                    width: fx.width; height: fx.height
                    autoPaddingEnabled: true
                    blurEnabled: true
                    blurMax: 64
                    blur: Math.max(0.05, fx.neonRadius)
                    brightness: 1; colorization: 1; colorizationColor: fx.neonColor
                    opacity: Math.min(1, fx.neonLevel - index)
                }
            }
        }
    }
}
