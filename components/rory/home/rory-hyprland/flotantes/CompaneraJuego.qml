pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import "../StudioStyle.js" as S

// Rory compañera de juego: indicador fijo mientras puede ver la partida (un clic la detiene) y globito
// con lo que comenta. Sin animaciones continuas ni foco de teclado; el globito deja pasar los clics.
Scope {
    id: juego
    property string theme: "crimson"
    property var rory: null
    readonly property var ui: S.tokens(S.valid(theme) ? theme : "crimson")
    readonly property var estado: rory ? rory.game : null
    readonly property bool activa: !!estado?.active
    readonly property var pantalla: Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0]
    property string texto: ""

    function decir(t) {
        texto = t
        cierre.interval = Math.min(16000, 4000 + t.length * 65)
        cierre.restart()
    }
    Timer { id: cierre; onTriggered: juego.texto = "" }
    Connections {
        target: juego.rory
        function onGameComment(text) { juego.decir(text) }
        function onGameEnded(why) { juego.decir(why) }
    }

    LazyLoader {
        active: juego.activa
        PanelWindow {
            screen: juego.pantalla
            WlrLayershell.namespace: "rory-juego"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            exclusionMode: ExclusionMode.Ignore
            anchors { top: true; right: true }
            margins { top: 56; right: 14 }
            implicitWidth: ficha.width
            implicitHeight: 30
            color: "transparent"
            Rectangle {
                id: ficha
                width: Math.max(122, fila.implicitWidth + 22); height: 30; radius: 15
                color: S.alpha(juego.ui.bg, .88)
                border.color: zona.containsMouse ? juego.ui.accent : juego.ui.borderStrong
                Row {
                    id: fila
                    anchors.centerIn: parent
                    spacing: 7
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 8; height: 8; radius: 4
                        color: juego.estado?.paused ? juego.ui.disabled : juego.ui.accent
                    }
                    IconoOsd { anchors.verticalCenter: parent.verticalCenter; width: 15; height: 15; tipo: "gata"; tinta: juego.ui.strong }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: zona.containsMouse ? "Detener" : juego.estado?.paused ? "En pausa" : juego.estado?.looking ? "Mirando…" : juego.estado?.live ? "En directo" : "Te ve jugar"
                        color: juego.ui.text
                        font.pixelSize: 12
                    }
                }
                MouseArea {
                    id: zona
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: juego.rory.send("game.stop")
                }
            }
        }
    }

    LazyLoader {
        active: juego.texto !== ""
        PanelWindow {
            screen: juego.pantalla
            WlrLayershell.namespace: "rory-juego-globo"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            exclusionMode: ExclusionMode.Ignore
            anchors { top: true; right: true }
            margins { top: 94; right: 14 }
            implicitWidth: 360
            implicitHeight: globo.height
            color: "transparent"
            mask: Region {}
            Rectangle {
                id: globo
                width: 360; height: Math.max(56, frase.implicitHeight + 26); radius: 16
                color: S.alpha(juego.ui.bg, .94)
                border.color: juego.ui.borderStrong
                IconoOsd { x: 15; y: 15; width: 24; height: 24; tipo: "gata"; tinta: juego.ui.accent }
                Text {
                    id: frase
                    x: 52; anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 68
                    text: juego.texto
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    color: juego.ui.strong
                    font.pixelSize: 14
                }
            }
        }
    }
}
