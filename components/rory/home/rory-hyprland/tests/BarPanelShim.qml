import QtQuick
// Sustituto de PanelWindow para las pruebas fuera de pantalla: conserva como
// propiedades lo que el compositor recibiría (anclajes, márgenes, zona
// exclusiva, máscara) para poder comprobarlo.
Window {
    component Sides: QtObject { property bool top; property bool bottom; property bool left; property bool right }
    component Gaps: QtObject { property int left; property int top; property int right; property int bottom }
    property Sides anchors: Sides {}
    property Gaps margins: Gaps {}
    property int exclusionMode
    property int exclusiveZone
    property var mask
    property real implicitWidth
    property real implicitHeight
    width: Math.max(1, implicitWidth); height: Math.max(1, implicitHeight)
    visible: true
}
