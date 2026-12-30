pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

// Avisos de Rory AI Gateway (Claude Code, Codex): emergente en capa overlay, SIN foco de teclado, y sonido con pw-play.
// Con No molestar o una ventana a pantalla completa no aparece ni suena: el aviso queda en la campana.
// La ventana solo existe mientras hay un aviso a la vista.
Scope {
    id: toast
    required property var source                 // RoryNotificationSource
    property bool quiet: false
    property bool lower: false                   // deja sitio a la emergente de Rory Assistant
    readonly property string app: "Rory AI Gateway"
    property var queue: []
    property var current: null
    property int popups: 0                       // contadores (diagnóstico y pruebas)
    property int sounds: 0
    readonly property var tints: ({"rory.fin": "#66d8c0", "rory.error": "#ee5d6c", "rory.permiso": "#f6bb68"})

    function next() {
        if (current || check.running || !queue.length) return
        check.running = true                     // comprobación puntual, solo al llegar un aviso
    }
    function close() { hide.stop(); current = null; next() }
    function present() {
        const item = queue[0]
        queue = queue.slice(1)
        if (!item || quiet) return next()
        current = item
        popups += 1
        hide.interval = item.seconds * 1000
        hide.restart()
        if (item.sound && !player.running) {     // nunca dos sonidos a la vez
            player.command = ["pw-play", "--media-role=Notification", "--volume=" + item.volume, item.sound]
            sounds += 1
            player.running = true
        }
    }
    onQuietChanged: if (quiet) { queue = []; if (current) close() }
    Connections {
        target: toast.source
        function onArrived(note) {
            if (note.appName !== toast.app || toast.quiet) return
            const h = note.hints
            toast.queue = [...toast.queue, {id: note.id, title: note.summary, body: note.body, kind: h["category"] ?? "",
                seconds: Math.max(3, Math.min(120, Number(h["x-rory-segundos"] ?? 8))), sound: h["sound-file"] ?? "",
                volume: Math.max(0, Math.min(1, Number(h["x-rory-volumen"] ?? .5)))}]
            toast.next()
        }
        function onNotificationsChanged() {      // contestado o descartado: se retira al instante
            const alive = toast.source.notifications.map(n => n.id)
            if (toast.queue.some(q => !alive.includes(q.id))) toast.queue = toast.queue.filter(q => alive.includes(q.id))
            if (toast.current && !alive.includes(toast.current.id)) toast.close()
        }
    }
    Process {
        id: check
        command: ["hyprctl", "activewindow", "-j"]
        stdout: StdioCollector { id: active }
        onExited: {
            let full = false
            try { full = (JSON.parse(active.text).fullscreen ?? 0) >= 2 } catch (error) { full = false }   // 1 es solo maximizada
            if (full) toast.queue = []
            else toast.present()
        }
    }
    Process { id: player }
    Timer { id: hide; onTriggered: toast.close() }

    LazyLoader {
        active: !!toast.current
        PanelWindow {
            id: popup
            WlrLayershell.namespace: "rory-agent-notice"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            exclusionMode: ExclusionMode.Ignore
            anchors { top: true; right: true }
            margins { top: toast.lower ? 160 : 54; right: 14 }
            implicitWidth: 350
            implicitHeight: body.implicitHeight + 24
            color: "transparent"
            readonly property color tint: toast.tints[toast.current?.kind] ?? "#a69bff"
            Rectangle {
                anchors.fill: parent
                radius: 14
                color: "#f5161321"
                border.color: popup.tint
                Rectangle { x: 10; y: 14; width: 4; height: parent.height - 28; radius: 2; color: popup.tint }
                ColumnLayout {
                    id: body
                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 26; rightMargin: 14 }
                    spacing: 4
                    Label {
                        Layout.fillWidth: true
                        text: toast.current?.title ?? ""
                        textFormat: Text.PlainText
                        color: popup.tint
                        font { bold: true; pixelSize: 14 }
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }
                    Label {
                        Layout.fillWidth: true
                        text: toast.current?.body ?? ""
                        textFormat: Text.PlainText
                        color: "#fff5fb"
                        font.pixelSize: 12
                        wrapMode: Text.Wrap
                        maximumLineCount: 3
                        elide: Text.ElideRight
                    }
                }
                MouseArea {                      // clic: descartar también de la campana; clic derecho: solo ocultar
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: mouse => {
                        const note = mouse.button === Qt.LeftButton ? toast.source.notifications.find(n => n.id === toast.current?.id) : null
                        if (note) note.dismiss()
                        else toast.close()
                    }
                }
            }
        }
    }
}
