pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Services.UPower
import "PhoneStyle.js" as Style
import "PhoneOrganizer.js" as Org
import "decor"

// Crimson Noir: animated phone launcher. Appearance, animations and behavior
// come from Rory Desktop Studio (Super+P › Teléfono) through a watched JSON
// document; the organization of apps (pages, folders, dock, favorites) is
// edited on the phone itself and stored in this shell's data directory.
ShellRoot {
    PanelWindow {
        id: phoneWindow

        // ── Settings shared with Studio ─────────────────────────────────
        readonly property string settingsPath: Quickshell.env("RORY_PHONE_SETTINGS")
            || (Quickshell.env("HOME") + "/rory-hyprland/.phone-settings.json")
        readonly property string studioShell: Quickshell.env("RORY_STUDIO_SHELL")
            || (Quickshell.env("HOME") + "/rory-hyprland/shell.qml")
        property string settingsRaw: ""
        readonly property var shared: Style.parseDocument(settingsRaw)
        readonly property var cfg: shared.settings
        readonly property string theme: Style.effectiveTheme(cfg, shared.studioTheme)
        readonly property var pal: buildPalette(cfg, theme)

        function buildPalette(settings, themeId) {
            const result = {}
            for (const key of Style.colorKeys) result[key] = Style.color(settings, themeId, key)
            result.tile = Style.color(settings, themeId, "tile", settings.tileOpacity)
            result.tileBorder = Style.color(settings, themeId, "tileBorder", settings.tileOpacity)
            result.folder = Style.color(settings, themeId, "tile", Math.min(1, settings.tileOpacity * 1.15))
            result.dock = Style.color(settings, themeId, "dock", settings.dockOpacity)
            result.dockBorder = Style.color(settings, themeId, "dockBorder", settings.dockOpacity)
            result.chip = Style.color(settings, themeId, "chip", settings.chipOpacity)
            result.chipBorder = Style.color(settings, themeId, "chipBorder", settings.chipOpacity)
            result.drawer = Style.color(settings, themeId, "drawer", settings.drawerOpacity)
            result.placeholder = themeId === "sakura" ? "#c694af" : "#a5a0a7"
            return result
        }
        // Duration of an animation, after the global speed. 0 when animations are off.
        function d(ms) { return cfg.animate ? Math.max(0, Math.round(ms / cfg.speed)) : 0 }
        function easing(name) {
            switch (name) {
            case "OutQuint": return Easing.OutQuint
            case "InQuint": return Easing.InQuint
            case "OutExpo": return Easing.OutExpo
            case "InExpo": return Easing.InExpo
            case "OutBack": return Easing.OutBack
            case "InBack": return Easing.InBack
            case "OutSine": return Easing.OutSine
            case "InSine": return Easing.InSine
            case "Linear": return Easing.Linear
            case "InCubic": return Easing.InCubic
            default: return Easing.OutCubic
            }
        }
        function reloadSettings() {
            settingsFile.reload()
            settingsRaw = settingsFile.text()
        }

        // ── Geometry ────────────────────────────────────────────────────
        readonly property real screenWidth: screen?.width ?? 1920
        readonly property real screenHeight: screen?.height ?? 1080
        readonly property real fitScale: Math.min((screenWidth - 16) / cfg.width, (screenHeight - 16) / cfg.height)
        readonly property real phoneScale: cfg.autoFit ? Math.max(.2, Math.min(cfg.scale, fitScale)) : cfg.scale
        readonly property real diagonal: Math.hypot(cfg.width, cfg.height) * phoneScale
        readonly property string entryDirection: {
            if (cfg.direction !== "auto") return cfg.direction
            if (cfg.vAlign === "top") return "top"
            if (cfg.vAlign === "bottom") return "bottom"
            if (cfg.hAlign === "left") return "left"
            if (cfg.hAlign === "right") return "right"
            return "bottom"
        }

        anchors {
            left: cfg.hAlign === "left"
            right: cfg.hAlign === "right"
            top: cfg.vAlign === "top"
            bottom: cfg.vAlign === "bottom"
        }
        implicitWidth: Math.min(screenWidth, Math.ceil(diagonal + 90 + (cfg.hAlign === "center" ? 0 : cfg.marginX)))
        implicitHeight: Math.min(screenHeight, Math.ceil(diagonal + 90 + (cfg.vAlign === "center" ? 0 : cfg.marginY)))
        color: "transparent"
        exclusiveZone: 0
        focusable: true
        visible: false
        // While Studio previews the phone, only the phone itself takes input.
        mask: previewPinned || !cfg.closeOnFocusLoss ? previewRegion : null
        Region { id: previewRegion; item: phoneHit }

        // ── State ───────────────────────────────────────────────────────
        property bool drawerOpen: false
        property bool wallpaperOptionsOpen: false
        property string wallpaperTarget: ""
        property url wallpaperUrl: ""
        property url lockWallpaperUrl: ""
        property bool closing: false
        property bool reopenAfterClose: false
        property bool previewPinned: false
        property bool skipLockOnce: false
        property var pendingApp: null
        property string pendingAppId: ""
        property string launchKey: ""
        property date now: new Date()
        property string drawerFilter: "all"
        property int drawerIndex: -1
        property var contextData: null
        property string contextSource: ""
        property var contextEntries: []
        property var openFolder: null
        property point folderOrigin: Qt.point(0, 0)
        property bool renamingFolder: false

        onDrawerIndexChanged: if (drawerIndex >= 0) drawerGrid.positionViewAtIndex(drawerIndex, GridView.Contain)

        signal iconsHide(string group)
        signal iconsPlay(string group)

        // ── Organization ────────────────────────────────────────────────
        property var org: Org.defaults()
        readonly property int capacity: cfg.columns * cfg.rows
        readonly property var arranged: Org.arrange(org, capacity)
        readonly property var homeItems: Org.flatten(arranged)
        readonly property int pageCount: arranged.length
        readonly property var dockApps: cfg.showDock ? org.dock.slice(0, cfg.dockSize) : []
        readonly property var favoriteSet: new Set(org.favorites)
        readonly property var hiddenSet: new Set(org.hidden)
        property int currentPage: 0
        property real pagePos: 0
        // Drag and drop on the home grid.
        property var dragItem: null
        property point dragPoint: Qt.point(0, 0)
        property var drop: ({mode: "none"})
        property int edgeDirection: 0

        function saveOrganization(next) {
            if (!next || next === org) return
            org = next
            organizationFile.setText(JSON.stringify(next))
        }
        function loadOrganization() {
            const saved = organizationFile.text().trim()
            if (saved) {
                try { org = Org.normalize(JSON.parse(saved)); return }
                catch (error) { console.warn("Organización: archivo dañado, se usan los valores originales:", error) }
            }
            const legacy = legacyPositions.text().trim()
            if (legacy) {
                try { org = Org.migrate(JSON.parse(legacy)); return }
                catch (error) { console.warn("Posiciones:", error) }
            }
            org = Org.defaults()
        }
        function itemAt(page, cell) {
            const items = arranged[page]
            return items ? items[cell] || null : null
        }
        function appFrom(entry) {
            if (!entry) return null
            return {appId: entry.id ?? entry.appId, appName: entry.name ?? entry.appName, iconFile: entry.iconFile ?? ""}
        }

        // ── Text helpers ────────────────────────────────────────────────
        function fechaEspanol() {
            const days = ["domingo", "lunes", "martes", "miércoles", "jueves", "viernes", "sábado"]
            const months = ["enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto", "septiembre", "octubre", "noviembre", "diciembre"]
            const day = days[now.getDay()]
            return day[0].toUpperCase() + day.slice(1) + " " + now.getDate() + " de " + months[now.getMonth()]
        }
        function timeText() { return Qt.formatTime(now, cfg.clockFormat === "12" ? "h:mm" : "hh:mm") }

        // ── Drawer contents ─────────────────────────────────────────────
        readonly property string query: Org.fold(searchInput.text.trim())
        readonly property var allApps: DesktopEntries.applications.values

        // ── App catalog ─────────────────────────────────────────────────
        // Quickshell scans .desktop files asynchronously: when this shell starts
        // (login) the catalog is still empty and DesktopEntries.byId() returns
        // null. byId() is a plain function, not a notifying property, so any
        // binding built on it kept that null forever (dock icons as "◇", empty
        // favorites/recents) until some unrelated change (e.g. unpinning and
        // re-pinning an app) rebuilt the delegates. Every lookup now goes through
        // entryFor(), which depends on catalogRevision; it changes on each
        // (re)scan, including apps installed or removed while the shell runs.
        property int catalogRevision: 0
        readonly property bool catalogReady: allApps.length > 0
        property var pendingShortcut: null
        function entryFor(appId) {
            if (catalogRevision < 0 || !appId) return null
            return DesktopEntries.byId(appId)
        }
        Connections {
            target: DesktopEntries
            function onApplicationsChanged() {
                phoneWindow.catalogRevision++
                phoneWindow.resolvePendingShortcut()
                if (phoneWindow.contextData && phoneWindow.contextSource)
                    phoneWindow.showContext(phoneWindow.contextSource, phoneWindow.contextData)
            }
        }
        // A shortcut tapped before the first scan finished launches as soon as
        // the catalog arrives instead of being reported as unavailable.
        function resolvePendingShortcut() {
            const request = pendingShortcut
            if (!request || !catalogReady) return
            pendingShortcut = null
            if (visible && !closing) launchShortcut(request.appId, request.label, request.key)
        }

        readonly property var filteredApps: {
            const q = query
            const filter = drawerFilter
            const hidden = hiddenSet
            const favorites = favoriteSet
            const usage = org.usage
            const recentIds = filter === "recent" ? Org.recent(org, 60) : []
            const scored = []
            for (const app of allApps) {
                const isHidden = hidden.has(app.id)
                if (filter === "hidden" ? !isHidden : isHidden) continue
                if (filter === "favorites" && !favorites.has(app.id)) continue
                if (filter === "recent" && !recentIds.includes(app.id)) continue
                const extra = cfg.searchKeywords ? [app.genericName, app.comment, (app.keywords || []).join(" "),
                    (app.categories || []).join(" ")].join(" ") : ""
                const s = Org.score(q, app.name, extra)
                if (s > 0) scored.push({app: app, score: s})
            }
            const byName = (a, b) => a.app.name.localeCompare(b.app.name)
            const used = id => usage[id] || {count: 0, last: 0}
            scored.sort((a, b) => {
                if (q && a.score !== b.score) return b.score - a.score
                if (filter === "recent" || cfg.drawerSort === "recent") {
                    const diff = used(b.app.id).last - used(a.app.id).last
                    if (diff) return diff
                } else if (cfg.drawerSort === "usage") {
                    const diff = used(b.app.id).count - used(a.app.id).count
                    if (diff) return diff
                }
                return byName(a, b)
            })
            return scored.map(entry => entry.app)
        }
        readonly property bool drawerHeaderShown: drawerFilter === "all" && query === ""
            && ((cfg.showFavorites && favoriteRow.length > 0) || (cfg.showRecents && recentRow.length > 0))
        readonly property var favoriteRow: org.favorites.map(id => entryFor(id)).filter(app => app && !hiddenSet.has(app.id)).slice(0, cfg.drawerColumns * 2)
        readonly property var recentRow: Org.recent(org, 24).map(id => entryFor(id)).filter(app => app && !hiddenSet.has(app.id)).slice(0, cfg.drawerColumns)

        // ── Opening and closing ─────────────────────────────────────────
        function openDrawer(text) {
            if (closing || !phone.unlocked || !phone.lockDismissed) return
            closeFolder(true)
            contextData = null
            if (!drawerOpen) {
                drawerFilter = "all"
                drawerOpen = true
                iconsHide("drawer")
                Qt.callLater(() => phoneWindow.iconsPlay("drawer"))
            }
            if (text !== undefined) searchInput.text = text
            drawerIndex = -1
            searchInput.forceActiveFocus()
        }
        function closeDrawer() {
            drawerOpen = false
            searchInput.clear()
            drawerIndex = -1
            homeFocus.forceActiveFocus()
        }
        function handleEscape() {
            if (wallpaperTarget) wallpaperTarget = ""
            else if (wallpaperOptionsOpen) wallpaperOptionsOpen = false
            else if (contextData) contextData = null
            else if (openFolder) closeFolder(false)
            else if (drawerOpen) closeDrawer()
            else closePhone(null)
        }
        function openPhone() {
            if (visible || closing) return
            reloadSettings()
            const lock = cfg.lockScreen && !skipLockOnce
            skipLockOnce = false
            const dir = entryDirection
            phone.travel = dir === "none" ? 0 : 1
            phone.rotation = cfg.animate ? cfg.openRotation : 0
            phone.opacity = cfg.openFade && cfg.animate ? 0 : 1
            phone.zoom = cfg.animate ? cfg.openScale : 1
            phone.unlocked = false
            phone.lockDismissed = !lock
            lockScreen.progress = 0
            launchKey = ""
            now = new Date()
            goToPage(Math.min(pageCount - 1, cfg.rememberPage ? org.lastPage : 0), false)
            iconsHide("home")
            visible = true
            homeFocus.forceActiveFocus()
            openAnimation.start()
            if (!lock) iconsPlay("home")
            if (cfg.openOn === "drawer") drawerTimer.restart()
        }
        function togglePhone() {
            if (closing) reopenAfterClose = !reopenAfterClose
            else if (visible) closePhone(null)
            else openPhone()
        }
        // `target` is a DesktopEntry or DesktopAction (anything with execute()).
        function closePhone(target, appId) {
            if (!visible || closing) return
            closing = true
            contextData = null
            pendingApp = target
            pendingAppId = appId || target?.id || ""
            focusGrab.active = false
            if (target && cfg.launchTiming === "immediate") {
                launch(target, pendingAppId)
                pendingApp = null
            }
            openAnimation.stop()
            unlockAnimation.stop()
            closeAnimation.start()
        }
        function launch(target, appId) {
            target.execute()
            if (appId) saveOrganization(Org.recordLaunch(org, appId, Date.now()))
        }
        function finishClose() {
            const app = pendingApp
            const reopen = reopenAfterClose
            visible = false
            drawerOpen = false
            searchInput.clear()
            wallpaperOptionsOpen = false
            wallpaperTarget = ""
            openFolder = null
            renamingFolder = false
            cancelDrag()
            noticeTimer.stop()
            noticeText.text = ""
            pendingApp = null
            pendingShortcut = null
            reopenAfterClose = false
            closing = false
            launchKey = ""
            if (cfg.rememberPage && org.lastPage !== currentPage) {
                const next = Org.normalize(org)
                next.lastPage = currentPage
                saveOrganization(next)
            }
            if (app) launch(app, pendingAppId)
            pendingAppId = ""
            if (reopen) Qt.callLater(phoneWindow.openPhone)
        }
        function launchApp(entry, key) {
            if (!entry) return
            launchKey = key || entry.id || ""
            closePhone(entry, entry.id)
        }
        function launchShortcut(appId, label, key) {
            const app = entryFor(appId)
            if (app) { pendingShortcut = null; launchApp(app, key || appId); return }
            if (!catalogReady) {
                pendingShortcut = {appId: appId, label: label, key: key}
                showNotice("Cargando aplicaciones…")
                return
            }
            showNotice(label + " no está disponible")
        }
        function showNotice(message) {
            noticeText.text = message
            noticeTimer.restart()
        }

        // ── Pages ───────────────────────────────────────────────────────
        function goToPage(page, animated) {
            const limit = dragItem ? Math.min(Org.maxPages - 1, pageCount) : pageCount - 1
            const target = Math.max(0, Math.min(limit, page))
            currentPage = target
            pageAnimation.stop()
            if (animated === false || d(cfg.pageMs) === 0 || cfg.pageEffect === "none") { pagePos = target; return }
            pageAnimation.from = pagePos
            pageAnimation.to = target
            pageAnimation.start()
        }
        onPageCountChanged: if (!dragItem && currentPage > pageCount - 1) goToPage(pageCount - 1, true)

        // ── Home grid edits ─────────────────────────────────────────────
        function addShortcut(entry) {
            const app = appFrom(entry)
            if (!app) return
            if (Org.onHome(org, app.appId)) { showNotice(app.appName + " ya está en el inicio"); return }
            const result = Org.addApp(org, capacity, app, currentPage)
            if (!result.added) { showNotice("No queda espacio en el inicio"); return }
            saveOrganization(result.doc)
            showNotice(result.page === currentPage ? "Añadida al inicio" : "Añadida en la página " + (result.page + 1))
        }
        function removeShortcut(appId) { saveOrganization(Org.removeApp(org, appId)) }
        function cancelDrag() {
            dragItem = null
            drop = {mode: "none"}
            edgeDirection = 0
        }
        function dropFor(point) {
            if (!dragItem) return {mode: "none"}
            const inDock = dock.visible && dragItem.kind === "app"
                && dock.contains(homeGrid.mapToItem(dock, point.x, point.y))
            if (inDock) return {mode: Org.inDock(org, dragItem.appId) ? "none" : "dock"}
            const cell = homeGrid.cellAt(point)
            if (cell < 0) return {mode: "none"}
            const target = itemAt(currentPage, cell)
            const same = currentPage === dragItem.page && cell === dragItem.cell
            if (target && !same && cfg.folders) {
                const col = cell % cfg.columns
                const localX = point.x - col * (homeGrid.cellWidth + cfg.spacingX)
                const localY = point.y - Math.floor(cell / cfg.columns) * homeGrid.cellHeight
                const nearCenter = Math.abs(localX - homeGrid.cellWidth / 2) < cfg.tileSize * .42
                    && Math.abs(localY - cfg.tileSize / 2) < cfg.tileSize * .5
                if (nearCenter) return {mode: "merge", page: currentPage, cell: cell}
            }
            return {mode: same ? "none" : "move", page: currentPage, cell: cell}
        }
        function commitDrop() {
            const item = dragItem
            const target = drop
            cancelDrag()
            if (!item || !target) return
            if (target.mode === "move")
                saveOrganization(Org.move(org, capacity, item.page, item.cell, target.page, target.cell))
            else if (target.mode === "merge")
                saveOrganization(Org.merge(org, capacity, item.page, item.cell, target.page, target.cell, "Carpeta"))
            else if (target.mode === "dock") {
                const pinned = Org.pin(org, item, cfg.dockSize)
                if (!pinned) { showNotice("El dock está lleno"); return }
                saveOrganization(Org.removeAt(pinned, capacity, item.page, item.cell))
            }
            if (currentPage > pageCount - 1) goToPage(pageCount - 1, true)
        }

        // ── Folders ─────────────────────────────────────────────────────
        function showFolder(item, origin) {
            contextData = null
            folderOrigin = origin
            openFolder = item
            renamingFolder = false
            folderAnimation.stop()
            folderLayer.progress = 0
            folderAnimation.to = 1
            folderAnimation.start()
            iconsHide("folder")
            Qt.callLater(() => phoneWindow.iconsPlay("folder"))
        }
        function closeFolder(instant) {
            if (!openFolder) return
            commitRename()
            if (instant || d(cfg.folderMs) === 0) { folderAnimation.stop(); folderLayer.progress = 0; openFolder = null; return }
            folderAnimation.stop()
            folderAnimation.to = 0
            folderAnimation.start()
        }
        function commitRename() {
            if (!renamingFolder || !openFolder) return
            renamingFolder = false
            saveOrganization(Org.renameFolder(org, capacity, openFolder.id, folderTitle.text))
            refreshFolder()
            homeFocus.forceActiveFocus()
        }
        function refreshFolder() {
            if (!openFolder) return
            const found = Org.findFolder(org, capacity, openFolder.id)
            openFolder = found ? found.folder : null
        }

        // ── Context menu ────────────────────────────────────────────────
        // source: "home", "drawer", "dock" or "folder". data: {appId, appName, iconFile, folder?}
        function showContext(source, data) {
            const entries = []
            const appId = data.appId
            const app = appId ? entryFor(appId) : null
            if (data.kind === "folder") {
                entries.push({text: "Abrir la carpeta", run: () => phoneWindow.showFolder(data, phoneWindow.folderOrigin)})
                entries.push({text: "Cambiar el nombre", run: () => { phoneWindow.showFolder(data, phoneWindow.folderOrigin); phoneWindow.startRename() }})
                entries.push({text: "Deshacer la carpeta", run: () => phoneWindow.saveOrganization(Org.dissolve(phoneWindow.org, phoneWindow.capacity, data.id))})
                entries.push({text: "Quitar del inicio", danger: true, run: () => phoneWindow.saveOrganization(Org.removeAt(phoneWindow.org, phoneWindow.capacity, data.page, data.cell))})
            } else {
                if (app) entries.push({text: "Abrir", run: () => phoneWindow.launchApp(app, data.key || appId)})
                for (const action of (app?.actions || []).slice(0, 4))
                    entries.push({text: action.name, sub: true, run: () => phoneWindow.closePhone(action, appId)})
                if (source === "folder")
                    entries.push({text: "Sacar de la carpeta", run: () => { phoneWindow.saveOrganization(Org.takeOut(phoneWindow.org, phoneWindow.capacity, data.folderId, appId)); phoneWindow.refreshFolder() }})
                if (source !== "folder") {
                    if (Org.onHome(org, appId)) {
                        if (source === "home" || source === "drawer")
                            entries.push({text: "Quitar del inicio", run: () => phoneWindow.removeShortcut(appId)})
                    } else entries.push({text: "Añadir al inicio", run: () => phoneWindow.addShortcut(data)})
                }
                entries.push({text: favoriteSet.has(appId) ? "Quitar de favoritas" : "Añadir a favoritas",
                    run: () => phoneWindow.saveOrganization(Org.toggleIn(phoneWindow.org, "favorites", appId))})
                if (Org.inDock(org, appId)) {
                    if (source === "dock") {
                        const index = org.dock.findIndex(entry => entry.appId === appId)
                        if (index > 0) entries.push({text: "Mover a la izquierda", run: () => phoneWindow.saveOrganization(Org.moveDock(phoneWindow.org, appId, -1))})
                        if (index < dockApps.length - 1) entries.push({text: "Mover a la derecha", run: () => phoneWindow.saveOrganization(Org.moveDock(phoneWindow.org, appId, 1))})
                    }
                    entries.push({text: "Quitar del dock", run: () => phoneWindow.saveOrganization(Org.unpin(phoneWindow.org, appId))})
                } else if (cfg.showDock && cfg.dockSize > 0) {
                    entries.push({text: "Fijar en el dock", run: () => {
                        const next = Org.pin(phoneWindow.org, data, phoneWindow.cfg.dockSize)
                        if (next) phoneWindow.saveOrganization(next)
                        else phoneWindow.showNotice("El dock está lleno")
                    }})
                }
                if (source === "drawer")
                    entries.push({text: hiddenSet.has(appId) ? "Mostrar en el cajón" : "Ocultar del cajón",
                        run: () => phoneWindow.saveOrganization(Org.toggleIn(phoneWindow.org, "hidden", appId))})
            }
            contextEntries = entries
            contextSource = source
            contextData = data
        }
        function startRename() {
            renamingFolder = true
            folderTitle.text = openFolder ? openFolder.name : ""
            folderTitle.selectAll()
            folderTitle.forceActiveFocus()
        }

        // ── Wallpapers ──────────────────────────────────────────────────
        function selectWallpaper(file) {
            const url = file.toString()
            if (!/^file:.*\.(png|jpe?g|webp)$/i.test(url)) return
            if (wallpaperTarget === "lock") {
                lockWallpaperUrl = file
                lockWallpaperSettings.setText(url)
            } else if (wallpaperTarget === "home") {
                wallpaperUrl = file
                wallpaperSettings.setText(url)
            }
            wallpaperTarget = ""
        }

        // ── Preview from Studio ─────────────────────────────────────────
        function setPreview(on) {
            reloadSettings()
            if (on) {
                previewPinned = true
                focusGrab.active = false
                if (closing) { reopenAfterClose = true; skipLockOnce = true }
                else if (!visible) { skipLockOnce = true; openPhone() }
            } else if (previewPinned) {
                previewPinned = false
                reopenAfterClose = false
                closePhone(null)
            }
        }
        function replay() {
            reloadSettings()
            if (visible && !closing) { reopenAfterClose = true; closePhone(null) }
            else if (closing) reopenAfterClose = true
            else openPhone()
        }

        // Universal decorations (Studio › Decoraciones › Teléfono): same engine
        // and document as Rory, with the phone's own theme.
        Binding { target: DecorBus; property: "theme"; value: phoneWindow.theme === "sakura" ? "sakura" : "crimson" }
        // Rory System Monitor asks for frame statistics while its Rory view is
        // open; counting stops by itself 10 s after the last request.
        property real perfSince: 0
        Timer { id: perfIdle; interval: 10000; onTriggered: DecorBus.instrument = false }
        function perfStats() {
            const now = Date.now()
            const frames = DecorBus.takeFrames()
            const seconds = perfSince && DecorBus.instrument ? Math.max(.5, (now - perfSince) / 1000) : 0
            perfSince = now
            DecorBus.instrument = true
            perfIdle.restart()
            const stats = DecorBus.snapshot()
            const layers = (stats.phone?.layers ?? 0) + (stats.phoneLock?.layers ?? 0)
            return JSON.stringify({visible: phoneWindow.visible, fps: seconds ? ((frames.phone ?? 0) / seconds) : 0,
                layers: layers, profile: DecorBus.perf.profile, stats: stats})
        }

        IpcHandler {
            target: "crimsonNoir"
            function perfStats(): string { return phoneWindow.perfStats() }
            function toggle(): void { phoneWindow.togglePhone() }
            function close(): void {
                phoneWindow.reopenAfterClose = false
                phoneWindow.previewPinned = false
                phoneWindow.closePhone(null)
            }
            function open(): void { phoneWindow.openPhone() }
            function openDrawer(): void {
                if (!phoneWindow.visible) {
                    phoneWindow.skipLockOnce = true
                    phoneWindow.openPhone()
                }
                drawerTimer.restart()
            }
            function preview(on: bool): void { phoneWindow.setPreview(on) }
            function showHome(): void {
                phoneWindow.contextData = null
                phoneWindow.closeFolder(false)
                if (phoneWindow.drawerOpen) phoneWindow.closeDrawer()
            }
            function replay(): void { phoneWindow.replay() }
            // Read-only diagnostics: how each pinned app resolves against the catalog.
            function dockStatus(): string {
                return JSON.stringify({catalogReady: phoneWindow.catalogReady, catalogRevision: phoneWindow.catalogRevision,
                    apps: phoneWindow.allApps.length, pending: phoneWindow.pendingShortcut !== null,
                    dock: phoneWindow.dockApps.map(app => {
                        const entry = phoneWindow.entryFor(app.appId)
                        return {appId: app.appId, resolved: entry !== null, icon: entry?.icon ?? null}
                    })})
            }
            function reload(): void { phoneWindow.reloadSettings() }
            function resetOrganization(): void {
                phoneWindow.closeFolder(true)
                phoneWindow.saveOrganization(Org.defaults())
                phoneWindow.goToPage(0, false)
            }
            function status(): string {
                return JSON.stringify({visible: phoneWindow.visible, closing: phoneWindow.closing,
                    preview: phoneWindow.previewPinned, theme: phoneWindow.theme, page: phoneWindow.currentPage,
                    pages: phoneWindow.pageCount, items: phoneWindow.homeItems.length, dock: phoneWindow.dockApps.length,
                    drawer: phoneWindow.drawerOpen, unlocked: phone.unlocked, home: phone.showHome,
                    width: phoneWindow.width, height: phoneWindow.height, scale: phoneWindow.phoneScale,
                    columns: phoneWindow.cfg.columns, rows: phoneWindow.cfg.rows, settings: phoneWindow.settingsPath})
            }
        }

        // ── Files ───────────────────────────────────────────────────────
        FileView {
            id: settingsFile
            path: phoneWindow.settingsPath
            blockLoading: true
            watchChanges: true
            printErrors: false
            onFileChanged: reload()
            onLoaded: phoneWindow.settingsRaw = text()
            onLoadFailed: phoneWindow.settingsRaw = ""
        }
        FileView {
            id: organizationFile
            path: Quickshell.dataDir + "/organizacion.json"
            blockLoading: true
            blockWrites: true
            printErrors: false
            onSaveFailed: phoneWindow.showNotice("No se pudo guardar la organización")
        }
        // Original single-page shortcuts. Read once to migrate; never rewritten.
        FileView {
            id: legacyPositions
            path: Quickshell.dataDir + "/accesos-inicio.json"
            blockLoading: true
            printErrors: false
        }
        FileView {
            id: wallpaperSettings
            path: Quickshell.dataDir + "/fondo.txt"
            blockLoading: true
            blockWrites: true
            printErrors: false
            // Rory Desktop Studio may change it (phone profile per desktop
            // wallpaper): only the image changes; the phone is neither opened,
            // closed nor re-animated.
            watchChanges: true
            onFileChanged: reload()
            onLoaded: { const url = text().trim(); if (url !== phoneWindow.wallpaperUrl.toString()) phoneWindow.wallpaperUrl = url }
            onSaveFailed: phoneWindow.showNotice("No se pudo guardar el fondo")
        }
        FileView {
            id: lockWallpaperSettings
            path: Quickshell.dataDir + "/fondo-bloqueo.txt"
            blockLoading: true
            blockWrites: true
            printErrors: false
            // Rory Desktop Studio may change it (phone profile per desktop
            // wallpaper): only the image changes; the phone is neither opened,
            // closed nor re-animated.
            watchChanges: true
            onFileChanged: reload()
            onLoaded: { const url = text().trim(); if (url !== phoneWindow.lockWallpaperUrl.toString()) phoneWindow.lockWallpaperUrl = url }
            onSaveFailed: phoneWindow.showNotice("No se pudo guardar el fondo de bloqueo")
        }

        HyprlandFocusGrab {
            id: focusGrab
            windows: [phoneWindow]
            onCleared: {
                if (phone.unlocked && !phoneWindow.closing && !phoneWindow.previewPinned && phoneWindow.cfg.closeOnFocusLoss)
                    phoneWindow.closePhone(null)
            }
        }

        Timer {
            interval: 1000
            running: phoneWindow.visible
            repeat: true
            onTriggered: phoneWindow.now = new Date()
        }
        Timer {
            id: noticeTimer
            interval: 2200
            onTriggered: noticeText.text = ""
        }
        Timer {
            id: drawerTimer
            interval: 40
            repeat: true
            onTriggered: {
                if (!phoneWindow.visible) { stop(); return }
                if (phone.unlocked && phone.lockDismissed) { stop(); phoneWindow.openDrawer() }
            }
        }
        // Turning the page while an icon is held at the edge of the grid.
        Timer {
            id: edgeTimer
            interval: 520
            repeat: true
            running: phoneWindow.edgeDirection !== 0 && phoneWindow.dragItem !== null && phoneWindow.cfg.edgeFlip
            onTriggered: {
                phoneWindow.goToPage(phoneWindow.currentPage + phoneWindow.edgeDirection, true)
                phoneWindow.drop = phoneWindow.dropFor(phoneWindow.dragPoint)
            }
        }

        Component.onCompleted: {
            reloadSettings()
            loadOrganization()
            wallpaperUrl = wallpaperSettings.text().trim()
            lockWallpaperUrl = lockWallpaperSettings.text().trim()
            if (Quickshell.env("CRIMSON_NOIR_START_HIDDEN") !== "1")
                openPhone()
        }

        NumberAnimation {
            id: pageAnimation
            target: phoneWindow
            property: "pagePos"
            duration: phoneWindow.d(phoneWindow.cfg.pageMs)
            easing.type: Easing.OutCubic
        }

        ParallelAnimation {
            id: openAnimation
            NumberAnimation { target: phone; property: "travel"; to: 0; duration: phoneWindow.d(phoneWindow.cfg.openMs); easing.type: phoneWindow.easing(Style.curve(phoneWindow.cfg.easing, false)) }
            NumberAnimation { target: phone; property: "rotation"; to: 0; duration: phoneWindow.d(phoneWindow.cfg.openMs + 30); easing.type: phoneWindow.easing(Style.curve(phoneWindow.cfg.easing, false)) }
            NumberAnimation { target: phone; property: "zoom"; to: 1; duration: phoneWindow.d(phoneWindow.cfg.openMs); easing.type: phoneWindow.easing(Style.curve(phoneWindow.cfg.easing, false)) }
            NumberAnimation { target: phone; property: "opacity"; to: 1; duration: phoneWindow.d(phoneWindow.cfg.openMs * .49) }
            onFinished: {
                phone.unlocked = true
                focusGrab.active = !phoneWindow.previewPinned && phoneWindow.cfg.closeOnFocusLoss
            }
        }

        ParallelAnimation {
            id: closeAnimation
            NumberAnimation { target: phone; property: "travel"; to: phoneWindow.entryDirection === "none" ? 0 : 1; duration: phoneWindow.d(phoneWindow.cfg.closeMs); easing.type: phoneWindow.easing(Style.curve(phoneWindow.cfg.easing, true)) }
            NumberAnimation { target: phone; property: "rotation"; to: phoneWindow.cfg.closeRotation; duration: phoneWindow.d(phoneWindow.cfg.closeMs); easing.type: phoneWindow.easing(Style.curve(phoneWindow.cfg.easing, true)) }
            NumberAnimation { target: phone; property: "zoom"; to: phoneWindow.cfg.openScale; duration: phoneWindow.d(phoneWindow.cfg.closeMs); easing.type: phoneWindow.easing(Style.curve(phoneWindow.cfg.easing, true)) }
            NumberAnimation { target: phone; property: "opacity"; to: phoneWindow.cfg.openFade || !phoneWindow.cfg.animate ? 0 : 1; duration: phoneWindow.d(phoneWindow.cfg.closeMs) }
            onFinished: phoneWindow.finishClose()
        }

        component PhoneBackdrop: Rectangle {
            radius: phoneWindow.cfg.screenRadius
            gradient: Gradient {
                GradientStop { position: 0; color: phoneWindow.pal.screenTop }
                GradientStop { position: 0.55; color: phoneWindow.pal.screenMiddle }
                GradientStop { position: 1; color: phoneWindow.pal.screenBottom }
            }
        }

        component PhoneWallpaper: Image {
            id: image
            required property url wallpaper
            required property Item roundedMask

            source: directory.status === FolderListModel.Ready && directory.count > 0
                    && directory.indexOf(wallpaper) >= 0 ? wallpaper : ""
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: false
            visible: status === Image.Ready
            layer.enabled: visible
            layer.effect: MultiEffect {
                maskEnabled: true
                maskSource: image.roundedMask
            }

            FolderListModel {
                id: directory
                readonly property string selected: image.wallpaper.toString()
                folder: selected ? selected.slice(0, selected.lastIndexOf("/") + 1) : ""
                nameFilters: ["*.png", "*.jpg", "*.jpeg", "*.webp"]
                caseSensitive: false
                showDirs: false
            }
        }

        // Round floating button (wallpaper gear and similar).
        component ChipButton: Rectangle {
            id: chipButton
            property string glyph: ""
            property string label: ""
            signal activated()
            radius: height / 2
            color: chipMouse.containsMouse ? Qt.lighter(phoneWindow.pal.chip, 1.35) : phoneWindow.pal.chip
            border.color: phoneWindow.pal.chipBorder
            Accessible.role: Accessible.Button
            Accessible.name: label
            Accessible.onPressAction: activated()
            Behavior on color { ColorAnimation { duration: phoneWindow.d(phoneWindow.cfg.hoverMs) } }
            Text {
                anchors.centerIn: parent
                text: chipButton.glyph
                color: phoneWindow.pal.clock
                font.pixelSize: 17
            }
            MouseArea {
                id: chipMouse
                anchors.fill: parent
                hoverEnabled: true
                onClicked: chipButton.activated()
            }
        }

        // Row of a menu (wallpaper options, context menu).
        component MenuRow: Rectangle {
            id: menuRow
            property string text: ""
            property bool danger: false
            property bool sub: false
            signal activated()
            height: sub ? 36 : 42
            radius: 10
            color: rowMouse.containsMouse ? Qt.lighter(phoneWindow.pal.option, 1.3) : sub ? "transparent" : phoneWindow.pal.option
            border.color: sub ? phoneWindow.pal.option : "transparent"
            Accessible.role: Accessible.Button
            Accessible.name: text
            Accessible.onPressAction: activated()
            Behavior on color { ColorAnimation { duration: phoneWindow.d(phoneWindow.cfg.hoverMs) } }
            Text {
                anchors.fill: parent
                anchors.leftMargin: 14
                anchors.rightMargin: 14
                verticalAlignment: Text.AlignVCenter
                horizontalAlignment: menuRow.sub ? Text.AlignLeft : Text.AlignHCenter
                text: (menuRow.sub ? "›  " : "") + menuRow.text
                color: menuRow.danger ? phoneWindow.pal.accent : phoneWindow.pal.clock
                font.pixelSize: menuRow.sub ? 13 : 14
                elide: Text.ElideRight
            }
            MouseArea {
                id: rowMouse
                anchors.fill: parent
                hoverEnabled: true
                onClicked: menuRow.activated()
            }
        }

        FocusScope {
            id: homeFocus
            anchors.fill: parent
            focus: true
            Keys.onEscapePressed: phoneWindow.handleEscape()
            Keys.onLeftPressed: if (phone.showHome && !phoneWindow.drawerOpen) phoneWindow.goToPage(phoneWindow.currentPage - 1, true)
            Keys.onRightPressed: if (phone.showHome && !phoneWindow.drawerOpen) phoneWindow.goToPage(phoneWindow.currentPage + 1, true)
            Keys.onPressed: event => {
                if (event.key === Qt.Key_PageUp || event.key === Qt.Key_PageDown) {
                    phoneWindow.goToPage(phoneWindow.currentPage + (event.key === Qt.Key_PageDown ? 1 : -1), true)
                    event.accepted = true
                    return
                }
                // Typing on the home screen starts a search.
                const text = event.text
                if (!phoneWindow.cfg.typeToSearch || !text || text.length !== 1 || text.trim() === ""
                    || (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) return
                if (phoneWindow.drawerOpen || phoneWindow.openFolder || phoneWindow.contextData || phoneWindow.wallpaperTarget) return
                phoneWindow.openDrawer(text)
                event.accepted = true
            }

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
                enabled: !phoneWindow.previewPinned && phoneWindow.cfg.closeOnFocusLoss
                onClicked: phoneWindow.closePhone(null)
            }

            RectangularShadow {
                visible: phoneWindow.cfg.shadow && phone.opacity > 0
                x: phone.x
                y: phone.y + phoneWindow.cfg.shadowOffset
                width: phone.width
                height: phone.height
                rotation: phone.rotation
                scale: phone.scale
                opacity: phone.opacity * phoneWindow.cfg.shadowOpacity
                radius: phone.radius
                blur: 8 + phoneWindow.cfg.shadowBlur * 56
                spread: 2
                color: phoneWindow.pal.shadow
            }

            Rectangle {
                id: phone
                width: phoneWindow.cfg.width
                height: phoneWindow.cfg.height
                scale: phoneWindow.phoneScale * zoom
                readonly property real visualWidth: width * phoneWindow.phoneScale
                readonly property real visualHeight: height * phoneWindow.phoneScale
                readonly property real restX: (phoneWindow.cfg.hAlign === "left" ? phoneWindow.cfg.marginX
                    : phoneWindow.cfg.hAlign === "right" ? homeFocus.width - visualWidth - phoneWindow.cfg.marginX
                    : (homeFocus.width - visualWidth) / 2) - (width - visualWidth) / 2
                readonly property real restY: (phoneWindow.cfg.vAlign === "top" ? phoneWindow.cfg.marginY
                    : phoneWindow.cfg.vAlign === "bottom" ? homeFocus.height - visualHeight - phoneWindow.cfg.marginY
                    : (homeFocus.height - visualHeight) / 2) - (height - visualHeight) / 2
                readonly property string dir: phoneWindow.entryDirection
                x: restX + (dir === "left" ? -travel * (width + 32 + phoneWindow.cfg.marginX)
                    : dir === "right" ? travel * (width + 32 + phoneWindow.cfg.marginX) : 0)
                y: restY + (dir === "bottom" ? travel * (height + 32)
                    : dir === "top" ? -travel * (height + 32 + phoneWindow.cfg.marginY) : 0)
                radius: phoneWindow.cfg.radius
                color: phoneWindow.pal.frame
                border.width: phoneWindow.cfg.borderWidth
                border.color: phoneWindow.pal.frameBorder
                rotation: 180
                opacity: 0

                property real travel: 1
                property real zoom: 1
                property bool unlocked: false
                property bool lockDismissed: false
                readonly property bool showHome: lockDismissed || unlockAnimation.running
                onUnlockedChanged: {
                    if (unlocked && !phoneWindow.closing && !lockDismissed) {
                        phoneWindow.iconsPlay("home")
                        unlockAnimation.start()
                    }
                }

                // Input region used while Studio previews the phone.
                Item { id: phoneHit; anchors.fill: parent }
                FrameProbe { surface: "phone" }

                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.AllButtons
                }

                Item {
                    id: screenContent
                    anchors.fill: parent
                    anchors.margins: phoneWindow.cfg.bezel
                    clip: true
                    enabled: phone.unlocked && !phoneWindow.closing

                    PhoneBackdrop {
                        id: home
                        anchors.fill: parent

                        Rectangle {
                            id: wallpaperMask
                            anchors.fill: parent
                            radius: home.radius
                            visible: false
                            layer.enabled: true
                        }

                        PhoneWallpaper {
                            id: wallpaperImage
                            anchors.fill: parent
                            wallpaper: phoneWindow.wallpaperUrl
                            roundedMask: wallpaperMask
                            visible: status === Image.Ready && phone.showHome
                        }
                        Rectangle {
                            anchors.fill: parent
                            radius: home.radius
                            color: "#000000"
                            opacity: phoneWindow.cfg.wallpaperDim
                            visible: opacity > 0 && wallpaperImage.visible
                        }
                        DecorHost {
                            anchors.fill: parent
                            component: "phone"
                            placement: "back"
                            open: phoneWindow.visible && !phoneWindow.closing && phone.showHome
                        }

                        // Soft shade so the status bar stays legible on bright wallpapers.
                        Rectangle {
                            visible: statusBar.visible && wallpaperImage.visible
                            anchors.top: parent.top
                            anchors.left: parent.left
                            anchors.right: parent.right
                            height: 46
                            radius: home.radius
                            gradient: Gradient {
                                GradientStop { position: 0; color: "#8c000000" }
                                GradientStop { position: 1; color: "#00000000" }
                            }
                        }
                        // Optional status bar: time and battery.
                        Item {
                            id: statusBar
                            visible: phoneWindow.cfg.showStatusBar && phone.showHome
                            anchors.top: parent.top
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.topMargin: 10
                            anchors.leftMargin: 24
                            anchors.rightMargin: phoneWindow.cfg.showWallpaperButton ? 56 : 24
                            height: 18
                            readonly property var battery: UPower.displayDevice
                            readonly property real level: battery && battery.ready && battery.isLaptopBattery
                                ? (battery.percentage > 1 ? battery.percentage : battery.percentage * 100) : -1
                            Text {
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                text: phoneWindow.timeText()
                                color: phoneWindow.pal.clock
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                            }
                            Row {
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 5
                                visible: statusBar.level >= 0
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: Math.round(statusBar.level) + "%"
                                    color: phoneWindow.pal.date
                                    font.pixelSize: 11
                                }
                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 22; height: 11; radius: 3
                                    color: "transparent"
                                    border.color: phoneWindow.pal.date
                                    Rectangle {
                                        x: 2; y: 2
                                        height: parent.height - 4
                                        width: Math.max(1, (parent.width - 4) * statusBar.level / 100)
                                        radius: 1.5
                                        color: statusBar.level <= 15 ? phoneWindow.pal.accent : phoneWindow.pal.date
                                    }
                                }
                            }
                        }

                        ChipButton {
                            anchors.top: parent.top
                            anchors.topMargin: 13
                            anchors.right: parent.right
                            anchors.rightMargin: 18
                            visible: phone.showHome && phoneWindow.cfg.showWallpaperButton
                            width: 28
                            height: 28
                            glyph: "⚙︎"
                            label: "Opciones del teléfono"
                            onActivated: phoneWindow.wallpaperOptionsOpen = true
                        }

                        Column {
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.top: parent.top
                            anchors.topMargin: phoneWindow.cfg.clockTop
                            visible: phone.showHome && (phoneWindow.cfg.showClock || phoneWindow.cfg.showDate)
                            spacing: 3
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                visible: phoneWindow.cfg.showClock
                                text: phoneWindow.timeText()
                                color: phoneWindow.pal.clock
                                font.pixelSize: phoneWindow.cfg.clockSize
                                font.weight: Font.Light
                            }
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                visible: phoneWindow.cfg.showDate
                                text: phoneWindow.fechaEspanol()
                                color: phoneWindow.pal.date
                                font.pixelSize: phoneWindow.cfg.dateSize
                            }
                        }

                        // ── Home grid with pages ──────────────────────────
                        Item {
                            id: homeGrid
                            x: phoneWindow.cfg.gridSide
                            y: phoneWindow.cfg.gridTop
                            width: parent.width - 2 * phoneWindow.cfg.gridSide
                            height: cellHeight * phoneWindow.cfg.rows
                            visible: phone.showHome

                            readonly property int columns: phoneWindow.cfg.columns
                            readonly property int rows: phoneWindow.cfg.rows
                            readonly property real cellWidth: Math.max(1, (width - (columns - 1) * phoneWindow.cfg.spacingX) / columns)
                            readonly property real cellHeight: phoneWindow.cfg.tileSize
                                + (phoneWindow.cfg.showLabels ? phoneWindow.cfg.labelSize + 32 : 14) + phoneWindow.cfg.spacingY
                            readonly property real stride: home.width

                            function cellAt(point) {
                                if (point.x < 0 || point.x >= width || point.y < 0 || point.y >= height)
                                    return -1
                                const col = Math.min(columns - 1, Math.floor(point.x / (cellWidth + phoneWindow.cfg.spacingX)))
                                return Math.floor(point.y / cellHeight) * columns + col
                            }

                            // Swipe between pages on empty space, and the mouse wheel.
                            MouseArea {
                                id: swipeArea
                                anchors.fill: parent
                                anchors.leftMargin: -phoneWindow.cfg.gridSide
                                anchors.rightMargin: -phoneWindow.cfg.gridSide
                                property real startX: 0
                                property real startPos: 0
                                property bool swiping: false
                                property real wheelAccumulator: 0
                                property double wheelTime: 0
                                onPressed: mouse => { startX = mouse.x; startPos = phoneWindow.pagePos; swiping = false }
                                onPositionChanged: mouse => {
                                    const dx = mouse.x - startX
                                    if (!swiping && Math.abs(dx) > 8 && phoneWindow.pageCount > 1) { swiping = true; pageAnimation.stop() }
                                    if (swiping) phoneWindow.pagePos = Math.max(-.25, Math.min(phoneWindow.pageCount - .75, startPos - dx / homeGrid.stride))
                                }
                                onReleased: mouse => {
                                    if (!swiping) return
                                    swiping = false
                                    const dx = mouse.x - startX
                                    const shift = Math.abs(dx) > homeGrid.stride * .18 ? (dx < 0 ? 1 : -1) : 0
                                    phoneWindow.goToPage(Math.round(startPos) + shift, true)
                                }
                                onCanceled: { swiping = false; phoneWindow.goToPage(phoneWindow.currentPage, true) }
                                onWheel: wheel => {
                                    if (!phoneWindow.cfg.wheelPages || phoneWindow.pageCount < 2) return
                                    const delta = Math.abs(wheel.angleDelta.x) > Math.abs(wheel.angleDelta.y) ? -wheel.angleDelta.x : -wheel.angleDelta.y
                                    wheelAccumulator += delta
                                    const nowMs = Date.now()
                                    if (Math.abs(wheelAccumulator) >= 90 && nowMs - wheelTime > 260) {
                                        phoneWindow.goToPage(phoneWindow.currentPage + (wheelAccumulator > 0 ? 1 : -1), true)
                                        wheelAccumulator = 0
                                        wheelTime = nowMs
                                    }
                                }
                            }

                            // Drop indicator: a frame for moving, a halo for folders.
                            Rectangle {
                                readonly property int cell: phoneWindow.drop.mode === "move" ? phoneWindow.drop.cell : -1
                                visible: cell >= 0
                                x: (cell % homeGrid.columns) * (homeGrid.cellWidth + phoneWindow.cfg.spacingX) + 3
                                y: Math.floor(cell / homeGrid.columns) * homeGrid.cellHeight + 3
                                width: homeGrid.cellWidth - 6
                                height: homeGrid.cellHeight - 6
                                radius: 12
                                color: "transparent"
                                border.color: phoneWindow.pal.accent
                            }

                            Repeater {
                                model: phoneWindow.homeItems
                                delegate: Item {
                                    id: slot
                                    required property var modelData
                                    required property int index
                                    readonly property int page: modelData.page
                                    readonly property int cell: modelData.cell
                                    readonly property int col: cell % homeGrid.columns
                                    readonly property int row: Math.floor(cell / homeGrid.columns)
                                    readonly property real offset: page - phoneWindow.pagePos
                                    readonly property string effect: phoneWindow.cfg.pageEffect
                                    readonly property bool dragged: phoneWindow.dragItem !== null && phoneWindow.dragItem.key === modelData.key
                                    width: homeGrid.cellWidth
                                    height: homeGrid.cellHeight
                                    x: col * (homeGrid.cellWidth + phoneWindow.cfg.spacingX)
                                       + (effect === "slide" || effect === "none" ? offset * homeGrid.stride : effect === "depth" ? offset * homeGrid.width * .3 : 0)
                                    y: row * homeGrid.cellHeight
                                    visible: Math.abs(offset) < 1
                                    opacity: (effect === "fade" || effect === "depth" ? 1 - Math.abs(offset) : 1) * (dragged ? .3 : 1)
                                    scale: effect === "depth" ? 1 - .15 * Math.abs(offset) : 1

                                    PhoneTile {
                                        id: slotTile
                                        anchors.fill: parent
                                        host: phoneWindow
                                        appId: slot.modelData.appId ?? ""
                                        label: slot.modelData.kind === "folder" ? slot.modelData.name : slot.modelData.appName
                                        iconFile: slot.modelData.iconFile ?? ""
                                        folderApps: slot.modelData.kind === "folder" ? slot.modelData.apps : []
                                        favorite: slot.modelData.kind === "app" && phoneWindow.favoriteSet.has(slot.modelData.appId)
                                        hovered: shortcutMouse.containsMouse && !phoneWindow.dragItem
                                        mergeTarget: phoneWindow.drop.mode === "merge" && phoneWindow.drop.page === slot.page && phoneWindow.drop.cell === slot.cell
                                        group: "home"
                                        appearIndex: phoneWindow.cfg.iconEffect === "cascade" ? slot.row + slot.col : slot.cell
                                        launchKey: slot.modelData.key
                                    }

                                    MouseArea {
                                        id: shortcutMouse
                                        anchors.fill: parent
                                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                                        hoverEnabled: true
                                        pressAndHoldInterval: 350
                                        property bool held: false
                                        property bool suppressLaunch: false
                                        property point pressPoint

                                        function center() {
                                            return slotTile.mapToItem(screenContent, slotTile.width / 2, phoneWindow.cfg.tileSize / 2)
                                        }
                                        function clearDrag() {
                                            held = false
                                            phoneWindow.cancelDrag()
                                        }

                                        onPressed: mouse => {
                                            if (mouse.button !== Qt.LeftButton) return
                                            pressPoint = Qt.point(mouse.x, mouse.y)
                                            suppressLaunch = false
                                        }
                                        onPressAndHold: mouse => {
                                            if (mouse.button !== Qt.LeftButton || suppressLaunch) return
                                            suppressLaunch = true
                                            held = true
                                            phoneWindow.dragItem = slot.modelData
                                            phoneWindow.dragPoint = shortcutMouse.mapToItem(homeGrid, mouse.x, mouse.y)
                                            phoneWindow.drop = phoneWindow.dropFor(phoneWindow.dragPoint)
                                        }
                                        onPositionChanged: mouse => {
                                            if (!(mouse.buttons & Qt.LeftButton)) return
                                            if (Math.hypot(mouse.x - pressPoint.x, mouse.y - pressPoint.y) >= 8) suppressLaunch = true
                                            if (!held) return
                                            const point = shortcutMouse.mapToItem(homeGrid, mouse.x, mouse.y)
                                            phoneWindow.dragPoint = point
                                            phoneWindow.drop = phoneWindow.dropFor(point)
                                            const edge = 16
                                            phoneWindow.edgeDirection = point.y < -40 || point.y > homeGrid.height + 40 ? 0
                                                : point.x < edge ? -1 : point.x > homeGrid.width - edge ? 1 : 0
                                        }
                                        onReleased: mouse => {
                                            if (mouse.button !== Qt.LeftButton || !held) return
                                            held = false
                                            phoneWindow.dragPoint = shortcutMouse.mapToItem(homeGrid, mouse.x, mouse.y)
                                            phoneWindow.drop = phoneWindow.dropFor(phoneWindow.dragPoint)
                                            phoneWindow.commitDrop()
                                        }
                                        onCanceled: {
                                            suppressLaunch = true
                                            clearDrag()
                                        }
                                        onClicked: mouse => {
                                            const data = Object.assign({}, slot.modelData)
                                            if (mouse.button === Qt.RightButton) {
                                                phoneWindow.folderOrigin = center()
                                                phoneWindow.showContext("home", data)
                                            } else if (!suppressLaunch) {
                                                if (data.kind === "folder") phoneWindow.showFolder(data, center())
                                                else phoneWindow.launchShortcut(data.appId, data.appName, data.key)
                                            }
                                        }
                                    }
                                }
                            }

                            // The held icon follows the pointer across pages.
                            PhoneTile {
                                visible: phoneWindow.dragItem !== null
                                z: 10
                                width: homeGrid.cellWidth
                                height: homeGrid.cellHeight
                                x: phoneWindow.dragPoint.x - width / 2
                                y: phoneWindow.dragPoint.y - phoneWindow.cfg.tileSize / 2
                                scale: 1.12
                                opacity: .92
                                host: phoneWindow
                                showLabel: false
                                appId: phoneWindow.dragItem?.appId ?? ""
                                iconFile: phoneWindow.dragItem?.iconFile ?? ""
                                folderApps: phoneWindow.dragItem?.kind === "folder" ? phoneWindow.dragItem.apps : []
                                group: "drag"
                            }
                        }

                        // Page indicator.
                        Row {
                            id: pageDots
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: homeGrid.y + homeGrid.height + 2
                            spacing: 7
                            readonly property int count: phoneWindow.dragItem ? Math.min(Org.maxPages, phoneWindow.pageCount + 1) : phoneWindow.pageCount
                            visible: phone.showHome && phoneWindow.cfg.showPageDots && count > 1
                            Repeater {
                                model: pageDots.count
                                delegate: Rectangle {
                                    id: dot
                                    required property int index
                                    readonly property real nearness: Math.max(0, 1 - Math.abs(phoneWindow.pagePos - index))
                                    width: 7 + 9 * nearness
                                    height: 7
                                    radius: 3.5
                                    color: nearness > .5 ? phoneWindow.pal.accent : phoneWindow.pal.chip
                                    border.color: phoneWindow.pal.chipBorder
                                    opacity: index >= phoneWindow.pageCount ? .5 : 1
                                    MouseArea {
                                        anchors.fill: parent
                                        anchors.margins: -5
                                        onClicked: phoneWindow.goToPage(dot.index, true)
                                    }
                                }
                            }
                        }

                        Rectangle {
                            id: dock
                            visible: phone.showHome && phoneWindow.cfg.showDock && phoneWindow.cfg.dockSize > 0
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: 20
                            readonly property int slots: phoneWindow.cfg.dockSize
                            readonly property real item: phoneWindow.cfg.dockIconSize + 4
                            width: Math.min(parent.width - 16, slots * item + (slots - 1) * 23 + 33)
                            height: phoneWindow.cfg.dockHeight
                            radius: phoneWindow.cfg.dockRadius
                            color: phoneWindow.pal.dock
                            border.color: phoneWindow.drop.mode === "dock" ? phoneWindow.pal.accent : phoneWindow.pal.dockBorder
                            border.width: phoneWindow.drop.mode === "dock" ? 2 : 1

                            Row {
                                anchors.centerIn: parent
                                spacing: Math.min(23, Math.max(4, (dock.width - 33 - dock.slots * dock.item) / Math.max(1, dock.slots - 1)))
                                Repeater {
                                    model: phoneWindow.dockApps
                                    delegate: Item {
                                        id: dockSlot
                                        required property var modelData
                                        required property int index
                                        width: dock.item
                                        height: dock.item
                                        PhoneTile {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            width: dock.item
                                            height: dock.item
                                            host: phoneWindow
                                            bare: true
                                            showLabel: false
                                            tileSize: dock.item
                                            iconSize: phoneWindow.cfg.dockIconSize
                                            appId: dockSlot.modelData.appId
                                            label: dockSlot.modelData.appName
                                            iconFile: dockSlot.modelData.iconFile
                                            hovered: dockMouse.containsMouse
                                            group: "home"
                                            appearIndex: phoneWindow.cfg.rows * phoneWindow.cfg.columns / 2 + dockSlot.index
                                            launchKey: "dock:" + dockSlot.modelData.appId
                                        }
                                        MouseArea {
                                            id: dockMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                                            Accessible.role: Accessible.Button
                                            Accessible.name: dockSlot.modelData.appName
                                            onClicked: mouse => {
                                                if (mouse.button === Qt.RightButton)
                                                    phoneWindow.showContext("dock", Object.assign({key: "dock:" + dockSlot.modelData.appId}, dockSlot.modelData))
                                                else
                                                    phoneWindow.launchShortcut(dockSlot.modelData.appId, dockSlot.modelData.appName, "dock:" + dockSlot.modelData.appId)
                                            }
                                        }
                                    }
                                }
                            }
                            Text {
                                anchors.centerIn: parent
                                visible: phoneWindow.dockApps.length === 0
                                text: "Mantén pulsado un icono y suéltalo aquí"
                                color: phoneWindow.pal.date
                                font.pixelSize: 10
                            }
                        }

                        Rectangle {
                            id: appsButton
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.bottom: dock.visible ? dock.top : parent.bottom
                            anchors.bottomMargin: dock.visible ? 9 : 20
                            visible: phone.showHome
                            width: 100; height: 23; radius: 12
                            color: appsMouse.containsMouse ? Qt.lighter(phoneWindow.pal.chip, 1.35) : phoneWindow.pal.chip
                            border.color: phoneWindow.pal.chipBorder
                            Accessible.role: Accessible.Button
                            Accessible.name: "Aplicaciones"
                            Behavior on color { ColorAnimation { duration: phoneWindow.d(phoneWindow.cfg.hoverMs) } }
                            Row {
                                anchors.centerIn: parent
                                spacing: 6
                                Text { text: "⌃"; color: phoneWindow.pal.accent; font.pixelSize: 17 }
                                Text { text: "Apps"; color: phoneWindow.pal.label; font.pixelSize: 11 }
                            }
                            MouseArea {
                                id: appsMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: phoneWindow.openDrawer()
                                onWheel: wheel => { if (wheel.angleDelta.y > 0) phoneWindow.openDrawer() }
                            }
                        }
                    }

                    // ── Lock screen ───────────────────────────────────────
                    Item {
                        id: lockScreen
                        anchors.fill: parent
                        z: 20
                        visible: !phone.lockDismissed
                        property real progress: 0
                        readonly property string style: phoneWindow.cfg.animate ? phoneWindow.cfg.unlockStyle : "none"

                        PhoneBackdrop {
                            width: lockScreen.width
                            height: lockScreen.height
                            y: lockScreen.style === "slide" ? -height * lockScreen.progress : 0
                            opacity: lockScreen.style === "fade" || lockScreen.style === "zoom" ? 1 - lockScreen.progress : 1
                            scale: lockScreen.style === "zoom" ? 1 + .18 * lockScreen.progress : 1

                            PhoneWallpaper {
                                id: lockWallpaperImage
                                anchors.fill: parent
                                wallpaper: phoneWindow.lockWallpaperUrl
                                roundedMask: wallpaperMask
                            }

                            Column {
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.top: parent.top
                                anchors.topMargin: 96
                                spacing: 3
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: phoneWindow.timeText()
                                    color: phoneWindow.pal.clock
                                    font.pixelSize: 64
                                    font.weight: Font.Light
                                }
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: phoneWindow.fechaEspanol()
                                    color: phoneWindow.pal.date
                                    font.pixelSize: 13
                                }
                            }

                            Rectangle {
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: 30
                                width: 68
                                height: 4
                                radius: 2
                                color: phoneWindow.pal.date
                            }
                        }

                        DecorHost {
                            anchors.fill: parent
                            component: "phoneLock"
                            opacity: 1 - lockScreen.progress
                            open: phoneWindow.visible && !phoneWindow.closing && !phone.lockDismissed
                        }

                        MouseArea {
                            anchors.fill: parent
                            acceptedButtons: Qt.AllButtons
                        }

                        NumberAnimation {
                            id: unlockAnimation
                            target: lockScreen
                            property: "progress"
                            to: 1
                            duration: lockScreen.style === "none" ? 0 : phoneWindow.d(phoneWindow.cfg.unlockMs)
                            easing.type: Easing.InOutCubic
                            onFinished: phone.lockDismissed = true
                        }
                    }

                    DecorHost {
                        anchors.fill: parent
                        z: 15
                        component: "phone"
                        placement: "front"
                        open: phoneWindow.visible && !phoneWindow.closing && phone.showHome
                    }

                    // ── Phone options (gear) ─────────────────────────────
                    Rectangle {
                        anchors.fill: parent
                        z: 16
                        visible: phoneWindow.wallpaperOptionsOpen
                        color: "#99000000"
                        MouseArea {
                            anchors.fill: parent
                            onClicked: phoneWindow.wallpaperOptionsOpen = false
                        }

                        Rectangle {
                            anchors.centerIn: parent
                            width: 245
                            height: optionsColumn.implicitHeight + 30
                            radius: 17
                            color: phoneWindow.pal.panel
                            border.color: phoneWindow.pal.panelBorder
                            MouseArea { anchors.fill: parent }

                            Column {
                                id: optionsColumn
                                anchors.centerIn: parent
                                width: parent.width - 30
                                spacing: 10
                                Repeater {
                                    model: [
                                        { target: "home", label: "Fondo de inicio" },
                                        { target: "lock", label: "Fondo de bloqueo" }
                                    ]
                                    delegate: MenuRow {
                                        id: option
                                        required property var modelData
                                        width: parent.width
                                        height: 48
                                        text: modelData.label
                                        onActivated: {
                                            phoneWindow.wallpaperOptionsOpen = false
                                            phoneWindow.wallpaperTarget = modelData.target
                                        }
                                    }
                                }
                                MenuRow {
                                    width: parent.width
                                    height: 48
                                    text: "Monitor del sistema"
                                    onActivated: {
                                        phoneWindow.wallpaperOptionsOpen = false
                                        Quickshell.execDetached(["qs", "ipc", "-p", phoneWindow.studioShell, "call", "rory", "toggleMonitor"])
                                    }
                                }
                                MenuRow {
                                    width: parent.width
                                    height: 48
                                    text: "Personalizar en Studio"
                                    onActivated: {
                                        phoneWindow.wallpaperOptionsOpen = false
                                        Quickshell.execDetached(["qs", "ipc", "-p", phoneWindow.studioShell, "call", "rory", "openStudioPhone"])
                                    }
                                }
                            }
                        }
                    }

                    Loader {
                        anchors.fill: parent
                        z: 17
                        active: phoneWindow.wallpaperTarget !== ""
                        sourceComponent: WallpaperPicker {
                            radius: phoneWindow.cfg.screenRadius
                            color: Qt.darker(phoneWindow.pal.panel, 1.2)
                            headingColor: phoneWindow.pal.heading
                            textColor: phoneWindow.pal.clock
                            pathColor: phoneWindow.pal.date
                            fieldColor: phoneWindow.pal.field
                            fieldBorderColor: phoneWindow.pal.fieldBorder
                            hoverColor: phoneWindow.pal.option
                            onChosen: file => phoneWindow.selectWallpaper(file)
                            onDismissed: phoneWindow.wallpaperTarget = ""
                        }
                    }

                    // ── App drawer ───────────────────────────────────────
                    Rectangle {
                        id: drawer
                        width: parent.width
                        height: parent.height
                        radius: phoneWindow.cfg.screenRadius
                        color: phoneWindow.pal.drawer
                        z: 10
                        property real progress: phoneWindow.drawerOpen ? 1 : 0
                        Behavior on progress { NumberAnimation { duration: phoneWindow.d(phoneWindow.cfg.drawerMs); easing.type: Easing.OutCubic } }
                        readonly property string effect: phoneWindow.cfg.drawerEffect
                        y: effect === "rise" ? 36 * (1 - progress) : effect === "sheet" ? height * (1 - progress) : 0
                        opacity: effect === "sheet" ? Math.min(1, progress * 3) : effect === "rise" ? Math.min(1, progress * 1.24) : progress
                        scale: effect === "zoom" ? .9 + .1 * progress : 1
                        visible: phoneWindow.drawerOpen || progress > 0.001
                        enabled: phoneWindow.drawerOpen

                        MouseArea { anchors.fill: parent }

                        Column {
                            anchors.fill: parent
                            anchors.margins: 17
                            anchors.topMargin: 35
                            spacing: 11

                            Item {
                                width: parent.width; height: 32
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "APLICACIONES"
                                    color: phoneWindow.pal.heading
                                    font.bold: true
                                    font.pixelSize: 15
                                    font.letterSpacing: 1.2
                                }
                                Text {
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "✕"; color: phoneWindow.pal.label; font.pixelSize: 20
                                    MouseArea {
                                        anchors.fill: parent
                                        anchors.margins: -8
                                        onClicked: phoneWindow.closeDrawer()
                                    }
                                }
                            }

                            Rectangle {
                                width: parent.width; height: 40; radius: 12
                                color: phoneWindow.pal.field
                                border.color: searchInput.activeFocus ? phoneWindow.pal.accent : phoneWindow.pal.fieldBorder
                                Behavior on border.color { ColorAnimation { duration: phoneWindow.d(phoneWindow.cfg.hoverMs) } }
                                TextInput {
                                    id: searchInput
                                    anchors.fill: parent
                                    anchors.margins: 11
                                    anchors.rightMargin: 30
                                    color: phoneWindow.pal.label; font.pixelSize: 14; clip: true
                                    selectByMouse: true
                                    onTextChanged: { phoneWindow.drawerIndex = text ? 0 : -1; drawerGrid.positionViewAtBeginning() }
                                    Keys.onEscapePressed: phoneWindow.handleEscape()
                                    Keys.onDownPressed: phoneWindow.drawerIndex = phoneWindow.drawerIndex < 0 ? 0
                                        : Math.min(drawerGrid.count - 1, phoneWindow.drawerIndex + phoneWindow.cfg.drawerColumns)
                                    Keys.onUpPressed: phoneWindow.drawerIndex = Math.max(0, phoneWindow.drawerIndex - phoneWindow.cfg.drawerColumns)
                                    Keys.onTabPressed: phoneWindow.drawerIndex = Math.min(drawerGrid.count - 1, phoneWindow.drawerIndex + 1)
                                    Keys.onBacktabPressed: phoneWindow.drawerIndex = Math.max(0, phoneWindow.drawerIndex - 1)
                                    Keys.onPressed: event => {
                                        if (text !== "" || phoneWindow.drawerIndex < 0) return
                                        if (event.key === Qt.Key_Left) { phoneWindow.drawerIndex = Math.max(0, phoneWindow.drawerIndex - 1); event.accepted = true }
                                        else if (event.key === Qt.Key_Right) { phoneWindow.drawerIndex = Math.min(drawerGrid.count - 1, phoneWindow.drawerIndex + 1); event.accepted = true }
                                    }
                                    onAccepted: {
                                        if (phoneWindow.contextData) return
                                        const apps = phoneWindow.filteredApps
                                        if (phoneWindow.drawerIndex >= 0 && phoneWindow.drawerIndex < apps.length)
                                            phoneWindow.launchApp(apps[phoneWindow.drawerIndex])
                                        else if (phoneWindow.cfg.enterLaunchesFirst && apps.length)
                                            phoneWindow.launchApp(apps[0])
                                    }
                                    Text {
                                        anchors.fill: parent
                                        text: "Buscar aplicación..."
                                        color: phoneWindow.pal.placeholder; font.pixelSize: 14
                                        visible: searchInput.text.length === 0
                                    }
                                }
                                Text {
                                    anchors.right: parent.right
                                    anchors.rightMargin: 12
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: searchInput.text.length > 0
                                    text: "✕"; color: phoneWindow.pal.placeholder; font.pixelSize: 13
                                    MouseArea { anchors.fill: parent; anchors.margins: -6; onClicked: { searchInput.clear(); searchInput.forceActiveFocus() } }
                                }
                            }

                            // Filters.
                            Row {
                                id: filters
                                spacing: 6
                                Repeater {
                                    model: [["all", "Todas"], ["favorites", "Favoritas"], ["recent", "Recientes"], ["hidden", "Ocultas"]]
                                        .filter(entry => entry[0] !== "hidden" || phoneWindow.org.hidden.length > 0 || phoneWindow.drawerFilter === "hidden")
                                    delegate: Rectangle {
                                        id: chip
                                        required property var modelData
                                        readonly property bool current: phoneWindow.drawerFilter === modelData[0]
                                        width: chipText.implicitWidth + 20
                                        height: 24
                                        radius: 12
                                        color: current ? phoneWindow.pal.option : chipMouse.containsMouse ? phoneWindow.pal.field : "transparent"
                                        border.color: current ? phoneWindow.pal.accent : phoneWindow.pal.fieldBorder
                                        Behavior on color { ColorAnimation { duration: phoneWindow.d(phoneWindow.cfg.hoverMs) } }
                                        Text {
                                            id: chipText
                                            anchors.centerIn: parent
                                            text: chip.modelData[1]
                                            color: chip.current ? phoneWindow.pal.clock : phoneWindow.pal.date
                                            font.pixelSize: 11
                                        }
                                        MouseArea {
                                            id: chipMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            onClicked: {
                                                phoneWindow.drawerFilter = chip.modelData[0]
                                                phoneWindow.drawerIndex = -1
                                                drawerGrid.positionViewAtBeginning()
                                                phoneWindow.iconsHide("drawer")
                                                Qt.callLater(() => phoneWindow.iconsPlay("drawer"))
                                                searchInput.forceActiveFocus()
                                            }
                                        }
                                    }
                                }
                            }

                            GridView {
                                id: drawerGrid
                                width: parent.width
                                height: parent.height - 32 - 40 - 24 - 3 * 11
                                cellWidth: width / phoneWindow.cfg.drawerColumns
                                cellHeight: phoneWindow.cfg.drawerIconSize + 49
                                clip: true
                                boundsBehavior: Flickable.StopAtBounds
                                model: phoneWindow.filteredApps
                                cacheBuffer: 200

                                header: Column {
                                    width: drawerGrid.width
                                    visible: phoneWindow.drawerHeaderShown
                                    height: phoneWindow.drawerHeaderShown ? implicitHeight + 6 : 0
                                    spacing: 4
                                    DrawerRow { title: "FAVORITAS"; apps: phoneWindow.cfg.showFavorites ? phoneWindow.favoriteRow : []; prefix: "fav:" }
                                    DrawerRow { title: "RECIENTES"; apps: phoneWindow.cfg.showRecents ? phoneWindow.recentRow : []; prefix: "rec:" }
                                    Rectangle {
                                        width: parent.width; height: 1
                                        color: phoneWindow.pal.fieldBorder
                                        opacity: .6
                                    }
                                }

                                delegate: Item {
                                    id: drawerSlot
                                    required property DesktopEntry modelData
                                    required property int index
                                    width: drawerGrid.cellWidth
                                    height: drawerGrid.cellHeight

                                    PhoneTile {
                                        anchors.fill: parent
                                        anchors.topMargin: 2
                                        host: phoneWindow
                                        tileSize: phoneWindow.cfg.drawerIconSize
                                        iconSize: Math.round(phoneWindow.cfg.drawerIconSize * phoneWindow.cfg.iconSize / Math.max(1, phoneWindow.cfg.tileSize))
                                        showLabel: true
                                        labelLines: phoneWindow.cfg.drawerLabelLines ? 2 : 1
                                        labelSize: phoneWindow.cfg.labelSize
                                        appId: drawerSlot.modelData.id
                                        iconName: drawerSlot.modelData.icon
                                        label: drawerSlot.modelData.name
                                        favorite: phoneWindow.favoriteSet.has(drawerSlot.modelData.id)
                                        hovered: drawerMouse.containsMouse
                                        highlighted: phoneWindow.drawerIndex === drawerSlot.index
                                        group: "drawer"
                                        appearIndex: drawerSlot.index
                                        launchKey: "drawer:" + drawerSlot.modelData.id
                                    }
                                    MouseArea {
                                        id: drawerMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                                        onClicked: mouse => {
                                            const app = drawerSlot.modelData
                                            if (mouse.button === Qt.RightButton)
                                                phoneWindow.showContext("drawer", {appId: app.id, appName: app.name, iconFile: "", key: "drawer:" + app.id})
                                            else
                                                phoneWindow.launchApp(app, "drawer:" + app.id)
                                        }
                                    }
                                }

                                Text {
                                    anchors.centerIn: parent
                                    visible: drawerGrid.count === 0
                                    width: parent.width - 20
                                    horizontalAlignment: Text.AlignHCenter
                                    wrapMode: Text.WordWrap
                                    text: phoneWindow.query ? "No se encontraron aplicaciones"
                                        : phoneWindow.drawerFilter === "favorites" ? "Aún no tienes favoritas.\nClic derecho en una app › Añadir a favoritas"
                                        : phoneWindow.drawerFilter === "recent" ? "Todavía no has abierto apps desde el teléfono"
                                        : "No hay aplicaciones"
                                    color: phoneWindow.pal.placeholder
                                    font.pixelSize: 13
                                }
                            }
                        }
                    }

                    // ── Folder ───────────────────────────────────────────
                    Item {
                        id: folderLayer
                        anchors.fill: parent
                        z: 14
                        property real progress: 0
                        visible: phoneWindow.openFolder !== null && progress > 0.001 || folderAnimation.running
                        NumberAnimation {
                            id: folderAnimation
                            target: folderLayer
                            property: "progress"
                            duration: phoneWindow.d(phoneWindow.cfg.folderMs)
                            easing.type: to > 0 ? Easing.OutCubic : Easing.InCubic
                            onFinished: if (to === 0) phoneWindow.openFolder = null
                        }

                        Rectangle {
                            anchors.fill: parent
                            color: "#000000"
                            opacity: .55 * folderLayer.progress
                            radius: phoneWindow.cfg.screenRadius
                            MouseArea { anchors.fill: parent; onClicked: phoneWindow.closeFolder(false) }
                        }

                        Rectangle {
                            id: folderPanel
                            readonly property int columns: phoneWindow.cfg.folderColumns
                            readonly property var apps: phoneWindow.openFolder ? phoneWindow.openFolder.apps : []
                            readonly property real cell: phoneWindow.cfg.tileSize + 22
                            readonly property real cellH: phoneWindow.cfg.tileSize + 42
                            width: Math.min(parent.width - 28, columns * cell + 28)
                            height: Math.min(parent.height - 60, 64 + Math.max(1, Math.ceil(apps.length / columns)) * cellH + 14)
                            readonly property real centerX: parent.width / 2
                            readonly property real centerY: parent.height / 2
                            readonly property real p: folderLayer.progress
                            x: (phoneWindow.folderOrigin.x + (centerX - phoneWindow.folderOrigin.x) * p) - width / 2
                            y: (phoneWindow.folderOrigin.y + (centerY - phoneWindow.folderOrigin.y) * p) - height / 2
                            scale: .2 + .8 * p
                            opacity: Math.min(1, p * 1.6)
                            radius: 22
                            color: phoneWindow.pal.panel
                            border.color: phoneWindow.pal.panelBorder
                            MouseArea { anchors.fill: parent; onClicked: phoneWindow.commitRename() }

                            Item {
                                id: folderHeader
                                x: 14; y: 12
                                width: parent.width - 28
                                height: 34
                                Text {
                                    anchors.fill: parent
                                    visible: !phoneWindow.renamingFolder
                                    verticalAlignment: Text.AlignVCenter
                                    horizontalAlignment: Text.AlignHCenter
                                    text: phoneWindow.openFolder?.name ?? ""
                                    color: phoneWindow.pal.clock
                                    font.pixelSize: 16
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.IBeamCursor
                                        onClicked: phoneWindow.startRename()
                                    }
                                }
                                Rectangle {
                                    anchors.fill: parent
                                    visible: phoneWindow.renamingFolder
                                    radius: 10
                                    color: phoneWindow.pal.field
                                    border.color: phoneWindow.pal.accent
                                    TextInput {
                                        id: folderTitle
                                        anchors.fill: parent
                                        anchors.margins: 8
                                        horizontalAlignment: TextInput.AlignHCenter
                                        verticalAlignment: TextInput.AlignVCenter
                                        color: phoneWindow.pal.clock
                                        font.pixelSize: 15
                                        maximumLength: 40
                                        selectByMouse: true
                                        clip: true
                                        onAccepted: phoneWindow.commitRename()
                                        Keys.onEscapePressed: { phoneWindow.renamingFolder = false; homeFocus.forceActiveFocus() }
                                    }
                                }
                            }

                            GridView {
                                x: 14
                                y: 56
                                width: parent.width - 28
                                height: parent.height - 64
                                clip: true
                                interactive: contentHeight > height
                                boundsBehavior: Flickable.StopAtBounds
                                cellWidth: width / folderPanel.columns
                                cellHeight: folderPanel.cellH
                                model: folderPanel.apps
                                delegate: Item {
                                    id: folderSlot
                                    required property var modelData
                                    required property int index
                                    width: GridView.view.cellWidth
                                    height: GridView.view.cellHeight
                                    PhoneTile {
                                        anchors.fill: parent
                                        host: phoneWindow
                                        appId: folderSlot.modelData.appId
                                        label: folderSlot.modelData.appName
                                        iconFile: folderSlot.modelData.iconFile
                                        favorite: phoneWindow.favoriteSet.has(folderSlot.modelData.appId)
                                        hovered: folderMouse.containsMouse
                                        group: "folder"
                                        appearIndex: folderSlot.index
                                        launchKey: "folder:" + folderSlot.modelData.appId
                                    }
                                    MouseArea {
                                        id: folderMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                                        onClicked: mouse => {
                                            const data = Object.assign({folderId: phoneWindow.openFolder.id, key: "folder:" + folderSlot.modelData.appId}, folderSlot.modelData)
                                            if (mouse.button === Qt.RightButton) phoneWindow.showContext("folder", data)
                                            else phoneWindow.launchShortcut(data.appId, data.appName, data.key)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // ── Context menu ─────────────────────────────────────
                    Rectangle {
                        id: contextLayer
                        anchors.fill: parent
                        z: 18
                        property real progress: phoneWindow.contextData !== null ? 1 : 0
                        Behavior on progress { NumberAnimation { duration: phoneWindow.d(150); easing.type: Easing.OutCubic } }
                        visible: progress > 0.001
                        enabled: phoneWindow.contextData !== null
                        color: "#99000000"
                        opacity: progress
                        radius: phoneWindow.cfg.screenRadius
                        MouseArea { anchors.fill: parent; onClicked: phoneWindow.contextData = null }
                        Rectangle {
                            anchors.centerIn: parent
                            width: 245
                            height: Math.min(parent.height - 40, contextColumn.implicitHeight + 30)
                            radius: 17
                            scale: .92 + .08 * contextLayer.progress
                            color: phoneWindow.pal.panel
                            border.color: phoneWindow.pal.panelBorder
                            border.width: 1
                            clip: true
                            MouseArea { anchors.fill: parent }
                            Column {
                                id: contextColumn
                                anchors.fill: parent
                                anchors.margins: 15
                                spacing: 8
                                Row {
                                    width: parent.width
                                    spacing: 10
                                    PhoneIcon {
                                        width: 26; height: 26
                                        visible: phoneWindow.contextData?.kind !== "folder"
                                        accent: phoneWindow.pal.accent
                                        preferred: phoneWindow.contextData?.iconFile ?? ""
                                        iconName: phoneWindow.contextData ? (phoneWindow.entryFor(phoneWindow.contextData.appId ?? "")?.icon ?? phoneWindow.contextData.appId ?? "") : ""
                                    }
                                    Text {
                                        width: parent.width - 36
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: phoneWindow.contextData ? (phoneWindow.contextData.kind === "folder" ? phoneWindow.contextData.name : phoneWindow.contextData.appName) : ""
                                        color: phoneWindow.pal.label; font.bold: true; font.pixelSize: 15
                                        elide: Text.ElideRight
                                    }
                                }
                                Repeater {
                                    model: phoneWindow.contextEntries
                                    delegate: MenuRow {
                                        required property var modelData
                                        width: contextColumn.width
                                        text: modelData.text
                                        danger: !!modelData.danger
                                        sub: !!modelData.sub
                                        onActivated: {
                                            const run = modelData.run
                                            phoneWindow.contextData = null
                                            run()
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Text {
                        id: noticeText
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 110
                        z: 19
                        color: "white"; font.pixelSize: 12
                        style: Text.Outline; styleColor: "black"
                    }
                }
            }
        }

        // Favorites and recents above the drawer grid.
        component DrawerRow: Column {
            id: drawerRow
            required property string title
            required property var apps
            required property string prefix
            width: parent ? parent.width : 0
            visible: apps.length > 0
            spacing: 2
            Text {
                text: drawerRow.title
                color: phoneWindow.pal.heading
                font.pixelSize: 10
                font.letterSpacing: 1.4
                font.bold: true
            }
            Flow {
                width: parent.width
                Repeater {
                    model: drawerRow.apps
                    delegate: Item {
                        id: rowSlot
                        required property DesktopEntry modelData
                        width: drawerRow.width / phoneWindow.cfg.drawerColumns
                        height: phoneWindow.cfg.drawerIconSize * .8 + 34
                        PhoneTile {
                            anchors.fill: parent
                            host: phoneWindow
                            tileSize: phoneWindow.cfg.drawerIconSize * .8
                            iconSize: Math.round(phoneWindow.cfg.drawerIconSize * .8 * phoneWindow.cfg.iconSize / Math.max(1, phoneWindow.cfg.tileSize))
                            labelSize: Math.max(7, phoneWindow.cfg.labelSize - 1)
                            appId: rowSlot.modelData.id
                            iconName: rowSlot.modelData.icon
                            label: rowSlot.modelData.name
                            hovered: rowMouse.containsMouse
                            group: "drawer"
                            launchKey: drawerRow.prefix + rowSlot.modelData.id
                        }
                        MouseArea {
                            id: rowMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            onClicked: mouse => {
                                const app = rowSlot.modelData
                                if (mouse.button === Qt.RightButton)
                                    phoneWindow.showContext("drawer", {appId: app.id, appName: app.name, iconFile: "", key: drawerRow.prefix + app.id})
                                else phoneWindow.launchApp(app, drawerRow.prefix + app.id)
                            }
                        }
                    }
                }
            }
        }
    }
}
