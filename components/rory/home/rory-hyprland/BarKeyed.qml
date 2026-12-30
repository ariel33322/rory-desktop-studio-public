import QtQuick

// Rory Bar Studio · fase 3 · modelo por identificador para los Repeater de la
// barra. Conserva el delegado de cada nodo/elemento mientras exista y solo le
// pasa su nueva descripción (role «json») si cambió de verdad: editar un módulo
// no vuelve a crear los demás, y los que no cambian no se tocan.
QtObject {
    id: keyed
    property var values: []
    readonly property ListModel model: ListModel {}
    onValuesChanged: sync()
    Component.onCompleted: sync()
    function sync() {
        const list = values || [], m = model
        const want = list.map(v => v.id)
        const keys = []
        for (let i = 0; i < m.count; i++) keys.push(m.get(i).key)
        for (let i = keys.length - 1; i >= 0; i--) if (want.indexOf(keys[i]) < 0) { m.remove(i); keys.splice(i, 1) }
        for (let i = 0; i < list.length; i++) {
            const id = want[i], json = JSON.stringify(list[i])
            const j = keys.indexOf(id, i)
            if (j < 0) { m.insert(i, {key: id, json: json}); keys.splice(i, 0, id); continue }
            if (j !== i) { m.move(j, i, 1); keys.splice(i, 0, keys.splice(j, 1)[0]) }
            if (m.get(i).json !== json) m.setProperty(i, "json", json)
        }
    }
}
