pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io

// Rory Bar Studio · biblioteca local de recursos gráficos, compartida por todas
// las barras y perfiles. Cada recurso es una copia validada identificada por su
// SHA-256 (sin duplicados); los perfiles guardan ese identificador, no la ruta
// original, así que no dependen de que el archivo siga en su sitio. Nunca se
// borra un archivo original del usuario.
QtObject {
    id: lib
    property var store: null
    readonly property string dir: Quickshell.dataPath("bar-recursos")
    readonly property string helper: Qt.resolvedUrl("scripts/bar-resources.py").toString().replace("file://", "")
    property var items: ({})               // sha → {name, ext, kind, width, height, frames, animated, size, folder, added}
    property bool busy: false
    property string error: ""
    property string info: ""
    readonly property var list: Object.keys(items).map(k => Object.assign({sha: k}, items[k])).sort((a, b) => (a.folder + a.name).localeCompare(b.folder + b.name))
    readonly property var folders: Array.from(new Set(list.map(i => i.folder).filter(f => f !== ""))).sort()

    property FileView indexFile: FileView {
        path: Quickshell.dataPath("bar-recursos.json")
        blockLoading: true
        printErrors: false
        atomicWrites: true
        onLoaded: lib.loadIndex()
    }
    Component.onCompleted: loadIndex()
    function loadIndex() {
        try {
            const o = JSON.parse(indexFile.text() || "{}")
            const out = {}
            for (const k in o.items || {}) if (/^[0-9a-f]{64}$/.test(k) && o.items[k] && /^(png|jpg|gif|webp|svg)$/.test(o.items[k].ext)) out[k] = o.items[k]
            items = out
        } catch (e) { items = {} }
    }
    function saveIndex(next) { items = next; indexFile.setText(JSON.stringify({version: 1, items: next}, null, 1)) }

    // ------------------------------------------------------------ consultas
    function isRef(v) { return typeof v === "string" && /^[0-9a-f]{64}$/.test(v) }
    function url(ref) {
        if (!ref) return ""
        if (isRef(ref)) { const i = items[ref]; return i ? "file://" + dir + "/" + ref + "." + i.ext : "" }
        return ref.startsWith("/") ? "file://" + ref : ""
    }
    function name(ref) { return isRef(ref) ? (items[ref] ? items[ref].name : "Recurso que falta") : ref ? ref.split("/").pop() : "Ninguno" }
    function infoOf(ref) { return isRef(ref) ? items[ref] ?? null : null }
    // Usos de cada recurso en todos los perfiles y en la composición en pantalla.
    function usage() {
        const out = {}
        if (!store) return out
        const add = (bars, where) => { for (const sha of store.engineResources(bars)) (out[sha] = out[sha] || []).push(where) }
        for (const p of store.document.layouts) add(p.bars, p.name)
        add(store.document.working.bars, "en pantalla")
        for (const t of store.moduleTemplates || []) add([{type: "bar", children: [{children: [t.widget]}], layers: []}], "plantilla «" + t.name + "»")
        return out
    }
    function rename(sha, value) {
        const clean = String(value || "").trim().slice(0, 80)
        if (!clean || !items[sha]) return false
        const next = Object.assign({}, items); next[sha] = Object.assign({}, next[sha], {name: clean}); saveIndex(next); return true
    }
    function setFolder(sha, value) {
        if (!items[sha]) return false
        const next = Object.assign({}, items); next[sha] = Object.assign({}, next[sha], {folder: String(value || "").trim().slice(0, 60)}); saveIndex(next); return true
    }

    // ------------------------------------------------------------ procesos (en cola)
    property var queue: []
    function run(args, done) { queue = queue.concat([{args: args, done: done}]); next() }
    function next() {
        if (busy || !queue.length) return
        const job = queue[0]
        queue = queue.slice(1)
        busy = true
        proc.done = job.done
        proc.command = ["python3", helper].concat(job.args)
        proc.running = true
    }
    property Process proc: Process {
        property var done: null
        stdout: StdioCollector {
            onStreamFinished: {
                let r = null
                try { r = JSON.parse(text.trim().split("\n").pop()) } catch (e) { r = {ok: false, error: "Respuesta inválida del ayudante"} }
                const cb = lib.proc.done
                lib.busy = false
                if (cb) cb(r)
                lib.next()
            }
        }
    }

    // Importar archivos (diálogo o arrastrar desde Dolphin). done(items importados).
    function importFiles(paths, done) {
        const clean = paths.map(p => decodeURIComponent(String(p).replace(/^file:\/\//, ""))).filter(p => p.startsWith("/"))
        if (!clean.length) { if (done) done([], {}); return }
        error = ""; info = "Importando " + clean.length + (clean.length === 1 ? " archivo…" : " archivos…")
        run(["import", dir].concat(clean), r => {
            if (!r.ok) { error = r.error; info = ""; if (done) done([], {}); return }
            const next = Object.assign({}, items), ok = [], bad = [], notes = [], map = {}
            for (let k = 0; k < r.items.length; ++k) {
                const i = r.items[k]
                if (!i.ok) { bad.push(i.name + ": " + i.error); continue }
                map[clean[k]] = i.sha
                if (!next[i.sha]) next[i.sha] = {name: i.name, ext: i.ext, kind: i.kind, width: i.width, height: i.height, frames: i.frames, animated: i.animated, size: i.size, folder: "", added: Date.now()}
                ok.push(i.sha)
                if (i.note) notes.push(i.name + ": " + i.note)
                if (i.duplicate) notes.push(i.name + ": ya estaba en la biblioteca (no se duplica)")
            }
            saveIndex(next)
            error = bad.join("\n")
            info = ok.length ? (ok.length === 1 ? "Recurso listo." : ok.length + " recursos listos.") + (notes.length ? "\n" + notes.join("\n") : "") : ""
            if (done) done(ok, map)
        })
    }
    // Borrar la copia de la biblioteca (nunca el original). Quien llama comprueba los usos.
    function remove(sha, done) {
        if (!items[sha]) return
        run(["remove", dir, sha], r => {
            if (r.ok) { const next = Object.assign({}, items); delete next[sha]; saveIndex(next); info = "Recurso eliminado de la biblioteca."; error = "" }
            else error = r.error
            if (done) done(r.ok)
        })
    }
    function svgShape(path, done) {
        run(["svgshape", decodeURIComponent(String(path).replace(/^file:\/\//, ""))], r => { if (!r.ok) error = r.error; done(r) })
    }
    // Exportación portátil: el perfil y los recursos que usa, en un solo archivo.
    function exportBundle(profileText, outPath, done) {
        const tmp = Quickshell.dataPath("bar-exportacion.json")
        tmpFile.path = tmp
        tmpFile.setText(profileText)
        run(["export", dir, tmp, decodeURIComponent(String(outPath).replace(/^file:\/\//, ""))], r => done(r))
    }
    function unpack(path, done) {
        run(["unpack", dir, decodeURIComponent(String(path).replace(/^file:\/\//, ""))], r => {
            if (r.ok) {
                const next = Object.assign({}, items)
                for (const i of r.resources) if (!next[i.sha]) next[i.sha] = {name: i.name, ext: i.ext, kind: i.kind, width: i.width, height: i.height, frames: i.frames, animated: i.animated, size: i.size, folder: "Importados", added: Date.now()}
                saveIndex(next)
            }
            done(r)
        })
    }
    property FileView tmpFile: FileView { blockLoading: true; printErrors: false; atomicWrites: true }
}
