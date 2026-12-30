import QtQuick
import QtTest
import "ClockStudio.js" as Studio

// Rory Clock Studio engine: validation, colours, keyframes, presets, import/export.
TestCase {
    name: "ClockStudio"
    function doc() {
        const d = Studio.docDefaults()
        const h = Studio.elementDefaults("hours"); h.id = "e1"; h.x = 10
        const s = Studio.elementDefaults("seconds"); s.id = "e2"; s.visible = false
        const sep = Studio.elementDefaults("sep"); sep.id = "e3"; sep.follows = "e2"
        d.elements = [h, s, sep]; d.nextId = 4
        return d
    }
    function test_01_defaults_are_inert() {
        const d = Studio.docDefaults()
        compare(d.audio.enabled, false); compare(d.assignments.length, 0); compare(d.grid.show, false)
        const e = Studio.elementDefaults("text")
        verify(!e.shadow.enabled && !e.neon.enabled && !e.audio.enabled && e.color.mode === "uniform" && e.color.change === "none")
    }
    function test_02_normalize_clamps_and_drops() {
        const raw = doc()
        raw.elements[0].size = 99999; raw.elements[0].fill.color = "red"; raw.elements[0].color.mode = "bogus"
        raw.elements.push({id: "bad id!", kind: "text"}, {id: "e9", kind: "nope"})
        raw.assignments = [{id: "s1", anim: "fade", trigger: "minute", targets: ["e1"], params: {duration: -5, easing: "zzz"}}, {id: "s2", anim: "nothing"}]
        raw.animations = [{id: "a1", name: "", duration: 10, tracks: [{target: "", prop: "x", keys: [{t: 2, v: 5}, {t: 0, v: "x"}]}, {prop: "evil"}]}]
        const d = Studio.normalize(JSON.stringify(raw))
        compare(d.elements.length, 3)
        compare(d.elements[0].size, 600); compare(d.elements[0].fill.color, "#ffffff"); compare(d.elements[0].color.mode, "uniform")
        compare(d.assignments.length, 1); compare(d.assignments[0].params.duration, 50); compare(d.assignments[0].params.easing, "smooth")
        compare(d.animations[0].duration, 50); compare(d.animations[0].tracks.length, 1); compare(d.animations[0].tracks[0].keys.length, 1)
        compare(d.animations[0].tracks[0].keys[0].t, 1)
        verify(d.nextId >= 4)
        // Round trip is stable.
        compare(JSON.stringify(Studio.normalize(JSON.stringify(d))), JSON.stringify(d))
        compare(Studio.parse("{not json"), null)
        compare(Studio.parse(""), null)
        let threw = false
        try { Studio.normalize({version: 99}) } catch (e) { threw = true }
        verify(threw)
    }
    function test_03_colour_modes() {
        const e = Studio.elementDefaults("text"); e.id = "e1"; e.fill.color = "#112233"
        e.color.palette = ["#ff0000", "#00ff00", "#0000ff"]
        compare(Studio.colors(e, 3, 5).single, "#112233")
        e.color.mode = "palette"; compare(Studio.colors(e, 3, 4).single, "#00ff00")
        e.color.scope = "char"; compare(Studio.colors(e, 4, 1).chars.join(), "#00ff00,#0000ff,#ff0000,#00ff00")
        e.color.mode = "alternate"; compare(Studio.colors(e, 3, 0).chars.join(), "#112233,#ff0000,#112233")
        compare(Studio.colors(e, 3, 1).chars.join(), "#ff0000,#112233,#ff0000")
        e.color.mode = "random"
        const r1 = Studio.colors(e, 4, 7).chars.join(), r2 = Studio.colors(e, 4, 7).chars.join()
        compare(r1, r2, "random colours are stable within an epoch")
        verify(Studio.colors(e, 4, 8).chars.join() !== r1, "a new epoch reshuffles")
        e.color.seed = 3; verify(Studio.colors(e, 4, 7).chars.join() !== r1, "a new seed reshuffles")
        e.color.fromPalette = true
        for (const c of Studio.colors(e, 20, 2).chars) verify(e.color.palette.indexOf(c) >= 0)
        e.color.mode = "gradient"; e.color.gradient = [{pos: 0, color: "#000000"}, {pos: 1, color: "#ffffff"}]
        compare(Studio.colors(e, 3, 0).chars.join(), "#000000,#808080,#ffffff")
        e.color.scope = "element"; compare(Studio.colors(e, 3, 0).gradient.length, 2)
        e.color.mode = "rainbow"; e.color.scope = "char"; e.color.saturation = 1; e.color.lightness = 0.5
        compare(Studio.colors(e, 3, 0).chars.join(), "#ff0000,#00ff00,#0000ff")
    }
    function test_04_epochs() {
        const t = new Date(2026, 11, 8, 10, 59, 59).getTime()
        compare(Studio.epoch("none", 10, t, 0), 0)
        compare(Studio.epoch("second", 10, t + 1000, 0) - Studio.epoch("second", 10, t, 0), 1)
        compare(Studio.epoch("minute", 10, t + 1000, 0) - Studio.epoch("minute", 10, t, 0), 1)
        compare(Studio.epoch("hour", 10, t + 1000, 0) - Studio.epoch("hour", 10, t, 0), 1)
        compare(Studio.epoch("beat", 10, t, 42), 42)
    }
    function test_05_keyframes_and_easing() {
        const tr = {target: "", prop: "x", keys: [{t: 0, v: 0, ease: "linear"}, {t: 0.5, v: 100, ease: "step"}, {t: 1, v: 0, ease: "linear"}]}
        compare(Studio.sampleTrack(tr, 0.25, false), 50)
        compare(Studio.sampleTrack(tr, 0.75, false), 100, "step holds until the next key")
        compare(Studio.sampleTrack(tr, 1, false), 0)
        const col = {target: "", prop: "fill", keys: [{t: 0, v: "#000000", ease: "linear"}, {t: 1, v: "#ffffff", ease: "linear"}]}
        compare(Studio.sampleTrack(col, 0.5, true), "#808080")
        compare(Studio.ease("smooth", 0.5), 0.5)
        fuzzyCompare(Studio.ease("out", 1), 1, 1e-9)
        for (const e of Studio.EASES) { fuzzyCompare(Studio.ease(e.id, 0), 0, 1e-9); fuzzyCompare(Studio.ease(e.id, 1), 1, 1e-9) }
    }
    function test_06_simultaneous_overlays() {
        const a = {tracks: [{target: "", prop: "x", keys: [{t: 0, v: 10, ease: "linear"}]}, {target: "e9", prop: "scale", keys: [{t: 0, v: 2, ease: "linear"}]}]}
        const b = {tracks: [{target: "", prop: "x", keys: [{t: 0, v: 5, ease: "linear"}]}, {target: "", prop: "opacity", keys: [{t: 0, v: 0.5, ease: "linear"}]}]}
        const out = {}
        Studio.evaluate(a, 0.3, ["e1", "e2"], out)
        Studio.evaluate(b, 0.3, ["e1"], out)
        compare(out.e1.dx, 15, "offsets add up"); compare(out.e1.opacity, 0.5); compare(out.e2.dx, 10); compare(out.e9.scale, 2)
    }
    function test_07_presets_end_neutral() {
        for (const p of Studio.PRESETS) {
            const params = Studio.paramsDefaults(p.id)
            const anim = Studio.presetAnimation(p.id, params)
            verify(anim.tracks.length > 0, p.id)
            if (p.id === "breathe" || p.id === "flicker") continue
            const out = Studio.evaluate(anim, 1, ["e1"], {})
            const o = out.e1, n = Studio.overlay()
            compare(o.dx, n.dx, p.id + " dx"); compare(o.dy, n.dy, p.id + " dy"); fuzzyCompare(o.scale, 1, 1e-9); compare(o.opacity, 1, p.id + " opacity")
            compare(Math.abs(o.rot) % 360, 0, p.id + " rotation"); compare(o.spacing, 0, p.id + " spacing")
            compare(o.flipX + o.flipY, 0, p.id + " flip"); compare(o.reveal, 1, p.id + " reveal"); compare(o.glitch, "", p.id + " glitch")
        }
        const mid = Studio.evaluate(Studio.presetAnimation("slideV", Studio.paramsDefaults("slideV")), 0, ["e1"], {})
        compare(mid.e1.dy, 40); compare(mid.e1.opacity, 0)
        // Lift accelerates downward on its descent (in-ease applied to the peak key).
        const liftAnim = Studio.presetAnimation("lift", Studio.paramsDefaults("lift"))
        const liftDown = Studio.evaluate(liftAnim, 0.66, ["e1"], {}).e1
        verify(liftDown.dy < -10 && liftDown.dy > -16, "lift descent eases in instead of snapping early: " + liftDown.dy)
    }
    function test_11_music_styles() {
        const d = doc()
        d.assignments = [{id: "s9", enabled: true, trigger: "audio", interval: 10, anim: "fade", targets: ["e1"], params: Studio.paramsDefaults("fade")}]
        const plain = JSON.stringify(Studio.normalize(d))
        verify(plain.indexOf("sensitivity") < 0 && plain.indexOf("fromStyle") < 0, "old designs gain no fields")
        verify(!("band" in Studio.normalize(d).assignments[0]))
        d.nextId = 10
        for (const s of Studio.MUSIC_STYLES) {
            verify(Studio.applyMusicStyle(d, s.id, []), s.id)
            const n = Studio.normalize(d)
            compare(Studio.sensitivity(n), s.sensitivity); compare(n.assignments.length, 1 + s.pulses.length, s.id + " replaces the previous style")
            compare(n.assignments[0].id, "s9", "hand-made animations are kept")
            for (let i = 0; i < s.pulses.length; ++i) { compare(n.assignments[i + 1].band, s.pulses[i].band); verify(Studio.preset(s.pulses[i].anim)) }
            for (const key in s.time) compare(n.elements[0].audio[key], s.time[key], s.id + " " + key)
            verify(!n.elements[1].audio.enabled, "hidden elements stay unlinked")
            compare(JSON.stringify(Studio.normalize(n)), JSON.stringify(n))
        }
        Studio.applyMusicStyle(d, "club", ["e2"])
        compare(d.assignments[d.assignments.length - 1].targets.join(), "e2"); verify(d.elements[0].audio.enabled, "other elements keep their link")
        Studio.clearMusicStyle(d, [])
        compare(d.assignments.length, 1); verify(!d.elements[0].audio.enabled)
    }
    function test_12_beats_by_band() {
        // 60 samples per second: a kick every 500 ms over a sustained treble note.
        function run(level, sens, kick) {
            const st = {bass: Studio.beatState(), treble: Studio.beatState()}, n = {bass: 0, treble: 0}
            for (let i = 0; i < 600; ++i) {
                const t = 1000 + i * 16.7, phase = (i % 30) / 30, spectrum = []
                for (let b = 0; b < 96; ++b) spectrum.push(b < 14 ? (kick ? level * Math.exp(-phase * 6) : level) : b >= 53 ? level * .5 : 0)
                for (const k in st) if (Studio.detectBeat(st[k], Studio.bandLevel(spectrum, k), t, sens)) n[k]++
            }
            return n
        }
        const normal = run(200, 1, true)
        verify(normal.bass >= 18 && normal.bass <= 21, "one pulse per kick: " + normal.bass)
        verify(normal.treble <= 1, "a sustained note does not pulse: " + normal.treble)
        verify(run(200, 4, false).bass <= 1, "sustained bass does not pulse even at full sensitivity")
        verify(run(6, 1, true).bass <= 1, "very quiet music stays still by default")
        verify(run(6, 4, true).bass >= 15, "sensitivity picks up quiet music")
    }
    function test_08_import_export() {
        const d = doc()
        const anim = {id: "a7", name: "Latido", duration: 800, loop: true, tracks: [{target: "e1", prop: "scale", keys: [{t: 0, v: 1, ease: "smooth"}, {t: 1, v: 1.2, ease: "back"}]}, {target: "e404", prop: "x", keys: [{t: 0, v: 3, ease: "linear"}]}]}
        const text = Studio.exportAnimation(anim)
        const imported = Studio.importAnimation(text, d)
        compare(imported.name, "Latido"); compare(imported.duration, 800); compare(imported.tracks.length, 2)
        compare(imported.tracks[0].target, "e1"); compare(imported.tracks[1].target, "", "unknown targets fall back to the assigned elements")
        verify(imported.id !== "a7" || d.nextId > 7)
        let threw = false
        try { Studio.importAnimation('{"format":"other"}', d) } catch (e) { threw = true }
        verify(threw)
        const profile = Studio.readProfile(Studio.exportProfile("Mi reloj", {timeSize: 50}))
        compare(profile.name, "Mi reloj"); compare(profile.snapshot.timeSize, 50)
        threw = false
        try { Studio.readProfile("[]") } catch (e) { threw = true }
        verify(threw)
    }
    function test_09_granularity_audio_follow_snap() {
        const d = doc()
        compare(Studio.granularity(d), 60000, "no seconds on screen: one wake-up per minute")
        d.elements[1].visible = true
        compare(Studio.granularity(d), 1000)
        d.elements[1].visible = false
        d.assignments = [{id: "s1", enabled: true, trigger: "second", anim: "fade", targets: ["clock"], params: Studio.paramsDefaults("fade")}]
        compare(Studio.granularity(d), 1000)
        compare(Studio.needsAudio(d), false)
        d.assignments[0].trigger = "audio"; compare(Studio.needsAudio(d), true)
        d.assignments = []
        d.elements[0].audio.enabled = true; d.elements[0].audio.scale = 50
        compare(Studio.needsAudio(d), false, "audio stays off until the design enables it")
        d.audio.enabled = true; compare(Studio.needsAudio(d), true)
        compare(Studio.shown(d, d.elements[2]), false, "separator follows hidden seconds")
        d.elements[1].visible = true; compare(Studio.shown(d, d.elements[2]), true)
        compare(Studio.snap(103, [0, 100, 200], 6).value, 100)
        compare(Studio.snap(110, [0, 100, 200], 6).guide, null)
        const spectrum = []; for (let i = 0; i < 96; ++i) spectrum.push(i < 14 ? 400 : 0)
        compare(Studio.bandLevel(spectrum, "bass"), 1); compare(Studio.bandLevel(spectrum, "treble"), 0)
        const ov = Studio.overlay(); const e = Studio.elementDefaults("text"); e.audio.scale = 100; e.audio.glow = 100
        Studio.applyAudio(ov, e, 1); fuzzyCompare(ov.scale, 1.5, 1e-9); fuzzyCompare(ov.neon, 1.5, 1e-9)
    }
    function test_11_remove_elements() {
        const d = Studio.docDefaults()
        for (const id of ["hours", "seconds", "sep", "text"]) { const e = Studio.elementDefaults(id); e.id = id; d.elements.push(e) }
        d.elements[2].follows = "seconds"
        const p = Studio.paramsDefaults("fade"), key = [{t: 0, v: 1, ease: "smooth"}]
        d.animations = [{id: "a1", name: "Mixta", duration: 500, loop: false, tracks: [{target: "seconds", prop: "opacity", keys: key}, {target: "hours", prop: "opacity", keys: key}]}]
        d.assignments = [{id: "s1", enabled: true, trigger: "manual", anim: "fade", targets: ["seconds"], params: p},
            {id: "s2", enabled: true, trigger: "manual", anim: "fade", targets: ["seconds", "hours"], params: p},
            {id: "s3", enabled: true, trigger: "manual", anim: "fade", targets: ["clock"], params: p},
            {id: "s4", enabled: true, trigger: "manual", anim: "custom:a1", targets: ["seconds"], params: p}]
        compare(Studio.removeElements(d, ["nada"]), false)
        compare(Studio.removeElements(d, ["seconds"]), true)
        const n = Studio.normalize(d)
        compare(n.elements.map(e => e.id).join(), "hours,sep,text")
        compare(n.elements[1].visible, false, "its separator does not stay alone")
        compare(n.elements[1].follows, "")
        compare(n.assignments.map(a => a.id).join(), "s2,s3,s4", "its own animation does not spread to the whole clock")
        compare(n.assignments[0].targets.join(), "hours")
        compare(n.assignments[2].targets.join(), "hours", "custom animation keeps its remaining track target")
        compare(n.animations[0].tracks.map(t => t.target).join(), "hours")
    }
    function test_10_clock_texts() {
        const loc = Qt.locale("es_MX"), h = Studio.elementDefaults("hours"), ap = Studio.elementDefaults("ampm"), date = Studio.elementDefaults("date")
        const t1 = new Date(2026, 11, 31, 23, 59, 59), t2 = new Date(2027, 0, 1, 0, 0, 0), t3 = new Date(2027, 0, 1, 12, 5, 0)
        compare(Studio.clockText(h, t1, false, loc), "11"); compare(Studio.clockText(h, t1, true, loc), "23")
        compare(Studio.clockText(h, t2, false, loc), "12"); compare(Studio.clockText(h, t2, true, loc), "00")
        compare(Studio.clockText(ap, t1, false, loc), "PM"); compare(Studio.clockText(ap, t2, false, loc), "AM"); compare(Studio.clockText(ap, t3, false, loc), "PM")
        h.pad = false; compare(Studio.clockText(h, new Date(2027, 0, 1, 9, 0, 0), false, loc), "9")
        compare(Studio.clockText(date, t2, false, loc), "Viernes, 1 de enero")
        ap.lower = true; compare(Studio.clockText(ap, t2, false, loc), "am")
    }
}
