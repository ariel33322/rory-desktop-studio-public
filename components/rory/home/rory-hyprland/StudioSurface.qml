import QtQuick
import "StudioStyle.js" as S
import "decor"

// Window card shared by every Studio editor. It stamps the theme on the palette
// (all Studio controls inside follow it), draws the ornamental frame and runs
// the open, close and "ver escritorio" transitions.
Rectangle {
    id: surface
    property string theme: "crimson"
    readonly property string effectiveTheme: S.valid(theme) ? theme : "crimson"
    readonly property var ui: S.tokens(effectiveTheme)
    // Drives the open/close transition. Keep the window mapped while reveal > 0.
    property bool shown: true
    // True while the "ver escritorio" button is held.
    property bool peeking: false
    property bool ornaments: true
    // Name of this window in Rory System Monitor's frame statistics.
    property string probeName: "studio"
    // Component of Studio › Decoraciones whose layers this surface shows.
    property string decorComponent: "studio"
    property real reveal: shown ? 1 : 0
    property real peek: peeking ? 1 : 0
    readonly property bool settled: reveal >= 1

    palette.window: S.background(effectiveTheme)
    color: S.alpha(ui.bg, .985)
    radius: 14
    border.width: 1
    border.color: ui.borderStrong
    opacity: reveal * (1 - .86 * peek)
    transform: [
        Scale {
            origin.x: surface.width / 2
            origin.y: surface.height / 2
            xScale: .97 + .03 * surface.reveal
            yScale: .97 + .03 * surface.reveal
        },
        Translate { y: (1 - surface.reveal) * 8 }
    ]
    Behavior on reveal { NumberAnimation { duration: surface.shown ? S.normal : S.fast; easing.type: surface.shown ? Easing.OutCubic : Easing.InCubic } }
    Behavior on peek { NumberAnimation { duration: S.normal; easing.type: Easing.OutCubic } }
    Behavior on color { ColorAnimation { duration: S.slow } }
    Behavior on border.color { ColorAnimation { duration: S.slow } }

    Rectangle {
        z: -1
        x: 0; y: 6
        width: parent.width; height: parent.height
        radius: parent.radius
        color: surface.ui.shadow
    }
    Rectangle {
        anchors.fill: parent
        anchors.margins: 3
        radius: Math.max(0, parent.radius - 3)
        color: "transparent"
        border.color: S.alpha(surface.ui.accent, .16)
        visible: surface.ornaments
        Behavior on border.color { ColorAnimation { duration: S.slow } }
    }
    DecorHost { anchors.fill: parent; component: surface.decorComponent; placement: "back"; theme: surface.effectiveTheme; open: surface.shown }
    Image {
        visible: surface.ornaments && surface.width > 260
        anchors.horizontalCenter: parent.horizontalCenter
        y: -7
        width: Math.min(150, parent.width * .3)
        height: 16
        source: S.ornament(surface.effectiveTheme, "floral-center")
        sourceSize.width: 300
        fillMode: Image.PreserveAspectFit
        opacity: .85
        enabled: false
    }
    DecorHost { anchors.fill: parent; z: 50; component: surface.decorComponent; placement: "front"; theme: surface.effectiveTheme; open: surface.shown }
    FrameProbe { surface: surface.probeName }
}
