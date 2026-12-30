import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import "Escritorio.js" as E

// Modo del escritorio (normal, juego, estudio, cine, noche). La verdad está en el archivo que
// escribe scripts/modo-escritorio.py, así que también vale cambiarlo desde la terminal o el celular.
Scope {
    id: modos
    property string actual: "normal"
    property bool listo: false
    readonly property bool silencio: actual !== "normal"
    readonly property bool sinReloj: actual === "cine" || actual === "juego"
    readonly property bool sinAudio: actual === "cine" || actual === "juego" || actual === "estudio"
    readonly property bool sinBarra: actual === "cine"
    signal cambio(var modo)
    signal fallo(string texto)

    function poner(id) {
        if (orden.running) return
        orden.command = ["python3", Quickshell.shellPath("scripts/modo-escritorio.py"), id]
        orden.running = true
    }
    function leer(texto) {
        let nuevo = "normal"
        try { nuevo = E.modo(JSON.parse(texto).modo).id } catch (e) {}
        const avisa = listo && nuevo !== actual
        actual = nuevo
        listo = true
        if (avisa) cambio(E.modo(nuevo))
    }
    FileView {
        id: archivo
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/rory-modo.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: modos.leer(text())
        onLoadFailed: modos.leer("")
    }
    Process {
        id: orden
        stderr: StdioCollector { id: error }
        onExited: code => {
            archivo.reload()
            if (code !== 0) modos.fallo(error.text.trim() || "No se pudo cambiar el modo")
        }
    }
    Connections {
        target: Hyprland
        function onRawEvent(event) { if (event.name === "configreloaded" && modos.actual !== "normal") modos.poner("reaplicar") }
    }
}
