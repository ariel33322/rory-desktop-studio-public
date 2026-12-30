import QtQuick
import QtTest
import "GeometryEngine.js" as Geometry
import "AudioLayers.js" as Layers
import "BarAppearance.js" as Appearance
import "visualizer-layers" as V2

// Advanced bar appearance: fill/outline, colour modes, neon, colour spans, compatibility.
// Runs offscreen through tests/run-bar-appearance-tests.sh (same harness as the renderer tests).
Rectangle {
    id: stage
    width: 400
    height: 300
    color: "#000000"

    QtObject {
        id: input
        property var spectrum: Array(96).fill(1000)
        property string visualizerEffect: "linear"
        property var visualizerLinear: Geometry.linearDefaults()
        property real barSilenceOpacity: 1
        property bool effectiveVisualizerEnabled: true
        property bool visualizerTestMode: false
        property int visualizerBarCount: 140
        property string visualizerGeometry: "circle"
        property string visualizerShapeMode: "linked"
        property string visualizerShapeData: "{}"
        property string visualizerIndependentVertices: "[]"
        property real visualizerOffset: 0
        property real visualizerOrientation: 0
        property real visualizerSensitivity: 100
        property real visualizerBass: 0
        property real visualizerAttack: 95
        property real visualizerSmoothing: 2
        property real visualizerIntensity: 100
        property string visualizerColor: "#ff0000"
        property real visualizerEffectiveRadiusX: 60
        property real visualizerEffectiveRadiusY: 60
        property real visualizerScale: 1
    }

    RadialSpectrum {
        id: spectrum
        settings: input
        centerX: stage.width / 2
        centerY: stage.height / 2
        circleRadiusX: 60
        circleRadiusY: 60
        imageScale: 1
    }

    TestCase {
        name: "BarAppearance"
        when: windowShown

        function makeLayer(id, style, params, appearance, spans, common) {
            const value = Layers.layerV2(id)
            value.common.color = "#ff0000"
            value.common.opacity = 100
            value.styles.bars = style || "classic"
            Object.assign(value.params.bars, params || {})
            Object.assign(value.common, common || {})
            if (appearance) value.appearance = appearance
            if (spans) value.colorSpans = spans
            return value
        }
        function look(changes) {
            const a = Appearance.defaults()
            for (const path of Object.keys(changes || {})) Appearance.setPath(a, path, changes[path])
            return a
        }
        function span(start, length, overrides, changes, extra) {
            const s = Appearance.newSpan(start, length, "t")
            s.overrides = overrides
            s.appearance = look(changes)
            return Object.assign(s, extra || {})
        }
        function scene(layers) {
            V2.VisualizerLayersStore.document = JSON.stringify({version:2, nextId:9, order:layers.map(l => l.id), layers:layers})
        }
        function line(changes) { input.visualizerLinear = Object.assign(Geometry.linearDefaults(), changes) }
        function settle() { wait(250) }
        function px(image, x, y) { return [image.red(x, y), image.green(x, y), image.blue(x, y)] }
        function lit(p) { return p[0] + p[1] + p[2] > 60 }
        // 24 bars along the top edge: cell 400/24 = 16.67 px, bar i centred at x = (i + .5) * 16.67.
        function topLine(thickness) { line({edge:"top", inset:0, length:400, height:40, thickness:thickness || 14, gap:2, count:24}) }
        function cx(i) { return Math.round((i + .5) * 400 / 24) }
        // Pixels that are clearly painted in one image and clearly empty in the other (footprint).
        function footprint(a, b) {
            let n = 0
            for (let y = 0; y < a.height; ++y) for (let x = 0; x < a.width; ++x) {
                const p = a.red(x, y) + a.green(x, y) + a.blue(x, y), q = b.red(x, y) + b.green(x, y) + b.blue(x, y)
                if (p > 128 && q < 40 || q > 128 && p < 40) n++
            }
            return n
        }
        function diff(a, b) {
            let n = 0
            for (let y = 0; y < a.height; y += 1) for (let x = 0; x < a.width; x += 1) {
                const d = Math.abs(a.red(x, y) - b.red(x, y)) + Math.abs(a.green(x, y) - b.green(x, y)) + Math.abs(a.blue(x, y) - b.blue(x, y))
                if (d > 24) n++
            }
            return n
        }

        function init() {
            stage.width = 400; stage.height = 300
            input.spectrum = Array(96).fill(1000)
            input.visualizerEffect = "linear"
            input.visualizerTestMode = false
            input.barSilenceOpacity = 1
            topLine()
            scene([makeLayer("main")])
        }

        // Compatibility: a layer with the default look draws the same pixels as the original path.
        function test_01_defaultLookMatchesOriginal() {
            for (const [style, params] of [["classic",{}],["rounded",{rounding:100}],["rounded",{rounding:40}],["segmented",{}],["dots",{}],["peaks",{}]]) {
                scene([makeLayer("main", style, params)]); settle()
                const before = grabImage(stage)
                scene([makeLayer("main", style, params, Appearance.defaults())]); settle()
                const after = grabImage(stage), n = footprint(before, after), soft = diff(before, after)
                verify(n <= 12, style + " " + JSON.stringify(params) + ": " + n + " footprint pixels differ from the original renderer")
                console.log("DEFAULT_LOOK " + style + " " + JSON.stringify(params) + " huella=" + n + " tenues=" + soft)
            }
        }

        // Profiles without the new keys keep them absent, and the renderer keeps the original path.
        function test_02_oldDocumentsUntouched() {
            const doc = {version:2, nextId:9, order:["main"], layers:[makeLayer("main")]}
            const read = Layers.readV2(JSON.parse(JSON.stringify(doc)))
            verify(read.layers[0].appearance === undefined && read.layers[0].colorSpans === undefined, "no appearance keys are invented")
            scene([makeLayer("main")]); settle()
            verify(!spectrum.entries[0].bars.styled, "original renderer path")
            compare(Appearance.dynamics(read.layers[0]), null, "no animation inputs, so no extra timer work")
        }

        function test_03_validationAndRoundTrip() {
            const partial = Layers.readV2({version:2, nextId:9, order:["main"], layers:[Object.assign(makeLayer("main"), {appearance:{stroke:{enabled:true}}, colorSpans:[span(.1,.2,["color"],{"color.mode":"random"})]})]})
            const a = partial.layers[0].appearance
            verify(a.stroke.enabled && a.fill.enabled && a.neon.enabled === false && a.color.mode === "uniform", "missing keys filled with defaults")
            compare(partial.layers[0].colorSpans[0].appearance.color.mode, "random")
            const again = Layers.readV2(JSON.parse(JSON.stringify(partial)))
            compare(JSON.stringify(again.layers[0].appearance), JSON.stringify(a), "stable round trip")
            for (const bad of [{fill:{opacity:150}}, {stroke:{join:"x"}}, {color:{palette:{colors:["red"]}}}, {color:{gradient:{stops:[]}}}, {neon:{enabled:"yes"}}]) {
                let failed = false
                try { Appearance.normalize(bad) } catch (e) { failed = true }
                verify(failed, "rejects " + JSON.stringify(bad))
            }
            let failed = false
            try { Appearance.normalizeSpans([{id:"a"}]) } catch (e) { failed = true }
            verify(failed, "rejects malformed spans")
        }

        // Hollow bars: an inset outline, nothing in the middle, nothing outside the footprint.
        function test_04_hollowBars() {
            topLine(14)
            scene([makeLayer("main", "classic", {}, look({"fill.enabled":false, "stroke.enabled":true, "stroke.color":"#00ff00", "stroke.width":2}))]); settle()
            const image = grabImage(stage), x = cx(5)
            verify(!lit(px(image, x, 20)), "bar centre is empty: " + px(image, x, 20))
            verify(px(image, x - 6, 20)[1] > 150, "left edge drawn in the outline colour: " + px(image, x - 6, 20))
            verify(px(image, x + 6, 20)[1] > 150, "right edge drawn: " + px(image, x + 6, 20))
            verify(!lit(px(image, Math.round(6 * 400 / 24), 20)), "the gap between bars stays empty")
        }

        function test_05_fillAndStrokeOpacityAndWidth() {
            topLine(14)
            scene([makeLayer("main", "classic", {}, look({"fill.opacity":50, "stroke.enabled":true, "stroke.color":"#0000ff", "stroke.width":4, "stroke.opacity":100}))]); settle()
            const image = grabImage(stage), x = cx(5), centre = px(image, x, 10)
            verify(centre[0] > 100 && centre[0] < 155 && centre[2] < 30, "fill at 50 %: " + centre)
            verify(px(image, x - 5, 10)[2] > 200, "4 px outline inside the edge: " + px(image, x - 5, 10))
            verify(!lit(px(image, x - 9, 10)), "outline does not widen the bar: " + px(image, x - 9, 10))
        }

        function test_06_randomColoursStable() {
            const layer = makeLayer("main", "classic", {}, look({"color.mode":"random", "color.random.seed":7}))
            const a = Appearance.compile(Layers.barStyle(layer), 48, null, null, {interval:0, beat:0})
            const b = Appearance.compile(Layers.barStyle(layer), 48, null, null, {interval:0, beat:0})
            compare(JSON.stringify(a.color), JSON.stringify(b.color), "same seed, same colours")
            verify(new Set(a.color).size > 20, "every bar gets its own colour")
            const layer2 = makeLayer("main", "classic", {}, look({"color.mode":"random", "color.random.seed":7, "color.random.change":"interval"}))
            const c = Appearance.compile(Layers.barStyle(layer2), 48, null, null, {interval:1, beat:0})
            verify(JSON.stringify(c.color) !== JSON.stringify(a.color), "a new epoch redistributes")
            scene([layer]); settle()
            const first = grabImage(stage); wait(200)
            compare(diff(first, grabImage(stage)), 0, "fixed random colours do not change between frames")
            verify(spectrum.entries[0].bars.dynamics === null, "fixed colours need no animation input")
            scene([layer2]); settle()
            compare(spectrum.entries[0].bars.dynamics.interval, 5, "interval mode is advanced by the existing frame loop")
        }

        function test_07_palette() {
            const colors = ["#ff0000", "#00ff00", "#0000ff"]
            const base = {"color.mode":"palette", "color.palette.colors":colors}
            const alt = Appearance.compile(Layers.barStyle(makeLayer("main", "classic", {}, look(Object.assign({"color.palette.order":"alternate"}, base)))), 30, null, null, {interval:0, beat:0})
            compare(alt.color.slice(0, 6).join(), "#ff0000,#00ff00,#0000ff,#ff0000,#00ff00,#0000ff")
            const seq = Appearance.compile(Layers.barStyle(makeLayer("main", "classic", {}, look(Object.assign({"color.palette.order":"sequential"}, base)))), 30, null, null, {interval:0, beat:0})
            compare([seq.color[0], seq.color[9], seq.color[10], seq.color[29]].join(), "#ff0000,#ff0000,#00ff00,#0000ff")
            const rnd = Appearance.compile(Layers.barStyle(makeLayer("main", "classic", {}, look(Object.assign({"color.palette.order":"random"}, base)))), 60, null, null, {interval:0, beat:0})
            verify(rnd.color.every(c => colors.indexOf(c) >= 0) && new Set(rnd.color).size === 3, "random distribution uses only the palette")
            const many = Array.from({length:40}, (_, i) => "#" + (i * 6).toString(16).padStart(2, "0") + "0000")
            const big = Appearance.compile(Layers.barStyle(makeLayer("main", "classic", {}, look({"color.mode":"palette", "color.palette.colors":many}))), 80, null, null, {interval:0, beat:0})
            compare(new Set(big.color).size, 40, "no fixed palette size")
        }

        function test_08_gradients() {
            const stops = [{color:"#ff0000", pos:0}, {color:"#0000ff", pos:1}]
            const path = Appearance.compile(Layers.barStyle(makeLayer("main", "classic", {}, look({"color.mode":"gradient", "color.gradient.stops":stops}))), 24, null, null, {interval:0, beat:0})
            compare(path.color[0], "#ff0000"); verify(parseInt(path.color[23].slice(1, 3), 16) < 20 && parseInt(path.color[23].slice(5, 7), 16) > 230, "last bar near the end colour: " + path.color[23])
            topLine(14)
            scene([makeLayer("main", "classic", {}, look({"color.mode":"gradient", "color.gradient.type":"bar", "color.gradient.stops":stops}))]); settle()
            const image = grabImage(stage), base = px(image, cx(4), 2), tip = px(image, cx(4), 21)
            verify(base[0] > 180 && base[2] < 60 && tip[2] > 180 && tip[0] < 60, "base→tip gradient: " + base + " / " + tip)
        }

        function test_09_rainbowAndIntensity() {
            const r = Appearance.compile(Layers.barStyle(makeLayer("main", "classic", {}, look({"color.mode":"rainbow"}))), 12, null, null, {interval:0, beat:0})
            compare(new Set(r.color).size, 12, "static rainbow spreads hues")
            const animated = makeLayer("main", "classic", {}, look({"color.mode":"rainbow", "color.rainbow.animate":true, "color.rainbow.speed":180}))
            scene([animated]); settle()
            verify(spectrum.entries[0].bars.dynamics.speed, "animation registered")
            const first = grabImage(stage); wait(300)
            verify(diff(first, grabImage(stage)) > 100, "colours move over time")
            topLine(14)
            scene([makeLayer("main", "classic", {}, look({"color.mode":"intensity", "color.intensity.stops":[{color:"#0000ff", pos:0}, {color:"#ff0000", pos:1}]}))])
            input.spectrum = Array(96).fill(1000); settle()
            verify(px(grabImage(stage), cx(5), 3)[0] > 180, "loud bars take the top colour")
            input.spectrum = Array(96).fill(0); wait(400)
            verify(px(grabImage(stage), cx(5), 1)[2] > 120, "silent bars take the bottom colour")
        }

        function test_10_neonCombines() {
            topLine(8)
            for (const mode of ["uniform", "random", "palette", "gradient", "rainbow"]) {
                scene([makeLayer("main", "classic", {}, look({"color.mode":mode}))]); settle()
                const plain = grabImage(stage)
                verify(!lit(px(plain, Math.round(6 * 400 / 24), 20)), mode + ": gap empty without neon")
                scene([makeLayer("main", "classic", {}, look({"color.mode":mode, "neon.enabled":true, "neon.radius":8, "neon.intensity":100, "neon.opacity":100}))]); settle()
                const glow = grabImage(stage), g = px(glow, Math.round(6 * 400 / 24), 20)
                verify(lit(g), mode + ": the halo reaches the gap: " + g)
                const core = px(glow, cx(5), 20), coreBefore = px(plain, cx(5), 20)
                verify(Math.abs(core[0] - coreBefore[0]) + Math.abs(core[1] - coreBefore[1]) + Math.abs(core[2] - coreBefore[2]) < 30, mode + ": bar colour unchanged by its halo")
            }
            scene([makeLayer("main", "classic", {}, look({"fill.enabled":false, "stroke.enabled":true, "stroke.color":"#00ff00", "neon.enabled":true, "neon.fill":false, "neon.stroke":true}))]); settle()
            const halo = px(grabImage(stage), Math.round(6 * 400 / 24), 20)
            verify(halo[1] > halo[0] && lit(halo), "outline neon follows the outline colour: " + halo)
        }

        // Spans: priority by list order, disabled spans ignored, cuts win, geometry unchanged.
        function test_11_spansPriorityAndCuts() {
            topLine(14)
            const blue = span(0, .5, ["color"], {"color.uniform":"#0000ff"})
            const green = span(.25, .5, ["color"], {"color.uniform":"#00ff00"})
            scene([makeLayer("main", "classic", {}, null, [green, blue])]); settle()
            let image = grabImage(stage)
            verify(px(image, cx(2), 20)[2] > 200, "bar 2 only in the blue span")
            verify(px(image, cx(8), 20)[1] > 200, "bar 8 in both: the first span (green) wins")
            verify(px(image, cx(20), 20)[0] > 200, "bar 20 keeps the layer colour")
            scene([makeLayer("main", "classic", {}, null, [blue, green])]); settle()
            verify(px(grabImage(stage), cx(8), 20)[2] > 200, "reordering changes the winner")
            const off = Object.assign(Layers.copy(blue), {enabled:false})
            scene([makeLayer("main", "classic", {}, null, [off])]); settle()
            verify(px(grabImage(stage), cx(2), 20)[0] > 200, "disabled span ignored")
            const cut = makeLayer("main", "classic", {}, null, [blue])
            cut.cuts = {baseVisible:true, intervals:[{start:0, length:4 / 24, visible:false}]}
            scene([cut]); settle()
            image = grabImage(stage)
            verify(!lit(px(image, cx(2), 20)) && px(image, cx(6), 20)[2] > 200, "a cut hides a painted bar")
            // Partial overrides: a span that only changes the outline keeps the layer fill colour.
            scene([makeLayer("main", "classic", {}, null, [span(0, 1, ["stroke", "strokeWidth"], {"stroke.enabled":true, "stroke.color":"#00ff00", "stroke.width":3})])]); settle()
            image = grabImage(stage)
            verify(px(image, cx(5), 10)[0] > 200 && px(image, cx(5) - 6, 10)[1] > 150, "fill inherited, outline personalised: " + px(image, cx(5), 10) + " / " + px(image, cx(5) - 6, 10))
        }

        function test_12_spansKeepGeometryAndRelativePlace() {
            topLine(14)
            scene([makeLayer("main")]); settle()
            const before = grabImage(stage)
            scene([makeLayer("main", "classic", {}, null, [span(0, 1, ["color"], {"color.uniform":"#ff0000"})])]); settle()
            compare(diff(before, grabImage(stage)), 0, "painting the same colour changes no pixel: heights and positions identical")
            // Full edges: a span bound to the right side covers exactly that side for any count.
            for (const count of [24, 100, 384]) {
                const config = Object.assign(Geometry.linearDefaults(), {span:"sides", sides:{top:true, right:true, bottom:true, left:true}, edge:"top", inset:0, height:20, count:count})
                const points = Geometry.linearLayout(config, 400, 300, count).points
                const layer = Layers.barStyle(makeLayer("main", "classic", {}, null, [span(0, 1, ["color"], {"color.uniform":"#00ff00"}, {side:"right"})]))
                const c = Appearance.compile(layer, count, points, null, {interval:0, beat:0})
                for (let i = 0; i < count; ++i)
                    compare(c.color[i] === "#00ff00", points[i].side === "right", "count " + count + " bar " + i)
                const half = Layers.barStyle(makeLayer("main", "classic", {}, null, [span(.5, .5, ["color"], {"color.uniform":"#00ff00"}, {side:"top"})]))
                const h = Appearance.compile(half, count, points, null, {interval:0, beat:0})
                const top = points.map((p, i) => i).filter(i => points[i].side === "top"), painted = top.filter(i => h.color[i] === "#00ff00")
                verify(Math.abs(painted.length - top.length / 2) <= 1 && painted[painted.length - 1] === top[top.length - 1], "second half of the top side at count " + count)
            }
        }

        // Full edges keep complete coverage and mitred corners with the new look (also hollow + neon).
        function test_13_fullEdgesCoverage() {
            for (const appearance of [Appearance.defaults(), look({"stroke.enabled":true, "stroke.color":"#ff0000", "fill.enabled":false}), look({"neon.enabled":true, "neon.radius":2})]) {
                line({span:"sides", sides:{top:true,right:true,bottom:true,left:true}, edge:"top", inset:0, height:20, thickness:6, gap:2, count:160})
                scene([makeLayer("main", "classic", {}, appearance, null, {opacity:50})]); settle()
                const image = grabImage(stage)
                let over = 0, top = 0, right = 0
                for (let y = 0; y < 300; ++y) for (let x = 0; x < 400; ++x) {
                    const r = image.red(x, y)
                    if (r > 170 && image.green(x, y) < 60) over++
                    if (y === 3 && r > 40) top++
                    if (x === 396 && r > 40) right++
                }
                if (!appearance.neon.enabled) compare(over, 0, "no pixel painted by two bars")
                verify(top > 120 && right > 90, "top and right covered end to end: " + top + " / " + right)
            }
        }

        // Rough cost of one frame's drawing commands (JS side) with and without effects.
        function test_14_drawCost() {
            stage.width = 1920; stage.height = 1080
            line({span:"sides", sides:{top:true,right:true,bottom:true,left:true}, edge:"top", inset:0, height:80, thickness:6, gap:3, count:192})
            const canvas = findChild(spectrum, "spectrumCanvas"), ctx = canvas.getContext("2d")
            const cases = [["original", null, null], ["apariencia por defecto", Appearance.defaults(), null],
                ["relleno + contorno", look({"stroke.enabled":true}), null], ["sólo contorno", look({"stroke.enabled":true, "fill.enabled":false}), null],
                ["contorno clásico", look({"stroke.enabled":true}), null, "classic"], ["neón uniforme", look({"neon.enabled":true}), null], ["aleatorio", look({"color.mode":"random"}), null], ["aleatorio clásico + neón", look({"color.mode":"random", "neon.enabled":true}), null, "classic"], ["aleatorio + neón", look({"color.mode":"random", "neon.enabled":true}), null],
                ["arcoíris animado + neón", look({"color.mode":"rainbow", "color.rainbow.animate":true, "neon.enabled":true}), null],
                ["degradado base→punta", look({"color.mode":"gradient", "color.gradient.type":"bar"}), null],
                ["4 tramos + neón", look({"neon.enabled":true}), [span(0,.25,["color"],{}), span(.25,.25,["color","neon"],{"color.mode":"random"}), span(.5,.25,["stroke"],{"stroke.enabled":true}), span(.75,.25,["color"],{"color.mode":"palette"})]]]
            const report = []
            for (const [name, appearance, spans, style] of cases) {
                scene([makeLayer("main", style || "rounded", {}, appearance, spans)]); settle()
                const entry = spectrum.entries[0], state = spectrum.stateFor(entry.layer)
                const run = () => canvas.drawLayer(ctx, entry.bars, spectrum.geometryCache.main, state.glow, spectrum.frameScratch.length ? spectrum.frameScratch : Array(192).fill(.5), Array(192).fill(.7), state)
                run()
                const start = Date.now(); for (let k = 0; k < 200; ++k) run()
                report.push(name + " " + ((Date.now() - start) / 200).toFixed(3) + " ms")
            }
            console.log("COSTE_DIBUJO " + report.join(" · "))
            verify(true)
        }
    }
}
