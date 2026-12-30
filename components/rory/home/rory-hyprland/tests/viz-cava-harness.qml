import QtQuick
import Quickshell
import Quickshell.Io

// CAVA lifecycle with a fake `cava` (PATH set by the runner). Scenarios are written to ./scenario.
ShellRoot {
    id: tests
    property int failures: 0
    property int stage: 0
    property double mark: 0
    function check(ok, message, detail) {
        if (!ok) failures++
        console.log((ok ? "VIZCAVA_OK   " : "VIZCAVA_FAIL ") + message + (ok || detail === undefined ? "" : "  " + JSON.stringify(detail)))
    }
    WallpaperSettings { id: wallpaper }
    // Scenario file for the fake CAVA, written by a short process before CAVA is re-enabled.
    Process { id: scenarioWriter; property string name: ""; command: ["sh", "-c", "printf %s \"$1\" > \"$2\"", "sh", name, Quickshell.shellPath("scenario")] }
    FileView { id: starts; path: Quickshell.shellPath("cava-starts"); blockLoading: true; watchChanges: true; onFileChanged: reload() }
    FileView { id: concurrent; path: Quickshell.shellPath("cava-concurrent"); blockLoading: true }
    function startsCount() { return starts.text().split("\n").filter(Boolean).length }
    // Disable, wait for the old process to go, then enable with the next scenario.
    property bool pendingEnable: false
    function runScenario(name) { scenarioWriter.name = name; scenarioWriter.running = true; wallpaper.visualizerEnabled = false; pendingEnable = true; mark = Date.now() }
    Timer {
        interval: 100; running: true; repeat: true
        onTriggered: {
            if (pendingEnable) {
                if (Date.now() - mark < 400) return
                pendingEnable = false; wallpaper.visualizerEnabled = true; mark = Date.now(); return
            }
            const age = Date.now() - tests.mark
            try {
                // A · trailing delimiter: 96 values, not 97 with a trailing zero.
                if (stage === 0) { tests.runScenario("stall"); stage++; return }
                if (stage === 1) {
                    if (!wallpaper.spectrum.length && age < 2000) return
                    check(wallpaper.spectrum.length === 96 && wallpaper.spectrum[95] === 500, "trama con delimitador final → 96 bandas, sin cero añadido", [wallpaper.spectrum.length, wallpaper.spectrum[wallpaper.spectrum.length - 1]])
                    stage++; mark = Date.now(); return
                }
                // B · stream stalls without exiting: the last frame is invalidated.
                if (stage === 2) {
                    if (wallpaper.spectrum.length && age < 2500) return
                    check(wallpaper.spectrum.length === 0, "si CAVA deja de enviar datos, el último cuadro se invalida", wallpaper.spectrum.length)
                    stage++; return
                }
                // C · malformed frames are rejected as a whole.
                if (stage === 3) { tests.runScenario("grammar"); stage++; return }
                if (stage === 4) {
                    if (age < 700) return
                    check(wallpaper.spectrum.length === 96 && wallpaper.spectrum.every(v => v === 500), "campos vacíos y tramas cortas se descartan", wallpaper.spectrum.length)
                    check((wallpaper.cavaDroppedFrames || 0) >= 2, "y se contabilizan", wallpaper.cavaDroppedFrames)
                    stage++; return
                }
                // D · clean exit: spectrum cleared, restarted with backoff, never two at once.
                if (stage === 5) { tests.retryBase = startsCount(); tests.runScenario("exit0"); stage++; return }
                if (stage === 6) {
                    if (age < 600) return
                    check(wallpaper.spectrum.length === 0, "tras la salida de CAVA no queda un espectro congelado", wallpaper.spectrum.length)
                    stage++; return
                }
                if (stage === 7) {
                    if (startsCount() < tests.retryBase + 3 && age < 5000) return
                    check(startsCount() >= tests.retryBase + 3, "CAVA se reinicia mientras el visualizador sigue activo", [tests.retryBase, startsCount()])
                    stage++; return
                }
                // E · repeated start failures: bounded retries with a visible status.
                if (stage === 8) {
                    wallpaper.cavaRetryDelays = [50, 50, 50]
                    tests.runScenario("exit1"); stage++; return
                }
                if (stage === 9) {
                    if (age < 1500) return
                    const before = startsCount()
                    tests.mark = Date.now(); stage++
                    tests.retryBase = before
                    return
                }
                if (stage === 10) {
                    if (age < 800) return
                    check(startsCount() === tests.retryBase, "tras los reintentos acotados no se relanza indefinidamente", [tests.retryBase, startsCount()])
                    check(wallpaper.visualizerStatus.indexOf("fallo simulado") >= 0 && wallpaper.visualizerStatus.indexOf("reintentos") >= 0, "el estado explica el fallo", wallpaper.visualizerStatus)
                    wallpaper.visualizerEnabled = false
                    concurrent.reload()
                    check(concurrent.text().trim() === "", "nunca hubo dos CAVA a la vez", concurrent.text())
                    console.log("VIZCAVA_RESULT " + failures + " fallos"); Qt.quit()
                }
            } catch (e) { check(false, "excepción: " + e.message); console.log("VIZCAVA_RESULT " + failures + " fallos"); Qt.quit() }
        }
    }
    property int retryBase: 0
}
