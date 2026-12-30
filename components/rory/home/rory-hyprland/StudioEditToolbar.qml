pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "StudioStyle.js" as S
import "edit"

// Rory Desktop Studio · barra de herramientas común de edición. La misma, en el mismo
// sitio (debajo de la barra de perfiles), en el reloj, el visualizador, el monitor, las
// barras, los menús y el teléfono. Cada editor solo indica cómo deshacer y rehacer, qué
// hay seleccionado y si edita sobre el escritorio; las herramientas son comunes.
ColumnLayout {
    id: bar
    objectName: "studioEditToolbar"
    spacing: 6
    readonly property var ui: S.of(palette)
    // Lo que aporta cada editor.
    property string component: ""                 // clock, audio, monitor, bars, menus, phone
    property bool undoEnabled: false
    property bool redoEnabled: false
    property string selectionText: ""
    property bool desktopCapable: EditBus.desktopComponents.indexOf(component) >= 0
    readonly property bool desktopReady: EditBus.desktopReady && EditBus.component === component
    readonly property bool desktopActive: desktopReady && EditBus.editing
    property bool arrangeCapable: desktopCapable
    signal undoRequested()
    signal redoRequested()
    signal finishRequested()                      // cerrar campos en edición antes de actuar
    readonly property var p: EditBus.prefs
    readonly property bool guidesOn: p.screenGuides || p.itemGuides || p.crossGuides
    property bool prefsOpen: false
    property string notice: ""

    RowLayout {
        Layout.fillWidth: true
        spacing: 4
        StudioToolButton { objectName: "editUndo"; text: "↶"; Accessible.name: "Deshacer (Ctrl+Z)"; enabled: bar.undoEnabled
            ToolTip.visible: hovered; ToolTip.text: Accessible.name; onClicked: { bar.finishRequested(); bar.undoRequested() } }
        StudioToolButton { objectName: "editRedo"; text: "↷"; Accessible.name: "Rehacer (Ctrl+Y)"; enabled: bar.redoEnabled
            ToolTip.visible: hovered; ToolTip.text: Accessible.name; onClicked: { bar.finishRequested(); bar.redoRequested() } }
        Rectangle { Layout.preferredWidth: 1; Layout.preferredHeight: 22; color: bar.ui.border; visible: bar.desktopCapable }
        StudioToolButton {
            objectName: "editDesktop"; visible: bar.desktopCapable; enabled: bar.desktopReady
            symbol: "window"; text: "Editar sobre el escritorio"; checkable: true; checked: bar.desktopActive
            Accessible.name: !bar.desktopReady ? "Edición sobre el escritorio no disponible" : bar.desktopActive ? "Edición sobre el escritorio activa: pulsa un elemento para seleccionarlo, arrástralo para moverlo (Alt = sin ajuste)" : "Activar la edición sobre el escritorio"
            ToolTip.visible: hovered; ToolTip.text: Accessible.name
            onClicked: { bar.finishRequested(); EditBus.setDesktop(!bar.desktopActive) }
        }
        StudioToolButton {
            objectName: "editToolSelect"; visible: bar.desktopCapable; enabled: bar.desktopActive
            symbol: "pointer"; text: "Seleccionar"; checkable: true; checked: EditBus.tool === "select"
            Accessible.name: "Seleccionar: pulsar un elemento lo selecciona sin moverlo"; ToolTip.visible: hovered; ToolTip.text: Accessible.name
            onClicked: EditBus.tool = "select"
        }
        StudioToolButton {
            objectName: "editToolMove"; visible: bar.desktopCapable; enabled: bar.desktopActive
            symbol: "move"; text: "Mover"; checkable: true; checked: EditBus.tool === "move"
            Accessible.name: "Mover: arrastrar un elemento lo mueve con guías y ajuste"; ToolTip.visible: hovered; ToolTip.text: Accessible.name
            onClicked: EditBus.tool = "move"
        }
        StudioToolButton {
            objectName: "editDeselect"; visible: bar.desktopCapable; enabled: EditBus.selection.ids.length > 0
            symbol: "close"; text: "Quitar la selección"
            Accessible.name: "Quitar la selección"; ToolTip.visible: hovered; ToolTip.text: Accessible.name
            onClicked: EditBus.clearSelection()
        }
        Rectangle { Layout.preferredWidth: 1; Layout.preferredHeight: 22; color: bar.ui.border; visible: bar.desktopCapable }
        StudioToolButton {
            objectName: "editGuides"; visible: bar.desktopCapable
            symbol: "guides"; text: "Guías"; checkable: true; checked: bar.guidesOn
            Accessible.name: "Guías de alineación (pantalla, elementos y otros componentes)"
            ToolTip.visible: hovered; ToolTip.text: Accessible.name
            onClicked: { const on = !bar.guidesOn; const q = JSON.parse(JSON.stringify(bar.p)); q.screenGuides = on; q.itemGuides = on; q.crossGuides = on; EditBus.writePrefs(q) }
        }
        StudioToolButton {
            objectName: "editGrid"; visible: bar.desktopCapable
            symbol: "grid"; text: "Cuadrícula"; checkable: true; checked: bar.p.grid.show
            Accessible.name: "Mostrar la cuadrícula"; ToolTip.visible: hovered; ToolTip.text: Accessible.name
            onClicked: EditBus.setPref("grid.show", !bar.p.grid.show)
        }
        StudioToolButton {
            objectName: "editSnap"; visible: bar.desktopCapable
            symbol: "magnet"; text: "Ajuste magnético"; checkable: true; checked: bar.p.snap
            Accessible.name: "Ajuste magnético (mantén Alt para desactivarlo mientras arrastras)"; ToolTip.visible: hovered; ToolTip.text: Accessible.name
            onClicked: EditBus.setPref("snap", !bar.p.snap)
        }
        StudioToolButton {
            objectName: "editArrange"; visible: bar.arrangeCapable
            symbol: "align"; text: "Alinear y distribuir"
            Accessible.name: "Alinear y distribuir la selección"; ToolTip.visible: hovered && !arrangeMenu.visible; ToolTip.text: Accessible.name
            onClicked: arrangeMenu.open()
            StudioMenu {
                id: arrangeMenu
                y: parent.height
                StudioMenuItem { text: "Alinear a la izquierda"; onTriggered: bar.arrange("left") }
                StudioMenuItem { text: "Centrar horizontalmente"; onTriggered: bar.arrange("hcenter") }
                StudioMenuItem { text: "Alinear a la derecha"; onTriggered: bar.arrange("right") }
                StudioMenuItem { text: "Alinear arriba"; onTriggered: bar.arrange("top") }
                StudioMenuItem { text: "Centrar verticalmente"; onTriggered: bar.arrange("vcenter") }
                StudioMenuItem { text: "Alinear abajo"; onTriggered: bar.arrange("bottom") }
                StudioMenuItem { text: "Distribuir en horizontal"; onTriggered: bar.arrange("distribute-x") }
                StudioMenuItem { text: "Distribuir en vertical"; onTriggered: bar.arrange("distribute-y") }
            }
        }
        StudioToolButton {
            objectName: "editPrefs"; visible: bar.desktopCapable
            symbol: "sliders"; text: "Configuración de guías"; checkable: true; checked: bar.prefsOpen
            Accessible.name: "Configuración de guías, cuadrícula y ajuste"; ToolTip.visible: hovered; ToolTip.text: Accessible.name
            onClicked: bar.prefsOpen = !bar.prefsOpen
        }
        Item { Layout.fillWidth: true }
    }
    // Información del elemento seleccionado.
    RowLayout {
        Layout.fillWidth: true
        spacing: 6
        Label {
            objectName: "editSelection"
            Layout.fillWidth: true; elide: Text.ElideRight
            color: bar.ui.muted; font.pixelSize: 12
            text: bar.selectionText
        }
        Label {
            visible: bar.desktopCapable
            text: !bar.desktopReady ? "Edición sobre el escritorio no disponible" : bar.desktopActive ? "Pulsa lo que quieras editar en el escritorio" : "Edición sobre el escritorio desactivada"
            color: bar.ui.faint; font.pixelSize: 11; elide: Text.ElideRight
            Layout.maximumWidth: bar.width * .5
        }
    }
    Label { Layout.fillWidth: true; visible: bar.notice !== ""; text: bar.notice; color: bar.ui.muted; font.pixelSize: 12; wrapMode: Text.WordWrap }
    Loader {
        Layout.fillWidth: true
        active: bar.prefsOpen
        visible: active
        sourceComponent: StudioEditPrefsPanel {}
    }
    function arrange(mode) { finishRequested(); notice = EditBus.arrange(component, mode); if (notice) noticeTimer.restart() }
    Timer { id: noticeTimer; interval: 5000; onTriggered: bar.notice = "" }
}
