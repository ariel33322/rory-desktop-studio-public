pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import "BarEngine.js" as E
import "BarFx.js" as F
import "BarFxDemos.js" as FxDemos

// Rory Bar Studio fase 4 · comportamientos, estados, animaciones, visibilidad,
// zonas, reglas, señales entre barras, ampliación tipo dock, audio, plantillas,
// perfiles de demostración, seguridad de importación, editor real (las siete
// categorías nuevas) y rendimiento del planificador compartido.
// Fuera de pantalla, sobre una copia temporal (no toca los datos del usuario).
ShellRoot {
    id: tests
    readonly property string first: "file:///tmp/rory-bar4-first.png"
    property int checks: 0
    function check(value, message) { checks++; if (!value) throw new Error(message) }
    function near(a, b, tol) { return Math.abs(a - b) <= (tol === undefined ? .5 : tol) }
    function fails(fn) { try { fn(); return false } catch (e) { return true } }
    function findAll(item, pred, out) {
        out = out || []
        if (!item) return out
        if (pred(item)) out.push(item)
        for (const child of item.children ?? []) findAll(child, pred, out)
        return out
    }
    function byName(item, name) { return findAll(item, x => x.objectName === name)[0] ?? null }
    function surfaceOf(id) { return bars.surfaces.find(s => s.barId === id) }
    function cpuTicks() { const f = statFile; f.reload(); const parts = f.text().split(") ")[1].split(" "); return Number(parts[11]) + Number(parts[12]) }
    ClockSettings { id: clock; storagePath: "file://" + Quickshell.shellPath(".clock-settings.ini") }
    ClockProfileManager { id: clocks; settings: clock }
    WallpaperSettings { id: wallpaper; externalWallpaper: true; observedWallpaper: tests.first }
    VisualizerHistory { id: history; settings: wallpaper }
    StudioProfileManager { id: audio; settings: wallpaper; controller: history; associationManager: links }
    StudioAssociations { id: links; storagePath: "file://" + Quickshell.shellPath(".studio-associations.ini"); clockManager: clocks; audioManager: audio; wallpaperSettings: wallpaper }
    StudioController { id: studioCtl; storagePath: "file://" + Quickshell.shellPath(".studio-settings.ini"); clockSettings: clock; wallpaperSettings: wallpaper; clockManager: clocks; audioManager: audio }
    CrimsonCoordinator { id: crimson; services: services }
    SystemState { id: services }
    WindowCoverage { id: coverage }
    RoryNotificationSource { id: notes; enabledReceiver: false }
    TaskbarStore { id: bars; storagePath: "file://" + Quickshell.shellPath(".taskbars.ini"); associations: links; wallpaperSettings: wallpaper; crimson: crimson; studio: studioCtl
        services: services; notifications: notes }
    TaskbarHost { store: bars; studio: studioCtl; services: services; coverage: coverage }
    FileView { id: statFile; path: "/proc/self/stat"; blockLoading: true }
    FloatingWindow {
        id: editorWindow
        implicitWidth: 560; implicitHeight: 900
        visible: true
        color: "#1d1419"
        Flickable {
            anchors.fill: parent
            contentHeight: editorLoader.item ? editorLoader.item.implicitHeight + 40 : 0
            Loader {
                id: editorLoader
                x: 12; y: 12; width: 530
                sourceComponent: BarStudioEditor { width: 530; store: bars; studio: studioCtl; category: "bars"; onCategoryRequested: id => category = id }
            }
        }
    }
    readonly property var editor: editorLoader.item
    readonly property var engine: bars.fxEngine
    function grab(name) { editor.grabToImage(r => r.saveToFile(Quickshell.env("RORY_TEST_OUT") + "/" + name + ".png")) }

    property var steps: []
    property var s: ({})
    Timer {
        interval: 150; running: true; repeat: true
        property int waited: 0
        property bool started: false
        onTriggered: {
            try {
                if (!bars.ready || !links.ready) { if (++waited > 60) throw new Error("stores not ready: " + bars.error); return }
                if (!started) { started = true; tests.plan() }
                const step = tests.steps.shift()
                if (step) { const wait = step(); interval = wait || 150; restart(); return }
                console.log("BAR4_TEST_PASS (" + tests.checks + " comprobaciones)")
                running = false; Qt.quit()
            } catch (e) { console.log("BAR4_TEST_FAIL " + e.message + "\n" + e.stack); running = false; Qt.quit() }
        }
    }

    function plan() {
        // Integración de RoryBar: Studio abre por defecto la barra principal; estas pruebas editan barras modulares.
        studioCtl.barsTarget = "modular"
        // ---------- referencia: reposo antes de crear nada de la fase 4
        steps.push(() => 2000)
        steps.push(() => { s.f0 = engine.frames; s.c0 = cpuTicks(); s.t0 = Date.now(); return 2000 })
        steps.push(() => { console.log("BAR4_PERF idle-start frames=" + (engine.frames - s.f0) + " cpu_ticks=" + (cpuTicks() - s.c0) + " secs=" + ((Date.now() - s.t0) / 1000).toFixed(2)); return 30 })
        // ---------- lógica pura
        steps.push(() => {
            check(!fails(() => F.normalizeFx(F.fxDefaults(true), true)), "bar defaults valid")
            check(!fails(() => F.normalizeFx(F.fxDefaults(false), false)), "node defaults valid")
            const legacy = E.normalizeBars([E.fromPreset("traditional", "Vieja")])[0]
            check(legacy.fx === undefined, "old bar gets no fx")
            check(E.read(E.copy(bars.document)) !== null, "document still reads")
            // curvas: extremos exactos
            for (const t of F.easings) {
                const e = Object.assign(F.easingDefaults(), {type: t})
                check(near(F.ease(e, 0), 0, .001) && near(F.ease(e, 1), 1, .02), "easing endpoints " + t + ": " + F.ease(e, 0) + " " + F.ease(e, 1))
            }
            check(F.ease(Object.assign(F.easingDefaults(), {type: "linear"}), .5) === .5, "linear mid")
            const bz = Object.assign(F.easingDefaults(), {type: "bezier", bezier: [.42, 0, .58, 1]})
            check(F.ease(bz, .5) > .45 && F.ease(bz, .5) < .55 && F.ease(bz, .2) < .2, "bezier ease-in-out")
            // transiciones: exacta, inversa reutilizada, comodín, implícita
            const fx = F.fxDefaults(false)
            fx.states = [F.stateDefaults("compact", "Compacto"), F.stateDefaults("expanded", "Expandido")]
            fx.transitions = [Object.assign(F.transitionDefaults("compact", "expanded"), {duration: 500})]
            check(F.findTransition(fx, "compact", "expanded").t.duration === 500, "exact transition")
            check(F.findTransition(fx, "expanded", "compact").reversed === true, "reverse reused")
            check(F.findTransition(fx, "normal", "expanded").implicit === true, "implicit transition")
            // prioridades deterministas
            const best = F.resolveClaims({a: {state: "x", prio: 30, seq: 5}, b: {state: "y", prio: 100, seq: 1}, c: {state: "z", prio: 100, seq: 2}})
            check(best.state === "z", "highest priority, then most recent")
            // ampliación: disposición continua (sin saltos al mover el puntero)
            const m = Object.assign(F.magnifyDefaults(), {enabled: true})
            const centers = [20, 70, 120, 170, 220], sizes = [40, 40, 40, 40, 40]
            let prev = null, worst = 0
            for (let p = -30; p <= 270; p += 1) {
                const r = F.magnifyRow(m, centers, sizes, p)
                const pos = r.shift.map((sh, i) => centers[i] + sh)
                if (prev) worst = Math.max(worst, ...pos.map((x, i) => Math.abs(x - prev[i])))
                prev = pos
            }
            check(worst < 6, "magnify continuous: worst step " + worst)
            const mid = F.magnifyRow(m, centers, sizes, 120)
            check(mid.scale[2] > 1.6 && mid.scale[0] < mid.scale[1] && mid.scale[1] < mid.scale[2], "magnify falls off from the pointer")
            check(near(mid.shift[2], 0, .01), "pointed item stays in place")
            // audio
            check(F.bandLevel([], "bass") === 0, "no spectrum, no level")
            const ab = F.audioDefaults("scale")
            check(near(F.audioValue(ab, 0), ab.min, .001) && near(F.audioValue(ab, 1), ab.max, .001), "audio maps min..max")
            check(F.overlaps({x: 0, y: 1040, width: 1920, height: 40}, {x: 100, y: 500, width: 800, height: 560}, 2), "window overlaps bar")
            check(!F.overlaps({x: 0, y: 1040, width: 1920, height: 40}, {x: 100, y: 100, width: 800, height: 900}, 2), "window clear of bar")
            return 30
        })
        // ---------- validación y seguridad
        steps.push(() => {
            const bad = r => { const f = F.fxDefaults(true); f.rules = [r]; return fails(() => F.normalizeFx(f, true)) }
            const power = F.ruleDefaults("x"); power.when.event = "notif.new"; power.then = [Object.assign(F.actionDefaults("action"), {arg: "session:poweroff"})]
            check(bad(power), "automatic rule cannot power off")
            const reboot = F.ruleDefaults("x"); reboot.when.event = "internal.timer"; reboot.then = [Object.assign(F.actionDefaults("action"), {arg: "session:reboot"})]
            check(bad(reboot), "timer rule cannot reboot")
            const click = F.ruleDefaults("x"); click.when.event = "pointer.click"; click.then = [Object.assign(F.actionDefaults("action"), {arg: "session:lock"})]
            check(!bad(click), "explicit click may lock (still confirmed)")
            const cmd = F.ruleDefaults("x"); cmd.then = [Object.assign(F.actionDefaults("action"), {arg: "exec:rm -rf ~"})]
            check(bad(cmd), "no arbitrary commands")
            const code = F.fxDefaults(true); code.script = "Qt.quit()"
            check(fails(() => F.normalizeFx(code, true)), "unknown keys rejected")
            const many = F.fxDefaults(false); for (let i = 0; i < 30; i++) many.states.push(F.stateDefaults("s" + i, "S"))
            check(fails(() => F.normalizeFx(many, false)), "too many states")
            const long = F.fxDefaults(false); long.anims = [Object.assign(F.animDefaults("fade"), {duration: 999999})]
            check(fails(() => F.normalizeFx(long, false)), "too long animation")
            const big = F.fxDefaults(false); big.states = [F.stateDefaults("big", "x".repeat(600000))]
            check(fails(() => F.normalizeFx(big, false)), "too big")
            const deep = F.fxDefaults(true); let g = deep.visibility.rule
            for (let i = 0; i < 9; i++) { const n = F.groupDefaults(); g.items.push(n); g = n }
            check(fails(() => F.normalizeFx(deep, true)), "too deep condition groups")
            const badCh = F.fxDefaults(false); badCh.states = [{id: "x", name: "X", props: {eval: 1}, hide: []}]
            check(fails(() => F.normalizeFx(badCh, false)), "unknown channel")
            return 30
        })
        // ---------- demostraciones: diez, válidas, geométricas, sin activarse
        steps.push(() => {
            const demos = FxDemos.profiles()
            check(demos.length === 10, "ten fx demos")
            for (const d of demos) {
                check(d.bars.length >= 1 && d.bars.every(b => !!b.fx), "demo has behaviors: " + d.name)
                check(!/flor|hoja|p[eé]talo|sakura|cerezo|loto|bamb[uú]|petal|leaf|flower/i.test(JSON.stringify(d)), "no floral ornament: " + d.name)
            }
            s.profile = bars.document.working.profile
            s.layouts = bars.document.layouts.length
            s.working = JSON.stringify(bars.document.working.bars)
            const made = bars.profileManager.installFxDemos()
            check(made.length === 10 && bars.document.layouts.length === s.layouts + 10, "demos installed as profiles")
            check(bars.document.working.profile === s.profile && JSON.stringify(bars.document.working.bars) === s.working, "demos not activated")
            return 50
        })
        // ---------- editor sin barras (caso real del usuario): sin errores
        steps.push(() => { s.noBars = bars.bars.length; bars.select("", []); editor.category = "fx-rules"; return 300 })
        steps.push(() => { editor.category = "fx-states"; return 300 })
        steps.push(() => { editor.category = "fx-timeline"; return 300 })
        // ---------- editor real: añadir comportamientos (deshacer/rehacer)
        steps.push(() => {
            s.bar = bars.createBar("empty", "Fase 4")
            bars.select(s.bar, [])
            check(!bars.bar.fx, "new bar has no fx")
            editor.category = "fx-states"
            return 300
        })
        steps.push(() => {
            check(byName(editor, "fxEnableNotice").visible, "enable notice shown")
            grab("f4-01-sin-comportamientos")
            const undo = bars.undoStack.length
            byName(editor, "fxEnableButton").clicked()
            check(!!bars.bar.fx && bars.bar.fx.v === 1, "behaviors added to the bar")
            check(bars.undoStack.length === undo + 1, "one undo step")
            bars.undo(); check(!bars.bar.fx, "undo removes behaviors")
            bars.redo(); check(!!bars.bar.fx, "redo restores")
            check(bars.bar.fx.visibility.mode === "always" && bars.bar.fx.states.length === 0, "nothing changes by default")
            return 400
        })
        steps.push(() => {
            const sf = surfaceOf(s.bar)
            check(!!sf && !!sf.fxRun && !!sf.fxBar, "surface created its controllers")
            check(!sf.fxBar.managed, "default visibility unmanaged")
            check(sf.fxRun.v === null, "no visual change by default")
            // estados con el editor
            byName(editor, "fxAddState").clicked()
            check(bars.bar.fx.states.length === 1, "state added")
            grab("f4-02-estados")
            const fx = E.copy(bars.bar.fx)
            fx.states = [F.stateDefaults("compact", "Compacto"), F.stateDefaults("expanded", "Expandido")]
            fx.states[0].props = {width: 300}
            fx.states[1].props = {width: 640, radius: 20}
            fx.transitions = [Object.assign(F.transitionDefaults("*", "*"), {duration: 400, easing: Object.assign(F.easingDefaults(), {type: "linear"})})]
            check(bars.setPath(s.bar, "fx", fx, ""), "states saved: " + bars.error)
            return 300
        })
        // ---------- transición, interrupción desde el valor actual, sin escrituras por fotograma
        steps.push(() => {
            const sf = surfaceOf(s.bar)
            s.run = sf.fxRun
            check(engine.runs[engine.keyOf(s.bar, "")] === s.run, "bar run registered")
            s.doc = JSON.stringify(bars.document)
            s.undo = bars.undoStack.length
            s.frames0 = engine.frames
            s.run.setManual("expanded")
            return 200
        })
        steps.push(() => {
            check(s.run.animating && engine.running, "animating through the shared scheduler")
            const w = s.run.cur.width
            check(w > 645 && w < 715, "mid transition width " + w)
            s.mid = w
            s.run.setManual("compact")      // interrupción
            check(near(s.run.cur.width, s.mid, 25), "interrupt starts from the current value: " + s.run.cur.width + " vs " + s.mid)
            return 700
        })
        steps.push(() => {
            check(s.run.state === "compact" && !s.run.animating, "settled on compact")
            check(near(s.run.v.width, 300, 1), "compact width " + s.run.v.width)
            check(!engine.running, "scheduler idle when nothing moves")
            check(JSON.stringify(bars.document) === s.doc && bars.undoStack.length === s.undo, "no persistent writes or undo per frame")
            check(engine.frames > s.frames0 + 5, "frames rendered: " + (engine.frames - s.frames0))
            s.frames1 = engine.frames
            return 600
        })
        steps.push(() => {
            check(engine.frames === s.frames1, "no frames while idle")
            // cambios rápidos repetidos: expandir/contraer/interrumpir
            for (let i = 0; i < 60; i++) s.run.setManual(i % 3 === 0 ? "expanded" : i % 3 === 1 ? "compact" : "")
            s.run.setManual("expanded")
            return 700
        })
        steps.push(() => {
            check(s.run.state === "expanded" && near(s.run.v.width, 640, 1), "rapid changes end in the last state")
            const sf = surfaceOf(s.bar)
            check(near(sf.barW, 640, 1), "surface follows the state: " + sf.barW)
            s.run.setManual("")
            return 600
        })
        // ---------- reglas, previsualización y simulación
        steps.push(() => {
            check(s.run.state === "normal", "manual released")
            const fx = E.copy(bars.bar.fx)
            const r = F.ruleDefaults("Clic"); r.id = "rclick"
            r.when.event = "pointer.click"; r.then = [Object.assign(F.actionDefaults("state.toggle"), {state: "expanded", state2: "normal"})]
            const lock = F.ruleDefaults("Bloquear"); lock.id = "rlock"
            lock.when.event = "pointer.double"; lock.then = [Object.assign(F.actionDefaults("action"), {arg: "session:lock"})]
            const bad = F.ruleDefaults("Mala"); bad.id = "rmiss"
            bad.when.event = "internal.manual"; bad.when.name = "nunca"; bad.then = [Object.assign(F.actionDefaults("state.set"), {target: "nodo-inexistente"})]
            fx.rules = [r, lock, bad]
            check(bars.setPath(s.bar, "fx", fx, ""), "rules saved: " + bars.error)
            const sensitive = E.copy(fx); sensitive.rules[1].when.event = "notif.new"
            check(!bars.setPath(s.bar, "fx", sensitive, ""), "store refuses automatic session actions")
            return 200
        })
        steps.push(() => {
            engine.simulate({type: "pointer.click", bar: s.bar, source: "@bar"})
            check(engine.preview, "simulation enters preview")
            check(engine.lastFired === "rclick", "rule fired")
            return 600
        })
        steps.push(() => {
            check(s.run.state === "expanded", "rule changed the state")
            engine.simulate({type: "pointer.double", bar: s.bar, source: "@bar"})
            check(engine.lastSimAction === "session:lock", "simulated action recorded, not executed")
            check(engine.missingRefs(bars.bar).length > 0, "missing reference reported")
            engine.stopPreview()
            check(!engine.preview, "preview stopped")
            return 600
        })
        steps.push(() => {
            check(s.run.state === "normal", "simulated state dropped on exit")
            engine.emit({type: "pointer.click", bar: s.bar, source: "@bar", sim: true})
            check(s.run.state === "normal", "simulated events ignored outside preview")
            return 100
        })
        // ---------- señales entre barras, ciclos y visibilidad
        steps.push(() => {
            s.other = bars.createBar("empty", "Fase 4 · B")
            bars.select(s.other, [])
            const fb = F.fxDefaults(true)
            fb.visibility.mode = "manual"; fb.visibility.minVisible = 0; fb.visibility.hideDelay = 0; fb.visibility.anim.duration = 120
            check(bars.setPath(s.other, "fx", fb, ""), "bar B fx")
            bars.select(s.bar, [])
            const fx = E.copy(bars.bar.fx)
            const hide = F.ruleDefaults("Ocultar B"); hide.id = "rhide"; hide.when.event = "internal.signal"; hide.when.name = "ocultar"
            hide.then = [Object.assign(F.actionDefaults("bar.hide"), {target: s.other})]
            const loop = F.ruleDefaults("Bucle"); loop.id = "rloop"; loop.when.event = "internal.signal"; loop.when.name = "bucle"
            loop.then = [Object.assign(F.actionDefaults("signal.emit"), {name: "bucle"})]
            fx.rules = fx.rules.concat([hide, loop])
            check(bars.setPath(s.bar, "fx", fx, ""), "signal rules: " + bars.error)
            return 400
        })
        steps.push(() => {
            const ctl = engine.barCtls[s.other]
            check(!!ctl && ctl.fxShown, "bar B visible and registered")
            ctl.pointerInside = false      // fuera de pantalla el cursor ficticio queda «dentro»
            engine.sendSignal("ocultar", s.bar, false)
            return 500
        })
        steps.push(() => {
            const ctl = engine.barCtls[s.other]
            check(!ctl.fxShown, "signal hid bar B")
            check(ctl.suspended && surfaceOf(s.other).inputRects.length === 0, "hidden bar suspended, takes no input")
            const before = engine.firedCount
            engine.sendSignal("bucle", s.bar, false)
            check(engine.firedCount - before <= 10, "signal cycle stopped: " + (engine.firedCount - before))
            check(engine.notes.some(n => n.indexOf("ciclo") >= 0), "cycle reported")
            ctl.toggleManual()
            return 500
        })
        steps.push(() => {
            check(engine.barCtls[s.other].fxShown, "manual toggle shows bar B again")
            engine.barCtls[s.other].unclaimVisible("manual")
            // autoocultar con zona implícita del borde
            bars.select(s.other, [])
            const fb = E.copy(bars.bar.fx)
            Object.assign(fb.visibility, {mode: "autohide", hideDelay: 100, minVisible: 0})
            fb.rules = []
            check(bars.setPath(s.other, "fx", fb, ""), "autohide")
            return 1500
        })
        steps.push(() => {
            const ctl = engine.barCtls[s.other]
            check(!ctl.fxShown && ctl.suspended, "autohide hid the bar")
            check(ctl.releaseSpace === !bars.bar.fx.visibility.keepSpace || !bars.bar.reserve, "space policy")
            ctl.zone(true)
            return 600
        })
        steps.push(() => {
            const ctl = engine.barCtls[s.other]
            check(ctl.fxShown, "zone reveals the bar")
            ctl.zone(false)
            // pausa mientras se edita en el escritorio
            bars.dragging = true
            check(engine.paused, "paused while editing on the desktop")
            engine.emit({type: "pointer.click", bar: s.bar, source: "@bar"})
            check(s.run.state === "normal", "rules paused while editing")
            bars.dragging = false
            check(!engine.paused, "resumed after editing")
            return 1200
        })
        // ---------- plantillas
        steps.push(() => {
            bars.select(s.bar, [])
            const n = bars.fxTemplates.length
            const anim = Object.assign(F.animDefaults("pulse"), {id: "pulso"})
            check(bars.saveFxTemplate("anim", "Pulso suave", anim) !== "", "anim template saved")
            const tid = bars.saveFxTemplate("behavior", "Isla", bars.bar.fx)
            check(tid !== "" && bars.fxTemplates.length === n + 2, "behavior template saved")
            check(bars.fxTemplates.find(t => t.id === tid).data.rules === undefined, "behavior template carries no rules")
            const c = bars.bar.children[0].id
            check(bars.applyFxTemplate(c, tid) && E.find(bars.bar, c).fx.states.length === 2, "template applied to a container")
            check(bars.bar.fx.rules.length === 5, "bar rules untouched")
            bars.removeFxTemplate(tid)
            check(!bars.fxTemplates.some(t => t.id === tid), "template removed")
            check(E.find(bars.bar, c).fx.states.length === 2, "removing a template keeps applied copies")
            return 100
        })
        // ---------- duplicar remapea referencias; exportar/importar valida
        steps.push(() => {
            const c = bars.bar.children[0].id
            const fx = E.copy(bars.bar.fx)
            const r = F.ruleDefaults("A contenedor"); r.id = "rnode"; r.when.event = "internal.manual"
            r.then = [Object.assign(F.actionDefaults("state.set"), {target: c, state: "expanded"})]
            fx.rules = fx.rules.filter(x => x.id !== "rmiss").concat([r])
            check(bars.setPath(s.bar, "fx", fx, ""), "node rule")
            const dup = bars.duplicateBar(s.bar)
            const d = bars.bars.find(b => b.id === dup)
            const nr = d.fx.rules.find(x => x.name === "A contenedor")
            check(nr.then[0].target === d.children[0].id && nr.then[0].target !== c, "duplicate remaps references")
            bars.removeBar(dup)
            const text = bars.profileManager.exportText(bars.profileManager.activeId)
            check(text.indexOf("\"fx\"") >= 0, "export keeps behaviors")
            check(!/password|token|secret|credential/i.test(text), "no credentials in exports")
            const o = JSON.parse(text)
            const id = bars.profileManager.importText(text)
            check(id !== "", "re-import works: " + bars.profileManager.error)
            const evil = E.copy(o)
            const eb = evil.bars.find(b => b.fx && b.fx.rules && b.fx.rules.length)
            eb.fx.rules[0].when.event = "internal.load"
            eb.fx.rules[0].then = [Object.assign(F.actionDefaults("action"), {arg: "session:poweroff"})]
            const n = bars.document.layouts.length
            check(bars.profileManager.importText(JSON.stringify(evil)) === "" && bars.document.layouts.length === n, "import with automatic power off rejected")
            const huge = E.copy(o); huge.bars[0].fx = F.fxDefaults(true); for (let i = 0; i < 70; i++) huge.bars[0].fx.rules.push(F.ruleDefaults("r" + i))
            check(bars.profileManager.importText(JSON.stringify(huge)) === "", "import over the rule limit rejected")
            return 100
        })
        // ---------- editor: las siete categorías con capturas
        steps.push(() => { bars.select(s.bar, []); editor.category = "fx-states"; return 400 })
        steps.push(() => { check(byName(editor, "fxStates").visible && byName(editor, "fxStateProps").visible, "states editor"); grab("f4-03-estados"); return 400 })
        steps.push(() => { editor.category = "fx-visibility"; return 400 })
        steps.push(() => { check(byName(editor, "fxVisibility").visible, "visibility editor"); grab("f4-04-visibilidad"); return 400 })
        steps.push(() => { editor.category = "fx-zones"; return 400 })
        steps.push(() => {
            check(byName(editor, "fxZones").visible && bars.fxShowZones === s.bar, "zones editor draws zones")
            byName(editor, "fxAddZone").clicked()
            check(bars.bar.fx.zones.length === 1, "zone added")
            grab("f4-05-zonas"); return 400
        })
        steps.push(() => { editor.category = "fx-behaviors"; return 400 })
        steps.push(() => {
            check(bars.fxShowZones === "", "zones hidden outside their category")
            check(byName(editor, "fxTransitions").visible && byName(editor, "fxBarOptions").visible, "behaviors editor")
            grab("f4-06-comportamientos"); return 400
        })
        steps.push(() => { editor.category = "fx-anims"; return 400 })
        steps.push(() => {
            byName(editor, "fxAddAnim").clicked()
            check(bars.bar.fx.anims.length === 1, "animation created from a preset")
            return 300
        })
        steps.push(() => { check(byName(editor, "fxAnim").visible, "animation editor"); grab("f4-07-animaciones"); return 400 })
        steps.push(() => { editor.category = "fx-timeline"; return 400 })
        steps.push(() => { check(byName(editor, "fxTimeline").visible, "timeline editor"); grab("f4-08-linea-de-tiempo"); return 400 })
        steps.push(() => { editor.category = "fx-rules"; return 400 })
        steps.push(() => { check(byName(editor, "fxRules").visible && byName(editor, "fxRule").visible && byName(editor, "fxSimulate").visible, "rules editor"); grab("f4-09-reglas"); return 300 })
        steps.push(() => {
            // ampliación en un contenedor desde el editor
            const c = bars.bar.children[0]
            bars.select(s.bar, [c.id]); editor.category = "fx-behaviors"
            return 300
        })
        steps.push(() => {
            const c = bars.bar.children[0]
            check(byName(editor, "fxMagnify").visible, "magnify section for containers")
            const tg = byName(editor, "fxMagnifyToggle"); tg.checked = true; tg.toggled()
            return 200
        })
        steps.push(() => {
            check(E.find(bars.bar, bars.bar.children[0].id).fx.magnify.enabled, "magnify enabled from the editor")
            grab("f4-10-ampliacion")
            return 400
        })
        steps.push(() => { editor.category = "bars"; return 300 })
        // ---------- rendimiento: reposo, varias barras animadas, cambios rápidos
        steps.push(() => 2500)       // que el editor termine de reorganizarse
        steps.push(() => {
            s.f0 = engine.frames; s.c0 = cpuTicks(); s.t0 = Date.now()
            return 2000
        })
        steps.push(() => {
            const dt = (Date.now() - s.t0) / 1000
            console.log("BAR4_PERF idle frames=" + (engine.frames - s.f0) + " cpu_ticks=" + (cpuTicks() - s.c0) + " secs=" + dt.toFixed(2))
            check(engine.frames - s.f0 === 0, "no frames at rest")
            s.anim = []
            for (let i = 0; i < 5; i++) {
                const id = bars.createBar("empty", "Animada " + i)
                const fx = F.fxDefaults(true)
                fx.anims = [Object.assign(F.animDefaults("pulse"), {id: "pulso", autoplay: "loop-visible", infinite: true})]
                bars.setPath(id, "fx", fx, "")
                s.anim.push(id)
            }
            return 800
        })
        steps.push(() => { s.f0 = engine.frames; s.c0 = cpuTicks(); s.t0 = Date.now(); return 3000 })
        steps.push(() => {
            const dt = (Date.now() - s.t0) / 1000, fps = (engine.frames - s.f0) / dt
            console.log("BAR4_PERF animated5 fps=" + fps.toFixed(1) + " cpu_ticks=" + (cpuTicks() - s.c0) + " secs=" + dt.toFixed(2) + " clients=" + engine.clients.length)
            check(fps > 20 && fps < 34, "shared scheduler near 30 FPS: " + fps)
            check(engine.clients.length === 5, "one client per animated bar")
            const t = Date.now()
            for (let i = 0; i < 200; i++) s.run.setManual(i % 2 ? "expanded" : "compact")
            console.log("BAR4_PERF rapid200 ms=" + (Date.now() - t))
            for (const id of s.anim) bars.setBarVisible(id, false)
            return 800
        })
        steps.push(() => {
            check(engine.clients.length <= 1, "hidden bars stop animating: " + engine.clients.length)
            for (const id of s.anim) bars.removeBar(id)
            s.run.setManual("")
            return 800
        })
        steps.push(() => {
            check(!Object.keys(engine.runs).some(k => s.anim.some(id => k.indexOf(id) === 0)), "removed bars free their runs")
            check(!engine.running, "idle again: " + engine.clients.map(c => c.key || c.barId || "?").join(","))
            return 2500
        })
        steps.push(() => { s.f0 = engine.frames; s.c0 = cpuTicks(); s.t0 = Date.now(); return 2000 })
        steps.push(() => {
            console.log("BAR4_PERF idle-end frames=" + (engine.frames - s.f0) + " cpu_ticks=" + (cpuTicks() - s.c0) + " secs=" + ((Date.now() - s.t0) / 1000).toFixed(2))
            check(engine.frames === s.f0, "no frames at rest (end)")
            return 30
        })
    }
}
