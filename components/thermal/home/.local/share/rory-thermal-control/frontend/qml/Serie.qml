import QtQuick
// Mantiene un tramo del historial al día
QtObject {
    id: r
    property int segundos: 60
    property var datos: []
    function toma() { datos = puente.tramo(segundos) }
    onSegundosChanged: toma()
    Component.onCompleted: toma()
    property var c: Connections { target: puente; function onHistoria() { r.toma() } }
}
