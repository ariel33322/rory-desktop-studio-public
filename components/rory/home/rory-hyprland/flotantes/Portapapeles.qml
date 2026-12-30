pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import "../StudioStyle.js" as S
import "Escritorio.js" as E

// Historial del portapapeles (Super+V): texto e imágenes de esta sesión en $XDG_RUNTIME_DIR.
// Permite buscar, volver a copiar, borrar o mandar directo al chat de Rory.
Scope {
    id: clip
    property string theme: "crimson"
    property var rory: null
    readonly property var ui: S.tokens(S.valid(theme) ? theme : "crimson")
    property bool abierto: false
    property string consulta: ""
    property var elementos: []
    property int indice: 0
    readonly property string script: Quickshell.shellPath("scripts/portapapeles.py")
    readonly property string rutaIndice: (Quickshell.env("XDG_RUNTIME_DIR") || "") + "/rory-portapapeles/index.json"
    readonly property var visibles: {
        const q = E.llano(consulta)
        if (!q) return elementos
        return elementos.filter(it => {
            const base = it.kind === "image" ? (it.label || "imagen") : (it.text || it.preview || "")
            return E.llano(base).includes(q)
        })
    }
    onVisiblesChanged: indice = Math.max(0, Math.min(indice, visibles.length - 1))
    signal aviso(string titulo, string texto)

    function abrir() {
        consulta = ""
        indice = 0
        archivo.reload()
        abierto = true
    }
    function cerrar() { abierto = false }
    function alternar() { if (abierto) cerrar(); else abrir() }

    function tiempoRelativo(ts) {
        const s = Math.max(0, Math.floor(Date.now() / 1000) - (ts || 0))
        if (s < 45) return "ahora"
        if (s < 3600) return "hace " + Math.floor(s / 60) + " min"
        if (s < 86400) return "hace " + Math.floor(s / 3600) + " h"
        return "hace " + Math.floor(s / 86400) + " d"
    }

    function copiar(it) {
        if (!it) return
        cerrar()
        Quickshell.execDetached(["python3", script, "copy", it.id])
        aviso("Portapapeles", it.kind === "image" ? "Imagen lista para pegar" : "Texto copiado")
    }
    function borrar(it) {
        if (!it) return
        Quickshell.execDetached(["python3", script, "delete", it.id])
    }
    function vaciar() {
        Quickshell.execDetached(["python3", script, "clear"])
        aviso("Portapapeles", "Historial vaciado")
    }
    function mandarARory(it) {
        if (!it) return
        cerrar()
        if (!rory || !rory.available) { aviso("Rory no está disponible", "Su asistente está apagado"); return }
        if (it.kind === "image" && it.path) {
            rory.openChat(0, [it.path])
        } else if (it.text) {
            rory.ask(it.text.slice(0, 4000), err => aviso("Rory no pudo responder", err))
        }
    }

    Process {
        id: vigia
        command: ["python3", clip.script, "watch"]
        running: true
        stdout: SplitParser { onRead: () => archivo.reload() }
    }

    FileView {
        id: archivo
        path: clip.rutaIndice
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                const parsed = JSON.parse(text())
                clip.elementos = Array.isArray(parsed) ? parsed : []
            } catch (e) { clip.elementos = [] }
        }
        onLoadFailed: clip.elementos = []
    }

    GlobalShortcut { appid: "rory"; name: "portapapeles"; description: "Historial del portapapeles"; onPressed: clip.alternar() }

    LazyLoader {
        active: clip.abierto
        PanelWindow {
            id: capa
            screen: Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0]
            WlrLayershell.namespace: "rory-portapapeles"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
            exclusionMode: ExclusionMode.Ignore
            anchors { top: true; bottom: true; left: true; right: true }
            color: "#59000000"
            MouseArea { anchors.fill: parent; onClicked: clip.cerrar() }

            Rectangle {
                id: marco
                anchors.horizontalCenter: parent.horizontalCenter
                y: Math.round(parent.height * .14)
                width: Math.min(640, capa.width - 40)
                height: 68 + (clip.visibles.length ? lista.height + 14 : 96) + 34
                radius: 20
                color: S.alpha(clip.ui.bg, .97)
                border.color: clip.ui.borderStrong
                MouseArea { anchors.fill: parent }

                IconoOsd { x: 22; y: 23; width: 22; height: 22; tipo: "portapapeles"; tinta: clip.ui.accent }
                TextField {
                    id: campo
                    x: 54; y: 10; width: parent.width - 154; height: 48
                    focus: true
                    background: null
                    color: clip.ui.strong
                    placeholderText: "Buscar en el portapapeles"
                    placeholderTextColor: clip.ui.faint
                    selectionColor: clip.ui.selection
                    font.pixelSize: 18
                    maximumLength: 200
                    Component.onCompleted: forceActiveFocus()
                    onTextChanged: { clip.indice = 0; clip.consulta = text }
                    Keys.onPressed: event => {
                        const k = event.key, n = clip.visibles.length
                        if (k === Qt.Key_Escape) clip.cerrar()
                        else if (k === Qt.Key_Down || k === Qt.Key_Tab) { if (n) clip.indice = (clip.indice + 1) % n }
                        else if (k === Qt.Key_Up || k === Qt.Key_Backtab) { if (n) clip.indice = (clip.indice + n - 1) % n }
                        else if (k === Qt.Key_Return || k === Qt.Key_Enter) { if (n) clip.copiar(clip.visibles[clip.indice]) }
                        else if (k === Qt.Key_Delete && (event.modifiers & Qt.ShiftModifier || campo.text === "")) { if (n) clip.borrar(clip.visibles[clip.indice]) }
                        else return
                        event.accepted = true
                    }
                }
                Rectangle {
                    visible: clip.elementos.length > 0
                    anchors { right: parent.right; rightMargin: 16; verticalCenter: campo.verticalCenter }
                    width: vaciarTxt.implicitWidth + 20; height: 32; radius: 10
                    color: vaciarArea.containsMouse ? clip.ui.hover : clip.ui.raised
                    border.color: clip.ui.border
                    Text { id: vaciarTxt; anchors.centerIn: parent; text: "Vaciar"; color: clip.ui.muted; font.pixelSize: 12 }
                    MouseArea { id: vaciarArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: clip.vaciar() }
                }

                Rectangle { x: 16; y: 66; width: parent.width - 32; height: 1; color: clip.ui.border }

                Text {
                    visible: clip.visibles.length === 0
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: 104
                    text: clip.elementos.length === 0 ? "El portapapeles de esta sesión está vacío" : "Sin coincidencias"
                    color: clip.ui.muted
                    font.pixelSize: 14
                }

                ListView {
                    id: lista
                    visible: clip.visibles.length > 0
                    x: 10; y: 74; width: parent.width - 20
                    height: Math.min(contentHeight, 7 * 68, capa.height * .62)
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    model: clip.visibles
                    currentIndex: clip.indice
                    onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)
                    delegate: Rectangle {
                        id: fila
                        required property int index
                        required property var modelData
                        readonly property bool actual: index === clip.indice
                        readonly property bool esImagen: modelData.kind === "image"
                        width: ListView.view.width; height: 68; radius: 12
                        color: actual ? clip.ui.selected : raton.containsMouse ? clip.ui.hover : "transparent"

                        MouseArea {
                            id: raton
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: clip.copiar(fila.modelData)
                        }

                        // Miniatura para imagen o icono para texto
                        Rectangle {
                            id: thumbBox
                            x: 10; anchors.verticalCenter: parent.verticalCenter
                            width: fila.esImagen ? 76 : 36; height: fila.esImagen ? 52 : 36
                            radius: 8
                            color: clip.ui.surface
                            border.color: clip.ui.border
                            clip: true
                            Image {
                                anchors.fill: parent
                                visible: fila.esImagen
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                sourceSize: Qt.size(152, 104)
                                source: fila.esImagen && fila.modelData.path ? ("file://" + fila.modelData.path) : ""
                            }
                            IconoOsd {
                                anchors.centerIn: parent
                                visible: !fila.esImagen
                                width: 18; height: 18
                                tipo: "copiar"
                                tinta: fila.actual ? clip.ui.strong : clip.ui.accent
                            }
                        }

                        Column {
                            x: thumbBox.x + thumbBox.width + 12
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - x - acciones.width - 18
                            spacing: 3
                            Text {
                                width: parent.width
                                text: fila.esImagen ? (fila.modelData.label || "Imagen") : (fila.modelData.preview || "")
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                maximumLineCount: 2
                                wrapMode: Text.Wrap
                                color: fila.actual ? clip.ui.strong : clip.ui.text
                                font.pixelSize: 13
                            }
                            Text {
                                width: parent.width
                                text: (fila.esImagen ? "Imagen · " : (fila.modelData.lines > 1 ? fila.modelData.lines + " líneas · " : "") + (fila.modelData.chars || 0) + " car. · ") + clip.tiempoRelativo(fila.modelData.time)
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                color: clip.ui.faint
                                font.pixelSize: 11
                            }
                        }

                        Row {
                            id: acciones
                            anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                            spacing: 6
                            Rectangle {
                                width: 32; height: 32; radius: 9
                                color: roryBtn.containsMouse ? clip.ui.accent : clip.ui.raised
                                border.color: clip.ui.border
                                IconoOsd { anchors.centerIn: parent; width: 16; height: 16; tipo: "gata"; tinta: roryBtn.containsMouse ? "white" : clip.ui.accent }
                                ToolTip.visible: roryBtn.containsMouse
                                ToolTip.text: fila.esImagen ? "Adjuntar en el chat de Rory" : "Preguntar a Rory sobre este texto"
                                MouseArea {
                                    id: roryBtn
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: clip.mandarARory(fila.modelData)
                                }
                            }
                            Rectangle {
                                width: 32; height: 32; radius: 9
                                color: delBtn.containsMouse ? "#9e2438" : clip.ui.raised
                                border.color: clip.ui.border
                                IconoOsd { anchors.centerIn: parent; width: 16; height: 16; tipo: "basura"; tinta: delBtn.containsMouse ? "white" : clip.ui.muted }
                                ToolTip.visible: delBtn.containsMouse
                                ToolTip.text: "Quitar del historial"
                                MouseArea {
                                    id: delBtn
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: clip.borrar(fila.modelData)
                                }
                            }
                        }
                    }
                }

                Text {
                    anchors { bottom: parent.bottom; bottomMargin: 10; left: parent.left; right: parent.right; leftMargin: 20; rightMargin: 20 }
                    text: "Intro copia · Supr quita · Esc cierra · Super+V"
                    color: clip.ui.faint
                    font.pixelSize: 12
                }
            }
        }
    }
}
