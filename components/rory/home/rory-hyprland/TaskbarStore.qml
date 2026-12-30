pragma ComponentBehavior: Bound
import QtQuick
import QtCore
import Quickshell.Io
import "BarEngine.js" as E
import "BarGraphics.js" as G
import "StudioProfiles.js" as Profiles
import "BarDemos.js" as Demos
import "BarFxDemos.js" as FxDemos
import "BarDesigns.js" as Designs
import "BarModules.js" as M
import "BarFx.js" as F
import "BarMenu.js" as Menu
import "BarMenuDemos.js" as MenuDemos
import "StudioStyle.js" as S

// Rory Bar Studio · almacén único de las barras modulares.
//   document.layouts = perfiles de barras (composiciones completas; «global» es
//                      el predeterminado). Los vincula «Fondos y perfiles».
//   document.working = composición en pantalla y el perfil del que viene; puede
//                      tener cambios sin guardar (se conservan al reiniciar).
// El documento v1 se convierte una sola vez; el original queda guardado
// intacto en [Taskbars] dataV1 (restauración: copiarlo de vuelta a data).
Item {
    id: store
    visible: false
    width: 0
    height: 0
    required property url storagePath
    required property var associations
    required property var wallpaperSettings
    property var document: E.catalog()
    property bool ready: false
    property string error: ""
    property string selected: ""
    property string selectedNode: ""
    // Selección múltiple (ids de capas, nodos, recortes o la propia barra); la
    // primera es la principal (selectedNode; "" = la barra).
    property var selection: []
    property int pointIndex: -1
    // dragging = «Editar en el escritorio» (nombre de la fase 1).
    property bool dragging: false
    readonly property BarResources library: BarResources { store: store }
    function engineResources(bars) { return E.resourcesOf(bars) }
    property CrimsonCoordinator crimson: null
    property var studio: null
    // Fase 3: servicios existentes que comparten los módulos (opcionales en las pruebas).
    property var services: null               // SystemState
    property var notifications: null          // RoryNotificationSource (lleva el enlace de Rory)
    property var rory: notifications ? notifications.rory : null
    property var sysmon: null                 // SysMonService (solo lectura)
    readonly property BarDataHub dataHub: BarDataHub {
        services: store.services
        notifications: store.notifications
        notificationOptions: store.studio ? store.studio.notificationOptions : null
        rory: store.rory
        wallpaperSettings: store.wallpaperSettings
        sysmon: store.sysmon
    }
    // Fase 4: motor de comportamientos y animaciones (estados temporales, nunca en el catálogo).
    readonly property BarFxEngine fxEngine: BarFxEngine { store: store }
    property string fxShowZones: ""           // barra cuyas zonas de activación se dibujan (editor)
    // Barras ocultadas a mano desde un módulo («Mostrar u ocultar otra barra»):
    // solo en esta sesión, sin cambiar el perfil.
    property var hiddenBars: []
    function toggleRuntimeHidden(id) { hiddenBars = hiddenBars.indexOf(id) >= 0 ? hiddenBars.filter(x => x !== id) : hiddenBars.concat([id]) }
    // Perfil vinculado al fondo activo (o el predeterminado).
    readonly property string profileId: {
        const id = associations.taskbarProfile(wallpaperSettings.activeWallpaper)
        return document.layouts.some(p => p.id === id) ? id : "global"
    }
    readonly property bool associationsReady: associations.ready !== false
    readonly property var layout: document.layouts.find(p => p.id === document.working.profile) ?? document.layouts[0]
    // Lo que se dibuja: la composición en pantalla.
    // Fase 5: los menús personalizados son composiciones con «menu» en la misma
    // lista (viajan con los perfiles, el historial y la exportación). «bars» son
    // solo las barras; el editor trabaja sobre las barras o los menús («target»).
    // Integración de RoryBar: la barra principal es una composición más (clave
    // «main», id «rorybar»), con su interruptor (enabled) y su motor (main.renderer).
    // Con el motor «original» la dibuja RoryBar.qml tal cual y su árbol es el reflejo
    // del diseño original vigente (mainDerived), que se usa al editarla.
    readonly property var mainStored: E.mainOf(document.working.bars)
    readonly property var roryStyle: studio && studio.roryBarStyle ? studio.roryBarStyle : null
    readonly property string roryTheme: studio && studio.roryBarTheme === "sakura" ? "sakura" : "crimson"
    readonly property bool mainOriginal: !!mainStored && mainStored.main.renderer === "original"
    readonly property var mainDerived: mainOriginal ? E.normalizeBars([E.mainBar(roryStyle || mainStored.main.style, roryTheme, mainStored)])[0] : null
    readonly property var allBars: mainOriginal ? document.working.bars.map(b => b.main && mainDerived ? mainDerived : b) : document.working.bars
    readonly property var mainBar: allBars.find(b => !!b.main) ?? null
    readonly property var bars: allBars.filter(b => !b.menu && !b.main)
    readonly property var menus: allBars.filter(b => !!b.menu)
    readonly property string target: studio && studio.barsTarget === "menus" ? "menus" : studio && studio.barsTarget === "rory" ? "main" : "bars"
    readonly property var editList: target === "menus" ? menus : target === "main" ? (mainBar ? [mainBar] : []) : bars
    // Quién dibuja la barra principal. Con el motor original y la edición sobre el
    // escritorio de la barra principal, el motor modular la muestra mientras se edita
    // (tiradores, guías…); al salir sin cambios vuelve RoryBar.qml.
    readonly property bool mainEditPreview: !!mainBar && mainOriginal && !!studio && studio.page === "taskbars" && target === "main" && dragging
    readonly property bool mainModularShown: !!mainBar && mainBar.enabled && (!mainOriginal || mainEditPreview)
    readonly property bool mainOriginalShown: !ready || !mainBar || (mainBar.enabled && mainOriginal && !mainEditPreview)
    // Barras que dibuja el motor modular (TaskbarHost): las modulares y, si toca, la principal.
    readonly property var drawnBars: mainModularShown ? [mainBar].concat(bars) : bars
    readonly property var bar: editList.find(b => b.id === selected) ?? editList[0] ?? null
    function docOf(id) { return allBars.find(b => b.id === id) ?? null }
    // Menús abiertos (estado en memoria, nunca en el catálogo) y servicios simulados.
    readonly property BarMenuManager menuManager: BarMenuManager { store: store }
    readonly property BarMenuSim menuSim: BarMenuSim { }
    readonly property var node: bar && selectedNode ? E.find(bar, selectedNode) : null
    readonly property bool dirty: !E.same(document.working.bars, layout ? layout.bars : [])
    // Superficies vivas (una por barra visible y pantalla): diagnóstico y pruebas.
    property var surfaces: []
    function registerSurface(s) { surfaces = surfaces.concat([s]) }
    function unregisterSurface(s) { surfaces = surfaces.filter(x => x !== s) }
    property var undoStack: []
    property var redoStack: []
    property string lastMergeKey: ""
    property double lastEditTime: 0

    readonly property alias savedSettings: saved
    Settings { id: saved; location: store.storagePath; category: "Taskbars"; property string data: ""; property string dataV1: ""; property string dataV2: ""; property string dataV3: ""; property string dataV4: ""; property string dataPreMain: ""; property string mainOriginal: "" }
    // Preferencias del editor directo (no forman parte de los perfiles).
    Settings { id: editorSaved; location: store.storagePath; category: "BarStudioEditor"; property string prefs: ""; property string colors: "" }
    // Colores del editor: recientes, favoritos y paletas propias. Un color
    // «independiente» (#RRGGBB) nunca cambia con el tema; uno «vinculado» (@accent…)
    // sigue a la paleta del sistema de la barra.
    property var colorRecents: []
    property var colorFavorites: []
    property var colorPalettes: []          // [{name, colors:[…]}]
    function saveColors() { editorSaved.colors = JSON.stringify({recents: colorRecents, favorites: colorFavorites, palettes: colorPalettes}) }
    function noteColor(c) {
        if (!G.isHex(c)) return
        colorRecents = [c.toLowerCase()].concat(colorRecents.filter(x => x !== c.toLowerCase())).slice(0, 12); saveColors()
    }
    function toggleFavorite(c) {
        if (!G.isHex(c)) return
        const k = c.toLowerCase()
        colorFavorites = colorFavorites.indexOf(k) >= 0 ? colorFavorites.filter(x => x !== k) : colorFavorites.concat([k]).slice(-24); saveColors()
    }
    function addPalette(name, colors) {
        const clean = (colors || []).filter(c => G.isHex(c)).map(c => c.toLowerCase()).slice(0, 24)
        colorPalettes = colorPalettes.concat([{name: String(name || "Paleta").trim().slice(0, 40) || "Paleta", colors: clean}]).slice(0, 20); saveColors()
    }
    function editPalette(i, colors) {
        if (i < 0 || i >= colorPalettes.length) return
        const next = colorPalettes.slice(); next[i] = {name: next[i].name, colors: colors.filter(c => G.isHex(c)).slice(0, 24)}; colorPalettes = next; saveColors()
    }
    function removePalette(i) { colorPalettes = colorPalettes.filter((p, k) => k !== i); saveColors() }
    readonly property var prefDefaults: ({grid: false, gridSize: 8, snap: true, threshold: 6, guides: true, additive: false, pointEdit: false, keepRatio: false})
    property var editorPrefs: prefDefaults
    function setPref(key, value) {
        if (!(key in prefDefaults) || typeof value !== typeof prefDefaults[key]) return
        const next = Object.assign({}, editorPrefs); next[key] = value
        if (key === "gridSize") next.gridSize = Math.max(2, Math.min(200, Math.round(value)))
        if (key === "threshold") next.threshold = Math.max(1, Math.min(40, Math.round(value)))
        editorPrefs = next
        editorSaved.prefs = JSON.stringify(next)
    }
    Component.onCompleted: {
        try {
            const c = JSON.parse(editorSaved.colors || "{}")
            colorRecents = (c.recents || []).filter(G.isHex).slice(0, 12); colorFavorites = (c.favorites || []).filter(G.isHex).slice(0, 24)
            colorPalettes = (c.palettes || []).filter(x => x && typeof x.name === "string" && Array.isArray(x.colors)).map(x => ({name: x.name.slice(0, 40), colors: x.colors.filter(G.isHex).slice(0, 24)})).slice(0, 20)
        } catch (e) {}
        loadModuleLibrary()
        loadFxLibrary()
        loadMenuLibrary()
        try { const p = JSON.parse(editorSaved.prefs || "{}"); const out = Object.assign({}, prefDefaults); for (const k in prefDefaults) if (typeof p[k] === typeof prefDefaults[k]) out[k] = p[k]; editorPrefs = out } catch (e) {}
        try {
            if (saved.data) {
                const raw = JSON.parse(saved.data)
                if (raw.version === 1 && !saved.dataV1) saved.dataV1 = saved.data   // copia intacta antes de convertir
                if (raw.version === 2 && !saved.dataV2) saved.dataV2 = saved.data   // ídem para la fase 2
                if (raw.version === 3 && !saved.dataV3) saved.dataV3 = saved.data   // ídem para la fase 3
                // Fase 5: copia intacta del catálogo tal como estaba antes de los menús
                // (restauración: copiar dataV4 a data). El formato sigue siendo v4.
                if (raw.version === 4 && !saved.dataV4) { saved.dataV4 = saved.data; saved.sync() }
                // Integración de RoryBar: copia exacta del catálogo antes de añadir la barra
                // principal a cada perfil (restauración: copiar dataPreMain a data).
                const hadMain = !!(raw.working && Array.isArray(raw.working.bars) && raw.working.bars.some(b => b && b.main))
                if (!hadMain && !saved.dataPreMain) { saved.dataPreMain = saved.data; saved.sync() }
                document = E.read(raw)
                if (raw.version !== E.VERSION || !hadMain) { saved.data = JSON.stringify(document); saved.sync() }
            } else document = E.read(E.catalog())   // catálogo nuevo: con su barra principal (no se guarda hasta el primer cambio)
            ready = true
            syncTimer.restart()
        } catch (e) { error = String(e.message || e) }
    }
    // Al arrancar se espera a que el fondo activo y las asociaciones se asienten
    // (mientras tanto se dibuja la composición guardada); después, al momento.
    property bool settled: false
    Timer { id: syncTimer; interval: store.settled ? 60 : 1500; onTriggered: { store.syncProfile(); store.settled = true } }
    onProfileIdChanged: syncTimer.restart()
    onAssociationsReadyChanged: syncTimer.restart()
    Connections { target: store.wallpaperSettings; function onActiveWallpaperChanged() { store.crimson?.close() } }

    function persist(next) {
        saved.data = JSON.stringify(next)
        saved.sync()
        document = next
        error = ""
    }
    // Cambio validado sobre todo el documento (también lo usa «Fondos y perfiles»).
    function change(operation) {
        if (!ready) return false
        try {
            const next = E.copy(document)
            operation(next)
            persist(E.read(next))
            return true
        } catch (e) { error = String(e.message || e); return false }
    }
    // Al cambiar de fondo: los cambios sin guardar van a su perfil y se carga el nuevo.
    function syncProfile() {
        if (!ready || !associationsReady || document.working.profile === profileId) return
        const from = document.working.profile
        change(doc => {
            const old = doc.layouts.find(p => p.id === from)
            if (old && !E.same(doc.working.bars, old.bars)) old.bars = E.copy(doc.working.bars)
            const next = doc.layouts.find(p => p.id === profileId)
            doc.working = {profile: profileId, bars: E.copy(next.bars)}
        })
        undoStack = []; redoStack = []; lastMergeKey = ""
        selected = ""; selectedNode = ""; selection = []; dragging = false
        crimson?.close()
        menuManager.closeAll(true)
    }

    // ------------------------------------------------------------ historial
    // Toda modificación de la composición pasa por aquí (deshacer/rehacer).
    function editWorking(mutator, mergeKey) {
        if (!ready) return false
        const before = E.copy(document.working.bars)
        const now = Date.now()
        const merge = !!mergeKey && mergeKey === lastMergeKey && now - lastEditTime < 1500
        const derived = mainDerived
        const ok = change(doc => {
            // Barra principal con el motor original: se edita su reflejo del diseño
            // original. Si cambia el diseño (no solo el interruptor, el nombre o el
            // bloqueo), pasa al motor modular; si no, se conserva tal cual estaba.
            const list = doc.working.bars
            const at = list.findIndex(b => E.isMain(b))
            const stored = at >= 0 && list[at].main.renderer === "original" ? list[at] : null
            if (stored && derived) { list[at] = E.copy(derived); list[at].main.style = E.copy(stored.main.style) }
            mutator(list, doc)
            if (!stored || !derived || mainRaw) return
            const j = list.findIndex(b => E.isMain(b) && b.id === stored.id)
            if (j < 0) return
            const now = list[j]
            if (E.mainDesignChanged(derived, now)) now.main.renderer = "modular"
            else list[j] = Object.assign(E.copy(stored), {enabled: now.enabled, locked: now.locked, name: now.name})
        })
        if (!ok) return false
        if (E.same(before, document.working.bars)) return true
        if (!merge) { undoStack = capHistory(undoStack.concat([JSON.stringify(before)])); redoStack = [] }
        lastMergeKey = mergeKey || ""; lastEditTime = now
        return true
    }
    // Historial como texto JSON (compacto) y limitado a 100 pasos y ~6 M de
    // caracteres: con módulos grandes no acumula decenas de MiB (fase 3).
    function capHistory(list) {
        let out = list.slice(-100), total = out.reduce((n, x) => n + x.length, 0)
        while (out.length > 1 && total > 6000000) { total -= out[0].length; out = out.slice(1) }
        return out
    }
    function undo() {
        if (!undoStack.length) return
        const prev = undoStack[undoStack.length - 1]
        const cur = JSON.stringify(document.working.bars)
        if (change(doc => { doc.working.bars = keepMainStyle(JSON.parse(prev), doc.working.bars) })) { undoStack = undoStack.slice(0, -1); redoStack = capHistory(redoStack.concat([cur])); lastMergeKey = "" }
    }
    function redo() {
        if (!redoStack.length) return
        const next = redoStack[redoStack.length - 1]
        const cur = JSON.stringify(document.working.bars)
        if (change(doc => { doc.working.bars = keepMainStyle(JSON.parse(next), doc.working.bars) })) { redoStack = redoStack.slice(0, -1); undoStack = capHistory(undoStack.concat([cur])); lastMergeKey = "" }
    }

    // ------------------------------------------------------------ selección
    property bool syncingSelection: false
    function select(barId, ids) {
        if (barId && barId !== selected) { selected = barId; pointIndex = -1 }
        const b = allBars.find(x => x.id === (barId || selected))
        // La barra principal y las modulares tienen destinos distintos en el editor.
        if (b && studio && !b.menu) {
            if (b.main && studio.barsTarget !== "rory") studio.barsTarget = "rory"
            else if (!b.main && studio.barsTarget === "rory") studio.barsTarget = "modular"
        }
        const clean = (ids || []).filter(id => b && E.find(b, id))
        syncingSelection = true
        selection = clean
        selectedNode = clean.length && clean[0] !== (b ? b.id : "") ? clean[0] : ""
        syncingSelection = false
    }
    function toggleSelected(barId, id) {
        if (barId !== selected) { select(barId, [id]); return }
        select(barId, selection.indexOf(id) >= 0 ? selection.filter(x => x !== id) : selection.concat([id]))
    }
    onSelectedNodeChanged: {
        if (syncingSelection) return
        const primary = selection.length ? (bar && selection[0] === bar.id ? "" : selection[0]) : ""
        if (primary !== selectedNode) selection = selectedNode ? [selectedNode] : []
        pointIndex = -1
    }
    onSelectedChanged: if (!syncingSelection) { selection = []; pointIndex = -1 }
    onDraggingChanged: if (dragging) ensureBlurRule()

    // ------------------------------------------------------------ barras
    function barIn(list, id) { const b = list.find(x => x.id === id); if (!b) throw new Error("La barra ya no existe"); return b }
    function unlocked(b, id) { if (E.isLocked(b, id || b.id)) throw new Error("Desbloquea la barra o el elemento para editarlo") }
    function createBar(preset, name) {
        const b = E.fromPreset(preset || "empty", Profiles.uniqueName({profiles: bars}, name || "Barra " + (bars.length + 1)))
        if (editWorking(list => list.push(b))) { selected = b.id; selectedNode = ""; return b.id }
        return ""
    }
    function duplicateBar(id) {
        const src = bars.find(b => b.id === id) ?? (mainBar && mainBar.id === id ? mainBar : null)
        if (!src) return ""
        const b = E.reidentify(src)
        // Copia de la barra principal = barra modular corriente (sustituta), con las mismas partes.
        if (b.main) { delete b.main; b.name = "Sustituta de la barra principal" }
        b.name = Profiles.uniqueName({profiles: bars}, src.main ? b.name : src.name + " (copia)")
        if (editWorking(list => list.splice(list.findIndex(x => x.id === id) + 1, 0, b))) { selected = b.id; selectedNode = ""; return b.id }
        return ""
    }
    function renameBar(id, name) {
        const clean = String(name || "").trim()
        if (!clean) { error = "El nombre no puede estar vacío"; return false }
        return editWorking(list => { barIn(list, id).name = clean.slice(0, 80) })
    }
    function removeBar(id) {
        const ok = editWorking(list => { const i = list.findIndex(b => b.id === id); if (i < 0) throw new Error("La barra ya no existe")
            if (E.isMain(list[i])) throw new Error("La barra principal no se elimina: apágala con su interruptor (conserva su configuración)")
            list.splice(i, 1) })
        if (ok && selected === id) { selected = ""; selectedNode = "" }
        return ok
    }
    // ------------------------------------------------------------ barra principal (RoryBar)
    // Deshacer y rehacer no devuelven ajustes antiguos del diseño original (se
    // editan en su propia categoría y se sincronizan aparte).
    function keepMainStyle(list, current) {
        const now = E.mainOf(current), m = E.mainOf(list)
        if (now && m && now.main.style !== null && m.main.style !== null) m.main.style = E.copy(now.main.style)
        return list
    }
    // Interruptor: apagada no la dibuja ningún motor y conserva toda su configuración.
    function setMainEnabled(on) { return !!mainBar && editWorking(list => { E.mainOf(list).enabled = !!on }, "") }
    // Volver al diseño original: RoryBar.qml con sus ajustes vigentes. El diseño
    // modular se descarta (Deshacer lo recupera). withStyle = además, los ajustes
    // del diseño original tal como estaban al integrar la barra en Studio.
    function restoreMainOriginal(withStyle) {
        if (!mainBar) return false
        dragging = false
        if (withStyle && saved.mainOriginal && studio && studio.replaceRoryBarStyle) {
            try { studio.replaceRoryBarStyle(JSON.parse(saved.mainOriginal)) } catch (e) { error = "No se pudo leer la copia del diseño original" }
        }
        mainRaw = true      // lo que deja la restauración es exactamente lo que se guarda
        const ok = editWorking(list => {
            const i = list.findIndex(b => E.isMain(b)), old = list[i]
            const fresh = E.mainPlaceholder(old)
            fresh.enabled = true; fresh.locked = false
            if (old.main.style !== null && roryStyle) fresh.main.style = E.copy(roryStyle)
            list[i] = fresh
        }, "")
        mainRaw = false
        if (ok) select(E.MAIN_ID, [])
        return ok
    }
    property bool mainRaw: false
    // Selección desde el escritorio: clic derecho sobre la barra principal (o una de sus
    // partes) → Studio › Barras › Barra principal › Propiedades del dock, con esa parte elegida.
    signal mainDockRequested()
    function openMainDock(source) {
        if (!studio || !mainBar || !studio.open) return false
        const s = surfaces.find(x => x && x.barId === E.MAIN_ID)
        dragging = false
        S.remember("bars.category", "maindock")
        studio.barsTarget = "rory"
        select(E.MAIN_ID, source && source !== "@bar" && E.find(mainBar, source) ? [source] : [])
        studio.open("taskbars", s && s.output ? s.output : null)
        mainDockRequested()
        return true
    }
    Connections {
        target: store.fxEngine
        function onPointerRight(barId, source) { if (barId === E.MAIN_ID) store.openMainDock(source) }
    }
    // Studio › Barras › Dock: pasa la barra principal al motor personalizado con el mismo
    // aspecto (su reflejo del diseño original), para editar lo que solo admite ese motor
    // (escala, ampliación…). Deshacer vuelve al diseño original.
    function mainUseModular() {
        if (!mainBar || !mainOriginal || !mainDerived) return !!mainBar
        mainRaw = true
        const ok = editWorking(list => {
            const i = list.findIndex(b => E.isMain(b))
            if (i < 0) return
            const keep = list[i]
            list[i] = E.copy(mainDerived)
            list[i].enabled = keep.enabled; list[i].locked = keep.locked; list[i].name = keep.name
            list[i].main = {renderer: "modular", style: keep.main.style === null ? null : E.copy(keep.main.style)}
        }, "")
        mainRaw = false
        return ok
    }
    readonly property bool hasMainOriginalCopy: saved.mainOriginal !== ""
    // Perfiles: null = sigue el diseño original vigente; con copia propia, este perfil
    // recuerda sus ajustes del diseño original (y al activarlo se aplican).
    readonly property bool mainKeepsStyle: !!mainStored && mainStored.main.style !== null
    function setMainKeepsStyle(on) {
        if (!mainStored || !roryStyle) return false
        return change(doc => { E.mainOf(doc.working.bars).main.style = on ? E.copy(roryStyle) : null })
    }
    function mainStyleFromGlobal() {
        if (!ready || !settled || !roryStyle || !mainStored || mainStored.main.style === null) return
        if (E.same(mainStored.main.style, roryStyle)) return
        change(doc => { E.mainOf(doc.working.bars).main.style = E.copy(roryStyle) })
    }
    function mainStyleToGlobal() {
        if (!ready || !settled || !roryStyle || !mainStored || mainStored.main.style === null || !studio || !studio.replaceRoryBarStyle) return
        if (!E.same(mainStored.main.style, roryStyle)) studio.replaceRoryBarStyle(mainStored.main.style)
    }
    onDocumentChanged: Qt.callLater(mainStyleToGlobal)
    Connections { target: store.studio; ignoreUnknownSignals: true; function onRoryBarStyleChanged() { store.mainStyleFromGlobal() } }
    // Copia de los ajustes del diseño original al integrar RoryBar (una sola vez).
    onSettledChanged: if (settled && ready && !saved.mainOriginal && roryStyle) { saved.mainOriginal = JSON.stringify(roryStyle); saved.sync() }
    // Exportación portátil: la barra principal viaja con su diseño completo (con el
    // motor original, su reflejo) y con los ajustes de su diseño original.
    function portableBars(list) {
        return E.copy(list).map(b => {
            if (!E.isMain(b)) return b
            const style = b.main.style || roryStyle
            if (b.main.renderer === "original") { const d = E.mainBar(style, roryTheme, b); d.main.style = style ? E.copy(style) : null; return d }
            if (b.main.style === null && style) b.main.style = E.copy(style)
            return b
        })
    }
    // Sustituir la barra principal por una barra modular: copia corriente con las
    // mismas partes y servicios (sin duplicar procesos) y la principal se apaga.
    function replaceMainWithModular() {
        if (!mainBar) return ""
        const id = duplicateBar(mainBar.id)
        if (!id) return ""
        editWorking(list => { E.mainOf(list).enabled = false }, "")
        selected = id; selectedNode = ""
        return id
    }
    function setBarVisible(id, value) { return editWorking(list => { barIn(list, id).enabled = !!value }) }
    function setBarLocked(id, value) { return editWorking(list => { barIn(list, id).locked = !!value }) }
    function moveBar(id, delta) {
        return editWorking(list => {
            const i = list.findIndex(b => b.id === id), j = i + delta
            if (i < 0 || j < 0 || j >= list.length) return
            const [b] = list.splice(i, 1); list.splice(j, 0, b)
        })
    }
    // Cambia una propiedad (ruta "style.fill", "props.text", "width"…) de la
    // barra, de un nodo o de una capa de la barra seleccionada.
    function setPath(id, path, value, mergeKey) {
        if (!bar) return false
        const barId = bar.id
        return editWorking(list => {
            const b = barIn(list, barId)
            const target = E.find(b, id)
            if (!target) throw new Error("El elemento ya no existe")
            if (!(path === "locked" || (target === b && path === "enabled"))) unlocked(b, id)
            E.setPath(target, path, value)
        }, mergeKey === undefined ? barId + "/" + id + "/" + path : mergeKey)
    }
    function editBar(id, changes, mergeKey) {
        return editWorking(list => { const b = barIn(list, id); unlocked(b); Object.assign(b, changes) }, mergeKey)
    }
    // Sustituye una barra entera (edición directa en el escritorio); se valida completa.
    function replaceBar(id, next, mergeKey) {
        return editWorking(list => {
            const i = list.findIndex(b => b.id === id)
            if (i < 0) throw new Error("La barra ya no existe")
            if (list[i].locked && !E.same(list[i], next)) throw new Error("Desbloquea la barra para editarla")
            list[i] = E.copy(next)
        }, mergeKey)
    }
    // Cambia la misma propiedad en varios elementos a la vez.
    // Cambio desde una barra que no es la elegida en el editor (p. ej. reordenar el dock en uso).
    function setPathIn(barId, id, path, value) {
        return editWorking(list => {
            const b = barIn(list, barId)
            const target = E.find(b, id)
            if (!target) throw new Error("El elemento ya no existe")
            unlocked(b, id)
            E.setPath(target, path, value)
        }, "")
    }
    function setPathMany(ids, path, value, mergeKey) {
        if (!bar) return false
        const barId = bar.id
        return editWorking(list => {
            const b = barIn(list, barId)
            for (const id of ids) { const t = E.find(b, id); if (!t) continue; unlocked(b, id); E.setPath(t, path, value) }
        }, mergeKey === undefined ? barId + "/many/" + path : mergeKey)
    }

    // Compatibilidad con la API v1 (crear/duplicar y editar una barra de un perfil).
    function create(duplicate) { return duplicate && bar ? duplicateBar(bar.id) : createBar("empty") }
    function edit(profile, id, changes) {
        if (profile === document.working.profile) return editBar(id, changes, "")
        return change(doc => { const b = barIn(doc.layouts.find(p => p.id === profile).bars, id); Object.assign(b, changes) })
    }

    // ------------------------------------------------------------ contenido
    // Añade un nodo dentro de parentId (la barra, un contenedor o un grupo).
    function addNode(parentId, n) {
        if (!bar) return ""
        const barId = bar.id
        const ok = editWorking(list => {
            const b = barIn(list, barId)
            const parent = E.find(b, parentId)
            if (!parent || !Array.isArray(parent.children)) throw new Error("Elige una barra, un contenedor o un grupo")
            unlocked(b, parentId)
            parent.children.push(n)
        })
        if (ok) selectedNode = n.id
        return ok ? n.id : ""
    }
    function addContainer() { return bar ? addNode(bar.id, E.container(bar.children.some(c => c.slot === "start") ? "end" : "start")) : "" }
    // Destino natural de un módulo o elemento: el nodo seleccionado si admite
    // contenido; si no, su contenedor; si no, el primero de la barra.
    function insertionParent() {
        if (!bar) return ""
        // Dentro de un módulo de composición libre: junto al módulo, en su contenedor.
        const n = node && node.type === "layer" && E.elementWidget(bar, node.id) ? E.elementWidget(bar, node.id) : node
        if (n && (n.type === "container" || n.type === "group")) return n.id
        if (n) { const p = E.parentOf(bar, n.id); if (p && p.type !== "bar") return p.id }
        return bar.children.length ? bar.children[0].id : ""
    }
    function addModule(kind, props) {
        let parent = insertionParent()
        if (!parent) { const c = addContainer(); parent = c }
        const n = E.moduleNode(kind, props || undefined)
        if (kind === "rory" && n.props.part) n.name = E.roryPartNames[n.props.part] || n.name
        return parent ? addNode(parent, n) : ""
    }
    function addVisual(kind) {
        let parent = insertionParent()
        if (!parent) { const c = addContainer(); parent = c }
        return parent ? addNode(parent, E.visual(kind)) : ""
    }
    function removeNode(id) {
        if (!bar) return false
        const barId = bar.id
        const ok = editWorking(list => {
            const b = barIn(list, barId)
            const t = E.find(b, id)
            if (!t) throw new Error("El elemento ya no existe")
            if (t.type === "layer" && (t.kind === "background" || t.kind === "content")) throw new Error("El fondo y el contenido no se eliminan: ocúltalos con el ojo")
            unlocked(b, id)
            if (t.type === "cut") { const o = E.cutOwner(b, id); o.appearance.cuts = o.appearance.cuts.filter(c => c.id !== id); return }
            if (t.type === "layer") { const l = E.layerList(b, id); l.splice(l.findIndex(x => x.id === id), 1); return }
            const p = E.parentOf(b, id)
            p.children = p.children.filter(c => c.id !== id)
        })
        if (ok) select(barId, selection.filter(x => x !== id))
        return ok
    }
    function removeSelection() {
        if (!bar || !selection.length) return false
        const barId = bar.id, ids = selection.filter(id => id !== barId)
        const ok = editWorking(list => {
            const b = barIn(list, barId)
            for (const id of ids) {
                const t = E.find(b, id)
                if (!t || (t.type === "layer" && (t.kind === "background" || t.kind === "content"))) continue
                unlocked(b, id)
                if (t.type === "cut") { const o = E.cutOwner(b, id); o.appearance.cuts = o.appearance.cuts.filter(c => c.id !== id) }
                else if (t.type === "layer") { const l = E.layerList(b, id); l.splice(l.findIndex(x => x.id === id), 1) }
                else { const p = E.parentOf(b, id); if (p) p.children = p.children.filter(c => c.id !== id) }
            }
        })
        if (ok) select(barId, [])
        return ok
    }
    function duplicateNode(id) {
        if (!bar) return ""
        const barId = bar.id
        let created = ""
        const ok = editWorking(list => {
            const b = barIn(list, barId)
            const t = E.find(b, id)
            if (!t) throw new Error("El elemento ya no existe")
            if (t.type === "layer" && (t.kind === "background" || t.kind === "content")) throw new Error("El fondo y el contenido son únicos")
            if (t.type === "cut") {
                const o = E.cutOwner(b, id); unlocked(b, o === b ? b.id : o.id)
                const c = E.reidentify(t); c.name = t.name + " (copia)"; c.x += 8; c.y += 8
                o.appearance.cuts.splice(o.appearance.cuts.findIndex(x => x.id === id) + 1, 0, c); created = c.id; return
            }
            if (t.type === "layer") {
                const l = E.layerList(b, id)
                unlocked(b, E.elementWidget(b, id) ? id : b.id)
                const c = E.reidentify(t); c.name = t.name + " (copia)"; c.x += 8; c.y += 8
                l.splice(l.findIndex(x => x.id === id) + 1, 0, c); created = c.id; return
            }
            const p = E.parentOf(b, id)
            if (!p) throw new Error("El elemento ya no existe")
            unlocked(b, p.id === b.id ? b.id : p.id)
            const i = p.children.findIndex(c => c.id === id)
            const c = E.reidentify(p.children[i]); c.name = p.children[i].name + " (copia)"
            p.children.splice(i + 1, 0, c); created = c.id
        })
        if (ok) select(barId, [created])
        return ok ? created : ""
    }
    // Subir/bajar: en capas, +1 = más arriba (delante).
    function moveNode(id, delta) {
        if (!bar) return false
        const barId = bar.id
        return editWorking(list => {
            const b = barIn(list, barId)
            const t = E.find(b, id)
            if (!t) throw new Error("El elemento ya no existe")
            const arr = t.type === "layer" ? E.layerList(b, id) : t.type === "cut" ? E.cutOwner(b, id).appearance.cuts : (E.parentOf(b, id) || {}).children
            if (!arr) throw new Error("El elemento ya no existe")
            unlocked(b, t.type === "layer" && !E.elementWidget(b, id) ? b.id : id)
            const i = arr.findIndex(c => c.id === id), j = i + delta
            if (j < 0 || j >= arr.length) return
            const [n] = arr.splice(i, 1); arr.splice(j, 0, n)
        })
    }
    // Agrupa elementos hermanos (mismo contenedor) en un grupo nuevo, en su lugar.
    function groupNodes(ids) {
        if (!bar || ids.length < 1) return ""
        const barId = bar.id
        let created = ""
        const ok = editWorking(list => {
            const b = barIn(list, barId)
            const p = E.parentOf(b, ids[0])
            if (!p || p.type !== "container") throw new Error("Solo se agrupan elementos de un mismo contenedor")
            if (ids.some(id => E.parentOf(b, id) !== p)) throw new Error("Solo se agrupan elementos de un mismo contenedor")
            unlocked(b, p.id)
            if (ids.some(id => { const n = E.find(b, id); return n.type === "group" })) throw new Error("Un grupo no puede contener otro grupo")
            const first = p.children.findIndex(c => ids.indexOf(c.id) >= 0)
            const members = p.children.filter(c => ids.indexOf(c.id) >= 0)
            const g = E.group(members)
            p.children = p.children.filter(c => ids.indexOf(c.id) < 0)
            p.children.splice(first, 0, g)
            created = g.id
        })
        if (ok) selectedNode = created
        return ok ? created : ""
    }
    function ungroup(id) {
        if (!bar) return false
        const barId = bar.id
        const ok = editWorking(list => {
            const b = barIn(list, barId)
            const g = E.find(b, id)
            if (!g || g.type !== "group") throw new Error("Elige un grupo")
            const p = E.parentOf(b, id)
            unlocked(b, id)
            const i = p.children.findIndex(c => c.id === id)
            p.children.splice(i, 1, ...g.children)
        })
        if (ok) selectedNode = ""
        return ok
    }
    // ------------------------------------------------------------ módulos de composición libre (fase 3)
    // Añade un módulo (de una plantilla incluida, de una propia o un objeto ya hecho)
    // en el contenedor elegido o en parentId.
    function addWidget(source, parentId) {
        let w
        try {
            if (typeof source === "string") {
                const own = moduleTemplates.find(t => t.id === source)
                w = own ? M.reidentify(own.widget) : M.make(source)
                if (own) w.template = own.id
            } else w = M.reidentify(source)
        } catch (e) { error = String(e.message || e); return "" }
        let parent = parentId || insertionParent()
        if (!parent) parent = addContainer()
        return parent ? addNode(parent, w) : ""
    }
    // Módulo que contiene la selección (o el seleccionado).
    readonly property var widget: {
        if (!bar || !node) return null
        if (node.type === "widget") return node
        return E.elementWidget(bar, node.id)
    }
    // Nuevo elemento dentro del módulo (o del grupo interno elegido), encima del elegido.
    function addElement(kind, extra) {
        if (!bar || !widget) return ""
        const barId = bar.id, wid = widget.id
        const e = M.element(kind, extra)
        const ok = editWorking(list => {
            const b = barIn(list, barId)
            const w = E.find(b, wid)
            unlocked(b, wid)
            const anchor = selectedNode ? E.find(b, selectedNode) : null
            let target = w.elements, i = w.elements.length
            if (anchor && anchor.type === "layer" && E.elementWidget(b, anchor.id)) {
                if (anchor.kind === "group") { target = anchor.children; i = target.length }
                else { target = E.layerList(b, anchor.id); i = target.findIndex(x => x.id === anchor.id) + 1 }
            }
            if (w.layout === "manual" && (!extra || extra.x === undefined)) { e.x = Math.max(0, Math.round((w.width - e.width) / 2)); e.y = Math.max(0, Math.round((w.height - e.height) / 2)) }
            target.splice(i, 0, e)
        })
        if (ok) select(barId, [e.id])
        return ok ? e.id : ""
    }
    // Agrupa elementos hermanos de un módulo.
    function groupElements(ids) {
        if (!bar || !ids.length) return ""
        const barId = bar.id
        let created = ""
        const ok = editWorking(list => {
            const b = barIn(list, barId)
            const lists = ids.map(id => E.layerList(b, id))
            if (!lists[0] || lists.some(l => l !== lists[0]) || !E.elementWidget(b, ids[0])) throw new Error("Solo se agrupan elementos de una misma lista del módulo")
            unlocked(b, ids[0])
            const arr = lists[0]
            const members = arr.filter(e => ids.indexOf(e.id) >= 0)
            const x0 = Math.min.apply(null, members.map(e => e.x)), y0 = Math.min.apply(null, members.map(e => e.y))
            const x1 = Math.max.apply(null, members.map(e => e.x + e.width)), y1 = Math.max.apply(null, members.map(e => e.y + e.height))
            const g = M.element("group", {name: "Grupo", x: x0, y: y0, width: Math.max(1, x1 - x0), height: Math.max(1, y1 - y0)})
            g.children = members.map(e => Object.assign(e, {x: e.x - x0, y: e.y - y0}))
            const first = arr.findIndex(e => ids.indexOf(e.id) >= 0)
            for (let i = arr.length - 1; i >= 0; i--) if (ids.indexOf(arr[i].id) >= 0) arr.splice(i, 1)
            arr.splice(first, 0, g)
            created = g.id
        })
        if (ok) select(barId, [created])
        return ok ? created : ""
    }
    function ungroupElement(id) {
        if (!bar) return false
        const barId = bar.id
        const g = E.find(bar, id)
        const first = g && g.children && g.children.length ? g.children.map(c => c.id) : []
        const ok = editWorking(list => {
            const b = barIn(list, barId)
            const g = E.find(b, id)
            if (!g || g.kind !== "group" || !E.elementWidget(b, id)) throw new Error("Elige un grupo del módulo")
            unlocked(b, id)
            const arr = E.layerList(b, id)
            const i = arr.findIndex(e => e.id === id)
            arr.splice(i, 1, ...g.children.map(e => Object.assign(e, {x: e.x + g.x, y: e.y + g.y})))
        })
        if (ok && first.length) select(barId, first)
        return ok
    }
    // Cambia la distribución conservando lo que se ve (manual ↔ fila/columna).
    function setWidgetLayout(id, layout) {
        if (!bar) return false
        const barId = bar.id
        const view = surfaces.map(s => s.nodeItems[id]).find(x => x) ?? null
        return editWorking(list => {
            const b = barIn(list, barId)
            const w = E.find(b, id)
            unlocked(b, id)
            if (layout === "manual" && w.layout !== "manual") {
                w.width = Math.max(1, Math.round(view ? view.width : w.width || 64)); w.height = Math.max(1, Math.round(view ? view.height : w.height || 28))
                let x = w.padding
                for (const e of w.elements) { if (w.layout === "row") { e.x += x; e.y += Math.round((w.height - e.height) / 2); x += e.width + w.spacing } else { e.x += Math.round((w.width - e.width) / 2); e.y += x; x += e.height + w.spacing } }
            } else if (layout !== "manual" && w.layout === "manual") {
                for (const e of w.elements) { e.x = 0; e.y = 0 }
                w.width = 0; w.height = 0
            }
            w.layout = layout
        })
    }

    // ------------------------------------------------------------ menús personalizados (fase 5)
    property string menuInfo: ""
    function createMenu(name, template) {
        const label = Profiles.uniqueName({profiles: menus}, String(name || "Menú " + (menus.length + 1)).trim() || "Menú")
        let m
        try { m = template ? E.reidentify(template) : E.menuDoc(label); m.name = label; m.enabled = true; delete m.output; E.normalizeBar(m) }
        catch (e) { error = String(e.message || e); return "" }
        if (editWorking(list => list.push(m))) { selected = m.id; selectedNode = ""; return m.id }
        return ""
    }
    function duplicateMenu(id) { return duplicateBar(id) }
    function setMenuPath(path, value, mergeKey) { return bar && bar.menu ? setPath(bar.id, "menu." + path, value, mergeKey) : false }
    // Páginas del menú seleccionado.
    function addMenuPage(name) {
        if (!bar || !bar.menu) return ""
        let id = ""
        const ok = editWorking(list => {
            const m = barIn(list, bar.id); unlocked(m)
            if (m.menu.pages.length >= Menu.limits.pages) throw new Error("Un menú tiene como máximo " + Menu.limits.pages + " páginas")
            let n = m.menu.pages.length + 1
            while (m.menu.pages.some(p => p.id === "p" + n)) n++
            id = "p" + n
            m.menu.pages.push({id: id, name: String(name || "Página " + n).trim().slice(0, 60) || "Página " + n})
        }, "")
        return ok ? id : ""
    }
    function renameMenuPage(id, name) { return bar && bar.menu ? editWorking(list => { const m = barIn(list, bar.id); const p = m.menu.pages.find(x => x.id === id); if (p) p.name = String(name).trim().slice(0, 60) || p.name }, "") : false }
    function removeMenuPage(id) {
        if (!bar || !bar.menu) return false
        return editWorking(list => {
            const m = barIn(list, bar.id); unlocked(m)
            if (m.menu.pages.length <= 1) throw new Error("El menú necesita al menos una página")
            m.menu.pages = m.menu.pages.filter(p => p.id !== id)
            if (m.menu.start === id) m.menu.start = m.menu.pages[0].id
            // Lo que estaba solo en esa página pasa a verse en todas (nunca se borra).
            E.walk(m, n => { if (n.page === id) n.page = "" })
        }, "")
    }
    function moveMenuPage(id, delta) {
        if (!bar || !bar.menu) return false
        return editWorking(list => {
            const m = barIn(list, bar.id), i = m.menu.pages.findIndex(p => p.id === id), j = i + delta
            if (i < 0 || j < 0 || j >= m.menu.pages.length) return
            const [p] = m.menu.pages.splice(i, 1); m.menu.pages.splice(j, 0, p)
        }, "")
    }
    // Qué menú abre un módulo: el original (acción menu:red…), uno personalizado, ninguno.
    // Copia independiente = duplicar el menú y apuntar a la copia.
    function menuCopyFor(nodeId, slot) {
        if (!bar) return ""
        const n = E.find(bar, nodeId)
        const a = n && n.actions ? n.actions[slot] : null
        if (!a || (a.do !== "menu:open" && a.do !== "menu:toggle") || !docOf(a.arg)) return ""
        const barId = bar.id, src = docOf(a.arg)
        const copy = E.reidentify(src)
        copy.name = Profiles.uniqueName({profiles: menus}, src.name + " (copia de " + bar.name + ")")
        const ok = editWorking(list => {
            list.push(copy)
            const t = E.find(barIn(list, barId), nodeId)
            t.actions[slot] = {do: a.do, arg: copy.id}
        }, "")
        return ok ? copy.id : ""
    }
    // Página que se edita en el escritorio y menú abierto para editarlo.
    property string menuEditPage: ""
    readonly property string menuEditKey: target === "menus" && dragging && !!studio && studio.page === "taskbars" && bar && bar.menu ? bar.id : ""
    onMenuEditKeyChanged: syncMenuEdit()
    function syncMenuEdit() {
        for (const i of menuManager.instances.slice()) if (i.edit && i.id !== menuEditKey) menuManager.close(i.id)
        if (!menuEditKey) return
        const open = menuManager.instance(menuEditKey)
        if (open && !open.closing) {
            if (!open.edit) menuManager.update(menuEditKey, {edit: true})
        } else menuManager.open(menuEditKey, {origin: "editor", edit: true, sim: false})
    }
    // Abrir un menú desde el editor («Probar» o «Editar en el escritorio»).
    function previewMenu(id, simulate) {
        const m = docOf(id)
        if (!m || !m.menu) return false
        menuManager.closeAll(true)
        menuManager.open(id, {origin: "editor", sim: !!simulate, edit: !simulate && dragging})
        return true
    }
    // ---- biblioteca de menús (plantillas de menús, controles, tarjetas y secciones)
    // Aparte del catálogo: borrar una plantilla nunca quita sus copias en uso.
    Settings { id: menuLibrary; location: store.storagePath; category: "BarMenuLibrary"; property string data: "" }
    property var menuTemplates: []
    readonly property var menuTemplateKinds: ["menu", "section", "card", "control"]
    function menuTemplateData(kind, data) {
        if (kind === "menu") { const m = E.copy(data); if (!m.menu) throw new Error("No es un menú"); E.normalizeBar(m); return m }
        if (kind === "section") { const c = E.copy(data); if (c.type !== "container" && c.type !== "group") throw new Error("No es una sección"); E.normalizeBar(Object.assign(E.menuDoc("x"), {children: c.type === "container" ? [c] : [E.container("start", {children: [c]})]})); return c }
        return E.normalizeWidget(E.copy(data))
    }
    function loadMenuLibrary() {
        try {
            const o = JSON.parse(menuLibrary.data || "{}"), out = []
            for (const t of (o.templates || []).slice(0, 200)) {
                try {
                    if (!t || typeof t.id !== "string" || menuTemplateKinds.indexOf(t.kind) < 0) continue
                    out.push({id: t.id, kind: t.kind, name: String(t.name || "Plantilla").slice(0, 80), category: Menu.categoryIds.indexOf(t.category) >= 0 ? t.category : "other",
                        description: String(t.description || "").slice(0, 200), demo: !!t.demo, data: menuTemplateData(t.kind, t.data), created: Number(t.created) || 0})
                } catch (e) {}
            }
            menuTemplates = out
        } catch (e) { menuTemplates = [] }
    }
    function saveMenuLibrary(next) { menuTemplates = next; menuLibrary.data = JSON.stringify({version: 1, templates: next}); menuLibrary.sync() }
    function addMenuTemplate(kind, name, data, category, description, demo) {
        try {
            if (menuTemplates.length >= 200) throw new Error("Hay demasiadas plantillas de menús (máximo 200)")
            const clean = menuTemplateData(kind, kind === "menu" ? E.reidentify(data) : kind === "section" ? E.reidentify(data) : M.reidentify(data))
            const id = "mt-" + Date.now().toString(36) + Math.random().toString(36).slice(2, 6)
            const label = Profiles.uniqueName({profiles: menuTemplates}, String(name || "Plantilla").trim().slice(0, 80) || "Plantilla")
            saveMenuLibrary(menuTemplates.concat([{id: id, kind: kind, name: label, category: category || (kind === "menu" && data.menu.category) || "other", description: String(description || "").slice(0, 200), demo: !!demo, data: clean, created: Date.now()}]))
            return id
        } catch (e) { error = String(e.message || e); return "" }
    }
    function saveMenuAsTemplate(id) { const m = docOf(id); return m && m.menu ? addMenuTemplate("menu", m.name, m, m.menu.category || "other", m.menu.description) : "" }
    function saveSectionTemplate(nodeId) {
        if (!bar) return ""
        const n = E.find(bar, nodeId)
        if (!n) return ""
        return addMenuTemplate(n.type === "widget" ? (n.elements.some(e => e.kind === "control") ? "control" : "card") : "section", n.name, n, "other", "")
    }
    function renameMenuTemplate(id, name) { const clean = String(name || "").trim().slice(0, 80); if (!clean) return false; saveMenuLibrary(menuTemplates.map(t => t.id === id ? Object.assign({}, t, {name: clean}) : t)); return true }
    function duplicateMenuTemplate(id) { const t = menuTemplates.find(x => x.id === id); return t ? addMenuTemplate(t.kind, t.name + " (copia)", t.data, t.category, t.description) : "" }
    function removeMenuTemplate(id) { saveMenuLibrary(menuTemplates.filter(t => t.id !== id)) }
    // Usar una plantilla: menú → menú nuevo (copia independiente); sección/tarjeta/control → dentro del menú elegido.
    function useMenuTemplate(id) {
        const t = menuTemplates.find(x => x.id === id)
        if (!t) return ""
        if (t.kind === "menu") return createMenu(t.name, t.data)
        if (!bar) { error = "Elige primero un menú o una barra"; return "" }
        if (t.kind === "section") {
            const c = E.reidentify(t.data)
            if (c.type === "container") return editWorking(list => { const b = barIn(list, bar.id); unlocked(b); b.children.push(c) }) ? c.id : ""
            const parent = insertionParent()
            return parent ? addNode(parent, c) : ""
        }
        return addWidget(t.data)
    }
    function exportMenuTemplate(id, path, done) {
        const t = menuTemplates.find(x => x.id === id)
        const m = t ? t.data : docOf(id)
        if (!m) { error = "La plantilla ya no existe"; if (done) done(false); return }
        const text = JSON.stringify({format: "rory-bar-menu", version: E.VERSION, kind: t ? t.kind : "menu", name: t ? t.name : m.name, category: t ? t.category : (m.menu ? m.menu.category : ""), description: t ? t.description : "", data: m}, null, 1)
        menuInfo = "Exportando…"
        library.exportBundle(text, path, r => {
            menuInfo = r.ok ? "Exportado con " + r.resources + (r.resources === 1 ? " recurso." : " recursos.") : ""
            if (!r.ok) error = r.error
            if (done) done(r.ok)
        })
    }
    // Importa un .rorymenu (con recursos): siempre una plantilla nueva; nunca se abre ni ejecuta nada.
    function importMenuTemplate(path, done) {
        menuInfo = "Importando…"
        library.unpack(path, r => {
            let id = ""
            try {
                if (!r.ok) throw new Error(r.error)
                const o = r.profile
                if (!o || o.format !== "rory-bar-menu" || o.version !== E.VERSION || menuTemplateKinds.indexOf(o.kind) < 0) throw new Error("No es un menú de Rory Bar Studio")
                if (o.kind === "menu") { const tmp = [E.copy(o.data)]; E.normalizeBars(tmp, true); E.sanitizeImported(tmp) }
                id = addMenuTemplate(o.kind, o.name, o.data, o.category, o.description)
                if (!id) throw new Error(error)
                menuInfo = "Plantilla importada" + (r.resources.length ? " con " + r.resources.length + (r.resources.length === 1 ? " recurso" : " recursos") : "") + (r.rejected.length ? "; se rechazaron " + r.rejected.length + " recursos no válidos" : "") + "."
            } catch (e) { error = String(e.message || e); menuInfo = "" }
            if (done) done(id)
        })
    }
    // Las 12 demostraciones van a la biblioteca como plantillas (no crean menús ni se activan).
    function installMenuDemos() {
        let n = 0
        try {
            for (const d of MenuDemos.demos()) {
                if (menuTemplates.some(t => t.demo && t.name === d.name)) continue
                if (addMenuTemplate("menu", d.name, d.menu, d.menu.menu.category, d.menu.menu.description, true)) n++
            }
        } catch (e) { error = String(e.message || e) }
        menuInfo = n ? n + " menús de demostración añadidos a la biblioteca. Úsalos con «Crear a partir de la plantilla»." : "Las demostraciones ya estaban en la biblioteca."
        return n
    }

    // ---- biblioteca de módulos propios (plantillas reutilizables)
    // Fase 4: plantillas de animaciones y de comportamientos (copias independientes).
    Settings { id: fxLibrary; location: store.storagePath; category: "BarFxLibrary"; property string data: "" }
    property var fxTemplates: []
    function fxTemplateData(kind, data) {
        if (kind === "anim") { const a = F.copy(data); F.checkAnim(a, new Set()); return a }
        const fx = F.copy(data)
        delete fx.visibility; delete fx.zones; delete fx.rules; delete fx.fps; delete fx.anchorX; delete fx.anchorY
        return F.normalizeFx(fx, false)
    }
    function loadFxLibrary() {
        try {
            const o = JSON.parse(fxLibrary.data || "{}"), out = []
            for (const t of (o.templates || []).slice(0, 100)) {
                try {
                    if (!t || typeof t.id !== "string" || (t.kind !== "anim" && t.kind !== "behavior")) continue
                    out.push({id: t.id, kind: t.kind, name: String(t.name || "Plantilla").slice(0, 80), data: fxTemplateData(t.kind, t.data), created: Number(t.created) || 0})
                } catch (e) {}
            }
            fxTemplates = out
        } catch (e) { fxTemplates = [] }
    }
    function saveFxLibrary(next) {
        fxTemplates = next
        fxLibrary.data = JSON.stringify({version: 1, templates: next})
        fxLibrary.sync()
    }
    function saveFxTemplate(kind, name, data) {
        try {
            if (fxTemplates.length >= 100) { error = "Hay demasiadas plantillas (máximo 100)"; return "" }
            const id = "fxt-" + Date.now().toString(36) + Math.random().toString(36).slice(2, 6)
            const label = Profiles.uniqueName({profiles: fxTemplates}, String(name || "Plantilla").trim().slice(0, 80) || "Plantilla")
            saveFxLibrary(fxTemplates.concat([{id: id, kind: kind, name: label, data: fxTemplateData(kind, data), created: Date.now()}]))
            return id
        } catch (e) { error = String(e.message || e); return "" }
    }
    function removeFxTemplate(id) { saveFxLibrary(fxTemplates.filter(t => t.id !== id)) }
    // Sustituye estados, transiciones, animaciones, audio y ampliación; conserva
    // la visibilidad, zonas y reglas si el destino es la barra.
    function applyFxTemplate(targetId, templateId) {
        const t = fxTemplates.find(x => x.id === templateId)
        if (!t || t.kind !== "behavior" || !bar) return false
        const target = E.find(bar, targetId)
        if (!target) return false
        const isBar = target === bar
        const next = Object.assign(F.copy(t.data), isBar && bar.fx ? {visibility: bar.fx.visibility, zones: bar.fx.zones, rules: bar.fx.rules, fps: bar.fx.fps, anchorX: bar.fx.anchorX, anchorY: bar.fx.anchorY} : {})
        if (isBar && !bar.fx) Object.assign(next, (({visibility, zones, rules, fps, anchorX, anchorY}) => ({visibility, zones, rules, fps, anchorX, anchorY}))(F.fxDefaults(true)))
        return setPath(targetId, "fx", next, "")
    }
    function removeFx(targetId) {
        if (!bar) return false
        const barId = bar.id
        return editWorking(list => {
            const b = barIn(list, barId), t = E.find(b, targetId)
            if (!t) throw new Error("El elemento ya no existe")
            unlocked(b, targetId)
            delete t.fx
        }, "")
    }

    // Guardadas aparte del catálogo de barras: borrar una plantilla nunca quita
    // los módulos que ya están en las barras (cada uno es una copia independiente).
    Settings { id: moduleLibrary; location: store.storagePath; category: "BarModuleLibrary"; property string data: "" }
    property var moduleTemplates: []
    property string moduleInfo: ""
    function loadModuleLibrary() {
        try {
            const o = JSON.parse(moduleLibrary.data || "{}")
            const out = []
            for (const t of o.templates || []) {
                try {
                    if (!t || typeof t.id !== "string" || typeof t.name !== "string") continue
                    out.push({id: t.id, name: String(t.name).slice(0, 80), description: String(t.description || "").slice(0, 200), widget: E.normalizeWidget(t.widget), created: Number(t.created) || 0})
                } catch (e) {}
            }
            moduleTemplates = out
        } catch (e) { moduleTemplates = [] }
    }
    function saveModuleLibrary(next) {
        moduleTemplates = next
        moduleLibrary.data = JSON.stringify({version: 1, templates: next})
        moduleLibrary.sync()
    }
    function saveTemplate(widgetId, name, description) {
        if (!bar) return ""
        const w = E.find(bar, widgetId)
        if (!w || w.type !== "widget") { error = "Elige un módulo para guardarlo como plantilla"; return "" }
        const copyW = M.reidentify(w)
        try { E.normalizeWidget(copyW) } catch (e) { error = String(e.message || e); return "" }
        const id = E.newId("plantilla")
        const label = Profiles.uniqueName({profiles: moduleTemplates}, String(name || w.name).trim() || "Mi módulo")
        saveModuleLibrary(moduleTemplates.concat([{id: id, name: label, description: String(description || "").slice(0, 200), widget: copyW, created: Date.now()}]))
        moduleInfo = "Plantilla «" + label + "» guardada en Mis módulos."
        return id
    }
    function renameTemplate(id, name) {
        const clean = String(name || "").trim().slice(0, 80)
        if (!clean) return false
        saveModuleLibrary(moduleTemplates.map(t => t.id === id ? Object.assign({}, t, {name: clean}) : t))
        return true
    }
    function duplicateTemplate(id) {
        const t = moduleTemplates.find(x => x.id === id)
        if (!t) return ""
        const nid = E.newId("plantilla")
        saveModuleLibrary(moduleTemplates.concat([{id: nid, name: Profiles.uniqueName({profiles: moduleTemplates}, t.name + " (copia)"), description: t.description, widget: M.reidentify(t.widget), created: Date.now()}]))
        return nid
    }
    // Solo la plantilla: las barras que usan módulos creados con ella no cambian.
    function removeTemplate(id) { saveModuleLibrary(moduleTemplates.filter(t => t.id !== id)) }
    function exportTemplate(id, path, done) {
        const t = moduleTemplates.find(x => x.id === id)
        const w = t ? t.widget : (bar ? E.find(bar, id) : null)
        if (!w) { error = "El módulo ya no existe"; if (done) done(false); return }
        const text = JSON.stringify({format: "rory-bar-module", version: E.VERSION, name: t ? t.name : w.name, description: t ? t.description : "", widget: w}, null, 1)
        moduleInfo = "Exportando…"
        library.exportBundle(text, path, r => {
            moduleInfo = r.ok ? "Módulo exportado con " + r.resources + (r.resources === 1 ? " recurso." : " recursos.") : ""
            if (!r.ok) error = r.error
            if (done) done(r.ok)
        })
    }
    // Importa un .rorymodule (con recursos) como plantilla propia nueva.
    function importTemplate(path, done) {
        moduleInfo = "Importando…"
        library.unpack(path, r => {
            let id = ""
            try {
                if (!r.ok) throw new Error(r.error)
                const o = r.profile
                if (!o || o.format !== "rory-bar-module" || [3, 4].indexOf(o.version) < 0) throw new Error("No es un módulo de Rory Bar Studio")
                const w = E.normalizeWidget(M.reidentify(o.widget))
                id = E.newId("plantilla")
                const label = Profiles.uniqueName({profiles: moduleTemplates}, String(o.name || w.name).trim().slice(0, 80) || "Módulo importado")
                saveModuleLibrary(moduleTemplates.concat([{id: id, name: label, description: String(o.description || "").slice(0, 200), widget: w, created: Date.now()}]))
                moduleInfo = "Módulo «" + label + "» importado" + (r.resources.length ? " con " + r.resources.length + (r.resources.length === 1 ? " recurso" : " recursos") : "") + "."
                error = ""
            } catch (e) { error = String(e.message || e); moduleInfo = "" }
            if (done) done(id)
        })
    }

    // ------------------------------------------------------------ capas
    // Nueva capa encima de la capa seleccionada (o arriba del todo), centrada en la barra.
    function addLayer(kind, extra) {
        if (!bar) return ""
        const barId = bar.id
        const l = E.layer(kind, extra)
        if (!extra || extra.x === undefined) { l.x = Math.round((bar.width - l.width) / 2); l.y = Math.round((bar.height - l.height) / 2) }
        const ok = editWorking(list => {
            const b = barIn(list, barId); unlocked(b)
            const anchor = selectedNode ? E.find(b, selectedNode) : null
            const target = anchor && anchor.type === "layer" ? E.layerList(b, anchor.id) : b.layers
            const i = anchor && anchor.type === "layer" ? target.findIndex(x => x.id === anchor.id) + 1 : target.length
            target.splice(i, 0, l)
        })
        if (ok) select(barId, [l.id])
        return ok ? l.id : ""
    }
    function addShape(shapeKind) {
        const a = G.appearanceDefaults()
        a.fill.type = "solid"; a.fill.color = "#e94978"
        a.shape = G.shapeDefaults(shapeKind)
        if (shapeKind === "path") a.shape.points = [{x: .5, y: 0, ix: 0, iy: 0, ox: 0, oy: 0}, {x: 1, y: .8, ix: 0, iy: 0, ox: 0, oy: 0}, {x: 0, y: .8, ix: 0, iy: 0, ox: 0, oy: 0}]
        if (shapeKind === "line") { a.fill.type = "none"; a.stroke.enabled = true; a.stroke.width = 2; a.stroke.color = "#ff9bbf"; a.stroke.align = "center" }
        const size = shapeKind === "line" ? {width: 80, height: 12} : shapeKind === "capsule" ? {width: 96, height: 32} : {width: 48, height: 48}
        return addLayer("shape", Object.assign({name: G.shapeNames[shapeKind] || "Forma", appearance: a}, size))
    }
    // Arrastrar en el panel de capas: mover una capa a otra lista (la barra o un grupo) en un índice.
    function moveLayer(id, groupId, index) {
        if (!bar) return false
        const barId = bar.id
        return editWorking(list => {
            const b = barIn(list, barId); unlocked(b)
            const t = E.find(b, id)
            if (!t || t.type !== "layer") throw new Error("La capa ya no existe")
            const target = groupId ? E.find(b, groupId) : null
            if (groupId && (!target || target.kind !== "group")) throw new Error("Grupo inválido")
            if (groupId && (t.kind === "background" || t.kind === "content")) throw new Error("El fondo y el contenido van en la lista principal")
            if (target && (target.id === id || (t.kind === "group" && E.layerMatrix({layers: t.children}, target.id)))) throw new Error("Un grupo no puede ir dentro de sí mismo")
            const from = E.layerList(b, id)
            const i = from.findIndex(x => x.id === id)
            from.splice(i, 1)
            const dest = target ? target.children : b.layers
            dest.splice(Math.max(0, Math.min(dest.length, index - (from === dest && index > i ? 1 : 0))), 0, t)
        })
    }
    // Agrupar capas hermanas (misma lista) en un grupo con su caja común.
    function groupLayers(ids) {
        if (!bar || ids.length < 1) return ""
        const barId = bar.id
        let created = ""
        const ok = editWorking(list => {
            const b = barIn(list, barId); unlocked(b)
            const from = E.layerList(b, ids[0])
            if (!from || ids.some(id => E.layerList(b, id) !== from)) throw new Error("Solo se agrupan capas de una misma lista")
            const members = from.filter(l => ids.indexOf(l.id) >= 0)
            if (members.some(l => l.kind === "background" || l.kind === "content")) throw new Error("El fondo y el contenido no se agrupan")
            const boxes = members.map(l => G.boxBounds(l))
            const x0 = Math.min(...boxes.map(r => r.x)), y0 = Math.min(...boxes.map(r => r.y))
            const x1 = Math.max(...boxes.map(r => r.x + r.width)), y1 = Math.max(...boxes.map(r => r.y + r.height))
            const g = E.layer("group", {x: Math.floor(x0), y: Math.floor(y0), width: Math.max(1, Math.ceil(x1 - x0)), height: Math.max(1, Math.ceil(y1 - y0))})
            for (const m of members) { m.x -= g.x; m.y -= g.y }
            g.children = members
            const first = from.findIndex(l => ids.indexOf(l.id) >= 0)
            for (const m of members) from.splice(from.indexOf(m), 1)
            from.splice(first, 0, g)
            created = g.id
        })
        if (ok) select(barId, [created])
        return ok ? created : ""
    }
    // Desagrupar: las capas vuelven a la lista con su transformación aplicada.
    function ungroupLayer(id) {
        if (!bar) return false
        const barId = bar.id
        let out = []
        const ok = editWorking(list => {
            const b = barIn(list, barId); unlocked(b)
            const g = E.find(b, id)
            if (!g || g.kind !== "group") throw new Error("Elige un grupo de capas")
            const from = E.layerList(b, id)
            const gm = G.boxMatrix(g)
            const plain = Math.abs(g.rotation) < .01 && g.scaleX === 1 && g.scaleY === 1 && !g.flipX && !g.flipY
            for (const c of g.children) {
                if (plain) { c.x += g.x; c.y += g.y }
                else {
                    const center = G.apply(G.multiply(gm, G.boxMatrix(c)), c.originX * c.width, c.originY * c.height)
                    c.rotation = ((c.rotation + g.rotation + 540) % 360) - 180
                    c.scaleX *= g.scaleX; c.scaleY *= g.scaleY
                    if (g.flipX) c.flipX = !c.flipX
                    if (g.flipY) c.flipY = !c.flipY
                    c.x = Math.round(center[0] - c.originX * c.width); c.y = Math.round(center[1] - c.originY * c.height)
                }
                c.opacity = Math.round(c.opacity * g.opacity * 1000) / 1000
            }
            out = g.children.map(c => c.id)
            from.splice(from.indexOf(g), 1, ...g.children)
        })
        if (ok) select(barId, out)
        return ok
    }

    // ------------------------------------------------------------ recortes y puntos
    function addCut(ownerId, preset) {
        if (!bar) return ""
        const barId = bar.id
        let created = ""
        const ok = editWorking(list => {
            const b = barIn(list, barId)
            const o = ownerId ? E.find(b, ownerId) : b
            if (!o || !o.appearance) throw new Error("Elige la barra, un contenedor o una capa")
            unlocked(b, o === b ? b.id : o.id)
            const w = o === b ? b.width : o.width || (o.type === "container" ? 120 : 48), h = o === b ? b.height : o.height || 40
            const c = G.cut(preset, w, h)
            o.appearance.cuts.push(c)
            created = c.id
        })
        if (ok) select(barId, [created])
        return ok ? created : ""
    }
    function editShape(id, mutator) {
        if (!bar) return false
        const barId = bar.id
        return editWorking(list => {
            const b = barIn(list, barId)
            const t = E.find(b, id || b.id)
            if (!t) throw new Error("El elemento ya no existe")
            unlocked(b, t === b ? b.id : t.id)
            mutator(t.type === "cut" ? t.shape : t.appearance.shape, t)
        })
    }
    function addPoint(id) {
        let index = -1
        const ok = editShape(id, s => {
            if (s.kind !== "path") throw new Error("Convierte la forma en forma libre para editar sus puntos")
            const i = pointIndex >= 0 && pointIndex < s.points.length ? pointIndex : s.points.length - 1
            const a = s.points[i], c = s.points[(i + 1) % s.points.length]
            s.points.splice(i + 1, 0, {x: (a.x + c.x) / 2, y: (a.y + c.y) / 2, ix: 0, iy: 0, ox: 0, oy: 0})
            index = i + 1
        })
        if (ok) pointIndex = index
        return ok
    }
    function removePoint(id) {
        const ok = editShape(id, s => {
            if (s.kind !== "path" || s.points.length <= 3) throw new Error("Una forma libre necesita al menos 3 puntos")
            s.points.splice(pointIndex >= 0 ? pointIndex : s.points.length - 1, 1)
        })
        if (ok) pointIndex = -1
        return ok
    }
    // Segmento recto ↔ curva en el punto elegido (tiradores simétricos).
    function togglePointCurve(id) {
        return editShape(id, s => {
            const p = s.points[pointIndex]
            if (!p) throw new Error("Elige un punto en el escritorio")
            if (p.ix || p.iy || p.ox || p.oy) { p.ix = p.iy = p.ox = p.oy = 0; return }
            const n = s.points.length, a = s.points[(pointIndex + n - 1) % n], c = s.points[(pointIndex + 1) % n]
            p.ox = (c.x - a.x) / 4; p.oy = (c.y - a.y) / 4; p.ix = -p.ox; p.iy = -p.oy
        })
    }
    // Convertir cualquier forma en forma libre editable (puntos del contorno, sin curvas).
    function toPath(id) {
        return editShape(id, (s, t) => {
            const w = t.width || (t === bar ? bar.width : 100), h = t.height || (t === bar ? bar.height : 40)
            const polys = G.flatten(G.shapePath(s, w, h))
            if (!polys.length) throw new Error("Esta forma no tiene contorno cerrado")
            let pts = polys[0]
            if (pts.length > 64) { const k = Math.ceil(pts.length / 64); pts = pts.filter((p, i) => i % k === 0) }
            const keep = pts.filter((p, i) => i === 0 || Math.hypot(p[0] - pts[i - 1][0], p[1] - pts[i - 1][1]) > .5)
            const last = keep[keep.length - 1]
            if (keep.length > 3 && Math.hypot(last[0] - keep[0][0], last[1] - keep[0][1]) < .5) keep.pop()
            Object.assign(s, G.shapeDefaults("path"), {points: keep.map(p => ({x: Math.round(p[0] / w * 10000) / 10000, y: Math.round(p[1] / h * 10000) / 10000, ix: 0, iy: 0, ox: 0, oy: 0}))})
        })
    }
    // Forma desde un SVG (trazados vectoriales; el SVG se valida y limpia antes).
    function setSvgShape(id, result) {
        return editShape(id, s => { Object.assign(s, G.shapeDefaults("svg"), {svg: result.svg, viewBox: result.viewBox}) })
    }

    // ------------------------------------------------------------ estilos: copiar y pegar
    // Reiniciar una animación desde el Studio (la capa la escucha).
    signal restartAnimation(string layerId)
    property var styleClipboard: null
    function copyStyle(id) {
        const t = bar ? E.find(bar, id || bar.id) : null
        if (!t || !t.appearance) return false
        styleClipboard = {fill: E.copy(t.appearance.fill), stroke: E.copy(t.appearance.stroke), effects: E.copy(t.appearance.effects), opacity: t.appearance.opacity}
        return true
    }
    function pasteStyle(ids) {
        if (!bar || !styleClipboard) return false
        const barId = bar.id, clip = styleClipboard
        return editWorking(list => {
            const b = barIn(list, barId)
            for (const id of ids.length ? ids : [b.id]) {
                const t = E.find(b, id)
                if (!t || !t.appearance) continue
                unlocked(b, t === b ? b.id : id)
                Object.assign(t.appearance, E.copy(clip))
            }
        })
    }

    // ------------------------------------------------------------ alinear y distribuir (capas)
    function alignSelection(mode) {
        if (!bar) return false
        const barId = bar.id, ids = selection.filter(id => { const t = E.find(bar, id); return t && t.type === "layer" && t.kind !== "background" && t.kind !== "content" })
        if (!ids.length) { error = "Elige una o más capas"; return false }
        return editWorking(list => {
            const b = barIn(list, barId)
            const items = ids.map(id => { const t = E.find(b, id); unlocked(b); return {t: t, bb: G.boxBounds(t)} })
            const ref = items.length === 1 ? {x: 0, y: 0, width: b.width, height: b.height} : G.boundsOf(items.map(i => [[i.bb.x, i.bb.y], [i.bb.x + i.bb.width, i.bb.y + i.bb.height]]))
            if (mode === "hspread" || mode === "vspread") {
                const h = mode === "hspread", sorted = items.slice().sort((p, q) => h ? p.bb.x - q.bb.x : p.bb.y - q.bb.y)
                const total = sorted.reduce((a, i) => a + (h ? i.bb.width : i.bb.height), 0)
                const gap = ((h ? ref.width : ref.height) - total) / Math.max(1, sorted.length - 1)
                let at = h ? ref.x : ref.y
                for (const i of sorted) { if (h) i.t.x += Math.round(at - i.bb.x); else i.t.y += Math.round(at - i.bb.y); at += (h ? i.bb.width : i.bb.height) + gap }
                return
            }
            for (const i of items) {
                const bb = i.bb
                if (mode === "left") i.t.x += Math.round(ref.x - bb.x)
                if (mode === "hcenter") i.t.x += Math.round(ref.x + ref.width / 2 - bb.x - bb.width / 2)
                if (mode === "right") i.t.x += Math.round(ref.x + ref.width - bb.x - bb.width)
                if (mode === "top") i.t.y += Math.round(ref.y - bb.y)
                if (mode === "vcenter") i.t.y += Math.round(ref.y + ref.height / 2 - bb.y - bb.height / 2)
                if (mode === "bottom") i.t.y += Math.round(ref.y + ref.height - bb.y - bb.height)
            }
        })
    }

    // ------------------------------------------------------------ desenfoque real (Hyprland)
    // Una sola regla de capa para «rory-bar-blur-*», con ignore_alpha: Hyprland solo
    // desenfoca detrás de lo que la barra dibuja. Se añade en tiempo de ejecución
    // (no se escribe en la configuración); si Hyprland se recarga, se vuelve a añadir.
    property bool blurRuleReady: false
    property string blurError: ""
    readonly property bool anyBlur: allBars.some(b => b.enabled && b.backdrop && b.backdrop.blur)   // fase 6: menús incluidos
    onAnyBlurChanged: ensureBlurRule()
    function ensureBlurRule() {
        if (!anyBlur || blurRule.running) return
        // La referencia se guarda en una global para que la regla no se pierda.
        blurRule.command = ["hyprctl", "eval", "_G.roryBarBlur = _G.roryBarBlur or hl.layer_rule({ name = \"rory-bar-blur\", match = { namespace = \"^rory-bar-blur-\" }, blur = true, ignore_alpha = 0.04 })"]
        blurRule.running = true
    }
    Process {
        id: blurRule
        stdout: StdioCollector { onStreamFinished: { store.blurRuleReady = /ok/i.test(text) || text.trim() === ""; store.blurError = store.blurRuleReady ? "" : text.trim().slice(0, 200) } }
    }

    // ------------------------------------------------------------ perfiles
    function profileName(id) { const p = document.layouts.find(x => x.id === id); return p ? p.name : "" }
    // Vincular un perfil al fondo activo (como el reloj y el visualizador).
    function loadProfile(id) {
        if (!document.layouts.some(p => p.id === id)) return false
        return associations.setTaskbarProfile(wallpaperSettings.activeWallpaper, id)
    }
    function useGlobal() { return loadProfile("global") }
    // Compatibilidad con el editor anterior: guarda la composición como perfil.
    function saveProfile(name, topLevel) {
        const id = profileManager.createProfile(name)
        return !!id
    }
    readonly property QtObject profileManager: QtObject {
        id: manager
        readonly property bool ready: store.ready
        readonly property var catalog: ({profiles: store.document.layouts, order: store.document.layouts.map(p => p.id)})
        readonly property int count: store.document.layouts.length
        readonly property string activeId: store.layout ? store.layout.id : ""
        readonly property var activeProfile: store.layout ?? null
        readonly property var orderedProfiles: store.document.layouts
        readonly property bool dirty: store.dirty
        property string error: ""
        property var pendingChange: null
        property string pendingSave: ""
        property string pendingDelete: ""
        readonly property QtObject controller: QtObject {
            function endTransaction() { finishPendingInputs() }
            function finishPendingInputs() { if (store.studio && store.studio.roryCrimsonInputs) store.studio.roryCrimsonInputs.finish() }
        }
        function fail(e) { error = String(e.message || e); return false }
        function profileName(id) { return store.profileName(id) || "Perfil no disponible" }
        // Guardar como nuevo: la composición en pantalla pasa a ser un perfil y se usa en este fondo.
        function createProfile(name) {
            controller.finishPendingInputs()
            const id = E.newId("perfil")
            const label = Profiles.uniqueName({profiles: store.document.layouts}, String(name || "Perfil de barras").trim() || "Perfil de barras")
            if (!store.change(doc => { doc.layouts.push({id: id, name: label, bars: E.copy(doc.working.bars)}); doc.working.profile = id }))
                return fail(store.error) && ""
            store.loadProfile(id)
            error = ""
            return id
        }
        function renameProfile(id, name) {
            try {
                const clean = Profiles.validName({profiles: store.document.layouts}, name, id)
                if (!store.change(doc => { doc.layouts.find(p => p.id === id).name = clean })) return fail(store.error)
                error = ""; return true
            } catch (e) { return fail(e) }
        }
        function duplicateProfile(id) {
            const src = store.document.layouts.find(p => p.id === id)
            if (!src) return ""
            const copyId = E.newId("perfil")
            const label = Profiles.uniqueName({profiles: store.document.layouts}, src.name + " (copia)")
            const bars = id === activeId ? store.document.working.bars : src.bars
            return store.change(doc => doc.layouts.push({id: copyId, name: label, bars: E.copy(bars)})) ? copyId : ""
        }
        function activateProfile(id) { return id === activeId || requestLoad(id, "manual", "") }
        function requestLoad(id, source, unused) {
            controller.finishPendingInputs()
            if (!store.document.layouts.some(p => p.id === id)) return false
            if (store.dirty) { pendingChange = {id: id, source: source}; return false }
            return load(id)
        }
        // Cargar = usar ese perfil en el fondo activo (y mostrarlo ya).
        function load(id) {
            if (id === activeId) {   // revertir
                store.editWorking(list => { list.splice(0, list.length, ...E.copy(store.layout.bars)) })
                return true
            }
            if (store.change(doc => { doc.working = {profile: id, bars: E.copy(doc.layouts.find(p => p.id === id).bars)} })) {
                store.undoStack = []; store.redoStack = []; store.selected = ""; store.selectedNode = ""
                store.loadProfile(id)
                return true
            }
            return fail(store.error)
        }
        function resolvePending(choice) {
            const request = pendingChange
            if (!request) return
            if (choice === "save") saveProfile(activeId, true)
            pendingChange = null
            if (choice !== "cancel") {
                if (choice === "discard" && request.id !== activeId)
                    store.change(doc => { doc.working.bars = E.copy(doc.layouts.find(p => p.id === doc.working.profile).bars) })
                load(request.id)
            }
        }
        function saveProfile(id, confirmed) {
            controller.finishPendingInputs()
            if (id !== activeId && !confirmed) { pendingSave = id; return false }
            if (!store.document.layouts.some(p => p.id === id)) return fail("El perfil ya no existe")
            if (!store.change(doc => { doc.layouts.find(p => p.id === id).bars = E.copy(doc.working.bars) })) return fail(store.error)
            pendingSave = ""; error = ""; return true
        }
        function confirmSave(confirmed) { const id = pendingSave; pendingSave = ""; if (confirmed) saveProfile(id, true) }
        function deleteBlockReason(id) {
            if (id === "global") return "«" + store.profileName("global") + "» es el perfil predeterminado de los fondos sin vínculo; no se puede eliminar."
            return store.document.layouts.some(p => p.id === id) ? "" : "El perfil no está disponible"
        }
        function canDeleteProfile(id) { return deleteBlockReason(id) === "" }
        function requestDelete(id) { controller.finishPendingInputs(); if (canDeleteProfile(id)) pendingDelete = id }
        // Eliminar un perfil no cambia lo que hay en pantalla; los fondos que lo
        // usaban vuelven al predeterminado (StudioAssociations ya lo resuelve).
        function confirmDelete(confirmed) {
            const id = pendingDelete; pendingDelete = ""
            if (!confirmed || !canDeleteProfile(id)) return
            store.change(doc => {
                doc.layouts = doc.layouts.filter(p => p.id !== id)
                if (doc.working.profile === id) doc.working.profile = "global"
            })
            if (pendingChange && pendingChange.id === id) pendingChange = null
        }
        function exportText(id) {
            const p = store.document.layouts.find(x => x.id === id)
            return E.exportProfile(p ? p.name : "Composición actual", store.portableBars(id === activeId || !p ? store.document.working.bars : p.bars))
        }
        // ---- exportación portátil (.rorybar): perfil + recursos que usa, en un archivo.
        // Las imágenes con ruta antigua (fase 1) se copian antes a la biblioteca
        // (el original no se toca) y el perfil exportado solo lleva identificadores.
        property string transferInfo: ""
        property int lastSanitized: 0
        function sanitizedNote() { return "Por seguridad se quitaron " + lastSanitized + " elementos no permitidos (órdenes de terminal de módulos clásicos o rutas a archivos locales fuera de la biblioteca)." }
        function exportFile(id, path, done) {
            controller.finishPendingInputs()
            const p = store.document.layouts.find(x => x.id === id)
            const bars = store.portableBars(id === activeId || !p ? store.document.working.bars : p.bars)
            const legacy = []
            E.walkAllRefs(bars, ref => { if (ref.startsWith("/") && legacy.indexOf(ref) < 0) legacy.push(ref) })
            transferInfo = "Preparando la exportación…"
            store.library.importFiles(legacy, (ok, map) => {
                E.walkAllRefs(bars, (ref, set) => { if (map[ref]) set(map[ref]); else if (ref.startsWith("/")) set("") })
                const text = E.exportProfile(p ? p.name : "Composición actual", bars)
                store.library.exportBundle(text, path, r => {
                    transferInfo = r.ok ? "Exportado con " + r.resources + (r.resources === 1 ? " recurso" : " recursos") + (r.missing.length ? " (" + r.missing.length + " no estaban en la biblioteca)" : "") + "." : ""
                    error = r.ok ? "" : r.error
                    if (done) done(r.ok)
                })
            })
        }
        // Importa un .rorybar (con recursos) o un .json de perfil (sin recursos). Siempre crea un perfil nuevo.
        function importFile(path, done) {
            controller.finishPendingInputs()
            transferInfo = "Importando…"
            store.library.unpack(path, r => {
                let id = ""
                if (!r.ok) fail(r.error)
                else {
                    id = importText(JSON.stringify(r.profile))
                    if (id) transferInfo = (lastSanitized ? sanitizedNote() + " " : "") + "Perfil importado" + (r.resources.length ? " con " + r.resources.length + (r.resources.length === 1 ? " recurso" : " recursos") : "") + (r.rejected.length ? "; se rechazaron " + r.rejected.length + " recursos no válidos" : "") + "."
                }
                if (!id) transferInfo = ""
                if (done) done(id)
            })
        }
        // Fase 4: demostraciones de comportamientos y animaciones (no se activan).
        function installFxDemos() {
            const made = []
            try {
                for (const d of FxDemos.profiles()) {
                    const id = E.newId("perfil")
                    const label = Profiles.uniqueName({profiles: store.document.layouts}, d.name)
                    if (store.change(doc => doc.layouts.push({id: id, name: label, bars: d.bars}))) made.push(id)
                }
            } catch (e) { fail(e) }
            transferInfo = made.length + " perfiles de comportamientos añadidos. Elígelos en «Cambiar a…»."
            return made
        }
        // Perfiles de demostración: se añaden al catálogo (no se activan).
        function installDemos(done) {
            const dir = Qt.resolvedUrl("assets/bar-studio-demo").toString().replace("file://", "")
            const files = ["bit-sticker.png", "orbe.gif", "rayas.png"]
            transferInfo = "Instalando demostraciones…"
            store.library.importFiles(files.map(f => dir + "/" + f), (ok, map) => {
                const res = {}
                for (const f of files) res[f] = map[dir + "/" + f] || ""
                for (const sha of ok) store.library.setFolder(sha, "Demostración")
                const made = []
                try {
                    for (const d of Demos.profiles(res)) {
                        const id = E.newId("perfil")
                        const label = Profiles.uniqueName({profiles: store.document.layouts}, d.name)
                        if (store.change(doc => doc.layouts.push({id: id, name: label, bars: d.bars}))) made.push(id)
                    }
                } catch (e) { fail(e) }
                transferInfo = made.length + " perfiles de demostración añadidos. Elígelos en «Cambiar a…»." + (ok.length < files.length ? " Las imágenes de muestra no se distribuyen: elige las tuyas en sus capas." : "")
                if (done) done(made)
            })
        }
        // Fase 6: diseños preestablecidos. Instalar = copia independiente en el
        // catálogo (identificadores nuevos). No se activa, no cambia el fondo ni
        // las asociaciones, ni favoritos ni servicios: se elige en «Cambiar a…».
        readonly property var designCatalog: Designs.catalog()
        function designCopies(designId) { return store.document.layouts.filter(p => p.from === designId) }
        function installDesign(designId, done) {
            controller.finishPendingInputs()
            const meta = Designs.catalog().find(d => d.id === designId)
            if (!meta) { fail("Ese diseño no existe"); if (done) done(""); return }
            const finish = res => {
                let id = ""
                try {
                    const d = Designs.design(designId, res)
                    const bars = E.reidentifyProfile(d.bars)
                    id = E.newId("perfil")
                    const label = Profiles.uniqueName({profiles: store.document.layouts}, d.name)
                    if (!store.change(doc => doc.layouts.push({id: id, name: label, bars: bars, from: designId}))) { fail(store.error); id = "" }
                    else { error = ""; transferInfo = "«" + label + "» instalado como perfil nuevo. No se activó: elígelo en «Cambiar a…» o con «Editar»." + (meta.resources && Object.keys(res).some(k => !res[k]) ? " Las imágenes de muestra no se distribuyen: elige las tuyas en sus capas." : "") }
                } catch (e) { fail(e); id = "" }
                if (done) done(id)
            }
            if (!meta.resources) { finish({}); return }
            // Recursos propios (incluidos con Rory Bar Studio): a la biblioteca, sin duplicar.
            const dir = Qt.resolvedUrl("assets/bar-studio-demo").toString().replace("file://", "")
            const files = Designs.resourceFiles
            transferInfo = "Preparando los recursos de «" + meta.name + "»…"
            store.library.importFiles(Object.keys(files).map(k => dir + "/" + files[k]), (ok, map) => {
                const res = {}
                for (const k in files) res[k] = map[dir + "/" + files[k]] || ""
                for (const sha of ok) store.library.setFolder(sha, "Diseños")
                finish(res)
            })
        }
        function importText(text) {
            try {
                const read = E.readProfile(text)
                read.bars = E.reidentifyProfile(read.bars)   // fase 6: copia independiente
                // Barra principal: el archivo lleva sus ajustes para ser portátil. Si coinciden con
                // los vigentes y la dibuja RoryBar original, sigue los ajustes compartidos (como el origen).
                const mi = read.bars.findIndex(b => E.isMain(b)), mb = mi >= 0 ? read.bars[mi] : null
                if (mb && mb.main.renderer === "original" && mb.main.style && store.roryStyle && E.same(mb.main.style, store.roryStyle)) {
                    const plain = E.mainPlaceholder(null)
                    plain.enabled = mb.enabled; plain.locked = mb.locked; plain.name = mb.name
                    read.bars[mi] = plain
                }
                const id = E.newId("perfil")
                const label = Profiles.uniqueName({profiles: store.document.layouts}, read.name)
                if (!store.change(doc => doc.layouts.push({id: id, name: label, bars: read.bars}))) { fail(store.error); return "" }
                lastSanitized = read.sanitized
                if (read.sanitized) transferInfo = sanitizedNote()
                error = ""; return id
            } catch (e) { fail(e); return "" }
        }
    }
}
