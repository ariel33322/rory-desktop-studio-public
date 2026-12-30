import QtQuick
import Quickshell
import Quickshell.Wayland

// Rory Bar Studio · fase 5 · fondo de un menú MODAL (opcional, nunca por defecto).
// Es una superficie VISIBLE a pantalla completa que oscurece el escritorio y
// recibe sus clics (cerrar la cadena). Solo existe mientras el menú modal está
// abierto. Sin «modal», un menú nunca crea superficies grandes ni invisibles.
PanelWindow {
    id: backdrop
    required property var surface
    screen: surface.output
    color: "#66000000"
    WlrLayershell.namespace: "rory-menu-modal"
    WlrLayershell.layer: WlrLayer.Top
    exclusionMode: ExclusionMode.Ignore
    anchors { top: true; bottom: true; left: true; right: true }
    MouseArea { anchors.fill: parent; onClicked: if (backdrop.surface.menuManager) backdrop.surface.menuManager.closeChain(backdrop.surface.barId, "clic en el fondo modal") }
}
