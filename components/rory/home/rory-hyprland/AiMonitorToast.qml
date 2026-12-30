pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland

PanelWindow {
    id: popup
    required property var service
    property var alert: null
    readonly property var cfg: service.config
    readonly property color accent: service.paletteAI[alert ? cfg[alert.kind+"Color"] || 0 : 0]
    anchors { top:true; right:true }
    margins { top:54; right:22 }
    implicitWidth: 338
    implicitHeight: 80
    color:"transparent"
    WlrLayershell.namespace:"rory-ai-alert"
    objectName:"aiMonitorToast"
    WlrLayershell.layer:WlrLayer.Overlay
    WlrLayershell.keyboardFocus:WlrKeyboardFocus.None
    visible: !!alert && service.active   // el lector solo emite los avisos que el usuario activó
    function advance() {
        if (alert || !service.active || !service.alerts.length) return
        alert=service.alerts[0]
        service.alerts=service.alerts.slice(1)
        const tone=["","message","complete","bell"][cfg[alert.kind+"Tone"]]
        if (tone) Quickshell.execDetached(["/usr/bin/pw-play","/usr/share/sounds/freedesktop/stereo/"+tone+".oga"])
        hide.interval=1000*cfg[alert.kind+"Seconds"]
        hide.restart()
    }
    Connections {
        target:popup.service
        function onAlertsChanged(){ Qt.callLater(popup.advance) }
        function onActiveChanged(){ if (!popup.service.active) popup.alert=null }
    }
    Timer { id:hide; onTriggered:{ popup.alert=null; popup.advance() } }
    Rectangle {
        anchors.fill:parent; radius:15; color:"#fb161321"; border.color:popup.accent
        Column {
            x:18; anchors.verticalCenter:parent.verticalCenter; spacing:6
            Text { color:popup.accent; text:popup.alert ? popup.alert.title : ""; font.bold:true; font.pixelSize:14 }
            Text { color:"#fff5fb"; textFormat:Text.PlainText; text:popup.alert ? popup.alert.detail : ""; font.pixelSize:12; width:296; elide:Text.ElideRight }
        }
        MouseArea { anchors.fill:parent; onClicked:{ popup.service.openRequested(); hide.stop(); popup.alert=null; popup.advance() } }
    }
}
