pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import "StudioStyle.js" as S

// Collapsible group. The header names the group and summarises what it holds;
// the open/closed state is remembered for the rest of the session.
ColumnLayout {
    id: section
    required property string title
    property bool expanded: true
    property bool headerVisible: true
    // One line describing what the group contains.
    property string summary: ""
    // Optional StudioIcon name.
    property string symbol: ""
    // Marks technical groups with an "Avanzado" tag.
    property bool advanced: false
    // Draw the group as a framed card (top-level groups) or flat (nested groups).
    property bool framed: true
    property string memoryKey: objectName !== "" ? objectName : title
    default property alias content: body.data
    readonly property var ui: S.of(palette)
    readonly property bool themed: !ui.legacy
    property real openness: expanded ? 1 : 0
    Behavior on openness { enabled: section.themed; NumberAnimation { duration: S.normal; easing.type: Easing.OutCubic } }

    Layout.fillWidth: true
    spacing: 0
    onExpandedChanged: S.remember(memoryKey, expanded)
    Component.onCompleted: {
        const saved = S.remembered(memoryKey)
        if (headerVisible && saved !== undefined && saved !== expanded) expanded = saved
    }

    Rectangle {
        id: frame
        Layout.fillWidth: true
        implicitHeight: column.implicitHeight
        radius: section.themed ? 10 : 0
        color: section.themed && section.framed && section.headerVisible ? S.alpha(section.ui.surface, .72) : "transparent"
        border.width: section.themed && section.framed && section.headerVisible ? 1 : 0
        border.color: section.expanded ? section.ui.borderStrong : section.ui.border
        Behavior on border.color { enabled: section.themed; ColorAnimation { duration: S.normal } }

        ColumnLayout {
            id: column
            width: parent.width
            spacing: 0

            Rectangle {
                id: header
                visible: section.headerVisible
                Layout.fillWidth: true
                implicitHeight: section.themed ? Math.max(44, headerRow.implicitHeight + 18) : 34
                radius: section.themed ? 10 : 6
                activeFocusOnTab: true
                Accessible.role: Accessible.Button
                Accessible.name: section.title + (section.expanded ? ", desplegado" : ", plegado")
                Accessible.description: section.summary
                Keys.onSpacePressed: section.expanded = !section.expanded
                Keys.onReturnPressed: section.expanded = !section.expanded
                color: section.themed
                    ? (headerMouse.pressed ? section.ui.controlDown : headerMouse.containsMouse ? S.alpha(section.ui.hover, .7) : "transparent")
                    : (headerMouse.pressed ? section.ui.controlDown : headerMouse.containsMouse ? section.ui.controlHover : section.ui.control)
                border.width: section.themed ? (header.activeFocus ? 1 : 0) : 1
                border.color: header.activeFocus ? section.ui.focus : section.ui.controlBorder
                Behavior on color { enabled: section.themed; ColorAnimation { duration: S.fast } }

                MouseArea {
                    id: headerMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: { header.forceActiveFocus(); section.expanded = !section.expanded }
                }
                Text {
                    visible: !section.themed
                    anchors.centerIn: parent
                    width: parent.width - 22
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    text: (section.expanded ? "▾  " : "▸  ") + section.title
                    color: section.ui.text
                    font.pixelSize: 13
                }
                RowLayout {
                    id: headerRow
                    visible: section.themed
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    spacing: 10
                    StudioIcon {
                        name: "chevron-right"
                        size: 14
                        color: section.expanded ? section.ui.accent : section.ui.faint
                        rotation: section.openness * 90
                    }
                    StudioIcon {
                        visible: section.symbol !== ""
                        name: section.symbol
                        size: 18
                        color: section.expanded ? section.ui.accent : section.ui.muted
                        Behavior on color { ColorAnimation { duration: S.normal } }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 1
                        Text {
                            Layout.fillWidth: true
                            text: section.title
                            color: section.ui.strong
                            font.pixelSize: S.type.section
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }
                        Text {
                            Layout.fillWidth: true
                            visible: section.summary !== ""
                            text: section.summary
                            color: section.ui.muted
                            font.pixelSize: S.type.caption
                            elide: Text.ElideRight
                        }
                    }
                    Rectangle {
                        visible: section.advanced
                        implicitWidth: advancedLabel.implicitWidth + 14
                        implicitHeight: 20
                        radius: 10
                        color: "transparent"
                        border.color: section.ui.border
                        Text {
                            id: advancedLabel
                            anchors.centerIn: parent
                            text: "Avanzado"
                            color: section.ui.faint
                            font.pixelSize: 10
                            font.letterSpacing: .4
                        }
                    }
                }
            }

            Item {
                id: clipper
                Layout.fillWidth: true
                readonly property real pad: section.themed && section.headerVisible ? 12 : 0
                visible: !section.headerVisible || section.expanded || section.openness > 0
                clip: section.headerVisible && section.openness < 1
                implicitHeight: section.headerVisible
                    ? (body.implicitHeight + pad + (section.themed ? 4 : 10)) * section.openness
                    : body.implicitHeight
                opacity: section.headerVisible ? Math.min(1, section.openness * 1.4) : 1
                ColumnLayout {
                    id: body
                    x: clipper.pad
                    y: section.headerVisible ? (section.themed ? 4 : 10) : 0
                    width: Math.max(0, clipper.width - 2 * clipper.pad)
                    spacing: 10
                }
            }
        }
    }
}
