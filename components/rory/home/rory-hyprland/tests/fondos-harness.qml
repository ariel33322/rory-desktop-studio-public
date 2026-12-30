import QtQuick
import QtQuick.Window
import Quickshell
import Quickshell.Io
import "SysMonStudio.js" as M
import "TaskbarModel.js" as TaskbarModel
import "BarEngine.js" as BarEngine
import "StudioProfiles.js" as Profiles

// Studio › Fondos y perfiles with the five components (clock, visualizer,
// monitor, phone and taskbar), offscreen on a temporary copy: real
// StudioAssociations, StudioController (phone settings + phone profiles),
// TaskbarStore, SysMonStudioSettings and the real panel. Phone IPC is off.
ShellRoot {
    id: root
    readonly property string phase: Quickshell.env("FONDOS_PHASE") || "five"
    readonly property string out: Quickshell.env("FONDOS_OUT") || "/tmp"
    property var failures: []
    property int checks: 0
    property var steps: []
    property var ids: ({})
    readonly property string keyA: "file:///tmp/rory-fondo-a.png"
    readonly property string keyB: "file:///tmp/rory-fondo-b.png"
    readonly property string keyC: "file:///tmp/rory-fondo-c.png"
    readonly property string keyD: "file:///tmp/rory-fondo-d.png"
    readonly property var phone: studioCtl.phone
    readonly property var phones: studioCtl.phoneProfiles
    function check(value, message) { checks++; if (!value) { failures = failures.concat([message]); console.warn("CHECK FAILED:", message) } }
    function run() {
        if (!steps.length) { finish(); return }
        const step = steps.shift()
        let wait = 0
        try { wait = step() || 0 } catch (e) { check(false, "exception: " + e.message + " " + e.stack) }
        pause.interval = Math.max(30, wait)
        pause.restart()
    }
    Timer { id: pause; repeat: false; onTriggered: root.run() }
    function finish() {
        console.warn(failures.length ? "FONDOS_FAIL " + JSON.stringify(failures) : "FONDOS_PASS " + phase + " (" + checks + " comprobaciones)")
        Qt.quit()
    }
    function writeInfo(name, value) { info.path = root.out + "/" + name + ".json"; info.setText(JSON.stringify(value)) }
    function readInfo(name) { info.path = root.out + "/" + name + ".json"; return JSON.parse(info.text()) }
    FileView { id: info; blockLoading: true; atomicWrites: false }
    FileView { id: homeWall; path: Quickshell.env("RORY_PHONE_DATA") + "/fondo.txt"; watchChanges: true; onFileChanged: reload(); printErrors: false }
    FileView { id: lockWall; path: Quickshell.env("RORY_PHONE_DATA") + "/fondo-bloqueo.txt"; watchChanges: true; onFileChanged: reload(); printErrors: false }
    function walls() { return homeWall.text().trim() + " | " + lockWall.text().trim() }
    FileView { id: expected; path: Quickshell.env("FONDOS_EXPECTED") || ""; blockLoading: true; printErrors: false }

    ClockSettings { id: clock; storagePath: "file://" + Quickshell.shellPath(".clock-settings.ini") }
    ClockProfileManager { id: clocks; settings: clock }
    WallpaperSettings { id: wallpaper; profileManager: audio; studioController: studioCtl; studioVisibility: links.audioVisible }
    VisualizerHistory { id: history; settings: wallpaper }
    StudioProfileManager { id: audio; controller: history; settings: wallpaper; associationManager: links }
    StudioAssociations { id: links; storagePath: "file://" + Quickshell.shellPath(".studio-associations.ini"); clockManager: clocks; audioManager: audio; wallpaperSettings: wallpaper }
    StudioController { id: studioCtl; storagePath: "file://" + Quickshell.shellPath(".studio-settings.ini"); clockSettings: clock; wallpaperSettings: wallpaper; clockManager: clocks; audioManager: audio; screens: Quickshell.screens; associations: links }
    TaskbarStore { id: taskbars; storagePath: "file://" + Quickshell.shellPath(".taskbars.ini"); associations: links; wallpaperSettings: wallpaper }
    SysMonService {
        id: sysmon
        storagePath: "file://" + Quickshell.shellPath(".studio-settings.ini")
        disabledByTest: true
        overlayShown: sysmon.settings.overlayEnabled && !monitor.replacesLegacy
        studioShown: monitor.layerShown
        studioNeed: monitor.needCats
        designer: monitor
        Component.onCompleted: studioCtl.monitorService = sysmon
    }
    SysMonStudioSettings { id: monitor; storagePath: "file://" + Quickshell.shellPath(".studio-settings.ini"); service: sysmon; studio: studioCtl; wallpaperSettings: wallpaper }
    Window {
        id: host; visible: true; width: 640; height: 2400
        StudioAssociationsPanel { id: panel; width: 600; manager: links; studio: studioCtl; taskbars: taskbars }
    }

    Component.onCompleted: Qt.callLater(start)

    function metric(id, metricId, view, x, y) {
        const e = M.applyView(Object.assign(M.elementDefaults("metric"), {id: id, metric: metricId}), view)
        e.x = x; e.y = y
        return e
    }
    function monitorText(key) { const id = monitor.linkOf(key); const p = monitor.profiles.find(x => x.id === id); return p ? monitor.designText(p.design) : null }
    function design(list) { const d = M.docDefaults(); d.elements = list; d.nextId = 100; return M.normalize(d) }
    // Links one wallpaper through the panel, like a user would.
    function link(key, rule) {
        panel.edit(key)
        panel.clockId = rule.clock; panel.audioId = rule.audio; panel.phoneId = rule.phone; panel.taskbarId = rule.taskbar
        panel.monitorId = rule.monitor; panel.monitorShown = rule.shown !== false
        check(panel.save(), "association saved for " + key + ": " + links.error)
    }
    function state() {
        return {clock: clock.timeSize, audio: wallpaper.visualizerBarCount, phone: phone.config.width,
            phoneColor: JSON.stringify(phone.config.colors), taskbar: taskbars.profileId, monitor: monitor.designData,
            shown: monitor.shownHere}
    }
    function start() {
        if (phase === "five") five()
        else if (phase === "restart1") restart1()
        else if (phase === "restart2") restart2()
        else if (phase === "preserve") preserve()
        run()
    }

    // Two (then four) wallpapers with different settings for the five components.
    function setup() {
        wallpaper.imageUrl = keyA
        steps.push(() => 2200)
        steps.push(() => {
            check(links.ready && phone.ready && taskbars.ready && phones.ready, "stores ready")
            // Clock and visualizer: two profiles each, saved from different states.
            clock.timeSize = 90; ids.c1 = clocks.createProfile("Reloj A")
            clock.timeSize = 140; ids.c2 = clocks.createProfile("Reloj B")
            wallpaper.visualizerBarCount = 24; ids.a1 = audio.createProfile("Visualizador A")
            wallpaper.visualizerBarCount = 48; ids.a2 = audio.createProfile("Visualizador B")
            // Phone: behaviour set once; it must survive every profile switch.
            phone.edit("lockScreen", false)
            phone.editMany({width: 300, colors: {crimson: {accent: "#aa0000"}, sakura: {}}}); ids.p1 = phones.saveCurrent("Teléfono A")
            phone.editMany({width: 340, colors: {crimson: {accent: "#00aa00"}, sakura: {}}}); ids.p2 = phones.saveCurrent("Teléfono B")
            check(phones.setWallpaper(ids.p1, "homeWallpaper", "file:///tmp/inicio-a.png") && phones.setWallpaper(ids.p1, "lockWallpaper", "file:///tmp/bloqueo-a.jpg"), "phone A wallpapers")
            check(phones.setWallpaper(ids.p2, "homeWallpaper", "file:///tmp/inicio-a.png") && phones.setWallpaper(ids.p2, "lockWallpaper", "file:///tmp/bloqueo-b.webp"), "phone B shares A's home image")
            check(!phones.setWallpaper(ids.p2, "homeWallpaper", "file:///tmp/no-image.txt"), "non-image rejected")
            // Taskbar: a second profile with one bar.
            ids.t2 = TaskbarModel.id("perfil")
            taskbars.change(doc => doc.layouts.push({id: ids.t2, name: "Barra B", bars: [BarEngine.bar("Barra superior")]}))
            // Monitor: two saved compositions.
            monitor.writeProfiles([{id: "m1", name: "Monitor A", design: design([metric("a1", "cpu.total", "ring", 100, 100)])},
                                   {id: "m2", name: "Monitor B", design: design([metric("b1", "mem.percent", "hbar", 600, 400), metric("b2", "cpu.temp", "text", 50, 50)])}])
            check([ids.c1, ids.c2, ids.a1, ids.a2, ids.p1, ids.p2].every(x => !!x), "profiles created")
            link(keyA, {clock: ids.c1, audio: ids.a1, phone: ids.p1, taskbar: "", monitor: "m1"})
            link(keyB, {clock: ids.c2, audio: ids.a2, phone: ids.p2, taskbar: ids.t2, monitor: "m2"})
            ids.mA = monitor.designText(monitor.profiles.find(p => p.id === "m1").design)
            ids.mB = monitor.designText(monitor.profiles.find(p => p.id === "m2").design)
            check(ids.mA !== ids.mB && ids.mA.length > 100, "different monitor compositions")
            wallpaper.imageUrl = keyB
            return 1500
        })
    }
    function expectA(label) {
        const s = state()
        check(s.clock === 90, label + ": clock A (" + s.clock + ")")
        check(s.audio === 24, label + ": visualizer A (" + s.audio + ")")
        check(s.phone === 300 && s.phoneColor.indexOf("#aa0000") >= 0, label + ": phone A (" + s.phone + ")")
        check(walls() === "file:///tmp/inicio-a.png | file:///tmp/bloqueo-a.jpg", label + ": phone A wallpapers (" + walls() + ")")
        check(s.taskbar === "global", label + ": taskbar Global (" + s.taskbar + ")")
        check(s.monitor === ids.mA, label + ": monitor A")
    }
    function expectB(label) {
        const s = state()
        check(s.clock === 140, label + ": clock B (" + s.clock + ")")
        check(s.audio === 48, label + ": visualizer B (" + s.audio + ")")
        check(s.phone === 340 && s.phoneColor.indexOf("#00aa00") >= 0, label + ": phone B (" + s.phone + ")")
        check(walls() === "file:///tmp/inicio-a.png | file:///tmp/bloqueo-b.webp", label + ": phone B wallpapers (" + walls() + ")")
        check(s.taskbar === ids.t2 && taskbars.bars.length === 1, label + ": taskbar B")
        check(s.monitor === ids.mB, label + ": monitor B")
    }

    function five() {
        setup()
        steps.push(() => {
            expectB("on B")
            check(phone.config.lockScreen === false, "phone behaviour untouched by profiles")
            wallpaper.imageUrl = keyA
            return 1500
        })
        steps.push(() => {
            expectA("on A")
            check(phone.config.lockScreen === false, "phone behaviour still untouched")
            // Panel summary shows the five rows for the chosen wallpaper.
            panel.edit(keyB)
            check(panel.phoneName(panel.phoneId) === "Teléfono B" && panel.taskbarName(panel.taskbarId) === "Barra B", "panel reads B's phone and taskbar")
            check(panel.monitorName(panel.monitorId) === "Monitor B", "panel reads B's monitor profile")
            // Editor → panel: a monitor edit on A appears in the panel at once.
            panel.edit(keyA)
            monitor.setElements(["a1"], "x", 444)
            const created = monitor.profileManager.createProfile("Desde el editor")
            panel.edit(keyA)
            check(created !== "" && panel.monitorId === created && panel.monitorName(created) === "Desde el editor", "profile saved in the monitor editor appears linked in the panel")
            check(panel.monitorProfiles.some(p => p.id === created), "and in the panel's profile list")
            ids.mA = monitor.designData
            // Edits made in Studio › Teléfono while on A, and a new home image
            // chosen in the phone itself (it rewrites fondo.txt).
            phone.edit("width", 310)
            homeWall.setText("file:///tmp/inicio-elegido-en-el-telefono.png")
            wallpaper.imageUrl = keyB
            return 1500
        })
        steps.push(() => {
            expectB("back on B")
            check(phones.find(ids.p1).visual.width === 310, "phone edits saved into A's profile before the change")
            check(phones.wallpaperOf(ids.p1, "homeWallpaper") === "file:///tmp/inicio-elegido-en-el-telefono.png", "image chosen in the phone saved into A's profile")
            check(phones.wallpaperOf(ids.p2, "homeWallpaper") === "file:///tmp/inicio-a.png", "B keeps its own home image")
            check(monitorText(keyA) === ids.mA, "monitor profile of A kept")
            // Independent copies for C, made from A's profiles in the panel.
            panel.edit(keyC)
            panel.phoneId = ids.p1; panel.clockId = ids.c1; panel.audioId = ids.a1; panel.taskbarId = ids.t2
            ids.p3 = phones.duplicate(ids.p1); panel.phoneId = ids.p3
            phones.setWallpaper(ids.p3, "lockWallpaper", "file:///tmp/bloqueo-c.png")
            ids.t3 = panel.copyTaskbar(ids.t2); panel.taskbarId = ids.t3
            ids.mCopy = monitor.duplicateProfile(monitor.linkOf(keyA)); panel.monitorId = ids.mCopy
            check(!!ids.p3 && !!ids.t3, "copies created")
            check(panel.save(), "C saved")
            wallpaper.imageUrl = keyC
            return 1500
        })
        steps.push(() => {
            check(phone.config.width === 310 && taskbars.profileId === ids.t3 && monitor.designData === ids.mA, "C starts as a copy of A")
            phone.edit("width", 280)
            taskbars.create(false)
            monitor.setElements(["a1"], "y", 777)
            wallpaper.imageUrl = keyA
            return 1500
        })
        steps.push(() => {
            check(phone.config.width === 310 && phones.find(ids.p1).visual.width === 310, "editing C's phone copy leaves A's profile unchanged")
            check(phones.find(ids.p3).visual.width === 280, "C's copy kept its own edit")
            check(phones.wallpaperOf(ids.p1, "lockWallpaper") === "file:///tmp/bloqueo-a.jpg" && lockWall.text().trim() === "file:///tmp/bloqueo-a.jpg", "C's lock image did not reach A")
            check(taskbars.document.layouts.find(p => p.id === ids.t2).bars.filter(b => !b.main).length === 1 && taskbars.document.layouts.find(p => p.id === ids.t3).bars.filter(b => !b.main).length === 2, "taskbar copy independent")
            check(monitor.designData === ids.mA && monitorText(keyA) === ids.mA && monitorText(keyC) !== ids.mA && monitor.linkOf(keyC) === ids.mCopy, "monitor copy independent (C's edit saved into its copy)")
            // Defaults for wallpapers without links.
            check(links.saveDefaults(Object.assign({}, links.document.defaults, {phoneProfile: ids.p2, phoneDefaultEnabled: true, taskbarProfile: ids.t2}), false), "defaults saved: " + links.error)
            monitor.setDefault("hidden", "")
            wallpaper.imageUrl = keyD
            return 1500
        })
        steps.push(() => {
            check(phone.config.width === 340 && taskbars.profileId === ids.t2, "D uses the phone and taskbar defaults")
            check(!monitor.layerShown && monitor.replacesLegacy && !monitor.linkedHere, "D: monitor default hidden")
            check(phone.config.lockScreen === false, "phone behaviour untouched after defaults")
            // Visibility options keep working.
            panel.edit(keyA); panel.monitorShown = false; panel.save()
            check(!monitor.shownFor(keyA), "monitor visibility per wallpaper from the panel")
            // Deleting a phone profile clears its links (no dangling ids).
            phones.remove(ids.p3)
            check(!links.document.entries[keyC].phoneProfile, "deleted phone profile unlinked")
            wallpaper.imageUrl = keyA
            return 1500
        })
        steps.push(() => {
            check(clock.timeSize === 90 && phone.config.width === 310 && !monitor.shownHere, "A again, monitor hidden there")
            // One component at a time, profiles kept.
            panel.edit(keyB)
            const profilesBefore = {phone: phones.profiles.length, taskbar: taskbars.document.layouts.length, clock: clocks.count, monitor: monitor.profiles.length}
            check(panel.unlink("phoneProfile") && !links.document.entries[keyB].phoneProfile && links.document.entries[keyB].clockProfile === ids.c2, "phone link removed alone")
            check(panel.unlink("taskbarProfile") && !links.document.entries[keyB].taskbarProfile && links.document.entries[keyB].audioProfile === ids.a2, "taskbar link removed alone")
            check(panel.unlink("clockProfile") && links.document.entries[keyB].clockProfile === "" && links.document.entries[keyB].audioProfile === ids.a2, "clock link removed alone")
            check(panel.unlink("monitor") && monitor.linkOf(keyB) === "" && monitor.profiles.length === profilesBefore.monitor, "monitor link removed alone, profiles kept")
            check(monitor.designText(monitor.profiles.find(p => p.id === "m2").design) === ids.mB, "B's monitor profile intact")
            check(panel.unlink("audioProfile") && !links.document.entries[keyB], "last link removed: entry gone")
            check(phones.profiles.length === profilesBefore.phone && taskbars.document.layouts.length === profilesBefore.taskbar && clocks.count === profilesBefore.clock, "no profile deleted")
            // «Eliminar asociación» removes the five links of C at once.
            panel.edit(keyC)
            panel.dialogs.removeUi.accepted()
            check(!links.document.entries[keyC] && monitor.linkOf(keyC) === "" && monitor.profiles.some(p => p.id === ids.mCopy), "full removal: five links gone, profiles kept")
            check(taskbars.document.layouts.some(p => p.id === ids.t3), "full removal keeps the taskbar copy profile")
            // Without a phone link nor default: the original phone look and images come back.
            links.saveDefaults(Object.assign({}, links.document.defaults, {phoneDefaultEnabled: false}), false)
            wallpaper.imageUrl = keyD
            return 1500
        })
        steps.push(() => {
            check(walls() === "file:///tmp/inicio-original.png | file:///tmp/bloqueo-original.png", "original phone wallpapers recovered (" + walls() + ")")
            check(phone.config.lockScreen === false, "behaviour still untouched")
            return 100
        })
    }

    function restart1() {
        setup()
        steps.push(() => {
            expectB("before restart")
            phone.edit("width", 350)   // unsaved into its profile until the next change
            writeInfo("restart", ids)
            return 1500
        })
    }
    function restart2() {
        ids = readInfo("restart")
        steps.push(() => 2400)
        steps.push(() => {
            check(wallpaper.imageUrl === keyB, "still on B")
            check(clock.timeSize === 140 && wallpaper.visualizerBarCount === 48 && taskbars.profileId === ids.t2 && monitor.designData === ids.mB, "B restored after restart")
            check(phone.config.width === 350, "phone edit kept across the restart")
            wallpaper.imageUrl = keyA
            return 1500
        })
        steps.push(() => {
            expectA("after restart")
            check(phones.find(ids.p2).visual.width === 350, "B's phone edit saved on the first change after restart")
            wallpaper.imageUrl = keyB
            return 1500
        })
        steps.push(() => { check(phone.config.width === 350 && monitor.designData === ids.mB, "B again"); return 100 })
    }

    // The user's live settings: nothing may change by loading the new code.
    function preserve() {
        const exp = JSON.parse(expected.text())
        const snap = () => ({
            associations: JSON.stringify(Object.assign({}, links.document, {defaults: Object.assign({}, links.document.defaults)})),
            entries: JSON.stringify(links.document.entries),
            clock: Profiles.signature(clock.snapshot()), clockActive: clocks.activeId,
            audioActive: audio.activeId, monitor: monitor.designData, phone: JSON.stringify(phone.config),
            taskbars: JSON.stringify(taskbars.document)
        })
        steps.push(() => 3500)
        steps.push(() => {
            console.warn("DIAG links", links.ready, links.error, "clocks", clocks.ready, clocks.error, "audio", audio.ready, audio.error, "phones", phones.ready, "monitor", monitor.wallpaperReady)
            ids.first = snap(); return 2500 })
        steps.push(() => {
            const now = snap()
            check(links.ready && monitor.wallpaperReady && phones.ready, "everything loaded")
            check(now.entries === exp.entries, "wallpaper associations unchanged")
            // Campos nuevos: si tus datos ya los tienen, deben conservar su valor; si no, solo
            // pueden aparecer con su valor neutro. Comparación sin depender del orden de las claves.
            const canon = o => JSON.stringify(Object.keys(o).sort().map(k => [k, o[k]]))
            const wantDefaults = Object.assign({phoneProfile: "", taskbarProfile: "", phoneDefaultEnabled: false}, exp.defaults)
            check(canon(links.document.defaults) === canon(wantDefaults), "defaults unchanged (only neutral new fields): " + canon(links.document.defaults) + " vs " + canon(wantDefaults))
            check(now.clock === ids.first.clock && now.clockActive === ids.first.clockActive, "clock design and profile unchanged")
            check(now.audioActive === ids.first.audioActive, "visualizer profile unchanged")
            check(now.monitor === exp.monitor, "monitor composition identical (" + M.parse(now.monitor).elements.length + " indicators)")
            check(monitor.currentKey === exp.key && monitor.linkedHere && !monitor.profileManager.dirty, "your design is now a named profile linked to the active wallpaper, nothing unsaved")
            check(monitorText(exp.key) === now.monitor, "the profile holds the identical design")
            check(now.phone === exp.phone, "phone settings identical")
            // Rory Bar Studio convierte el catálogo v1 a v3 (el v1 queda intacto en dataV1):
            // mismos perfiles, mismos nombres y las mismas barras.
            const before = JSON.parse(exp.taskbars), after = taskbars.document
            // La integración de RoryBar añade a cada perfil su barra principal; el resto, idéntico.
            const summary = d => JSON.stringify(d.layouts.map(p => [p.id, p.name, p.bars.filter(b => !b.main).map(b => b.id + ":" + b.name)]))
            check(after.version === 4 && summary(after) === summary(before), "taskbar profiles preserved (v1 → v4)")
            check(phones.profiles.length === 0 && phones.activeId === "", "no phone profile invented")
            return 100
        })
    }
}
