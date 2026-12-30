pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import Quickshell
import Quickshell.Io
import "BarEngine.js" as E
import "BarGraphics.js" as G
import "StudioStyle.js" as S
import "BarModules.js" as M
import "BarDock.js" as Dock

// Rory Bar Studio · editor de barras (fases 1 y 2) dentro de Studio › Barras.
// Cada cambio pasa por el historial del almacén (deshacer/rehacer) y se aplica
// al momento sobre la composición en pantalla; «Guardar» (barra de perfiles de
// la cabecera) actualiza el perfil.
ColumnLayout {
    id: ed
    objectName: "barStudioEditor"
    required property var store
    required property var studio
    property string category: "bars"
    readonly property var ui: S.of(palette)
    readonly property var bar: store.bar
    readonly property var node: store.node
    readonly property bool barLocked: !!bar && bar.locked
    readonly property bool horizontalEdge: !!bar && (bar.edge === "top" || bar.edge === "bottom")
    readonly property var inputs: studio ? studio.roryCrimsonInputs : null
    property var picked: []
    property string confirmRemove: ""
    property string fileTarget: ""
    spacing: 12
    signal categoryRequested(string id)
    // Rory Menu Studio (fase 5) reutiliza estas secciones desde sus categorías propias.
    readonly property bool menus: store.target === "menus"
    function shows(id) {
        if (category === id) return id !== "bars" || !menus
        // Estructura › Dock: el módulo dock elegido se edita ahí mismo con su editor de siempre.
        if (category === "dock") return id === "module" && !!store.widget && Dock.isDockWidget(store.widget)
        if (!menus) return false
        if (id === "library") return category === "menu-controls" || category === "menu-dynamic"
        if (id === "module") return category === "menu-controls" || category === "menu-dynamic"
        return false
    }
    function finish() { if (inputs) inputs.finish() }
    readonly property var colors: bar ? G.palette(bar.look) : G.palette()
    // Con varios elementos seleccionados, el cambio se aplica a todos los que tienen esa propiedad.
    function set(target, path, value, mergeKey) {
        if (!target) return
        const sel = store.selection
        if (sel.length > 1 && sel.indexOf(target.id) >= 0 && bar) {
            store.setPathMany(sel.filter(id => { const t = E.find(bar, id); return t && E.getPath(t, path) !== undefined }), path, value, mergeKey)
            return
        }
        store.setPath(target.id, path, value, mergeKey)
    }
    // Elemento cuya apariencia se edita: la capa/contenedor elegido, o la barra (también su capa «Fondo»).
    readonly property var look: !bar ? null : !node ? bar : node.kind === "background" ? bar : node.appearance ? node : null
    // Elemento cuya forma se edita (también un recorte).
    readonly property var shapeOwner: !bar ? null : node && node.type === "cut" ? node : look
    readonly property string shapePath: node && node.type === "cut" ? "shape" : "appearance.shape"
    readonly property var shape: shapeOwner ? E.getPath(shapeOwner, shapePath) : null
    readonly property bool transformable: !!node && ((node.type === "layer" && node.kind !== "background" && node.kind !== "content") || node.type === "cut")
    readonly property var cutOwner: !bar ? null : node && node.type === "cut" ? E.cutOwner(bar, node.id) : look
    function path(url) { return decodeURIComponent(String(url).replace(/^file:\/\//, "")) }
    // Árbol aplanado para la lista de contenido.
    readonly property var tree: {
        const out = []
        if (!bar) return out
        E.walk(bar, (n, parent, depth) => out.push({node: n, depth: depth}))
        return out
    }
    readonly property var labels: ({
        date: "Mostrar la fecha", hour24: "Formato de 24 horas", dateFormat: "Formato de la fecha", groupWindows: "Agrupar ventanas de la misma aplicación",
        favorites: "Aplicaciones favoritas (identificadores separados por comas)", launcher: "Orden al pulsar el lanzador", volumeStep: "Paso del volumen",
        hideBattery: "Ocultar si no hay batería", network: "Interfaz de red (vacío = automática)", hideMedia: "Ocultar si no se reproduce nada",
        text: "Texto", size: "Tamaño", color: "Color", bold: "Negrita", glyph: "Símbolo", length: "Longitud", flexible: "Ocupar el espacio libre",
        thickness: "Grosor", source: "Imagen", width: "Ancho", height: "Alto"
    })
    readonly property var moduleChoices: E.moduleKinds.filter(k => k !== "rory").map(k => ({kind: k, name: E.moduleNames[k], props: null}))
        .concat(E.roryParts.map(p => ({kind: "rory", name: E.roryPartNames[p], props: {part: p}})))
    readonly property var typeNames: ({container: "Contenedor", group: "Grupo", module: "Módulo", text: "Texto", icon: "Icono", spacer: "Espacio",
        separator: "Separador", image: "Imagen", layer: "Capa", widget: "Módulo"})

    // ------------------------------------------------------------ controles
    component Words: ColumnLayout {
        id: words
        required property var target
        required property string path
        property string label: ""
        property string placeholder: ""
        Layout.fillWidth: true
        visible: !!target
        spacing: 4
        Label { visible: words.label !== ""; Layout.fillWidth: true; text: words.label; color: ed.ui.label; wrapMode: Text.WordWrap }
        StudioField {
            Layout.fillWidth: true
            enabled: !ed.barLocked
            placeholderText: words.placeholder
            text: words.target ? String(E.getPath(words.target, words.path)) : ""
            onEditingFinished: if (words.target && text !== String(E.getPath(words.target, words.path))) ed.set(words.target, words.path, words.path === "name" ? (text.trim() || "Sin nombre") : text, "")
        }
    }
    // Opciones propias de un módulo o elemento, según su tipo de valor.
    component PropsEditor: ColumnLayout {
        id: propsEditor
        required property var target
        Layout.fillWidth: true
        spacing: 8
        Repeater {
            model: visible ? (propsEditor.target && propsEditor.target.props ? Object.keys(propsEditor.target.props).filter(k => k !== "config" && k !== "part") : []) : []   // fase 6: oculto = sin delegados
            delegate: Loader {
                id: prop
                required property string modelData
                Layout.fillWidth: true
                readonly property var v: propsEditor.target.props[modelData]
                sourceComponent: modelData === "color" ? colorProp : modelData === "source" ? sourceProp : typeof v === "boolean" ? boolProp : typeof v === "number" ? numberProp : textProp
                Component { id: boolProp; BarFlag { ctx: ed; target: propsEditor.target; path: "props." + prop.modelData; text: ed.labels[prop.modelData] ?? prop.modelData } }
                Component { id: numberProp; BarNum { ctx: ed; target: propsEditor.target; path: "props." + prop.modelData; label: ed.labels[prop.modelData] ?? prop.modelData
                    from: (E.numberRanges[prop.modelData] ?? [0, 100])[0]; to: Math.min(800, (E.numberRanges[prop.modelData] ?? [0, 100])[1]); suffix: prop.modelData === "volumeStep" ? " %" : " px" } }
                Component { id: textProp; Words { target: propsEditor.target; path: "props." + prop.modelData; label: ed.labels[prop.modelData] ?? prop.modelData } }
                Component { id: colorProp; BarColor { ctx: ed; target: propsEditor.target; path: "props.color"; allowEmpty: true; label: "Color propio (sin color = el de la barra)" } }
                Component { id: sourceProp; BarResourcePick { ctx: ed; target: propsEditor.target; path: "props.source"; label: "Imagen" } }
            }
        }
    }

    // Atajos (con el Studio enfocado; un campo de texto con el foco tiene prioridad).
    Shortcut { sequences: [StandardKey.Undo]; context: Qt.WindowShortcut; enabled: ed.visible; onActivated: { ed.finish(); ed.store.undo() } }
    Shortcut { sequences: [StandardKey.Redo, "Ctrl+Shift+Z"]; context: Qt.WindowShortcut; enabled: ed.visible; onActivated: { ed.finish(); ed.store.redo() } }
    Shortcut { sequence: "Delete"; context: Qt.WindowShortcut; enabled: ed.visible && ed.store.selection.length > 0 && !ed.barLocked; onActivated: ed.store.removeSelection() }
    Shortcut { sequence: "Ctrl+D"; context: Qt.WindowShortcut; enabled: ed.visible && !!ed.node && !ed.barLocked; onActivated: ed.store.duplicateNode(ed.node.id) }
    Shortcut { sequence: "Ctrl+G"; context: Qt.WindowShortcut; enabled: ed.visible && !ed.barLocked; onActivated: ed.store.widget && ed.node && ed.node.type === "layer" ? ed.store.groupElements(ed.store.selection) : ed.store.groupLayers(ed.store.selection.filter(id => { const t = E.find(ed.bar, id); return t && t.type === "layer" && t.kind !== "background" && t.kind !== "content" })) }
    FileView { id: file; blockLoading: true; printErrors: false; atomicWrites: true }
    FileDialog {
        id: exporter
        title: "Exportar perfil de barras con sus recursos"
        fileMode: FileDialog.SaveFile
        defaultSuffix: "rorybar"
        nameFilters: ["Perfil portátil de Rory Bar Studio (*.rorybar)"]
        onAccepted: ed.store.profileManager.exportFile(ed.store.profileManager.activeId, ed.path(selectedFile))
    }
    FileDialog {
        id: importer
        title: "Importar perfil de barras"
        nameFilters: ["Perfiles de Rory Bar Studio (*.rorybar *.json)"]
        onAccepted: ed.store.profileManager.importFile(ed.path(selectedFile))
    }
    FileDialog {
        id: svgPicker
        title: "Importar forma desde un SVG"
        nameFilters: ["SVG (*.svg)"]
        onAccepted: { const owner = ed.shapeOwner; ed.store.library.svgShape(ed.path(selectedFile), r => { if (r.ok && owner) ed.store.setSvgShape(owner.id, r) }) }
    }

    Label { Layout.fillWidth: true; visible: ed.store.error !== ""; text: ed.store.error; color: ed.ui.danger; wrapMode: Text.WordWrap }
    StudioNotice {
        visible: ed.barLocked && !ed.shows("bars") && !ed.shows("profiles") && !ed.shows("resources")
        symbol: "info"
        title: "Barra bloqueada"
        text: "Desbloquéala en Barras para editarla."
    }
    StudioNotice {
        visible: ed.store.selection.length > 1 && !ed.shows("bars") && !ed.shows("profiles")
        symbol: "layers"
        title: ed.store.selection.length + " elementos seleccionados"
        text: "Se muestran las propiedades del primero; los cambios se aplican a todos los que la tienen."
    }

    // ------------------------------------------------------------ Barras
    StudioSection {
        objectName: "barsManager"
        visible: ed.shows("bars")
        title: "Barras del escritorio"
        summary: ed.store.bars.length === 0 ? "Ninguna barra modular" : ed.store.bars.length + (ed.store.bars.length === 1 ? " barra" : " barras")
        symbol: "taskbar"
        StudioHint { text: "Elige la barra que quieres editar. Cada una es independiente: posición, contenedores, módulos y capas propios. La barra principal (RoryBar) se edita en «Barra principal», con estas mismas herramientas." }
        Repeater {
            model: visible ? (ed.store.bars) : []   // fase 6: oculto = sin delegados
            delegate: RowLayout {
                id: row
                required property var modelData
                required property int index
                Layout.fillWidth: true
                spacing: 4
                StudioButton {
                    objectName: "barPick_" + row.index
                    Layout.fillWidth: true; alignLeft: true
                    text: row.modelData.name + (row.modelData.enabled ? "" : " · oculta") + (row.modelData.locked ? " · bloqueada" : "")
                    kind: ed.bar && ed.bar.id === row.modelData.id ? "primary" : "normal"
                    onClicked: { ed.finish(); ed.store.select(row.modelData.id, []); ed.picked = [] }
                }
                StudioToolButton { text: row.modelData.enabled ? "👁" : "◌"; Accessible.name: row.modelData.enabled ? "Ocultar" : "Mostrar"; ToolTip.visible: hovered; ToolTip.text: Accessible.name; onClicked: ed.store.setBarVisible(row.modelData.id, !row.modelData.enabled) }
                StudioToolButton { text: row.modelData.locked ? "🔒" : "🔓"; Accessible.name: row.modelData.locked ? "Desbloquear" : "Bloquear"; ToolTip.visible: hovered; ToolTip.text: Accessible.name; onClicked: ed.store.setBarLocked(row.modelData.id, !row.modelData.locked) }
                StudioToolButton { text: "↑"; enabled: row.index > 0; Accessible.name: "Subir"; onClicked: ed.store.moveBar(row.modelData.id, -1) }
                StudioToolButton { text: "↓"; enabled: row.index < ed.store.bars.length - 1; Accessible.name: "Bajar"; onClicked: ed.store.moveBar(row.modelData.id, 1) }
            }
        }
        Words { target: ed.bar; path: "name"; label: "Nombre de la barra seleccionada" }
        Flow {
            Layout.fillWidth: true; spacing: 6
            visible: !!ed.bar
            StudioButton { objectName: "barDuplicate"; text: "Duplicar"; symbol: "copy"; onClicked: ed.store.duplicateBar(ed.bar.id) }
            StudioButton { objectName: "barRemove"; text: "Eliminar"; symbol: "trash"; kind: "danger"; enabled: !ed.barLocked; onClicked: ed.confirmRemove = ed.bar.id }
        }
        StudioNotice {
            visible: ed.confirmRemove !== "" && !!ed.bar && ed.confirmRemove === ed.bar.id
            symbol: "trash"
            title: "Eliminar barra"
            text: "¿Eliminar «" + (ed.bar ? ed.bar.name : "") + "» con todo su contenido? Se puede deshacer."
            StudioButton { text: "Eliminar"; kind: "danger"; onClicked: { ed.store.removeBar(ed.confirmRemove); ed.confirmRemove = "" } }
            StudioButton { text: "Cancelar"; kind: "ghost"; onClicked: ed.confirmRemove = "" }
        }
        StudioToggle {
            objectName: "barPointerEdit"
            text: "Editar en el escritorio (seleccionar, mover, redimensionar y girar con el puntero)"
            visible: !!ed.bar
            enabled: !ed.barLocked
            checked: ed.store.dragging
            onToggled: ed.store.dragging = checked
        }
    }
    StudioSection {
        objectName: "barsCreate"
        visible: ed.shows("bars")
        title: "Crear barra"
        summary: "Desde un ejemplo editable"
        symbol: "plus"
        StudioHint { text: "Los ejemplos son solo un punto de partida: todo se puede cambiar después. La barra nueva se dibuja al momento; guárdala en el perfil con ⋯ → Guardar." }
        Repeater {
            model: E.presets
            delegate: StudioButton {
                required property var modelData
                objectName: "barPreset_" + modelData.id
                Layout.fillWidth: true; alignLeft: true
                text: modelData.name + " — " + modelData.description
                symbol: "plus"
                onClicked: { ed.finish(); ed.store.createBar(modelData.id, modelData.name) }
            }
        }
    }

    // ------------------------------------------------------------ Transformación
    StudioSection {
        objectName: "barsTransform"
        visible: ed.shows("transform") && ed.transformable
        title: ed.node ? "Transformación · " + ed.node.name : ""
        summary: ed.node ? Math.round(ed.node.x) + ", " + Math.round(ed.node.y) + " · " + Math.round(ed.node.width) + " × " + Math.round(ed.node.height) + (ed.node.rotation ? " · " + Math.round(ed.node.rotation) + "°" : "") : ""
        symbol: "resize"
        StudioHint { text: "Coordenadas respecto a la barra (o a su grupo / elemento si es un recorte). También puedes arrastrar, redimensionar y girar en el escritorio con «Editar en el escritorio»." }
        BarNum { ctx: ed; target: ed.transformable ? ed.node : null; path: "x"; label: "X"; from: -2000; to: 4000; suffix: " px" }
        BarNum { ctx: ed; target: ed.transformable ? ed.node : null; path: "y"; label: "Y"; from: -1000; to: 2200; suffix: " px" }
        BarNum { ctx: ed; target: ed.transformable ? ed.node : null; path: "width"; label: "Ancho"; from: 1; to: 4000; suffix: " px" }
        BarNum { ctx: ed; target: ed.transformable ? ed.node : null; path: "height"; label: "Alto"; from: 1; to: 2200; suffix: " px" }
        BarNum { ctx: ed; target: ed.transformable ? ed.node : null; path: "rotation"; label: "Rotación"; from: -180; to: 180; decimals: 1; suffix: "°" }
        BarNum { ctx: ed; target: ed.transformable ? ed.node : null; path: "scaleX"; label: "Escala horizontal"; from: .05; to: 8; decimals: 2 }
        BarNum { ctx: ed; target: ed.transformable ? ed.node : null; path: "scaleY"; label: "Escala vertical"; from: .05; to: 8; decimals: 2 }
        BarNum { ctx: ed; target: ed.transformable ? ed.node : null; path: "originX"; label: "Origen horizontal (0 = izquierda, 1 = derecha)"; from: 0; to: 1; decimals: 2 }
        BarNum { ctx: ed; target: ed.transformable ? ed.node : null; path: "originY"; label: "Origen vertical (0 = arriba, 1 = abajo)"; from: 0; to: 1; decimals: 2 }
        Flow {
            Layout.fillWidth: true; spacing: 10
            BarFlag { ctx: ed; target: ed.transformable ? ed.node : null; path: "flipX"; text: "Voltear horizontalmente" }
            BarFlag { ctx: ed; target: ed.transformable ? ed.node : null; path: "flipY"; text: "Voltear verticalmente" }
        }
        BarNum { ctx: ed; target: ed.node && ed.node.type === "layer" && ed.transformable ? ed.node : null; path: "opacity"; label: "Opacidad"; from: 0; to: 1; decimals: 2 }
        BarFlag { ctx: ed; target: ed.node && ed.node.type === "layer" && ed.transformable ? ed.node : null; path: "interactive"; text: "Recibe el puntero (sin marcar: el clic pasa a lo que hay debajo)" }
        BarFlag { ctx: ed; target: ed.node && ed.node.type === "layer" && ed.transformable ? ed.node : null; path: "clip"; text: "Recortar por la silueta de la barra (sin marcar: puede sobresalir)" }
    }
    StudioSection {
        objectName: "barsAlign"
        visible: ed.shows("transform") && !!ed.bar && ed.transformable
        title: "Alinear y distribuir"
        summary: ed.store.selection.length > 1 ? "Respecto a la selección" : "Respecto a la barra"
        symbol: "grid"
        Flow {
            Layout.fillWidth: true; spacing: 6
            Repeater {
                model: [["left", "Izquierda"], ["hcenter", "Centro H"], ["right", "Derecha"], ["top", "Arriba"], ["vcenter", "Centro V"], ["bottom", "Abajo"], ["hspread", "Repartir H"], ["vspread", "Repartir V"]]
                delegate: StudioButton { required property var modelData; text: modelData[1]; kind: "ghost"; enabled: !ed.barLocked; onClicked: ed.store.alignSelection(modelData[0]) }
            }
        }
    }
    StudioSection {
        objectName: "barsPosition"
        visible: ed.shows("transform") && !!ed.bar && !ed.node
        title: "Posición"
        summary: ed.bar ? (ed.bar.placement === "free" ? "Libre" : "Borde " + ({top: "superior", bottom: "inferior", left: "izquierdo", right: "derecho"})[ed.bar.edge]) : ""
        symbol: "pointer"
        BarPick { ctx: ed; target: ed.bar; path: "placement"; title: "Colocación"; ids: ["edge", "free"]; labels: ["En un borde", "Libre (X/Y)"] }
        BarPick { ctx: ed; target: ed.bar; path: "edge"; title: "Borde"; ids: ["top", "bottom", "left", "right"]; labels: ["Superior", "Inferior", "Izquierdo", "Derecho"]; visible: !!ed.bar && ed.bar.placement === "edge" }
        BarFlag { ctx: ed; target: ed.bar; path: "stretch"; text: "Ocupar todo el borde"; visible: !!ed.bar && ed.bar.placement === "edge" }
        BarPick { ctx: ed; target: ed.bar; path: "align"; title: "Alineación en el borde"; ids: ["start", "center", "end"]
            labels: ed.horizontalEdge ? ["Izquierda", "Centro", "Derecha"] : ["Arriba", "Centro", "Abajo"]; visible: !!ed.bar && ed.bar.placement === "edge" && !ed.bar.stretch }
        BarNum { ctx: ed; target: ed.bar; path: "offset"; label: "Desplazamiento a lo largo del borde"; from: -2000; to: 2000; suffix: " px"; visible: !!ed.bar && ed.bar.placement === "edge" && !ed.bar.stretch }
        BarNum { ctx: ed; target: ed.bar; path: "margin"; label: "Separación del borde"; from: 0; to: 400; suffix: " px"; visible: !!ed.bar && ed.bar.placement === "edge" }
        BarNum { ctx: ed; target: ed.bar; path: "inset"; label: "Margen en los extremos"; from: 0; to: 600; suffix: " px"; visible: !!ed.bar && ed.bar.placement === "edge" && ed.bar.stretch }
        BarPick { ctx: ed; target: ed.bar; path: "anchor"; title: "Anclaje"; ids: E.anchors
            labels: ["Arriba a la izquierda", "Arriba al centro", "Arriba a la derecha", "Centro a la izquierda", "Centro", "Centro a la derecha", "Abajo a la izquierda", "Abajo al centro", "Abajo a la derecha"]
            visible: !!ed.bar && ed.bar.placement === "free" }
        BarNum { ctx: ed; target: ed.bar; path: "x"; label: "X desde el anclaje"; from: -3000; to: 3000; suffix: " px"; visible: !!ed.bar && ed.bar.placement === "free" }
        BarNum { ctx: ed; target: ed.bar; path: "y"; label: "Y desde el anclaje"; from: -3000; to: 3000; suffix: " px"; visible: !!ed.bar && ed.bar.placement === "free" }
        BarNum { ctx: ed; target: ed.bar; path: "width"; label: "Ancho"; from: 16; to: 3840; suffix: " px"; visible: !!ed.bar && !(ed.bar.placement === "edge" && ed.bar.stretch && ed.horizontalEdge) }
        BarNum { ctx: ed; target: ed.bar; path: "height"; label: "Alto"; from: 16; to: 2160; suffix: " px"; visible: !!ed.bar && !(ed.bar.placement === "edge" && ed.bar.stretch && !ed.horizontalEdge) }
        BarPick { ctx: ed; target: ed.bar; path: "orientation"; title: "Orientación"; ids: ["horizontal", "vertical"]; labels: ["Horizontal", "Vertical"] }
        BarPick { ctx: ed; target: ed.bar; path: "output"; title: "Monitor"; ids: [""].concat(Quickshell.screens.map(s => s.name)); labels: ["Todos los monitores"].concat(Quickshell.screens.map(s => s.name)) }
    }
    StudioSection {
        objectName: "barsDistribution"
        visible: ed.shows("transform") && !!ed.bar && !ed.node
        title: "Distribución"
        summary: ed.bar ? (ed.bar.distribution === "auto" ? "Automática" : "Manual") : ""
        symbol: "grid"
        BarPick { ctx: ed; target: ed.bar; path: "distribution"; title: "Contenedores"; ids: ["auto", "manual"]; labels: ["Automática (inicio, centro, final)", "Manual (X/Y de cada uno)"] }
        StudioHint { text: ed.bar && ed.bar.distribution === "auto" ? "Cada contenedor va en su zona (Contenido → zona). Varios contenedores en la misma zona se colocan uno tras otro." : "Cada contenedor se coloca en su X/Y dentro de la barra (Contenido), o arrastrándolo en el escritorio con «Editar en el escritorio»." }
        BarNum { ctx: ed; target: ed.bar; path: "spacing"; label: "Separación entre contenedores"; from: 0; to: 120; suffix: " px" }
        BarNum { ctx: ed; target: ed.bar; path: "padding"; label: "Margen interior"; from: 0; to: 120; suffix: " px" }
    }

    StudioSection {
        objectName: "barsGuides"
        visible: ed.shows("transform")
        title: "Guías y ajuste magnético (editor del escritorio)"
        symbol: "grid"
        expanded: false
        StudioToggle { text: "Ajuste magnético a bordes, centros y otros elementos"; checked: ed.store.editorPrefs.snap; onToggled: ed.store.setPref("snap", checked) }
        StudioToggle { text: "Mostrar guías de alineación"; checked: ed.store.editorPrefs.guides; onToggled: ed.store.setPref("guides", checked) }
        StudioToggle { text: "Cuadrícula"; checked: ed.store.editorPrefs.grid; onToggled: ed.store.setPref("grid", checked) }
        VisualizerSlider { Layout.fillWidth: true; controller: ed.inputs; explanation: ""; label: "Tamaño de la cuadrícula"; from: 2; to: 64; suffix: " px"; value: ed.store.editorPrefs.gridSize; onValueEdited: v => ed.store.setPref("gridSize", v) }
        VisualizerSlider { Layout.fillWidth: true; controller: ed.inputs; explanation: ""; label: "Distancia del ajuste"; from: 1; to: 30; suffix: " px"; value: ed.store.editorPrefs.threshold; onValueEdited: v => ed.store.setPref("threshold", v) }
        StudioToggle { text: "Mantener la proporción al redimensionar"; checked: ed.store.editorPrefs.keepRatio; onToggled: ed.store.setPref("keepRatio", checked) }
        StudioToggle { text: "Clic en el escritorio suma a la selección (como Ctrl+clic)"; checked: ed.store.editorPrefs.additive; onToggled: ed.store.setPref("additive", checked) }
        StudioHint { text: "En el escritorio: clic selecciona, Ctrl/Mayús+clic suma, arrastrar en vacío selecciona por área, Alt al arrastrar desactiva el ajuste. Con el Studio enfocado: Supr elimina, Ctrl+D duplica, Ctrl+G agrupa, Ctrl+Z / Ctrl+Mayús+Z deshacen y rehacen." }
    }
    // ------------------------------------------------------------ Contenido
    StudioSection {
        objectName: "barsContent"
        visible: ed.shows("content") && !!ed.bar
        title: "Contenido de «" + (ed.bar ? ed.bar.name : "") + "»"
        summary: ed.tree.length + " elementos"
        symbol: "layers"
        StudioHint { text: "Haz clic para seleccionar. Marca la casilla de varios elementos del mismo contenedor para agruparlos." }
        // Fase 6: filas conservadas por identificador (BarKeyed); solo se rehace la
        // fila cuyo resumen cambió, no la lista entera en cada edición.
        BarKeyed {
            id: treeKeyed
            values: contentRows.visible ? ed.tree.map(t => ({id: t.node.id, depth: t.depth, type: t.node.type, name: t.node.name, enabled: t.node.enabled, locked: t.node.locked})) : []
        }
        Repeater {
            id: contentRows
            model: treeKeyed.model
            delegate: RowLayout {
                id: entry
                required property string json
                readonly property var modelData: JSON.parse(json)
                readonly property var n: modelData
                Layout.fillWidth: true
                spacing: 4
                Item { implicitWidth: (entry.modelData.depth - 1) * 16 }
                CheckBox {
                    visible: entry.n.type !== "container"
                    checked: ed.picked.indexOf(entry.n.id) >= 0
                    onToggled: ed.picked = checked ? ed.picked.concat([entry.n.id]) : ed.picked.filter(x => x !== entry.n.id)
                }
                StudioButton {
                    objectName: "barNode_" + entry.n.id
                    // Soltar aquí una tarjeta de la biblioteca de módulos (categoría Módulos).
                    DropArea {
                        anchors.fill: parent
                        keys: ["rory-bar-module"]
                        enabled: entry.n.type === "container" || entry.n.type === "group"
                        onDropped: drop => { if (drop.source && drop.source.moduleId) { ed.store.addWidget(drop.source.moduleId, entry.n.id); drop.accept() } }
                        Rectangle { anchors.fill: parent; radius: 8; color: "transparent"; border.width: 2; border.color: ed.ui.accent; visible: parent.containsDrag }
                    }
                    Layout.fillWidth: true; alignLeft: true
                    text: (ed.typeNames[entry.n.type] ?? entry.n.type) + " · " + entry.n.name + (entry.n.enabled ? "" : " · oculto") + (entry.n.locked ? " · bloqueado" : "")
                    kind: ed.store.selectedNode === entry.n.id ? "primary" : "normal"
                    onClicked: { ed.finish(); ed.store.select(ed.bar.id, [entry.n.id]) }
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true; spacing: 6
            StudioButton { objectName: "barAddContainer"; text: "Contenedor"; symbol: "plus"; enabled: !ed.barLocked; onClicked: ed.store.addContainer() }
            // Módulos clásicos y, después, las partes nativas de RoryBar (mismo dibujo y servicios).
            StudioCombo { id: moduleChoice; objectName: "barModuleChoice"; Layout.fillWidth: true; model: ed.moduleChoices.map(c => c.name) }
            StudioButton { objectName: "barAddModule"; text: "Añadir módulo"; symbol: "plus"; enabled: !ed.barLocked
                onClicked: { const c = ed.moduleChoices[moduleChoice.currentIndex]; if (c) ed.store.addModule(c.kind, c.props) } }
        }
        RowLayout {
            Layout.fillWidth: true; spacing: 6
            StudioCombo { id: visualChoice; Layout.fillWidth: true; model: E.visualKinds.map(k => E.visualNames[k]) }
            StudioButton { objectName: "barAddVisual"; text: "Añadir elemento"; symbol: "plus"; enabled: !ed.barLocked; onClicked: ed.store.addVisual(E.visualKinds[visualChoice.currentIndex]) }
        }
        Flow {
            Layout.fillWidth: true; spacing: 6
            StudioButton { text: "Agrupar (" + ed.picked.length + ")"; symbol: "layers"; enabled: ed.picked.length > 0 && !ed.barLocked; onClicked: { if (ed.store.groupNodes(ed.picked)) ed.picked = [] } }
            StudioButton { text: "Desagrupar"; enabled: !!ed.node && ed.node.type === "group" && !ed.barLocked; onClicked: ed.store.ungroup(ed.node.id) }
            StudioButton { text: "Subir"; symbol: "up"; enabled: !!ed.node && ed.node.type !== "layer" && ed.node.type !== "cut" && !ed.barLocked; onClicked: ed.store.moveNode(ed.node.id, -1) }
            StudioButton { text: "Bajar"; symbol: "down"; enabled: !!ed.node && ed.node.type !== "layer" && ed.node.type !== "cut" && !ed.barLocked; onClicked: ed.store.moveNode(ed.node.id, 1) }
            StudioButton { text: "Duplicar"; symbol: "copy"; enabled: !!ed.node && !ed.barLocked; onClicked: ed.store.duplicateNode(ed.node.id) }
            StudioButton { text: "Eliminar"; symbol: "trash"; kind: "danger"; enabled: !!ed.node && !ed.barLocked; onClicked: ed.store.removeNode(ed.node.id) }
        }
    }
    StudioSection {
        objectName: "barsInspector"
        visible: ed.shows("content") && !!ed.node && ed.node.type !== "layer" && ed.node.type !== "cut"
        title: ed.node ? (ed.typeNames[ed.node.type] ?? "") + " · " + ed.node.name : ""
        symbol: "sliders"
        Words { target: ed.node; path: "name"; label: "Nombre" }
        BarFlag { ctx: ed; target: ed.node; path: "enabled"; text: "Visible" }
        BarFlag { ctx: ed; target: ed.node; path: "locked"; text: "Bloqueado (no se edita)" }
        BarPick { ctx: ed; target: ed.node; path: "slot"; title: "Zona"; ids: ["start", "center", "end"]; labels: ["Inicio", "Centro", "Final"]; visible: !!ed.node && ed.node.type === "container" && !!ed.bar && ed.bar.distribution === "auto" }
        BarNum { ctx: ed; target: ed.node; path: "x"; label: "X dentro de la barra"; from: -2000; to: 4000; suffix: " px"; visible: !!ed.node && ed.node.type === "container" && !!ed.bar && ed.bar.distribution === "manual" }
        BarNum { ctx: ed; target: ed.node; path: "y"; label: "Y dentro de la barra"; from: -2000; to: 2000; suffix: " px"; visible: !!ed.node && ed.node.type === "container" && !!ed.bar && ed.bar.distribution === "manual" }
        BarNum { ctx: ed; target: ed.node; path: "width"; label: "Ancho (0 = automático)"; from: 0; to: 3840; suffix: " px"; visible: !!ed.node && ed.node.type === "container" }
        BarNum { ctx: ed; target: ed.node; path: "height"; label: "Alto (0 = automático)"; from: 0; to: 2160; suffix: " px"; visible: !!ed.node && ed.node.type === "container" }
        BarPick { ctx: ed; target: ed.node; path: "orientation"; title: "Orientación"; ids: ["inherit", "horizontal", "vertical"]; labels: ["Como la barra", "Horizontal", "Vertical"]; visible: !!ed.node && (ed.node.type === "container" || ed.node.type === "group") }
        BarPick { ctx: ed; target: ed.node; path: "align"; title: "Alineación del contenido"; ids: ["start", "center", "end"]; labels: ["Inicio", "Centro", "Final"]; visible: !!ed.node && ed.node.type === "container" }
        BarNum { ctx: ed; target: ed.node; path: "spacing"; label: "Separación entre elementos"; from: 0; to: 120; suffix: " px"; visible: !!ed.node && (ed.node.type === "container" || ed.node.type === "group") }
        BarNum { ctx: ed; target: ed.node; path: "padding"; label: "Margen interior"; from: 0; to: 120; suffix: " px"; visible: !!ed.node && (ed.node.type === "container" || ed.node.type === "group") }
        PropsEditor { target: ed.node && ed.node.props ? ed.node : null; visible: !!ed.node && !!ed.node.props }
    }
    CrimsonEditor {
        Layout.fillWidth: true
        visible: ed.shows("content") && !!ed.node && ed.node.type === "module" && ed.node.module === "center"
        title: "Centro de control de este módulo"
        symbol: "control"
        summary: "Tarjetas y acciones rápidas del centro que abre"
        advanced: true
        config: ed.node && ed.node.module === "center" ? ed.node.props.config : E.moduleProps("center").config
        controller: ed.inputs
        owner: ed.node ? ed.node.id : ""
        onChanged: next => { if (ed.node) ed.store.setPath(ed.node.id, "props.config", next) }
    }
    StudioHint { visible: ed.shows("content") && !!ed.node && ed.node.type !== "layer" && ed.node.type !== "cut"; text: "Fondo, contorno, efectos, forma y recortes propios de este elemento: categorías Apariencia, Formas y Recortes." }
    // ------------------------------------------------------------ Módulos (fase 3)
    StudioSection {
        objectName: "barsModuleDrop"
        visible: ed.shows("library") && !!ed.bar
        title: "Contenedores de «" + (ed.bar ? ed.bar.name : "") + "»"
        summary: "Suelta aquí una tarjeta"
        expanded: false
        symbol: "layers"
        Repeater {
            model: visible ? (ed.tree.filter(t => t.node.type === "container" || t.node.type === "group")) : []   // fase 6: oculto = sin delegados
            delegate: Rectangle {
                id: drop
                required property var modelData
                Layout.fillWidth: true
                implicitHeight: 40
                radius: 9
                color: area.containsDrag ? ed.ui.selected : ed.ui.field
                border.color: area.containsDrag ? ed.ui.accent : ed.ui.border
                Label { anchors.verticalCenter: parent.verticalCenter; x: 12 + (drop.modelData.depth - 1) * 14; text: (ed.typeNames[drop.modelData.node.type] ?? "") + " · " + drop.modelData.node.name + " (" + drop.modelData.node.children.length + ")"; color: ed.ui.text }
                DropArea {
                    id: area
                    anchors.fill: parent
                    keys: ["rory-bar-module"]
                    onDropped: d => { if (d.source && d.source.moduleId) { ed.store.addWidget(d.source.moduleId, drop.modelData.node.id); d.accept() } }
                }
                MouseArea { anchors.fill: parent; onClicked: ed.store.select(ed.bar.id, [drop.modelData.node.id]) }
            }
        }
    }
    StudioSection {
        objectName: "barsModuleLibrary"
        visible: ed.shows("library")
        title: "Biblioteca de módulos"
        summary: M.templates.length + " incluidos · " + ed.store.moduleTemplates.length + " propios"
        symbol: "grid"
        BarModuleLibrary { ed: ed }
    }
    // ------------------------------------------------------------ Dock (Estructura)
    BarDockPanel { visible: ed.shows("dock"); ed: ed }
    // Estructura › Propiedades del dock: la barra principal (barra superior de Rory).
    Loader {
        Layout.fillWidth: true
        active: ed.category === "maindock" && !!ed.store.mainBar
        visible: active
        sourceComponent: MainBarDockPanel { ed: ed }
    }
    StudioSection {
        objectName: "dockModuleOptions"
        visible: ed.shows("dock") && !!ed.node && ed.node.type === "module" && !!ed.node.props && Dock.inDock(ed.bar, ed.node.id)
        title: ed.node ? "Opciones · " + ed.node.name : ""
        symbol: "sliders"
        PropsEditor { target: ed.node && ed.node.props ? ed.node : null; visible: !!ed.node && !!ed.node.props }
    }
    BarModuleEditor { visible: ed.shows("module"); ed: ed }
    BarFxEditor { ed: ed }
    BarMenuEditor { ed: ed }

    // ------------------------------------------------------------ Ventanas
    StudioSection {
        objectName: "barsWindows"
        visible: ed.shows("windows") && !!ed.bar
        title: "Relación con las ventanas"
        summary: ed.bar ? ({below: "Detrás de las ventanas", above: "Encima de las ventanas", top: "Siempre visible"})[ed.bar.stacking] + (ed.bar.reserve && ed.bar.placement === "edge" ? " · reserva espacio" : "") : ""
        symbol: "window"
        BarPick { ctx: ed; target: ed.bar; path: "stacking"; title: "Capa"; ids: ["below", "above", "top"]; labels: ["Detrás de las ventanas normales", "Encima de las ventanas", "Siempre visible (también sobre pantalla completa)"] }
        BarFlag { ctx: ed; target: ed.bar; path: "reserve"; text: "Reservar espacio (las ventanas no la tapan)"; enabled: !ed.barLocked && !!ed.bar && ed.bar.placement === "edge" }
        StudioHint { text: ed.bar && ed.bar.placement === "free" ? "Una barra libre no puede reservar espacio: el compositor solo lo permite a superficies ancladas a un borde. Colócala en un borde para usarlo." : "Reserva su grosor más la separación del borde. Solo las zonas con contenido reciben el puntero; los huecos transparentes y las capas decorativas lo dejan pasar." }
        BarFlag { ctx: ed; target: ed.bar; path: "enabled"; text: "Mostrar esta barra (desactívalo para ocultarla)" }
    }

    // ------------------------------------------------------------ Formas
    StudioSection {
        objectName: "barsShapes"
        visible: ed.shows("shapes") && !!ed.shape
        title: "Forma de " + (ed.shapeOwner === ed.bar ? "la barra" : "«" + (ed.shapeOwner ? ed.shapeOwner.name : "") + "»")
        summary: ed.shape ? G.shapeNames[ed.shape.kind] : ""
        symbol: "shape"
        BarPick { ctx: ed; target: ed.shapeOwner; path: ed.shapePath + ".kind"; title: "Tipo"; ids: G.shapeKinds.filter(k => k !== "svg" || (ed.shape && ed.shape.kind === "svg")); labels: G.shapeKinds.filter(k => k !== "svg" || (ed.shape && ed.shape.kind === "svg")).map(k => G.shapeNames[k]) }
        ColumnLayout {
            Layout.fillWidth: true; spacing: 6
            visible: !!ed.shape && ed.shape.kind === "rect"
            Label { text: "Esquinas (cada una por separado)"; color: ed.ui.label }
            Repeater {
                model: ["Arriba a la izquierda", "Arriba a la derecha", "Abajo a la derecha", "Abajo a la izquierda"]
                delegate: ColumnLayout {
                    id: cornerRow
                    required property string modelData
                    required property int index
                    Layout.fillWidth: true; spacing: 2
                    BarNum { ctx: ed; target: ed.shapeOwner; path: ed.shapePath + ".corners." + cornerRow.index; label: cornerRow.modelData; from: 0; to: 200; suffix: " px" }
                    BarPick { ctx: ed; target: ed.shapeOwner; path: ed.shapePath + ".cornerStyles." + cornerRow.index; title: "Terminación"; ids: G.cornerStyles; labels: G.cornerStyles.map(k => G.cornerNames[k]) }
                }
            }
            StudioButton { text: "Igualar las cuatro a la primera"; kind: "ghost"; enabled: !ed.barLocked
                onClicked: { ed.set(ed.shapeOwner, ed.shapePath + ".corners", [0, 1, 2, 3].map(() => ed.shape.corners[0]), ""); ed.set(ed.shapeOwner, ed.shapePath + ".cornerStyles", [0, 1, 2, 3].map(() => ed.shape.cornerStyles[0]), "") } }
        }
        BarNum { ctx: ed; target: ed.shapeOwner; path: ed.shapePath + ".sides"; label: "Lados"; from: 3; to: 24; visible: !!ed.shape && ed.shape.kind === "polygon" }
        BarNum { ctx: ed; target: ed.shapeOwner; path: ed.shapePath + ".star"; label: "Estrella (hundimiento de los lados)"; from: 0; to: .95; decimals: 2; visible: !!ed.shape && ed.shape.kind === "polygon" }
        BarNum { ctx: ed; target: ed.shapeOwner; path: ed.shapePath + ".inset"; label: "Inclinación de los lados"; from: -.5; to: .5; decimals: 2; visible: !!ed.shape && ed.shape.kind === "trapezoid" }
        BarNum { ctx: ed; target: ed.shapeOwner; path: ed.shapePath + ".apex"; label: "Posición del vértice"; from: 0; to: 1; decimals: 2; visible: !!ed.shape && ed.shape.kind === "triangle" }
        BarNum { ctx: ed; target: ed.shapeOwner; path: ed.shapePath + ".round"; label: "Redondeo de los vértices"; from: 0; to: 100; suffix: " px"; visible: !!ed.shape && ["triangle", "diamond", "trapezoid", "polygon"].indexOf(ed.shape.kind) >= 0 }
        ColumnLayout {
            Layout.fillWidth: true; spacing: 6
            visible: !!ed.shape && ed.shape.kind === "path"
            StudioHint { text: "Forma libre: activa «Editar puntos» y arrastra los puntos en el escritorio. Elige un punto para añadir otro a continuación, quitarlo o convertir su segmento en curva (aparecen dos tiradores)." }
            StudioToggle { objectName: "barsPointEdit"; text: "Editar puntos en el escritorio"; checked: ed.store.editorPrefs.pointEdit; onToggled: { ed.store.setPref("pointEdit", checked); if (checked) ed.store.dragging = true } }
            Label { text: !ed.shape || !ed.shape.points ? "" : ed.store.pointIndex >= 0 ? "Punto elegido: " + (ed.store.pointIndex + 1) + " de " + ed.shape.points.length : ed.shape.points.length + " puntos · ninguno elegido"; color: ed.ui.muted }
            Flow {
                Layout.fillWidth: true; spacing: 6
                StudioButton { text: "Añadir punto"; symbol: "plus"; enabled: !ed.barLocked; onClicked: ed.store.addPoint(ed.shapeOwner.id) }
                StudioButton { text: "Quitar punto"; symbol: "minus"; enabled: !ed.barLocked && !!ed.shape && !!ed.shape.points && ed.shape.points.length > 3; onClicked: ed.store.removePoint(ed.shapeOwner.id) }
                StudioButton { text: "Recto ↔ curvo"; enabled: !ed.barLocked && ed.store.pointIndex >= 0; onClicked: ed.store.togglePointCurve(ed.shapeOwner.id) }
            }
            BarFlag { ctx: ed; target: ed.shapeOwner; path: ed.shapePath + ".closed"; text: "Forma cerrada" }
        }
        StudioHint { visible: !!ed.shape && ed.shape.kind === "svg"; text: "Forma importada de un SVG: solo se usan sus trazados vectoriales (nunca scripts ni contenido activo)." }
        Flow {
            Layout.fillWidth: true; spacing: 6
            StudioButton { text: "Convertir en forma libre (puntos)"; enabled: !ed.barLocked && !!ed.shape && ed.shape.kind !== "path"; onClicked: ed.store.toPath(ed.shapeOwner.id) }
            StudioButton { text: "Forma desde un SVG…"; symbol: "import"; enabled: !ed.barLocked; onClicked: svgPicker.open() }
        }
    }
    StudioSection {
        objectName: "barsAddShape"
        visible: ed.shows("shapes") && !!ed.bar
        title: "Añadir forma"
        summary: "Como capa nueva"
        symbol: "plus"
        Flow {
            Layout.fillWidth: true; spacing: 6
            Repeater {
                model: G.shapeKinds.filter(k => k !== "svg")
                delegate: StudioButton { required property string modelData; objectName: "barAddShape_" + modelData; text: G.shapeNames[modelData]; enabled: !ed.barLocked; onClicked: ed.store.addShape(modelData) }
            }
        }
    }
    StudioNotice { visible: ed.shows("shapes") && !!ed.bar && !ed.shape; symbol: "info"; title: "Sin forma"; text: "El elemento elegido no tiene forma propia. Elige la barra, un contenedor, una capa o un recorte." }

    // ------------------------------------------------------------ Recortes
    StudioSection {
        objectName: "barsCuts"
        visible: ed.shows("cuts") && !!ed.cutOwner
        title: "Recortes de " + (ed.cutOwner === ed.bar ? "la barra" : "«" + (ed.cutOwner ? ed.cutOwner.name : "") + "»")
        summary: ed.cutOwner ? ed.cutOwner.appearance.cuts.length + " recortes" : ""
        symbol: "shape"
        StudioHint { text: "Los recortes no son destructivos: cada uno es una figura que puedes mover, girar, duplicar, desactivar o borrar cuando quieras. Las zonas quitadas también dejan pasar el puntero (por franjas de 2 px en los bordes inclinados o curvos)." }
        Repeater {
            model: visible ? (ed.cutOwner ? ed.cutOwner.appearance.cuts : []) : []   // fase 6: oculto = sin delegados
            delegate: RowLayout {
                id: cutRow
                required property var modelData
                Layout.fillWidth: true; spacing: 4
                StudioButton { Layout.fillWidth: true; alignLeft: true; objectName: "barCut_" + cutRow.modelData.id
                    text: cutRow.modelData.name + " · " + G.opNames[cutRow.modelData.op].split(" (")[0] + (cutRow.modelData.enabled ? "" : " · desactivado")
                    kind: ed.store.selection.indexOf(cutRow.modelData.id) >= 0 ? "primary" : "normal"
                    onClicked: { ed.finish(); ed.store.select(ed.bar.id, [cutRow.modelData.id]) } }
                StudioToolButton { text: cutRow.modelData.enabled ? "👁" : "◌"; Accessible.name: cutRow.modelData.enabled ? "Desactivar" : "Activar"; onClicked: ed.store.setPath(cutRow.modelData.id, "enabled", !cutRow.modelData.enabled, "") }
                StudioToolButton { text: "⧉"; Accessible.name: "Duplicar"; onClicked: ed.store.duplicateNode(cutRow.modelData.id) }
                StudioToolButton { text: "✕"; Accessible.name: "Eliminar"; onClicked: ed.store.removeNode(cutRow.modelData.id) }
            }
        }
        Label { text: "Añadir recorte"; color: ed.ui.label }
        Flow {
            Layout.fillWidth: true; spacing: 6
            Repeater {
                model: G.cutPresets
                delegate: StudioButton { required property var modelData; objectName: "barAddCut_" + modelData.id; text: modelData.name; symbol: "plus"; enabled: !ed.barLocked
                    onClicked: ed.store.addCut(ed.cutOwner === ed.bar ? "" : ed.cutOwner.id, modelData.id) }
            }
        }
    }
    StudioSection {
        objectName: "barsCutInspector"
        visible: ed.shows("cuts") && !!ed.node && ed.node.type === "cut"
        title: ed.node ? "Recorte · " + ed.node.name : ""
        symbol: "sliders"
        Words { target: ed.node && ed.node.type === "cut" ? ed.node : null; path: "name"; label: "Nombre" }
        BarPick { ctx: ed; target: ed.node && ed.node.type === "cut" ? ed.node : null; path: "op"; title: "Operación"; ids: G.ops; labels: G.ops.map(o => G.opNames[o]) }
        BarPick { ctx: ed; target: ed.node && ed.node.type === "cut" ? ed.node : null; path: "target"; title: "Afecta a"; ids: ["fill", "all"]; labels: ["Solo el fondo de este elemento", "Todo su contenido (módulos y capas que contiene)"] }
        BarFlag { ctx: ed; target: ed.node && ed.node.type === "cut" ? ed.node : null; path: "enabled"; text: "Activo" }
        StudioHint { text: "Forma del recorte: categoría Formas. Posición, tamaño y giro: Transformación o directamente en el escritorio." }
    }
    StudioNotice { visible: ed.shows("cuts") && !!ed.bar && !ed.cutOwner; symbol: "info"; title: "Sin recortes"; text: "Elige la barra, un contenedor o una capa para recortarlos." }

    // ------------------------------------------------------------ Apariencia
    StudioSection {
        objectName: "barsBackdrop"
        visible: ed.shows("appearance") && !!ed.bar && ed.look === ed.bar
        title: "Desenfoque real de Hyprland"
        summary: ed.bar && ed.bar.backdrop.blur ? "Activado" : "Desactivado"
        symbol: "waves"
        StudioHint { text: "Lo hace el compositor: desenfoca el escritorio y las ventanas que hay DETRÁS de la barra, solo donde la barra dibuja algo (usa un relleno semitransparente). La intensidad es la global de Hyprland. No es el «Desenfoque del dibujo» de Efectos, que solo difumina el propio dibujo. Requiere decoration:blur activado en Hyprland." }
        BarFlag { ctx: ed; target: ed.bar; path: "backdrop.blur"; text: "Desenfocar lo que hay detrás de esta barra" }
        Label { Layout.fillWidth: true; visible: !!ed.bar && ed.bar.backdrop.blur && ed.store.blurError !== ""; text: "Hyprland no aceptó la regla: " + ed.store.blurError; color: ed.ui.danger; wrapMode: Text.WordWrap }
    }
    BarLookEditor { ctx: ed; target: ed.shows("appearance") ? ed.look : null; visible: ed.shows("appearance") && !!ed.look }
    StudioSection {
        objectName: "barsStyleClipboard"
        visible: ed.shows("appearance") && !!ed.look
        title: "Copiar y pegar estilo"
        summary: ed.store.styleClipboard ? "Hay un estilo copiado" : "Relleno, contorno, efectos y opacidad"
        symbol: "copy"
        expanded: false
        Flow {
            Layout.fillWidth: true; spacing: 6
            StudioButton { objectName: "barsCopyStyle"; text: "Copiar estilo"; symbol: "copy"; onClicked: ed.store.copyStyle(ed.look.id) }
            StudioButton { objectName: "barsPasteStyle"; text: "Pegar en la selección"; enabled: !!ed.store.styleClipboard && !ed.barLocked
                onClicked: ed.store.pasteStyle(ed.store.selection.length ? ed.store.selection : [ed.look.id]) }
        }
    }
    StudioThemePicker {
        visible: ed.shows("appearance") && !!ed.bar && ed.look === ed.bar
        title: "Tema de la barra (colores vinculados)"
        theme: ed.bar ? ed.bar.theme : "crimson"
        onChosen: value => ed.set(ed.bar, "theme", value, "")
    }
    StudioSection {
        objectName: "barsModuleLook"
        visible: ed.shows("appearance") && !!ed.bar && ed.look === ed.bar
        title: "Iconos y textos de los módulos"
        symbol: "palette"
        expanded: false
        StudioHint { text: "Estos colores forman la paleta del sistema de la barra: los colores «vinculados» de formas y capas los siguen." }
        BarColor { ctx: ed; target: ed.bar; path: "look.iconColor"; label: "Iconos" }
        BarColor { ctx: ed; target: ed.bar; path: "look.textColor"; label: "Textos" }
        BarColor { ctx: ed; target: ed.bar; path: "look.activeColor"; label: "Elemento activo" }
        BarColor { ctx: ed; target: ed.bar; path: "look.hoverColor"; label: "Al pasar el cursor" }
        BarNum { ctx: ed; target: ed.bar; path: "look.iconSize"; label: "Tamaño de los iconos"; from: 8; to: 64; suffix: " px" }
        BarNum { ctx: ed; target: ed.bar; path: "look.textSize"; label: "Tamaño del texto"; from: 6; to: 40; suffix: " px" }
        BarNum { ctx: ed; target: ed.bar; path: "look.radius"; label: "Redondeo de los botones"; from: 0; to: 40; suffix: " px" }
    }
    StudioNotice { visible: ed.shows("appearance") && !!ed.bar && !ed.look; symbol: "info"; title: "Sin apariencia propia"; text: "Un recorte o la capa de contenido no tienen relleno propio. Elige la barra, un contenedor o una capa." }

    // ------------------------------------------------------------ Recursos gráficos
    StudioSection {
        id: imageInspector
        objectName: "barsImageInspector"
        readonly property var img: ed.node && ed.node.kind === "image" ? ed.node : null
        readonly property var info: img ? ed.store.library.infoOf(img.image.resource) : null
        visible: ed.shows("resources") && !!img
        title: img ? "Imagen · " + img.name : ""
        summary: info ? info.width + " × " + info.height + (info.animated ? " · animada" : "") : ""
        symbol: "image"
        BarResourcePick { ctx: ed; target: imageInspector.img; path: "image.resource"; label: "Recurso" }
        BarPick { ctx: ed; target: imageInspector.img; path: "image.fit"; title: "Ajuste"; ids: ["contain", "cover", "stretch", "tile"]; labels: ["Proporcional (contener)", "Llenar (recortando)", "Estirar", "Repetir (mosaico)"] }
        StudioButton { text: "Tamaño original del recurso"; kind: "ghost"; enabled: !!imageInspector.info && !ed.barLocked
            onClicked: { ed.set(imageInspector.img, "width", imageInspector.info.width, ""); ed.set(imageInspector.img, "height", imageInspector.info.height, "") } }
        StudioButton { text: "Ajustar el alto a la proporción"; kind: "ghost"; enabled: !!imageInspector.info && !ed.barLocked
            onClicked: ed.set(imageInspector.img, "height", Math.max(1, Math.round(imageInspector.img.width * imageInspector.info.height / imageInspector.info.width)), "") }
        Label { text: "Recorte de la imagen (fracción)"; color: ed.ui.label }
        BarNum { ctx: ed; target: imageInspector.img; path: "image.crop.x"; label: "Desde la izquierda"; from: 0; to: 1; decimals: 2 }
        BarNum { ctx: ed; target: imageInspector.img; path: "image.crop.y"; label: "Desde arriba"; from: 0; to: 1; decimals: 2 }
        BarNum { ctx: ed; target: imageInspector.img; path: "image.crop.width"; label: "Ancho visible"; from: .01; to: 1; decimals: 2 }
        BarNum { ctx: ed; target: imageInspector.img; path: "image.crop.height"; label: "Alto visible"; from: .01; to: 1; decimals: 2 }
        BarColor { ctx: ed; target: imageInspector.img; path: "image.tint"; allowEmpty: true; label: "Tinte" }
        BarNum { ctx: ed; target: imageInspector.img; path: "image.tintAmount"; label: "Intensidad del tinte"; from: 0; to: 1; decimals: 2; visible: !!imageInspector.img && imageInspector.img.image.tint !== "" }
        BarFlag { ctx: ed; target: imageInspector.img; path: "image.smooth"; text: "Suavizado (desactívalo para pixel art)" }
        StudioHint { text: "Posición, tamaño, rotación, volteo, origen y opacidad: Transformación. Orden: Capas. Por defecto la imagen es decoración: no recibe el puntero." }
    }
    StudioSection {
        id: animSection
        objectName: "barsAnimation"
        readonly property var img: ed.node && ed.node.kind === "image" ? ed.node : null
        readonly property var info: img ? ed.store.library.infoOf(img.image.resource) : null
        visible: ed.shows("resources") && !!info && info.animated
        title: "Animación"
        summary: img && img.image.anim.playing ? "Reproduciendo" : "En pausa"
        symbol: "play"
        StudioHint { text: "Se reproduce de verdad (GIF y WebP animado). Se pausa sola cuando la barra no se ve. «Límite de fps» 0 = el del archivo." }
        BarFlag { ctx: ed; target: animSection.img; path: "image.anim.playing"; text: "Reproducir" }
        BarNum { ctx: ed; target: animSection.img; path: "image.anim.speed"; label: "Velocidad"; from: .1; to: 4; decimals: 2; suffix: "×" }
        BarNum { ctx: ed; target: animSection.img; path: "image.anim.loops"; label: "Repeticiones (0 = continua, 1 = una sola vez)"; from: 0; to: 50 }
        BarNum { ctx: ed; target: animSection.img; path: "image.anim.frame"; label: "Fotograma fijo (en pausa)"; from: 0; to: Math.max(0, (animSection.info ? animSection.info.frames : 1) - 1) }
        BarNum { ctx: ed; target: animSection.img; path: "image.anim.fps"; label: "Límite de fotogramas por segundo"; from: 0; to: 60 }
        StudioButton { text: "Reiniciar"; symbol: "refresh"; onClicked: ed.store.restartAnimation(animSection.img.id) }
    }
    BarLibraryPanel { ctx: ed; visible: ed.shows("resources") }

    // ------------------------------------------------------------ Textos
    StudioSection {
        id: textInspector
        objectName: "barsText"
        readonly property var t: ed.node && ed.node.kind === "text" ? ed.node : null
        visible: ed.shows("texts") && !!t
        title: t ? "Texto · " + t.name : ""
        symbol: "list"
        Words { target: textInspector.t; path: "text.text"; label: "Texto" }
        Words { target: textInspector.t; path: "text.family"; label: "Tipo de letra (vacío = el del sistema)"; placeholder: "Por ejemplo: Inter, JetBrains Mono" }
        BarNum { ctx: ed; target: textInspector.t; path: "text.size"; label: "Tamaño"; from: 4; to: 200; suffix: " px" }
        BarNum { ctx: ed; target: textInspector.t; path: "text.weight"; label: "Grosor"; from: 100; to: 900; step: 100 }
        BarFlag { ctx: ed; target: textInspector.t; path: "text.italic"; text: "Cursiva" }
        BarNum { ctx: ed; target: textInspector.t; path: "text.spacing"; label: "Espaciado entre letras"; from: -10; to: 60; decimals: 1; suffix: " px" }
        BarNum { ctx: ed; target: textInspector.t; path: "text.lineHeight"; label: "Interlineado"; from: .5; to: 4; decimals: 2 }
        BarPick { ctx: ed; target: textInspector.t; path: "text.align"; title: "Alineación"; ids: ["left", "center", "right"]; labels: ["Izquierda", "Centro", "Derecha"] }
        BarPick { ctx: ed; target: textInspector.t; path: "text.valign"; title: "Vertical"; ids: ["top", "center", "bottom"]; labels: ["Arriba", "Centro", "Abajo"] }
        BarFlag { ctx: ed; target: textInspector.t; path: "text.outline.enabled"; text: "Contorno de las letras" }
        BarColor { ctx: ed; target: textInspector.t && textInspector.t.text.outline.enabled ? textInspector.t : null; path: "text.outline.color"; opacityPath: "text.outline.opacity"; label: "Color del contorno" }
        BarNum { ctx: ed; target: textInspector.t && textInspector.t.text.outline.enabled ? textInspector.t : null; path: "text.outline.width"; label: "Grosor del contorno"; from: .5; to: 12; decimals: 1; suffix: " px" }
        StudioHint { text: "Color o degradado del texto: Apariencia › Relleno. Sombra y resplandor: Apariencia › Efectos. Rotación y opacidad: Transformación." }
    }
    StudioSection {
        objectName: "barsAddText"
        visible: ed.shows("texts") && !!ed.bar
        title: "Añadir texto o separador"
        symbol: "plus"
        StudioHint { text: "Textos y separadores decorativos independientes de los módulos. El texto interno de cada módulo se personalizará en la fase 3." }
        Flow {
            Layout.fillWidth: true; spacing: 6
            StudioButton { objectName: "barAddText"; text: "Texto"; symbol: "plus"; enabled: !ed.barLocked; onClicked: ed.store.addLayer("text") }
            StudioButton { text: "Separador: línea"; enabled: !ed.barLocked; onClicked: { const id = ed.store.addShape("line"); if (id) { ed.store.setPath(id, "width", 2, ""); ed.store.setPath(id, "height", Math.max(8, Math.round(ed.bar.height * .6)), ""); ed.store.setPath(id, "name", "Separador", "") } } }
            StudioButton { text: "Separador: punto"; enabled: !ed.barLocked; onClicked: { const id = ed.store.addShape("ellipse"); if (id) { ed.store.setPath(id, "width", 6, ""); ed.store.setPath(id, "height", 6, ""); ed.store.setPath(id, "name", "Separador", "") } } }
            StudioButton { text: "Separador: rombo"; enabled: !ed.barLocked; onClicked: { const id = ed.store.addShape("diamond"); if (id) { ed.store.setPath(id, "width", 8, ""); ed.store.setPath(id, "height", 8, ""); ed.store.setPath(id, "name", "Separador", "") } } }
            StudioButton { text: "Separador: símbolo"; enabled: !ed.barLocked; onClicked: { const id = ed.store.addLayer("text", {name: "Separador", width: 24, height: 24}); if (id) ed.store.setPath(id, "text.text", "•", "") } }
        }
    }

    // ------------------------------------------------------------ Capas
    BarLayersPanel { ctx: ed; visible: ed.shows("layers") && !!ed.bar }

    // ------------------------------------------------------------ Perfiles
    StudioSection {
        objectName: "barsProfiles"
        visible: ed.shows("profiles")
        title: "Importar y exportar"
        symbol: "save"
        StudioHint { text: "Un perfil guarda la composición completa: barras, contenedores, formas, recortes, capas, apariencia, posiciones y los recursos que usa. La exportación (.rorybar) incluye las imágenes, así no depende de dónde estaban los archivos; no incluye contraseñas ni datos de servicios. Al importar se crea siempre un perfil nuevo (nunca se sobrescribe otro) y cada recurso se verifica. Guardar, cargar, duplicar, renombrar y eliminar: barra de perfiles de arriba («Cambiar a…» y ⋯)." }
        Flow {
            Layout.fillWidth: true; spacing: 6
            StudioButton { objectName: "barsImport"; text: "Importar…"; symbol: "import"; onClicked: importer.open() }
            StudioButton { objectName: "barsExport"; text: "Exportar el perfil activo…"; symbol: "save"; onClicked: exporter.open() }
        }
        Label { Layout.fillWidth: true; visible: ed.store.profileManager.transferInfo !== ""; text: ed.store.profileManager.transferInfo; color: ed.ui.muted; wrapMode: Text.WordWrap }
    }
    // Fase 6: biblioteca final de diseños preestablecidos.
    BarDesignLibrary { ed: ed; visible: ed.shows("profiles") }
    StudioSection {
        objectName: "barsDemos"
        visible: ed.shows("profiles")
        title: "Perfiles de demostración"
        summary: "7 composiciones + 10 de comportamientos"
        symbol: "star"
        StudioHint { text: "Añade siete perfiles de ejemplo: minimalista translúcida, dock flotante, barra fragmentada con cortes diagonales, stickers que sobresalen, formas irregulares con degradados, decoración GIF animada y composición de varias barras. No se activan solos: elígelos en «Cambiar a…». Son diseños normales, editables por completo." }
        StudioButton { objectName: "barsInstallDemos"; text: "Añadir los perfiles de demostración"; symbol: "plus"; enabled: !ed.store.library.busy; onClicked: ed.store.profileManager.installDemos() }
        StudioHint { text: "Comportamientos (fase 4): isla multimedia, isla de notificaciones, dock con ampliación, ocultación inteligente, lateral por proximidad, cápsulas comunicadas, reactiva al audio, transiciones geométricas, estado según la aplicación y fotogramas clave. Tampoco se activan solos." }
        StudioButton { objectName: "barsInstallFxDemos"; text: "Añadir las demostraciones de comportamientos"; symbol: "sparkle"; onClicked: ed.store.profileManager.installFxDemos() }
    }

    StudioNotice {
        visible: !ed.menus && !ed.bar && !ed.shows("bars") && !ed.shows("profiles") && !ed.shows("resources") && !ed.shows("dock") && ed.category !== "maindock"
        symbol: "info"
        title: "Sin barras"
        text: "Crea una barra en Estructura › Barras modulares."
    }
}
