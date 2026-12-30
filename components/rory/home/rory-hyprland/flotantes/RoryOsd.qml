pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import "../StudioStyle.js" as S

// Indicador flotante: volumen, micrófono, brillo, panel táctil y modos. No recibe puntero ni
// teclado y su ventana solo existe mientras se ve. Con el centro de control abierto calla:
// ahí ya están los deslizadores.
Scope {
    id: osd
    property var services: null
    property string theme: "crimson"
    property var pantalla: Hyprland.focusedMonitor
    readonly property var ui: S.tokens(S.valid(theme) ? theme : "crimson")
    property var dato: null
    property bool visto: false
    property bool armado: false
    property real brillo: -1
    property int brilloMax: 0

    function mostrar(icono, titulo, nivel, texto, apagado) {
        if (!armado) return
        dato = {icono: icono, titulo: titulo, nivel: nivel, texto: texto, apagado: !!apagado}
        visto = true
        cierre.restart()
    }
    function deslizador(icono, titulo, nivel, apagado) {
        if (services && services.panelOwner) return
        mostrar(icono, titulo, nivel, apagado ? "Silencio" : Math.round(nivel * 100) + " %", apagado)
    }
    // Al arrancar, los valores iniciales no son un cambio de la persona.
    Timer { interval: 3000; running: true; onTriggered: osd.armado = true }
    Timer { id: cierre; interval: 1500; onTriggered: osd.visto = false }

    readonly property var salida: services ? services.audio : null
    readonly property var micro: services ? services.microphone : null
    property bool cambioSalida: false
    onSalidaChanged: { cambioSalida = true; asienta.restart() }
    onMicroChanged: { cambioSalida = true; asienta.restart() }
    Timer { id: asienta; interval: 600; onTriggered: osd.cambioSalida = false }
    function volumen() { if (!cambioSalida && salida) deslizador(salida.muted ? "mudo" : "volumen", "Volumen", salida.volume, salida.muted) }
    Connections {
        target: osd.salida
        function onVolumesChanged() { osd.volumen() }
        function onMutedChanged() { osd.volumen() }
    }
    Connections {
        target: osd.micro
        function onMutedChanged() {
            if (!osd.cambioSalida) osd.mostrar(osd.micro.muted ? "micro-mudo" : "micro", "Micrófono", -1, osd.micro.muted ? "Silenciado" : "Activo", osd.micro.muted)
        }
    }

    // El nombre de la pantalla (amdgpu_bl1, bl2…) cambia entre arranques: se busca, no se fija.
    Process {
        id: busca
        running: true
        command: ["sh", "-c", "for d in /sys/class/backlight/amdgpu_bl* /sys/class/backlight/*; do [ -r \"$d/max_brightness\" ] && echo \"$d $(cat \"$d/max_brightness\")\" && break; done"]
        stdout: StdioCollector {
            onStreamFinished: {
                const p = text.trim().split(" ")
                if (p.length !== 2) return
                const max = Number(p[1])
                if (!isFinite(max) || max <= 0) return
                osd.brilloMax = max
                luz.path = p[0] + "/brightness"
            }
        }
    }
    FileView {
        id: luz
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            if (osd.brilloMax <= 0) return
            const v = Number(text().trim()) / osd.brilloMax
            if (!isFinite(v) || v === osd.brillo) return
            const primero = osd.brillo < 0
            osd.brillo = v
            if (!primero) osd.deslizador("brillo", "Brillo", v, false)
        }
    }

    LazyLoader {
        active: osd.visto || !!osd.dato
        PanelWindow {
            id: ventana
            screen: Quickshell.screens.find(s => s.name === osd.pantalla?.name) ?? Quickshell.screens[0]
            WlrLayershell.namespace: "rory-osd"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            exclusionMode: ExclusionMode.Ignore
            anchors.bottom: true
            margins.bottom: 90
            implicitWidth: 340
            implicitHeight: 84
            color: "transparent"
            mask: Region {}
            Rectangle {
                id: ficha
                property real ver: 0
                Component.onCompleted: ver = Qt.binding(() => osd.visto ? 1 : 0)
                Behavior on ver { NumberAnimation { duration: 170; easing.type: Easing.OutCubic } }
                onVerChanged: if (ver === 0 && !osd.visto) Qt.callLater(() => { if (!osd.visto) osd.dato = null })
                anchors { fill: parent; margins: 6 }
                radius: 18
                opacity: ver
                transform: Translate { y: (1 - ficha.ver) * 14 }
                color: S.alpha(osd.ui.bg, .95)
                border.color: osd.ui.borderStrong
                // Orejas de gata sobre la ficha del icono.
                Item {
                    id: cara
                    x: 14; anchors.verticalCenter: parent.verticalCenter
                    width: 44; height: 44
                    Repeater {
                        model: 2
                        Rectangle {
                            required property int index
                            x: index ? 27 : 5; y: 1
                            width: 12; height: 12; radius: 3
                            rotation: 45
                            color: osd.ui.accent
                        }
                    }
                    Rectangle { x: 1; y: 6; width: 42; height: 38; radius: 14; color: osd.ui.selected; border.color: osd.ui.accent }
                    IconoOsd { x: 11; y: 14; width: 22; height: 22; tipo: osd.dato?.icono ?? ""; nivel: osd.dato?.nivel ?? 0; tinta: osd.ui.strong }
                }
                Text {
                    id: titulo
                    x: 72; y: osd.dato?.nivel >= 0 ? 15 : 14
                    width: parent.width - 72 - 18 - (osd.dato?.nivel >= 0 ? valor.width + 8 : 0)
                    text: osd.dato?.titulo ?? ""
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: osd.ui.strong
                    font { pixelSize: 15; bold: true }
                }
                Text {
                    id: valor
                    readonly property bool barra: (osd.dato?.nivel ?? -1) >= 0
                    x: barra ? parent.width - width - 18 : 72
                    y: barra ? 16 : 37
                    width: barra ? implicitWidth : parent.width - 90
                    text: osd.dato?.texto ?? ""
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: barra ? osd.ui.text : osd.ui.muted
                    font.pixelSize: barra ? 14 : 12
                }
                Rectangle {
                    visible: valor.barra
                    x: 72; y: 46; width: parent.width - 90; height: 8; radius: 4
                    color: osd.ui.track
                    Rectangle {
                        width: Math.max(8, parent.width * Math.min(1, osd.dato?.nivel ?? 0)); height: 8; radius: 4
                        visible: (osd.dato?.nivel ?? 0) > 0
                        color: osd.dato?.apagado ? osd.ui.disabled : osd.ui.accent
                        Behavior on width { NumberAnimation { duration: 90 } }
                    }
                }
            }
        }
    }
}
