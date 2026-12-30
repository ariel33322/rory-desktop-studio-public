import QtQuick
import QtQuick.Shapes
// Ventilador: gira en proporción a las RPM; parado se queda quieto
Item {
    id: r
    property var rpm: null
    property color tono: Tema.cpu
    implicitWidth: 92; implicitHeight: 92
    Rectangle { anchors.fill: parent; radius: width / 2; color: Tema.fondo; border.color: Tema.borde }
    Item {
        id: rotor
        anchors.fill: parent; anchors.margins: 6
        property real vuelta: 0
        rotation: vuelta
        opacity: Tema.hay(r.rpm) ? 1 : .3
        Repeater {
            model: 7
            Shape {
                required property int index
                width: 100; height: 100
                scale: rotor.width / 100; transformOrigin: Item.TopLeft
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeColor: "transparent"; fillColor: Qt.alpha(r.tono, r.rpm > 0 ? .9 : .45)
                    PathSvg { path: "M46 40C36 28 38 10 52 3C64 6 66 24 55 40Z" }
                }
                transform: Rotation { origin.x: rotor.width / 2; origin.y: rotor.width / 2; angle: index * 360 / 7 }
            }
        }
        Rectangle { anchors.centerIn: parent; width: parent.width * .24; height: width; radius: width / 2; color: Tema.elevada; border.color: r.tono }
    }
    FrameAnimation {
        running: Tema.animaciones && r.visible && r.rpm > 0
        // 1/12 de la velocidad real: a 5000 RPM la vista solo vería un parpadeo
        onTriggered: rotor.vuelta = (rotor.vuelta + r.rpm / 60 * 360 * frameTime / 12) % 360
    }
}
