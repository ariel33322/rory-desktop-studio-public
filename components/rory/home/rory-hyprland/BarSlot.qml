pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

// Rory Bar Studio · una zona (inicio, centro o final) de la distribución automática.
GridLayout {
    id: zone
    required property string slot
    required property var host
    columns: host.vertical ? 1 : 999
    columnSpacing: host.bar.spacing
    rowSpacing: host.bar.spacing
    function containers() { const out = []; for (let i = 0; i < boxes.count; i++) { const it = boxes.itemAt(i); if (it && it.visible) out.push(it) } return out }
    // Por identificador (fase 3): editar un contenedor no vuelve a crear los demás.
    readonly property BarKeyed keyed: BarKeyed { values: zone.host.bar.children.filter(c => c.enabled && c.slot === zone.slot) }
    Repeater {
        id: boxes
        model: zone.keyed.model
        delegate: BarNode {
            required property string json
            node: JSON.parse(json); host: zone.host; orientation: zone.host.bar.orientation
            crossSize: zone.host.crossSize
        }
        onItemAdded: Qt.callLater(zone.host.refreshInput)
        onItemRemoved: Qt.callLater(zone.host.refreshInput)
    }
}
