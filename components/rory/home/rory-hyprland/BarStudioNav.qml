pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "StudioStyle.js" as S

// Rory Bar Studio · menú lateral: secciones con subcategorías en lugar de filas de
// categorías. Solo presenta la navegación de BarsEditor (editor.navSections,
// editor.shownCategory, editor.navigate); no contiene herramientas propias.
// Plegado = columna de iconos; cada icono abre sus subcategorías al lado.
Item {
    id: nav
    objectName: "barStudioNav"
    property var editor: null
    readonly property var ui: S.of(palette)
    // Con la ventana estrecha se contrae sola a iconos (sin cambiar la preferencia guardada).
    property bool narrow: false
    readonly property bool collapsed: !!editor && (editor.navCollapsed || narrow)
    readonly property var sections: editor ? editor.navSections : []
    readonly property string current: editor ? editor.shownCategory : ""
    readonly property string currentSection: editor ? editor.sectionOf(current) : ""
    // Secciones desplegadas a mano (además de la que contiene la categoría actual).
    property var opened: ({})
    function isOpen(id) { return id === currentSection || opened[id] === true }
    function toggle(id) {
        const o = Object.assign({}, opened)
        if (id === currentSection) return
        o[id] = !o[id]; opened = o
    }
    implicitWidth: collapsed ? 46 : 216
    Behavior on implicitWidth { NumberAnimation { duration: S.normal; easing.type: Easing.OutCubic } }
    clip: true

    Rectangle {
        anchors.fill: parent
        radius: 12
        color: nav.ui.field
        border.color: nav.ui.border
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 5
        spacing: 4
        // Cabecera: plegar / desplegar.
        AbstractButton {
            id: fold
            objectName: "barStudioNavFold"
            visible: !nav.narrow
            Layout.fillWidth: true
            implicitHeight: 30
            hoverEnabled: true
            Accessible.name: nav.collapsed ? "Mostrar el menú lateral" : "Contraer el menú lateral"
            ToolTip.visible: hovered; ToolTip.text: Accessible.name; ToolTip.delay: 500
            onClicked: if (nav.editor) nav.editor.navCollapsed = !nav.editor.navCollapsed
            background: Rectangle { radius: 8; color: fold.hovered ? nav.ui.hover : "transparent" }
            contentItem: RowLayout {
                spacing: 6
                Text {
                    Layout.fillWidth: true
                    Layout.leftMargin: 6
                    visible: !nav.collapsed
                    text: "Secciones"
                    color: nav.ui.faint
                    font.pixelSize: S.type.caption
                    font.weight: Font.DemiBold
                    font.letterSpacing: .6
                    elide: Text.ElideRight
                }
                StudioIcon {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.rightMargin: nav.collapsed ? 0 : 4
                    name: "chevron-right"
                    size: 15
                    rotation: nav.collapsed ? 0 : 180
                    color: fold.hovered ? nav.ui.text : nav.ui.muted
                    Behavior on rotation { NumberAnimation { duration: S.normal; easing.type: Easing.OutCubic } }
                }
            }
        }
        Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: nav.ui.border }

        Flickable {
            id: flick
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentWidth: width
            contentHeight: list.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar { policy: flick.contentHeight > flick.height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff }
            ColumnLayout {
                id: list
                width: flick.width
                spacing: 2
                Repeater {
                    model: nav.sections
                    delegate: ColumnLayout {
                        id: sec
                        required property var modelData
                        readonly property bool here: modelData.id === nav.currentSection
                        readonly property bool open: !nav.collapsed && nav.isOpen(modelData.id)
                        Layout.fillWidth: true
                        spacing: 1
                        AbstractButton {
                            id: head
                            objectName: "barNavSection_" + sec.modelData.id
                            Layout.fillWidth: true
                            implicitHeight: nav.collapsed ? 36 : 32
                            hoverEnabled: true
                            Accessible.name: sec.modelData.title
                            ToolTip.visible: nav.collapsed && hovered && !flyout.visible; ToolTip.text: sec.modelData.title; ToolTip.delay: 300
                            onClicked: {
                                if (nav.collapsed) { flyout.section = sec.modelData; flyout.y = head.mapToItem(nav, 0, 0).y; flyout.open() }
                                else if (sec.modelData.items.length === 1) nav.editor.navigate(sec.modelData.items[0])
                                else nav.toggle(sec.modelData.id)
                            }
                            background: Rectangle {
                                radius: 8
                                color: sec.here && nav.collapsed ? nav.ui.selected : head.hovered ? nav.ui.hover : "transparent"
                                border.color: sec.here && nav.collapsed ? S.alpha(nav.ui.accent, .6) : head.visualFocus ? nav.ui.focus : "transparent"
                                Behavior on color { ColorAnimation { duration: S.fast } }
                            }
                            contentItem: RowLayout {
                                spacing: 8
                                StudioIcon {
                                    Layout.leftMargin: nav.collapsed ? 0 : 6
                                    Layout.alignment: nav.collapsed ? Qt.AlignHCenter : Qt.AlignVCenter
                                    Layout.fillWidth: nav.collapsed
                                    name: sec.modelData.symbol
                                    size: nav.collapsed ? 19 : 16
                                    color: sec.here ? nav.ui.accent : head.hovered ? nav.ui.text : nav.ui.muted
                                }
                                Text {
                                    Layout.fillWidth: true
                                    visible: !nav.collapsed
                                    text: sec.modelData.title
                                    color: sec.here ? nav.ui.strong : head.hovered ? nav.ui.text : nav.ui.label
                                    font.pixelSize: S.type.body
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                }
                                StudioIcon {
                                    Layout.rightMargin: 4
                                    visible: !nav.collapsed && sec.modelData.items.length > 1
                                    name: "chevron-down"
                                    size: 13
                                    rotation: sec.open ? 0 : -90
                                    color: nav.ui.faint
                                    Behavior on rotation { NumberAnimation { duration: S.fast } }
                                }
                            }
                        }
                        Repeater {
                            model: sec.open ? sec.modelData.items : []
                            delegate: NavItem { required property var modelData; entry: modelData; Layout.leftMargin: 10 }
                        }
                    }
                }
            }
        }
    }

    // Subcategorías de una sección con el menú plegado.
    Popup {
        id: flyout
        property var section: null
        x: nav.width + 4
        width: 196
        padding: 5
        modal: false
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        background: Rectangle { radius: 12; color: nav.ui.popup; border.color: nav.ui.popupBorder }
        contentItem: ColumnLayout {
            spacing: 2
            Text {
                Layout.fillWidth: true; Layout.margins: 6
                text: flyout.section ? flyout.section.title : ""
                color: nav.ui.faint; font.pixelSize: S.type.caption; font.weight: Font.DemiBold
            }
            Repeater {
                model: flyout.section ? flyout.section.items : []
                delegate: NavItem { required property var modelData; entry: modelData; onPicked: flyout.close() }
            }
        }
    }

    component NavItem: AbstractButton {
        id: item
        required property var entry
        signal picked()
        readonly property bool current: !!nav.editor && entry.id === nav.current && (!entry.target || nav.editor.targetKey === entry.target)
        objectName: "barNavItem_" + entry.id
        Layout.fillWidth: true
        implicitHeight: 30
        hoverEnabled: true
        Accessible.name: entry.title
        ToolTip.visible: hovered && !!entry.hint; ToolTip.text: entry.hint || ""; ToolTip.delay: 700
        onClicked: { nav.editor.navigate(entry); picked() }
        background: Rectangle {
            radius: 8
            color: item.current ? nav.ui.selected : item.hovered ? nav.ui.hover : "transparent"
            border.color: item.current ? S.alpha(nav.ui.accent, .6) : item.visualFocus ? nav.ui.focus : "transparent"
            Behavior on color { ColorAnimation { duration: S.fast } }
            Rectangle {
                visible: item.current
                width: 3; radius: 1.5
                anchors { left: parent.left; top: parent.top; bottom: parent.bottom; margins: 6 }
                color: nav.ui.accent
            }
        }
        contentItem: RowLayout {
            spacing: 7
            StudioIcon {
                Layout.leftMargin: 8
                name: item.entry.symbol
                size: 14
                color: item.current ? nav.ui.accent : item.hovered ? nav.ui.text : nav.ui.muted
            }
            Text {
                Layout.fillWidth: true
                text: item.entry.title
                color: item.current ? nav.ui.strong : item.hovered ? nav.ui.text : nav.ui.muted
                font.pixelSize: S.type.body
                font.weight: item.current ? Font.DemiBold : Font.Normal
                elide: Text.ElideRight
            }
        }
    }
}
