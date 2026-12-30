import QtQuick
import "BarModules.js" as M

// Rory Bar Studio · fase 3 · zona que recibe clics y rueda de un módulo o de
// un elemento y emite la acción asignada a cada interacción. Solo acepta los
// botones que tienen acción: el resto pasa al módulo que hay debajo. Si hay
// acción de doble clic, el clic izquierdo espera un instante para distinguirlos.
MouseArea {
    id: area
    property var actions: null
    property bool active: true
    signal triggered(string slot, var action)
    readonly property bool has: active && !!actions
    function on(slot) { return has && !!actions[slot] && actions[slot].do !== "none" }
    enabled: has && M.hasActions(actions)
    // Fase 5: «puntero encima» (abrir un menú al pasar). Se dispara tras un
    // instante quieto encima; al salir se avisa (el menú decide si se cierra con
    // margen, para que el puntero pueda viajar del módulo al menú).
    hoverEnabled: on("hover")
    signal pointerLeft()
    Timer { id: dwell; interval: 220; onTriggered: area.fire("hover") }
    onContainsMouseChanged: { if (!on("hover")) return; if (containsMouse) dwell.restart(); else { dwell.stop(); area.pointerLeft() } }
    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
    acceptedButtons: (on("left") || on("double") ? Qt.LeftButton : 0) | (on("right") ? Qt.RightButton : 0) | (on("middle") ? Qt.MiddleButton : 0)
    function fire(slot) { if (on(slot)) triggered(slot, actions[slot]) }
    Timer { id: single; interval: 260; onTriggered: area.fire("left") }
    onClicked: mouse => {
        if (mouse.button === Qt.RightButton) fire("right")
        else if (mouse.button === Qt.MiddleButton) fire("middle")
        else if (on("double")) single.restart()
        else fire("left")
    }
    onDoubleClicked: mouse => { if (mouse.button === Qt.LeftButton && on("double")) { single.stop(); fire("double") } }
    onWheel: wheel => {
        const dy = wheel.angleDelta.y || wheel.angleDelta.x
        const slot = dy > 0 ? "up" : "down"
        if (on(slot)) { fire(slot); wheel.accepted = true } else wheel.accepted = false
    }
}
