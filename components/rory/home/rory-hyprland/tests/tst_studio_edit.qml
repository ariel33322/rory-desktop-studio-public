import QtQuick
import Quickshell
import "edit"

// Sistema común de edición (EditBus) sin interfaz: preferencias y su saneado,
// geometría común de Studio, registro de adaptadores, enrutado de la selección
// entre componentes (cambia de editor solo si hace falta), categorías, alinear y
// distribuir como un solo paso, portapapeles de estilo y sesiones de arrastre.
ShellRoot {
    id: root
    property int checks: 0
    function check(v, m) { checks++; if (!v) throw new Error(m) }
    QtObject { id: store; property string prefs: ""; property string frame: "" }
    QtObject { id: scr; property string name: "T"; property int width: 1920; property int height: 1080 }
    QtObject { id: barStore; property bool dragging: false; property var selection: [] }
    QtObject {
        id: fake
        property var clockSettings: QtObject { property bool editorOpen: false }
        property var wallpaperSettings: QtObject { property bool visualizerEditorOpen: false }
        property bool monitorStudioOpen: false
        property string page: ""
        property string barsTarget: "rory"
        property var targetScreen: scr
        property int opens: 0
        property var monitorDesigner: QtObject { property var doc: ({snap: {enabled: true, threshold: 12}, grid: {show: false, snap: false, size: 20}}) }
        function open(dest, s) {
            opens++
            clockSettings.editorOpen = dest === "clock"; wallpaperSettings.visualizerEditorOpen = dest === "audio"
            monitorStudioOpen = dest === "monitorStudio"; page = ["clock", "audio", "monitorStudio"].indexOf(dest) >= 0 ? "" : dest
        }
    }
    // Adaptadores de prueba (como los de cada superficie).
    component Fake: QtObject {
        property string component: ""
        property var screen: scr
        property var list: []
        property var sel: []
        property var moved: ({})
        property int batches: 0
        function editItems() { return list.map(i => Object.assign({key: component + ":" + i.id, component: component, locked: false, hidden: false}, i)) }
        function selectIds(ids, add) { sel = ids.slice() }
        function selectedIds() { return sel.slice() }
        function beginBatch() { batches++ }
        function endBatch() {}
        function moveBy(id, dx, dy) { const m = Object.assign({}, moved); m[id] = [dx, dy]; moved = m }
    }
    Fake { id: clockA; component: "clock"; list: [{id: "h", name: "Horas", x: 100, y: 100, w: 80, h: 40}, {id: "m", name: "Minutos", x: 200, y: 130, w: 80, h: 40}, {id: "d", name: "Fecha", x: 400, y: 160, w: 60, h: 20}] }
    Fake { id: monA; component: "monitor"; list: [{id: "cpu", name: "CPU", x: 600, y: 500, w: 100, h: 30}] }
    Fake { id: vizA; component: "audio"; list: [{id: "main", name: "Principal", x: 700, y: 200, w: 400, h: 400}] }
    Timer {
        id: seedTimer; interval: 60; repeat: true
        property int phase: 0
        onTriggered: {
            try {
                if (phase === 0) { store.prefs = ""; EditBus.store = null; EditBus.store = store; phase = 1; return }
                if (phase === 1) { check(store.prefs === "", "sin editor abierto no se escribe nada en la configuración"); fake.open("monitorStudio", scr); phase = 2; return }
                check(EditBus.prefs.threshold === 12 && store.prefs === "", "al abrir el editor se usan valores del monitor sin escribirlos")
                stop(); console.log("STUDIO_EDIT_PASS (" + checks + " comprobaciones)")
            } catch (e) { stop(); console.log("STUDIO_EDIT_FAIL " + e.message) }
            Qt.quit()
        }
    }
    Component.onCompleted: {
        try {
            EditBus.store = store; EditBus.studio = fake; EditBus.barStore = barStore
            // Sin editor abierto: nada que editar ni guías.
            check(EditBus.component === "" && !EditBus.editing, "idle")
            // Preferencias: valores por defecto y guardado saneado.
            check(EditBus.prefs.snap && EditBus.prefs.threshold === 8, "defaults")
            EditBus.setPref("threshold", 500); check(EditBus.prefs.threshold === 64, "threshold clamped")
            EditBus.setPref("grid.size", 24); check(EditBus.prefs.grid.size === 24 && JSON.parse(store.prefs).grid.size === 24, "nested pref persisted")
            const g = EditBus.addGuide("x", 960.4); check(EditBus.prefs.guides.length === 1 && EditBus.prefs.guides[0].pos === 960, "manual guide added")
            EditBus.editGuide(g, {locked: true}); check(!EditBus.editGuide(g, {pos: 10}) && !EditBus.removeGuide(g), "locked guide cannot move or be removed")
            EditBus.editGuide(g, {locked: false}); check(EditBus.removeGuide(g) && EditBus.prefs.guides.length === 0, "guide removed")
            store.prefs = "{roto"; check(EditBus.prefs.threshold === 8, "damaged prefs fall back")
            EditBus.resetPrefs()
            // Marco común: se ajusta a la pantalla.
            EditBus.setFrame(1800, -50, 600, 2000, 1920, 1080)
            const f = EditBus.frameRect(1920, 1080, {x: 0, y: 0, w: 500, h: 500})
            check(f.x + f.w <= 1920 && f.y === 0 && f.h <= 1064, "frame clamped: " + JSON.stringify(f))
            const f2 = EditBus.frameRect(1280, 720, {x: 0, y: 0, w: 1, h: 1}); check(f2.x + f2.w <= 1280 && f2.y + f2.h <= 720, "frame clamped to a smaller monitor")
            EditBus.setFrame(80, 90, 650, 470, 1920, 1080)
            check(EditBus.frame.x === 80 && EditBus.frame.w === 650, "second geometry change is saved")
            // Abrir el reloj: edición activa.
            fake.open("clock", scr); check(EditBus.component === "clock" && EditBus.editing, "clock editing")
            EditBus.store = null
            check(!EditBus.desktopReady && !EditBus.desktopOn && !EditBus.editing, "disconnected store cannot report active editing")
            EditBus.store = store
            EditBus.register(clockA); EditBus.register(monA); EditBus.register(vizA); EditBus.register(clockA)
            check(EditBus.adapters.length === 3, "no duplicate registration")
            check(EditBus.items(scr).length === 5, "items of all components")
            // Categorías: el reloj registra las suyas; se recuerda la elegida.
            let clockCat = "", monCat = ""
            EditBus.registerCategories("clock", [{id: "Elementos", group: "content"}, {id: "Transformación", group: "transform"}, {id: "Apariencia", group: "appearance"}], id => clockCat = id)
            EditBus.categoryShown("clock", "Apariencia", "appearance")
            // Selección dentro del mismo componente: no cambia de editor.
            const opens = fake.opens
            EditBus.select("clock", ["m"]); check(fake.opens === opens && clockA.sel[0] === "m", "same component: no editor switch")
            // Selección en otro componente: cambia de editor, selecciona y conserva el grupo.
            EditBus.select("monitor", ["cpu"])
            check(fake.monitorStudioOpen && !fake.clockSettings.editorOpen && monA.sel[0] === "cpu" && EditBus.switches === 1, "cross-component switch")
            EditBus.registerCategories("monitor", [{id: "Indicadores", group: "content"}, {id: "Transformación", group: "transform"}, {id: "Apariencia", group: "appearance"}, {id: "Colores", group: "appearance"}], id => monCat = id)
            check(monCat === "Apariencia", "category group kept across editors: " + monCat)
            EditBus.categoryShown("monitor", "Transformación", "transform")
            EditBus.select("clock", ["h"]); EditBus.applyCategory("clock")
            check(clockCat === "Transformación", "group followed back: " + clockCat)
            // Barras: el modo de escritorio es su «Editar en el escritorio».
            fake.open("taskbars", scr); fake.barsTarget = "modular"
            check(EditBus.component === "bars" && !EditBus.editing, "bars need their desktop toggle")
            EditBus.setDesktop(true); check(barStore.dragging && EditBus.editing && EditBus.desktopOn, "toolbar toggles bar desktop editing")
            EditBus.setDesktop(false); check(!barStore.dragging && !EditBus.editing, "and back")
            // Alinear y distribuir: dentro de un componente, un solo lote.
            fake.open("clock", scr)
            clockA.sel = ["h", "m", "d"]
            check(EditBus.arrange("clock", "left") === "" && clockA.batches === 1 && clockA.moved.m[0] === -100 && clockA.moved.d[0] === -300, "align left as one batch")
            clockA.moved = ({})
            check(EditBus.arrange("clock", "distribute-x") === "" && clockA.moved.m !== undefined, "distribute")
            clockA.sel = ["h"]; check(EditBus.arrange("clock", "distribute-x") !== "", "distribute needs three (explained)")
            check(EditBus.arrange("phone", "left") !== "", "unsupported component explained")
            // Arrastre: referencias sin el elemento que se mueve; guía con otro componente; fin = sin guías.
            EditBus.beginDrag("clock", ["h"], scr)
            check(!EditBus.dragTargets.some(i => i.key === "clock:h") && EditBus.dragTargets.length === 4, "drag targets exclude moving item")
            const r = EditBus.snapMove({x: 100, y: 100, w: 80, h: 40}, 498, 0, false)
            check(r.dx === 500 && EditBus.guides.some(x => x.kind === "component"), "cross-component guide while dragging: " + r.dx)
            const r2 = EditBus.snapMove({x: 100, y: 100, w: 80, h: 40}, 498, 0, true)
            check(r2.dx === 498, "Alt = free")
            EditBus.endDrag(); check(EditBus.guides.length === 0 && EditBus.distances.length === 0 && !EditBus.dragging, "no guides left after drag")
            // Gestos: claves únicas.
            check(EditBus.gestureKey() !== EditBus.gestureKey(), "unique gesture keys")
            // Portapapeles de estilo: solo mismo componente y tipo; solo claves compatibles.
            EditBus.copyStyle("clock", "hours", {id: "h", x: 1, size: 90, fill: {color: "#ff0000"}, extra: 3})
            check(EditBus.canPasteStyle("clock", "hours") && !EditBus.canPasteStyle("clock", "date") && !EditBus.canPasteStyle("monitor", "hours"), "paste compatibility")
            const t = {id: "m", x: 50, size: 10, fill: {color: "#000"}, name: "x"}
            EditBus.pasteInto(t, ["id", "x"])
            check(t.size === 90 && t.fill.color === "#ff0000" && t.x === 50 && t.id === "m" && t.extra === undefined, "paste only compatible keys")
            // Desregistro: el cierre deja el registro limpio.
            EditBus.unregister(clockA); EditBus.unregister(monA); EditBus.unregister(vizA)
            fake.open("", scr); fake.page = ""
            check(EditBus.adapters.length === 0 && !EditBus.editing, "closed: nothing registered, no editing")
            // Siembra de preferencias: nunca al arrancar, sólo al abrir un editor.
            fake.open("", null); store.prefs = ""
            EditBus.store = null; EditBus.store = store
            seedTimer.phase = 0; seedTimer.start()
        } catch (e) { console.log("STUDIO_EDIT_FAIL " + e.message + "\n" + e.stack); Qt.quit() }
    }
}
