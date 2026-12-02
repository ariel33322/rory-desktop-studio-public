pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects

Item {
    id:field
    required property var motion
    // Color intensity of the falling petals (1 = original).
    property real intensity:1
    layer.enabled:intensity!==1
    layer.effect:MultiEffect {saturation:Math.max(-1,Math.min(1,field.intensity-1));brightness:(field.intensity-1)*.12}
    readonly property int count:petals.count
    anchors.fill:parent
    clip:true
    enabled:false
    Repeater {
        id:petals
        model:field.motion.particles
        Image {
            required property var modelData
            readonly property real elapsed:field.motion.elapsed-modelData.delay
            readonly property real phase:Math.max(0,Math.min(1,elapsed/modelData.life))
            visible:elapsed>=0 && phase<1
            width:modelData.size;height:width*1.45
            readonly property real flutter:modelData.flutter ?? 1
            x:modelData.x+modelData.drift*(phase+Math.sin(phase*5+modelData.phase)*phase*.18*flutter)-width/2
            y:modelData.y+modelData.drop*(.42*phase+.58*phase*phase)-height/2
            rotation:modelData.rotation*phase+Math.sin(phase*7+modelData.phase)*13*flutter
            opacity:Math.min(1,phase*12,(1-phase)*4)*.88
            source:"assets/sakura-petal-fall.svg"
            fillMode:Image.PreserveAspectFit
        }
    }
}
