import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window
import Quickshell
import "AudioLayers.js" as Layers
import "visualizer-layers" as V2

// Editor sections for the advanced bar look (offscreen Quickshell, temporary INI from the runner).
// PHASE=edit performs the edits; PHASE=reload starts a fresh shell on the same INI (restart).
ShellRoot {
    id: tests
    property int failures: 0
    readonly property string phase: Quickshell.env("PHASE") || "edit"
    function check(ok, message, detail) {
        if (!ok) failures++
        console.log((ok ? "BARUI_OK   " : "BARUI_FAIL ") + message + (ok || detail === undefined ? "" : "  " + JSON.stringify(detail)))
    }
    function descendants(root) { let items = [root]; for (const child of (root.children || [])) items = items.concat(descendants(child)); return items }
    function named(name) { return descendants(host.contentItem).find(item => item.objectName === name) || null }
    function all(name) { return descendants(host.contentItem).filter(item => item.objectName === name) }
    function expand() { for (const item of descendants(host.contentItem)) if (item.expanded !== undefined && item.title !== undefined) item.expanded = true }
    function main() { return Layers.findV2(history.document, "main") }
    function finish() { console.log("BARUI_RESULT " + failures + " fallos"); Qt.quit() }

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
                    check(!!m.appearance && m.appearance.stroke.enabled && m.appearance.color.mode === "palette" && m.appearance.neon.enabled,
                          "tras reiniciar se conservan contorno, modo de color y neón", m.appearance)
                    check(Array.isArray(m.colorSpans) && m.colorSpans.length === 2 && m.colorSpans[0].side === "right",
                          "y los tramos de color con su borde", m.colorSpans)
                    finish(); return
                }
                if (stage === 0) {
                    check(main().appearance === undefined && main().colorSpans === undefined, "un perfil existente no recibe propiedades nuevas al abrir el editor")
                    layers.select("main"); stage++; return
                }
                if (stage === 1) { expand(); stage++; return }
                if (stage === 2) {
                    for (const name of ["layerAppearanceSection", "layerColorModesSection", "layerNeonSection", "layerColorSpansSection", "layerCutsSection"])
                        check(!!named(name) && named(name).visible, "sección visible: " + name)
                    const stroke = named("appearanceStroke")
                    stroke.checked = true; stroke.toggled()
                    check(main().appearance && main().appearance.stroke.enabled && main().appearance.neon.enabled === false,
                          "activar el contorno guarda sólo la apariencia por defecto más el cambio", main().appearance)
                    const fill = named("appearanceFill"); fill.checked = false; fill.toggled()
                    check(main().appearance.fill.enabled === false, "relleno desactivable (barras huecas)")
                    named("appearanceStrokeWidth").valueEdited(3.5)
                    check(main().appearance.stroke.width === 3.5, "grosor del contorno numérico", main().appearance.stroke.width)
                    named("appearanceColorMode").activated(2)
                    check(main().appearance.color.mode === "palette", "modo paleta")
                    const neon = named("appearanceNeon"); neon.checked = true; neon.toggled()
                    check(main().appearance.neon.enabled, "neón independiente del modo de color")
                    history.undo()
                    check(!main().appearance.neon.enabled, "deshacer funciona con la apariencia")
                    history.redo()
                    stage++; return
                }
                if (stage === 3) {
                    named("spanCreate").clicked()
                    check(main().colorSpans && main().colorSpans.length === 1 && main().colorSpans[0].overrides.indexOf("color") >= 0, "crear un tramo con la selección", main().colorSpans)
                    const over = named("spanOverride_neon"); over.checked = true; over.toggled()
                    check(main().colorSpans[0].overrides.indexOf("neon") >= 0, "personalizar el neón del tramo")
                    named("spanStart").valueEdited(10); named("spanLength").valueEdited(20)
                    check(Math.abs(main().colorSpans[0].start - .1) < 1e-6 && Math.abs(main().colorSpans[0].length - .2) < 1e-6, "inicio y longitud numéricos", main().colorSpans[0])
                    stage++; return
                }
                if (stage === 4) {
                    // Full edges: position controls disabled, side-bound span, no Reparto TypeError.
                    history.editLinear({span:"sides", sides:{top:true, right:true, bottom:true, left:true}, edge:"top"})
                    stage++; return
                }
                if (stage === 5) {
                    const x = named("common_x"), scale = named("common_scale")
                    check(!!x && !x.enabled && !!scale && scale.enabled, "en bordes completos se deshabilitan posición/giro y se conserva la escala", [x && x.enabled, scale && scale.enabled])
                    const side = named("spanSide")
                    check(!!side && side.visible && side.count === 5, "selector de borde para el tramo", side ? side.count : null)
                    layers.select("main")
                    const selector = named("spanSelector"); selector.activated(0)
                    stage++; return
                }
                if (stage === 6) {
                    named("spanSide").activated(2)
                    named("spanCreate").clicked()
                    const spans = main().colorSpans
                    check(spans.length === 2 && spans[0].side === "right" && spans[0].start === 0 && spans[0].length === 1, "tramo ligado al borde derecho", spans[0])
                    // Rapid placement switches used to raise TypeErrors in the «Reparto» label.
                    for (const p of [{span:"segment", edge:"top"}, {span:"sides"}, {span:"segment", edge:"free"}, {span:"sides", edge:"top"}]) history.editLinear(p)
                    stage++; return
                }
                if (stage === 7) {
                    const effective = all("linearEffective").find(item => item.visible)
                    check(!effective || /Reparto: arriba/.test(effective.text), "el texto de reparto sigue siendo coherente", effective ? effective.text : null)
                    finish()
                }
            } catch (e) { check(false, "excepción: " + e.message + " " + e.stack); finish() }
        }
    }
}
