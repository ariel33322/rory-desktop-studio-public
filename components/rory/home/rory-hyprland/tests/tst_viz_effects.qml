import QtQuick
import QtQuick.Layouts
import QtTest
import "GeometryEngine.js" as Geometry
import "AudioLayers.js" as Layers
import "Representation.js" as Styles
import "VisualizerLooks.js" as Looks
import "WaveEngine.js" as Waves
import "PathCuts.js" as Cuts
import "visualizer-layers" as V2

// Composite wave effects, particle modes, looks and gallery. Real engines, offscreen.
Rectangle {
    id: stage
    width: 520
    height: 420
    color: "#000000"

    QtObject {
        id: input
        property var spectrum: Array(96).fill(0)
        property string visualizerEffect: "radial"
        property var visualizerLinear: Geometry.linearDefaults()
        property real barSilenceOpacity: 1
        property bool effectiveVisualizerEnabled: true
        property bool visualizerTestMode: false
        property int visualizerBarCount: 192
        property string visualizerGeometry: "circle"
        property string visualizerShapeMode: "linked"
        property string visualizerShapeData: "{}"
        property string visualizerIndependentVertices: "[]"
        property real visualizerOffset: 0
        property real visualizerOrientation: 0
        property real visualizerSensitivity: 100
        property real visualizerBass: 55
        property real visualizerAttack: 46
        property real visualizerSmoothing: 62
        property real visualizerIntensity: 100
        property string visualizerColor: "#ff0000"
        property real visualizerEffectiveRadiusX: 110
        property real visualizerEffectiveRadiusY: 110
        property real visualizerScale: 1
        property var visualizerEffects: [{id: "radial"}, {id: "linear"}]
        property string linearDefaults: JSON.stringify(Geometry.linearDefaults())
        property string visualizerLinearData: linearDefaults
        property var silenceDefaults: ({visualizerHideSilentBars: false, visualizerSilenceThreshold: 2, visualizerSilenceHold: 900, visualizerSilenceFade: 350})
        property bool visualizerHideSilentBars: false
        property real visualizerSilenceThreshold: 2
        property real visualizerSilenceHold: 900
        property real visualizerSilenceFade: 350
        property bool visualizerPointerEditMode: false
        property bool visualizerEnabled: true
        property real visualizerBarLength: 52
        property real visualizerBarThickness: 5
        property real visualizerBarGap: 3
        property real visualizerCenterX: 960
        property real visualizerCenterY: 540
        property real visualizerWidth: 584
        property real visualizerHeight: 550
        property real visualizerRadiusX: 292
        property real visualizerRadiusY: 275
        property real visualizerOpacity: 94
        property real visualizerGlow: 5
        property bool visualizerGlowEnabled: false
        property real visualizerGlowIntensity: 42
        property real visualizerGlowSensitivity: 100
        property real visualizerGlowSmoothing: 62
        function resetBarSilence() {}
    }
    Item {
        id: view
        width: 400; height: 400
        RadialSpectrum { id: spectrum; settings: input; centerX: 200; centerY: 200; circleRadiusX: 110; circleRadiusY: 110; imageScale: 1 }
    }
    // Same contract as VisualizerHistory for the panels: each edit replaces the whole document.
    QtObject {
        id: controller
        property var document: ({version: 2, order: ["main"], layers: [Looks.layerFor("trails")]})
        property int transactions: 0
        function beginTransaction() { transactions++ }
        function endTransaction() {}
        function editParam(id, type, key, value) {
            const doc = Layers.copy(document); Layers.findV2(doc, id).params[type][key] = value; document = Layers.readV2(doc)
        }
        function setLayerStyle(id, style) {
            const doc = Layers.copy(document); doc.layers[0] = Looks.layerFor(style); document = Layers.readV2(doc)
        }
        function setLayerType(id, type) { const doc = Layers.copy(document); doc.layers[0].type = type; document = Layers.readV2(doc) }
    }
    Component {
        id: panels
        ColumnLayout {
            width: 500
            StylePanel { objectName: "style"; Layout.fillWidth: true; controller: controller_.item; layerData: controller_.item.document.layers[0] }
            WavesPanel { objectName: "waves"; Layout.fillWidth: true; controller: controller_.item; layerData: controller_.item.document.layers[0] }
        }
    }
    Component {
        id: layersPanelComp
        Item {
            width: 520; height: 420
            VisualizerHistory { id: hist; objectName: "hist"; settings: input; initializeOnCompleted: false }
            AudioLayersPanel { objectName: "alp"; width: 520; controller: hist; settings: input }
        }
    }
    QtObject { id: controller_; property var item: controller }

    TestCase {
        name: "VizEffects"
        when: windowShown

        function music(t) {
            return Array.from({length: 96}, (_, i) => Math.round(1000 * Math.max(0, Math.min(1,
                .75 * Math.exp(-i / 18) * (Math.sin(t * 9) > .4 ? 1 : .25) + .25 * Math.pow(Math.sin(i * .35 + t * 2), 2)))))
        }
        function scene(layers) { V2.VisualizerLayersStore.document = JSON.stringify({version: 2, nextId: 9, order: layers.map(l => l.id), layers: layers}) }
        function play(seconds) { for (let t = 0; t < seconds; t += .05) { input.spectrum = music(t); wait(50) } }
        function lit() {
            const image = grabImage(view); let count = 0, sum = 0
            for (let y = 0; y < image.height; y += 2) for (let x = 0; x < image.width; x += 2) {
                const v = Math.max(image.red(x, y), image.green(x, y), image.blue(x, y))
                if (v > 24) count++
                sum += v
            }
            return {count: count, sum: sum}
        }
        function descendants(root) { let items = [root]; for (const child of (root.children || [])) items = items.concat(descendants(child)); return items }
        function named(root, name) { return descendants(root).find(item => item.objectName === name) || null }

        function test_01_savedDocumentsKeepTheirLook() {
            const old = Layers.layerV2("main")
            for (const key of ["echoes", "spread", "cycles", "mirror", "fill", "accentEnabled", "accent"]) delete old.params.waves[key]
            const read = Layers.readV2({version: 2, order: ["main"], layers: [old]}).layers[0].params.waves
            compare([read.cycles, read.mirror, read.fill, read.accentEnabled], [3, false, 0, false])
        }
        function test_02_rejectsInvalidValues_data() {
            return [{tag: "echoes", key: "echoes", value: 2.5}, {tag: "many", key: "echoes", value: 9}, {tag: "cycles", key: "cycles", value: 0},
                {tag: "accent", key: "accent", value: "red"}, {tag: "mirror", key: "mirror", value: 1}, {tag: "spread", key: "spread", value: 161}]
        }
        function test_02_rejectsInvalidValues(data) {
            const layer = Layers.layerV2("main"); layer.params.waves[data.key] = data.value
            let failed = false
            try { Layers.readV2({version: 2, order: ["main"], layers: [layer]}) } catch (_) { failed = true }
            verify(failed)
        }
        // The fluid wave used to jump whenever its phase wrapped at one turn.
        function test_03_phaseNeverJumps() {
            const params = Object.assign(Layers.waveDefaults(), {speed: 5, fluidness: 1, temporal: 0, intensity: 100, amplitude: 100})
            const state = Waves.create(), levels = Array(64).fill(.6)
            let previous = null, worst = 0
            for (let i = 0; i < 1600; ++i) {
                Waves.step(state, params, levels, .6, .016)
                const now = Waves.displacement(state, params, 5, 64)
                if (previous !== null) worst = Math.max(worst, Math.abs(now - previous))
                previous = now
            }
            verify(worst < 12, "largest step between frames: " + worst)
        }
        // Continuous, fluid and spectral waves: visible movement with the default settings, smooth
        // between frames, still in silence, and never beyond the amplitude the user can set.
        function test_03_livelyWaves_data() { return ["continuous", "fluid", "spectral"].map(id => ({tag: id, id: id})) }
        function test_03_livelyWaves(data) {
            const params = Looks.layerFor(data.id).params.waves; params.representation = data.id
            function run(p, volume) {
                const state = Waves.create(), count = 192
                let swing = 0, worst = 0, top = 0, low = Array(count).fill(1e9), high = Array(count).fill(-1e9), previous = null, levels = Array(count).fill(0)
                for (let f = 0; f < 360; ++f) {
                    const kick = Math.exp(-((f * .016) % .5) * 8)
                    let energy = 0
                    levels = levels.map((old, i) => {
                        const target = volume * (.6 * Math.exp(-i / 24) * kick + .12 + .1 * Math.sin(i * .2 + f * .1))
                        const v = old + (target - old) * .4; energy += v / count; return v
                    })
                    Waves.step(state, p, levels, energy, .016)
                    const now = levels.map((_, i) => Waves.displacement(state, p, i, count))
                    if (f > 60) now.forEach((v, i) => {
                        low[i] = Math.min(low[i], v); high[i] = Math.max(high[i], v); top = Math.max(top, Math.abs(v))
                        worst = Math.max(worst, Math.abs(v - previous[i]))
                    })
                    previous = now
                }
                for (let i = 0; i < count; ++i) swing += (high[i] - low[i]) / count
                for (let f = 0; f < 200; ++f) Waves.step(state, p, Array(count).fill(0), 0, .016)
                let rest = 0
                for (let i = 0; i < count; ++i) rest = Math.max(rest, Math.abs(Waves.displacement(state, p, i, count)))
                return {swing: swing, worst: worst, top: top, rest: rest}
            }
            const normal = run(params, 1), legacy = run(Object.assign({}, params, {representation: ""}), 1), quiet = run(params, .3)
            const big = run(Object.assign({}, params, {amplitude: 120, intensity: 100}), 1), flat = run(Object.assign({}, params, {amplitude: 0}), 1)
            console.log(data.id, "before", JSON.stringify(legacy), "now", JSON.stringify(normal), "quiet", JSON.stringify(quiet), "max", JSON.stringify(big))
            verify(normal.swing > 8 && normal.swing > legacy.swing * 2.5, "moves visibly")
            verify(quiet.swing > 3, "moves with quiet music")
            verify(normal.worst < 8, "no jumps between frames: " + normal.worst)
            compare(normal.rest, 0, "still in silence")
            verify(big.top < 190 && big.swing > normal.swing, "amplitude keeps its meaning")
            compare(flat.top, 0)
        }
        function test_04_ringsFollowBass() {
            const params = Looks.layerFor("shock").params.waves; params.representation = "shock"
            const state = Waves.create(), quiet = Array(64).fill(.02), loud = quiet.map((v, i) => i < 10 ? .9 : v)
            for (let i = 0; i < 60; ++i) Waves.step(state, params, quiet, .02, .016)
            compare(state.rings.length, 0, "silence emits nothing")
            Waves.step(state, params, loud, .3, .016)
            compare(state.rings.length, 1, "a bass onset emits a ring")
            for (let i = 0; i < 400; ++i) Waves.step(state, params, i % 30 < 5 ? loud : quiet, .3, .016)
            verify(state.rings.length > 0 && state.rings.length <= params.echoes)
        }
        function test_05_everyEffectDraws_data() {
            return Styles.catalog().concat(Styles.particleCatalog()).map(entry => ({tag: entry.id, id: entry.id}))
        }
        function test_05_everyEffectDraws(data) {
            const layer = Looks.layerFor(data.id)
            layer.common.color = "#ff5070"; layer.common.opacity = 100
            layer.params[layer.type].intensity = 100
            layer.enabled = false; scene([layer]); play(.1)
            compare(lit().count, 0, "nothing else paints")
            // Lines cover the figure; dots and particles are a few pixels each (sampled every 2 px).
            const sparse = layer.type === "particles" || data.id === "dots"
            layer.enabled = true; scene([layer]); play(1)
            verify(lit().count > (sparse ? 15 : 150), data.id + " paints: " + JSON.stringify(lit()))
            layer.cuts = Cuts.append(layer.cuts, .25, .5, false)
            scene([layer]); play(.4)
            verify(lit().count > (sparse ? 4 : 20), data.id + " paints with cuts: " + JSON.stringify(lit()))
        }
        function test_06_looks_data() { return Looks.catalog().map(look => ({tag: look.id, id: look.id})) }
        function test_06_looks(data) {
            const current = {version: 2, nextId: 4, order: ["main"], layers: [Layers.layerV2("main")]}
            current.layers[0].cuts = Cuts.append(current.layers[0].cuts, .1, .2, false)
            const doc = Looks.compose(data.id, current)
            compare(JSON.stringify(doc.layers[0].cuts), JSON.stringify(Cuts.validate(current.layers[0].cuts)), "keeps the cuts")
            compare(doc.layers.length, Looks.find(data.id).layers.length)
            V2.VisualizerLayersStore.document = JSON.stringify(doc); play(.6)
            compare(spectrum.resolution.error, "")
            verify(lit().count > 100)
        }
        function test_07_galleryAndSliders() {
            view.visible = false
            const ui = createTemporaryObject(panels, stage); verify(!!ui); wait(300)
            const slider = named(ui, "waves_echoes"); verify(!!slider)
            compare(slider.value, 6); slider.valueEdited(4); wait(50)
            compare(controller.document.layers[0].params.waves.echoes, 4)
            verify(named(ui, "waves_echoes") === slider, "editing keeps the same slider alive")
            named(ui, "waves_mirror").checked = false; named(ui, "waves_mirror").toggled()
            compare(controller.document.layers[0].params.waves.mirror, false)
            named(ui, "effect_aurora").clicked(); wait(50)
            compare(controller.document.layers[0].styles.waves, "aurora")
            verify(named(ui, "effect_aurora").selected)
            named(ui, "effectTab_particles").clicked(); wait(50)
            named(ui, "effect_comets").clicked(); wait(50)
            compare(controller.document.layers[0].type, "particles")
            compare(controller.document.layers[0].params.particles.mode, "comets")
            const txBefore = controller.transactions
            named(ui, "effect_comets").clicked(); wait(50)
            compare(controller.transactions, txBefore, "re-selecting active effect does not push undo")
            view.visible = true
        }
        function test_08_looksPanelAndUndo() {
            view.visible = false
            const base = Layers.layerV2("main")
            scene([base])
            const host = createTemporaryObject(layersPanelComp, stage); verify(!!host); wait(100)
            const hist = host.children[0]
            const alp = named(host, "alp"); verify(!!alp)
            const auroraCard = named(alp, "look_aurora"); verify(!!auroraCard)
            auroraCard.clicked(); wait(50)
            compare(alp.controller.document.layers.length, 2)
            compare(alp.controller.undoStack.length, 1)
            verify(alp.lookCanUndo)
            // Re-applying the exact same look must not create a duplicate undo entry.
            auroraCard.clicked(); wait(50)
            compare(alp.controller.undoStack.length, 1, "same look does not push a second undo step")
            verify(!alp.lookCanUndo)
            // Switching to another look and undoing restores the previous state cleanly.
            named(alp, "look_neon").clicked(); wait(50)
            compare(alp.controller.document.layers.length, 1)
            compare(alp.controller.undoStack.length, 2)
            verify(alp.lookCanUndo)
            named(alp, "undoLook").clicked(); wait(50)
            compare(alp.controller.document.layers.length, 2)
            alp.controller.undo(); wait(50)
            compare(alp.controller.document.layers.length, 1)
            compare(alp.controller.document.layers[0].type, "bars")
            view.visible = true
        }
        function test_09_waveMixAndSafety() {
            compare(Waves.mix("#000000", "#ffffff", 0), "#000000")
            compare(Waves.mix("#000000", "#ffffff", 1), "#ffffff")
            compare(Waves.mix("#000000", "#ffffff", 2), "#ffffff")
            compare(Waves.mix("#000000", "#ffffff", -1), "#000000")
            compare(Waves.mix("#ff000000", "#ffff0000", 0.5), "#800000")
        }
    }
}
