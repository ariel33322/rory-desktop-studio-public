import QtQuick
import QtQuick.Window
import Quickshell
import Quickshell.Io
import "SysMonStudio.js" as M

// Rory System Monitor Studio · integration with the Studio menu and with
// wallpapers (offscreen, temporary copy, real StudioController, real
// WallpaperSettings and the real "Cambiar a…" menu). Collector disabled.
ShellRoot {
    id: root
    readonly property string phase: Quickshell.env("INTEG_PHASE") || "menu"
    readonly property string out: Quickshell.env("INTEG_OUT") || "/tmp"
    property var failures: []
    property int checks: 0
    property var steps: []
    property int procStops: 0
    property var texts: ({})
    readonly property var overlay: overlays.instances.length ? overlays.instances[0] : null
    readonly property var layer: layers.instances.length ? layers.instances[0] : null
    readonly property var editor: editors.instances.length ? editors.instances[0] : null
    readonly property string keyA: "file:///tmp/rory-fondo-a.png"
    readonly property string keyB: "file:///tmp/rory-fondo-b.png"
    readonly property string keyC: "file:///tmp/rory-fondo-c.png"
    readonly property string keyD: "file:///tmp/rory-fondo-d.png"
    readonly property string keyE: "file:///tmp/rory-fondo-e.png"
    readonly property string keyF: "file:///tmp/rory-fondo-f.png"
    function check(value, message) { checks++; if (!value) { failures = failures.concat([message]); console.warn("CHECK FAILED:", message) } }
    function descendants(item) { let list = [item]; for (const c of (item.children || [])) list = list.concat(descendants(c)); if (item.contentItem && item.contentItem !== item && list.indexOf(item.contentItem) < 0) list = list.concat(descendants(item.contentItem)); return list }
    function named(item, name) { return descendants(item).find(i => i.objectName === name) || null }
    function run() {
        if (!steps.length) { finish(); return }
        const step = steps.shift()
        let wait = 0
        try { wait = step() || 0 } catch (e) { check(false, "exception: " + e.message + " " + e.stack) }
        pause.interval = Math.max(30, wait)
        pause.restart()
    }
    Timer { id: pause; repeat: false; onTriggered: root.run() }
    function grab(item, name) { item.grabToImage(result => result.saveToFile(root.out + "/" + name + ".png")); return 400 }
    function finish() {
        console.warn(failures.length ? "INTEG_FAIL " + JSON.stringify(failures) : "INTEG_PASS " + phase + " (" + checks + " comprobaciones)")
        Qt.quit()
    }
    function writeInfo(name, value) { info.path = root.out + "/" + name + ".json"; info.setText(JSON.stringify(value)) }
    function readInfo(name) { info.path = root.out + "/" + name + ".json"; return JSON.parse(info.text()) }
    FileView { id: info; blockLoading: true; atomicWrites: false }
    FileView { id: original; path: Quickshell.env("INTEG_ORIGINAL") || ""; blockLoading: true; printErrors: false }

    // Same stack as shell.qml (the parts the integration touches).
    ClockSettings { id: clock; storagePath: "file://" + Quickshell.shellPath(".clock-settings.ini") }
    ClockProfileManager { id: clocks; settings: clock }
    WallpaperSettings { id: wallpaper; profileManager: audio; studioController: studioCtl; studioVisibility: links.audioVisible }
    VisualizerHistory { id: history; settings: wallpaper }
    StudioProfileManager { id: audio; controller: history; settings: wallpaper; associationManager: links }
    StudioAssociations { id: links; storagePath: "file://" + Quickshell.shellPath(".studio-associations.ini"); clockManager: clocks; audioManager: audio; wallpaperSettings: wallpaper }
    StudioController { id: studioCtl; storagePath: "file://" + Quickshell.shellPath(".studio-settings.ini"); clockSettings: clock; wallpaperSettings: wallpaper; clockManager: clocks; audioManager: audio; screens: Quickshell.screens; associations: links }
    SysMonService {
        id: sysmon
        storagePath: "file://" + Quickshell.shellPath(".studio-settings.ini")
        disabledByTest: true
        monitorShown: false
        overlayShown: sysmon.settings.overlayEnabled && !monitorStudio.replacesLegacy
        studioShown: monitorStudio.layerShown
        studioNeed: monitorStudio.needCats
        studioRates: monitorStudio.rates
        studioInterval: monitorStudio.interval
        designer: monitorStudio
        Component.onCompleted: studioCtl.monitorService = sysmon
        onProcRunningChanged: if (!procRunning) root.procStops++
    }
    SysMonStudioSettings {
        id: monitorStudio
        storagePath: "file://" + Quickshell.shellPath(".studio-settings.ini")
        service: sysmon
        studio: studioCtl
        wallpaperSettings: wallpaper
    }
    Variants { id: overlays; model: Quickshell.screens; SysMonOverlay { studio: studioCtl; service: sysmon; replaced: monitorStudio.replacesLegacy } }
    Variants { id: layers; model: monitorStudio.view ? Quickshell.screens : []; SysMonStudioLayer { studio: studioCtl; monitor: monitorStudio } }
    Variants { id: editors; model: monitorStudio.editorUsed ? Quickshell.screens : []; SysMonStudioEditor { studio: studioCtl; monitor: monitorStudio } }
    Window {
        id: host; visible: true; width: 700; height: 900
        StudioNavigation { id: menu; width: 400; studio: studioCtl; targetScreen: Quickshell.screens[0]; destination: "home" }
        SysMonSettingsView { id: settingsView; y: 60; width: 600; height: 800; service: sysmon; studio: studioCtl }
    }

    Component.onCompleted: Qt.callLater(start)

    // --------------------------------------------------------------- helpers
    function metric(id, metricId, view, x, y) {
        const e = M.applyView(Object.assign(M.elementDefaults("metric"), {id: id, metric: metricId}), view)
        e.x = x; e.y = y
        return e
    }
    function setElements(list) { return monitorStudio.editStudio(d => { d.elements = list; d.nextId = 100 }, "") }
    function designA() { return [metric("a1", "cpu.total", "ring", 120, 140), metric("a2", "mem.percent", "hbar", 120, 300)] }
    function designB() { return [metric("b1", "cpu.temp", "needle", 900, 500), metric("b2", "net.rx", "line", 900, 700), metric("b3", "cpu.total", "text", 60, 60)] }

    function start() {
        if (phase === "menu") menuPhase()
        else if (phase === "switch") switchPhase()
        else if (phase === "restart1") restart1()
        else if (phase === "restart2") restart2()
        else if (phase === "preserve1") preserve(false)
        else if (phase === "preserve2") preserve(true)
        run()
    }

    // «Monitor de rendimiento» in the existing edit menu, plus the old access.
    function menuPhase() {
        steps.push(() => {
            const index = studioCtl.destinations.findIndex(d => d.id === "monitorStudio")
            check(index > 0, "monitorStudio is a Studio destination")
            check(menu.model[index] === "Monitor de rendimiento", "menu label: " + menu.model[index])
            check(menu.symbols[index] === "gauge", "menu icon like the other entries")
            const ids = studioCtl.destinations.map(d => d.id)
            check(ids.indexOf("audio") >= 0 && ids.indexOf("clock") >= 0 && ids.indexOf("phone") >= 0, "audio, clock and phone still in the menu")
            check(Math.abs(index - ids.indexOf("phone")) === 1, "next to the phone entry")
            studioCtl.open("clock", Quickshell.screens[0])
            check(clock.editorOpen, "clock editor opened from the menu")
            menu.activated(index)
            check(monitorStudio.editorOpen, "menu opens Rory System Monitor Studio directly")
            check(!clock.editorOpen && studioCtl.page === "" && !wallpaper.visualizerEditorOpen, "other editors and Studio pages closed")
            check(!studioCtl.monitorOpen, "without going through Monitor del sistema")
            return 700
        })
        steps.push(() => {
            check(editor && editor.visible && editor.shown, "editor window on the desktop")
            check(named(editor.contentItem, "monitorProfileBar") !== null && named(editor.contentItem, "monitorProfileBar").visible, "profile bar in the editor header, visible in the first section")
            check(monitorStudio.designData === "", "opening from the menu stores nothing")
            menu.activated(studioCtl.destinations.findIndex(d => d.id === "audio"))
            check(!monitorStudio.editorOpen && wallpaper.visualizerEditorOpen, "choosing another entry closes the monitor editor")
            studioCtl.open("monitorStudio", Quickshell.screens[0])
            check(monitorStudio.editorOpen && !wallpaper.visualizerEditorOpen, "open(monitorStudio)")
            studioCtl.toggle()
            check(!monitorStudio.editorOpen, "Studio toggle closes it like the clock editor")
            return 200
        })
        steps.push(() => {
            // Old access: Monitor del sistema › Ajustes › «Abrir el editor en el escritorio».
            for (const i of descendants(settingsView)) if (i.expanded !== undefined && i.title !== undefined) i.expanded = true
            const button = named(settingsView, "monitorStudioOpen")
            check(!!button && button.enabled, "settings button still there")
            studioCtl.openMonitor(Quickshell.screens[0])
            if (button) button.clicked()
            check(monitorStudio.editorOpen && !studioCtl.monitorOpen, "settings button still opens the editor")
            monitorStudio.closeEditor()
            return 100
        })
    }

    function switchPhase() {
        const mgr = monitorStudio.profileManager
        wallpaper.imageUrl = keyA
        steps.push(() => 1900)
        steps.push(() => {
            check(monitorStudio.currentKey === keyA && !monitorStudio.linkedHere && monitorStudio.designData === "", "fresh wallpaper A: default (original monitor)")
            check(overlay.visible && !mgr.dirty && !mgr.activeProfile, "original overlay, nothing to save")
            setElements(designA())
            texts.A = monitorStudio.designData
            check(mgr.dirty && !mgr.activeProfile, "edited without profile: draft with unsaved changes")
            procStops = 0
            wallpaper.imageUrl = keyB
            return 500
        })
        steps.push(() => {
            texts.pA = monitorStudio.linkOf(keyA)
            check(texts.pA !== "" && monitorStudio.profileName(texts.pA) === "Composición de rory-fondo-a", "A's unsaved design kept as a profile linked to A")
            check(monitorStudio.designText(monitorStudio.profiles.find(p => p.id === texts.pA).design) === texts.A, "A's profile identical to the edited design")
            check(monitorStudio.currentKey === keyB && monitorStudio.designData === "" && !monitorStudio.linkedHere, "B without profile shows the default")
            check(overlay.visible && !monitorStudio.layerShown, "B: original overlay back, studio surface hidden")
            setElements(designB()); texts.B = monitorStudio.designData
            check(mgr.createProfile("Monitor B") !== "" && !mgr.dirty && mgr.activeProfile.name === "Monitor B", "saved as a new named profile")
            texts.pB = mgr.activeId
            check(monitorStudio.linkOf(keyB) === texts.pB, "the new profile is used on B")
            monitorStudio.openEditor(Quickshell.screens[0], "b1")
            wallpaper.imageUrl = keyA
            return 500
        })
        steps.push(() => {
            check(monitorStudio.designData === texts.A && mgr.activeId === texts.pA && !mgr.dirty, "A recovered exactly, its profile active and saved")
            check(monitorStudio.undoStack.length === 0, "undo history does not cross wallpapers")
            check(monitorStudio.editorOpen && monitorStudio.selection.length === 0 && monitorStudio.view.elements.length === 2, "open editor follows the new wallpaper")
            monitorStudio.setElements(["a1"], "x", 333)
            texts.A2 = monitorStudio.designData
            check(mgr.dirty, "modified: unsaved changes shown")
            // Loading another profile with unsaved changes asks first.
            check(!mgr.activateProfile(texts.pB) && !!mgr.pendingChange, "loading with unsaved changes asks")
            mgr.resolvePending("cancel")
            check(monitorStudio.designData === texts.A2, "cancel keeps the edit")
            check(procStops === 0, "collector never stopped while switching (" + procStops + ")")
            monitorStudio.closeEditor()
            wallpaper.imageUrl = keyB
            return 500
        })
        steps.push(() => {
            check(monitorStudio.designText(monitorStudio.profiles.find(p => p.id === texts.pA).design) === texts.A2, "A's changes saved into its profile on the change")
            check(monitorStudio.designData === texts.B && monitorStudio.designText(monitorStudio.profiles.find(p => p.id === texts.pB).design) === texts.B, "B back; its profile untouched")
            check(layer && layer.visible, "B: studio surface shown")
            check(procStops === 0, "collector never stopped (" + procStops + ")")
            wallpaper.imageUrl = keyC
            return 500
        })
        steps.push(() => {
            // C reuses A's profile, then gets an independent copy.
            check(monitorStudio.linkWallpaper(keyC, texts.pA) && monitorStudio.designData === texts.A2 && monitorStudio.linkedHere, "A's profile reused on C")
            texts.pC = mgr.duplicateProfile(texts.pA)
            check(monitorStudio.linkWallpaper(keyC, texts.pC) && mgr.activeId === texts.pC, "independent copy linked to C")
            monitorStudio.setElements(["a1"], "x", 777)
            check(mgr.saveProfile(texts.pC, false) && !mgr.dirty, "save changes into the current profile")
            texts.C = monitorStudio.designData
            check(monitorStudio.designText(monitorStudio.profiles.find(p => p.id === texts.pA).design) === texts.A2, "the copy is not linked: A unchanged")
            monitorStudio.setShownHere(false)
            check(!monitorStudio.layerShown && monitorStudio.replacesLegacy && !overlay.visible, "monitor hidden on C only")
            monitorStudio.setDefault("profile", texts.pB)
            wallpaper.imageUrl = keyE
            return 500
        })
        steps.push(() => {
            check(monitorStudio.designData === texts.B && mgr.activeId === texts.pB && !monitorStudio.linkedHere, "E shows the default profile")
            monitorStudio.setElements(["b1"], "x", 50)
            texts.E = monitorStudio.designData
            monitorStudio.setDefault("hidden", "")
            check(monitorStudio.designData === texts.E, "changing the default keeps E's unsaved edit")
            wallpaper.imageUrl = keyF
            return 500
        })
        steps.push(() => {
            texts.pE = monitorStudio.linkOf(keyE)
            check(texts.pE !== "" && texts.pE !== texts.pB, "E's edit became its own profile")
            check(monitorStudio.designText(monitorStudio.profiles.find(p => p.id === texts.pB).design) === texts.B, "the default profile is not modified")
            check(!monitorStudio.layerShown && !overlay.visible && !monitorStudio.linkedHere, "F (default hidden): nothing drawn")
            monitorStudio.setDefault("original", "")
            check(overlay.visible && !monitorStudio.active, "default back to the original monitor")
            // Rename and delete through the shared profile bar contract.
            check(mgr.renameProfile(texts.pE, "Mi monitor E") && monitorStudio.profileName(texts.pE) === "Mi monitor E", "renamed")
            check(!mgr.renameProfile(texts.pE, "Monitor B") && mgr.error !== "", "duplicate names refused")
            mgr.requestDelete(texts.pE); mgr.confirmDelete(true)
            check(!monitorStudio.profiles.some(p => p.id === texts.pE) && monitorStudio.linkOf(keyE) === "", "deleted profile: E falls back to the default")
            wallpaper.imageUrl = keyC
            return 500
        })
        steps.push(() => {
            check(monitorStudio.designData === texts.C && !monitorStudio.shownHere && !overlay.visible, "C: profile and visibility recovered")
            monitorStudio.setShownHere(true)
            check(layer && layer.visible, "C shown again")
            const text = mgr.exportText(texts.pC)
            const back = mgr.importText(text)
            check(back !== "" && monitorStudio.designText(monitorStudio.profiles.find(p => p.id === back).design) === texts.C, "export and import")
            return 200
        })
    }

    // Restart: two wallpapers edited; the last one is still on screen when the
    // shell stops (its composition only lives in the design on screen).
    function restart1() {
        wallpaper.imageUrl = keyA
        steps.push(() => 1900)
        steps.push(() => { setElements(designA()); texts.A = monitorStudio.designData; wallpaper.imageUrl = keyB; return 500 })
        steps.push(() => {
            setElements(designB()); texts.B = monitorStudio.designData
            monitorStudio.setElements(["b1"], "rotation", 30); texts.B = monitorStudio.designData
            writeInfo("restart", texts)
            check(monitorStudio.currentKey === keyB, "on B before restart")
            return 1500   // Settings flush
        })
    }
    function restart2() {
        const saved = readInfo("restart")
        steps.push(() => {
            check(monitorStudio.designData === saved.B, "after restart B's design is on screen at once")
            check(wallpaper.imageUrl === keyB, "wallpaper B kept")
            return 1900
        })
        steps.push(() => {
            check(monitorStudio.currentKey === keyB && monitorStudio.designData === saved.B && monitorStudio.profileManager.dirty, "B's unsaved design survives the restart")
            check(monitorStudio.designText(monitorStudio.profiles.find(p => p.id === monitorStudio.linkOf(keyA)).design) === saved.A, "A's profile persisted")
            wallpaper.imageUrl = keyA
            return 500
        })
        steps.push(() => {
            check(monitorStudio.designData === saved.A, "switching after restart recovers A")
            check(monitorStudio.designText(monitorStudio.profiles.find(p => p.id === monitorStudio.linkOf(keyB)).design) === saved.B, "B (with its rotation) saved as its profile")
            wallpaper.imageUrl = keyB
            return 500
        })
        steps.push(() => { check(monitorStudio.designData === saved.B && M.find(monitorStudio.view.elements, "b1").rotation === 30, "B recovered with its rotation"); return 100 })
    }

    // The user's current design (pre-integration INI, active wallpaper).
    function preserve(again) {
        const key = Quickshell.env("INTEG_KEY")
        const text = original.text().replace(/\n$/, "")
        steps.push(() => {
            check(text.length > 1000, "original design loaded (" + text.length + " bytes)")
            check(monitorStudio.designData === text, "design on screen identical before anything runs")
            return 600
        })
        steps.push(() => grab(layer.contentItem, again ? "restart" : "before"))
        steps.push(() => 1600)
        steps.push(() => {
            check(monitorStudio.currentKey === key, "associated with the active wallpaper")
            const pid = monitorStudio.linkOf(key)
            check(pid !== "" && monitorStudio.profileManager.activeId === pid && !monitorStudio.profileManager.dirty, "saved as a named profile linked to that wallpaper, no unsaved changes")
            check(monitorStudio.designText(monitorStudio.profiles.find(p => p.id === pid).design) === text, "the profile holds the identical design")
            check(monitorStudio.designData === text, "stored text byte for byte identical")
            check(monitorStudio.view.elements.length === M.parse(text).elements.length, "no indicator lost (" + monitorStudio.view.elements.length + ")")
            check(monitorStudio.defaultMode === "original", "other wallpapers: original monitor by default")
            if (again) return 100
            wallpaper.imageUrl = keyB
            return 500
        })
        if (again) return
        steps.push(() => {
            check(monitorStudio.designData === "" && overlay.visible, "another wallpaper shows the original monitor")
            wallpaper.imageUrl = key
            return 600
        })
        steps.push(() => {
            check(monitorStudio.designData === text, "back on the active wallpaper: identical design")
            return grab(layer.contentItem, "after")
        })
        steps.push(() => 1500)
    }
}
