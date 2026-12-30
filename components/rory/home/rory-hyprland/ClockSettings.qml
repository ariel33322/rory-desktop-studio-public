pragma ComponentBehavior: Bound
import QtQuick
import QtCore
import "WallpaperIdentity.js" as Wallpaper
import "ClockStudio.js" as Studio

Item {
    id: root
    // The shell supplies a real path before constructing Settings, bypassing versioned QML VFS snapshots.
    required property url storagePath
    visible: false
    width: 0
    height: 0
    property bool editorOpen: false
    property bool pointerEditMode: false
    property var editorScreen: null

    readonly property int widgetWidth: saved.customWidth > 0 ? saved.customWidth : Math.round(timeSize * 5)
    readonly property int widgetHeight: saved.customHeight > 0 ? saved.customHeight : timeSize + 160
    property alias customWidth: saved.customWidth
    property alias customHeight: saved.customHeight
    property alias fontFamily: saved.fontFamily
    property alias fontWeight: saved.fontWeight
    property alias clockRotation: saved.clockRotation
    property alias showSeconds: saved.showSeconds
    property alias showDate: saved.showDate
    property alias elementSpacing: saved.elementSpacing
    property alias horizontalAlignment: saved.horizontalAlignment
    property alias verticalAlignment: saved.verticalAlignment
    property alias backgroundEnabled: saved.backgroundEnabled
    property alias backgroundColor: saved.backgroundColor
    property alias backgroundOpacity: saved.backgroundOpacity
    property alias backgroundRadius: saved.backgroundRadius
    property alias backgroundImage: saved.backgroundImage
    readonly property string backgroundImageUrl: {
        try { return Wallpaper.normalize(backgroundImage) }
        catch (_) { return backgroundImage }
    }
    property alias backgroundX: saved.backgroundX
    property alias backgroundY: saved.backgroundY
    property alias backgroundWidth: saved.backgroundWidth
    property alias backgroundHeight: saved.backgroundHeight
    property alias backgroundScale: saved.backgroundScale
    property alias backgroundRotation: saved.backgroundRotation
    property alias backgroundFit: saved.backgroundFit
    property alias profilesData: saved.profilesData
    property alias elementsData: elements.data
    readonly property var elementsLayout: readElements(elementsData)
    property int selectedElement: 0
    readonly property var elementNames: ["Horas", "Minutos", "Segundos", "Título 1", "Título 2"]
    signal enableFreeLayout()
    function readElements(data) {
        try {
            const value = JSON.parse(data)
            if (!Array.isArray(value) || value.length !== 5) return null
            for (const item of value) {
                if (!item || typeof item.family !== "string"
                    || !/^#(?:[0-9a-f]{6}|[0-9a-f]{8})$/i.test(item.fill)
                    || !/^#(?:[0-9a-f]{6}|[0-9a-f]{8})$/i.test(item.outline)
                    || !Number.isFinite(item.x) || !Number.isFinite(item.y)
                    || !Number.isInteger(item.size) || item.size < 8 || item.size > 300
                    || !Number.isFinite(item.stroke) || item.stroke < 0 || item.stroke > 8)
                    return null
            }
            return value
        } catch (_) { return null }
    }
    Settings {
        id: elements
        location: root.storagePath
        category: "RoryClockElements"
        property string data: ""
    }
    // An empty color retains the original color of each glyph group.
    readonly property var outlineDefaults: ({outlineEnabled:true, outlineColor:"", outlineOpacity:1, outlineWidth:1})
    property alias outlineEnabled: outline.outlineEnabled
    property alias outlineColor: outline.outlineColor
    property alias outlineOpacity: outline.outlineOpacity
    property alias outlineWidth: outline.outlineWidth
    readonly property var editableKeys: ["studioData", "elementsData", "timeSize", "accent", "textColor", "title", "signature", "widgetOpacity", "leftPercent", "topPercent", "use24Hour", "customWidth", "customHeight", "fontFamily", "fontWeight", "clockRotation", "showSeconds", "showDate", "elementSpacing", "horizontalAlignment", "verticalAlignment", "backgroundEnabled", "backgroundColor", "backgroundOpacity", "backgroundRadius", "backgroundImage", "backgroundX", "backgroundY", "backgroundWidth", "backgroundHeight", "backgroundScale", "backgroundRotation", "backgroundFit", ...Object.keys(outlineDefaults)]
    function snapshot() { const result = {}; for (const key of editableKeys) result[key] = root[key]; result.backgroundImage = backgroundImageUrl; return result }
    function apply(value) { for (const key of editableKeys) root[key] = value[key]; clearStudioHistory() }

    // ---- Rory Clock Studio ------------------------------------------------
    // Without a studio document the clock keeps its original renderer. The
    // editor works on `studioView`: the saved document or, before the first
    // edit, a draft that the clock on the editor screen measured from the
    // current design. The first edit stores that draft, so nothing changes
    // on screen until the user edits something.
    property alias studioData: studioStore.data
    readonly property var studioDoc: Studio.parse(studioData)
    property var studioDraft: null
    readonly property var studioView: studioDoc || studioDraft
    property var selection: []
    readonly property string primaryId: selection.length ? selection[selection.length - 1] : "clock"
    readonly property var primaryElement: studioView && primaryId !== "clock" ? Studio.find(studioView.elements, primaryId) : null
    property var studioPreview: null           // {anim, targets, t} while the keyframe editor previews
    property var studioBoxes: ({})             // element boxes measured on the editor screen
    property var undoStack: []
    property var redoStack: []
    property string lastMergeKey: ""
    property double lastEditTime: 0
    signal studioPlay(string assignmentId)
    signal studioStop()
    function clearStudioHistory() { undoStack = []; redoStack = []; lastMergeKey = "" }
    // mutator(doc) edits a copy; mergeKey groups continuous gestures into one undo step.
    function editStudio(mutator, mergeKey) {
        const base = studioView
        if (!base) return false
        const doc = Studio.copy(base)
        if (mutator(doc) === false) return false
        const next = JSON.stringify(Studio.normalize(doc))
        const previous = studioDoc ? studioData : ""
        if (next === previous) return false
        const now = Date.now()
        // Un gesto sobre el escritorio («gesture-N»: arrastre, escala, giro) es un solo paso.
        if (!(mergeKey && mergeKey === lastMergeKey && (now - lastEditTime < 900 || mergeKey.indexOf("gesture-") === 0)))
            undoStack = undoStack.concat([previous]).slice(-120)
        redoStack = []
        lastMergeKey = mergeKey || ""
        lastEditTime = now
        studioData = next
        return true
    }
    function undoStudio() {
        if (!undoStack.length) return
        redoStack = redoStack.concat([studioData])
        studioData = undoStack[undoStack.length - 1]
        undoStack = undoStack.slice(0, -1)
        lastMergeKey = ""
    }
    function redoStudio() {
        if (!redoStack.length) return
        undoStack = undoStack.concat([studioData])
        studioData = redoStack[redoStack.length - 1]
        redoStack = redoStack.slice(0, -1)
        lastMergeKey = ""
    }
    function setPath(target, path, value) {
        const parts = path.split(".")
        let node = target
        for (let i = 0; i < parts.length - 1; ++i) node = node[parts[i]]
        node[parts[parts.length - 1]] = value
    }
    // Sets `path` on the given elements ("clock" = every element of `kinds`).
    function setElements(ids, path, value, mergeKey, kinds) {
        return editStudio(doc => {
            const all = ids.indexOf("clock") >= 0
            const list = doc.elements.filter(e => all ? (!kinds || kinds[e.kind]) : ids.indexOf(e.id) >= 0)
            if (!list.length) return false
            for (const e of list) setPath(e, path, Studio.copy(value))
        }, mergeKey === undefined ? path + ids.join() : mergeKey)
    }
    function editElement(index, changes) {
        const next = readElements(elementsData)
        if (!next || !next[index]) return
        Object.assign(next[index], changes)
        const data = JSON.stringify(next)
        if (readElements(data)) elementsData = data
    }
    Settings {
        id: studioStore
        location: root.storagePath
        category: "RoryClockStudio"
        property string data: ""
    }

    property alias timeSize: saved.timeSize
    property alias accent: saved.accent
    property alias textColor: saved.textColor
    property alias title: saved.title
    property alias signature: saved.signature
    property alias widgetOpacity: saved.opacity
    property alias leftPercent: saved.leftPercent
    property alias topPercent: saved.topPercent
    property alias use24Hour: saved.use24Hour

    // Qt Settings queues writes for missing keys during load. Keep added
    // keys separate so initialization cannot snapshot the older properties.
    Settings {
        id: outline
        location: root.storagePath
        category: "RoryClock"
        property bool outlineEnabled: true
        property string outlineColor: ""
        property real outlineOpacity: 1
        property real outlineWidth: 1
    }
    Settings {
        id: saved
        location: root.storagePath
        category: "RoryClock"
        property int customWidth: 0
        property int customHeight: 0
        property string fontFamily: "Noto Sans"
        property int fontWeight: 300
        property real clockRotation: 0
        property bool showSeconds: false
        property bool showDate: true
        property real elementSpacing: 9
        property int horizontalAlignment: 1
        property int verticalAlignment: 0
        property bool backgroundEnabled: false
        property string backgroundColor: "#10090f"
        property real backgroundOpacity: 0.7
        property real backgroundRadius: 10
        property string backgroundImage: ""
        property real backgroundX: 0
        property real backgroundY: 0
        property real backgroundWidth: 0
        property real backgroundHeight: 0
        property real backgroundScale: 1
        property real backgroundRotation: 0
        property string backgroundFit: "cover"
        property string profilesData: ""
        property int timeSize: 76
        property string accent: "#ff174d"
        property string textColor: "#f3eef0"
        property string title: "ロウリィ・アルミデル"
        property string signature: "RORY ARMIDEL"
        property real opacity: 0.98
        property real leftPercent: 0.075
        property real topPercent: 0.24
        property bool use24Hour: false
    }
}
