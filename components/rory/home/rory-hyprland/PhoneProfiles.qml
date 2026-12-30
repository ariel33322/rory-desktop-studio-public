pragma ComponentBehavior: Bound
import QtQuick
import QtCore
import Quickshell
import Quickshell.Io
import "PhoneStyle.js" as Style
import "WallpaperIdentity.js" as Wallpaper

// Visual profiles of the Crimson Noir phone, linked to wallpapers through
// StudioAssociations (entry.phoneProfile / defaults.phoneProfile). Only the
// visual part of the shared phone document is stored and applied: size and
// position, appearance, colours, transparencies, icon layout and animations,
// plus the phone's own home and lock wallpapers (the fondo.txt and
// fondo-bloqueo.txt files of Crimson Noir, which it watches and applies live).
// Behaviour (lock screen, focus, search…), installed apps, organisation and
// personal data are never touched. Applying writes the document the phone
// already watches: it is never opened, restarted or interrupted.
Item {
    id: root
    visible: false; width: 0; height: 0
    required property url storagePath
    required property var phone          // PhoneSettings
    property var associations: null
    property var wallpaperSettings: null

    Settings {
        id: store
        location: root.storagePath
        category: "RoryPhoneProfiles"
        property string profiles: "[]"
        property string active: ""       // profile on the phone now ("" = no profile)
        property string fallback: ""     // visual settings used while no profile applies
        property string current: ""      // wallpaper the phone state belongs to
    }
    readonly property var visualKeys: ["colors"].concat(Style.categories.general, Style.categories.appearance,
        Style.categories.icons, Style.categories.animation)
    // Crimson Noir's data folder: Quickshell names it after the md5 of its shell path.
    // Offscreen tests never touch the real phone folder.
    readonly property string dataDir: Quickshell.env("RORY_PHONE_DATA")
        || (Quickshell.env("QT_QPA_PLATFORM") === "offscreen" ? Quickshell.shellPath(".phone-data-test")
        : (Quickshell.env("XDG_DATA_HOME") || (Quickshell.env("HOME") + "/.local/share")) + "/quickshell/by-shell/" + Qt.md5(phone.phoneShell))
    FileView { id: homeFile; path: root.dataDir + "/fondo.txt"; blockLoading: true; watchChanges: true; printErrors: false; onFileChanged: reload() }
    FileView { id: lockFile; path: root.dataDir + "/fondo-bloqueo.txt"; blockLoading: true; watchChanges: true; printErrors: false; onFileChanged: reload() }
    readonly property var wallpaperKeys: ["homeWallpaper", "lockWallpaper"]
    function wallpaperValid(url) { return url === "" || /^file:\/\/\/.*\.(png|jpe?g|webp)$/i.test(url) }
    function wallpaperFile(key) { return key === "homeWallpaper" ? homeFile : lockFile }
    function wallpaperNow(key) { const f = wallpaperFile(key); return f.loaded ? f.text().trim() : "" }
    readonly property var profiles: { try { const l = JSON.parse(store.profiles); return Array.isArray(l) ? l : [] } catch (e) { return [] } }
    readonly property string activeId: store.active
    property string error: ""
    property bool ready: false

    function visual(config) {
        const out = {}
        for (const k of visualKeys) if (config[k] !== undefined) out[k] = Style.copy(config[k])
        return out
    }
    function live() {
        const out = visual(phone.config)
        for (const k of wallpaperKeys) out[k] = wallpaperNow(k)
        return out
    }
    function same(a, b) { return JSON.stringify(a) === JSON.stringify(b) }
    function find(id) { return profiles.find(p => p.id === id) || null }
    function profileName(id) { const p = find(id); return p ? p.name : "" }
    function writeProfiles(list) { store.profiles = JSON.stringify(list) }
    function uniqueName(name) {
        let out = name, i = 2
        while (profiles.some(p => p.name === out)) out = name + " (" + (i++) + ")"
        return out
    }
    function newId() { return "phone-" + Date.now().toString(36) + "-" + Math.random().toString(36).slice(2, 7) }
    // Applies only when something visual changes (no needless file writes).
    function apply(snapshot) {
        if (!snapshot) return true
        // Wallpapers: written only when they change (profiles saved before they
        // existed keep the current images).
        for (const k of wallpaperKeys) {
            const url = snapshot[k]
            if (typeof url === "string" && wallpaperValid(url) && url !== wallpaperNow(k)) wallpaperFile(k).setText(url)
        }
        const rest = visual(snapshot)
        if (same(visual(Object.assign({}, phone.config, rest)), visual(phone.config))) return true
        if (!phone.editMany(rest)) { error = phone.error; return false }
        return true
    }
    // Home or lock wallpaper of one profile; the same image may be used by any number of profiles.
    function setWallpaper(id, key, url) {
        const p = find(id)
        const clean = url ? Wallpaper.normalize(String(url)) : ""
        if (!p || wallpaperKeys.indexOf(key) < 0 || !wallpaperValid(clean)) return false
        writeProfiles(profiles.map(x => x.id === id ? Object.assign({}, x, {visual: Object.assign({}, x.visual, {[key]: clean})}) : x))
        if (store.active === id) apply({[key]: clean})
        return true
    }
    function wallpaperOf(id, key) { const p = find(id); return p && typeof p.visual[key] === "string" ? p.visual[key] : "" }

    // ---------------------------------------------------------------- profiles
    function saveCurrent(name) {
        const id = newId()
        writeProfiles(profiles.concat([{id: id, name: uniqueName((name || "Teléfono").trim().slice(0, 80) || "Teléfono"), visual: live()}]))
        return id
    }
    function duplicate(id) {
        const p = find(id)
        if (!p) return ""
        const copyId = newId()
        writeProfiles(profiles.concat([{id: copyId, name: uniqueName(p.name + " (copia)"), visual: Style.copy(p.visual)}]))
        return copyId
    }
    function rename(id, name) {
        const clean = (name || "").trim().slice(0, 80)
        if (clean) writeProfiles(profiles.map(p => p.id === id ? Object.assign({}, p, {name: clean}) : p))
    }
    function remove(id) {
        if (!find(id)) return
        if (store.active === id) { store.fallback = JSON.stringify(live()); store.active = "" }
        writeProfiles(profiles.filter(p => p.id !== id))
        if (associations) associations.forgetPhoneProfile(id)
    }

    // ---------------------------------------------------------------- wallpapers
    function target() {
        if (!associations || !wallpaperSettings) return ""
        const id = associations.phoneProfile(wallpaperSettings.activeWallpaper)
        return find(id) ? id : ""
    }
    function wallpaperKey() {
        try { return wallpaperSettings ? Wallpaper.normalize(wallpaperSettings.activeWallpaper) : "" } catch (e) { return "" }
    }
    // Saves the outgoing state (into its profile, or as the fallback) and
    // applies the profile of the wallpaper on screen.
    function sync() {
        if (!phone.ready || !associations || !associations.ready) return
        const key = wallpaperKey()
        if (!key) return
        const next = target()
        ready = true
        if (next === store.active && key === store.current) return
        const now = live()
        if (store.active && find(store.active)) {
            const p = find(store.active)
            if (!same(p.visual, now)) writeProfiles(profiles.map(x => x.id === p.id ? Object.assign({}, x, {visual: now}) : x))
        } else {
            store.fallback = JSON.stringify(now)
        }
        store.current = key
        if (next === store.active) return
        if (next) apply(find(next).visual)
        else { try { if (store.fallback) apply(JSON.parse(store.fallback)) } catch (e) {} }
        store.active = next
    }
    Timer { id: debounce; interval: root.ready ? 250 : 1500; onTriggered: root.sync() }
    Connections { target: root.wallpaperSettings; function onActiveWallpaperChanged() { debounce.restart() } }
    Connections { target: root.associations; function onDocumentChanged() { debounce.restart() } function onReadyChanged() { debounce.restart() } }
    Connections { target: root.phone; function onReadyChanged() { debounce.restart() } }
    Component.onCompleted: debounce.restart()
}
