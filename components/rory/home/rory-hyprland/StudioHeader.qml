pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "StudioStyle.js" as S

// Common header of every Studio window: back to home, breadcrumb, title and
// window actions. Undo/redo appear only where the editor provides them.
Item {
    id: header
    property string title: ""
    property string section: ""
    property string symbol: ""
    property bool showHome: true
    property bool showUndo: false
    property bool undoEnabled: false
    property bool redoEnabled: false
    property bool showMenu: false
    property bool showCollapse: false
    property bool collapsed: false
    property bool peekable: true
    property bool showClose: true
    readonly property bool peeking: peekButton.pressed
    // Optional drag support for floating editors.
    property Item dragTarget: null
    property real dragMinimumX: 0
    property real dragMaximumX: 0
    property real dragMinimumY: 0
    property real dragMaximumY: 0
    readonly property alias menuButton: menuButton
    signal homeRequested()
    signal closeRequested()
    signal undoRequested()
    signal redoRequested()
    signal menuRequested()
    signal collapseRequested()
    signal dragFinished()
    readonly property bool dragging: dragArea.pressed
    readonly property var ui: S.of(palette)
    readonly property bool narrow: width > 0 && width < 470
    implicitHeight: 48

    RowLayout {
        anchors.fill: parent
        spacing: 6
        StudioToolButton {
            objectName: "studioHomeButton"
            visible: header.showHome
            text: "Inicio"
            symbol: "home"
            Accessible.name: "Volver al inicio de Studio"
            onClicked: header.homeRequested()
        }
        Rectangle {
            Layout.preferredWidth: 36
            Layout.preferredHeight: 36
            visible: header.symbol !== "" && !header.narrow
            radius: 11
            color: header.ui.accentSoft
            border.color: S.alpha(header.ui.accent, .35)
            StudioIcon { anchors.centerIn: parent; name: header.symbol; size: 20; color: header.ui.accent }
        }
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumWidth: 40
            MouseArea {
                id: dragArea
                anchors.fill: parent
                enabled: header.dragTarget !== null
                cursorShape: enabled ? Qt.SizeAllCursor : Qt.ArrowCursor
                drag.target: header.dragTarget
                drag.axis: Drag.XAndYAxis
                drag.minimumX: header.dragMinimumX
                drag.maximumX: header.dragMaximumX
                drag.minimumY: header.dragMinimumY
                drag.maximumY: header.dragMaximumY
                onReleased: header.dragFinished()
            }
            Column {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: 4
                anchors.verticalCenter: parent.verticalCenter
                spacing: 1
                Row {
                    width: parent.width
                    spacing: 5
                    visible: header.section !== ""
                    Text {
                        id: crumbHome
                        text: header.showHome ? "Inicio" : "Rory Desktop Studio"
                        color: crumbMouse.containsMouse ? header.ui.accent : header.ui.faint
                        font.pixelSize: S.type.caption
                        font.underline: crumbMouse.containsMouse
                        MouseArea {
                            id: crumbMouse
                            anchors.fill: parent
                            enabled: header.showHome
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: header.homeRequested()
                        }
                    }
                    StudioIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        name: "chevron-right"; size: 10; weight: 1.4
                        color: header.ui.faint
                    }
                    Text {
                        width: Math.max(0, parent.width - crumbHome.width - 25)
                        text: header.section
                        color: header.ui.muted
                        font.pixelSize: S.type.caption
                        elide: Text.ElideRight
                    }
                }
                Text {
                    width: parent.width
                    text: header.title
                    color: header.ui.strong
                    font.pixelSize: header.narrow ? 16 : S.type.title
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }
            }
        }
        StudioToolButton {
            objectName: "studioPeekButton"
            id: peekButton
            visible: header.peekable
            text: "Ver escritorio"
            symbol: "peek"
            Accessible.name: "Mantén pulsado para ver el escritorio"
        }
        StudioToolButton {
            objectName: "undoAction"
            visible: header.showUndo
            text: "↶"
            enabled: header.undoEnabled
            Accessible.name: "Deshacer · Ctrl+Z"
            onClicked: header.undoRequested()
        }
        StudioToolButton {
            objectName: "redoAction"
            visible: header.showUndo
            text: "↷"
            enabled: header.redoEnabled
            Accessible.name: "Rehacer · Ctrl+Shift+Z"
            onClicked: header.redoRequested()
        }
        StudioToolButton {
            id: menuButton
            visible: header.showMenu
            text: "⋯"
            Accessible.name: "Opciones de composición y ventana"
            onClicked: header.menuRequested()
        }
        StudioToolButton {
            visible: header.showCollapse
            text: header.collapsed ? "▣" : "—"
            Accessible.name: header.collapsed ? "Expandir editor" : "Contraer editor"
            onClicked: header.collapseRequested()
        }
        StudioToolButton {
            visible: header.showClose
            text: "×"
            Accessible.name: "Cerrar Studio · Esc"
            onClicked: header.closeRequested()
        }
    }
}
