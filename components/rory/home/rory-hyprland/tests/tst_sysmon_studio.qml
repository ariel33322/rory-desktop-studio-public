import QtQuick
import QtTest
import "../SysMonStudio.js" as M

// Rory System Monitor Studio engine: values, states, formats, thresholds, files.
TestCase {
    name: "SysMonStudio"

    function sample() {
        return {
            cpu: {total: 0, threads: [12.5, 0, 50, 100], freq: [800, 1200, null, 2000], load: [0.5, 0.4, 0.3]},
            temps: [{chip: "coretemp", label: "Package id 0", value: 49, crit: 100, disk: null},
                    {chip: "nvme", label: "Composite", value: 36.9, crit: 84.8, disk: "nvme0n1"},
                    {chip: "nvme", label: "Sensor 2", value: 41.9, crit: null, disk: "nvme0n1"}],
            mem: {total: 8000, available: 2000, used: 6000, swapTotal: 0, swapUsed: 0},
            gpus: [{id: "card0", kind: "dedicated", state: "suspended", util: 0, temp: null, freq: null, memTotal: 2048, memUsed: null, power: null, utilSource: "reposo"},
                   {id: "card1", kind: "integrated", state: "active", util: 0, temp: null, freq: 300, freqMax: 1000, memTotal: null, memUsed: null, power: null, note: "compartida"}],
            disks: [{name: "nvme0n1", read: 1024, write: 0}, {name: "sda", read: 2048, write: 10}],
            parts: [{name: "nvme0n1p2", read: 1000, write: 0, parent: "nvme0n1"}],
            fs: [{mount: "/", device: "/dev/nvme0n1p2", total: 1000, used: 250, avail: 700}],
            net: [{name: "wlp3s0", up: true, rx: 1536, tx: 0, rxTotal: 5e9, txTotal: 1e6}, {name: "enp4s0f1", up: false, rx: 0, tx: 0, rxTotal: 0, txTotal: 0}],
            battery: [{name: "BAT1", status: "Discharging", capacity: 80, power: 0, remaining: 3700}],
            fans: [], uptime: 90061, procCount: 232, power: {cpu: null}
        }
    }
    readonly property var ctx: ({hello: {cpu: {threads: 4, freqMax: 3100}, rapl: false}, rory: null})

    function test_states_distinguish_zero_missing_and_suspended() {
        const s = sample()
        compare(M.resolve(null, "cpu.total", "", ctx).state, "waiting")
        const zero = M.resolve(s, "cpu.total", "", ctx)
        compare(zero.state, "ok"); compare(zero.v, 0)
        const sus = M.resolve(s, "gpu.util", "card0", ctx)
        compare(sus.state, "suspended"); compare(sus.v, null)
        compare(M.resolve(s, "gpu.temp", "card1", ctx).state, "na")
        compare(M.resolve(s, "gpu.util", "card1", ctx).v, 0)
        compare(M.resolve(s, "sys.fan", "", ctx).state, "na")
        compare(M.resolve(s, "cpu.power", "", ctx).state, "na")
        compare(M.resolve(s, "swap.percent", "", ctx).state, "na")
        compare(M.resolve(s, "disk.temp", "sda", ctx).state, "na")
        compare(M.resolve(s, "rory.cpu", "", ctx).state, "waiting")
    }
    function test_values() {
        const s = sample()
        compare(M.resolve(s, "cpu.core", "2", ctx).v, 50)
        compare(M.resolve(s, "cpu.freq", "", ctx).v, (800 + 1200 + 2000) / 3)
        compare(M.resolve(s, "cpu.freqCore", "2", ctx).state, "na")
        compare(M.resolve(s, "cpu.temp", "", ctx).v, 49)
        compare(M.resolve(s, "disk.temp", "nvme0n1", ctx).v, 36.9)
        compare(M.resolve(s, "mem.percent", "", ctx).v, 75)
        compare(M.resolve(s, "mem.available", "", ctx).v, 2000)
        compare(M.resolve(s, "fs.percent", "/", ctx).v, 25)
        compare(M.resolve(s, "disk.read", "", ctx).v, 3072)
        compare(M.resolve(s, "disk.read", "nvme0n1p2", ctx).v, 1000)
        compare(M.resolve(s, "net.rx", "", ctx).v, 1536)
        compare(M.resolve(s, "net.rx", "enp4s0f1", ctx).v, 0)
        compare(M.resolve(s, "net.rx", "nope", ctx).state, "na")
        compare(M.resolve(s, "bat.state", "", ctx).text, "Descargando")
        compare(M.resolve(s, "bat.time", "", ctx).v, 3700)
        compare(M.resolve(s, "sys.procs", "", ctx).v, 232)
    }
    function test_formats_match_the_original_monitor() {
        const e = M.elementDefaults("metric")
        compare(M.valueText(M.format({v: 42.6, state: "ok"}, "cpu.total", e), e), "43 %")
        compare(M.valueText(M.format({v: 1536, state: "ok"}, "net.rx", e), e), "1.5 KiB/s")
        compare(M.valueText(M.format({v: 512, state: "ok"}, "net.rx", e), e), "512 B/s")
        compare(M.valueText(M.format({v: 150 * 1048576, state: "ok"}, "mem.used", e), e), "150 MiB")
        compare(M.valueText(M.format({v: 90061, state: "ok"}, "sys.uptime", e), e), "1 d 1 h 1 min")
        compare(M.valueText(M.format({v: null, state: "na"}, "cpu.temp", e), e), "N/D")
        compare(M.valueText(M.format({v: null, state: "suspended"}, "gpu.util", e), e), "Reposo")
        const d = M.copy(e); d.decimals = 2; d.byteUnit = "GiB"
        compare(M.valueText(M.format({v: 1610612736, state: "ok"}, "mem.used", d), d), "1.50 GiB")
        const c = M.copy(e); c.compact = true; c.decimals = 1
        compare(M.valueText(M.format({v: 2400, state: "ok"}, "cpu.freq", c), c), "2.4 GHz")
        const u = M.copy(e); u.unit = "°"; u.unitMode = "separate"
        compare(M.format({v: 40, state: "ok"}, "cpu.temp", u).unit, "°")
        compare(M.valueText(M.format({v: 40, state: "ok"}, "cpu.temp", u), u), "40")
    }
    function test_text_tokens() {
        const s = sample(), t = M.elementDefaults("text")
        compare(M.fillTokens("Red  ↓ {net.rx}  ↑ {net.tx}", s, ctx, t), "Red  ↓ 1.5 KiB/s  ↑ 0 B/s")
        compare(M.fillTokens("Batería  {bat.percent}[ · {bat.power} ]", s, ctx, t), "Batería  80 %")
        compare(M.fillTokens("CPU {cpu.core:2|1} [x]", s, ctx, t), "CPU 50.0 % [x]")
        t.waitingText = "Rory · leyendo…"
        compare(M.fillTokens("Rory · {sys.uptime}", null, ctx, t), "Rory · leyendo…")
        compare(M.fillTokens("Rory · {sys.uptime}", s, ctx, t), "Rory · 1 d 1 h 1 min")
        compare(M.needs({elements: [Object.assign(M.elementDefaults("text"), {text: "{net.rx} {cpu.temp}"}),
            Object.assign(M.elementDefaults("metric"), {metric: "gpu.util"}),
            Object.assign(M.elementDefaults("metric"), {metric: "bat.percent", visible: false})]}).join(","), "gpu,net,temps")
    }
    function test_threshold_bands_and_hysteresis() {
        const bands = [{from: 0, color: "#ffffff"}, {from: 40, color: "#ffd166"}, {from: 70, color: "#dc143c"}, {from: 90, color: "#ff1a1a"}]
        compare(M.band(bands, 10), 0); compare(M.band(bands, 40), 1); compare(M.band(bands, 95), 3); compare(M.band(bands, -5), 0)
        // Oscillating around 70 with hysteresis 3: stays in the higher band.
        let b = M.band(bands, 71, -1, 3)
        compare(b, 2)
        b = M.band(bands, 69, b, 3); compare(b, 2)
        b = M.band(bands, 67.5, b, 3); compare(b, 2)
        b = M.band(bands, 66.9, b, 3); compare(b, 1)
        b = M.band(bands, 70, b, 3); compare(b, 2)
        compare(M.bandColor(bands, 0, 20, true), "#ffe8b3")
        compare(M.bandColor(bands, 3, 99, true), "#ff1a1a")
        // Threshold triggers re-arm only after leaving by the hysteresis.
        const st = {}
        verify(M.crossing("above", 81, 80, 5, st))
        verify(!M.crossing("above", 82, 80, 5, st))
        verify(!M.crossing("above", 78, 80, 5, st))
        verify(!M.crossing("above", 81, 80, 5, st))
        verify(!M.crossing("above", 74, 80, 5, st))
        verify(M.crossing("above", 80, 80, 5, st))
        const lo = {}
        verify(M.crossing("below", 10, 20, 2, lo)); verify(!M.crossing("below", 21, 20, 2, lo)); verify(M.crossing("below", 19, 20, 2, {}))
    }
    function test_validation_rejects_bad_data() {
        const raw = {version: 1, nextId: 1, elements: [
            {id: "m1", kind: "metric", metric: "cpu.total", view: "ring", x: 1e9, color: {mode: "rainbow"}, fill: {color: "javascript:alert(1)"},
             source: "file:///etc/passwd", labels: {value: {size: 9999, family: 42}}, thresholds: [{from: 80, color: "#ff0000"}, {from: "x", color: "#fff"}, {from: 10, color: "#00ff00"}]},
            {id: "bad id!", kind: "metric"}, {id: "x2", kind: "script"}, {id: "t3", kind: "image", source: "file:///home/u/a.png"},
            {id: "m1", kind: "text"}, {id: "m4", kind: "metric", metric: "rm -rf", view: "nope"}],
            assignments: [{id: "s1", anim: "pulse", trigger: "above", targets: ["m1"], params: {threshold: 85}}, {id: "s2", anim: "eval(1)"}],
            animations: [{id: "a1", name: "Mía", duration: 900, tracks: [{target: "clock", prop: "scale", keys: [{t: 0, v: 1}, {t: 1, v: 2}]}, {prop: "exec", keys: []}]}]}
        const d = M.normalize(raw)
        compare(d.elements.length, 3)
        const m = d.elements[0]
        compare(m.view, "ring"); compare(m.x, 16384); compare(m.color.mode, "rainbow"); compare(m.fill.color, "#ff5b9a")
        compare(m.labels.value.size, 600); compare(m.labels.value.family, "")
        compare(m.thresholds.length, 2); compare(m.thresholds[0].from, 10)
        compare(d.elements[1].source, "file:///home/u/a.png")
        compare(d.elements[2].metric, "cpu.total"); compare(d.elements[2].view, "hbar")
        compare(d.assignments.length, 1); compare(d.assignments[0].params.threshold, 85)
        compare(d.animations[0].tracks.length, 1); compare(d.animations[0].tracks[0].target, "")
        let threw = false
        try { M.normalize("[1,2]") } catch (e) { threw = true }
        verify(threw)
        threw = false
        try { M.readProfile(JSON.stringify({format: "otro", design: {}})) } catch (e) { threw = true }
        verify(threw)
    }
    function test_files_round_trip() {
        const d = M.docDefaults()
        d.elements.push(Object.assign(M.elementDefaults("metric"), {id: "m1", view: "segarc"}))
        d.nextId = 2
        const back = M.readProfile(M.exportProfile("Neón", d))
        compare(back.name, "Neón"); compare(back.design.elements[0].view, "segarc")
        const anim = {id: "a5", name: "Latido", duration: 700, loop: true, tracks: [{target: "m1", prop: "opacity", keys: [{t: 0, v: 1, ease: "smooth"}, {t: 1, v: 0.2, ease: "smooth"}]}]}
        const imported = M.importAnimation(M.exportAnimation(anim), d)
        compare(imported.name, "Latido"); compare(imported.tracks[0].target, "m1"); compare(imported.id, "a2")
        // Clock animations are accepted too.
        const fromClock = M.importAnimation(JSON.stringify({format: "rory-clock-animation", version: 1, animation: anim}), d)
        compare(fromClock.tracks.length, 1)
    }
    function test_presets_and_overlays_reuse_the_clock_engine() {
        const p = M.presetAnimation("pulse", M.paramsDefaults("pulse"))
        verify(p.tracks.length > 0)
        const e = M.presetAnimation("expand", M.paramsDefaults("expand"))
        compare(e.tracks[0].prop, "scale")
        const g = M.presetAnimation("colorShift", M.paramsDefaults("colorShift"))
        compare(g.tracks[0].prop, "tint")
        const out = M.evaluate(g, 0.5, ["m1"], {})
        compare(out.m1.tint, 1); compare(out.m1.tintColor, "#ff1a1a"); compare(out.m1.scale, 1)
        const both = M.evaluate(M.presetAnimation("pulse", M.paramsDefaults("pulse")), 0.4, ["m1"], M.evaluate(g, 0.25, ["m1"], {}))
        compare(both.m1.tint, 0.5); verify(both.m1.scale > 1.2)
        const c = M.colors(Object.assign(M.elementDefaults("metric"), {id: "m1", color: Object.assign(M.elementDefaults("metric").color, {mode: "palette", scope: "segment"})}), 4, 0)
        compare(c.chars.length, 4)
    }
}
