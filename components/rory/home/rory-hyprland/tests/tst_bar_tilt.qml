import QtQuick
import QtTest
import "GeometryEngine.js" as Geometry
import "AudioLayers.js" as Layers
import "BarAppearance.js" as Appearance
import "BarTilt.js" as Tilt
import "visualizer-layers" as V2

// Bar inclination and growth mode (BarTilt.js) in the real renderer (RadialSpectrum.qml).
// Runs offscreen through tests/run-bar-tilt-tests.sh.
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
        name: "BarTilt"
        when: windowShown

        function makeLayer(id, style, params, extra) {
            const value = Layers.layerV2(id)
            value.common.color = "#ff0000"
            value.common.opacity = 100
            value.styles.bars = style || "classic"
            Object.assign(value.params.bars, params || {})
            return Object.assign(value, extra || {})
        }
        function tiltSpan(start, length, angle, extra) {
            const s = Appearance.newSpan(start, length, "t")
            s.overrides = ["tilt"]; s.appearance.tilt.angle = angle
            return Object.assign(s, extra || {})
        }
        function scene(layers) {
            V2.VisualizerLayersStore.document = JSON.stringify({version:2, nextId:9, order:layers.map(l => l.id), layers:layers})
        }
        function line(changes) { input.visualizerEffect = "linear"; input.visualizerLinear = Object.assign(Geometry.linearDefaults(), changes) }
        function radial() { input.visualizerEffect = "circle" }
        function settle() { wait(200) }
        // Draws the main layer once with fixed responses and returns its segments (x0,y0,x1,y1 per bar).
        function segments(response) {
            const canvas = findChild(spectrum, "spectrumCanvas"), ctx = canvas.getContext("2d")
            const entry = spectrum.entries[0], state = spectrum.stateFor(entry.layer), count = spectrum.resolvedBarCount()
            canvas.drawLayer(ctx, entry.bars, spectrum.geometryCache[entry.layer.id], state.glow, Array(count).fill(.5), Array(count).fill(response === undefined ? .7 : response), state)
            return state.segments.slice()
        }
        function diff(a, b) {
            let n = 0
            for (let y = 0; y < a.height; y += 1) for (let x = 0; x < a.width; x += 1) {
                const d = Math.abs(a.red(x, y) - b.red(x, y)) + Math.abs(a.green(x, y) - b.green(x, y)) + Math.abs(a.blue(x, y) - b.blue(x, y))
                if (d > 0) n++
            }
            return n
        }
        function lit(image) { let n = 0; for (let y = 0; y < image.height; y += 2) for (let x = 0; x < image.width; x += 2) if (image.red(x, y) + image.green(x, y) + image.blue(x, y) > 60) n++; return n }
        function near(a, b, eps) { return Math.abs(a - b) <= (eps === undefined ? 1e-6 : eps) }
        // Signed angle (degrees) from vector (ax, ay) to (bx, by).
        function angle(ax, ay, bx, by) { return Math.atan2(ax * by - ay * bx, ax * bx + ay * by) * 180 / Math.PI }

        function init() {
            stage.width = 400; stage.height = 300
            input.spectrum = Array(96).fill(1000)
            input.visualizerEffect = "linear"
            input.visualizerTestMode = false
            line({edge:"top", inset:0, length:400, height:40, thickness:6, gap:2, count:24})
            scene([makeLayer("main")])
        }

        // Defaults: no key, an explicit default tilt and a 0° tilt span all keep the original path
        // and draw exactly the same pixels in every style, radial and linear, both directions.
        function test_01_defaultsKeepOriginal() {
            for (const mode of ["radial", "linear"]) {
                if (mode === "radial") radial(); else line({edge:"top", inset:0, length:400, height:40, thickness:6, gap:2, count:24})
                for (const [style, params] of [["classic",{}],["rounded",{rounding:100}],["rounded",{rounding:40}],["segmented",{}],["dots",{}],["peaks",{}]]) for (const direction of [1, -1]) {
                    const p = Object.assign({direction:direction}, params)
                    scene([makeLayer("main", style, p)]); settle()
                    const before = grabImage(stage), segA = segments()
                    verify(!spectrum.entries[0].bars.tilted, "sin clave: camino original")
                    for (const extra of [{tilt:{angle:0, pivot:"base", bidirectional:false}}, {colorSpans:[tiltSpan(0, .5, 0)]}]) {
                        scene([makeLayer("main", style, p, extra)]); settle()
                        verify(!spectrum.entries[0].bars.tilted, mode + " " + style + ": valores predeterminados no activan la inclinación")
                        compare(diff(before, grabImage(stage)), 0, mode + " " + style + " dir " + direction + " " + JSON.stringify(extra) + ": píxeles idénticos")
                        compare(JSON.stringify(segments()), JSON.stringify(segA), "segmentos idénticos")
                    }
                }
            }
        }

        // Base pivot: every bar keeps its base point and its length; only its direction turns by
        // exactly the chosen angle (radial figure, outward and inward).
        function test_02_basePivotKeepsBases() {
            radial()
            for (const direction of [1, -1]) {
                scene([makeLayer("main", "classic", {direction:direction})]); settle()
                const ref = segments(), points = spectrum.geometryCache.main, count = spectrum.resolvedBarCount()
                for (const deg of [-180, -135, -90, -35.5, 12, 45, 90, 179.9, 180]) {
                    scene([makeLayer("main", "classic", {direction:direction}, {tilt:{angle:deg}})]); settle()
                    verify(spectrum.entries[0].bars.tilted, "inclinación activa " + deg)
                    const s = segments()
                    let bad = 0
                    for (let i = 0; i < count; ++i) {
                        const o = i * 4, p = points[i]
                        if (!near(s[o], p.x) || !near(s[o + 1], p.y)) bad++
                        const l0 = Math.hypot(ref[o + 2] - ref[o], ref[o + 3] - ref[o + 1]), l1 = Math.hypot(s[o + 2] - s[o], s[o + 3] - s[o + 1])
                        if (!near(l0, l1)) bad++
                        const a = angle(ref[o + 2] - ref[o], ref[o + 3] - ref[o + 1], s[o + 2] - s[o], s[o + 3] - s[o + 1])
                        if (!near(((a - deg + 540) % 360) - 180, 0, 1e-6)) bad++
                    }
                    compare(bad, 0, "dirección " + direction + ", " + deg + "°: bases, longitudes y ángulo exactos")
                }
            }
        }

        // Center pivot keeps each bar's midpoint, tip pivot keeps its tip.
        function test_03_centerAndTipPivots() {
            radial()
            scene([makeLayer("main", "classic", {})]); settle()
            const ref = segments(), count = spectrum.resolvedBarCount()
            for (const pivot of ["center", "tip"]) {
                scene([makeLayer("main", "classic", {}, {tilt:{angle:60, pivot:pivot}})]); settle()
                const s = segments()
                let bad = 0
                for (let i = 0; i < count; ++i) {
                    const o = i * 4
                    if (pivot === "center" && (!near((s[o] + s[o + 2]) / 2, (ref[o] + ref[o + 2]) / 2) || !near((s[o + 1] + s[o + 3]) / 2, (ref[o + 1] + ref[o + 3]) / 2))) bad++
                    if (pivot === "tip" && (!near(s[o + 2], ref[o + 2]) || !near(s[o + 3], ref[o + 3]))) bad++
                }
                compare(bad, 0, pivot + ": punto de giro conservado")
            }
        }

        // Bidirectional: centred on the base (figures) or on the band centre (lines), same total length.
        function test_04_bidirectional() {
            radial()
            scene([makeLayer("main", "classic", {})]); settle()
            const ref = segments(), points = spectrum.geometryCache.main, count = spectrum.resolvedBarCount()
            scene([makeLayer("main", "classic", {}, {tilt:{bidirectional:true}})]); settle()
            let s = segments(), bad = 0
            for (let i = 0; i < count; ++i) {
                const o = i * 4, p = points[i]
                if (!near((s[o] + s[o + 2]) / 2, p.x) || !near((s[o + 1] + s[o + 3]) / 2, p.y)) bad++
                if (!near(Math.hypot(s[o + 2] - s[o], s[o + 3] - s[o + 1]), Math.hypot(ref[o + 2] - ref[o], ref[o + 3] - ref[o + 1]))) bad++
            }
            compare(bad, 0, "figura: centrada en la base y con la misma longitud total")
            // Top line, band of 40 px from y = 0: bars centred at y = 20.
            line({edge:"top", inset:0, length:400, height:40, thickness:6, gap:2, count:24})
            scene([makeLayer("main", "classic", {}, {tilt:{bidirectional:true}})]); settle()
            s = segments(.4); bad = 0
            for (let i = 0; i < 24; ++i) if (!near((s[i * 4 + 1] + s[i * 4 + 3]) / 2, 20, .01)) bad++
            compare(bad, 0, "línea: centrada en la banda")
            const image = grabImage(stage)
            verify(image.red(Math.round(8.33), 20) > 200 && image.red(Math.round(8.33), 2) < 40, "se dibuja en el centro de la banda, no en el borde")
        }

        // Lines: inward growth with the base pivot keeps the far side of the band as the base.
        function test_05_lineBases() {
            line({edge:"top", inset:0, length:400, height:40, thickness:6, gap:2, count:24})
            const points = () => spectrum.geometryCache.main
            for (const direction of [1, -1]) {
                scene([makeLayer("main", "classic", {direction:direction}, {tilt:{angle:30}})]); settle()
                const s = segments(.5), p = points()
                let bad = 0
                for (let i = 0; i < 24; ++i) {
                    const o = i * 4
                    if (direction === 1 && (!near(s[o], p[i].x) || !near(s[o + 1], p[i].y))) bad++
                    if (direction === -1 && (!near(s[o + 2], p[i].x + p[i].nx * 40, 1e-6) || !near(s[o + 3], p[i].y + p[i].ny * 40, 1e-6))) bad++
                }
                compare(bad, 0, "dirección " + direction + ": la base no se mueve")
            }
        }

        // Spans: per-span angles with priority, disabled spans ignored, cuts still hide bars, and a
        // tilt-only span neither switches to the styled renderer nor changes any colour.
        function test_06_spans() {
            radial()
            const a = tiltSpan(0, .5, 30), b = tiltSpan(.25, .5, -45)
            scene([makeLayer("main", "classic", {}, {colorSpans:[b, a]})]); settle()
            const t = Tilt.compile(spectrum.entries[0].bars, 140, spectrum.geometryCache.main)
            verify(near(t.sin[10], Math.sin(30 * Math.PI / 180)), "barra 10 sólo en el tramo de 30°")
            verify(near(t.sin[50], Math.sin(-45 * Math.PI / 180)), "barra 50 en ambos: gana el primero (−45°)")
            verify(near(t.sin[120], 0) && t.source[120] === -1, "barra 120 conserva la inclinación de la capa")
            verify(!spectrum.entries[0].bars.styled, "un tramo sólo de inclinación no activa la apariencia avanzada")
            scene([makeLayer("main", "classic", {}, {colorSpans:[Object.assign(Layers.copy(a), {enabled:false})]})]); settle()
            verify(!spectrum.entries[0].bars.tilted, "tramo desactivado ignorado")
            const cut = makeLayer("main", "classic", {}, {tilt:{angle:40}})
            cut.cuts = {baseVisible:true, intervals:[{start:0, length:.25, visible:false}]}
            scene([cut]); settle()
            const s = segments()
            verify(s[0] === 0 && s[1] === 0 && s[2] === 0 && s[3] === 0 && s[4 * 100 + 2] !== 0, "los recortes prevalecen")
            // Colours: adding a tilt-only span first does not shift palettes or random seeds.
            const look = Appearance.defaults(); look.color.mode = "random"
            const paint = Appearance.newSpan(.5, .3, "p"); paint.appearance.color.mode = "palette"; paint.appearance.color.palette.order = "random"
            const layer = makeLayer("main", "classic", {}, {appearance:look, colorSpans:[paint]})
            const withTilt = makeLayer("main", "classic", {}, {appearance:look, colorSpans:[tiltSpan(0, 1, 20), paint]})
            const points = spectrum.geometryCache.main
            const c0 = Appearance.compile(Layers.barStyle(layer), 140, points, null, {interval:0, beat:0})
            const c1 = Appearance.compile(Layers.barStyle(withTilt), 140, points, null, {interval:0, beat:0})
            compare(JSON.stringify(c1.color), JSON.stringify(c0.color), "colores idénticos con un tramo de inclinación delante")
        }

        function test_07_validationAndRoundTrip() {
            const ok = Layers.readV2({version:2, nextId:9, order:["main"], layers:[makeLayer("main", "classic", {}, {tilt:{angle:-12.5}, colorSpans:[tiltSpan(.1, .2, 33)]})]})
            compare(JSON.stringify(ok.layers[0].tilt), JSON.stringify({angle:-12.5, pivot:"base", bidirectional:false}), "valores parciales completados")
            compare(ok.layers[0].colorSpans[0].appearance.tilt.angle, 33, "ángulo del tramo")
            const again = Layers.readV2(JSON.parse(JSON.stringify(ok)))
            compare(JSON.stringify(again), JSON.stringify(ok), "ida y vuelta estable (exportar/importar)")
            const plain = Layers.readV2({version:2, nextId:9, order:["main"], layers:[makeLayer("main")]})
            verify(plain.layers[0].tilt === undefined, "un documento antiguo no recibe la clave")
            for (const bad of [{angle:180.5}, {angle:-181}, {angle:"10"}, {angle:NaN}, {pivot:"middle"}, {bidirectional:"yes"}, [], "x"]) {
                let failed = false
                try { Layers.readV2({version:2, nextId:9, order:["main"], layers:[makeLayer("main", "classic", {}, {tilt:bad})]}) } catch (e) { failed = true }
                verify(failed, "se rechaza " + JSON.stringify(bad))
            }
            let failed = false
            const badSpan = tiltSpan(0, .5, 0); badSpan.appearance.tilt.angle = 200
            try { Layers.readV2({version:2, nextId:9, order:["main"], layers:[makeLayer("main", "classic", {}, {colorSpans:[badSpan]})]}) } catch (e) { failed = true }
            verify(failed, "se rechaza un tramo fuera de rango")
        }

        // Every style, with and without the advanced look (outline, neon, base→tip gradient, glow),
        // draws without errors and differs from the untilted image.
        function test_08_allStylesAndLooks() {
            radial()
            const looks = [null, (() => { const a = Appearance.defaults(); a.stroke.enabled = true; a.neon.enabled = true; return a })(),
                (() => { const a = Appearance.defaults(); a.color.mode = "gradient"; a.color.gradient.type = "bar"; a.stroke.enabled = true; a.stroke.source = "bar"; return a })()]
            for (const [style, params] of [["classic",{}],["rounded",{rounding:100}],["rounded",{rounding:40}],["segmented",{}],["dots",{}],["peaks",{}]]) for (const look of looks) for (const pivot of ["base", "center", "tip"]) {
                const glow = {glowEnabled:true, glow:4, glowIntensity:60}
                const extra = look ? {appearance:look} : {}
                scene([makeLayer("main", style, Object.assign({}, params, glow), extra)]); settle()
                const before = grabImage(stage)
                scene([makeLayer("main", style, Object.assign({}, params, glow), Object.assign({tilt:{angle:50, pivot:pivot, bidirectional:pivot === "center"}}, extra))]); settle()
                const after = grabImage(stage)
                verify(lit(after) > 40, style + (look ? " avanzado" : "") + " " + pivot + ": dibuja barras")
                // Dots only draw the tip, which the tip pivot keeps in place by definition.
                if (style !== "dots" || pivot !== "tip") verify(diff(before, after) > 100, style + (look ? " avanzado" : "") + " " + pivot + ": la inclinación cambia la imagen")
            }
        }

        // Desktop handle anchor: a base point of a visible bar without its own span tilt.
        function test_09_handleAnchor() {
            radial()
            const layer = makeLayer("main", "classic", {}, {tilt:{angle:25}, colorSpans:[tiltSpan(0, .5, 70)]})
            layer.cuts = {baseVisible:true, intervals:[{start:.5, length:.1, visible:false}]}
            scene([layer]); settle()
            const h = spectrum.tiltHandle("main"), p = spectrum.geometryCache.main[h.index]
            verify(h && near(h.x, p.x) && near(h.y, p.y) && h.angle === 25, "anclado en una base con el ángulo de la capa")
            verify(spectrum.cutCache.main.mask[h.index] && h.index / 140 >= .6, "barra visible y fuera del tramo con inclinación propia: " + h.index)
            compare(spectrum.tiltHandle("nope"), null, "capa inexistente")
        }

        // JS cost of drawing one frame (192 bars on full edges) with and without inclination.
        function test_10_drawCost() {
            stage.width = 1920; stage.height = 1080
            line({span:"sides", sides:{top:true,right:true,bottom:true,left:true}, edge:"top", inset:0, height:80, thickness:6, gap:3, count:192})
            const canvas = findChild(spectrum, "spectrumCanvas"), ctx = canvas.getContext("2d"), report = []
            const look = Appearance.defaults(); look.stroke.enabled = true
            for (const [name, extra, style] of [["original", {}, "rounded"], ["inclinada 30°", {tilt:{angle:30}}, "rounded"], ["tramos 4×", {colorSpans:[tiltSpan(0,.25,10),tiltSpan(.25,.25,-10),tiltSpan(.5,.25,40),tiltSpan(.75,.25,-40)]}, "rounded"],
                    ["bidireccional extremo", {tilt:{angle:15, pivot:"tip", bidirectional:true}}, "rounded"], ["avanzada", {appearance:look}, "rounded"], ["avanzada inclinada", {appearance:look, tilt:{angle:30}}, "rounded"]]) {
                scene([makeLayer("main", style, {}, extra)]); settle()
                const entry = spectrum.entries[0], state = spectrum.stateFor(entry.layer)
                const run = () => canvas.drawLayer(ctx, entry.bars, spectrum.geometryCache.main, state.glow, Array(192).fill(.5), Array(192).fill(.7), state)
                run()
                const start = Date.now(); for (let k = 0; k < 200; ++k) run()
                report.push(name + " " + ((Date.now() - start) / 200).toFixed(3) + " ms")
            }
            console.log("COSTE_INCLINACION " + report.join(" · "))
            verify(true)
        }
    }
}
