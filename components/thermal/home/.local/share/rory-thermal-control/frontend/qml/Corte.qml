import QtQuick
import QtQuick.Shapes
// Fondo de tarjetas y navegación. Gótico: esquinas redondeadas y borde doble, como los paneles del escritorio.
// Rosa y Sakura: dos esquinas cortadas, la forma de Crimson Geometry.
Item {
    id: r
    property real corte: 14
    property real radio: Tema.radioTarjeta
    property color relleno: Tema.superficie
    property color trazo: Tema.borde
    property bool doble: true
    Rectangle {
        visible: Tema.gotico
        anchors.fill: parent; radius: r.radio; color: r.relleno; border.color: r.trazo
        Rectangle { visible: r.doble; anchors.fill: parent; anchors.margins: 4; radius: Math.max(0, r.radio - 3); color: "transparent"; border.color: Qt.alpha(Tema.bordeInterior, .6) }
    }
    Shape {
        visible: !Tema.gotico
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: r.trazo; strokeWidth: 1; fillColor: r.relleno
            startX: .5; startY: .5
            PathLine { x: r.width - r.corte; y: .5 }
            PathLine { x: r.width - .5; y: r.corte }
            PathLine { x: r.width - .5; y: r.height - .5 }
            PathLine { x: r.corte; y: r.height - .5 }
            PathLine { x: .5; y: r.height - r.corte }
            PathLine { x: .5; y: .5 }
        }
    }
}
