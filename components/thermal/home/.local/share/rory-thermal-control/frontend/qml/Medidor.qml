import QtQuick
import QtQuick.Shapes
Item {
    id: r
    property var valor: null
    property color tono: Tema.cpu
    property string pie
    property bool anterior: false      // lectura de hace unos segundos: se atenúa
    property bool elevada: false        // supera el aviso elegido por el usuario
    property var aviso: null            // marcas en el arco: aviso del usuario y límite del fabricante
    property var limite: null
    implicitWidth: 168; implicitHeight: 150
    property real suave: Tema.hay(valor) ? Math.max(0, Math.min(1, (valor - 20) / 90)) : 0
    Behavior on suave { NumberAnimation { duration: Tema.ms(700); easing.type: Easing.OutCubic } }
    component Arco: ShapePath {
        id: a
        property real parte: 1
        fillColor: "transparent"; strokeWidth: 9; capStyle: ShapePath.FlatCap
        PathAngleArc { centerX: 84; centerY: 84; radiusX: 72; radiusY: 72; startAngle: 145; sweepAngle: 250 * a.parte }
    }
    component Marca: Rectangle {
        property var grados
        visible: Tema.hay(grados); width: 15; height: 2; antialiasing: true
        readonly property real giro: 145 + 250 * Math.max(0, Math.min(1, ((grados ?? 20) - 20) / 90))
        x: (r.width - 168) / 2 + 84 + 72 * Math.cos(giro * Math.PI / 180) - width / 2; y: 84 + 72 * Math.sin(giro * Math.PI / 180) - height / 2
        rotation: giro; z: 1
    }
    Marca { grados: r.aviso; color: Tema.aviso }
    Marca { grados: r.limite; color: Tema.critico }
    Shape {
        width: 168; height: 150; anchors.horizontalCenter: parent.horizontalCenter
        preferredRendererType: Shape.CurveRenderer
        Arco { strokeColor: Tema.rejilla }
        Arco { strokeColor: r.suave > .001 ? Qt.alpha(r.elevada ? Tema.aviso : r.tono, r.anterior ? .5 : 1) : "transparent"; parte: r.suave }
        Text { x: 0; width: 168; y: 52; horizontalAlignment: Text.AlignHCenter; text: Tema.temp(r.valor); color: r.anterior ? Tema.secundario : Tema.texto; font.pixelSize: 44; font.weight: Font.Light }
        Text { x: 0; width: 168; y: 126; horizontalAlignment: Text.AlignHCenter; text: !Tema.hay(r.valor) ? "Sin dato" : r.elevada ? "⚠ Elevada" : r.pie; color: r.elevada ? Tema.aviso : Tema.secundario; font.pixelSize: 12 }
    }
    Accessible.role: Accessible.StaticText
    Accessible.name: pie + ": " + Tema.temp(valor) + (elevada ? ", elevada" : "")
}
