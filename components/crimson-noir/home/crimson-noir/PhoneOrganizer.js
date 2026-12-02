.pragma library
// Organization of the phone: home pages, folders, dock, favorites, hidden apps
// and usage. Pure functions over a plain document, so they are easy to test and
// every change can be persisted as one JSON file.
//
// Document (version 2):
// {version, pages: [[item]], dock: [app], favorites: [id], hidden: [id],
//  usage: {id: {count, last}}, lastPage}
// app    = {appId, appName, iconFile}
// item   = app + {kind: "app", cell}  |  {kind: "folder", cell, id, name, apps: [app]}
//
// Grid size is a display setting: arrange() fits stored items into the current
// columns × rows without losing any; edits store what is on screen.

const version = 2
const maxPages = 12
const maxDock = 6
const maxFolderApps = 48

const defaultHome = [
    {appName: "Firefox", appId: "firefox", iconFile: ""},
    {appName: "Dolphin", appId: "org.kde.dolphin", iconFile: ""},
    {appName: "Steam", appId: "steam", iconFile: ""},
    {appName: "Ghostty", appId: "com.mitchellh.ghostty", iconFile: ""},
    {appName: "Ajustes", appId: "systemsettings", iconFile: ""},
    {appName: "Galería", appId: "org.kde.gwenview", iconFile: ""},
    {appName: "Música", appId: "org.kde.elisa", iconFile: ""},
    {appName: "Calculadora", appId: "org.kde.kcalc", iconFile: ""}
]
const defaultDock = [
    {appId: "firefox", appName: "Firefox", iconFile: ""},
    {appId: "org.kde.dolphin", appName: "Dolphin", iconFile: ""},
    {appId: "com.mitchellh.ghostty", appName: "Ghostty", iconFile: ""},
    {appId: "systemsettings", appName: "Ajustes", iconFile: ""}
]

function copy(value) { return JSON.parse(JSON.stringify(value)) }

function defaults() {
    return {version: version, pages: [defaultHome.map((app, cell) => Object.assign({kind: "app", cell: cell}, cleanApp(app)))],
        dock: defaultDock.map(cleanApp), favorites: [], hidden: [], usage: {}, lastPage: 0}
}

function cleanApp(value) {
    if (!value || typeof value.appId !== "string" || !value.appId) return null
    return {appId: value.appId, appName: typeof value.appName === "string" ? value.appName : value.appId,
        iconFile: typeof value.iconFile === "string" ? value.iconFile : ""}
}

function cleanItem(value) {
    if (!value || !Number.isInteger(value.cell) || value.cell < 0 || value.cell > 400) return null
    if (value.kind === "folder") {
        const apps = Array.isArray(value.apps) ? value.apps.map(cleanApp).filter(Boolean).slice(0, maxFolderApps) : []
        if (apps.length === 0) return null
        if (apps.length === 1) return Object.assign({kind: "app", cell: value.cell}, apps[0])
        return {kind: "folder", cell: value.cell, id: typeof value.id === "string" && value.id ? value.id : newId(),
            name: typeof value.name === "string" ? value.name.slice(0, 40) : "Carpeta", apps: apps}
    }
    const app = cleanApp(value)
    return app ? Object.assign({kind: "app", cell: value.cell}, app) : null
}

let counter = 0
function newId() { counter += 1; return "f" + Date.now().toString(36) + counter }

// Tolerant reader: damaged entries are dropped, never the whole organization.
function normalize(value) {
    const result = defaults()
    if (!value || typeof value !== "object" || Array.isArray(value)) return result
    if (Array.isArray(value.pages)) {
        result.pages = value.pages.slice(0, maxPages).map(page => {
            const cells = new Set()
            return (Array.isArray(page) ? page : []).map(cleanItem).filter(item => {
                if (!item || cells.has(item.cell)) return false
                cells.add(item.cell)
                return true
            })
        })
        if (result.pages.length === 0) result.pages = [[]]
    }
    if (Array.isArray(value.dock)) {
        const ids = new Set()
        result.dock = value.dock.map(cleanApp).filter(app => app && !ids.has(app.appId) && ids.add(app.appId)).slice(0, maxDock)
    }
    for (const key of ["favorites", "hidden"])
        if (Array.isArray(value[key])) result[key] = Array.from(new Set(value[key].filter(id => typeof id === "string" && id)))
    if (value.usage && typeof value.usage === "object" && !Array.isArray(value.usage)) {
        for (const id of Object.keys(value.usage)) {
            const entry = value.usage[id]
            if (entry && Number.isFinite(entry.count) && Number.isFinite(entry.last))
                result.usage[id] = {count: Math.max(0, Math.round(entry.count)), last: entry.last}
        }
    }
    if (Number.isInteger(value.lastPage) && value.lastPage >= 0) result.lastPage = value.lastPage
    return result
}

// Original format: [{appName, appId, iconFile, cell}] on a single 4 × 3 page.
function migrate(oldValue) {
    const result = defaults()
    if (!Array.isArray(oldValue)) return result
    const cells = new Set(), ids = new Set()
    const valid = oldValue.filter(app => {
        if (!app || typeof app.appName !== "string" || typeof app.appId !== "string" || !app.appId
            || typeof app.iconFile !== "string" || !Number.isInteger(app.cell) || app.cell < 0 || app.cell >= 12
            || cells.has(app.cell) || ids.has(app.appId)) return false
        cells.add(app.cell); ids.add(app.appId)
        return true
    })
    // Same rule as the original reader: a damaged file keeps the default home.
    if (valid.length !== oldValue.length) return result
    result.pages = [valid.map(app => ({kind: "app", cell: app.cell, appId: app.appId, appName: app.appName, iconFile: app.iconFile}))]
    return result
}

// Fits every stored item into pages of `capacity` cells. Items keep their cell
// when it exists; the rest flow into free cells, then onto extra pages.
function arrange(doc, capacity) {
    const cap = Math.max(1, capacity)
    const pages = []
    const overflow = []
    for (const page of doc.pages) {
        const placed = new Array(cap).fill(null)
        const late = []
        for (const item of page.slice().sort((a, b) => a.cell - b.cell)) {
            if (item.cell < cap && !placed[item.cell]) placed[item.cell] = copy(item)
            else late.push(copy(item))
        }
        for (const item of late) {
            const free = placed.indexOf(null)
            if (free >= 0) { item.cell = free; placed[free] = item }
            else overflow.push(item)
        }
        pages.push(placed)
    }
    while (overflow.length) {
        let target = pages.find(page => page.includes(null))
        if (!target) { target = new Array(cap).fill(null); pages.push(target) }
        const free = target.indexOf(null)
        const item = overflow.shift()
        item.cell = free
        target[free] = item
    }
    if (pages.length === 0) pages.push(new Array(cap).fill(null))
    return pages
}

// Back to the stored form, without trailing empty pages (at least one page).
function store(doc, arranged) {
    const next = copy(doc)
    next.pages = arranged.map(page => page.map((item, cell) => item ? Object.assign(item, {cell: cell}) : null).filter(Boolean))
    while (next.pages.length > 1 && next.pages[next.pages.length - 1].length === 0) next.pages.pop()
    next.pages = next.pages.slice(0, maxPages)
    return next
}

// Display list for one Repeater: every item with its page and cell.
function flatten(arranged) {
    const result = []
    arranged.forEach((page, pageIndex) => page.forEach((item, cell) => {
        if (item) result.push(Object.assign({}, item, {page: pageIndex, cell: cell,
            key: item.kind === "folder" ? item.id : item.appId}))
    }))
    return result
}

function homeIds(doc) {
    const ids = new Set()
    for (const page of doc.pages) for (const item of page) {
        if (item.kind === "folder") for (const app of item.apps) ids.add(app.appId)
        else ids.add(item.appId)
    }
    return ids
}
function onHome(doc, appId) { return homeIds(doc).has(appId) }

// Adds an app to the first free cell from `fromPage`; a new page if all are full.
function addApp(doc, capacity, app, fromPage) {
    const clean = cleanApp(app)
    if (!clean || onHome(doc, clean.appId)) return {doc: doc, page: -1, added: false}
    const pages = arrange(doc, capacity)
    const start = Math.max(0, Math.min(pages.length - 1, fromPage || 0))
    for (let offset = 0; offset < pages.length; ++offset) {
        const index = (start + offset) % pages.length
        const free = pages[index].indexOf(null)
        if (free >= 0) {
            pages[index][free] = Object.assign({kind: "app", cell: free}, clean)
            return {doc: store(doc, pages), page: index, added: true}
        }
    }
    if (pages.length >= maxPages) return {doc: doc, page: -1, added: false}
    const page = new Array(Math.max(1, capacity)).fill(null)
    page[0] = Object.assign({kind: "app", cell: 0}, clean)
    pages.push(page)
    return {doc: store(doc, pages), page: pages.length - 1, added: true}
}

function ensurePage(pages, index, capacity) {
    while (pages.length <= index && pages.length < maxPages) pages.push(new Array(Math.max(1, capacity)).fill(null))
    return index < pages.length
}

// Moves the item at (fromPage, fromCell) to (toPage, toCell); swaps when occupied.
function move(doc, capacity, fromPage, fromCell, toPage, toCell) {
    const pages = arrange(doc, capacity)
    const item = pages[fromPage] ? pages[fromPage][fromCell] : null
    if (!item || toCell < 0 || toCell >= capacity || !ensurePage(pages, toPage, capacity)) return doc
    if (fromPage === toPage && fromCell === toCell) return doc
    const other = pages[toPage][toCell]
    pages[toPage][toCell] = item
    pages[fromPage][fromCell] = other
    return store(doc, pages)
}

// Drops (fromPage, fromCell) onto (toPage, toCell): makes or extends a folder.
function merge(doc, capacity, fromPage, fromCell, toPage, toCell, name) {
    const pages = arrange(doc, capacity)
    const source = pages[fromPage] ? pages[fromPage][fromCell] : null
    const target = pages[toPage] ? pages[toPage][toCell] : null
    if (!source || !target || source === target) return doc
    const incoming = source.kind === "folder" ? source.apps : [cleanApp(source)]
    if (target.kind === "folder") {
        const ids = new Set(target.apps.map(app => app.appId))
        target.apps = target.apps.concat(incoming.filter(app => !ids.has(app.appId))).slice(0, maxFolderApps)
    } else {
        const apps = [cleanApp(target)].concat(incoming.filter(app => app.appId !== target.appId))
        pages[toPage][toCell] = {kind: "folder", cell: toCell, id: newId(), name: name || "Carpeta", apps: apps}
    }
    pages[fromPage][fromCell] = null
    return store(doc, pages)
}

function removeAt(doc, capacity, page, cell) {
    const pages = arrange(doc, capacity)
    if (!pages[page] || !pages[page][cell]) return doc
    pages[page][cell] = null
    return store(doc, pages)
}

function removeApp(doc, appId) {
    const next = copy(doc)
    next.pages = next.pages.map(page => page.map(item => {
        if (item.kind !== "folder") return item.appId === appId ? null : item
        const apps = item.apps.filter(app => app.appId !== appId)
        if (apps.length === 0) return null
        if (apps.length === 1) return Object.assign({kind: "app", cell: item.cell}, apps[0])
        return Object.assign({}, item, {apps: apps})
    }).filter(Boolean))
    while (next.pages.length > 1 && next.pages[next.pages.length - 1].length === 0) next.pages.pop()
    return next
}

function findFolder(doc, capacity, folderId) {
    const pages = arrange(doc, capacity)
    for (let p = 0; p < pages.length; ++p)
        for (let c = 0; c < pages[p].length; ++c)
            if (pages[p][c] && pages[p][c].kind === "folder" && pages[p][c].id === folderId)
                return {pages: pages, page: p, cell: c, folder: pages[p][c]}
    return null
}

function renameFolder(doc, capacity, folderId, name) {
    const found = findFolder(doc, capacity, folderId)
    if (!found) return doc
    found.folder.name = String(name || "").trim().slice(0, 40) || "Carpeta"
    return store(doc, found.pages)
}

// Takes one app out of a folder onto a free cell (same page first).
function takeOut(doc, capacity, folderId, appId) {
    const found = findFolder(doc, capacity, folderId)
    if (!found) return doc
    const app = found.folder.apps.find(entry => entry.appId === appId)
    if (!app) return doc
    found.folder.apps = found.folder.apps.filter(entry => entry.appId !== appId)
    if (found.folder.apps.length === 1)
        found.pages[found.page][found.cell] = Object.assign({kind: "app", cell: found.cell}, found.folder.apps[0])
    let next = store(doc, found.pages)
    const pages = arrange(next, capacity)
    const order = [found.page].concat(pages.map((_, i) => i).filter(i => i !== found.page))
    for (const index of order) {
        const free = pages[index].indexOf(null)
        if (free >= 0) { pages[index][free] = Object.assign({kind: "app", cell: free}, app); return store(next, pages) }
    }
    if (pages.length < maxPages) {
        const page = new Array(Math.max(1, capacity)).fill(null)
        page[0] = Object.assign({kind: "app", cell: 0}, app)
        pages.push(page)
    }
    return store(next, pages)
}

// Undoes a folder: its apps take the folder's cell and the next free cells.
function dissolve(doc, capacity, folderId) {
    const found = findFolder(doc, capacity, folderId)
    if (!found) return doc
    const apps = found.folder.apps.slice()
    const pages = found.pages
    pages[found.page][found.cell] = Object.assign({kind: "app", cell: found.cell}, apps.shift())
    for (const app of apps) {
        let placed = false
        for (let p = found.page; p < pages.length && !placed; ++p) {
            const free = pages[p].indexOf(null)
            if (free >= 0) { pages[p][free] = Object.assign({kind: "app", cell: free}, app); placed = true }
        }
        if (!placed && pages.length < maxPages) {
            const page = new Array(Math.max(1, capacity)).fill(null)
            page[0] = Object.assign({kind: "app", cell: 0}, app)
            pages.push(page)
        }
    }
    return store(doc, pages)
}

// Dock.
function inDock(doc, appId) { return doc.dock.some(app => app.appId === appId) }
function pin(doc, app, limit) {
    const clean = cleanApp(app)
    const cap = Math.max(0, Math.min(maxDock, limit === undefined ? maxDock : limit))
    if (!clean || inDock(doc, clean.appId) || doc.dock.length >= cap) return null
    const next = copy(doc)
    next.dock.push(clean)
    return next
}
function unpin(doc, appId) {
    const next = copy(doc)
    next.dock = next.dock.filter(app => app.appId !== appId)
    return next
}
function moveDock(doc, appId, offset) {
    const next = copy(doc)
    const from = next.dock.findIndex(app => app.appId === appId)
    const to = from + offset
    if (from < 0 || to < 0 || to >= next.dock.length) return doc
    next.dock.splice(to, 0, next.dock.splice(from, 1)[0])
    return next
}

function toggleIn(doc, key, appId) {
    const next = copy(doc)
    next[key] = next[key].includes(appId) ? next[key].filter(id => id !== appId) : next[key].concat([appId])
    return next
}

function recordLaunch(doc, appId, now) {
    const next = copy(doc)
    const entry = next.usage[appId] || {count: 0, last: 0}
    next.usage[appId] = {count: entry.count + 1, last: now}
    // Keep the file small: only the 80 most recent apps are remembered.
    const ids = Object.keys(next.usage)
    if (ids.length > 80) {
        ids.sort((a, b) => next.usage[b].last - next.usage[a].last)
        for (const id of ids.slice(80)) delete next.usage[id]
    }
    return next
}

function recent(doc, limit) {
    return Object.keys(doc.usage).sort((a, b) => doc.usage[b].last - doc.usage[a].last).slice(0, limit)
}

// Search helpers. Accents and case are ignored.
function fold(text) {
    let value = String(text || "").toLocaleLowerCase()
    try { value = value.normalize("NFD").replace(/[̀-ͯ]/g, "") } catch (_) {}
    return value
}
// 0 = no match. Higher is better: name prefix > word prefix > name > other fields.
function score(query, name, extra) {
    if (!query) return 1
    const n = fold(name)
    if (n.startsWith(query)) return 100 - Math.min(40, n.length - query.length)
    if (n.split(/[\s\-_.]+/).some(word => word.startsWith(query))) return 50
    if (n.includes(query)) return 30
    if (extra && fold(extra).includes(query)) return 10
    return 0
}
