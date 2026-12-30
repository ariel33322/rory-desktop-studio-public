import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window
import Quickshell
import "AudioLayers.js" as Layers
import "visualizer-layers" as V2

// Editor of the bar inclination (offscreen Quickshell, temporary INI from the runner).
// PHASE=edit performs the edits; PHASE=reload starts a fresh shell on the same INI (restart).
ShellRoot {
    id: tests
    property int failures: 0
    readonly property string phase: Quickshell.env("PHASE") || "edit"
    function check(ok, message, detail) {
        if (!ok) failures++
        console.log((ok ? "TILTUI_OK   " : "TILTUI_FAIL ") + message + (ok || detail === undefined ? "" : "  " + JSON.stringify(detail)))
    }
    function descendants(root) { let items = [root]; for (const child of (root.children || [])) items = items.concat(descendants(child)); return items }
    // Visible instance only: every BarAppearanceEditor carries the (hidden) span controls.
    function named(name) { return descendants(host.contentItem).find(item => item.objectName === name && item.visible) || null }
    function expand() { for (const item of descendants(host.contentItem)) if (item.expanded !== undefined && item.title !== undefined) item.expanded = true }
    function main() { return Layers.findV2(history.document, "main") }
    function finish() { console.log("TILTUI_RESULT " + failures + " fallos"); Qt.quit() }
    property int steps: 0
    function stepped(message) { const n = history.undoStack.length; check(n === steps + 1, "un paso de deshacer: " + message, [steps, n]); steps = n }

    WallpaperSettings { id: wallpaper }
    VisualizerHistory { id: history; settings: wallpaper; initializeOnCompleted: true }
    Window {
        id: host; visible: true; width: 900; height: 3000
        ScrollView {
            anchors.fill: parent; contentWidth: availableWidth
            ColumnLayout { width: host.width; AudioLayersPanel { id: layers; Layout.fillWidth: true; controller: history; settings: wallpaper } }
        }
    }
    Timer {
        interval: 300; running: true; repeat: true
        property int stage: 0
        onTriggered: {
            try {
                if (tests.phase === "reload") {
                    if (!history.document) return
                    const m = main()
                    check(!!m.tilt && m.tilt.angle === -45 && m.tilt.pivot === "tip" && m.tilt.bidirectional === false, "tras reiniciar se conserva la inclinación de la capa", m.tilt)
                    check(m.colorSpans && m.colorSpans[0].overrides.indexOf("tilt") >= 0 && m.colorSpans[0].appearance.tilt.angle === 15, "y la del tramo", m.colorSpans)
                    finish(); return
                }
                if (stage === 0) {
                    if (!history.document) return
                    check(main().tilt === undefined, "un perfil existente no recibe la clave al abrir el editor")
                    layers.select("main"); stage++; return
                }
                if (stage === 1) { expand(); stage++; return }
                if (stage === 2) {
                    check(!!named("layerTiltSection") && named("layerTiltSection").visible, "sección «Inclinación y crecimiento» visible")
                    const dir = named("barsDirection")
                    check(!!dir && dir.count === 3 && dir.currentIndex === 0 && dir.model[0].indexOf("línea") >= 0, "crecimiento: tres opciones respecto de la línea", dir ? dir.model : null)
                    steps = history.undoStack.length
                    named("tiltAngle").valueEdited(30); stepped("ángulo")
                    check(main().tilt && main().tilt.angle === 30 && main().tilt.pivot === "base", "ángulo numérico, giro en la base por defecto", main().tilt)
                    check(main().common.rotation === 0, "la rotación de la capa no cambia")
                    history.undo(); check(main().tilt === undefined, "deshacer vuelve al documento original (sin clave)")
                    history.redo(); check(main().tilt.angle === 30, "rehacer"); steps = history.undoStack.length
                    named("tiltPivot").activated(1); stepped("punto de giro")
                    check(main().tilt.pivot === "center", "punto de giro: centro")
                    named("barsDirection").activated(2); stepped("bidireccional")
                    check(main().tilt.bidirectional === true && main().params.bars.direction === 1, "bidireccional")
                    named("barsDirection").activated(1); stepped("hacia dentro")
                    check(main().tilt.bidirectional === false && main().params.bars.direction === -1, "hacia dentro (una sola edición)")
                    named("tiltResetGrowth").clicked()
                    check(main().params.bars.direction === 1 && main().tilt.angle === 30 && main().tilt.pivot === "center", "restablecer crecimiento no toca lo demás", main().tilt)
                    named("tiltResetPivot").clicked()
                    check(main().tilt.pivot === "base" && main().tilt.angle === 30, "restablecer punto de giro no toca el ángulo")
                    named("tiltResetAngle").clicked()
                    check(main().tilt === undefined, "restablecer el ángulo con todo predeterminado elimina la clave")
                    named("tiltAngle").valueEdited(-200)
                    check(main().tilt.angle === -180, "el valor se limita a −180°", main().tilt)
                    named("tiltResetAll").clicked()
                    check(main().tilt === undefined && main().params.bars.direction === 1, "restablecer todo")
                    named("tiltAngle").valueEdited(-45); named("tiltPivot").activated(2)
                    stage++; return
                }
                if (stage === 3) {
                    named("spanCreate").clicked()
                    const over = named("spanOverride_tilt")
                    check(!!over, "los tramos ofrecen «Personalizar · Inclinación»")
                    over.checked = true; over.toggled()
                    check(main().colorSpans[0].overrides.indexOf("tilt") >= 0, "personalizar la inclinación del tramo")
                    stage++; return
                }
                if (stage === 4) {
                    named("spanTiltAngle").valueEdited(20)
                    check(main().colorSpans[0].appearance.tilt.angle === 20, "ángulo del tramo")
                    named("spanTiltReset").clicked()
                    check(main().colorSpans[0].appearance.tilt.angle === 0, "restablecer el ángulo del tramo")
                    named("spanTiltAngle").valueEdited(15)
                    // Profiles: save, change, load back; an invalid profile is rejected without changes.
                    history.saveProfile()
                    check(!history.error, "guardar perfil", history.error)
                    named("tiltAngle").valueEdited(10)
                    history.loadProfile()
                    check(main().tilt.angle === -45 && main().colorSpans[0].appearance.tilt.angle === 15, "cargar perfil restaura las inclinaciones", main().tilt)
                    const bad = history.snapshot(), doc = JSON.parse(bad.visualizerLayersV2)
                    doc.layers[0].tilt = {angle:999}; bad.visualizerLayersV2 = JSON.stringify(doc)
                    let rejected = false
                    try { history.applySnapshot(bad) } catch (e) { rejected = true }
                    check(rejected && main().tilt.angle === -45, "importar un perfil con inclinación inválida se rechaza sin cambios")
                    finish()
                }
            } catch (e) { check(false, "excepción: " + e.message + " " + e.stack); finish() }
        }
    }
}
