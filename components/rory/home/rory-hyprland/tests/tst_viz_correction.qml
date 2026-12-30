import QtQuick
import QtTest
import "GeometryEngine.js" as Geometry
import "AudioLayers.js" as Layers
import "visualizer-layers" as V2

// Reproductions for the Codex audit of the audio visualizer (AUDITORIA-CODEX-VISUALIZADOR-AUDIO.md).
// The same file runs against the original tree and the corrected tree: tests that use functions
// which do not exist yet fail with a TypeError on the original, which is the expected "before".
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

    Component { id: previewComponent; CutPreview {} }
    QtObject { id: dummyController; function beginTransaction(){} function endTransaction(){} }

    TestCase {
        name: "VizCorrection"
        when: windowShown

        function makeLayer(id, style, color, params, common) {
            const value = Layers.layerV2(id)
            value.common.color = color || "#ff0000"
            value.common.opacity = 100
            value.styles.bars = style || "classic"
            Object.assign(value.params.bars, params || {})
            Object.assign(value.common, common || {})
            return value
        }
        function scene(layers) {
            V2.VisualizerLayersStore.document = JSON.stringify({version:2, nextId:9, order:layers.map(l => l.id), layers:layers})
        }
        function line(changes) {
            input.visualizerLinear = Object.assign(Geometry.linearDefaults(), changes)
        }
        function reds(threshold) {
            const image = grabImage(stage), result = []
            for (let y = 0; y < image.height; ++y)
                for (let x = 0; x < image.width; ++x) {
                    const r = image.red(x, y)
                    if (r > (threshold || 100) && image.green(x, y) < 60 && image.blue(x, y) < 60) result.push({x:x, y:y, r:r})
                }
            return result
        }
        function rangeY(points) {
            let min = Infinity, max = -Infinity
            for (const p of points) { min = Math.min(min, p.y); max = Math.max(max, p.y) }
            return {min:min, max:max}
        }
        function settle() { wait(250) }

        function init() {
            stage.width = 400; stage.height = 300
            input.spectrum = Array(96).fill(1000)
            input.visualizerEffect = "linear"
            input.visualizerTestMode = false
            input.barSilenceOpacity = 1
            input.visualizerBarCount = 140
            scene([makeLayer("main")])
        }

        // VIZ-03: the layer direction must change the linear branch that draws.
        function test_01_linearLayerDirection() {
            line({edge:"free", direction:"horizontal", x:50, y:50, length:200, height:60, thickness:4, gap:2, count:24})
            input.spectrum = Array(96).fill(0)
            scene([makeLayer("main", "classic", "#ff0000", {direction:1})])
            settle()
            const down = rangeY(reds())
            scene([makeLayer("main", "classic", "#ff0000", {direction:-1})])
            settle()
            const up = rangeY(reds())
            verify(down.max < 130, "direction 1 grows from the base line at y=120: " + JSON.stringify(down))
            verify(up.min > 170, "direction -1 grows from the far side of the band (y=180) back toward it: " + JSON.stringify(up))
        }

        // VIZ-04: a 1 px band must not paint the 3 px minimum.
        function test_02_depthOnePixel() {
            line({edge:"free", direction:"horizontal", x:50, y:50, length:200, height:1, thickness:4, gap:2, count:24})
            input.spectrum = Array(96).fill(0)
            settle()
            const r = rangeY(reds(60))
            verify(r.max - r.min <= 1, "a 1 px band paints at most two antialiased rows: " + JSON.stringify(r))
        }

        // VIZ-04: impossible thickness/separation combinations never overlap bars.
        function test_03_impossibleCombinations() {
            for (const [length, count, thickness, gap] of [[24,384,100,100],[24,384,1,0],[4096,24,100,0],[895,83,54,4]]) {
                const config = Object.assign(Geometry.linearDefaults(), {edge:"top", length:length, count:count, thickness:thickness, gap:gap})
                const layout = Geometry.linearLayout(config, 1920, 1080, count)
                const m = Geometry.linearMetrics(config, layout.frame, 1, false)
                verify(m.width <= m.cell + 1e-9 && m.width > 0, "width within its cell " + JSON.stringify(m))
                verify(Math.abs(m.width + m.gap - m.cell) < 1e-9, "width + separation = cell")
                if (m.cell - gap >= .25) compare(m.gapLimited, false)
            }
            const saved = Object.assign(Geometry.linearDefaults(), {edge:"left", length:895, count:83, thickness:54, gap:4})
            const m = Geometry.linearMetrics(saved, Geometry.linearLayout(saved, 1920, 1080, 83).frame, 1, false)
            fuzzyCompare(m.width, 895 / 83 - 4, 1e-9, "the saved composition keeps its 6.78 px effective thickness")
            verify(m.thicknessLimited, "the reduction from 54 px is reported")
        }

        // VIZ-04: round caps stay inside [0, height] instead of overflowing by half the width.
        function test_04_roundCapsInsideBand() {
            line({edge:"top", inset:0, length:240, height:40, thickness:10, gap:2, count:24})
            scene([makeLayer("main", "rounded", "#ff0000", {rounding:100, intensity:100, sensitivity:100})])
            settle()
            const r = rangeY(reds())
            verify(r.max <= 40, "round caps stay inside the 40 px band: " + JSON.stringify(r))
            verify(r.min <= 1, "and still start at the edge: " + JSON.stringify(r))
        }

        // VIZ-04: peak markers share the body's response ceiling.
        function test_05_peaksCeiling() {
            line({edge:"top", inset:0, length:240, height:40, thickness:6, gap:2, count:24})
            scene([makeLayer("main", "peaks", "#ff0000", {sensitivity:250})])
            settle()
            const r = rangeY(reds())
            verify(r.max <= 41, "peak markers never pass the maximum height: " + JSON.stringify(r))
        }

        function coverage(points, side, depthFromEdge) {
            const hits = {}, w = stage.width, h = stage.height
            for (const p of points) {
                if (side === "top" && p.y === depthFromEdge) hits[p.x] = true
                if (side === "bottom" && p.y === h - 1 - depthFromEdge) hits[p.x] = true
                if (side === "left" && p.x === depthFromEdge) hits[p.y] = true
                if (side === "right" && p.x === w - 1 - depthFromEdge) hits[p.y] = true
            }
            const keys = Object.keys(hits).map(Number)
            return {first: Math.min(...keys), last: Math.max(...keys), n: keys.length}
        }

        // VIZ-01: four full edges from the real surface size, mitred corners, no overlaps.
        function test_06_fullEdges() {
            for (const [w, h] of [[400,300],[640,360],[300,500]]) {
                stage.width = w; stage.height = h
                line({span:"sides", sides:{top:true,right:true,bottom:true,left:true}, edge:"top", inset:0, height:20, thickness:6, gap:2, count:160})
                scene([makeLayer("main", "classic", "#ff0000", {}, {opacity:50})])
                settle()
                const points = reds(40)
                for (const side of ["top","right","bottom","left"]) {
                    const c = coverage(points, side, 10), along = side === "top" || side === "bottom" ? w : h
                    verify(c.n > along * .35 && c.first <= 20 && c.last >= along - 21, side + " covered end to end at " + w + "x" + h + ": " + JSON.stringify(c))
                }
                const overlapped = points.filter(p => p.r > 170).length
                compare(overlapped, 0, "no pixel is painted by two bars (corners mitred) at " + w + "x" + h)
            }
        }

        // VA-05 in pixels: on extreme aspect ratios every selected side is drawn.
        function test_06b_extremeSurfaces() {
            for (const [w, h] of [[4000,100],[100,4000]]) {
                stage.width = w; stage.height = h
                line({span:"sides", sides:{top:true,right:true,bottom:true,left:true}, edge:"top", inset:0, height:20, thickness:6, gap:2, count:24})
                scene([makeLayer("main")])
                settle()
                const points = reds()
                const band = {top:p => p.y < 20 && p.x > 20 && p.x < w - 20, bottom:p => p.y >= h - 20 && p.x > 20 && p.x < w - 20,
                              left:p => p.x < 20 && p.y > 20 && p.y < h - 20, right:p => p.x >= w - 20 && p.y > 20 && p.y < h - 20}
                for (const side of ["top","right","bottom","left"])
                    verify(points.some(band[side]), side + " drawn at " + w + "x" + h)
            }
        }

        // Partial compositions stay possible: only the selected edges are drawn.
        function test_07_partialEdges() {
            line({span:"sides", sides:{left:true, right:true}, edge:"left", inset:0, height:20, thickness:6, gap:2, count:80})
            settle()
            const points = reds()
            const left = coverage(points, "left", 10), right = coverage(points, "right", 10)
            verify(left.first <= 14 && left.last >= 285 && right.first <= 14 && right.last >= 285, "left and right edges complete: " + JSON.stringify([left, right]))
            verify(!points.some(p => p.x > 40 && p.x < 360), "nothing drawn away from the selected edges")
        }

        // VIZ-01 / VA-05: geometry contract over sizes, orientations, counts, insets and every
        // non-empty combination of sides. Every selected side is represented, the rest of the count
        // follows side length, numbering is path order, and no two bars overlap (corners mitred).
        function rects(layout, metrics) {
            return layout.points.map(p => {
                const w = metrics.width, len = Math.max(0, Math.min(metrics.depth, p.limit === undefined ? Infinity : p.limit - w / 2))
                const tx = -p.ny, ty = p.nx
                return {side:p.side, len:len, c:[[p.x - tx*w/2, p.y - ty*w/2], [p.x + tx*w/2, p.y + ty*w/2],
                        [p.x + tx*w/2 + p.nx*len, p.y + ty*w/2 + p.ny*len], [p.x - tx*w/2 + p.nx*len, p.y - ty*w/2 + p.ny*len]]}
            })
        }
        function overlap(a, b) {                     // separating axis test, touching is not overlap
            for (const poly of [a.c, b.c]) for (let i = 0; i < 4; ++i) {
                const p = poly[i], q = poly[(i + 1) % 4], ax = q[1] - p[1], ay = p[0] - q[0]
                const pa = a.c.map(v => v[0]*ax + v[1]*ay), pb = b.c.map(v => v[0]*ax + v[1]*ay)
                if (Math.max(...pa) <= Math.min(...pb) + 1e-6 || Math.max(...pb) <= Math.min(...pa) + 1e-6) return false
            }
            return a.len > 1e-6 && b.len > 1e-6
        }
        function test_08_edgeGeometryMatrix() {
            const names = ["top","right","bottom","left"]
            let cases = 0
            for (const [w, h] of [[1920,1080],[2560,1440],[3440,1440],[4000,100],[100,4000],[1080,1920],[1280,720]])
            for (const count of [24, 83, 384])
            for (const [thickness, gap, inset] of [[5,3,0],[100,0,0],[5,3,40]])
            for (let mask = 1; mask < 16; ++mask) {
                const sides = {}; names.forEach((n, k) => sides[n] = !!(mask & (1 << k)))
                const config = Object.assign(Geometry.linearDefaults(), {span:"sides", sides:sides, edge:"top", inset:inset, height:347, count:count, thickness:thickness, gap:gap})
                const layout = Geometry.linearLayout(config, w, h, count), m = Geometry.linearMetrics(config, layout.frame, 1, false)
                const selected = names.filter(n => sides[n])
                compare(layout.points.length, count, "effective count = requested at " + w + "x" + h)
                const per = {}; selected.forEach(n => per[n] = 0); layout.points.forEach(p => per[p.side]++)
                // Every side spans the full screen edge; the inset only moves its base line inward.
                const length = n => n === "top" || n === "bottom" ? w : h
                const usable = selected.reduce((a, n) => a + length(n), 0)
                for (const n of selected) {
                    verify(per[n] >= 1, n + " represented at " + w + "x" + h + " " + JSON.stringify(per))
                    verify(Math.abs(per[n] - 1 - (count - selected.length) * length(n) / usable) < 1, "proportional share " + JSON.stringify(per))
                }
                for (let i = 0; i < count; ++i) compare(layout.points[i].t, i / count)
                const along = q => q.side === "top" || q.side === "bottom" ? q.x : q.y
                const base = q => ({top:q.y, bottom:h - q.y, left:q.x, right:w - q.x})[q.side]
                for (const n of selected) {
                    const qs = layout.points.filter(q => q.side === n), step = length(n) / per[n], a = qs.map(along)
                    verify(Math.min(...a) <= step / 2 + 1e-6 && Math.max(...a) >= length(n) - step / 2 - 1e-6, "full coverage on " + n + " at " + w + "x" + h + " inset " + inset)
                    verify(qs.every(q => Math.abs(base(q) - layout.frame.inset) < 1e-6), "base line at the inset on " + n)
                }
                // Useful length: a bar in the middle of each side can grow to the band or half the side.
                const r = rects(layout, m)
                for (const n of selected) {
                    const best = Math.max(...layout.points.filter(q => q.side === n).map(q => q.limit === undefined ? Infinity : q.limit))
                    verify(Math.max(...r.filter(x => x.side === n).map(x => x.len)) >= Math.min(layout.frame.depth, best / 2) - 1e-6 && best >= 1, "useful length on " + n + " at " + w + "x" + h)
                }
                // Neighbours on a side; across sides only bars near a joined corner can meet
                // (opposite sides are limited to half the surface).
                for (let i = 0; i < r.length; ++i) {
                    const j = (i + 1) % r.length
                    if (j !== i && overlap(r[i], r[j])) fail("bars " + i + " and " + j + " overlap at " + w + "x" + h + " sides " + selected + " count " + count)
                }
                const near = r.filter((x, i) => { const q = layout.points[i], L = q.side === "top" || q.side === "bottom" ? w : h, s = q.side === "top" || q.side === "bottom" ? q.x : q.y
                    return Math.min(s, L - s) < layout.frame.inset + layout.frame.depth + m.width })
                for (let i = 0; i < near.length; ++i) for (let j = i + 1; j < near.length; ++j)
                    if (near[i].side !== near[j].side && overlap(near[i], near[j])) fail("corner overlap at " + w + "x" + h + " sides " + selected + " count " + count)
                verify((!(sides.top && sides.bottom) || layout.frame.depth <= h / 2) && (!(sides.left && sides.right) || layout.frame.depth <= w / 2), "opposite sides never collide")
                cases++
            }
            compare(cases, 7 * 3 * 3 * 15)
            // Codex VA-05 reproduction: 4000x100, 24 bars, four sides, inset 0.
            const va05 = Geometry.linearLayout(Object.assign(Geometry.linearDefaults(), {span:"sides", sides:{top:true,right:true,bottom:true,left:true}, inset:0, count:24}), 4000, 100, 24)
            compare(JSON.stringify(va05.frame.allocation), JSON.stringify({top:11,right:1,bottom:11,left:1}))
        }

        // VIZ-05: the cut editor uses the renderer's count, path and indices.
        function test_09_cutEditorMatchesRenderer() {
            line({edge:"left", direction:"horizontal", x:37, y:60, inset:40, length:250, height:80, thickness:54, gap:4, count:83})
            const main = makeLayer("main", "classic", "#ff0000", {}, {x:-30, y:15, rotation:0, normalOffset:5})
            const second = makeLayer("layer-7", "classic", "#00ff00", {}, {x:300, y:15, rotation:-180})
            scene([second, main])
            settle()
            for (const target of [main, second]) {
                const preview = previewComponent.createObject(stage, {settings:input, sourceSettings:input, layerData:target, controller:dummyController,
                                                                   surfaceWidth:stage.width, surfaceHeight:stage.height, width:300, height:300})
                compare(preview.count, 83, "same count as the renderer (not visualizerBarCount=140)")
                const drawn = spectrum.geometryCache[target.id]
                compare(preview.sourcePoints.length, drawn.length)
                for (const k of [0, 41, 70, 82]) {
                    fuzzyCompare(preview.sourcePoints[k].x, drawn[k].x, 1e-6)
                    fuzzyCompare(preview.sourcePoints[k].y, drawn[k].y, 1e-6)
                    compare(preview.nearest(preview.points[k].x, preview.points[k].y), k, "clicking bar k selects index k")
                }
                preview.destroy()
            }
        }

        // VIZ-07: downsampling keeps narrow peaks; upsampling is unchanged.
        function test_10_resampling() {
            const values = Array(96).fill(0); values[5] = 1000
            let best = 0
            for (let i = 0; i < 24; ++i) best = Math.max(best, spectrum.sampleLevel(values, i, 24))
            verify(best > .99, "a single-band peak survives 96→24: " + best)
            const ramp = Array.from({length:96}, (_, i) => i * 10)
            for (const i of [0, 33, 77, 139]) {
                const position = i * 95 / 139, lo = Math.floor(position), hi = Math.min(95, lo + 1)
                fuzzyCompare(spectrum.sampleLevel(ramp, i, 140), (ramp[lo] * (1 - (position - lo)) + ramp[hi] * (position - lo)) / 1000, 1e-9)
            }
        }

        // VIZ-09: global attack/release no longer depends on how often the timer fires.
        function test_11_frameRateIndependence() {
            line({edge:"top", count:24})
            const count = 24
            spectrum.smoothedLevels = Array(count).fill(0); spectrum.levelScratch = []
            spectrum.advance(.032)
            const once = spectrum.smoothedLevels[3]
            spectrum.smoothedLevels = Array(count).fill(0); spectrum.levelScratch = []
            spectrum.advance(.016); spectrum.advance(.016)
            const twice = spectrum.smoothedLevels[3]
            fuzzyCompare(once, twice, 1e-9, "one 32 ms step equals two 16 ms steps")
        }

        // VIZ-09: bars fully hidden by silence stop the frame loop.
        function test_12_timerStopsWhenHidden() {
            line({edge:"top", count:24})
            settle()
            input.barSilenceOpacity = 0
            wait(80)
            const before = spectrum.lastTick
            wait(250)
            compare(spectrum.lastTick, before, "no animation steps while every layer is hidden by silence")
            input.barSilenceOpacity = 1
            tryVerify(() => spectrum.lastTick !== before, 1000, "resumes when the bars come back")
        }

        // VIZ-06: rotation across ±180° is a small turn, not a 358° jump.
        function test_13_rotationHelpers() {
            const deg = Math.PI / 180
            fuzzyCompare(Geometry.angleStep(179 * deg, -179 * deg), 2, 1e-9)
            fuzzyCompare(Geometry.angleStep(-179 * deg, 179 * deg), -2, 1e-9)
            compare(Geometry.wrapDegrees(181), -179)
            compare(Geometry.wrapDegrees(180), 180)
            compare(Geometry.wrapDegrees(-180), -180)
        }

        // VIZ-08: partial linear data migrates missing fields; invalid data is rejected everywhere.
        function test_14_linearPartialConfig() {
            const partial = Geometry.linearConfig('{"edge":"left","direction":"vertical"}')
            verify(partial !== null, "partial data is migrated with defaults")
            compare(partial.edge, "left"); compare(partial.count, 96)
            compare(Geometry.linearConfig('{"edge":"diagonal"}'), null)
            compare(Geometry.linearConfig('{"edge":"top","count":24.5}'), null)
            compare(Geometry.linearConfig('{"span":"sides","sides":{}}'), null, "at least one edge")
            verify(Geometry.linearParse('{"edge":"diagonal"}').error.length > 0, "the reason is reported")
            const old = '{"direction":"horizontal","edge":"left","x":37.04,"y":60.15,"inset":458.15,"length":895,"height":347,"thickness":54,"gap":4,"count":83}'
            compare(JSON.stringify(Geometry.linearConfig(old)), JSON.stringify(JSON.parse(old)), "stored v1 data is read unchanged")
        }

        // Existing composition: the linear geometry is unchanged for direction 1 (the stored default).
        function test_15_savedGeometryUnchanged() {
            const config = JSON.parse('{"direction":"horizontal","edge":"left","x":37.04611280487805,"y":60.158361486486484,"inset":458.15234375,"length":895,"height":347,"thickness":54,"gap":4,"count":83}')
            for (const common of [{x:-462.2, y:75, scale:1, rotation:0, normalOffset:5}, {x:1462, y:75, scale:1, rotation:-180, normalOffset:0}]) {
                const points = Layers.lineGeometry(config, 1920, 1080, 83, common).points
                // Original formulas (linearFrame + linearPoints + transformV2 around the line centre).
                const frame = Geometry.linearFrame(config, 1920, 1080), raw = Geometry.linearPoints(frame, 83)
                const old = Layers.transformV2(raw, frame.base, frame.start + frame.length / 2, 1, common)
                for (let i = 0; i < 83; ++i) { fuzzyCompare(points[i].x, old[i].x, 1e-9); fuzzyCompare(points[i].y, old[i].y, 1e-9) }
            }
        }

        // Every layer keeps its own number of bars, in both modes; a layer without one uses the base.
        function test_16_countPerLayer_data() { return [{tag:"linear", base:96}, {tag:"radial", base:140}] }
        function test_16_countPerLayer(data) {
            input.visualizerEffect = data.tag
            line({edge:"top", length:380, height:60, count:96})
            const main = makeLayer("main", "peaks", "#ff0000", {glowEnabled:true, temporal:40}), other = makeLayer("layer-7", "classic", "#00ff00", {glowEnabled:true})
            const wave = makeLayer("layer-8", "classic", "#0000ff"); wave.type = "waves"
            scene([main, other, wave]); wait(300)
            const before = JSON.stringify([spectrum.geometryCache["layer-7"], spectrum.geometryCache["layer-8"]])
            compare(spectrum.geometryCache.main.length, data.base)
            main.counts = {}; main.counts[data.tag] = 300
            scene([main, other, wave]); wait(300)
            compare(spectrum.geometryCache.main.length, 300)
            compare(JSON.stringify([spectrum.geometryCache["layer-7"], spectrum.geometryCache["layer-8"]]), before, "the other layers do not move")
            compare(spectrum.stateFor(main).glow.length, 300)
            compare(spectrum.stateFor(main).peaks.length, 300)
            compare(spectrum.stateFor(main).levels.length, 300)
            compare(spectrum.stateFor(other).glow.length, data.base)
            compare(spectrum.levelSets[300].levels.length, 300)
            fuzzyCompare(spectrum.levelSets[300].levels[150], 1, .05)
            verify(reds(120).length > 0, "the layer with its own count is drawn")
            // The other mode's count is not touched by this one.
            compare(Geometry.effectiveCount({visualizerEffect:data.tag === "linear" ? "radial" : "linear", visualizerBarCount:140, visualizerLinear:input.visualizerLinear}, main), data.tag === "linear" ? 140 : 96)
            // Back to the base: nothing is left over from the extra count.
            delete main.counts; scene([main, other, wave]); wait(200)
            compare(spectrum.geometryCache.main.length, data.base)
            compare(Object.keys(spectrum.levelSets).length, 0)
            for (const bad of [23, 385, 50.5, "80"]) {
                const broken = makeLayer("main"); broken.counts = {radial:bad}
                let failed = false
                try { Layers.readV2({version:2, order:["main"], layers:[broken]}) } catch (_) { failed = true }
                verify(failed, "rejects " + bad)
            }
        }
    }
}
