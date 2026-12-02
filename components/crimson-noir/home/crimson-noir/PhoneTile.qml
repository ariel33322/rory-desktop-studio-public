pragma ComponentBehavior: Bound
import QtQuick
import Quickshell

// One app or folder icon of the phone: tile, icon, label and its small, one-shot
// animations (appearance, hover and launch). Nothing here loops.
Item {
    id: tile
    required property var host
    property string appId: ""
    property string label: ""
    property string iconFile: ""
    property string iconName: ""
    property var folderApps: []
    readonly property bool folder: folderApps && folderApps.length > 0
    property real tileSize: host.cfg.tileSize
    property real iconSize: host.cfg.iconSize
    property bool bare: host.cfg.tileShape === "none"
    property bool showLabel: host.cfg.showLabels
    property int labelLines: 1
    property real labelSize: host.cfg.labelSize
    property bool hovered: false
    property bool favorite: false
    property bool highlighted: false
    property bool mergeTarget: false
    property string group: "home"
    property int appearIndex: 0
    property string launchKey: ""
    property real appear: 1
    property real burst: 0
    property real hoverT: hovered ? 1 : 0
    readonly property var cfg: host.cfg
    readonly property var pal: host.pal
    readonly property string effect: cfg.animate ? cfg.iconEffect : "none"
    readonly property bool launching: launchKey !== "" && host.launchKey === launchKey
    Behavior on hoverT { NumberAnimation { duration: tile.host.d(tile.cfg.hoverMs); easing.type: Easing.OutCubic } }

    implicitWidth: tileSize + 18
    implicitHeight: tileSize + (showLabel ? labelSize + 32 : 12)

    function radiusFor(size) {
        switch (cfg.tileShape) {
        case "circle": return size / 2
        case "squircle": return size * .34
        case "square": return Math.min(4, cfg.tileRadius)
        default: return cfg.tileRadius * size / 50
        }
    }

    Connections {
        target: tile.host
        function onIconsHide(group) {
            if (group !== tile.group || tile.effect === "none") return
            appearAnimation.stop()
            tile.appear = 0
        }
        function onIconsPlay(group) {
            if (group !== tile.group) return
            if (tile.effect === "none") { appearAnimation.stop(); tile.appear = 1; return }
            appearAnimation.restart()
        }
    }
    SequentialAnimation {
        id: appearAnimation
        PropertyAction { target: tile; property: "appear"; value: 0 }
        PauseAnimation { duration: tile.host.d(Math.min(16, tile.appearIndex) * tile.cfg.iconStagger) }
        NumberAnimation {
            target: tile; property: "appear"; to: 1
            duration: tile.host.d(tile.cfg.iconMs)
            easing.type: tile.effect === "pop" ? Easing.OutBack : Easing.OutCubic
        }
    }
    onLaunchingChanged: {
        if (!launching || !cfg.animate || cfg.launchEffect === "none") return
        if (cfg.launchEffect === "zoom") zoomAnimation.restart()
        else pulseAnimation.restart()
    }
    SequentialAnimation {
        id: pulseAnimation
        NumberAnimation { target: tile; property: "burst"; from: 0; to: 1; duration: tile.host.d(tile.cfg.launchMs * .45); easing.type: Easing.OutCubic }
        NumberAnimation { target: tile; property: "burst"; to: 0; duration: tile.host.d(tile.cfg.launchMs * .55); easing.type: Easing.InOutSine }
    }
    NumberAnimation { id: zoomAnimation; target: tile; property: "burst"; from: 0; to: 1; duration: tile.host.d(tile.cfg.launchMs); easing.type: Easing.OutCubic }

    Item {
        id: content
        anchors.fill: parent
        opacity: (tile.effect === "none" ? 1 : tile.appear) * (tile.cfg.launchEffect === "zoom" ? 1 - tile.burst : 1)
        transform: Translate {
            y: (tile.effect === "rise" || tile.effect === "cascade" ? (1 - tile.appear) * 18 : 0)
               - (tile.cfg.hoverEffect === "lift" ? tile.hoverT * 4 : 0)
        }

        Item {
            id: visual
            anchors.horizontalCenter: parent.horizontalCenter
            width: tile.tileSize
            height: tile.tileSize
            scale: (tile.effect === "pop" ? .4 + .6 * tile.appear : 1)
                   * (tile.cfg.hoverEffect === "grow" ? 1 + (tile.cfg.hoverScale - 1) * tile.hoverT
                      : tile.cfg.hoverEffect === "lift" ? 1 + (tile.cfg.hoverScale - 1) * .4 * tile.hoverT : 1)
                   * (1 + (tile.cfg.launchEffect === "zoom" ? .9 : .22) * tile.burst)
                   * (tile.mergeTarget ? 1.12 : 1)

            // Soft halo for the "glow" hover effect and folder drop targets.
            Rectangle {
                anchors.centerIn: parent
                width: parent.width + 10
                height: parent.height + 10
                radius: tile.radiusFor(width)
                color: "transparent"
                border.width: 2
                border.color: tile.pal.accent
                opacity: tile.mergeTarget ? .95 : tile.cfg.hoverEffect === "glow" ? tile.hoverT * .75 : 0
                visible: opacity > 0
            }
            Rectangle {
                id: background
                anchors.fill: parent
                radius: tile.radiusFor(width)
                visible: !tile.bare || tile.folder
                color: tile.folder ? tile.pal.folder : tile.pal.tile
                border.width: tile.highlighted ? 2 : 1
                border.color: tile.highlighted || (tile.cfg.hoverEffect === "glow" && tile.hovered) ? tile.pal.accent : tile.pal.tileBorder
            }

            PhoneIcon {
                anchors.centerIn: parent
                visible: !tile.folder
                width: tile.iconSize
                height: tile.iconSize
                accent: tile.pal.accent
                preferred: tile.iconFile
                iconName: tile.iconName || (tile.host.entryFor(tile.appId)?.icon ?? tile.appId)
            }

            // Folder: up to four miniature icons.
            Grid {
                id: miniGrid
                anchors.centerIn: parent
                visible: tile.folder
                columns: 2
                spacing: Math.max(2, tile.tileSize * .06)
                readonly property real mini: (tile.tileSize * .72 - spacing) / 2
                Repeater {
                    model: tile.folder ? tile.folderApps.slice(0, 4) : []
                    delegate: PhoneIcon {
                        required property var modelData
                        width: miniGrid.mini
                        height: miniGrid.mini
                        accent: tile.pal.accent
                        preferred: modelData.iconFile
                        iconName: tile.host.entryFor(modelData.appId)?.icon ?? modelData.appId
                    }
                }
            }

            Text {
                visible: tile.favorite
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: -3
                text: "★"
                color: tile.pal.accent
                font.pixelSize: Math.max(9, tile.tileSize * .22)
                style: Text.Outline
                styleColor: "#aa000000"
            }
        }

        Text {
            visible: tile.showLabel
            anchors.top: parent.top
            anchors.topMargin: tile.tileSize + 5
            anchors.horizontalCenter: parent.horizontalCenter
            width: parent.width - (tile.labelLines > 1 ? 11 : 0)
            text: tile.label
            color: tile.pal.label
            font.pixelSize: tile.labelSize
            horizontalAlignment: Text.AlignHCenter
            wrapMode: tile.labelLines > 1 ? Text.Wrap : Text.NoWrap
            maximumLineCount: tile.labelLines
            elide: Text.ElideRight
        }
    }
}
