pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Hyprland

Row {
    id: icons
    spacing: 6

    Repeater {
        model: Hyprland.toplevels.values
        delegate: Item {
            id: tile
            required property var modelData
            readonly property var window: modelData.wayland
            readonly property string app: window?.appId || modelData.lastIpcObject?.class || ""
            readonly property string themedIcon: (app ? DesktopEntries.byId(app)?.icon || app : "")
            width: 26
            height: 26

            Image {
                id: graphic
                anchors.fill: parent
                source: tile.themedIcon ? Quickshell.iconPath(tile.themedIcon, true) : ""
                fillMode: Image.PreserveAspectFit
            }
            Text {
                anchors.centerIn: parent
                text: tile.app.slice(0, 1).toUpperCase() || "◇"
                color: "#df9db4"
                visible: graphic.status !== Image.Ready
            }
            MouseArea {
                anchors.fill: parent
                enabled: Boolean(tile.window)
                onClicked: tile.window.activate()
            }
        }
    }
}
