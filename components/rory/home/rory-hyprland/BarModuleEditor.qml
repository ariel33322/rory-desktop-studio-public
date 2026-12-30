pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import "BarEngine.js" as E
import "BarGraphics.js" as G
import "BarData.js" as D
import "BarModules.js" as M
import "StudioStyle.js" as S

// Rory Bar Studio · fase 3 · editor interno de un módulo de composición libre.
// Módulo: distribución, tamaño, acciones y «guardar como plantilla».
// Elementos: lista con orden, visibilidad, bloqueo, duplicar, agrupar y borrar.
// Elemento elegido: datos (texto dinámico con variables, icono por estado,
// indicador con umbrales/degradado/histéresis, lista de espacios o
// aplicaciones), vínculos de propiedades, condición de visibilidad y acciones.
// Posición, tamaño, giro, escala, opacidad, apariencia, contorno, sombra, neón y
// reflejo de cada elemento se editan en Transformación y Apariencia (son capas).
ColumnLayout {
    id: me
    required property var ed
    readonly property var store: ed.store
    readonly property var ui: ed.ui
    readonly property var bar: ed.bar
    readonly property var w: store.widget
    readonly property var el: ed.node && ed.node.type === "layer" && w ? ed.node : null
    readonly property bool locked: ed.barLocked || (!!w && w.locked)
    property var picked: []
    property string templateName: ""
    Layout.fillWidth: true
    spacing: 12
    function set(target, path, value) { ed.set(target, path, value, "") }
    function list(target, path) { return M.copy(E.getPath(target, path) || []) }
    function sortStops(a) { return a.slice().sort((x, y) => x.at - y.at) }
    readonly property var allKeys: D.keys(false)
    readonly property var numericKeys: D.keys(true)
    readonly property var imageKeys: allKeys.filter(k => D.fieldOf(k).type === "image")
    // Árbol de elementos del módulo.
    readonly property var tree: {
        const out = []
        if (!w) return out
        const visit = (list, depth) => { for (const e of list) { out.push({el: e, depth: depth}); if (e.kind === "group") visit(e.children, depth + 1) } }
        visit(w.elements, 0)
        return out
    }

    FileDialog {
        id: exporter
        title: "Exportar el módulo con sus recursos"
        fileMode: FileDialog.SaveFile
        defaultSuffix: "rorymodule"
        nameFilters: ["Módulo portátil de Rory Bar Studio (*.rorymodule)"]
        onAccepted: if (me.w) me.store.exportTemplate(me.w.id, me.ed.path(selectedFile))
    }

    // ------------------------------------------------------------ controles
    component KeyPick: ColumnLayout {
        id: kp
        property string title: "Dato"
        property string current: ""
        property var keys: me.allKeys
        property bool allowNone: false
        property string noneLabel: "Siempre"
        signal chosen(string key)
        Layout.fillWidth: true
        spacing: 4
        readonly property var ids: (allowNone ? [""] : []).concat(keys)
        Label { text: kp.title; color: me.ui.label }
        StudioCombo {
            Layout.fillWidth: true
            enabled: !me.locked
            model: kp.ids.map(k => k === "" ? kp.noneLabel : D.keyLabel(k))
            currentIndex: Math.max(0, kp.ids.indexOf(kp.current))
            onActivated: i => kp.chosen(kp.ids[i])
        }
    }
    component Num: VisualizerSlider {
        id: num
        property var target: null
        property string path: ""
        property var onSet: null
        Layout.fillWidth: true
        controller: me.ed.inputs
        explanation: ""
        visible: !!target || !!onSet
        enabled: !me.locked
        onValueEdited: v => { const x = decimals > 0 ? v : Math.round(v); if (onSet) onSet(x); else me.set(target, path, x) }
    }
    component Cond: ColumnLayout {
        id: cond
        required property var target
        required property string path
        property string title: "Mostrar cuando"
        readonly property var c: target ? E.getPath(target, path) : null
        Layout.fillWidth: true
        spacing: 4
        visible: !!c
        KeyPick { title: cond.title; allowNone: true; current: cond.c ? cond.c.key : ""; onChosen: k => me.set(cond.target, cond.path + ".key", k) }
        RowLayout {
            Layout.fillWidth: true
            visible: !!cond.c && cond.c.key !== ""
            StudioCombo {
                Layout.fillWidth: true
                enabled: !me.locked
                model: D.ops.map(o => D.opNames[o])
                currentIndex: cond.c ? Math.max(0, D.ops.indexOf(cond.c.op)) : 0
                onActivated: i => me.set(cond.target, cond.path + ".op", D.ops[i])
            }
            StudioField {
                Layout.preferredWidth: 90
                visible: !!cond.c && ["eq", "ne", "gt", "ge", "lt", "le"].indexOf(cond.c.op) >= 0
                enabled: !me.locked
                text: cond.c ? cond.c.value : ""
                onEditingFinished: if (cond.c && text !== cond.c.value) me.set(cond.target, cond.path + ".value", text.slice(0, 120))
            }
        }
    }
    component Actions: ColumnLayout {
        id: acts
        required property var target
        Layout.fillWidth: true
        spacing: 6
        Repeater {
            model: visible ? (acts.target ? M.actionSlots : []) : []   // fase 6: oculto = sin delegados
            delegate: ColumnLayout {
                id: slot
                required property string modelData
                readonly property var a: acts.target.actions[modelData]
                readonly property string argKind: M.actionArg(a.do)
                Layout.fillWidth: true
                spacing: 2
                RowLayout {
                    Layout.fillWidth: true
                    Label { Layout.preferredWidth: 130; text: M.slotNames[slot.modelData]; color: me.ui.label }
                    StudioCombo {
                        objectName: "barModuleAction_" + slot.modelData
                        Layout.fillWidth: true
                        enabled: !me.locked
                        model: M.actions.map(x => x.name)
                        currentIndex: Math.max(0, M.actionIds.indexOf(slot.a.do))
                        onActivated: i => me.set(acts.target, "actions." + slot.modelData, {do: M.actionIds[i], arg: ""})
                    }
                }
                StudioField {
                    Layout.fillWidth: true
                    visible: slot.argKind === "number" || slot.argKind === "app"
                    enabled: !me.locked
                    placeholderText: slot.argKind === "number" ? "Número del espacio (1–999)" : "Aplicación (archivo .desktop, p. ej. firefox o org.kde.dolphin)"
                    text: slot.a.arg
                    onEditingFinished: {
                        const v = text.trim().replace(/\.desktop$/, "")
                        const ok = slot.argKind === "number" ? /^([1-9][0-9]{0,2})?$/.test(v) : /^[A-Za-z0-9._+-]{0,120}$/.test(v)
                        if (!ok) { me.store.error = slot.argKind === "number" ? "Escribe un número de espacio de 1 a 999." : "Solo el identificador de la aplicación: letras, números, puntos y guiones (nunca órdenes)."; return }
                        if (v !== slot.a.arg) me.set(acts.target, "actions." + slot.modelData, {do: slot.a.do, arg: v})
                    }
                }
                // Fase 5: qué menú abre, a qué página va, qué sección pliega, qué acción anunciada.
                StudioCombo {
                    objectName: "barModuleActionArg_" + slot.modelData
                    Layout.fillWidth: true
                    visible: slot.argKind === "menu" || slot.argKind === "page" || slot.argKind === "node" || slot.argKind === "index"
                    enabled: !me.locked
                    readonly property var choices: {
                        if (slot.argKind === "menu") return me.store.menus.filter(m => !me.bar || m.id !== me.bar.id).map(m => ({id: m.id, name: m.name}))
                        if (slot.argKind === "page") return me.bar && me.bar.menu ? me.bar.menu.pages.map(p => ({id: p.id, name: p.name})) : []
                        if (slot.argKind === "node") { const out = []; if (me.bar) E.walk(me.bar, n => { if (n.type === "container" || n.type === "group") out.push({id: n.id, name: n.name}) }); return out }
                        if (slot.argKind === "index") return [{id: "0", name: "Primera acción anunciada"}, {id: "1", name: "Segunda"}, {id: "2", name: "Tercera"}]
                        return []
                    }
                    model: [slot.argKind === "menu" ? (choices.length ? "Elige un menú" : "No hay menús: créalos en Barras › Menús") : slot.argKind === "page" ? (choices.length ? "Elige una página" : "Solo dentro de un menú con páginas") : slot.argKind === "node" ? "Elige una sección" : "Elige la acción"].concat(choices.map(c => c.name))
                    currentIndex: Math.max(0, choices.findIndex(c => c.id === slot.a.arg) + 1)
                    onActivated: i => { if (i > 0) me.set(acts.target, "actions." + slot.modelData, {do: slot.a.do, arg: choices[i - 1].id}) }
                }
                Label {
                    Layout.fillWidth: true
                    visible: slot.argKind === "menu" && slot.a.arg !== "" && !me.store.menus.some(m => m.id === slot.a.arg)
                    text: "El menú elegido ya no existe en este perfil: este clic no hará nada."
                    color: me.ui.danger; wrapMode: Text.WordWrap; font.pixelSize: S.type.caption
                }
                StudioCombo {
                    Layout.fillWidth: true
                    visible: slot.argKind === "bar"
                    enabled: !me.locked
                    readonly property var others: me.store.bars.filter(b => !me.bar || b.id !== me.bar.id)
                    model: ["Elige una barra"].concat(others.map(b => b.name))
                    currentIndex: Math.max(0, others.findIndex(b => b.id === slot.a.arg) + 1)
                    onActivated: i => { if (i > 0) me.set(acts.target, "actions." + slot.modelData, {do: slot.a.do, arg: others[i - 1].id}) }
                }
            }
        }
    }
    // Lista editable de umbrales {at, color|value}.
    component Stops: ColumnLayout {
        id: stops
        required property var target
        required property string path
        property string valueKey: "color"         // "color" o "value"
        property string valueType: "color"        // color | number | resource
        readonly property var items: target ? (E.getPath(target, path) || []) : []
        Layout.fillWidth: true
        spacing: 4
        Repeater {
            model: stops.items.length
            delegate: RowLayout {
                id: st
                required property int index
                readonly property var s: stops.items[index]
                Layout.fillWidth: true
                spacing: 4
                Label { text: "Desde"; color: me.ui.label }
                StudioField {
                    Layout.preferredWidth: 70
                    enabled: !me.locked
                    text: st.s ? String(st.s.at) : ""
                    onEditingFinished: {
                        const v = Number(text.replace(",", "."))
                        if (!Number.isFinite(v) || !st.s || v === st.s.at) return
                        const next = me.list(stops.target, stops.path); next[st.index].at = v
                        me.set(stops.target, stops.path, me.sortStops(next))
                    }
                }
                BarColorField {
                    Layout.fillWidth: true
                    visible: stops.valueType === "color"
                    label: ""
                    store: me.store; controller: me.ed.inputs; colors: me.ed.colors
                    enabled: !me.locked
                    contextKey: "bars/" + (stops.target ? stops.target.id : "") + "/" + stops.path + "/" + st.index
                    value: st.s && stops.valueType === "color" ? String(st.s[stops.valueKey]) : ""
                    onPicked: v => { const next = me.list(stops.target, stops.path); next[st.index][stops.valueKey] = v; me.set(stops.target, stops.path, next) }
                }
                StudioField {
                    Layout.preferredWidth: 80
                    visible: stops.valueType === "number"
                    enabled: !me.locked
                    text: st.s && stops.valueType === "number" ? String(st.s[stops.valueKey]) : ""
                    onEditingFinished: { const v = Number(text.replace(",", ".")); if (!Number.isFinite(v)) return; const next = me.list(stops.target, stops.path); next[st.index][stops.valueKey] = v; me.set(stops.target, stops.path, next) }
                }
                BarResourcePick {
                    Layout.fillWidth: true
                    visible: stops.valueType === "resource"
                    ctx: me.ed; target: stops.valueType === "resource" ? stops.target : null
                    path: stops.path + "." + st.index + "." + stops.valueKey
                    label: ""
                }
                StudioToolButton { text: "×"; enabled: !me.locked; Accessible.name: "Quitar umbral"; onClicked: { const next = me.list(stops.target, stops.path); next.splice(st.index, 1); me.set(stops.target, stops.path, next) } }
            }
        }
        StudioButton {
            text: "Añadir umbral"; symbol: "plus"; kind: "ghost"
            enabled: !me.locked && stops.items.length < 16
            onClicked: {
                const next = me.list(stops.target, stops.path)
                const last = next.length ? next[next.length - 1].at : 0
                const s = {at: next.length ? last + 10 : 50}
                s[stops.valueKey] = stops.valueType === "color" ? "#ff5b6e" : stops.valueType === "number" ? 1 : ""
                next.push(s)
                me.set(stops.target, stops.path, me.sortStops(next))
            }
        }
    }

    // ------------------------------------------------------------ sin módulo
    StudioNotice {
        visible: !me.w
        symbol: "info"
        title: "Elige un módulo"
        text: "Añade uno desde la categoría Módulos o selecciónalo en Contenido (o en el escritorio con «Editar en el escritorio»). Para empezar de cero usa «Módulo vacío» o «Botón personalizado» en la biblioteca."
    }

    // ------------------------------------------------------------ módulo
    StudioSection {
        objectName: "barModuleWidget"
        visible: !!me.w
        title: me.w ? "Módulo · " + me.w.name : ""
        summary: me.w ? ({manual: "Composición libre", row: "En fila", column: "En columna"})[me.w.layout] + " · " + me.tree.length + " elementos" : ""
        symbol: "sliders"
        StudioField {
            Layout.fillWidth: true
            enabled: !me.locked
            text: me.w ? me.w.name : ""
            onEditingFinished: if (me.w && text.trim() && text !== me.w.name) me.set(me.w, "name", text.trim().slice(0, 80))
        }
        Flow {
            Layout.fillWidth: true; spacing: 10
            BarFlag { ctx: me.ed; target: me.w; path: "enabled"; text: "Visible" }
            BarFlag { ctx: me.ed; target: me.w; path: "locked"; text: "Bloqueado" }
        }
        StudioChoiceRow {
            title: "Distribución de los elementos"
            ids: ["row", "column", "manual"]
            labels: ["Automática en fila", "Automática en columna", "Manual (X/Y libres)"]
            current: me.w ? me.w.layout : "row"
            enabled: !me.locked
            onChosen: v => me.store.setWidgetLayout(me.w.id, v)
        }
        Num { target: me.w; path: "width"; label: me.w && me.w.layout === "manual" ? "Ancho" : "Ancho (0 = automático)"; from: me.w && me.w.layout === "manual" ? 1 : 0; to: 1200; suffix: " px"; value: me.w ? me.w.width : 0 }
        Num { target: me.w; path: "height"; label: me.w && me.w.layout === "manual" ? "Alto" : "Alto (0 = automático)"; from: me.w && me.w.layout === "manual" ? 1 : 0; to: 600; suffix: " px"; value: me.w ? me.w.height : 0 }
        Num { target: me.w && me.w.layout !== "manual" ? me.w : null; path: "spacing"; label: "Separación entre elementos"; from: 0; to: 60; suffix: " px"; value: me.w ? me.w.spacing : 0 }
        Num { target: me.w; path: "padding"; label: "Margen interior"; from: 0; to: 60; suffix: " px"; value: me.w ? me.w.padding : 0 }
        BarPick { ctx: me.ed; target: me.w && me.w.layout !== "manual" ? me.w : null; path: "align"; title: "Alineación"; ids: ["start", "center", "end"]; labels: ["Inicio", "Centro", "Final"] }
        Num { target: me.w; path: "settings.step"; label: "Paso de la rueda (volumen, micrófono, brillo)"; from: 1; to: 25; suffix: " %"; value: me.w ? me.w.settings.step : 5 }
        StudioHint { text: "El módulo no lleva fondo propio salvo que se lo pongas en Apariencia (sin cápsula obligatoria)." }
    }
    StudioSection {
        objectName: "barModuleActions"
        visible: !!me.w
        title: "Acciones del módulo"
        summary: me.w && M.hasActions(me.w.actions) ? "Con acciones" : "Sin acciones (deja pasar el puntero)"
        symbol: "pointer"
        StudioHint { text: "Solo acciones de la lista: los módulos nunca ejecutan órdenes de terminal. Un elemento con acciones propias tiene prioridad sobre las del módulo. Suspender, reiniciar, apagar y cerrar sesión siempre piden confirmación." }
        Actions { target: me.w }
    }
    StudioSection {
        objectName: "barModuleTemplate"
        visible: !!me.w
        title: "Plantilla"
        summary: me.w && me.w.template ? "Creado desde una plantilla (copia independiente)" : "Módulo propio"
        symbol: "save"
        expanded: false
        StudioField { Layout.fillWidth: true; placeholderText: "Nombre de la plantilla"; text: me.w ? me.w.name : ""; onTextChanged: me.templateName = text }
        Flow {
            Layout.fillWidth: true; spacing: 6
            StudioButton { objectName: "barModuleSaveTemplate"; text: "Guardar como plantilla"; symbol: "save"; onClicked: me.store.saveTemplate(me.w.id, me.templateName || me.w.name, "") }
            StudioButton { text: "Exportar módulo…"; symbol: "import"; kind: "ghost"; onClicked: exporter.open() }
            StudioButton { text: "Duplicar módulo"; symbol: "copy"; kind: "ghost"; enabled: !me.ed.barLocked; onClicked: me.store.duplicateNode(me.w.id) }
        }
        StudioHint { text: "La plantilla aparece en Módulos › Mis módulos y se puede usar en otras barras y perfiles. Cada uso es una copia: editarla no cambia las demás." }
        Label { Layout.fillWidth: true; text: me.store.moduleInfo; color: me.ui.muted; wrapMode: Text.WordWrap; visible: text !== "" }
    }

    // ------------------------------------------------------------ elementos
    StudioSection {
        objectName: "barModuleElements"
        visible: !!me.w
        title: "Elementos"
        summary: me.tree.length + (me.tree.length === 1 ? " elemento" : " elementos")
        symbol: "layers"
        StudioHint { text: me.w && me.w.layout === "manual" ? "Arriba = detrás, abajo = delante. Marca varios para agruparlos." : "El orden de la lista es el orden en el módulo. Marca varios para agruparlos." }
        Repeater {
            model: visible ? (me.tree) : []   // fase 6: oculto = sin delegados
            delegate: RowLayout {
                id: row
                required property var modelData
                readonly property var e: modelData.el
                Layout.fillWidth: true
                spacing: 3
                Item { implicitWidth: row.modelData.depth * 14 }
                CheckBox { checked: me.picked.indexOf(row.e.id) >= 0; onToggled: me.picked = checked ? me.picked.concat([row.e.id]) : me.picked.filter(x => x !== row.e.id) }
                StudioButton {
                    objectName: "barModuleElement_" + row.e.id
                    Layout.fillWidth: true; alignLeft: true
                    text: (M.elementNames[row.e.kind] ?? row.e.kind).split(" (")[0] + " · " + row.e.name + (row.e.locked ? " · bloqueado" : "")
                    kind: me.ed.store.selectedNode === row.e.id ? "primary" : "normal"
                    onClicked: { me.ed.finish(); me.store.select(me.bar.id, [row.e.id]) }
                }
                StudioToolButton { text: row.e.enabled ? "👁" : "◌"; Accessible.name: row.e.enabled ? "Ocultar" : "Mostrar"; enabled: !me.locked; onClicked: me.store.setPath(row.e.id, "enabled", !row.e.enabled) }
                StudioToolButton { text: row.e.locked ? "🔒" : "🔓"; Accessible.name: row.e.locked ? "Desbloquear" : "Bloquear"; enabled: !me.ed.barLocked; onClicked: me.store.setPath(row.e.id, "locked", !row.e.locked) }
                StudioToolButton { text: "↑"; Accessible.name: "Subir"; enabled: !me.locked; onClicked: me.store.moveNode(row.e.id, -1) }
                StudioToolButton { text: "↓"; Accessible.name: "Bajar"; enabled: !me.locked; onClicked: me.store.moveNode(row.e.id, 1) }
            }
        }
        RowLayout {
            Layout.fillWidth: true; spacing: 6
            StudioCombo { id: kindChoice; Layout.fillWidth: true; model: M.elementKinds.map(k => M.elementNames[k]) }
            StudioButton { objectName: "barModuleAddElement"; text: "Añadir"; symbol: "plus"; enabled: !me.locked; onClicked: me.store.addElement(M.elementKinds[kindChoice.currentIndex]) }
        }
        Flow {
            Layout.fillWidth: true; spacing: 6
            StudioButton { text: "Agrupar (" + me.picked.length + ")"; symbol: "layers"; enabled: me.picked.length > 0 && !me.locked; onClicked: { if (me.store.groupElements(me.picked)) me.picked = [] } }
            StudioButton { text: "Desagrupar"; enabled: !!me.el && me.el.kind === "group" && !me.locked; onClicked: me.store.ungroupElement(me.el.id) }
            StudioButton { text: "Duplicar"; symbol: "copy"; enabled: !!me.el && !me.locked; onClicked: me.store.duplicateNode(me.el.id) }
            StudioButton { text: "Eliminar"; symbol: "trash"; kind: "danger"; enabled: !!me.el && !me.locked; onClicked: me.store.removeNode(me.el.id) }
        }
    }

    // ------------------------------------------------------------ elemento: texto dinámico
    StudioSection {
        objectName: "barModuleText"
        visible: !!me.el && me.el.kind === "text"
        title: "Texto dinámico"
        summary: me.el && me.el.kind === "text" ? D.variables(me.el.text.text).length + " variables" : ""
        symbol: "list"
        StudioHint { text: "Escribe el texto y añade variables entre llaves: {battery.percent}%. Opciones tras «|»: decimales (0–3), ceros a la izquierda (pad2), unidad (unit), bytes, mayúsculas (upper), minúsculas (lower), «Sí=No», longitud (max12) o un formato de fecha (HH:mm, dddd d 'de' MMMM). «\\n» es un salto de línea. Solo se sustituyen datos: nunca se ejecuta código." }
        StudioField {
            id: tmpl
            objectName: "barModuleTextTemplate"
            Layout.fillWidth: true
            enabled: !me.locked
            text: me.el && me.el.text ? me.el.text.text : ""
            onEditingFinished: if (me.el && me.el.text && text !== me.el.text.text) me.set(me.el, "text.text", text.slice(0, 2000))
        }
        KeyPick { id: varPick; title: "Variable"; current: me.allKeys[0]; onChosen: k => varPick.current = k }
        RowLayout {
            Layout.fillWidth: true; spacing: 6
            StudioCombo {
                id: fmtPick
                Layout.fillWidth: true
                readonly property var opts: ["", "0", "1", "2", "pad2", "unit", "bytes", "upper", "lower", "title", "HH:mm", "HH:mm:ss", "dd/MM/yyyy", "dddd d 'de' MMMM", "Sí=No"]
                model: ["Formato automático", "Sin decimales", "1 decimal", "2 decimales", "Dos cifras (03)", "Con unidad", "Bytes", "MAYÚSCULAS", "minúsculas", "Tipo Título", "Hora (14:05)", "Hora con segundos", "Fecha (09/12/2026)", "Fecha larga", "Sí / No"]
            }
            StudioButton {
                text: "Insertar"; symbol: "plus"; enabled: !me.locked
                onClicked: {
                    const key = varPick.current || me.allKeys[0]
                    const opt = fmtPick.opts[fmtPick.currentIndex]
                    me.set(me.el, "text.text", (me.el.text.text || "") + "{" + key + (opt ? "|" + opt : "") + "}")
                }
            }
        }
        StudioField {
            Layout.fillWidth: true; enabled: !me.locked
            placeholderText: "Texto si no hay dato (p. ej. «Sin Wi-Fi»)"
            text: me.el && me.el.bind ? me.el.bind.text.fallback : ""
            onEditingFinished: if (me.el && text !== me.el.bind.text.fallback) me.set(me.el, "bind.text.fallback", text.slice(0, 200))
        }
        Num { target: me.el; path: "bind.text.maxLength"; label: "Longitud máxima (0 = sin límite)"; from: 0; to: 120; value: me.el && me.el.bind ? me.el.bind.text.maxLength : 0 }
        Flow {
            Layout.fillWidth: true; spacing: 10
            BarFlag { ctx: me.ed; target: me.el && me.el.kind === "text" ? me.el : null; path: "bind.text.ellipsis"; text: "Puntos suspensivos al recortar" }
            BarFlag { ctx: me.ed; target: me.el && me.el.kind === "text" ? me.el : null; path: "bind.text.autoWidth"; text: "Ancho automático según el texto" }
        }
        BarPick { ctx: me.ed; target: me.el && me.el.kind === "text" ? me.el : null; path: "bind.text.case"; title: "Mayúsculas"; ids: D.caseModes; labels: ["Como está", "MAYÚSCULAS", "minúsculas", "Tipo Título"] }
        StudioHint { text: "Tipografía, tamaño, alineación, interlineado, espaciado, contorno y sombra del texto: categoría Textos y Apariencia." }
    }

    // ------------------------------------------------------------ elemento: icono
    StudioSection {
        objectName: "barModuleIcon"
        visible: !!me.el && me.el.kind === "icon"
        title: "Icono"
        summary: me.el && me.el.icon ? M.iconModeNames[me.el.icon.mode] : ""
        symbol: "image"
        readonly property var ic: me.el && me.el.icon ? me.el.icon : null
        BarPick { ctx: me.ed; target: me.el && me.el.icon ? me.el : null; path: "icon.mode"; title: "Origen"; ids: M.iconModes; labels: M.iconModes.map(m => M.iconModeNames[m]) }
        StudioCombo {
            Layout.fillWidth: true
            visible: !!me.el && !!me.el.icon && me.el.icon.mode === "builtin"
            enabled: !me.locked
            model: M.iconNames
            currentIndex: me.el && me.el.icon ? Math.max(0, M.iconNames.indexOf(me.el.icon.builtin)) : 0
            onActivated: i => me.set(me.el, "icon.builtin", M.iconNames[i])
        }
        BarPick { ctx: me.ed; target: me.el && me.el.icon && me.el.icon.mode === "auto" ? me.el : null; path: "icon.auto"; title: "Según el estado de"; ids: M.autoSources; labels: M.autoSources.map(s => D.sources[s].name) }
        StudioField {
            Layout.fillWidth: true
            visible: !!me.el && !!me.el.icon && me.el.icon.mode === "glyph"
            enabled: !me.locked; placeholderText: "Símbolo (p. ej. ★ o un glifo de Nerd Font)"
            text: me.el && me.el.icon ? me.el.icon.glyph : ""
            onEditingFinished: if (text !== me.el.icon.glyph) me.set(me.el, "icon.glyph", text.slice(0, 8))
        }
        StudioField {
            Layout.fillWidth: true
            visible: !!me.el && !!me.el.icon && me.el.icon.mode === "theme"
            enabled: !me.locked; placeholderText: "Nombre del icono del tema (p. ej. firefox, audio-volume-high)"
            text: me.el && me.el.icon ? me.el.icon.theme : ""
            onEditingFinished: { const v = text.trim(); if (/^[A-Za-z0-9._+-]{0,120}$/.test(v) && v !== me.el.icon.theme) me.set(me.el, "icon.theme", v) }
        }
        BarResourcePick { ctx: me.ed; target: me.el && me.el.icon && me.el.icon.mode === "resource" ? me.el : null; path: "icon.resource"; label: "Imagen del icono" }
        BarFlag { ctx: me.ed; target: me.el && me.el.icon ? me.el : null; path: "icon.recolor"; text: "Recolorear (sin marcar: colores originales)" }
        BarColor { ctx: me.ed; target: me.el && me.el.icon ? me.el : null; path: "icon.color"; label: "Color del icono" }
        BarFlag { ctx: me.ed; target: me.el && me.el.icon ? me.el : null; path: "icon.outline.enabled"; text: "Contorno del icono" }
        BarColor { ctx: me.ed; target: me.el && me.el.icon && me.el.icon.outline.enabled ? me.el : null; path: "icon.outline.color"; label: "Color del contorno" }
        Num { target: me.el && me.el.icon && me.el.icon.outline.enabled ? me.el : null; path: "icon.outline.width"; label: "Grosor del contorno"; from: 0; to: 12; decimals: 1; suffix: " px"; value: me.el && me.el.icon ? me.el.icon.outline.width : 0 }
        StudioHint { text: "Sombra, neón, resplandor, fondo y reflejo: categoría Apariencia con el icono elegido. Tamaño, giro, escala y opacidad: Transformación." }
    }
    StudioSection {
        objectName: "barModuleIconStates"
        visible: !!me.el && me.el.kind === "icon"
        title: "Icono según el estado"
        summary: me.el && me.el.icon ? me.el.icon.variants.length + " variantes" : ""
        symbol: "refresh"
        expanded: false
        StudioHint { text: "La primera variante cuya condición se cumple sustituye al icono (p. ej. micrófono silenciado, batería cargando, sin Wi-Fi). Las transiciones animadas avanzadas llegarán en la fase 4." }
        Repeater {
            model: me.el && me.el.icon ? me.el.icon.variants.length : 0
            delegate: ColumnLayout {
                id: vr
                required property int index
                readonly property var v: me.el.icon.variants[index]
                Layout.fillWidth: true
                spacing: 4
                Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: me.ui.border }
                Cond { target: me.el; path: "icon.variants." + vr.index + ".when"; title: "Variante " + (vr.index + 1) + " · cuando" }
                RowLayout {
                    Layout.fillWidth: true
                    StudioCombo {
                        Layout.fillWidth: true; enabled: !me.locked
                        model: ["Vectorial incluido", "Símbolo", "Tema del sistema", "Imagen propia"]
                        readonly property var ids: ["builtin", "glyph", "theme", "resource"]
                        currentIndex: vr.v ? Math.max(0, ids.indexOf(vr.v.mode)) : 0
                        onActivated: i => me.set(me.el, "icon.variants." + vr.index + ".mode", ids[i])
                    }
                    StudioToolButton { text: "×"; enabled: !me.locked; Accessible.name: "Quitar variante"; onClicked: { const n = me.list(me.el, "icon.variants"); n.splice(vr.index, 1); me.set(me.el, "icon.variants", n) } }
                }
                StudioCombo {
                    Layout.fillWidth: true; enabled: !me.locked
                    visible: !!vr.v && vr.v.mode === "builtin"
                    model: M.iconNames
                    currentIndex: vr.v ? Math.max(0, M.iconNames.indexOf(vr.v.builtin)) : 0
                    onActivated: i => me.set(me.el, "icon.variants." + vr.index + ".builtin", M.iconNames[i])
                }
                StudioField {
                    Layout.fillWidth: true; enabled: !me.locked
                    visible: !!vr.v && (vr.v.mode === "glyph" || vr.v.mode === "theme")
                    text: vr.v ? (vr.v.mode === "glyph" ? vr.v.glyph : vr.v.theme) : ""
                    onEditingFinished: {
                        if (vr.v.mode === "glyph") me.set(me.el, "icon.variants." + vr.index + ".glyph", text.slice(0, 8))
                        else if (/^[A-Za-z0-9._+-]{0,120}$/.test(text.trim())) me.set(me.el, "icon.variants." + vr.index + ".theme", text.trim())
                    }
                }
                BarResourcePick { ctx: me.ed; target: vr.v && vr.v.mode === "resource" ? me.el : null; path: "icon.variants." + vr.index + ".resource"; label: "Imagen" }
                BarColor { ctx: me.ed; target: me.el; path: "icon.variants." + vr.index + ".color"; allowEmpty: true; label: "Color (sin color = el del icono)" }
            }
        }
        StudioButton {
            text: "Añadir variante"; symbol: "plus"; kind: "ghost"
            enabled: !me.locked && !!me.el && !!me.el.icon && me.el.icon.variants.length < 16
            onClicked: me.set(me.el, "icon.variants", me.list(me.el, "icon.variants").concat([{when: {key: "", op: "truthy", value: ""}, mode: "builtin", builtin: "dot", glyph: "", theme: "", resource: "", color: ""}]))
        }
    }

    // ------------------------------------------------------------ elemento: indicador
    StudioSection {
        objectName: "barModuleMeter"
        visible: !!me.el && me.el.kind === "meter"
        title: "Indicador"
        summary: me.el && me.el.meter ? M.meterNames[me.el.meter.style] + " · " + D.keyLabel(me.el.meter.key) : ""
        symbol: "gauge"
        readonly property var m: me.el && me.el.meter ? me.el.meter : null
        KeyPick {
            title: "Dato"
            keys: me.el && me.el.meter && me.el.meter.style === "color" ? me.allKeys : me.numericKeys
            current: me.el && me.el.meter ? me.el.meter.key : ""
            onChosen: k => { const r = D.rangeOf(k); me.set(me.el, "meter", Object.assign(M.copy(me.el.meter), {key: k, min: r[0], max: r[1]})) }
        }
        BarPick { ctx: me.ed; target: me.el && me.el.meter ? me.el : null; path: "meter.style"; title: "Representación"; ids: M.meterStyles; labels: M.meterStyles.map(s => M.meterNames[s]) }
        Num { target: me.el && me.el.meter ? me.el : null; path: "meter.min"; label: "Mínimo"; from: -1000; to: 100000; value: me.el && me.el.meter ? me.el.meter.min : 0 }
        Num { target: me.el && me.el.meter ? me.el : null; path: "meter.max"; label: "Máximo"; from: -1000; to: 100000; value: me.el && me.el.meter ? me.el.meter.max : 100 }
        BarFlag { ctx: me.ed; target: me.el && me.el.meter ? me.el : null; path: "meter.invert"; text: "Invertir (lleno cuando el valor es bajo)" }
        Num { target: me.el && me.el.meter && me.el.meter.style === "segments" ? me.el : null; path: "meter.segments"; label: "Segmentos"; from: 1; to: 64; value: me.el && me.el.meter ? me.el.meter.segments : 8 }
        Num { target: me.el && me.el.meter && me.el.meter.style === "segments" ? me.el : null; path: "meter.gap"; label: "Separación"; from: 0; to: 40; suffix: " px"; value: me.el && me.el.meter ? me.el.meter.gap : 2 }
        Num { target: me.el && me.el.meter && ["ring", "arc", "graph"].indexOf(me.el.meter.style) >= 0 ? me.el : null; path: "meter.thickness"; label: "Grosor"; from: .5; to: 60; decimals: 1; suffix: " px"; value: me.el && me.el.meter ? me.el.meter.thickness : 4 }
        Num { target: me.el && me.el.meter && ["ring", "arc"].indexOf(me.el.meter.style) >= 0 ? me.el : null; path: "meter.start"; label: "Ángulo inicial"; from: -360; to: 360; suffix: "°"; value: me.el && me.el.meter ? me.el.meter.start : -90 }
        Num { target: me.el && me.el.meter && ["ring", "arc"].indexOf(me.el.meter.style) >= 0 ? me.el : null; path: "meter.sweep"; label: "Recorrido"; from: 1; to: 360; suffix: "°"; value: me.el && me.el.meter ? me.el.meter.sweep : 360 }
        Num { target: me.el && me.el.meter && me.el.meter.style === "graph" ? me.el : null; path: "meter.history"; label: "Puntos de historial (máx. 240)"; from: 4; to: 240; value: me.el && me.el.meter ? me.el.meter.history : 40 }
        Num { target: me.el && me.el.meter && me.el.meter.style === "number" ? me.el : null; path: "meter.decimals"; label: "Decimales"; from: 0; to: 3; value: me.el && me.el.meter ? me.el.meter.decimals : 0 }
        BarFlag { ctx: me.ed; target: me.el && me.el.meter && me.el.meter.style === "number" ? me.el : null; path: "meter.unit"; text: "Mostrar la unidad" }
        BarFlag { ctx: me.ed; target: me.el && me.el.meter ? me.el : null; path: "meter.round"; text: "Extremos redondeados" }
        BarColor { ctx: me.ed; target: me.el && me.el.meter ? me.el : null; path: "meter.track"; opacityPath: "meter.trackOpacity"; label: "Pista (fondo del indicador)" }
        BarColor { ctx: me.ed; target: me.el && me.el.meter ? me.el : null; path: "meter.color"; label: "Color" }
        BarPick { ctx: me.ed; target: me.el && me.el.meter ? me.el : null; path: "meter.mode"; title: "Color según el valor"; ids: ["fixed", "thresholds", "gradient"]; labels: ["Fijo", "Por umbrales", "Degradado entre umbrales"] }
        Stops { target: me.el && me.el.meter && me.el.meter.mode !== "fixed" ? me.el : null; path: "meter.stops"; visible: !!me.el && !!me.el.meter && me.el.meter.mode !== "fixed" }
        Num { target: me.el && me.el.meter && me.el.meter.mode === "thresholds" ? me.el : null; path: "meter.hysteresis"; label: "Histéresis (margen para no parpadear en el límite)"; from: 0; to: 50; decimals: 1; value: me.el && me.el.meter ? me.el.meter.hysteresis : 0 }
        StudioHint { text: "Sin dato, desconectado o en reposo (GPU suspendida) el indicador se muestra vacío y atenuado: nunca se despierta la GPU dedicada para leerla." }
    }

    // ------------------------------------------------------------ elemento: lista
    StudioSection {
        id: listSec
        objectName: "barModuleList"
        visible: !!me.el && me.el.kind === "list"
        title: "Lista"
        summary: me.el && me.el.list ? M.listSourceNames[me.el.list.source] + " · " + M.listStyleNames[me.el.list.style] : ""
        symbol: "grid"
        readonly property bool apps: !!me.el && !!me.el.list && me.el.list.source === "apps"
        readonly property bool spaces: !!me.el && !!me.el.list && me.el.list.source === "workspaces"
        BarPick { ctx: me.ed; target: me.el && me.el.list ? me.el : null; path: "list.source"; title: "Contenido"; ids: M.listSources; labels: M.listSources.map(s => M.listSourceNames[s]) }
        BarPick { ctx: me.ed; target: me.el && me.el.list ? me.el : null; path: "list.style"; title: "Estilo"; ids: M.listStyles; labels: M.listStyles.map(s => M.listStyleNames[s]) }
        BarPick { ctx: me.ed; target: me.el && me.el.list ? me.el : null; path: "list.direction"; title: "Dirección"; ids: ["row", "column"]; labels: ["En fila", "En columna"] }
        Num { target: me.el && me.el.list ? me.el : null; path: "list.size"; label: "Tamaño de cada elemento"; from: 6; to: 120; suffix: " px"; value: me.el && me.el.list ? me.el.list.size : 22 }
        Num { target: me.el && me.el.list ? me.el : null; path: "list.spacing"; label: "Separación"; from: 0; to: 60; suffix: " px"; value: me.el && me.el.list ? me.el.list.spacing : 4 }
        Num { target: me.el && me.el.list ? me.el : null; path: "list.font.size"; label: "Tamaño del texto"; from: 4; to: 72; suffix: " px"; value: me.el && me.el.list ? me.el.list.font.size : 12 }
        Num { target: listSec.spaces ? me.el : null; path: "list.minCount"; label: "Mostrar al menos (espacios vacíos incluidos)"; from: 0; to: 30; value: me.el && me.el.list ? me.el.list.minCount : 0 }
        BarFlag { ctx: me.ed; target: listSec.spaces ? me.el : null; path: "list.showEmpty"; text: "Mostrar espacios vacíos" }
        BarFlag { ctx: me.ed; target: me.el && me.el.list && me.el.list.source !== "tray" ? me.el : null; path: "list.thisMonitor"; text: "Solo los de este monitor" }
        BarPick { ctx: me.ed; target: listSec.apps ? me.el : null; path: "list.show"; title: "Aplicaciones"; ids: ["both", "pinned", "open"]; labels: ["Fijadas y abiertas", "Solo fijadas", "Solo abiertas"] }
        BarPick { ctx: me.ed; target: listSec.apps ? me.el : null; path: "list.indicator"; title: "Indicador de abierta"; ids: ["dot", "bar", "none"]; labels: ["Punto", "Barra", "Ninguno"] }
        Flow {
            Layout.fillWidth: true; spacing: 10
            visible: listSec.apps
            BarFlag { ctx: me.ed; target: me.el && me.el.list ? me.el : null; path: "list.group"; text: "Agrupar ventanas de la misma aplicación" }
            BarFlag { ctx: me.ed; target: me.el && me.el.list ? me.el : null; path: "list.counter"; text: "Contador de ventanas" }
            BarFlag { ctx: me.ed; target: me.el && me.el.list ? me.el : null; path: "list.separator"; text: "Separador entre fijadas y abiertas" }
        }
        Label { visible: listSec.apps; text: "Fijadas (clic derecho en el dock para fijar o soltar; arrastra para reordenar)"; color: me.ui.label; wrapMode: Text.WordWrap; Layout.fillWidth: true }
        Repeater {
            model: visible ? (listSec.apps && me.el ? me.el.list.pinned : []) : []   // fase 6: oculto = sin delegados
            delegate: RowLayout {
                id: pin
                required property string modelData
                required property int index
                Layout.fillWidth: true
                Label { Layout.fillWidth: true; text: pin.modelData; color: me.ui.text; elide: Text.ElideRight }
                StudioToolButton { text: "↑"; enabled: !me.locked && pin.index > 0; onClicked: { const n = me.list(me.el, "list.pinned"); n.splice(pin.index - 1, 0, n.splice(pin.index, 1)[0]); me.set(me.el, "list.pinned", n) } }
                StudioToolButton { text: "×"; enabled: !me.locked; Accessible.name: "Quitar"; onClicked: me.set(me.el, "list.pinned", me.el.list.pinned.filter((x, i) => i !== pin.index)) }
            }
        }
        StudioField {
            Layout.fillWidth: true
            visible: listSec.apps
            enabled: !me.locked
            placeholderText: "Añadir aplicación fijada (identificador .desktop) y Intro"
            onAccepted: {
                const v = text.trim().replace(/\.desktop$/, "")
                if (!/^[A-Za-z0-9._+-]{1,120}$/.test(v)) { me.store.error = "Solo el identificador de la aplicación (p. ej. firefox)."; return }
                if (me.el.list.pinned.indexOf(v) < 0) me.set(me.el, "list.pinned", me.el.list.pinned.concat([v]))
                text = ""
            }
        }
        Label { text: "Interacciones"; color: me.ui.label }
        Flow {
            Layout.fillWidth: true; spacing: 10
            BarFlag { ctx: me.ed; target: me.el && me.el.list ? me.el : null; path: "list.actions.left"; text: "Clic: ir / activar / abrir" }
            BarFlag { ctx: me.ed; target: me.el && me.el.list ? me.el : null; path: "list.actions.middle"; text: "Clic central: nueva ventana" }
            BarFlag { ctx: me.ed; target: me.el && me.el.list ? me.el : null; path: "list.actions.right"; text: "Clic derecho: fijar / menú" }
            BarFlag { ctx: me.ed; target: me.el && me.el.list ? me.el : null; path: "list.actions.wheel"; text: "Rueda: cambiar de espacio" }
            BarFlag { ctx: me.ed; target: me.el && me.el.list ? me.el : null; path: "list.actions.drag"; text: "Arrastrar para reordenar" }
        }
    }
    StudioSection {
        id: looks
        objectName: "barModuleListLooks"
        visible: !!me.el && me.el.kind === "list"
        title: "Aspecto por estado"
        summary: M.listStateNames[state]
        symbol: "palette"
        expanded: false
        property string state: "active"
        StudioChoiceRow { title: "Estado"; ids: M.listStates; labels: M.listStates.map(s => M.listStateNames[s]); current: looks.state; onChosen: v => looks.state = v }
        BarColor { ctx: me.ed; target: me.el && me.el.list ? me.el : null; path: "list.looks." + looks.state + ".color"; allowEmpty: true; label: "Color del contenido" }
        BarColor { ctx: me.ed; target: me.el && me.el.list ? me.el : null; path: "list.looks." + looks.state + ".fill"; opacityPath: "list.looks." + looks.state + ".fillOpacity"; allowEmpty: true; label: "Fondo" }
        BarColor { ctx: me.ed; target: me.el && me.el.list ? me.el : null; path: "list.looks." + looks.state + ".stroke"; allowEmpty: true; label: "Contorno" }
        Num { target: me.el && me.el.list ? me.el : null; path: "list.looks." + looks.state + ".strokeWidth"; label: "Grosor del contorno"; from: 0; to: 20; decimals: 1; suffix: " px"; value: me.el && me.el.list ? me.el.list.looks[looks.state].strokeWidth : 0 }
        Num { target: me.el && me.el.list ? me.el : null; path: "list.looks." + looks.state + ".radius"; label: "Redondeo"; from: 0; to: 100; suffix: " px"; value: me.el && me.el.list ? me.el.list.looks[looks.state].radius : 6 }
        Num { target: me.el && me.el.list ? me.el : null; path: "list.looks." + looks.state + ".opacity"; label: "Opacidad"; from: 0; to: 1; decimals: 2; value: me.el && me.el.list ? me.el.list.looks[looks.state].opacity : 1 }
        Num { target: me.el && me.el.list ? me.el : null; path: "list.looks." + looks.state + ".scale"; label: "Escala"; from: .2; to: 4; decimals: 2; value: me.el && me.el.list ? me.el.list.looks[looks.state].scale : 1 }
        Num { target: me.el && me.el.list ? me.el : null; path: "list.looks." + looks.state + ".width"; label: "Ancho propio (0 = el tamaño)"; from: 0; to: 400; suffix: " px"; value: me.el && me.el.list ? me.el.list.looks[looks.state].width : 0 }
    }
    StudioSection {
        objectName: "barModuleListCustom"
        visible: !!me.el && me.el.kind === "list" && ["text", "image", "icon", "name"].indexOf(me.el.list.style) >= 0
        title: "Personalizar elementos"
        summary: me.el && me.el.list ? me.el.list.custom.length + " personalizados" : ""
        symbol: "list"
        expanded: false
        StudioHint { text: "Por número de espacio o identificador de aplicación: texto libre, símbolo o imagen propia." }
        Repeater {
            model: me.el && me.el.list ? me.el.list.custom.length : 0
            delegate: RowLayout {
                id: cu
                required property int index
                readonly property var c: me.el.list.custom[index]
                Layout.fillWidth: true
                StudioField { Layout.preferredWidth: 80; placeholderText: "Clave"; text: cu.c ? cu.c.key : ""; enabled: !me.locked
                    onEditingFinished: if (/^[A-Za-z0-9._+-]{1,120}$/.test(text.trim())) me.set(me.el, "list.custom." + cu.index + ".key", text.trim()) }
                StudioField { Layout.fillWidth: true; placeholderText: "Texto"; text: cu.c ? cu.c.text : ""; enabled: !me.locked
                    onEditingFinished: me.set(me.el, "list.custom." + cu.index + ".text", text.slice(0, 60)) }
                StudioField { Layout.preferredWidth: 50; placeholderText: "★"; text: cu.c ? cu.c.glyph : ""; enabled: !me.locked
                    onEditingFinished: me.set(me.el, "list.custom." + cu.index + ".glyph", text.slice(0, 8)) }
                StudioToolButton { text: "×"; enabled: !me.locked; onClicked: { const n = me.list(me.el, "list.custom"); n.splice(cu.index, 1); me.set(me.el, "list.custom", n) } }
            }
        }
        StudioButton { text: "Añadir"; symbol: "plus"; kind: "ghost"; enabled: !me.locked && !!me.el && !!me.el.list && me.el.list.custom.length < 40
            onClicked: me.set(me.el, "list.custom", me.list(me.el, "list.custom").concat([{key: String(me.el.list.custom.length + 1), text: "", glyph: "", resource: ""}])) }
    }

    // ------------------------------------------------------------ Rory y visualizador
    StudioSection {
        objectName: "barModuleRory"
        visible: !!me.el && me.el.kind === "rory"
        title: "Icono de Rory"
        symbol: "sparkle"
        StudioHint { text: "Usa el emblema y el estado que ya publica Rory (emoción, mensajes pendientes). No cambia la IA, su personalidad ni el avatar." }
        BarFlag { ctx: me.ed; target: me.el && me.el.rory ? me.el : null; path: "rory.emotion"; text: "Color según el estado emocional" }
        BarFlag { ctx: me.ed; target: me.el && me.el.rory ? me.el : null; path: "rory.badge"; text: "Contador de mensajes pendientes" }
        BarFlag { ctx: me.ed; target: me.el && me.el.rory ? me.el : null; path: "rory.animate"; text: "Animación suave" }
        BarColor { ctx: me.ed; target: me.el && me.el.rory ? me.el : null; path: "rory.color"; label: "Color base" }
    }
    StudioSection {
        objectName: "barModuleViz"
        visible: !!me.el && me.el.kind === "viz"
        title: "Visualizador de audio"
        symbol: "wave"
        StudioHint { text: "Lee el espectro que ya calcula el visualizador del escritorio (sin otra captura de CAVA). Si el visualizador está apagado, queda en reposo." }
        BarPick { ctx: me.ed; target: me.el && me.el.viz ? me.el : null; path: "viz.style"; title: "Estilo"; ids: ["bars", "line", "dots"]; labels: ["Barras", "Línea", "Puntos"] }
        Num { target: me.el && me.el.viz ? me.el : null; path: "viz.bands"; label: "Bandas"; from: 2; to: 64; value: me.el && me.el.viz ? me.el.viz.bands : 12 }
        Num { target: me.el && me.el.viz ? me.el : null; path: "viz.gap"; label: "Separación"; from: 0; to: 20; suffix: " px"; value: me.el && me.el.viz ? me.el.viz.gap : 2 }
        Num { target: me.el && me.el.viz ? me.el : null; path: "viz.gain"; label: "Ganancia"; from: .1; to: 8; decimals: 1; value: me.el && me.el.viz ? me.el.viz.gain : 1 }
        Flow {
            Layout.fillWidth: true; spacing: 10
            BarFlag { ctx: me.ed; target: me.el && me.el.viz ? me.el : null; path: "viz.round"; text: "Redondeado" }
            BarFlag { ctx: me.ed; target: me.el && me.el.viz ? me.el : null; path: "viz.mirror"; text: "Simétrico" }
        }
        BarColor { ctx: me.ed; target: me.el && me.el.viz ? me.el : null; path: "viz.color"; label: "Color" }
    }

    // ------------------------------------------------------------ vínculos y visibilidad
    StudioSection {
        objectName: "barModuleBindings"
        visible: !!me.el && me.el.kind !== "list"
        title: "Vincular a datos"
        summary: me.el && me.el.bind ? me.el.bind.props.length + " vínculos" + (me.el.bind.visible.key ? " · visibilidad condicionada" : "") : ""
        symbol: "link"
        StudioHint { text: "Cambia propiedades del elemento según un dato: proporcional (rango), por umbrales con histéresis o como degradado de colores. Sin dato, desconectado o en reposo, se mantiene el valor diseñado." }
        Cond { target: me.el; path: "bind.visible"; title: "Mostrar el elemento cuando" }
        BarFlag { ctx: me.ed; target: me.el ? me.el : null; path: "bind.hideUnsupported"; text: "Ocultar controles que el reproductor no admite (sin marcar: se atenúan)"; visible: !!me.el && JSON.stringify(me.el.actions).indexOf("media:") >= 0 }
        KeyPick {
            visible: !!me.el && (me.el.kind === "image" || me.el.kind === "icon")
            title: "Imagen dinámica (carátula, icono de la ventana activa)"
            keys: me.imageKeys; allowNone: true; noneLabel: "Ninguna"
            current: me.el && me.el.bind ? me.el.bind.image : ""
            onChosen: k => me.set(me.el, "bind.image", k)
        }
        Repeater {
            model: me.el && me.el.bind ? me.el.bind.props.length : 0
            delegate: ColumnLayout {
                id: bd
                required property int index
                readonly property var b: me.el.bind.props[index]
                readonly property string base: "bind.props." + index
                readonly property string type: b ? D.bindTargets[b.target] : "number"
                readonly property var targets: Object.keys(D.bindTargets).filter(t => E.getPath(me.el, t) !== undefined || t === "image.resource" && me.el.kind === "image")
                Layout.fillWidth: true
                spacing: 4
                Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: me.ui.border }
                RowLayout {
                    Layout.fillWidth: true
                    Label { text: "Propiedad"; color: me.ui.label }
                    StudioCombo {
                        Layout.fillWidth: true; enabled: !me.locked
                        model: bd.targets.map(t => D.bindTargetNames[t])
                        currentIndex: bd.b ? Math.max(0, bd.targets.indexOf(bd.b.target)) : 0
                        onActivated: i => {
                            const t = bd.targets[i], ty = D.bindTargets[t]
                            const cur = E.getPath(me.el, t)
                            const nb = Object.assign(M.copy(bd.b), {target: t})
                            if (ty === "color") { nb.from = "#4caf7d"; nb.to = "#ff5b6e"; nb.stops = nb.mode === "range" ? [] : [{at: 50, value: "#f0b56e"}] }
                            else if (ty === "resource") { nb.mode = "thresholds"; nb.from = ""; nb.to = ""; nb.stops = [{at: 50, value: ""}] }
                            else { nb.from = typeof cur === "number" ? cur : 0; nb.to = typeof cur === "number" ? cur : 1; if (nb.mode === "gradient") nb.mode = "range"; nb.stops = nb.mode === "range" ? [] : [{at: 50, value: nb.to}] }
                            me.set(me.el, bd.base, nb)
                        }
                    }
                    StudioToolButton { text: "×"; enabled: !me.locked; Accessible.name: "Quitar vínculo"; onClicked: { const n = me.list(me.el, "bind.props"); n.splice(bd.index, 1); me.set(me.el, "bind.props", n) } }
                }
                KeyPick { title: "Según"; keys: me.numericKeys.concat(me.allKeys.filter(k => D.fieldOf(k).type === "bool")); current: bd.b ? bd.b.key : ""
                    onChosen: k => { const r = D.rangeOf(k); me.set(me.el, bd.base, Object.assign(M.copy(bd.b), {key: k, min: r[0], max: r[1]})) } }
                StudioChoiceRow {
                    title: "Modo"
                    readonly property var modes: bd.type === "color" ? D.bindModes : bd.type === "resource" ? ["thresholds"] : ["range", "thresholds"]
                    ids: modes; labels: modes.map(m => D.bindModeNames[m])
                    current: bd.b ? bd.b.mode : "range"
                    enabled: !me.locked
                    onChosen: v => {
                        const nb = Object.assign(M.copy(bd.b), {mode: v})
                        if (v !== "range" && !nb.stops.length) nb.stops = [{at: (nb.min + nb.max) / 2, value: nb.to}]
                        me.set(me.el, bd.base, nb)
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    visible: !!bd.b && bd.b.mode !== "thresholds"
                    Label { text: "Dato de"; color: me.ui.label }
                    StudioField { Layout.preferredWidth: 70; text: bd.b ? String(bd.b.min) : ""; enabled: !me.locked; onEditingFinished: { const v = Number(text.replace(",", ".")); if (Number.isFinite(v)) me.set(me.el, bd.base + ".min", v) } }
                    Label { text: "a"; color: me.ui.label }
                    StudioField { Layout.preferredWidth: 70; text: bd.b ? String(bd.b.max) : ""; enabled: !me.locked; onEditingFinished: { const v = Number(text.replace(",", ".")); if (Number.isFinite(v)) me.set(me.el, bd.base + ".max", v) } }
                }
                RowLayout {
                    Layout.fillWidth: true
                    visible: !!bd.b && bd.b.mode === "range" && bd.type === "number"
                    Label { text: "Valor de"; color: me.ui.label }
                    StudioField { Layout.preferredWidth: 70; text: bd.b ? String(bd.b.from) : ""; enabled: !me.locked; onEditingFinished: { const v = Number(text.replace(",", ".")); if (Number.isFinite(v)) me.set(me.el, bd.base + ".from", v) } }
                    Label { text: "a"; color: me.ui.label }
                    StudioField { Layout.preferredWidth: 70; text: bd.b ? String(bd.b.to) : ""; enabled: !me.locked; onEditingFinished: { const v = Number(text.replace(",", ".")); if (Number.isFinite(v)) me.set(me.el, bd.base + ".to", v) } }
                }
                BarColor { ctx: me.ed; target: bd.b && bd.type === "color" && bd.b.mode !== "thresholds" ? me.el : null; path: bd.base + ".from"; label: "Color en el mínimo" }
                BarColor { ctx: me.ed; target: bd.b && bd.type === "color" && bd.b.mode === "range" ? me.el : null; path: bd.base + ".to"; label: "Color en el máximo" }
                Stops { target: bd.b && bd.b.mode !== "range" ? me.el : null; visible: !!bd.b && bd.b.mode !== "range"; path: bd.base + ".stops"; valueKey: "value"; valueType: bd.type }
                Flow {
                    Layout.fillWidth: true; spacing: 10
                    BarFlag { ctx: me.ed; target: me.el; path: bd.base + ".invert"; text: "Invertir" }
                }
                Num { target: bd.b && bd.b.mode === "thresholds" ? me.el : null; path: bd.base + ".hysteresis"; label: "Histéresis"; from: 0; to: 50; decimals: 1; value: bd.b ? bd.b.hysteresis : 0 }
            }
        }
        StudioButton {
            objectName: "barModuleAddBinding"
            text: "Añadir vínculo"; symbol: "plus"; kind: "ghost"
            enabled: !me.locked && !!me.el && !!me.el.bind && me.el.bind.props.length < 16
            onClicked: {
                const key = me.w ? (M.sourcesOf(me.w).map(s => me.numericKeys.find(k => k.split(".")[0] === s)).find(k => k) || "cpu.usage") : "cpu.usage"
                const r = D.rangeOf(key)
                me.set(me.el, "bind.props", me.list(me.el, "bind.props").concat([{target: "opacity", key: key, mode: "range", min: r[0], max: r[1], from: .4, to: 1, invert: false, stops: [], hysteresis: 0}]))
            }
        }
    }
    StudioSection {
        objectName: "barModuleElementActions"
        visible: !!me.el && me.el.kind !== "list"
        title: "Acciones del elemento"
        summary: me.el && M.hasActions(me.el.actions) ? "Con acciones propias" : "Decorativo (el puntero pasa)"
        symbol: "pointer"
        expanded: false
        StudioHint { text: "Sin acciones, el elemento es decorativo y deja pasar el clic al módulo (o a lo que hay debajo). Desactiva una interacción eligiendo «Nada»." }
        Actions { target: me.el }
    }
}
