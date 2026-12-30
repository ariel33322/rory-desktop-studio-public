pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import "BarEngine.js" as E
import "BarFx.js" as F
import "BarData.js" as D
import "StudioStyle.js" as S

// Rory Bar Studio · fase 4 · editor de comportamientos y animaciones.
// Categorías: Estados, Visibilidad, Zonas de activación, Comportamientos,
// Animaciones, Línea de tiempo y Eventos y reglas. Se aplica al elemento
// elegido (barra, contenedor, grupo, módulo, elemento interno o capa) o a la
// barra si no hay ninguno. Todo pasa por el historial normal (deshacer/rehacer);
// los estados temporales en pantalla nunca se guardan.
ColumnLayout {
    id: fe
    required property var ed
    readonly property var store: ed.store
    readonly property var ui: ed.ui
    readonly property var bar: ed.bar
    readonly property var engine: store.fxEngine
    readonly property string cat: ed.category
    readonly property bool shown: cat.indexOf("fx-") === 0
    visible: shown
    Layout.fillWidth: true
    spacing: 12
    // Objeto editado: el elemento elegido o la barra (la capa «Fondo» es la barra).
    readonly property var target: {
        if (!bar) return null
        const n = ed.node
        if (!n || n.kind === "background") return bar
        if (n.type === "cut" || n.kind === "content") return null
        return n
    }
    readonly property bool isBar: !!target && target === bar
    readonly property bool barLevel: cat === "fx-visibility" || cat === "fx-zones" || cat === "fx-rules"
    readonly property string kind: !target ? "" : isBar ? "bar" : target.type === "layer" ? (E.elementWidget(bar, target.id) ? "element" : "layer") : target.type
    readonly property var fx: target ? target.fx ?? null : null
    readonly property var barFx: bar ? bar.fx ?? null : null
    readonly property bool locked: ed.barLocked || (!!target && !!bar && E.isLocked(bar, target.id))
    readonly property var run: engine && bar && target ? engine.runs[engine.keyOf(bar.id, isBar ? "" : target.id)] ?? null : null
    readonly property string targetName: !target ? "" : isBar ? "Barra «" + bar.name + "»" : (ed.typeNames[target.type] || (target.kind ? "Capa" : "Elemento")) + " «" + (target.name || target.id) + "»"
    property int selState: 0
    property int selAnim: 0
    property int selTr: 0
    property int selRule: 0
    property int selZone: 0
    onTargetChanged: { selState = 0; selAnim = 0; selTr = 0 }
    // Las zonas se dibujan mientras se edita su categoría.
    readonly property bool zonesOpen: visible && cat === "fx-zones" && !!bar
    onZonesOpenChanged: store.fxShowZones = zonesOpen ? bar.id : ""
    Component.onDestruction: if (store.fxShowZones !== "") store.fxShowZones = ""

    function setFx(path, value, mergeKey) { if (target) ed.set(target, "fx." + path, value, mergeKey === undefined ? "" : mergeKey) }
    function setBarFx(path, value, mergeKey) { if (bar) store.setPath(bar.id, "fx." + path, value, mergeKey === undefined ? "" : mergeKey) }
    function enable(t, isB) { if (t) store.setPath(t.id, "fx", F.fxDefaults(isB), "") }
    function lookOf() { return target ? (isBar ? bar.appearance : target.appearance ?? null) : null }
    function sizeOf() { return target ? {width: target.width || 0, height: target.height || 0, spacing: target.spacing} : null }
    function copyList(path, obj) { return F.copy(E.getPath(obj || fx, path) || []) }
    function dict(pairs) { const o = {}; for (const p of pairs) o[p[0]] = p[1]; return o }
    function newId(prefix, list) { let id; do id = prefix + Math.random().toString(36).slice(2, 7); while (list.some(x => x.id === id)); return id }

    // Destinatarios para reglas y condiciones (identificadores estables).
    // Fase 5: menús que una regla puede abrir o cerrar (cerrar admite «este menú»).
    function menuRefs(kind) {
        const own = bar && bar.menu && kind === "menu.close" ? [{ref: "@bar", label: "Este menú"}] : []
        const list = (store.menus || []).filter(m => !bar || m.id !== bar.id || kind === "menu.close").map(m => ({ref: m.id, label: "Menú «" + m.name + "»"}))
        return list.length || own.length ? own.concat(list) : [{ref: "", label: "(no hay menús: créalos en Barras › Menús)"}]
    }
    readonly property var barRefs: !bar ? [] : [{ref: "@bar", label: "Esta barra"}].concat(store.bars.filter(b => b.id !== bar.id).map(b => ({ref: b.id, label: "Barra «" + b.name + "»"})))
    readonly property var refOptions: {
        if (!bar) return []
        const out = [{ref: "@bar", label: "Esta barra"}]
        const add = (n, label) => out.push({ref: n.id, label: label})
        E.walk(bar, (n, p, depth) => add(n, "  ".repeat(depth - 1) + (ed.typeNames[n.type] || n.type) + " · " + (n.name || n.id)))
        E.walkElements(bar, (e, p, l, i, w) => add(e, "    " + (w.name || "Módulo") + " › " + (e.name || e.id)))
        E.walkLayers(bar, l => { if (l.kind !== "background" && l.kind !== "content") add(l, "Capa · " + (l.name || l.id)) })
        for (const b of store.bars) if (b.id !== bar.id) {
            out.push({ref: b.id, label: "Barra «" + b.name + "»"})
            E.walk(b, n => { if (n.fx) out.push({ref: b.id + "/" + n.id, label: "  «" + b.name + "» › " + (n.name || n.id)}) })
            E.walkElements(b, e => { if (e.fx) out.push({ref: b.id + "/" + e.id, label: "  «" + b.name + "» › " + (e.name || e.id)}) })
        }
        return out
    }
    function nodeOf(ref) {
        if (!bar) return null
        if (!ref || ref === "@bar" || ref === "self") return bar
        if (ref.indexOf("/") >= 0) { const p = ref.split("/"), b = store.bars.find(x => x.id === p[0]); return b ? (p[1] === "@bar" ? b : E.find(b, p[1])) : null }
        const other = store.bars.find(x => x.id === ref)
        return other || E.find(bar, ref)
    }
    function statesOf(ref) { const n = nodeOf(ref); return [{id: "normal", name: "Normal"}].concat(n && n.fx ? n.fx.states.map(s => ({id: s.id, name: s.name})) : []) }
    function animsOf(ref) { const n = nodeOf(ref); return n && n.fx ? n.fx.anims.map(a => ({id: a.id, name: a.name})) : [] }
    // Hijos que un estado puede ocultar.
    readonly property var children_: {
        if (!target) return []
        if (isBar) return (bar.children || []).map(n => ({id: n.id, name: n.name || n.id})).concat((bar.layers || []).filter(l => l.kind !== "background" && l.kind !== "content").map(l => ({id: l.id, name: "Capa · " + l.name})))
        if (target.type === "widget") return target.elements.map(e => ({id: e.id, name: e.name || e.id}))
        return (target.children || []).map(n => ({id: n.id, name: n.name || n.id}))
    }

    // ------------------------------------------------------------ controles
    component Slider: VisualizerSlider {
        id: sl
        property string path: ""
        property bool barScope: false
        property var obj: barScope ? fe.barFx : fe.fx
        Layout.fillWidth: true
        controller: fe.ed.inputs
        explanation: ""
        enabled: !fe.locked
        visible: !!obj
        value: { const v = obj ? E.getPath(obj, path) : undefined; return typeof v === "number" ? v : from }
        onValueEdited: v => { const x = decimals > 0 ? v : Math.round(v); if (barScope) fe.setBarFx(path, x, "fx/" + path); else fe.setFx(path, x, "fx/" + path) }
    }
    component Toggle: StudioToggle {
        property string path: ""
        property bool barScope: false
        readonly property var obj: barScope ? fe.barFx : fe.fx
        visible: !!obj
        enabled: !fe.locked
        checked: !!obj && E.getPath(obj, path) === true
        onToggled: if (barScope) fe.setBarFx(path, checked); else fe.setFx(path, checked)
    }
    component Choice: ColumnLayout {
        id: ch
        property string label: ""
        property string path: ""
        property bool barScope: false
        property var values: []
        property var names: ({})
        readonly property var obj: barScope ? fe.barFx : fe.fx
        Layout.fillWidth: true
        spacing: 3
        visible: !!obj
        Label { visible: ch.label !== ""; text: ch.label; color: fe.ui.label }
        StudioCombo {
            Layout.fillWidth: true
            enabled: !fe.locked
            model: ch.values.map(v => (ch.names || {})[v] ?? String(v))
            currentIndex: ch.obj ? Math.max(0, ch.values.indexOf(E.getPath(ch.obj, ch.path))) : 0
            onActivated: i => { if (ch.barScope) fe.setBarFx(ch.path, ch.values[i]); else fe.setFx(ch.path, ch.values[i]) }
        }
    }
    // Lista de textos separados por comas (aplicaciones, espacios).
    component ListField: ColumnLayout {
        id: lf
        property string label: ""
        property string path: ""
        property bool numbers: false
        readonly property var obj: fe.barFx
        Layout.fillWidth: true
        visible: !!obj
        Label { text: lf.label; color: fe.ui.label; wrapMode: Text.WordWrap; Layout.fillWidth: true }
        StudioField {
            Layout.fillWidth: true
            enabled: !fe.locked
            text: lf.obj ? (E.getPath(lf.obj, lf.path) || []).join(", ") : ""
            onEditingFinished: {
                const parts = text.split(",").map(x => x.trim()).filter(x => x !== "")
                const list = lf.numbers ? parts.map(x => parseInt(x)).filter(n => n >= 1 && n <= 999) : parts.filter(x => /^[A-Za-z0-9._+ -]{1,120}$/.test(x))
                fe.setBarFx(lf.path, list.slice(0, 64))
            }
        }
    }
    component EasingEdit: ColumnLayout {
        id: ee
        property string path: ""
        property bool barScope: false
        readonly property var obj: barScope ? fe.barFx : fe.fx
        readonly property var e: obj ? E.getPath(obj, path) : null
        Layout.fillWidth: true
        visible: !!e
        spacing: 3
        function put(k, v) { const n = F.copy(e); n[k] = v; if (barScope) fe.setBarFx(path, n, "fx/" + path); else fe.setFx(path, n, "fx/" + path) }
        Label { text: "Curva de interpolación"; color: fe.ui.label }
        StudioCombo {
            Layout.fillWidth: true
            enabled: !fe.locked
            model: F.easings.map(x => F.easingNames[x])
            currentIndex: ee.e ? Math.max(0, F.easings.indexOf(ee.e.type)) : 0
            onActivated: i => ee.put("type", F.easings[i])
        }
        Repeater {
            model: ee.e && ee.e.type === "bezier" ? 4 : 0
            delegate: VisualizerSlider {
                required property int index
                Layout.fillWidth: true
                controller: fe.ed.inputs; explanation: ""
                label: ["X1", "Y1", "X2", "Y2"][index]
                from: index % 2 === 0 ? 0 : -1; to: index % 2 === 0 ? 1 : 2; decimals: 2
                value: ee.e ? ee.e.bezier[index] : 0
                enabled: !fe.locked
                onValueEdited: v => { const b = ee.e.bezier.slice(); b[index] = v; ee.put("bezier", b) }
            }
        }
        VisualizerSlider { visible: !!ee.e && ee.e.type === "spring"; Layout.fillWidth: true; controller: fe.ed.inputs; explanation: ""; label: "Rigidez del resorte"; from: 10; to: 600; value: ee.e ? ee.e.stiffness : 170; enabled: !fe.locked; onValueEdited: v => ee.put("stiffness", Math.round(v)) }
        VisualizerSlider { visible: !!ee.e && ee.e.type === "spring"; Layout.fillWidth: true; controller: fe.ed.inputs; explanation: ""; label: "Amortiguación"; from: 1; to: 60; value: ee.e ? ee.e.damping : 18; enabled: !fe.locked; onValueEdited: v => ee.put("damping", Math.round(v)) }
        VisualizerSlider { visible: !!ee.e && ee.e.type === "step"; Layout.fillWidth: true; controller: fe.ed.inputs; explanation: ""; label: "Pasos"; from: 1; to: 30; value: ee.e ? ee.e.steps : 4; enabled: !fe.locked; onValueEdited: v => ee.put("steps", Math.round(v)) }
        Canvas {   // dibujo de la curva
            Layout.preferredWidth: 120; Layout.preferredHeight: 60
            readonly property string key: JSON.stringify(ee.e) ?? ""
            onKeyChanged: requestPaint()
            onPaint: {
                const c = getContext("2d"); c.reset()
                c.strokeStyle = String(fe.ui.border); c.strokeRect(0.5, 0.5, width - 1, height - 1)
                if (!ee.e) return
                c.strokeStyle = String(fe.ui.accent); c.lineWidth = 2; c.beginPath()
                for (let i = 0; i <= 40; i++) { const t = i / 40, y = F.ease(ee.e, t); const px = t * (width - 8) + 4, py = height - 8 - y * (height - 20) - 4; if (i) c.lineTo(px, py); else c.moveTo(px, py) }
                c.stroke()
            }
        }
    }
    // Elegir entre varias opciones con botones (chips).
    component Chips: Flow {
        id: chips
        property var items: []                   // [{id, name}]
        property var selected: []
        signal toggled(string id, bool on)
        Layout.fillWidth: true
        spacing: 4
        Repeater {
            model: visible ? (chips.items) : []   // fase 6: oculto = sin delegados
            delegate: StudioButton {
                required property var modelData
                readonly property bool on: chips.selected.indexOf(modelData.id) >= 0
                text: modelData.name
                kind: on ? "primary" : "ghost"
                enabled: !fe.locked
                onClicked: chips.toggled(modelData.id, !on)
            }
        }
    }
    // Fila de lista seleccionable con acciones.
    component ListRow: Rectangle {
        id: lr
        property string text: ""
        property string sub: ""
        property bool current: false
        default property alias tools: toolsRow.data
        signal picked()
        Layout.fillWidth: true
        implicitHeight: 38
        radius: 8
        color: current ? fe.ui.selected : hov.hovered ? fe.ui.hover : fe.ui.field
        border.color: current ? S.alpha(fe.ui.accent, .6) : fe.ui.border
        HoverHandler { id: hov }
        TapHandler { onTapped: lr.picked() }
        RowLayout {
            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 4
            spacing: 4
            ColumnLayout {
                Layout.fillWidth: true; spacing: 0
                Text { Layout.fillWidth: true; text: lr.text; color: fe.ui.text; elide: Text.ElideRight; font.pixelSize: S.type.body }
                Text { Layout.fillWidth: true; visible: lr.sub !== ""; text: lr.sub; color: fe.ui.faint; elide: Text.ElideRight; font.pixelSize: S.type.caption }
            }
            Row { id: toolsRow; spacing: 2 }
        }
    }

    // ============================================================ cabecera común
    StudioNotice {
        visible: !!fe.bar && !fe.barLevel && !fe.target
        symbol: "info"; title: "Sin comportamientos aquí"
        text: "Un recorte o la capa de contenido no tienen comportamientos propios. Elige la barra, un contenedor, un módulo, un elemento o una capa."
    }
    // Previsualización y pausa (todas las categorías de comportamiento).
    Rectangle {
        Layout.fillWidth: true
        visible: !!fe.bar
        implicitHeight: pv.implicitHeight + 16
        radius: 10
        color: fe.engine && fe.engine.preview ? S.alpha(fe.ui.accent, .14) : fe.ui.field
        border.color: fe.engine && fe.engine.preview ? fe.ui.accent : fe.ui.border
        ColumnLayout {
            id: pv
            x: 8; y: 8; width: parent.width - 16
            spacing: 4
            RowLayout {
                Layout.fillWidth: true
                Label { Layout.fillWidth: true; text: fe.engine && fe.engine.preview ? "Previsualización activa: los eventos son simulados." : "Comportamientos de: " + (!fe.bar ? "" : fe.barLevel ? "Barra «" + fe.bar.name + "»" : fe.targetName); color: fe.ui.text; font.bold: true; elide: Text.ElideRight }
                StudioButton {
                    objectName: "fxPreviewButton"
                    text: fe.engine && fe.engine.preview ? "Salir de la previsualización" : "Previsualizar"
                    symbol: fe.engine && fe.engine.preview ? "close" : "play"
                    kind: fe.engine && fe.engine.preview ? "primary" : "ghost"
                    onClicked: if (fe.engine.preview) fe.engine.stopPreview(); else fe.engine.startPreview()
                }
            }
            StudioToggle {
                text: "Pausar los comportamientos automáticos mientras editas en el escritorio"
                checked: !!fe.engine && fe.engine.pauseWhileEditing
                onToggled: fe.engine.pauseWhileEditing = checked
            }
            StudioToggle {
                text: "Pausar todos los comportamientos ahora"
                checked: !!fe.engine && fe.engine.manualPause
                onToggled: fe.engine.manualPause = checked
            }
            Repeater {
                model: visible ? (fe.engine && fe.bar ? fe.engine.notes.concat(fe.engine.missingRefs(fe.bar)) : []) : []   // fase 6: oculto = sin delegados
                delegate: Label { required property string modelData; Layout.fillWidth: true; text: "• " + modelData; color: fe.ui.danger; wrapMode: Text.WordWrap }
            }
        }
    }
    // Sin comportamientos todavía.
    StudioNotice {
        objectName: "fxEnableNotice"
        visible: !!fe.bar && (fe.barLevel ? !fe.barFx : (!!fe.target && !fe.fx))
        symbol: "sparkle"
        title: "Sin comportamientos"
        text: (fe.barLevel ? "La barra «" + (fe.bar ? fe.bar.name : "") + "»" : fe.targetName) + " se comporta como siempre. Añádelos para crear estados, animaciones, visibilidad avanzada o reglas. Nada cambia hasta que configures algo."
        StudioButton {
            objectName: "fxEnableButton"
            text: "Añadir comportamientos"; symbol: "plus"; kind: "primary"
            enabled: !fe.locked
            onClicked: fe.barLevel ? fe.enable(fe.bar, true) : fe.enable(fe.target, fe.isBar)
        }
    }

    // ============================================================ Estados
    StudioSection {
        objectName: "fxStates"
        visible: fe.cat === "fx-states" && !!fe.fx
        title: "Estados"
        summary: fe.fx ? fe.fx.states.length + (fe.fx.states.length === 1 ? " estado" : " estados") + " además de Normal" : ""
        symbol: "sparkle"
        Label { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: fe.ui.muted; text: "«Normal» es el diseño. Cada estado cambia solo las propiedades que marques. «Hover» y «Presionado» se activan solos con el puntero." }
        Repeater {
            model: visible ? (fe.fx ? fe.fx.states : []) : []   // fase 6: oculto = sin delegados
            delegate: ListRow {
                id: sr
                required property var modelData
                required property int index
                text: modelData.name
                sub: Object.keys(modelData.props).map(k => F.channels[k] ? F.channels[k].name : k).join(", ") || "Sin cambios todavía"
                current: fe.selState === index
                onPicked: fe.selState = index
                StudioToolButton { text: "▶"; Accessible.name: "Probar este estado"; enabled: !!fe.run
                    onClicked: { if (!fe.engine.preview) fe.engine.startPreview(); fe.run.setManual(fe.run.state === sr.modelData.id ? "" : sr.modelData.id) } }
                StudioToolButton { text: "⧉"; Accessible.name: "Duplicar"; enabled: !fe.locked && !!fe.fx && fe.fx.states.length < F.limits.states
                    onClicked: { const l = fe.copyList("states"); const c = F.copy(sr.modelData); c.id = fe.newId("st", l); c.name = (c.name + " (copia)").slice(0, 60); l.splice(sr.index + 1, 0, c); fe.setFx("states", l) } }
                StudioToolButton { text: "×"; Accessible.name: "Eliminar estado"; enabled: !fe.locked
                    onClicked: {
                        const id = sr.modelData.id
                        const l = fe.copyList("states").filter(s => s.id !== id)
                        const n = F.copy(fe.fx); n.states = l
                        n.transitions = n.transitions.filter(t => t.from !== id && t.to !== id)
                        if (n.initial === id) n.initial = "normal"
                        fe.store.setPath(fe.target.id, "fx", n, "")
                        fe.selState = 0
                    }
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            StudioCombo { id: example; Layout.fillWidth: true; enabled: !fe.locked; model: F.stateExamples.map(s => s.name) }
            StudioButton {
                objectName: "fxAddState"
                text: "Añadir estado"; symbol: "plus"; kind: "ghost"
                enabled: !fe.locked && !!fe.fx && fe.fx.states.length < F.limits.states
                onClicked: {
                    const ex = F.stateExamples[example.currentIndex], l = fe.copyList("states")
                    const id = ex.id !== "custom" && !l.some(s => s.id === ex.id) ? ex.id : fe.newId("st", l)
                    const props = {}
                    for (const k in ex.props) if (F.channelsFor(fe.kind).indexOf(k) >= 0) props[k] = ex.props[k]
                    l.push({id: id, name: ex.name.replace(/ \(.*\)$/, ""), props: props, hide: []})
                    fe.setFx("states", l); fe.selState = l.length - 1
                }
            }
        }
        Choice { label: "Estado inicial"; path: "initial"; values: fe.fx ? ["normal"].concat(fe.fx.states.map(s => s.id)) : []; names: fe.fx ? Object.assign({normal: "Normal"}, fe.dict(fe.fx.states.map(s => [s.id, s.name]))) : ({}) }
        Toggle { visible: !fe.isBar && !!fe.fx; path: "inherit"; text: "Heredar los estados del elemento superior (si tiene uno con el mismo nombre)" }
    }
    StudioSection {
        id: stateSec
        objectName: "fxStateProps"
        readonly property var st: fe.fx && fe.selState < fe.fx.states.length ? fe.fx.states[fe.selState] : null
        readonly property string base: "states." + fe.selState
        visible: fe.cat === "fx-states" && !!st
        title: st ? "Estado «" + st.name + "»" : ""
        symbol: "sliders"
        StudioField {
            Layout.fillWidth: true
            enabled: !fe.locked
            text: stateSec.st ? stateSec.st.name : ""
            onEditingFinished: if (stateSec.st && text.trim() && text !== stateSec.st.name) fe.setFx(stateSec.base + ".name", text.trim().slice(0, 60))
        }
        Label { text: "Identificador: " + (stateSec.st ? stateSec.st.id : ""); color: fe.ui.faint; font.pixelSize: S.type.caption }
        Repeater {
            model: visible ? (stateSec.st ? F.channelsFor(fe.kind) : []) : []   // fase 6: oculto = sin delegados
            delegate: ColumnLayout {
                id: cr
                required property string modelData
                readonly property var c: F.channels[modelData]
                readonly property bool used: !!stateSec.st && stateSec.st.props[modelData] !== undefined
                readonly property var val: used ? stateSec.st.props[modelData] : undefined
                Layout.fillWidth: true
                spacing: 2
                function put(v) { const p = F.copy(stateSec.st.props); if (v === undefined) delete p[cr.modelData]; else p[cr.modelData] = v; fe.setFx(stateSec.base + ".props", p, "fx/state/" + cr.modelData) }
                StudioToggle {
                    text: cr.c.name
                    enabled: !fe.locked
                    checked: cr.used
                    onToggled: {
                        if (!checked) { cr.put(undefined); return }
                        const d = F.designValue(cr.modelData, fe.lookOf(), fe.sizeOf())
                        cr.put(d !== null && d !== undefined && d !== 0 ? d : cr.c.type === "color" ? "#e94978" : cr.c.type === "disc" ? cr.c.values[0] : cr.c.rest !== undefined ? cr.c.rest : cr.modelData === "width" ? 200 : cr.modelData === "height" ? 40 : 0)
                    }
                }
                VisualizerSlider {
                    Layout.fillWidth: true
                    visible: cr.used && cr.c.type === "num"
                    controller: fe.ed.inputs; explanation: ""
                    label: cr.c.name
                    from: cr.c.range ? Math.max(cr.c.range[0], -1000) : 0; to: cr.c.range ? Math.min(cr.c.range[1], cr.modelData === "scale" ? 4 : 2000) : 1
                    decimals: cr.c.decimals || 0; suffix: cr.c.unit || ""
                    value: typeof cr.val === "number" ? cr.val : 0
                    enabled: !fe.locked
                    onValueEdited: v => cr.put(cr.c.decimals ? v : Math.round(v))
                }
                BarColorField {
                    Layout.fillWidth: true
                    visible: cr.used && cr.c.type === "color"
                    label: ""
                    store: fe.store; controller: fe.ed.inputs; colors: fe.ed.colors
                    enabled: !fe.locked
                    contextKey: "fx/state/" + cr.modelData
                    value: typeof cr.val === "string" ? cr.val : "#ffffff"
                    onPicked: v => { if (/^#[0-9a-f]{6}$/i.test(v)) cr.put(v) }
                }
                StudioCombo {
                    Layout.fillWidth: true
                    visible: cr.used && cr.c.type === "disc"
                    enabled: !fe.locked
                    readonly property var vals: cr.c.values || []
                    model: vals.map(x => ({rect: "Rectángulo", ellipse: "Elipse", polygon: "Polígono", star: "Estrella", triangle: "Triángulo", diamond: "Rombo",
                        row: "En fila", column: "En columna", manual: "Libre", horizontal: "Horizontal", vertical: "Vertical"})[x] ?? (x === true ? "Sí" : x === false ? "No" : String(x)))
                    currentIndex: Math.max(0, vals.indexOf(cr.val))
                    onActivated: i => cr.put(vals[i])
                }
            }
        }
        Label { visible: fe.children_.length > 0; text: "Ocultar en este estado"; color: fe.ui.label; font.bold: true }
        Chips {
            items: fe.children_
            selected: stateSec.st ? stateSec.st.hide : []
            onToggled: (id, on) => { const h = stateSec.st.hide.filter(x => x !== id); if (on) h.push(id); fe.setFx(stateSec.base + ".hide", h) }
        }
    }
    StudioSection {
        objectName: "fxShowIn"
        visible: fe.cat === "fx-states" && !!fe.fx && !fe.isBar
        title: "Mostrar solo en ciertos estados"
        summary: fe.fx && fe.fx.showIn.states.length ? fe.fx.showIn.states.length + " estados" : "Siempre"
        symbol: "eye"
        expanded: false
        Choice { label: "Estados de"; path: "showIn.scope"; values: ["bar", "parent"]; names: ({bar: "La barra", parent: "El elemento superior"}) }
        Chips {
            readonly property var scopeStates: !fe.fx ? [] : fe.statesOf(fe.fx.showIn.scope === "bar" ? "@bar" : fe.parentRef)
            items: scopeStates
            selected: fe.fx ? fe.fx.showIn.states : []
            onToggled: (id, on) => { const l = fe.fx.showIn.states.filter(x => x !== id); if (on) l.push(id); fe.setFx("showIn.states", l) }
        }
        StudioHint { text: "Sin ninguno marcado se ve siempre. Útil para islas: contenido distinto en compacto, intermedio y expandido (aparece con la transición del estado)." }
    }
    readonly property string parentRef: { if (!bar || !target || isBar) return "@bar"; const p = E.parentOf(bar, target.id); return !p || p === bar ? "@bar" : p.id }

    // ============================================================ Visibilidad
    StudioSection {
        objectName: "fxVisibility"
        visible: fe.cat === "fx-visibility" && !!fe.barFx
        title: "Visibilidad"
        summary: fe.barFx ? F.visibilityNames[fe.barFx.visibility.mode] : ""
        symbol: "eye"
        Choice { objectName: "fxVisMode"; label: "Modo"; barScope: true; path: "visibility.mode"; values: F.visibilityModes; names: F.visibilityNames }
        readonly property string mode: fe.barFx ? fe.barFx.visibility.mode : "always"
        id: visSec
        ListField { visible: visSec.mode === "apps"; label: "Aplicaciones (clases separadas por comas)"; path: "visibility.apps" }
        ListField { visible: visSec.mode === "workspaces"; label: "Espacios de trabajo (números separados por comas)"; path: "visibility.workspaces"; numbers: true }
        Chips {
            visible: visSec.mode === "monitors"
            items: Quickshell.screens.map(s => ({id: s.name, name: s.name}))
            selected: fe.barFx ? fe.barFx.visibility.monitors : []
            onToggled: (id, on) => { const l = fe.barFx.visibility.monitors.filter(x => x !== id); if (on) l.push(id); fe.setBarFx("visibility.monitors", l) }
        }
        Toggle { visible: visSec.mode === "manual" && !!fe.barFx; barScope: true; path: "visibility.initial"; text: "Visible al empezar" }
        Loader {
            Layout.fillWidth: true
            active: visSec.mode === "rules" && !!fe.barFx
            sourceComponent: BarFxConds { fe: fe; group: fe.barFx.visibility.rule; onChanged: g => fe.setBarFx("visibility.rule", g) }
        }
        StudioHint {
            text: ({always: "Como hasta ahora.", autohide: "Se oculta al salir el puntero y aparece desde sus zonas de activación (por defecto, una franja de 2 px en su borde).",
                proximity: "Aparece al acercar el puntero a su sitio (zona alrededor de la barra).", hover: "Aparece al pasar el puntero por donde está.",
                click: "Aparece al hacer clic en una zona de activación.", smart: "Se oculta cuando una ventana ocupa su sitio; vuelve cuando deja de estorbar.",
                desktop: "Solo cuando el espacio activo no tiene ventanas.", events: "Solo mientras una regla la muestra (p. ej. «mostrar 5 s al cambiar el volumen»).",
                manual: "Solo cambia con acciones, señales o reglas.", rules: "Visible mientras se cumplan las condiciones."})[visSec.mode] ?? ""
        }
    }
    StudioSection {
        objectName: "fxVisTiming"
        visible: fe.cat === "fx-visibility" && !!fe.barFx
        title: "Tiempos y animación"
        symbol: "clock"
        Slider { barScope: true; path: "visibility.showDelay"; label: "Retraso de aparición"; from: 0; to: 3000; suffix: " ms" }
        Slider { barScope: true; path: "visibility.hideDelay"; label: "Retraso de ocultación"; from: 0; to: 5000; suffix: " ms" }
        Slider { barScope: true; path: "visibility.minVisible"; label: "Tiempo mínimo visible"; from: 0; to: 5000; suffix: " ms" }
        Choice { label: "Animación al ocultar y mostrar"; barScope: true; path: "visibility.anim.kind"; values: F.hideAnims; names: F.hideAnimNames }
        Slider { barScope: true; path: "visibility.anim.duration"; label: "Duración"; from: 0; to: 1500; suffix: " ms" }
        EasingEdit { barScope: true; path: "visibility.anim.easing" }
    }
    StudioSection {
        objectName: "fxSmart"
        visible: fe.cat === "fx-visibility" && !!fe.barFx && fe.barFx.visibility.mode === "smart"
        title: "Ocultación inteligente"
        symbol: "window"
        Choice { label: "Ventanas que cuentan"; barScope: true; path: "visibility.smart.scope"; values: ["any", "active"]; names: ({any: "Cualquier ventana del espacio activo", active: "Solo la ventana activa"}) }
        Toggle { barScope: true; path: "visibility.smart.floating"; text: "Contar también las ventanas flotantes" }
        Toggle { barScope: true; path: "visibility.smart.emptyShow"; text: "Mostrarla siempre con el espacio de trabajo vacío" }
        Slider { barScope: true; path: "visibility.smart.tolerance"; label: "Tolerancia de solapamiento"; from: 0; to: 60; suffix: " px" }
        Slider { barScope: true; path: "visibility.smart.delay"; label: "Esperar antes de ocultar"; from: 0; to: 3000; suffix: " ms" }
        ListField { label: "Mantener visible con estas aplicaciones"; path: "visibility.smart.keepApps" }
        StudioHint { text: "Con histéresis: un retraso, 0,7 s sin reaccionar tras cada cambio propio y un freno si la geometría la hace parpadear. Hyprland no avisa al mover ventanas flotantes: se releen cada 1,5 s solo si hay alguna." }
    }
    StudioSection {
        objectName: "fxExceptions"
        visible: fe.cat === "fx-visibility" && !!fe.barFx
        title: "Excepciones, espacio y nivel"
        symbol: "settings"
        expanded: false
        Choice { label: "Con una ventana en pantalla completa"; barScope: true; path: "visibility.exceptions.fullscreen"; values: F.exceptionModes; names: F.exceptionNames }
        Choice { label: "Con la ventana activa maximizada"; barScope: true; path: "visibility.exceptions.maximized"; values: F.exceptionModes; names: F.exceptionNames }
        Choice { label: "Con la ventana activa flotante"; barScope: true; path: "visibility.exceptions.floating"; values: F.exceptionModes; names: F.exceptionNames }
        ListField { label: "Ocultar con estas aplicaciones activas"; path: "visibility.exceptions.apps" }
        Toggle { visible: !!fe.barFx && fe.bar.reserve; barScope: true; path: "visibility.keepSpace"; text: "Conservar el espacio reservado mientras está oculta" }
        Label { visible: !!fe.bar && !fe.bar.reserve; Layout.fillWidth: true; wrapMode: Text.WordWrap; color: fe.ui.muted; text: "La barra no reserva espacio (categoría Ventanas)." }
        ColumnLayout {
            Layout.fillWidth: true
            Label { text: "Nivel respecto a las ventanas"; color: fe.ui.label }
            StudioCombo {
                Layout.fillWidth: true
                enabled: !fe.locked
                readonly property var vals: ["below", "above", "top"]
                model: ["Detrás de las ventanas", "Delante de las ventanas", "Encima de todo (también de pantalla completa)"]
                currentIndex: fe.bar ? Math.max(0, vals.indexOf(fe.bar.stacking)) : 1
                onActivated: i => fe.store.setPath(fe.bar.id, "stacking", vals[i], "")
            }
        }
        StudioHint { text: "Wayland (layer-shell) solo permite capas completas: detrás de todas las ventanas, delante o encima de todo. No se puede colocar una barra entre dos ventanas concretas." }
    }

    // ============================================================ Zonas
    StudioSection {
        objectName: "fxZones"
        visible: fe.cat === "fx-zones" && !!fe.barFx
        title: "Zonas de activación"
        summary: fe.barFx ? (fe.barFx.zones.length ? fe.barFx.zones.length + " zonas" : "La implícita del modo") : ""
        symbol: "overlay"
        Label { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: fe.ui.muted
            text: "Mientras editas esta categoría, las zonas se dibujan en la pantalla (rosa). En uso normal son invisibles y solo existen cuando la barra las necesita. Sin zonas propias se usa la del modo (franja de 2 px en su borde o un margen alrededor)." }
        Repeater {
            model: visible ? (fe.barFx ? fe.barFx.zones : []) : []   // fase 6: oculto = sin delegados
            delegate: ListRow {
                id: zr
                required property var modelData
                required property int index
                text: F.zoneNames[modelData.kind]
                sub: modelData.activation === "click" ? "Con clic" : "Al pasar el puntero · " + modelData.dwell + " ms"
                current: fe.selZone === index
                onPicked: fe.selZone = index
                StudioToolButton { text: "×"; Accessible.name: "Quitar zona"; enabled: !fe.locked; onClicked: { const l = fe.copyList("zones", fe.barFx); l.splice(zr.index, 1); fe.setBarFx("zones", l); fe.selZone = 0 } }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            StudioCombo { id: zoneKind; Layout.fillWidth: true; enabled: !fe.locked; model: F.zoneKinds.map(k => F.zoneNames[k]) }
            StudioButton {
                objectName: "fxAddZone"
                text: "Añadir zona"; symbol: "plus"; kind: "ghost"
                enabled: !fe.locked && !!fe.barFx && fe.barFx.zones.length < F.limits.zones
                onClicked: { const l = fe.copyList("zones", fe.barFx); const z = F.zoneDefaults(F.zoneKinds[zoneKind.currentIndex], fe.bar.placement === "edge" ? fe.bar.edge : "bottom"); z.id = fe.newId("z", l); l.push(z); fe.setBarFx("zones", l); fe.selZone = l.length - 1 }
            }
        }
    }
    StudioSection {
        id: zoneSec
        objectName: "fxZone"
        readonly property var zn: fe.barFx && fe.selZone < fe.barFx.zones.length ? fe.barFx.zones[fe.selZone] : null
        readonly property string base: "zones." + fe.selZone
        visible: fe.cat === "fx-zones" && !!zn
        title: zn ? F.zoneNames[zn.kind] : ""
        symbol: "sliders"
        Choice { label: "Tipo"; barScope: true; path: zoneSec.base + ".kind"; values: F.zoneKinds; names: F.zoneNames }
        Choice { visible: !!zoneSec.zn && zoneSec.zn.kind === "edge"; label: "Borde"; barScope: true; path: zoneSec.base + ".edge"; values: ["top", "bottom", "left", "right"]; names: ({top: "Superior", bottom: "Inferior", left: "Izquierdo", right: "Derecho"}) }
        Choice { visible: !!zoneSec.zn && zoneSec.zn.kind === "corner"; label: "Esquina"; barScope: true; path: zoneSec.base + ".corner"; values: F.corners; names: ({"top-left": "Superior izquierda", "top-right": "Superior derecha", "bottom-left": "Inferior izquierda", "bottom-right": "Inferior derecha"}) }
        Slider { visible: !!zoneSec.zn && (zoneSec.zn.kind === "edge" || zoneSec.zn.kind === "corner"); barScope: true; path: zoneSec.base + ".size"; label: "Grosor"; from: 1; to: 40; suffix: " px" }
        Slider { visible: !!zoneSec.zn && zoneSec.zn.kind === "edge"; barScope: true; path: zoneSec.base + ".length"; label: "Longitud (0 = todo el borde)"; from: 0; to: 3840; suffix: " px" }
        Slider { visible: !!zoneSec.zn && zoneSec.zn.kind === "edge"; barScope: true; path: zoneSec.base + ".offset"; label: "Desplazamiento"; from: -1920; to: 1920; suffix: " px" }
        Slider { visible: !!zoneSec.zn && (zoneSec.zn.kind === "rect" || zoneSec.zn.kind === "circle"); barScope: true; path: zoneSec.base + ".x"; label: "X"; from: 0; to: 3840; suffix: " px" }
        Slider { visible: !!zoneSec.zn && (zoneSec.zn.kind === "rect" || zoneSec.zn.kind === "circle"); barScope: true; path: zoneSec.base + ".y"; label: "Y"; from: 0; to: 2160; suffix: " px" }
        Slider { visible: !!zoneSec.zn && (zoneSec.zn.kind === "rect" || zoneSec.zn.kind === "circle"); barScope: true; path: zoneSec.base + ".width"; label: "Ancho"; from: 1; to: 3840; suffix: " px" }
        Slider { visible: !!zoneSec.zn && (zoneSec.zn.kind === "rect" || zoneSec.zn.kind === "circle"); barScope: true; path: zoneSec.base + ".height"; label: "Alto"; from: 1; to: 2160; suffix: " px" }
        ColumnLayout {
            Layout.fillWidth: true
            visible: !!zoneSec.zn && zoneSec.zn.kind === "custom"
            Label { text: "Puntos (x,y; x,y; …) en píxeles de la pantalla"; color: fe.ui.label }
            StudioField {
                Layout.fillWidth: true
                enabled: !fe.locked
                text: zoneSec.zn ? zoneSec.zn.points.map(p => p[0] + "," + p[1]).join("; ") : ""
                onEditingFinished: {
                    const pts = text.split(";").map(s => s.split(",").map(x => Number(x.trim()))).filter(p => p.length === 2 && p.every(Number.isFinite)).slice(0, 32)
                    if (pts.length >= 3) fe.setBarFx(zoneSec.base + ".points", pts)
                }
            }
        }
        Slider { visible: !!zoneSec.zn && zoneSec.zn.kind === "proximity"; barScope: true; path: zoneSec.base + ".distance"; label: "Distancia de activación"; from: 1; to: 300; suffix: " px" }
        ColumnLayout {
            Layout.fillWidth: true
            visible: !!zoneSec.zn && zoneSec.zn.kind === "bar"
            Label { text: "Barra que la activa (puntero encima de ella)"; color: fe.ui.label }
            StudioCombo {
                Layout.fillWidth: true
                enabled: !fe.locked
                readonly property var others: fe.store.bars.filter(b => !fe.bar || b.id !== fe.bar.id)
                model: others.map(b => b.name)
                currentIndex: zoneSec.zn ? Math.max(0, others.findIndex(b => b.id === zoneSec.zn.bar)) : 0
                onActivated: i => fe.setBarFx(zoneSec.base + ".bar", others[i].id)
            }
        }
        Choice { visible: !!zoneSec.zn && zoneSec.zn.kind !== "bar"; label: "Activación"; barScope: true; path: zoneSec.base + ".activation"; values: ["hover", "click"]; names: ({hover: "Al pasar el puntero", click: "Con clic"}) }
        Slider { visible: !!zoneSec.zn && zoneSec.zn.activation === "hover"; barScope: true; path: zoneSec.base + ".dwell"; label: "Tiempo de permanencia"; from: 0; to: 2000; suffix: " ms" }
        Slider { visible: !!zoneSec.zn && zoneSec.zn.activation === "hover"; barScope: true; path: zoneSec.base + ".sensitivity"; label: "Sensibilidad (movimiento mínimo dentro de la zona)"; from: 0; to: 60; suffix: " px" }
    }

    // ============================================================ Comportamientos
    StudioSection {
        objectName: "fxPointer"
        visible: fe.cat === "fx-behaviors" && !!fe.fx
        title: "Puntero"
        symbol: "pointer"
        Toggle { path: "pointer.hover"; text: "Usar el estado «Hover» (si existe) con el puntero encima" }
        Slider { path: "pointer.hoverPriority"; label: "Prioridad del hover"; from: 0; to: 100 }
        Toggle { path: "pointer.pressed"; text: "Usar el estado «Presionado» (si existe) al pulsar" }
        Slider { path: "pointer.pressedPriority"; label: "Prioridad de presionado"; from: 0; to: 100 }
        StudioHint { text: "Prioridades: manual 100 · excepciones 60 · eventos y reglas (la suya) · presionado 35 · hover 30 · herencia 10 · inicial 0. A igual prioridad gana la más reciente." }
    }
    StudioSection {
        objectName: "fxTransitions"
        visible: fe.cat === "fx-behaviors" && !!fe.fx
        title: "Transiciones entre estados"
        summary: fe.fx ? (fe.fx.transitions.length ? fe.fx.transitions.length + " transiciones" : "Predeterminada: 240 ms, suave") : ""
        symbol: "motion"
        Repeater {
            model: visible ? (fe.fx ? fe.fx.transitions : []) : []   // fase 6: oculto = sin delegados
            delegate: ListRow {
                id: tr
                required property var modelData
                required property int index
                text: (modelData.from === "*" ? "Cualquiera" : F.stateName(fe.fx, modelData.from)) + " → " + (modelData.to === "*" ? "Cualquiera" : F.stateName(fe.fx, modelData.to))
                sub: modelData.duration + " ms · " + F.easingNames[modelData.easing.type] + (modelData.reverse === "auto" ? " · también a la inversa" : "")
                current: fe.selTr === index
                onPicked: fe.selTr = index
                StudioToolButton { text: "×"; Accessible.name: "Quitar transición"; enabled: !fe.locked; onClicked: { const l = fe.copyList("transitions"); l.splice(tr.index, 1); fe.setFx("transitions", l); fe.selTr = 0 } }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            readonly property var opts: fe.fx ? ["*", "normal"].concat(fe.fx.states.map(s => s.id)) : []
            readonly property var labels: fe.fx ? ["Cualquiera", "Normal"].concat(fe.fx.states.map(s => s.name)) : []
            id: trAdd
            StudioCombo { id: trFrom; Layout.fillWidth: true; model: trAdd.labels; enabled: !fe.locked }
            Label { text: "→"; color: fe.ui.label }
            StudioCombo { id: trTo; Layout.fillWidth: true; model: trAdd.labels; enabled: !fe.locked }
            StudioButton {
                text: "Añadir"; symbol: "plus"; kind: "ghost"
                enabled: !fe.locked && !!fe.fx && fe.fx.transitions.length < F.limits.transitions
                onClicked: { const l = fe.copyList("transitions"); const t = F.transitionDefaults(trAdd.opts[trFrom.currentIndex], trAdd.opts[trTo.currentIndex]); t.id = fe.newId("tr", l); l.push(t); fe.setFx("transitions", l); fe.selTr = l.length - 1 }
            }
        }
    }
    StudioSection {
        id: trSec
        objectName: "fxTransition"
        readonly property var t: fe.fx && fe.selTr < fe.fx.transitions.length ? fe.fx.transitions[fe.selTr] : null
        readonly property string base: "transitions." + fe.selTr
        visible: fe.cat === "fx-behaviors" && !!t
        title: "Transición elegida"
        symbol: "sliders"
        Slider { path: trSec.base + ".duration"; label: "Duración"; from: 0; to: 3000; suffix: " ms" }
        Slider { path: trSec.base + ".delay"; label: "Retraso"; from: 0; to: 2000; suffix: " ms" }
        EasingEdit { path: trSec.base + ".easing" }
        Choice { label: "Animación durante la transición"; path: trSec.base + ".anim"; values: fe.fx ? [""].concat(fe.fx.anims.map(a => a.id)) : [""]; names: fe.fx ? Object.assign({"": "Ninguna"}, fe.dict(fe.fx.anims.map(a => [a.id, a.name]))) : ({}) }
        Choice { label: "Contenido"; path: trSec.base + ".order"; values: F.orders; names: F.orderNames }
        Slider { path: trSec.base + ".stagger"; label: "Aparición escalonada del contenido (por elemento)"; from: 0; to: 400; suffix: " ms" }
        Choice { label: "Transición inversa"; path: trSec.base + ".reverse"; values: ["auto", "own"]; names: ({auto: "Reutilizar esta (en sentido contrario)", own: "Configurarla aparte"}) }
        StudioHint { text: "Si se interrumpe, la siguiente transición empieza desde el valor que se ve en ese momento: sin saltos ni reinicios." }
    }
    StudioSection {
        objectName: "fxMagnify"
        visible: fe.cat === "fx-behaviors" && !!fe.fx && (fe.kind === "container" || fe.kind === "group" || (fe.kind === "element" && fe.target.kind === "list"))
        title: "Ampliación tipo dock"
        summary: fe.fx && fe.fx.magnify.enabled ? F.magnifyModeNames[fe.fx.magnify.mode] : "Desactivada"
        symbol: "expand"
        Toggle { objectName: "fxMagnifyToggle"; path: "magnify.enabled"; text: "Ampliar los elementos al acercar el puntero" }
        Choice { label: "Modo"; path: "magnify.mode"; values: F.magnifyModes; names: F.magnifyModeNames }
        Slider { path: "magnify.max"; label: "Tamaño máximo"; from: 1; to: 3; decimals: 2; suffix: "×" }
        Slider { path: "magnify.radius"; label: "Radio de influencia"; from: 20; to: 400; suffix: " px" }
        Slider { path: "magnify.count"; label: "Elementos afectados a cada lado"; from: 0; to: 8 }
        Choice { label: "Curva de ampliación"; path: "magnify.curve"; values: F.curves; names: F.curveNames }
        Slider { path: "magnify.response"; label: "Velocidad de respuesta (suavizado)"; from: 2; to: 40 }
        Slider { path: "magnify.lift"; label: "Elevación"; from: 0; to: 40; suffix: " px" }
        Toggle { path: "magnify.background"; text: "Adaptar el fondo del contenedor a lo que crecen" }
        StudioHint { text: "El puntero se compara con la disposición sin ampliar: el elemento señalado no cambia mientras crecen sus vecinos. Crecen hacia fuera de la barra." }
    }
    StudioSection {
        objectName: "fxAudio"
        visible: fe.cat === "fx-behaviors" && !!fe.fx && fe.kind !== "module"
        title: "Reactivo al audio"
        summary: fe.fx ? (fe.fx.audio.length ? fe.fx.audio.length + " vínculos" : "Ninguno") : ""
        symbol: "wave"
        expanded: false
        Label { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: fe.ui.muted; text: "Usa la captura del visualizador de audio existente (no inicia otra). Si el visualizador está apagado no hay datos y todo vuelve suavemente a su estado." }
        Repeater {
            model: visible ? (fe.fx ? fe.fx.audio : []) : []   // fase 6: oculto = sin delegados
            delegate: ColumnLayout {
                id: ab
                required property var modelData
                required property int index
                readonly property string base: "audio." + index
                Layout.fillWidth: true
                RowLayout {
                    Layout.fillWidth: true
                    Label { Layout.fillWidth: true; text: F.channels[ab.modelData.prop].name; color: fe.ui.text; font.bold: true }
                    StudioToolButton { text: "×"; Accessible.name: "Quitar vínculo"; enabled: !fe.locked; onClicked: { const l = fe.copyList("audio"); l.splice(ab.index, 1); fe.setFx("audio", l) } }
                }
                Choice { label: "Banda"; path: ab.base + ".band"; values: F.bands; names: F.bandNames }
                Slider { path: ab.base + ".sensitivity"; label: "Sensibilidad"; from: .1; to: 6; decimals: 1 }
                Slider { path: ab.base + ".smoothing"; label: "Suavizado"; from: 0; to: .98; decimals: 2 }
                Slider { visible: ab.modelData.prop !== "color"; path: ab.base + ".min"; label: "Valor sin sonido"; from: F.channels[ab.modelData.prop].range ? Math.max(-200, F.channels[ab.modelData.prop].range[0]) : 0; to: F.channels[ab.modelData.prop].range ? Math.min(200, F.channels[ab.modelData.prop].range[1]) : 1; decimals: 2 }
                Slider { visible: ab.modelData.prop !== "color"; path: ab.base + ".max"; label: "Valor con sonido fuerte"; from: F.channels[ab.modelData.prop].range ? Math.max(-200, F.channels[ab.modelData.prop].range[0]) : 0; to: F.channels[ab.modelData.prop].range ? Math.min(200, F.channels[ab.modelData.prop].range[1]) : 1; decimals: 2 }
                BarColorField { visible: ab.modelData.prop === "color"; Layout.fillWidth: true; label: "Color en silencio"; store: fe.store; controller: fe.ed.inputs; colors: fe.ed.colors; contextKey: "fx/audio/a" + ab.index
                    value: ab.modelData.color; onPicked: v => { if (/^#[0-9a-f]{6}$/i.test(v)) fe.setFx(ab.base + ".color", v) } }
                BarColorField { visible: ab.modelData.prop === "color"; Layout.fillWidth: true; label: "Color con sonido"; store: fe.store; controller: fe.ed.inputs; colors: fe.ed.colors; contextKey: "fx/audio/b" + ab.index
                    value: ab.modelData.color2; onPicked: v => { if (/^#[0-9a-f]{6}$/i.test(v)) fe.setFx(ab.base + ".color2", v) } }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            StudioCombo { id: audioProp; Layout.fillWidth: true; enabled: !fe.locked; readonly property var props: ["scale", "opacity", "neon", "color", "dy", "dx", "rotation", "radius", "strokeWidth", "shadow", "blur"].filter(p => F.channelsFor(fe.kind).indexOf(p) >= 0); model: props.map(p => F.channels[p].name) }
            StudioButton { text: "Añadir"; symbol: "plus"; kind: "ghost"; enabled: !fe.locked && !!fe.fx && fe.fx.audio.length < F.limits.audio
                onClicked: { const l = fe.copyList("audio"); l.push(F.audioDefaults(audioProp.props[audioProp.currentIndex])); fe.setFx("audio", l) } }
        }
    }
    StudioSection {
        objectName: "fxBarOptions"
        visible: fe.cat === "fx-behaviors" && fe.isBar && !!fe.fx
        title: "Barra: fotogramas y crecimiento"
        symbol: "taskbar"
        Choice { label: "Límite de fotogramas de sus animaciones"; path: "fps"; values: [30, 60]; names: ({30: "30 FPS (recomendado)", 60: "60 FPS"}) }
        Choice { label: "Crecer en horizontal desde"; path: "anchorX"; values: ["auto", "start", "center", "end"]; names: ({auto: "Automático (según su posición)", start: "La izquierda", center: "El centro", end: "La derecha"}) }
        Choice { label: "Crecer en vertical desde"; path: "anchorY"; values: ["auto", "start", "center", "end"]; names: ({auto: "Automático (según su posición)", start: "Arriba", center: "El centro", end: "Abajo"}) }
        StudioHint { text: "La superficie se crea con el tamaño máximo de sus estados y la barra se anima dentro: no se reconfigura en cada fotograma." }
    }
    StudioSection {
        objectName: "fxTemplates"
        visible: fe.cat === "fx-behaviors" && !!fe.fx
        title: "Plantillas de comportamiento"
        summary: fe.store.fxTemplates.filter(t => t.kind === "behavior").length + " guardadas"
        symbol: "save"
        expanded: false
        RowLayout {
            Layout.fillWidth: true
            StudioField { id: behName; Layout.fillWidth: true; placeholderText: "Nombre de la plantilla"; enabled: !fe.locked }
            StudioButton { text: "Guardar"; symbol: "save"; kind: "ghost"; enabled: !!fe.fx; onClicked: { fe.store.saveFxTemplate("behavior", behName.text.trim() || "Comportamiento", fe.fx); behName.text = "" } }
        }
        Repeater {
            model: visible ? (fe.store.fxTemplates.filter(t => t.kind === "behavior")) : []   // fase 6: oculto = sin delegados
            delegate: ListRow {
                id: bt
                required property var modelData
                text: modelData.name
                sub: modelData.data.states.length + " estados · " + modelData.data.anims.length + " animaciones"
                StudioButton { text: "Aplicar"; kind: "ghost"; enabled: !fe.locked; onClicked: fe.store.applyFxTemplate(fe.target.id, bt.modelData.id) }
                StudioToolButton { text: "×"; Accessible.name: "Borrar plantilla"; onClicked: fe.store.removeFxTemplate(bt.modelData.id) }
            }
        }
        StudioHint { text: "Guarda estados, transiciones, animaciones, audio y ampliación (no las reglas ni la visibilidad de la barra). Al aplicarla se sustituyen los del elemento elegido." }
    }
    StudioButton {
        visible: fe.cat === "fx-behaviors" && !!fe.fx
        text: "Quitar todos los comportamientos de este elemento"; symbol: "trash"; kind: "danger"
        enabled: !fe.locked
        onClicked: fe.store.removeFx(fe.target.id)
    }

    // ============================================================ Animaciones
    StudioSection {
        objectName: "fxAnims"
        visible: fe.cat === "fx-anims" && !!fe.fx
        title: "Animaciones"
        summary: fe.fx ? fe.fx.anims.length + " animaciones" : ""
        symbol: "motion"
        Repeater {
            model: visible ? (fe.fx ? fe.fx.anims : []) : []   // fase 6: oculto = sin delegados
            delegate: ListRow {
                id: ar
                required property var modelData
                required property int index
                text: modelData.name
                sub: modelData.duration + " ms · " + (modelData.infinite ? "sin fin" : modelData.loops + "×") + " · " + modelData.tracks.length + " pistas · " + F.autoplayNames[modelData.autoplay]
                current: fe.selAnim === index
                onPicked: fe.selAnim = index
                StudioToolButton { text: "▶"; Accessible.name: "Reproducir"; enabled: !!fe.run; onClicked: { if (!fe.engine.preview) fe.engine.startPreview(); fe.run.restart(ar.modelData.id) } }
                StudioToolButton { text: "■"; Accessible.name: "Detener"; enabled: !!fe.run; onClicked: fe.run.stop(ar.modelData.id) }
                StudioToolButton { text: "⧉"; Accessible.name: "Duplicar"; enabled: !fe.locked && !!fe.fx && fe.fx.anims.length < F.limits.anims
                    onClicked: { const l = fe.copyList("anims"); const c = F.copy(ar.modelData); c.id = fe.newId("an", l); c.name = (c.name + " (copia)").slice(0, 60); l.splice(ar.index + 1, 0, c); fe.setFx("anims", l) } }
                StudioToolButton { text: "×"; Accessible.name: "Eliminar"; enabled: !fe.locked
                    onClicked: {
                        const id = ar.modelData.id, n = F.copy(fe.fx)
                        n.anims = n.anims.filter(a => a.id !== id)
                        for (const t of n.transitions) if (t.anim === id) t.anim = ""
                        fe.store.setPath(fe.target.id, "fx", n, ""); fe.selAnim = 0
                    }
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            StudioCombo { id: preset; Layout.fillWidth: true; enabled: !fe.locked; model: F.presets.map(p => p.name) }
            StudioButton {
                objectName: "fxAddAnim"
                text: "Crear"; symbol: "plus"; kind: "ghost"
                enabled: !fe.locked && !!fe.fx && fe.fx.anims.length < F.limits.anims
                onClicked: {
                    const l = fe.copyList("anims"), a = F.animDefaults(F.presets[preset.currentIndex].id)
                    a.id = fe.newId("an", l)
                    a.tracks = a.tracks.filter(t => F.channelsFor(fe.kind).indexOf(t.prop) >= 0)
                    l.push(a); fe.setFx("anims", l); fe.selAnim = l.length - 1
                }
            }
        }
        Label { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: fe.ui.muted; text: "Los efectos predefinidos crean pistas con fotogramas clave que puedes cambiar en Línea de tiempo. Varias animaciones se combinan a la vez. Ninguna se aplica a tus diseños sin que la añadas." }
        StudioHint { text: "Rendimiento: mover, girar, escalar y la opacidad son muy ligeros. Color, contorno, radio, sombra, neón y desenfoque redibujan el elemento: úsalos en transiciones cortas mejor que en animaciones sin fin." }
    }
    StudioSection {
        id: animSec
        objectName: "fxAnim"
        readonly property var a: fe.fx && fe.selAnim < fe.fx.anims.length ? fe.fx.anims[fe.selAnim] : null
        readonly property string base: "anims." + fe.selAnim
        visible: fe.cat === "fx-anims" && !!a
        title: a ? "«" + a.name + "»" : ""
        symbol: "sliders"
        StudioField {
            Layout.fillWidth: true
            enabled: !fe.locked
            text: animSec.a ? animSec.a.name : ""
            onEditingFinished: if (animSec.a && text.trim() && text !== animSec.a.name) fe.setFx(animSec.base + ".name", text.trim().slice(0, 60))
        }
        Slider { path: animSec.base + ".duration"; label: "Duración"; from: 16; to: 10000; suffix: " ms" }
        Slider { path: animSec.base + ".delay"; label: "Retraso"; from: 0; to: 5000; suffix: " ms" }
        Slider { path: animSec.base + ".speed"; label: "Velocidad"; from: .1; to: 4; decimals: 2; suffix: "×" }
        Choice { label: "Dirección"; path: animSec.base + ".direction"; values: F.directions; names: F.directionNames }
        EasingEdit { path: animSec.base + ".easing" }
        Toggle { path: animSec.base + ".infinite"; text: "Repetir sin fin" }
        Slider { visible: !!animSec.a && !animSec.a.infinite; path: animSec.base + ".loops"; label: "Repeticiones"; from: 1; to: 50 }
        Choice { label: "Al finalizar"; path: animSec.base + ".fill"; values: F.fills; names: F.fillNames }
        Choice { label: "Inicio"; path: animSec.base + ".autoplay"; values: F.autoplays; names: F.autoplayNames }
        Slider { path: animSec.base + ".stagger"; label: "Escalonado (retraso por posición entre hermanos)"; from: 0; to: 600; suffix: " ms" }
        RowLayout {
            Layout.fillWidth: true
            StudioButton { text: "Editar fotogramas"; symbol: "history"; kind: "ghost"; onClicked: fe.ed.categoryRequested("fx-timeline") }
            StudioButton { text: "Guardar como plantilla"; symbol: "save"; kind: "ghost"; onClicked: fe.store.saveFxTemplate("anim", animSec.a.name, animSec.a) }
        }
    }
    StudioSection {
        objectName: "fxAnimTemplates"
        visible: fe.cat === "fx-anims" && !!fe.fx && fe.store.fxTemplates.some(t => t.kind === "anim")
        title: "Plantillas de animación"
        symbol: "save"
        expanded: false
        Repeater {
            model: visible ? (fe.store.fxTemplates.filter(t => t.kind === "anim")) : []   // fase 6: oculto = sin delegados
            delegate: ListRow {
                id: at
                required property var modelData
                text: modelData.name
                sub: modelData.data.duration + " ms · " + modelData.data.tracks.length + " pistas"
                StudioButton { text: "Añadir aquí"; kind: "ghost"; enabled: !fe.locked && !!fe.fx && fe.fx.anims.length < F.limits.anims
                    onClicked: { const l = fe.copyList("anims"), a = F.copy(at.modelData.data); a.id = fe.newId("an", l); a.tracks = a.tracks.filter(t => F.channelsFor(fe.kind).indexOf(t.prop) >= 0); l.push(a); fe.setFx("anims", l) } }
                StudioToolButton { text: "×"; Accessible.name: "Borrar plantilla"; onClicked: fe.store.removeFxTemplate(at.modelData.id) }
            }
        }
    }

    // ============================================================ Línea de tiempo
    StudioSection {
        objectName: "fxTimeline"
        visible: fe.cat === "fx-timeline" && !!fe.fx
        title: "Línea de tiempo"
        symbol: "history"
        StudioNotice { visible: !!fe.fx && fe.fx.anims.length === 0; symbol: "info"; title: "Sin animaciones"; text: "Crea una en la categoría Animaciones (o elige «Vacía» para empezar sin fotogramas)." }
        StudioCombo {
            Layout.fillWidth: true
            visible: !!fe.fx && fe.fx.anims.length > 0
            model: fe.fx ? fe.fx.anims.map(a => a.name) : []
            currentIndex: fe.selAnim
            onActivated: i => fe.selAnim = i
        }
        Slider { visible: !!fe.fx && fe.selAnim < fe.fx.anims.length; path: "anims." + fe.selAnim + ".duration"; label: "Duración total"; from: 16; to: 10000; suffix: " ms" }
        Toggle { visible: !!fe.fx && fe.selAnim < fe.fx.anims.length; path: "anims." + fe.selAnim + ".infinite"; text: "Repetir sin fin" }
        Loader {
            Layout.fillWidth: true
            active: !!fe.fx && fe.selAnim < fe.fx.anims.length && fe.cat === "fx-timeline"
            sourceComponent: BarFxTimeline { fe: fe; anim: fe.fx.anims[fe.selAnim]; animIndex: fe.selAnim }
        }
    }

    // ============================================================ Eventos y reglas
    StudioSection {
        objectName: "fxRules"
        visible: fe.cat === "fx-rules" && !!fe.barFx
        title: "Reglas"
        summary: fe.barFx ? fe.barFx.rules.length + " reglas" : ""
        symbol: "link"
        Label { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: fe.ui.muted; text: "CUANDO ocurre un evento, SI se cumplen las condiciones, ENTONCES se ejecutan las acciones. Sin código ni órdenes: una regla nunca apaga, reinicia ni cierra la sesión por sí sola (solo con un clic tuyo y con confirmación)." }
        Repeater {
            model: visible ? (fe.barFx ? fe.barFx.rules : []) : []   // fase 6: oculto = sin delegados
            delegate: ListRow {
                id: rr
                required property var modelData
                required property int index
                text: modelData.name + (modelData.enabled ? "" : " (desactivada)")
                sub: (F.eventOf(modelData.when.event) || {name: "?"}).name + " → " + modelData.then.map(a => F.actionNames[a.do]).join(", ")
                current: fe.selRule === index
                onPicked: fe.selRule = index
                StudioToolButton { text: rr.modelData.enabled ? "◉" : "○"; Accessible.name: "Activar o desactivar"; enabled: !fe.locked; onClicked: fe.setBarFx("rules." + rr.index + ".enabled", !rr.modelData.enabled) }
                StudioToolButton { text: "⧉"; Accessible.name: "Duplicar"; enabled: !fe.locked && !!fe.barFx && fe.barFx.rules.length < F.limits.rules
                    onClicked: { const l = fe.copyList("rules", fe.barFx); const c = F.copy(rr.modelData); c.id = fe.newId("r", l); c.name = (c.name + " (copia)").slice(0, 60); l.splice(rr.index + 1, 0, c); fe.setBarFx("rules", l) } }
                StudioToolButton { text: "×"; Accessible.name: "Eliminar regla"; enabled: !fe.locked; onClicked: { const l = fe.copyList("rules", fe.barFx); l.splice(rr.index, 1); fe.setBarFx("rules", l); fe.selRule = 0 } }
            }
        }
        StudioButton {
            objectName: "fxAddRule"
            text: "Añadir regla"; symbol: "plus"; kind: "ghost"
            enabled: !fe.locked && !!fe.barFx && fe.barFx.rules.length < F.limits.rules
            onClicked: { const l = fe.copyList("rules", fe.barFx); const r = F.ruleDefaults("Regla " + (l.length + 1)); r.id = fe.newId("r", l); l.push(r); fe.setBarFx("rules", l); fe.selRule = l.length - 1 }
        }
    }
    StudioSection {
        id: ruleSec
        objectName: "fxRule"
        readonly property var r: fe.barFx && fe.selRule < fe.barFx.rules.length ? fe.barFx.rules[fe.selRule] : null
        readonly property string base: "rules." + fe.selRule
        readonly property var ev: r ? F.eventOf(r.when.event) : null
        visible: fe.cat === "fx-rules" && !!r
        title: r ? "Regla «" + r.name + "»" : ""
        symbol: "sliders"
        StudioField {
            Layout.fillWidth: true
            enabled: !fe.locked
            text: ruleSec.r ? ruleSec.r.name : ""
            onEditingFinished: if (ruleSec.r && text.trim() && text !== ruleSec.r.name) fe.setBarFx(ruleSec.base + ".name", text.trim().slice(0, 60))
        }
        Label { text: "CUANDO"; color: fe.ui.accent; font.bold: true }
        StudioCombo {
            Layout.fillWidth: true
            enabled: !fe.locked
            model: F.events.map(e => e.group + " · " + e.name + (e.kind === "continuous" ? " (continuo)" : ""))
            currentIndex: ruleSec.r ? Math.max(0, F.eventIds.indexOf(ruleSec.r.when.event)) : 0
            onActivated: i => fe.setBarFx(ruleSec.base + ".when.event", F.eventIds[i])
        }
        ColumnLayout {
            Layout.fillWidth: true
            visible: !!ruleSec.ev && (!!ruleSec.ev.source)
            Label { text: "Sobre"; color: fe.ui.label }
            StudioCombo {
                Layout.fillWidth: true
                enabled: !fe.locked
                model: fe.refOptions.map(o => o.label)
                currentIndex: ruleSec.r ? Math.max(0, fe.refOptions.findIndex(o => o.ref === ruleSec.r.when.source)) : 0
                onActivated: i => fe.setBarFx(ruleSec.base + ".when.source", fe.refOptions[i].ref)
            }
        }
        ColumnLayout {
            Layout.fillWidth: true
            visible: !!ruleSec.ev && !!ruleSec.ev.key
            Label { text: "Dato"; color: fe.ui.label }
            StudioCombo {
                Layout.fillWidth: true
                enabled: !fe.locked
                readonly property var keys: D.keys(false)
                model: keys.map(k => D.keyLabel(k))
                currentIndex: ruleSec.r ? Math.max(0, keys.indexOf(ruleSec.r.when.key)) : 0
                onActivated: i => fe.setBarFx(ruleSec.base + ".when.key", keys[i])
            }
        }
        StudioField {
            Layout.fillWidth: true
            visible: !!ruleSec.ev && (!!ruleSec.ev.signal || ruleSec.r.when.event === "internal.manual")
            enabled: !fe.locked
            placeholderText: "Nombre de la señal"
            text: ruleSec.r ? ruleSec.r.when.name : ""
            onEditingFinished: if (/^[A-Za-z0-9 _.:-]{0,40}$/.test(text)) fe.setBarFx(ruleSec.base + ".when.name", text.trim())
        }
        Slider { visible: !!ruleSec.ev && !!ruleSec.ev.ms; barScope: true; path: ruleSec.base + ".when.ms"; label: ruleSec.r && ruleSec.r.when.event === "internal.timer" ? "Cada" : "Tiempo de permanencia"; from: 100; to: 60000; suffix: " ms" }
        Choice { visible: !!ruleSec.ev && !!ruleSec.ev.state; barScope: true; label: "Al entrar en el estado"; path: ruleSec.base + ".when.state"
            values: ruleSec.r ? [""].concat(fe.statesOf(ruleSec.r.when.source).map(s => s.id)) : [""]
            names: ruleSec.r ? Object.assign({"": "Cualquiera"}, fe.dict(fe.statesOf(ruleSec.r.when.source).map(s => [s.id, s.name]))) : ({}) }
        Toggle { visible: !!ruleSec.ev && ruleSec.ev.kind === "continuous"; barScope: true; path: ruleSec.base + ".edge"; text: "Solo al empezar a cumplirse (no mientras el valor siga cambiando)" }
        Label { text: "SI"; color: fe.ui.accent; font.bold: true }
        Loader {
            Layout.fillWidth: true
            active: !!ruleSec.r
            sourceComponent: BarFxConds { fe: fe; group: ruleSec.r.if; onChanged: g => fe.setBarFx(ruleSec.base + ".if", g) }
        }
        Label { text: "ENTONCES"; color: fe.ui.accent; font.bold: true }
        Repeater {
            model: visible ? (ruleSec.r ? ruleSec.r.then : []) : []   // fase 6: oculto = sin delegados
            delegate: Rectangle {
                id: act
                required property var modelData
                required property int index
                readonly property var a: modelData
                readonly property string base: ruleSec.base + ".then." + index
                Layout.fillWidth: true
                implicitHeight: ab2.implicitHeight + 12
                radius: 8; color: "transparent"; border.color: fe.ui.border
                ColumnLayout {
                    id: ab2
                    x: 6; y: 6; width: parent.width - 12
                    spacing: 4
                    RowLayout {
                        Layout.fillWidth: true
                        StudioCombo {
                            Layout.fillWidth: true
                            enabled: !fe.locked
                            model: F.actionKinds.map(k => F.actionNames[k])
                            currentIndex: Math.max(0, F.actionKinds.indexOf(act.a.do))
                            onActivated: i => fe.setBarFx(act.base + ".do", F.actionKinds[i])
                        }
                        StudioToolButton { text: "×"; Accessible.name: "Quitar acción"; enabled: !fe.locked && ruleSec.r.then.length > 1
                            onClicked: { const l = fe.copyList("then", ruleSec.r); l.splice(act.index, 1); fe.setBarFx(ruleSec.base + ".then", l) } }
                    }
                    StudioCombo {
                        Layout.fillWidth: true
                        visible: ["signal.emit", "action"].indexOf(act.a.do) < 0
                        enabled: !fe.locked
                        readonly property var opts: act.a.do.indexOf("bar.") === 0 ? fe.barRefs : act.a.do.indexOf("menu.") === 0 ? fe.menuRefs(act.a.do) : fe.refOptions
                        model: opts.map(o => o.label)
                        currentIndex: Math.max(0, opts.findIndex(o => o.ref === act.a.target))
                        onActivated: i => fe.setBarFx(act.base + ".target", opts[i].ref)
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        visible: ["state.set", "state.toggle", "expand"].indexOf(act.a.do) >= 0
                        readonly property var sts: fe.statesOf(act.a.target)
                        id: stRow
                        StudioCombo { Layout.fillWidth: true; enabled: !fe.locked; model: stRow.sts.map(s => s.name); currentIndex: Math.max(0, stRow.sts.findIndex(s => s.id === act.a.state)); onActivated: i => fe.setBarFx(act.base + ".state", stRow.sts[i].id) }
                        Label { visible: act.a.do === "state.toggle"; text: "⇄"; color: fe.ui.label }
                        StudioCombo { visible: act.a.do === "state.toggle"; Layout.fillWidth: true; enabled: !fe.locked; model: stRow.sts.map(s => s.name); currentIndex: Math.max(0, stRow.sts.findIndex(s => s.id === act.a.state2)); onActivated: i => fe.setBarFx(act.base + ".state2", stRow.sts[i].id) }
                    }
                    StudioCombo {
                        Layout.fillWidth: true
                        visible: act.a.do === "anim.play" || act.a.do === "anim.stop"
                        enabled: !fe.locked
                        readonly property var anl: fe.animsOf(act.a.target)
                        model: anl.length ? anl.map(x => x.name) : ["(el destinatario no tiene animaciones)"]
                        currentIndex: Math.max(0, anl.findIndex(x => x.id === act.a.anim))
                        onActivated: i => { if (anl[i]) fe.setBarFx(act.base + ".anim", anl[i].id) }
                    }
                    StudioField {
                        Layout.fillWidth: true
                        visible: act.a.do === "signal.emit"
                        enabled: !fe.locked
                        placeholderText: "Nombre de la señal"
                        text: act.a.name
                        onEditingFinished: if (/^[A-Za-z0-9 _.:-]{1,40}$/.test(text.trim())) fe.setBarFx(act.base + ".name", text.trim())
                    }
                    StudioCombo {
                        Layout.fillWidth: true
                        visible: act.a.do === "action"
                        enabled: !fe.locked
                        readonly property bool explicit: !!ruleSec.ev && !!ruleSec.ev.explicit
                        readonly property var list: F.ruleSafeActions.filter(x => x !== "workspace:go").concat(explicit ? F.explicitOnlyActions : [])
                        model: list
                        currentIndex: Math.max(0, list.indexOf(act.a.arg))
                        onActivated: i => fe.setBarFx(act.base + ".arg", list[i])
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        visible: ["state.set", "state.toggle", "expand", "collapse", "bar.show", "bar.hide", "bar.toggle"].indexOf(act.a.do) >= 0
                        Label { text: "Durante (ms, 0 = sin límite)"; color: fe.ui.label }
                        StudioField {
                            Layout.preferredWidth: 90
                            enabled: !fe.locked
                            text: String(act.a.duration)
                            onEditingFinished: { const n = parseInt(text); if (n >= 0 && n <= 600000) fe.setBarFx(act.base + ".duration", n) }
                        }
                        StudioCombo { Layout.fillWidth: true; visible: act.a.duration > 0; enabled: !fe.locked; model: F.onEnds.map(x => F.onEndNames[x]); currentIndex: Math.max(0, F.onEnds.indexOf(act.a.onEnd)); onActivated: i => fe.setBarFx(act.base + ".onEnd", F.onEnds[i]) }
                    }
                    StudioToggle {
                        visible: ["state.set", "state.toggle", "expand", "collapse", "bar.show", "bar.hide", "bar.toggle"].indexOf(act.a.do) >= 0
                        text: "Como acción manual (prioridad máxima; se mantiene aunque acabe otro evento)"
                        enabled: !fe.locked
                        checked: act.a.manual
                        onToggled: fe.setBarFx(act.base + ".manual", checked)
                    }
                }
            }
        }
        StudioButton {
            text: "Añadir acción"; symbol: "plus"; kind: "ghost"
            enabled: !fe.locked && !!ruleSec.r && ruleSec.r.then.length < F.limits.actions
            onClicked: { const l = fe.copyList("then", ruleSec.r); l.push(F.actionDefaults("state.set")); fe.setBarFx(ruleSec.base + ".then", l) }
        }
        Label { text: "Opciones"; color: fe.ui.accent; font.bold: true }
        Slider { barScope: true; path: ruleSec.base + ".delay"; label: "Retraso"; from: 0; to: 10000; suffix: " ms" }
        Slider { barScope: true; path: ruleSec.base + ".priority"; label: "Prioridad"; from: 0; to: 100 }
        Slider { barScope: true; path: ruleSec.base + ".cooldown"; label: "Enfriamiento (tiempo mínimo entre disparos)"; from: 0; to: 30000; suffix: " ms" }
        Choice { barScope: true; label: "Cancelar (y deshacer sus estados) cuando"; path: ruleSec.base + ".cancel.event"; values: [""].concat(F.eventIds); names: Object.assign({"": "Nunca"}, fe.dict(F.events.map(e => [e.id, e.group + " · " + e.name]))) }
        StudioButton {
            text: "Probar esta regla (simulada)"; symbol: "play"; kind: "ghost"
            enabled: !!ruleSec.r
            onClicked: fe.engine.simulate({type: ruleSec.r.when.event, bar: fe.bar.id, source: (ruleSec.r.when.source && fe.engine.resolve(ruleSec.r.when.source, fe.bar.id).split("/")[1]) || "@bar",
                key: ruleSec.r.when.key, name: ruleSec.r.when.name, ms: ruleSec.r.when.ms, value: ruleSec.r.when.state})
        }
    }
    StudioSection {
        objectName: "fxSimulate"
        visible: fe.cat === "fx-rules" && !!fe.bar
        title: "Probar y simular eventos"
        summary: fe.engine && fe.engine.preview ? "Previsualización activa" : "Sin tocar el sistema"
        symbol: "play"
        Label { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: fe.ui.muted; text: "Simula eventos sin cambiar de verdad el volumen, el brillo, la batería, la red ni la sesión. Al salir de la previsualización se descarta todo lo simulado." }
        Flow {
            Layout.fillWidth: true
            spacing: 4
            Repeater {
                model: [
                    {name: "Volumen 70 %", ev: "system.volume", data: {"audio.volume": 70}},
                    {name: "Brillo 40 %", ev: "system.brightness", data: {"brightness.percent": 40}},
                    {name: "Batería 10 %", ev: "system.battery", data: {"battery.percent": 10, "battery.charging": false}},
                    {name: "Conectar cargador", ev: "system.plugged", data: {"battery.charging": true}},
                    {name: "Desconectar cargador", ev: "system.unplugged", data: {"battery.charging": false}},
                    {name: "Empieza la música", ev: "media.play", data: {"media.playing": true, "media.present": true}},
                    {name: "Pausa", ev: "media.pause", data: {"media.playing": false}},
                    {name: "Otra canción", ev: "media.track", data: {"media.title": "Canción de prueba"}},
                    {name: "Nueva notificación", ev: "notif.new", data: {"notifications.count": 3, "notifications.pending": true}},
                    {name: "Mensaje de Rory", ev: "rory.pending", data: {"rory.unread": 1, "rory.pending": true}},
                    {name: "Bluetooth conectado", ev: "system.bt-on", data: {"bluetooth.connected": true}},
                    {name: "Red cambia", ev: "system.network", data: {}},
                    {name: "Cambio de espacio", ev: "desktop.workspace", data: {}},
                    {name: "Se abre una aplicación", ev: "desktop.open", data: {}},
                    {name: "Pantalla completa", ev: "desktop.fullscreen-on", data: {}},
                    {name: "Sale de pantalla completa", ev: "desktop.fullscreen-off", data: {}}
                ]
                delegate: StudioButton {
                    required property var modelData
                    text: modelData.name; kind: "ghost"
                    onClicked: fe.engine.simulate({type: modelData.ev, key: Object.keys(modelData.data)[0] || ""}, modelData.data)
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            StudioField { id: sigName; Layout.fillWidth: true; placeholderText: "Señal con nombre" }
            StudioButton { text: "Emitir señal"; kind: "ghost"; onClicked: if (/^[A-Za-z0-9 _.:-]{1,40}$/.test(sigName.text.trim())) fe.engine.sendSignal(sigName.text.trim(), fe.bar.id, true) }
        }
        Label {
            Layout.fillWidth: true; wrapMode: Text.WordWrap; color: fe.ui.faint
            text: fe.engine ? "Reglas disparadas: " + fe.engine.firedCount + (fe.engine.lastFired ? " · última: " + fe.engine.lastFired : "") + (fe.engine.lastSimAction ? " · acción simulada (no ejecutada): " + fe.engine.lastSimAction : "") : ""
        }
    }
}
