pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "RoryAssistantLook.js" as Look

// Avisos de Rory cuando escribe por iniciativa propia: emergente discreto (capa overlay, SIN foco de teclado; nunca
// abre el chat) y sonido opcional con pw-play, independiente de la voz del asistente.
// No interrumpe con: «No molestar» de la barra, el no molestar o la pantalla completa que informa el asistente, una
// ventana a pantalla completa en Hyprland, o si el usuario ya está viendo ese chat (el asistente lo indica con popup=false).
Scope {
    id: notifier
    required property var link
    required property var options
    property bool barQuiet: false            // «No molestar» de las notificaciones de RoryBar
    property var current: null
    property string soundFile: "/usr/share/sounds/freedesktop/stereo/message-new-instant.oga"
    property var shown: ({})                 // ids ya avisados: nunca dos veces el mismo mensaje
    property int popups: 0                   // contador (diagnóstico y pruebas)
    property var pending: null
    property string playFile: soundFile          // tono del aviso actual (lo indica Rory Assistant)
    property real playVolume: 0.55
    property int sounds: 0                       // reproducciones (diagnóstico y pruebas)
    // Rory Assistant indica en cada aviso si suena, con qué tono y a qué volumen (item.sound; null = sin sonido).
    // Con un asistente antiguo (sin item.sound) se usa el ajuste «Sonido» de Studio y el tono del sistema.
    function wantsSound(item) {
        return item && item.sound !== undefined ? !!item.sound : (options?.sound ?? false)
    }
    readonly property bool popupOpen: popupLoader.active   // diagnóstico y pruebas

    function allowed() {
        return !barQuiet && (link?.info?.quiet?.length ?? 0) === 0
    }
    Connections {
        target: notifier.link
        function onNotice(item, popup) {
            if (!popup || !notifier.allowed() || !item || notifier.shown[item.id]) return
            const next = Object.assign({}, notifier.shown)
            next[item.id] = true
            notifier.shown = next
            if (!(notifier.options?.popups ?? true) && !notifier.wantsSound(item)) return
            notifier.pending = item
            fullscreenCheck.running = true    // comprobación puntual (solo al llegar un aviso)
        }
    }
    Connections {                            // leído en otra parte (chat, centro, otro aviso): se retira al instante
        target: notifier.link
        function onInfoChanged() {
            const cur = notifier.current
            if (!cur || !popupLoader.active) return
            const h = (notifier.link.info?.history ?? []).find(x => x.id === cur.id)
            if (!h || h.read) { popupLoader.active = false; hideTimer.stop() }
        }
    }
    Process {
        id: fullscreenCheck
        command: ["hyprctl", "activewindow", "-j"]
        stdout: StdioCollector { id: active }
        onExited: code => {
            let full = false
            try { full = (JSON.parse(active.text).fullscreen ?? 0) > 0 } catch (error) { full = false }
            const item = notifier.pending
            notifier.pending = null
            if (!item || full || !notifier.allowed()) return
            const h = (notifier.link?.info?.history ?? []).find(x => x.id === item.id)
            if (h && h.read) return             // ya leído mientras se comprobaba la pantalla completa
            if (notifier.options?.popups ?? true) {
                notifier.current = item
                notifier.popups += 1
                popupLoader.active = true
                hideTimer.restart()
            }
            if (notifier.wantsSound(item) && !sound.running) {   // nunca dos reproducciones a la vez
                notifier.playFile = item.sound?.file || notifier.soundFile
                notifier.playVolume = item.sound?.volume ?? 0.55
                notifier.sounds += 1
                sound.running = true
            }
        }
    }
    Process {
        id: sound
        command: ["pw-play", "--volume", notifier.playVolume.toFixed(2), notifier.playFile]
    }
    Timer {
        id: hideTimer
        interval: Math.max(2, Math.min(30, notifier.options?.popupSeconds ?? 6)) * 1000
        onTriggered: popupLoader.active = false
    }

    LazyLoader {
        id: popupLoader
        active: false
        PanelWindow {
            id: popup
            WlrLayershell.namespace: "rory-assistant-notice"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            exclusionMode: ExclusionMode.Ignore
            anchors { top: true; right: true }
            margins { top: 44; right: 14 }
            implicitWidth: 340
            implicitHeight: card.implicitHeight
            color: "transparent"
            readonly property var item: notifier.current
            readonly property var emo: notifier.link?.info?.emotion ?? null
            readonly property bool showEmotion: notifier.options?.showEmotion ?? true
            readonly property color tint: emo && showEmotion ? Look.look(emo.state).color : "#a3122f"
            Rectangle {
                id: card
                width: parent.width
                implicitHeight: col.implicitHeight + 20
                radius: 12
                color: Qt.rgba(20 / 255, 10 / 255, 15 / 255, 0.96)
                border.color: Qt.rgba(popup.tint.r, popup.tint.g, popup.tint.b, 0.7)
                opacity: 0
                Component.onCompleted: opacity = 1
                Behavior on opacity { NumberAnimation { duration: 180 } }
                RowLayout {
                    id: col
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 10
                    RoryAssistantEmblem {
                        Layout.preferredWidth: 30; Layout.preferredHeight: 30
                        Layout.alignment: Qt.AlignTop
                        emotion: popup.emo && popup.showEmotion ? popup.emo.state : ""
                        intensity: popup.emo ? popup.emo.intensity : 0
                        animate: notifier.options?.animate ?? true
                        gain: notifier.options?.animIntensity ?? 1
                        speed: notifier.options?.animSpeed ?? 1
                        portrait: notifier.link?.info?.portrait ?? ""
                        cueEvery: 600000
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        Label {
                            Layout.fillWidth: true
                            text: (notifier.link?.info?.name || "Rory").toUpperCase()
                                + (popup.emo && popup.showEmotion ? "  ·  " + Look.look(popup.emo.state).icon + " " + popup.emo.label : "")
                            color: popup.tint
                            font.bold: true; font.pixelSize: 11; font.letterSpacing: 1.5
                            elide: Text.ElideRight
                        }
                        Label {
                            Layout.fillWidth: true
                            text: popup.item ? ((notifier.options?.showContent ?? true) ? popup.item.text : "Rory te escribió un mensaje.") : ""
                            color: "#ffe9ee"
                            wrapMode: Text.Wrap
                            maximumLineCount: 3
                            elide: Text.ElideRight
                            textFormat: Text.PlainText
                        }
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    onClicked: mouse => {
                        if (mouse.button === Qt.LeftButton && popup.item) notifier.link.openNotice(popup.item.id)
                        popupLoader.active = false
                    }
                }
            }
        }
    }
}
