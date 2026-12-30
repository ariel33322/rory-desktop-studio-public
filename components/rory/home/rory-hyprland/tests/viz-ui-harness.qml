import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window
import Quickshell
import "GeometryEngine.js" as Geometry

// Editor controls vs. renderer (offscreen Quickshell, temporary INI written by the runner).
ShellRoot {
    id: tests
    property int failures: 0
    function check(ok, message, detail) {
        if (!ok) failures++
        console.log((ok ? "VIZUI_OK   " : "VIZUI_FAIL ") + message + (ok || detail === undefined ? "" : "  " + JSON.stringify(detail)))
    }
    function descendants(root) { let items = [root]; for (const child of (root.children || [])) items = items.concat(descendants(child)); return items }
    function named(name) { return descendants(host.contentItem).find(item => item.objectName === name) || null }
    function expand() { for (const item of descendants(host.contentItem)) if (item.expanded !== undefined && item.title !== undefined) item.expanded = true }

    WallpaperSettings { id: wallpaper }
    VisualizerHistory { id: history; settings: wallpaper; initializeOnCompleted: true }
    Window {
        id: host; visible: true; width: 900; height: 1600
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
                if (stage === 0) {
                    const count = named("visualizerBarCount")
                    check(!!count && count.value === wallpaper.visualizerLinear.count,
                          "en modo lineal, «Número de barras» muestra la cantidad que dibuja el motor (83)", count ? count.value : null)
                    if (count) count.valueEdited(120)
                    check(count.value === 120 && wallpaper.visualizerLinear.count === 83 && wallpaper.visualizerBarCount === 140
                          && history.document.layers.every(layer => Geometry.effectiveCount(wallpaper, layer) === (layer.id === layers.currentId ? 120 : 83)),
                          "editarlo cambia sólo la capa seleccionada: ni la base ni las demás capas", history.document.layers.map(layer => [layer.id, layer.counts]))
                    layers.select("main"); stage++; return
                }
                if (stage === 1) {
                    expand(); stage++; return
                }
                if (stage === 2) {
                    const height = named("lineShared_height")
                    check(!!height && height.visible && height.value === 80, "la capa que sigue la línea muestra la altura que se dibuja (80 px)", height ? [height.visible, height.value] : null)
                    if (height) height.valueEdited(120)
                    check(wallpaper.visualizerLinear.height === 120, "y editarla cambia la altura real de la línea", wallpaper.visualizerLinear.height)
                    const preview = named("cutPreview")
                    check(!!preview && preview.count === 120,
                          "el editor de recortes usa la cantidad propia de la capa", preview ? [preview.count, wallpaper.visualizerLinear.count, wallpaper.visualizerBarCount] : null)
                    const direction = named("barsDirection")
                    check(!!direction && direction.model[0].indexOf("línea") >= 0, "la dirección se describe respecto de la línea", direction ? direction.model : null)
                    layers.selectShared(); stage++; return
                }
                if (stage === 3) {
                    expand()
                    const placement = named("linearPlacement")
                    check(!!placement && placement.count === 6, "«Colocación» ofrece los bordes completos además de las opciones anteriores", placement ? placement.count : null)
                    if (placement) placement.activated(5)
                    const config = wallpaper.visualizerLinear
                    check(config.span === "sides" && config.sides.left === true && config.edge === "left" && !config.sides.top,
                          "al elegir bordes completos parte del borde ya elegido (izquierdo) y conserva edge", config)
                    stage++; return
                }
                if (stage === 4) {
                    const top = named("linearSide_top")
                    check(!!top, "hay un selector por borde")
                    if (top) { top.checked = true; top.toggled() }
                    check(wallpaper.visualizerLinear.sides.top === true && wallpaper.visualizerLinear.sides.left === true, "se pueden combinar bordes", wallpaper.visualizerLinear.sides)
                    const effective = named("linearEffective")
                    check(!!effective && effective.visible && effective.text.indexOf("barras cada") >= 0, "se muestran las medidas efectivas", effective ? effective.text : null)
                    check(!!effective && /Reparto: arriba [0-9]+, izquierda [0-9]+/.test(effective.text), "y el reparto efectivo por borde", effective ? effective.text : null)
                    wallpaper.visualizerLinearData = '{"edge":"diagonal"}'
                    stage++; return
                }
                if (stage === 5) {
                    check(wallpaper.visualizerLinearError !== undefined && wallpaper.visualizerLinearError.length > 0, "un dato lineal no válido informa el motivo", wallpaper.visualizerLinearError)
                    check(wallpaper.visualizerLinearData === '{"edge":"diagonal"}', "y el dato guardado no se reescribe")
                    console.log("VIZUI_RESULT " + failures + " fallos"); Qt.quit()
                }
            } catch (e) { check(false, "excepción: " + e.message); console.log("VIZUI_RESULT " + failures + " fallos"); Qt.quit() }
        }
    }
}
