import QtQuick
import QtQuick.Controls
import Quickshell
import "decor"
import "decor/DecorKit.js" as Kit

// Runs inside Quickshell (offscreen) with isolated files: instantiates the new
// Studio pages and the monitor views with real controllers, edits decorations
// through the editor API and checks the document that reaches disk. Optional
// screenshots go to RORY_DECOR_SHOTS.
ShellRoot {
    id: tests
    function verify(value, message) { if (!value) throw new Error(message || "verify failed") }
    function compare(actual, expected, message) {
        if (JSON.stringify(actual) !== JSON.stringify(expected))
            throw new Error((message ? message + ": " : "") + "expected " + JSON.stringify(expected) + ", got " + JSON.stringify(actual))
    }
    property int step: 0
    property var failures: []
    property string shots: Quickshell.env("RORY_DECOR_SHOTS") || ""

    ClockSettings { id: clock; storagePath: "file://" + Quickshell.shellPath(".clock-settings.ini") }
    ClockProfileManager { id: clocks; settings: clock }
    DeckWallpaperObserver { id: deck; endpoint: ""; referenceOutput: "DP-1" }
    WallpaperSettings { id: wallpaper; profileManager: audio; studioVisibility: links.audioVisible; observedWallpaper: deck.path }
    VisualizerHistory { id: history; settings: wallpaper }
    StudioProfileManager { id: audio; controller: history; settings: wallpaper; associationManager: links }
    StudioAssociations { id: links; storagePath: "file://" + Quickshell.shellPath(".studio-associations.ini"); clockManager: clocks; audioManager: audio; wallpaperSettings: wallpaper }
    StudioController { id: ctl; storagePath: "file://" + Quickshell.shellPath(".studio-settings.ini"); clockSettings: clock; wallpaperSettings: wallpaper; clockManager: clocks; audioManager: audio; screens: [{name: "test"}] }
    SysMonService {
        id: sysmon
        storagePath: "file://" + Quickshell.shellPath(".studio-settings.ini")
        monitorShown: tests.step >= 1
        Component.onCompleted: ctl.monitorService = sysmon
    }

    FloatingWindow {
        id: window
        implicitWidth: 980
        implicitHeight: 1400
        visible: true
        color: "#140a0e"
        Flickable {
            anchors.fill: parent
            contentHeight: column.implicitHeight
            Column {
                id: column
                width: parent.width
                padding: 16
                spacing: 16
                Loader { id: decorations; width: 940; active: false; sourceComponent: DecorationsEditor { studio: ctl } }
                Loader { id: performance; width: 940; active: false; sourceComponent: PerformanceEditor { studio: ctl } }
                Loader { id: roryView; width: 940; active: false
                    sourceComponent: SysMonRoryView { service: sysmon; ui: ({accent: "#ff5b6e", accent2: "#c91933", text: "#eee", strong: "#fff", muted: "#bbb", faint: "#888", border: "#444", track: "#333", bg: "#101010", field: "#181818", surface: "#1c1c1c", hover: "#222", selected: "#331018", danger: "#f55", saved: "#7c7"})
                        levelColor: (v, w, c) => "#ff5b6e" } }
                Loader { id: settingsView; width: 940; active: false; sourceComponent: SysMonSettingsView { service: sysmon; studio: ctl } }
                Loader { id: home; width: 940; active: false; sourceComponent: StudioHome { studio: ctl } }
            }
        }
    }

    function shot(name, item, then) {
        if (!shots || !item) { then(); return }
        item.grabToImage(result => { result.saveToFile(shots + "/" + name + ".png"); then() })
    }

    function testDocumentDefaults() {
        // The universal system starts empty: the desktop does not change.
        compare(Object.keys(DecorBus.document.components).filter(id => DecorBus.document.components[id].layers.length), [], "default layers")
        compare(DecorBus.document.performance.profile, "quality", "default profile")
        compare(DecorBus.perf.profile, "quality")
        verify(DecorBus.perf.ambient, "ambient on by default")
    }

    function testEditorOperations() {
        const editor = decorations.item
        verify(editor, "DecorationsEditor instantiated")
        compare(editor.target, "rorybar")
        editor.addMotif("roses.rose")
        compare(DecorBus.config("rorybar").layers.length, 1, "layer added")
        const id = editor.selectedId
        verify(id !== "", "new layer selected")
        editor.set("size", 999)
        compare(DecorBus.config("rorybar").layers[0].size, 260, "size clamped by normalization")
        editor.set("ambient.type", "sway")
        compare(DecorBus.config("rorybar").layers[0].ambient.type, "sway")
        editor.duplicate(id)
        compare(DecorBus.config("rorybar").layers.length, 2, "duplicated")
        verify(editor.selectedId !== id, "copy selected")
        editor.move(editor.selectedId, -1)
        compare(DecorBus.config("rorybar").layers[1].id, id, "reordered")
        editor.remove(editor.selectedId)
        compare(DecorBus.config("rorybar").layers.length, 1, "removed")
        compare(editor.selected.id, id, "selection falls back")
        // Other components are untouched.
        compare(DecorBus.config("phone").layers.length, 0)
        // Combos for every component and a profile round trip.
        ctl.decorTarget = "phone"
        compare(editor.target, "phone")
        editor.mutate(d => d.components.phone.layers = Kit.comboLayers("starry-night", "phone"))
        verify(DecorBus.config("phone").layers.length >= 2, "combo applied to phone")
        editor.mutate(d => { d.profiles["Prueba"] = {components: Kit.copy(d.components), created: 1}; d.activeProfile = "Prueba" })
        compare(Object.keys(DecorBus.document.profiles), ["Prueba"])
        editor.mutate(d => { for (const cid of Kit.componentIds) d.components[cid] = Kit.emptyComponent() })
        compare(DecorBus.config("phone").layers.length, 0, "reset all")
        editor.mutate(d => { for (const cid of Object.keys(d.profiles.Prueba.components)) d.components[cid] = Kit.copy(d.profiles.Prueba.components[cid]) })
        compare(DecorBus.config("rorybar").layers.length, 1, "profile restored rorybar")
        verify(DecorBus.config("phone").layers.length >= 2, "profile restored phone")
        // Studio keeps the decorated component visible.
        ctl.open("decorations", null)
        compare(ctl.decorPreview, "phone")
        verify(ctl.phonePreview, "phone preview while decorating the phone")
        ctl.decorTarget = "rorybar"
        compare(ctl.decorPreview, "rorybar")
        verify(!ctl.phonePreview)
        ctl.close()
        compare(ctl.decorPreview, "")
    }

    function testPerformance() {
        const editor = performance.item
        verify(editor, "PerformanceEditor instantiated")
        editor.setCustom("particleLimit", 5)
        compare(DecorBus.document.performance.profile, "custom", "editing a value switches to custom")
        compare(DecorBus.document.performance.custom.particleLimit, 5)
        compare(DecorBus.perf.particleLimit, 5)
        editor.setPerf(p => p.profile = "saver")
        compare(DecorBus.perf.ambient, false)
        compare(sysmon.interval, 2000, "saver slows the monitor graphs")
        editor.setPerf(p => p.profile = "quality")
        compare(sysmon.interval, 1000)
        // Runtime adaptation is not saved.
        const runtime = Kit.effectivePerformance(Kit.normalizePerformance({profile: "quality", auto: {battery: "saver"}}), {onBattery: true})
        compare(runtime.profile, "saver")
        compare(runtime.chosen, "quality")
    }

    function testMonitor() {
        verify(sysmon.running, "sampler runs while shown")
        verify(sysmon.hello !== null, "hello received: " + sysmon.error)
        verify(sysmon.sample !== null, "sample received")
        verify(sysmon.series("cpu").length >= 1, "cpu history recorded")
        verify(sysmon.latest("rx") !== null && sysmon.latest("cpu") === sysmon.series("cpu")[sysmon.series("cpu").length - 1], "latest() follows the history")
        verify(sysmon.sample.cpu.threads.length === sysmon.hello.cpu.threads, "per-thread usage")
        verify(sysmon.sample.mem.total > 0)
        compare(sysmon.bytes(1536), "1.5 KiB")
        compare(sysmon.duration(3700), "1 h 1 min")
        compare(sysmon.level(80, 70, 90), "warn")
        compare(sysmon.level(null, 70, 90), "none")
        verify(roryView.item && settingsView.item && home.item, "monitor views and home instantiated")
    }

    Timer {
        interval: 60; repeat: true; running: true
        property int ticks: 0
        onTriggered: {
            ticks++
            try {
                if (tests.step === 0) {
                    if (!links.ready || !DecorBus.loaded) { if (ticks > 120) throw new Error("not ready"); return }
                    tests.testDocumentDefaults()
                    decorations.active = performance.active = roryView.active = settingsView.active = home.active = true
                    tests.step = 1
                    ticks = 0
                } else if (tests.step === 1) {
                    if (sysmon.series("cpu").length < 2 && ticks < 120) return
                    tests.testEditorOperations()
                    tests.testPerformance()
                    tests.testMonitor()
                    tests.step = 2
                    ticks = 0
                } else if (tests.step === 2) {
                    if (ticks < 15) return
                    stop()
                    DecorBus.flush()
                    tests.verify(decorations.item.selected !== null, "inspector has a layer after switching components")
                    tests.shot("decorations", decorations.item, () => tests.shot("window", column, () => {
                        console.log("DECOR_UI_TEST_PASS")
                        Qt.quit()
                    }))
                }
            } catch (e) {
                stop()
                console.error("DECOR_UI_TEST_FAIL: " + e.message + "\n" + e.stack)
                Qt.quit()
            }
        }
    }
}
