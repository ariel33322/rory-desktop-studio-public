pragma ComponentBehavior: Bound
import QtQuick
import Quickshell

// Application icon: the desktop entry's themed icon, the stored file as a
// fallback, and a diamond when neither exists (same rules as the original).
Item {
    id: appIcon
    property string preferred: ""
    property string iconName: ""
    property color accent: "#f04b64"
    readonly property string desktopIcon: {
        if (iconName.startsWith("/"))
            return "file://" + iconName.split("/").map(encodeURIComponent).join("/")
        return iconName ? Quickshell.iconPath(iconName, true) : ""
    }

    Image {
        id: preferredImage
        anchors.fill: parent
        source: !themedImage.visible ? appIcon.preferred : ""
        sourceSize: Qt.size(Math.ceil(appIcon.width * 2), Math.ceil(appIcon.height * 2))
        fillMode: Image.PreserveAspectFit
        asynchronous: true
        visible: status === Image.Ready
    }
    Image {
        id: themedImage
        anchors.fill: parent
        source: appIcon.desktopIcon
        sourceSize: Qt.size(Math.ceil(appIcon.width * 2), Math.ceil(appIcon.height * 2))
        fillMode: Image.PreserveAspectFit
        asynchronous: true
        visible: status === Image.Ready
    }
    Text {
        anchors.centerIn: parent
        text: "◇"
        color: appIcon.accent
        font.pixelSize: Math.round(appIcon.height * 0.54)
        font.bold: true
        visible: !preferredImage.visible && !themedImage.visible
    }
}
