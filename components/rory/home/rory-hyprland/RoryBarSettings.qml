pragma ComponentBehavior: Bound
import QtQuick
import QtCore
import "RoryBarStyle.js" as Style

// Persistent customization of RoryBar. Stored as one JSON document next to the
// other Studio settings; a missing document means the original bar.
Item {
    id: settings
    width: 0; height: 0; visible: false
    required property url storagePath
    readonly property var config: {
        try { return Style.read(saved.data) }
        catch (_) { return Style.defaults() }
    }
    property string error: ""
    function store(next) {
        saved.data = JSON.stringify(next)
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
    // Sustituye todos los ajustes (validados; lo desconocido o inválido vuelve a su valor original).
    function replace(next) {
        try {
            const clean = Style.read(next)
            if (JSON.stringify(clean) === JSON.stringify(config)) return true
            return store(clean)
        } catch (e) { error = String(e.message || e); return false }
    }
    function applyPreset(name) {
        try { return store(Style.preset(config, name)) }
        catch (e) { error = String(e.message || e); return false }
    }
    Settings {
        id: saved
        location: settings.storagePath
        category: "RoryBarStyle"
        property string data: ""
    }
}
