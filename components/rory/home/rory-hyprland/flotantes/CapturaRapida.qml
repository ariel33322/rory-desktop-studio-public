pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import "../StudioStyle.js" as S

// Miniatura flotante tras una captura o grabación: permite abrir, borrar o mandar directo a Rory.
// No roba foco de teclado y se retira sola tras unos segundos (se pausa al pasar el cursor).
Scope {
    id: cap
    property string theme: "crimson"
    property var rory: null
    property bool silenciado: false
    readonly property var ui: S.tokens(S.valid(theme) ? theme : "crimson")
    property var dato: null
    property bool visto: false
    property bool preparando: false
    readonly property string script: Quickshell.shellPath("scripts/capturas-vigia.py")
    signal aviso(string titulo, string texto)

    function mostrar(ev) {
        if (!ev || !ev.path) return
        if (silenciado) return
        dato = ev
        preparando = false
        visto = true
        cierre.restart()
    }
    function cerrar() {
        visto = false
        cierre.stop()
    }
    function abrir() {
        if (!dato?.path) return
        const ruta = dato.path
        cerrar()
        Quickshell.execDetached(["xdg-open", ruta])
    }
    function borrar() {
        if (!dato?.path) return
        const ruta = dato.path
        cerrar()
        borraProc.command = ["python3", script, "delete", ruta]
        borraProc.running = true
    }
    function mandarARory() {
        if (!dato?.path || preparando) return
        if (!rory || !rory.available) {
            aviso("Rory no está disponible", "Su asistente está apagado")
            return
        }
        preparando = true
        cierre.stop()
        preparaProc.command = ["python3", script, "prepare", dato.path]
        preparaProc.running = true
    }

    Timer {
        id: cierre
        interval: 9000
        onTriggered: cap.visto = false
    }

    Process {
        id: vigia
        command: ["python3", cap.script, "watch"]
        running: true
        stdout: SplitParser {
            onRead: line => {
                try { cap.mostrar(JSON.parse(line)) } catch (e) {}
            }
        }
    }

    Process {
        id: preparaProc
        stdout: StdioCollector { id: prepOut }
        stderr: StdioCollector { id: prepErr }
        onExited: code => {
            cap.preparando = false
            const ruta = prepOut.text.trim()
            if (code === 0 && ruta && cap.rory && cap.rory.available) {
                cap.cerrar()
                cap.rory.openChat(0, [ruta])
            } else {
                cap.aviso("No se pudo mandar a Rory", prepErr.text.trim() || "Inténtalo de nuevo")
                cierre.restart()
            }
        }
    }

    Process {
        id: borraProc
        stderr: StdioCollector { id: borraErr }
        onExited: code => {
            if (code === 0) cap.aviso("Captura eliminada", "Movida a la papelera")
            else cap.aviso("No se pudo borrar", borraErr.text.trim() || "Error al eliminar")
        }
    }

    LazyLoader {
        active: cap.visto || !!cap.dato
        PanelWindow {
            id: ventana
            screen: Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0]
            WlrLayershell.namespace: "rory-captura"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            exclusionMode: ExclusionMode.Ignore
            anchors { bottom: true; right: true }
            margins { bottom: 24; right: 20 }
            implicitWidth: 348
            implicitHeight: 248
            color: "transparent"

            Rectangle {
                id: tarjeta
                property real ver: 0
                Component.onCompleted: ver = Qt.binding(() => cap.visto ? 1 : 0)
                Behavior on ver { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                onVerChanged: if (ver === 0 && !cap.visto) Qt.callLater(() => { if (!cap.visto) cap.dato = null })
                anchors.fill: parent
                radius: 18
                opacity: ver
                transform: Translate { x: (1 - tarjeta.ver) * 18 }
                color: S.alpha(cap.ui.bg, .96)
                border.color: cap.ui.borderStrong

                HoverHandler {
                    onHoveredChanged: {
                        if (hovered) cierre.stop()
                        else if (cap.visto && !cap.preparando) cierre.restart()
                    }
                }

                // Vista previa
                Rectangle {
                    id: previa
                    x: 12; y: 12; width: parent.width - 24; height: 148
                    radius: 12
                    color: cap.ui.surface
                    border.color: cap.ui.border
                    clip: true

                    Image {
                        anchors.fill: parent
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        cache: false
                        sourceSize: Qt.size(648, 296)
                        source: cap.dato?.thumb ? ("file://" + cap.dato.thumb) : ""
                    }

                    // Etiqueta de tipo/duración
                    Rectangle {
                        anchors { left: parent.left; bottom: parent.bottom; margins: 8 }
                        width: badgeRow.implicitWidth + 14; height: 24; radius: 8
                        color: "#cc10090d"
                        Row {
                            id: badgeRow
                            anchors.centerIn: parent
                            spacing: 6
                            IconoOsd {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 13; height: 13
                                tipo: cap.dato?.kind === "video" ? "video" : "imagen"
                                tinta: cap.ui.accent
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: cap.dato?.detail ?? ""
                                textFormat: Text.PlainText
                                color: "#fff1f4"
                                font.pixelSize: 11
                            }
                        }
                    }

                    // Botón cerrar
                    Rectangle {
                        anchors { top: parent.top; right: parent.right; margins: 8 }
                        width: 26; height: 26; radius: 13
                        color: cerrarArea.containsMouse ? cap.ui.accent : "#b810090d"
                        Text { anchors.centerIn: parent; text: "✕"; color: "white"; font.pixelSize: 12 }
                        MouseArea {
                            id: cerrarArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: cap.cerrar()
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        z: -1
                        cursorShape: Qt.PointingHandCursor
                        onClicked: cap.abrir()
                    }
                }

                Text {
                    x: 14; y: 168; width: parent.width - 28
                    text: cap.dato?.name ?? ""
                    textFormat: Text.PlainText
                    elide: Text.ElideMiddle
                    color: cap.ui.muted
                    font.pixelSize: 12
                }

                // Botones de acción
                Row {
                    x: 12; y: 194; width: parent.width - 24; height: 40
                    spacing: 8

                    // Mandar a Rory (acción principal)
                    Rectangle {
                        width: parent.width - 96 - 16; height: 40; radius: 11
                        color: cap.preparando ? cap.ui.raised : roryArea.containsMouse ? cap.ui.accent : S.alpha(cap.ui.accent, .86)
                        Row {
                            anchors.centerIn: parent
                            spacing: 7
                            IconoOsd { anchors.verticalCenter: parent.verticalCenter; width: 16; height: 16; tipo: "gata"; tinta: "white" }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: cap.preparando ? "Preparando…" : "Mandar a Rory"
                                color: "white"
                                font { pixelSize: 13; bold: true }
                            }
                        }
                        MouseArea {
                            id: roryArea
                            anchors.fill: parent
                            hoverEnabled: true
                            enabled: !cap.preparando
                            cursorShape: Qt.PointingHandCursor
                            onClicked: cap.mandarARory()
                        }
                    }

                    // Abrir
                    Rectangle {
                        width: 48; height: 40; radius: 11
                        color: abrirArea.containsMouse ? cap.ui.hover : cap.ui.raised
                        border.color: cap.ui.border
                        IconoOsd { anchors.centerIn: parent; width: 17; height: 17; tipo: "abrir"; tinta: cap.ui.strong }
                        ToolTip.visible: abrirArea.containsMouse
                        ToolTip.text: "Abrir"
                        MouseArea {
                            id: abrirArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: cap.abrir()
                        }
                    }

                    // Borrar
                    Rectangle {
                        width: 48; height: 40; radius: 11
                        color: borrarArea.containsMouse ? "#9e2438" : cap.ui.raised
                        border.color: cap.ui.border
                        IconoOsd { anchors.centerIn: parent; width: 17; height: 17; tipo: "basura"; tinta: borrarArea.containsMouse ? "white" : cap.ui.muted }
                        ToolTip.visible: borrarArea.containsMouse
                        ToolTip.text: "Mover a la papelera"
                        MouseArea {
                            id: borrarArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: cap.borrar()
                        }
                    }
                }
            }
        }
    }
}
