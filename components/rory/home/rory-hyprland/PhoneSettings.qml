pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import "PhoneStyle.js" as Style

// Persistent customization of the Crimson Noir phone (~/crimson-noir). Stored as
// one JSON document that the phone watches, so every edit is applied live.
// Also tells the phone which theme Studio uses and drives its live preview.
Item {
    id: settings
    width: 0; height: 0; visible: false
    required property string path
    // Effective Studio theme, used by the phone's "Seguir el tema de Studio".
    property string studioTheme: "crimson"
    readonly property string phoneShell: Quickshell.env("RORY_PHONE_SHELL")
        || (Quickshell.env("HOME") + "/crimson-noir/shell.qml")
    // Offscreen tests never talk to the real phone.
    readonly property bool ipcEnabled: Quickshell.env("QT_QPA_PLATFORM") !== "offscreen"
    property var document: Style.parseDocument("")
    readonly property var config: document.settings
    readonly property string phoneTheme: Style.effectiveTheme(config, studioTheme)
    property string error: ""
    // Last answer of the phone ("" while unknown): {visible, theme, pages, ...}.
    property var phoneStatus: null
    property bool phoneReachable: false
    property bool ready: false

    function store(next) {
        document = {version: Style.version, studioTheme: studioTheme, settings: next}
        file.setText(Style.serialize(next, studioTheme))
        error = ""
        return true
    }
    function edit(key, value) { return editMany({[key]: value}) }
    function editMany(changes) {
        try { return store(Style.edit(config, changes)) }
        catch (e) { error = String(e.message || e); return false }
    }
    function editColor(theme, key, value) {
        const colors = Style.copy(config.colors)
        colors[theme] = Object.assign({}, colors[theme], {[key]: value})
        if (!value) delete colors[theme][key]
        return edit("colors", colors)
    }
    function reset(category, theme) {
        try { return store(Style.reset(config, category, theme)) }
        catch (e) { error = String(e.message || e); return false }
    }
    function resetAll() {
        let next = config
        for (const category of Object.keys(Style.categories)) next = Style.reset(next, category)
        next = Style.reset(Style.reset(next, "colors", "crimson"), "colors", "sakura")
        return store(next)
    }
    function applyPreset(name) {
        try { return store(Style.preset(config, name)) }
        catch (e) { error = String(e.message || e); return false }
    }

    // ── Phone IPC ──────────────────────────────────────────────────────
    function call(fn, args) {
        if (!ipcEnabled) return false
        Quickshell.execDetached(["qs", "ipc", "-p", phoneShell, "call", "crimsonNoir", fn].concat(args || []))
        return true
    }
    function preview(on) { call("preview", [on ? "true" : "false"]); if (on) refreshStatus() }
    function replay() { call("replay") }
    function openDrawer() { call("openDrawer") }
    function showHome() { call("showHome") }
    function resetOrganization() { call("resetOrganization"); refreshStatus() }
    function refreshStatus() {
        if (!ipcEnabled || statusProcess.running) return
        statusDelay.restart()
    }
    Timer { id: statusDelay; interval: 450; onTriggered: statusProcess.running = true }
    Process {
        id: statusProcess
        command: ["qs", "ipc", "-p", settings.phoneShell, "call", "crimsonNoir", "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    settings.phoneStatus = JSON.parse(text.trim())
                    settings.phoneReachable = true
                } catch (_) {
                    settings.phoneStatus = null
                    settings.phoneReachable = false
                }
            }
        }
        onExited: code => { if (code !== 0) { settings.phoneStatus = null; settings.phoneReachable = false } }
    }

    // Keep the theme the phone follows in sync, without touching other settings.
    onStudioThemeChanged: if (ready && document.studioTheme !== studioTheme) store(config)

    FileView {
        id: file
        path: settings.path
        blockLoading: true
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: settings.document = Style.parseDocument(text())
        onLoadFailed: settings.document = Style.parseDocument("")
        onSaveFailed: settings.error = "No se pudieron guardar los ajustes del teléfono en " + settings.path
    }
    Component.onCompleted: {
        document = Style.parseDocument(file.text())
        ready = true
        // Writes the document once if it is missing or the theme changed meanwhile.
        if (!file.text().trim() || document.studioTheme !== studioTheme) store(config)
    }
}
