pragma ComponentBehavior: Bound
import QtQuick

// Rory Desktop Studio · menú contextual común de edición (clic derecho sobre un
// elemento del escritorio mientras se edita). Es un elemento de la propia superficie
// del componente (no una ventana ni un popup): el adaptador añade su rectángulo a la
// región de entrada mientras está abierto. Solo ofrece las acciones que el motor del
// componente admite (canDo); nunca ejecuta la función real de un módulo o control.
Rectangle {
    id: menu
    objectName: "editContextMenu"
    property var adapter: null
    property var ids: []
    property var entries: []           // [{action, text}] ya filtradas
    property var candidates: []        // elementos superpuestos bajo el puntero [{component, id, name}]
    readonly property bool open: visible
    signal closed()
    visible: false
    z: 1000
    width: 230
    height: column.implicitHeight + 10
    radius: 10
    color: "#f2170a12"
    border.color: "#80ff5b9a"
    readonly property var catalog: [
        {action: "select", text: "Seleccionar"},
        {action: "duplicate", text: "Duplicar"},
        {action: "delete", text: "Eliminar"},
        {action: "lock", text: "Bloquear"},
        {action: "unlock", text: "Desbloquear"},
        {action: "hide", text: "Ocultar"},
        {action: "copyStyle", text: "Copiar propiedades"},
        {action: "pasteStyle", text: "Pegar propiedades"},
        {action: "resetTransform", text: "Restablecer transformación"},
        {action: "raise", text: "Traer al frente"},
        {action: "lower", text: "Enviar al fondo"},
        {action: "deselect", text: "Quitar la selección"}
    ]
    // Abre en (x, y) del padre para los elementos dados.
    function popup(px, py, adapterObj, idList, overlapping) {
        adapter = adapterObj; ids = idList || []
        entries = catalog.filter(e => adapterObj && adapterObj.canDo && adapterObj.canDo(e.action, ids))
        candidates = overlapping || []
        const pw = parent ? parent.width : 1e5, ph = parent ? parent.height : 1e5
        x = Math.max(4, Math.min(pw - width - 4, px))
        visible = true
        y = Math.max(4, Math.min(ph - height - 4, py))
    }
    function close() { if (visible) { visible = false; closed() } }
    Column {
        id: column
        x: 5; y: 5; width: parent.width - 10
        // Elementos superpuestos: elegir cuál seleccionar.
        Repeater {
            model: menu.candidates.length > 1 ? menu.candidates : []
            delegate: Entry {
                required property var modelData
                text: "Seleccionar: " + modelData.name
                onActivated: { menu.close(); EditBus.select(modelData.component, [modelData.id]) }
            }
        }
        Rectangle { visible: menu.candidates.length > 1; width: parent.width; height: 1; color: "#40ffffff" }
        Repeater {
            model: menu.entries
            delegate: Entry {
                required property var modelData
                objectName: "editMenu-" + modelData.action
                text: modelData.text
                onActivated: { const a = menu.adapter, ids = menu.ids; menu.close(); if (a) a.doAction(modelData.action, ids) }
            }
        }
    }
    component Entry: Rectangle {
        id: en
        property alias text: label.text
        signal activated()
        width: column.width; height: 28; radius: 6
        color: area.containsMouse ? "#40ff4f7d" : "transparent"
        Text { id: label; x: 10; anchors.verticalCenter: parent.verticalCenter; color: "#ffe6f0"; font.pixelSize: 12 }
        MouseArea { id: area; anchors.fill: parent; hoverEnabled: true; onClicked: en.activated() }
    }
}
