pragma ComponentBehavior: Bound
import QtQuick

// Rory Desktop Studio · cuadro de selección común. Se coloca en la superficie del
// componente (coordenadas de pantalla) sobre el elemento seleccionado: caja, ocho
// tiradores, centro, indicador de giro y etiqueta. No edita nada por sí mismo: avisa al
// adaptador del componente, que aplica el cambio en su motor (un arrastre = un paso de
// deshacer). Sigue al elemento al moverlo, redimensionarlo o girarlo.
Item {
    id: box
    objectName: "editSelectionBox"
    // Marco real del elemento en coordenadas del padre (EditBus.frameOf): esquina
    // superior izquierda, tamaño visible y giro. Gira desde esa esquina.
    property var frame: ({ox: 0, oy: 0, w: 0, h: 0, angle: 0})
    readonly property real w: frame.w
    readonly property real h: frame.h
    readonly property real angle: frame.angle
    property string label: ""
    property bool locked: false
    property bool canScale: true          // esquinas: escala proporcional
    property bool canResize: false        // lados: ancho / alto
    property bool canRotate: true
    property color accent: "#ff4f7d"
    // kind: "scale" | "resize" | "rotate"; edges: {l, r, t, b}
    signal started(string kind, var edges, point scenePoint)
    signal moved(string kind, var edges, point scenePoint, int modifiers)
    signal ended(string kind)

    x: frame.ox; y: frame.oy
    width: w; height: h
    transformOrigin: Item.TopLeft
    rotation: angle
    // Margen que necesita la región de entrada alrededor de la caja.
    readonly property int reach: 34

    Rectangle {
        anchors.fill: parent; anchors.margins: -3
        color: "transparent"; border.width: 1
        border.color: box.locked ? "#9a8a90" : box.accent
        opacity: .9
    }
    // Centro.
    Rectangle { width: 7; height: 7; radius: 4; x: box.w / 2 - 3.5; y: box.h / 2 - 3.5; color: "transparent"; border.color: box.accent; border.width: 1 }
    // Etiqueta (no gira con el elemento para poder leerla).
    Rectangle {
        visible: box.label !== ""
        x: -3; y: -height - 6
        rotation: -box.angle; transformOrigin: Item.BottomLeft
        width: tag.implicitWidth + 10; height: tag.implicitHeight + 4; radius: 3
        color: box.locked ? "#c0403a3d" : "#d0ff4f7d"
        Text { id: tag; anchors.centerIn: parent; text: box.label + (box.locked ? " · bloqueado" : ""); color: "white"; font.pixelSize: 10 }
    }
    // Indicador de giro.
    Rectangle { visible: box.canRotate && !box.locked; x: box.w / 2; y: -22; width: 1; height: 18; color: box.accent }
    Handle { visible: box.canRotate && !box.locked; kind: "rotate"; px: .5; py: 0; dy: -24; round: true; objectName: "editRotateHandle"; shape: Qt.CrossCursor }
    // Esquinas (escala) y lados (tamaño).
    Handle { visible: box.canScale && !box.locked; kind: "scale"; px: 0; py: 0; edges: ({l: true, t: true}); shape: Qt.SizeFDiagCursor }
    Handle { visible: box.canScale && !box.locked; kind: "scale"; px: 1; py: 0; edges: ({r: true, t: true}); shape: Qt.SizeBDiagCursor }
    Handle { visible: box.canScale && !box.locked; kind: "scale"; px: 0; py: 1; edges: ({l: true, b: true}); shape: Qt.SizeBDiagCursor }
    Handle { visible: box.canScale && !box.locked; kind: "scale"; px: 1; py: 1; edges: ({r: true, b: true}); shape: Qt.SizeFDiagCursor; objectName: "editScaleHandle" }
    Handle { visible: box.canResize && !box.locked; kind: "resize"; px: .5; py: 0; edges: ({t: true}); shape: Qt.SizeVerCursor }
    Handle { visible: box.canResize && !box.locked; kind: "resize"; px: .5; py: 1; edges: ({b: true}); shape: Qt.SizeVerCursor }
    Handle { visible: box.canResize && !box.locked; kind: "resize"; px: 0; py: .5; edges: ({l: true}); shape: Qt.SizeHorCursor }
    Handle { visible: box.canResize && !box.locked; kind: "resize"; px: 1; py: .5; edges: ({r: true}); shape: Qt.SizeHorCursor; objectName: "editResizeHandle" }

    component Handle: Rectangle {
        id: hd
        property string kind: "scale"
        property real px: 0
        property real py: 0
        property real dy: 0
        property var edges: ({})
        property bool round: false
        property int shape: Qt.ArrowCursor
        width: 9; height: 9; radius: round ? 5 : 1
        x: box.w * px - 4.5 + (px === 0 ? -3 : px === 1 ? 3 : 0)
        y: box.h * py - 4.5 + dy + (py === 0 && dy === 0 ? -3 : py === 1 ? 3 : 0)
        color: "white"; border.color: box.accent; border.width: 1
        MouseArea {
            anchors.fill: parent; anchors.margins: -5
            cursorShape: hd.shape
            preventStealing: true
            onPressed: m => box.started(hd.kind, hd.edges, mapToItem(null, m.x, m.y))
            onPositionChanged: m => { if (pressed) box.moved(hd.kind, hd.edges, mapToItem(null, m.x, m.y), m.modifiers) }
            onReleased: box.ended(hd.kind)
            onCanceled: box.ended(hd.kind)
        }
    }
}
