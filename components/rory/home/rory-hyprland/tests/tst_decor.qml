import QtQuick
import QtTest
import "DecorKit.js" as Kit

// Pure model of the universal decoration system (decor/DecorKit.js).
TestCase {
    name: "DecorKit"

    function test_everyMotifGeneratesValidPaths() {
        const ids = Kit.motifIds()
        verify(ids.length >= 50, "catalog has " + ids.length + " motifs")
        for (const id of ids) {
            for (const aspect of [0, 3, 9]) {
                const m = Kit.motif(id, {aspect: aspect, seed: 5})
                verify(m !== null, id)
                verify(m.parts.length > 0, id + " has parts")
                verify(m.w > 0 && m.h > 0, id + " size")
                for (const p of m.parts) {
                    verify(/^M /.test(p.d), id + " path starts with M: " + p.d.slice(0, 20))
                    verify(!/NaN|undefined|Infinity/.test(p.d), id + " path is finite")
                    verify(Kit.roles.includes(p.role), id + " role " + p.role)
                    verify(p.order >= 0 && p.order <= 1, id + " order")
                }
            }
        }
    }

    function test_stretchableMotifsFollowAspect() {
        const short = Kit.motif("vines.vine", {aspect: 2})
        const long = Kit.motif("vines.vine", {aspect: 10})
        verify(long.w > short.w * 3, "vine grows with the length")
        compare(Kit.motif("roses.rose", {aspect: 10}).w, 100)
    }

    function test_emptyDocumentChangesNothing() {
        const doc = Kit.normalizeDocument("")
        for (const id of Kit.componentIds) compare(doc.components[id].layers.length, 0, id)
        compare(doc.performance.profile, "quality")
        compare(doc.performance.auto.battery, "none")
        compare(Kit.normalizeDocument("{\"bogus\":1}").components.rorybar.layers.length, 0)
    }

    function test_layerNormalization() {
        const l = Kit.normalizeLayer({motif: "nope.nope", count: 999, size: -5, colors: {primary: "#ABCDEF", accent: "red"},
            entry: {type: "explode", duration: 99999}, ambient: {type: "spin", speed: 2}})
        compare(l.motif, "filigree.flourish")
        compare(l.count, 24)
        compare(l.size, 4)
        compare(l.colors.primary, "#abcdef")
        verify(l.colors.accent === undefined)
        compare(l.entry.type, "fade")
        compare(l.entry.duration, 4000)
        compare(l.ambient.type, "spin")
        const p = Kit.normalizeLayer({kind: "particles", particle: {count: 500, sprite: "evil", flow: "orbit"}})
        compare(p.kind, "particles")
        compare(p.particle.count, 120)
        compare(p.particle.flow, "orbit")
        compare(p.particle.sprite, "sakura.petal")
    }

    function test_roundTripKeepsLayersAndProfiles() {
        const doc = Kit.emptyDocument()
        doc.components.rorybar.layers = Kit.comboLayers("gothic-garden", "rorybar")
        doc.profiles["Mi jardín"] = {components: {rorybar: doc.components.rorybar}, created: 1}
        doc.activeProfile = "Mi jardín"
        doc.imports = [{id: "abc", name: "Logo", file: "abc.svg", width: 10, height: 20}, {id: "../x", file: "../../etc/passwd"}]
        const back = Kit.normalizeDocument(Kit.serialize(doc))
        compare(back.components.rorybar.layers.length, 3)
        compare(back.components.rorybar.layers[2].kind, "particles")
        compare(back.activeProfile, "Mi jardín")
        compare(back.imports.length, 1, "unsafe import entries are dropped")
        compare(back.imports[0].kind, "svg")
    }

    function test_combosAdaptToEveryComponent() {
        for (const combo of Kit.combos) {
            for (const component of Kit.componentIds) {
                const layers = Kit.comboLayers(combo.id, component)
                verify(layers.length > 0, combo.id + " for " + component)
                for (const layer of layers) {
                    const m = layer.kind === "particles" ? {w: 10, h: 10} : Kit.motif(layer.motif, {aspect: layer.aspect})
                    for (const i of Kit.instances(layer, 600, 44, m.w, m.h))
                        verify(isFinite(i.x + i.y + i.w + i.h + i.rotation), combo.id + " instance is finite")
                }
            }
        }
    }

    function test_distributionsAndSymmetry() {
        const layer = Kit.normalizeLayer({motif: "roses.rose", distribution: "corners", count: 4, size: 20})
        const corners = Kit.instances(layer, 200, 100, 100, 100)
        compare(corners.length, 4)
        verify(corners[1].mirrorX && !corners[1].mirrorY)
        verify(corners[3].mirrorX && corners[3].mirrorY)
        const row = Kit.instances(Kit.normalizeLayer({motif: "stars.star", distribution: "row", count: 5, size: 10, symmetry: "mirror-y"}), 200, 100, 100, 100)
        compare(row.length, 10)
        const edge = Kit.instances(Kit.normalizeLayer({motif: "vines.vine", distribution: "edge", anchor: "bottom", count: 2, spacing: 0}), 300, 40, 400, 50)
        compare(edge.length, 2)
        compare(Math.round(edge[0].w), 150)
        verify(edge[0].mirrorY)
        const ring = Kit.instances(Kit.normalizeLayer({motif: "stars.star", distribution: "ring", count: 8}), 100, 100, 100, 100)
        compare(ring.length, 8)
    }

    function test_entryProgressIsStaggeredAndBounded() {
        const layer = Kit.normalizeLayer({motif: "stars.star", entry: {type: "stagger", duration: 400, stagger: 100, delay: 0, easing: "linear"}})
        compare(Kit.instanceProgress(layer, 0, 3, 0, false), 0)
        compare(Kit.instanceProgress(layer, 2, 3, 1, false), 1)
        verify(Kit.instanceProgress(layer, 0, 3, .5, false) > Kit.instanceProgress(layer, 2, 3, .5, false))
        compare(Kit.entrySpan(layer, 3), 600)
        for (const e of Kit.easings) {
            compare(Math.round(Kit.ease(e, 0) * 1000) / 1000, 0, e)
            compare(Math.round(Kit.ease(e, 1) * 1000) / 1000, 1, e)
        }
    }

    function test_performanceProfilesAreRuntimeOnly() {
        const perf = Kit.normalizePerformance({profile: "quality", auto: {battery: "saver", fullscreen: "all"}})
        const plain = Kit.effectivePerformance(perf, {})
        compare(plain.profile, "quality")
        compare(plain.particleLimit, 120)
        verify(!plain.pauseAll)
        const battery = Kit.effectivePerformance(perf, {onBattery: true})
        compare(battery.profile, "saver")
        compare(battery.ambient, false)
        compare(battery.reasons[0], "en batería")
        verify(Kit.effectivePerformance(perf, {fullscreen: true}).pauseAll)
        compare(perf.profile, "quality", "saved preference untouched")
        const custom = Kit.normalizePerformance({profile: "custom", custom: {particleLimit: 3, graphInterval: 50, frameCap: 45}})
        compare(custom.custom.particleLimit, 3)
        compare(custom.custom.graphInterval, 250)
        compare(custom.custom.frameCap, 0)
        // A saver profile is never "upgraded" by the battery rule.
        const saver = Kit.normalizePerformance({profile: "saver", auto: {battery: "balanced"}})
        compare(Kit.effectivePerformance(saver, {onBattery: true}).profile, "saver")
    }

    function test_paletteAndLabels() {
        const c = Kit.colorsFor("sakura", {accent: "#010203"})
        compare(c.accent, "#010203")
        compare(c.primary, Kit.palettes.sakura.primary)
        compare(Kit.motifLabel("roses.rose"), "Rosa")
        verify(Kit.families.length >= 14)
        verify(Kit.validImportName("flor.svg"))
        verify(!Kit.validImportName("../flor.svg"))
        verify(!Kit.validImportName("flor.svg.exe"))
    }
}
