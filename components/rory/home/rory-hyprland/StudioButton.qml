import QtQuick
import QtQuick.Controls
import "StudioStyle.js" as S

// Studio button. Inside a Studio surface it follows the active theme; elsewhere
// (Crimson Control Center, taskbar panels) it keeps its original colours.
Button {
    id: control
    readonly property var ui: S.of(palette)
    // StudioIcon name shown before the text (themed surfaces only).
    property string symbol: ""
    // normal | primary | ghost | danger
    property string kind: "normal"
    property bool iconOnly: false
    // Left-align the label (list rows); buttons centre it by default.
    property bool alignLeft: false
    readonly property string shownSymbol: ui.legacy ? "" : symbol
    readonly property bool showsIconOnly: iconOnly && shownSymbol !== ""
    readonly property color ink: !enabled ? ui.disabled
        : ui.legacy ? ui.text
        : kind === "primary" ? ui.onAccent
        : kind === "danger" ? ui.danger
        : checked ? ui.strong : ui.text
    implicitHeight: 34
    implicitWidth: showsIconOnly ? 34 : Math.max(76, implicitContentWidth + 22)
    leftPadding: 11
    rightPadding: 11
    hoverEnabled: true
    font.pixelSize: 13
    scale: down && !ui.legacy ? 0.97 : 1
    Behavior on scale { enabled: !control.ui.legacy; NumberAnimation { duration: S.fast; easing.type: Easing.OutCubic } }
    ToolTip.visible: showsIconOnly && hovered && Accessible.name !== "" && Accessible.name !== text
    ToolTip.text: Accessible.name
    ToolTip.delay: 450

    contentItem: Item {
        implicitWidth: control.ui.legacy ? legacyLabel.implicitWidth
            : (control.shownSymbol !== "" ? (control.showsIconOnly ? 18 : 23) : 0) + (control.showsIconOnly ? 0 : themedLabel.implicitWidth)
        implicitHeight: Math.max(legacyLabel.implicitHeight, row.implicitHeight)
        Text {
            id: legacyLabel
            anchors.fill: parent
            visible: control.ui.legacy
            text: control.text
            font: control.font
            color: control.ink
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
        }
        Row {
            id: row
            visible: !control.ui.legacy
            anchors.horizontalCenter: control.alignLeft ? undefined : parent.horizontalCenter
            anchors.left: control.alignLeft ? parent.left : undefined
            anchors.verticalCenter: parent.verticalCenter
            spacing: 7
            StudioIcon {
                anchors.verticalCenter: parent.verticalCenter
                visible: control.shownSymbol !== ""
                name: control.shownSymbol
                size: control.showsIconOnly ? 18 : 16
                color: control.ink
            }
            Text {
                id: themedLabel
                anchors.verticalCenter: parent.verticalCenter
                visible: !control.showsIconOnly
                width: Math.min(implicitWidth, Math.max(0, control.availableWidth - (control.shownSymbol !== "" ? 23 : 0)))
                text: control.text
                font.pixelSize: control.font.pixelSize
                font.weight: control.kind === "primary" || control.checked ? Font.DemiBold : Font.Normal
                color: control.ink
                elide: Text.ElideRight
                verticalAlignment: Text.AlignVCenter
            }
        }
    }

    background: Rectangle {
        radius: control.ui.radius
        color: {
            const ui = control.ui
            if (ui.legacy)
                return !control.enabled ? ui.controlDisabled : control.down || control.checked ? ui.controlDown
                    : control.hovered ? ui.controlHover : ui.control
            if (control.kind === "primary")
                return !control.enabled ? ui.controlDisabled : control.down ? ui.accent2
                    : control.hovered ? Qt.lighter(ui.accent, 1.08) : ui.accent
            if (control.kind === "ghost")
                return control.down || control.checked ? ui.controlDown : control.hovered && control.enabled ? ui.controlHover : "transparent"
            return !control.enabled ? ui.controlDisabled : control.down ? ui.controlDown
                : control.checked ? ui.controlChecked : control.hovered ? ui.controlHover : ui.control
        }
        border.width: control.ui.legacy || control.kind !== "ghost" || control.visualFocus ? 1 : 0
        border.color: {
            const ui = control.ui
            if (ui.legacy)
                return control.visualFocus ? ui.focus : control.checked ? ui.controlBorderChecked : ui.controlBorder
            if (control.visualFocus) return ui.focus
            if (control.kind === "primary") return ui.accent2
            if (control.kind === "danger") return S.alpha(ui.danger, .55)
            return control.checked ? ui.controlBorderChecked : control.hovered ? ui.borderStrong : ui.controlBorder
        }
        Behavior on color { enabled: !control.ui.legacy; ColorAnimation { duration: S.fast } }
        Behavior on border.color { enabled: !control.ui.legacy; ColorAnimation { duration: S.fast } }
    }
}
