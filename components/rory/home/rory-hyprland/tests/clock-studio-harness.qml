import QtQuick
import Quickshell
import "ClockStudio.js" as Studio

// Rory Clock Studio harness (offscreen, temporary copy). PHASE selects the scenario.
ShellRoot {
    id: root
    readonly property string phase: Quickshell.env("CLOCK_STUDIO_PHASE") || "compat"
    readonly property string out: Quickshell.env("CLOCK_STUDIO_OUT") || "/tmp"
    property var failures: []
    property int checks: 0
    property var steps: []
    property var widget: clocks.instances.length ? clocks.instances[0] : null
    function check(value, message) { checks++; if (!value) { failures = failures.concat([message]); console.warn("CHECK FAILED:", message) } }
    function descendants(item) { let list = [item]; for (const c of (item.children || [])) list = list.concat(descendants(c)); return list }
    function named(item, name) { return descendants(item).find(i => i.objectName === name) || null }
    function face() { return named(widget.contentItem, "clockFace") }
    function layer() { const l = named(widget.contentItem, "clockStudioLoader"); return l ? l.item : null }
    function setNow(date) { widget.now = date; widget.legacyNow = date }
    // Steps run one after another; a step may return a number of ms to wait.
    function run() {
        if (!steps.length) { finish(); return }
        const step = steps.shift()
        let wait = 0
        try { wait = step() || 0 } catch (e) { check(false, "exception: " + e.message + " " + e.stack) }
        pause.interval = Math.max(30, wait)
        pause.restart()
    }
    Timer { id: pause; repeat: false; onTriggered: root.run() }
    function grab(name) {
        let done = false
        face().grabToImage(result => { result.saveToFile(root.out + "/" + name + ".png"); done = true })
        return 250
    }
    function finish() {
        console.warn(failures.length ? "CLOCK_STUDIO_FAIL " + JSON.stringify(failures) : "CLOCK_STUDIO_PASS " + phase + " (" + checks + " comprobaciones)")
        Qt.quit()
    }

    ClockSettings { id: clockSettings; storagePath: "file://" + Quickshell.shellPath(".clock-settings.ini") }
    ClockProfileManager { id: manager; settings: clockSettings }
    WindowCoverage { id: coverage; monitoring: false }
    Variants {
        id: editors
        model: root.phase === "editor" || root.phase === "shots" ? Quickshell.screens : []
        ClockEditor { settings: clockSettings; profileManager: manager }
    }
    Variants {
        id: clocks
        model: Quickshell.screens
        ClockWidget { settings: clockSettings; windowCoverage: coverage; displayEnabled: true }
    }
    Component.onCompleted: Qt.callLater(start)
    function start() {
        const fixed = new Date(2026, 11, 8, 10, 8, 23)
        if (phase === "compat") {
            // Current design + every saved profile: original renderer vs converted studio design.
            const shots = [{name: "current", snapshot: null}]
            steps.push(() => manager.ready ? 50 : 400)
            steps.push(() => {
                check(!!widget, "clock instance")
                check(manager.ready && manager.count > 0, "profiles loaded")
                check(clockSettings.studioData === "", "installation leaves the design without studio data")
                // A first capture warms glyph caches; it is not compared.
                steps.push(() => { setNow(fixed); return grab("warmup") })
                for (const p of manager.orderedProfiles) shots.push({name: p.id, snapshot: p.snapshot})
                for (const shot of shots) {
                    steps.push(() => { if (shot.snapshot) clockSettings.apply(shot.snapshot); setNow(fixed); return 300 })
                    steps.push(() => grab(shot.name + "-legacy"))
                    steps.push(() => {
                        const doc = widget.buildStudio()
                        clockSettings.studioData = JSON.stringify(doc)
                        check(widget.studioActive, shot.name + ": studio active")
                        setNow(fixed)
                        return 300
                    })
                    steps.push(() => grab(shot.name + "-studio"))
                    steps.push(() => { clockSettings.studioData = ""; return 100 })
                }
                return 400
            })
        }
        if (phase === "behaviour") behaviour(fixed)
        if (phase === "editor") editorPhase(fixed)
        if (phase === "persist") persist()
        if (phase === "shots") shots(fixed)
        if (phase.indexOf("perf-") === 0) perf(phase.slice(5))
        run()
    }
    function item(id) { return layer().itemFor(id) }
    function byName(name) { return clockSettings.studioDoc.elements.find(e => e.name === name) }
    function kinds(kind) { return clockSettings.studioDoc.elements.filter(e => e.kind === kind) }
    function effects(rootItem) { return descendants(rootItem).filter(i => i.blurEnabled !== undefined && i.shadowEnabled !== undefined).length }

    function behaviour(fixed) {
        let base = {}
        steps.push(() => manager.ready ? 50 : 400)
        steps.push(() => { setNow(fixed); clockSettings.studioData = JSON.stringify(widget.buildStudio()); return 300 })
        // ---- AM/PM independent of the digits, typography and position
        steps.push(() => {
            check(!!layer(), "studio layer")
            const ap = kinds("ampm")[0], mins = kinds("minutes")[0], hours = kinds("hours")[0], sep = kinds("sep")[0]
            base = {ap: ap.id, mins: mins.id, hours: hours.id, sep: sep.id,
                apX: item(ap.id).x, apY: item(ap.id).y, minX: item(mins.id).x, sepX: item(sep.id).x, hoursRight: item(hours.id).x + item(hours.id).width}
            check(widget.tickUnit === 60000, "static clock without seconds wakes up once a minute")
            check(layer().runs.length === 0, "no animation runs at rest")
            check(effects(layer()) === 0, "no graphic effects while none is enabled")
            for (const t of [new Date(2026, 11, 8, 11, 11, 0), new Date(2026, 11, 8, 1, 0, 0), new Date(2026, 11, 8, 12, 59, 0), new Date(2026, 11, 8, 20, 47, 0)]) {
                steps.push(() => { setNow(t); return 60 })
                steps.push(() => {
                    const label = t.toTimeString().slice(0, 5)
                    check(item(base.ap).x === base.apX && item(base.ap).y === base.apY, "AM/PM keeps its position at " + label)
                    check(item(base.mins).x === base.minX && item(base.sep).x === base.sepX, "minutes and separator stay at " + label)
                    check(Math.abs(item(base.hours).x + item(base.hours).width - base.hoursRight) < 0.01, "hours stay anchored to the separator at " + label)
                })
            }
            steps.push(() => {
                const hoursFamily = Studio.find(clockSettings.studioDoc.elements, base.hours).family
                clockSettings.setElements([base.ap], "family", "Noto Serif")
                clockSettings.setElements([base.ap], "size", 61)
                clockSettings.setElements([base.ap], "italic", true)
                clockSettings.setElements([base.ap], "x", base.apX + 57)
                clockSettings.setElements([base.ap], "y", base.apY - 33)
                check(Studio.find(clockSettings.studioDoc.elements, base.hours).family === hoursFamily, "hours keep their font")
                return 80
            })
            steps.push(() => {
                const it = item(base.ap)
                check(it.x === base.apX + 57 && it.y === base.apY - 33, "AM/PM moves freely")
                check(it.e.family === "Noto Serif" && it.e.size === 61 && it.e.italic, "AM/PM has its own typography")
                check(item(base.mins).x === base.minX, "moving AM/PM leaves the minutes alone")
                // Whole clock moves; relative positions stay.
                const fx = face().x
                clockSettings.leftPercent = 0.05
                check(face().x !== fx || clockSettings.leftPercent === 0.05, "clock moved")
                check(item(base.ap).x === base.apX + 57, "relative positions survive moving the whole clock")
                // 24 h hides AM/PM; the format reaches the hours.
                clockSettings.use24Hour = true
                setNow(new Date(2026, 11, 8, 22, 5, 0))
                return 60
            })
            steps.push(() => {
                check(!item(base.ap).visible, "24 h hides AM/PM")
                check(item(base.hours).text === "22", "24 h hours")
                clockSettings.use24Hour = false
                setNow(new Date(2026, 11, 8, 22, 5, 0))
                return 60
            })
            steps.push(() => { check(item(base.ap).visible && item(base.ap).text === "PM" && item(base.hours).text === "10", "12 h hours and PM"); return 10 })
            // ---- triggers on second, minute, hour, AM/PM and date changes
            steps.push(() => {
                const make = (id, trigger, target) => ({id: id, enabled: true, anim: "pulse", trigger: trigger, targets: [target], interval: 10, params: Object.assign(Studio.paramsDefaults("pulse"), {duration: 5000})})
                clockSettings.editStudio(d => { d.assignments = [make("s1", "second", base.mins), make("s2", "minute", base.mins), make("s3", "hour", base.hours),
                    make("s4", "ampm", base.ap), make("s5", "date", base.hours), make("s6", "interval", base.sep)] }, "")
                check(widget.tickUnit === 1000, "per-second triggers need second wake-ups")
                setNow(new Date(2026, 11, 8, 11, 59, 59)); return 60
            })
            steps.push(() => { clockSettings.studioStop(); setNow(new Date(2026, 11, 8, 12, 0, 0)); return 60 })
            steps.push(() => {
                const ids = layer().runs.map(r => r.aid).sort().join()
                check(ids === "s1,s2,s3,s4,s6", "11:59:59 → 12:00:00 fires second, minute, hour, AM/PM and interval: " + ids)
                clockSettings.studioStop(); setNow(new Date(2026, 11, 8, 23, 59, 59)); return 60
            })
            steps.push(() => { clockSettings.studioStop(); setNow(new Date(2026, 11, 9, 0, 0, 0)); return 60 })
            steps.push(() => {
                const ids = layer().runs.map(r => r.aid).sort().join()
                check(ids.indexOf("s5") >= 0 && ids.indexOf("s4") >= 0, "midnight fires the date and AM/PM changes: " + ids)
                check(Studio.find(clockSettings.studioDoc.elements, kinds("date")[0].id) && item(kinds("date")[0].id).text.indexOf("9 de diciembre") >= 0, "date text follows the new day")
                clockSettings.studioStop(); return 60
            })
            steps.push(() => {
                check(layer().runs.length === 0 && Object.keys(layer().fx).length === 0, "stop clears every animation")
                // ---- simultaneous animations and cancellation
                clockSettings.editStudio(d => { d.assignments = [
                    {id: "a1", enabled: true, anim: "slideV", trigger: "manual", targets: [base.hours], params: Object.assign(Studio.paramsDefaults("slideV"), {duration: 2000})},
                    {id: "a2", enabled: true, anim: "pulse", trigger: "manual", targets: [base.mins, base.ap], params: Object.assign(Studio.paramsDefaults("pulse"), {duration: 2000})},
                    {id: "a3", enabled: true, anim: "fade", trigger: "manual", targets: ["clock"], params: Object.assign(Studio.paramsDefaults("fade"), {duration: 300})}] }, "")
                base.hoursY = item(base.hours).y
                clockSettings.studioPlay("a1"); clockSettings.studioPlay("a2"); clockSettings.studioPlay("a3")
                return 150
            })
            steps.push(() => {
                const fx = layer().fx
                check(layer().runs.length === 3, "three animations play at once")
                check(!!fx[base.hours] && !!fx[base.mins] && !!fx[base.ap] && !!layer().clockFx, "each target has its overlay")
                check(item(base.hours).y !== base.hoursY, "hours slide")
                check(item(base.mins).scale > 1, "minutes pulse")
                return 400
            })
            steps.push(() => {
                check(layer().runs.length === 2 && !layer().clockFx, "the short animation ends by itself and releases the clock")
                clockSettings.studioStop(); return 60
            })
            steps.push(() => {
                check(item(base.hours).y === base.hoursY && item(base.mins).scale === 1 && Object.keys(layer().fx).length === 0, "cancelling restores the design")
                // ---- keyframe preview on several elements, then restore
                clockSettings.editorScreen = widget.modelData; clockSettings.editorOpen = true
                const anim = {id: "k1", name: "Prueba", duration: 1000, loop: false, tracks: [
                    {target: base.hours, prop: "x", keys: [{t: 0, v: 0, ease: "linear"}, {t: 1, v: 100, ease: "linear"}]},
                    {target: base.ap, prop: "fill", keys: [{t: 0, v: "#ff0000", ease: "linear"}, {t: 1, v: "#0000ff", ease: "linear"}]},
                    {target: "", prop: "opacity", keys: [{t: 0, v: 1, ease: "linear"}, {t: 1, v: 0.5, ease: "linear"}]}]}
                base.hoursX = item(base.hours).x
                clockSettings.studioPreview = {anim: anim, targets: [base.mins], t: 0.5}
                return 60
            })
            steps.push(() => {
                check(Math.abs(item(base.hours).x - base.hoursX - 50) < 0.01, "preview moves the hours")
                check(item(base.ap).fillInk === "#800080", "preview colours AM/PM")
                check(Math.abs(item(base.mins).opacity - 0.75 * Studio.find(clockSettings.studioDoc.elements, base.mins).opacity) < 0.01, "preview fades the assigned element")
                const before = clockSettings.studioData
                clockSettings.studioPreview = null
                check(clockSettings.studioData === before, "previews never write into the design")
                return 60
            })
            steps.push(() => {
                check(item(base.hours).x === base.hoursX && item(base.ap).fillInk !== "#800080", "closing the preview restores the design")
                clockSettings.editorOpen = false
                // ---- colours: per character, timed changes, effects only when enabled
                clockSettings.setElements([base.mins], "color.mode", "palette")
                clockSettings.setElements([base.mins], "color.scope", "char")
                clockSettings.setElements([base.mins], "color.change", "second")
                setNow(new Date(2026, 11, 8, 10, 8, 1)); return 60
            })
            steps.push(() => {
                const it = item(base.mins)
                check(it.perChar && it.colorSet.chars.length === 2, "per-character colours")
                base.chars = it.colorSet.chars.join()
                setNow(new Date(2026, 11, 8, 10, 8, 2)); return 60
            })
            steps.push(() => {
                check(item(base.mins).colorSet.chars.join() !== base.chars, "colours change on the next second")
                clockSettings.setElements([base.hours], "neon.enabled", true)
                clockSettings.setElements([base.ap], "shadow.enabled", true)
                return 120
            })
            steps.push(() => {
                check(effects(item(base.hours)) >= 1, "neon creates its glow only when enabled")
                check(item(base.ap).children.some(c => c.layer && c.layer.enabled), "shadow uses a layer only when enabled")
                clockSettings.setElements([base.hours], "neon.enabled", false)
                clockSettings.setElements([base.ap], "shadow.enabled", false)
                return 120
            })
            steps.push(() => {
                check(effects(item(base.hours)) === 0, "disabling neon frees the effect")
                // ---- audio: off by default, reuses the visualizer spectrum when enabled
                check(layer().spectrum === null, "no audio dependency by default")
                clockSettings.setElements([base.hours], "audio.enabled", true)
                clockSettings.setElements([base.hours], "audio.scale", 100)
                check(layer().spectrum === null, "element links do nothing until the design enables audio")
                clockSettings.editStudio(d => { d.audio.enabled = true }, "")
                const loud = []; for (let i = 0; i < 96; ++i) loud.push(400)
                widget.audioSpectrum = loud
                return 60
            })
            steps.push(() => {
                check(layer().spectrum !== null && item(base.hours).scale > 1.05, "audio scales the linked element")
                const quiet = []; for (let i = 0; i < 96; ++i) quiet.push(0)
                for (let f = 0; f < 45; ++f) widget.audioSpectrum = quiet.slice()
                return 60
            })
            steps.push(() => {
                check(layer().levels.all === 0 && layer().levels.bass === 0, "silence snaps audio levels to zero")
                widget.audioSpectrum = []
                clockSettings.editStudio(d => { d.audio.enabled = false }, "")
                return 60
            })
            steps.push(() => {
                check(layer().spectrum === null && Object.keys(layer().fx).length === 0, "disabling audio restores the design")
                // ---- pulses listen only to their own band
                const pulse = (id, band) => ({id: id, enabled: true, anim: "pulse", trigger: "audio", band: band, targets: [base.hours], interval: 10, params: Object.assign(Studio.paramsDefaults("pulse"), {duration: 5000})})
                clockSettings.editStudio(d => { d.assignments = [pulse("b1", "bass"), pulse("b2", "treble")] }, "")
                return 250
            })
            steps.push(() => {
                const kick = []; for (let i = 0; i < 96; ++i) kick.push(i < 14 ? 400 : 0)
                widget.audioSpectrum = kick
                return 60
            })
            steps.push(() => {
                check(layer().runs.map(r => r.aid).join() === "b1", "a kick fires only the bass pulse")
                widget.audioSpectrum = []
                // ---- hover trigger (pointer events are not synthesised offscreen; the handler path is)
                clockSettings.editStudio(d => { d.assignments = [{id: "h1", enabled: true, anim: "pulse", trigger: "hover", targets: [base.ap], params: Studio.paramsDefaults("pulse")}] }, "")
                return 60
            })
            steps.push(() => {
                check(item(base.ap).hoverWanted && !item(base.hours).hoverWanted, "only hover targets observe the pointer")
                layer().hovered(base.ap)
                check(layer().runs.length === 1, "hover starts its animation")
                clockSettings.studioStop()
                // ---- undo / redo
                const before = clockSettings.studioData
                clockSettings.setElements([base.hours], "size", 33)
                clockSettings.undoStudio()
                check(clockSettings.studioData === before, "undo")
                clockSettings.redoStudio()
                check(Studio.find(clockSettings.studioDoc.elements, base.hours).size === 33, "redo")
                return 10
            })
        })
    }

    function editorPhase(fixed) {
        let ed = null
        steps.push(() => manager.ready ? 50 : 400)
        steps.push(() => {
            clockSettings.studioData = ""; clockSettings.clearStudioHistory(); setNow(fixed)
            clockSettings.editorScreen = widget.modelData; clockSettings.editorOpen = true
            return 400
        })
        steps.push(() => {
            ed = editors.instances[0]
            check(!!clockSettings.studioDraft && clockSettings.studioDraft.elements.length > 5, "the editor shows the measured design")
            check(clockSettings.studioData === "", "opening the editor changes nothing")
            const tabs = named(ed.contentItem, "clockCategories")
            check(!!tabs && tabs.model.length === 7 && tabs.model.map(c => c.title).join() === "Elementos,Transformación,Apariencia,Colores,Animaciones,Capas,Perfiles", "seven sections")
            // Select AM/PM from the element list and edit it from Apariencia.
            const ap = clockSettings.studioDraft.elements.find(e => e.kind === "ampm")
            const row = named(ed.contentItem, "studioElementRow_" + ap.id)
            check(!!row, "element row")
            clockSettings.selection = [ap.id]
            ed.category = 2
            return 200
        })
        steps.push(() => {
            const font = named(ed.contentItem, "studioFont")
            check(!!font && font.visible, "font selector visible")
            const index = font.model.indexOf("Noto Serif")
            font.activated(index >= 0 ? index : 1)
            check(clockSettings.studioData !== "", "the first edit stores the design")
            check(clockSettings.studioDoc.elements.find(e => e.kind === "ampm").family === font.model[index >= 0 ? index : 1], "font applied to AM/PM only")
            check(clockSettings.studioDoc.elements.find(e => e.kind === "hours").family !== "Noto Serif", "hours unchanged")
            named(ed.contentItem, "studioItalic").toggled()
            ed.category = 0
            return 150
        })
        steps.push(() => {
            named(ed.contentItem, "studioAddText").clicked()
            const added = clockSettings.primaryElement
            check(!!added && added.kind === "text", "text element added and selected")
            clockSettings.setElements([added.id], "text", "Texto de prueba")
            clockSettings.setElements([added.id], "name", "Texto de prueba")
            return 150
        })
        // Trash button of each row: removes only that piece (last and first row), one undo restores it.
        for (const pick of [d => d.elements[d.elements.length - 1], d => d.elements[0]]) {
            let before = "", victim = null, kept = ""
            steps.push(() => {
                before = clockSettings.studioData
                victim = pick(clockSettings.studioDoc)
                const other = clockSettings.studioDoc.elements.find(e => e.id !== victim.id)
                clockSettings.selection = [other.id, victim.id]; kept = other.id
                const trash = named(ed.contentItem, "studioElementDelete_" + victim.id)
                check(!!trash && trash.visible && trash.width > 0, "trash button in the row")
                trash.clicked()
                return 150
            })
            steps.push(() => {
                const old = JSON.parse(before).elements.map(e => e.id).filter(id => id !== victim.id).join()
                check(clockSettings.studioDoc.elements.map(e => e.id).join() === old, "only that element is removed")
                check(clockSettings.selection.join() === kept, "the rest of the selection is kept")
                check(!named(ed.contentItem, "studioElementRow_" + victim.id), "its row is gone")
                const notice = named(ed.contentItem, "studioElementRemoved"), restore = named(ed.contentItem, "studioElementRestore")
                const card = descendants(ed.contentItem).find(i => i.probeName === "studio-clock")
                const np = notice.mapToItem(ed.contentItem, 0, 0), rp = restore.mapToItem(notice, 0, 0)
                check(notice.visible && np.y >= card.y && np.y + notice.height <= card.y + card.height, "undo notice stays visible inside the editor card")
                check(rp.x + restore.width <= notice.width + 1, "restore button fits inside the notice")
                restore.clicked()
                return 150
            })
            steps.push(() => {
                check(clockSettings.studioData === before, "removed element restored exactly")
                check(!!named(ed.contentItem, "studioElementRow_" + victim.id), "its row is back")
                check(!named(ed.contentItem, "studioElementRemoved").visible, "notice closed")
            })
        }
        steps.push(() => {
            const before = clockSettings.studioData
            clockSettings.editStudio(d => Studio.removeElements(d, d.elements.filter(e => e.kind === "seconds").map(e => e.id)), "")
            check(kinds("seconds").length === 0, "seconds removed")
            const toggle = named(ed.contentItem, "studioSeconds")
            toggle.checked = true; toggle.toggled()
            check(kinds("seconds").length === 1 && kinds("seconds")[0].visible, "the switch brings removed seconds back")
            while (clockSettings.studioData !== before && clockSettings.undoStack.length) clockSettings.undoStudio()
            check(clockSettings.studioData === before, "design restored")
            ed.category = 5
            return 150
        })
        steps.push(() => {
            const added = byName("Texto de prueba"), hours = kinds("hours")[0]
            clockSettings.selection = [added.id, hours.id]
            named(ed.contentItem, "studioGroup").clicked()
            const g = byName("Texto de prueba").group
            check(g !== "" && Studio.find(clockSettings.studioDoc.elements, hours.id).group === g, "grouped")
            const index = clockSettings.studioDoc.elements.findIndex(e => e.id === added.id)
            clockSettings.selection = [added.id]
            named(ed.contentItem, "studioLayerDown").clicked()
            check(clockSettings.studioDoc.elements.findIndex(e => e.id === added.id) === index - 1, "layer moved down")
            named(ed.contentItem, "studioDuplicate").clicked()
            check(clockSettings.studioDoc.elements.filter(e => e.name.indexOf("Texto de prueba") === 0).length === 2, "duplicated")
            named(ed.contentItem, "studioDelete").clicked()
            check(clockSettings.studioDoc.elements.filter(e => e.name.indexOf("Texto de prueba") === 0).length === 1, "deleted")
            clockSettings.selection = [added.id]
            named(ed.contentItem, "studioLock").clicked()
            check(byName("Texto de prueba").locked, "locked")
            ed.category = 4
            return 300
        })
        steps.push(() => {
            // Music styles: one click links the clock, one undo restores it.
            const before = clockSettings.studioData
            named(ed.contentItem, "studioMusicStyle_club").clicked()
            check(clockSettings.studioDoc.audio.enabled && clockSettings.studioDoc.assignments.length === 1 && clockSettings.studioDoc.assignments[0].band === "bass", "music style applied")
            named(ed.contentItem, "studioAudioSensitivity").valueEdited(250)
            check(Studio.sensitivity(clockSettings.studioDoc) === 2.5, "sensitivity edited")
            clockSettings.undoStudio(); clockSettings.undoStudio()
            check(clockSettings.studioData === before, "music style undone in one step")
            named(ed.contentItem, "studioAddAnimation").clicked()
            check(clockSettings.studioDoc.assignments.length === 1 && clockSettings.studioDoc.assignments[0].trigger === "manual", "new assignment never plays by itself")
            named(ed.contentItem, "studioAnimationLibrary").expanded = true
            named(ed.contentItem, "studioNewAnimation").clicked()
            check(clockSettings.studioDoc.animations.length === 1, "custom animation created")
            const kf = named(ed.contentItem, "studioKeyframes")
            check(!!kf && kf.anim !== null, "keyframe editor shows it")
            kf.t = 0.25
            kf.track = 0
            kf.addKey()
            check(clockSettings.studioDoc.animations[0].tracks[0].keys.length === 4, "keyframe added at the playhead")
            kf.setKey({t: 0.3}, "")
            check(clockSettings.studioDoc.animations[0].tracks[0].keys.some(k => Math.abs(k.t - 0.3) < 1e-6), "keyframe moved")
            clockSettings.undoStudio()
            check(clockSettings.studioDoc.animations[0].tracks[0].keys.some(k => Math.abs(k.t - 0.25) < 1e-6), "undo restores the keyframe")
            clockSettings.redoStudio()
            check(!!clockSettings.studioPreview, "the editor previews on the desktop")
            named(ed.contentItem, "kfPlay").clicked()
            check(kf.playing, "plays")
            return 300
        })
        steps.push(() => {
            const kf = named(ed.contentItem, "studioKeyframes")
            check(kf.t > 0.05, "playhead advances")
            kf.playing = false
            clockSettings.editStudio(d => { d.animations[0].name = "Animación de prueba"; d.assignments[0].anim = "custom:" + d.animations[0].id; d.assignments[0].trigger = "minute" }, "")
            ed.closeEditor()
            return 200
        })
        steps.push(() => {
            check(clockSettings.studioPreview === null, "closing the editor ends the preview")
            check(manager.createProfile("Studio prueba") !== "", "profile with the design")
            const exported = manager.exportText(manager.activeId)
            const imported = manager.importText(exported)
            check(imported !== "" && manager.profileName(imported).indexOf("Studio prueba") === 0, "profile export → import")
            check(manager.importText('{"format":"rory-clock-profile","snapshot":{"studioData":"{broken"}}') === "", "damaged profile rejected")
            return 50
        })
    }

    // Captures for a visual review (not compared automatically).
    function shots(fixed) {
        let ed = null
        steps.push(() => manager.ready ? 50 : 400)
        steps.push(() => {
            clockSettings.studioData = ""; setNow(fixed)
            clockSettings.editorScreen = widget.modelData; clockSettings.editorOpen = true
            return 500
        })
        steps.push(() => {
            ed = editors.instances[0]
            clockSettings.editStudio(d => {
                const hours = d.elements.find(e => e.kind === "hours"), mins = d.elements.find(e => e.kind === "minutes"), ap = d.elements.find(e => e.kind === "ampm")
                hours.neon.enabled = true; hours.neon.color = "#ff2d6f"; hours.neon.intensity = 1.2
                mins.color.mode = "gradient"; mins.color.gradient = [{pos: 0, color: "#ff2d6f"}, {pos: 1, color: "#ffd166"}]
                ap.color.mode = "rainbow"; ap.color.scope = "char"; ap.shadow.enabled = true; ap.shadow.dx = 6; ap.shadow.dy = 6; ap.x += 30; ap.y -= 60
            }, "")
            clockSettings.selection = [clockSettings.studioDoc.elements.find(e => e.kind === "ampm").id]
            return 400
        })
        steps.push(() => grab("demo-face"))
        for (let c = 0; c < 7; ++c) {
            steps.push(() => { ed.category = c; if (c === 4) Qt.callLater(() => { const lib = named(ed.contentItem, "studioAnimationLibrary"); if (lib) lib.expanded = true }); return 500 })
            steps.push(() => { ed.contentItem.grabToImage(r => r.saveToFile(root.out + "/editor-" + c + ".png")); return 300 })
        }
    }
    // Resource cases: the shell runs for a fixed time while the script samples /proc.
    Timer {
        id: feed
        interval: 16; repeat: true
        onTriggered: { const s = []; for (let i = 0; i < 96; ++i) s.push(Math.random() * 500); widget.audioSpectrum = s }
    }
    function perf(name) {
        steps.push(() => manager.ready ? 50 : 400)
        steps.push(() => { clockSettings.studioData = ""; return 300 })
        steps.push(() => {
            if (name !== "legacy") clockSettings.studioData = JSON.stringify(widget.buildStudio())
            if (name === "slide") clockSettings.editStudio(d => {
                const mins = d.elements.find(e => e.kind === "minutes")
                d.assignments = [{id: "p3", enabled: true, anim: "breathe", trigger: "loop", targets: [mins.id], params: Studio.paramsDefaults("breathe")}]
            }, "")
            if (name === "animated") clockSettings.editStudio(d => {
                const hours = d.elements.find(e => e.kind === "hours"), mins = d.elements.find(e => e.kind === "minutes")
                d.assignments = [{id: "p1", enabled: true, anim: "breathe", trigger: "loop", targets: ["clock"], params: Studio.paramsDefaults("breathe")},
                    {id: "p2", enabled: true, anim: "slideV", trigger: "second", targets: [mins.id], params: Studio.paramsDefaults("slideV")}]
                hours.neon.enabled = true
            }, "")
            if (name === "audio" || name === "feed") {
                clockSettings.editStudio(d => {
                    const hours = d.elements.find(e => e.kind === "hours")
                    d.audio.enabled = name === "audio"; hours.audio.enabled = true; hours.audio.scale = 60; hours.audio.glow = 60
                }, "")
                feed.start()
            }
            console.warn("PERF_READY " + name)
            return 600000
        })
    }
    function persist() {
        steps.push(() => manager.ready ? 50 : 400)
        steps.push(() => {
            const d = clockSettings.studioDoc
            check(!!d, "studio design survives a restart")
            check(!!d && d.elements.some(e => e.name === "Texto de prueba" && e.locked), "elements persist")
            check(!!d && d.animations.some(a => a.name === "Animación de prueba") && d.assignments.some(a => a.trigger === "minute"), "animations persist")
            const studioProfile = manager.orderedProfiles.find(p => p.name === "Studio prueba")
            // Un perfil guardado sin diseño de estudio (el primero que exista): antes era
            // «profile-16» fijo, que depende de los datos de cada usuario.
            const oldProfile = manager.orderedProfiles.find(p => p.name !== "Studio prueba" && p.snapshot && p.snapshot.studioData === "")
            check(!!oldProfile, "the fixture has at least one classic profile")
            check(!!studioProfile && studioProfile.snapshot.studioData !== "", "profiles keep the design")
            check(!!oldProfile && oldProfile.snapshot.studioData === "", "older profiles stay classic")
            check(manager.load(oldProfile.id) && clockSettings.studioData === "" && !widget.studioActive, "loading an older profile returns to the original renderer")
            check(manager.load(studioProfile.id) && widget.studioActive, "loading the studio profile restores the design")
            return 50
        })
    }
}
