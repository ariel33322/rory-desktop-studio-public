pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "BarEngine.js" as E
import "BarFx.js" as F
import "RoryBarStyle.js" as Style
import "StudioStyle.js" as S
import "edit"

// Rory Bar Studio › Estructura › Propiedades del dock: la barra superior de Rory (la
// barra principal, «rorybar») reunida en un solo lugar. No es otro componente ni otro
// almacén: cada control escribe exactamente donde lee el componente visible.
//  · Medidas de iconos, botones, espacios y reloj → ajustes de RoryBar ([RoryBarStyle]
//    en .studio-settings.ini), que dibujan las partes nativas (RoryBarPart) y RoryBar.qml.
//  · Geometría, fondo, ocultación y animaciones → la barra principal en .taskbars.ini
//    (la misma que editan Transformación, Apariencia, Visibilidad…), con deshacer.
// Con el motor «original», el primer cambio de la barra la pasa al motor personalizado
// con el mismo aspecto (como el resto de herramientas); «Deshacer» lo revierte.
ColumnLayout {
    id: dp
    objectName: "mainBarDockPanel"
    required property var ed
    readonly property var ui: S.of(palette)
    readonly property var store: ed.store
    readonly property var studio: ed.studio
    readonly property var bar: store.mainBar
    readonly property bool original: store.mainOriginal
    readonly property var style: studio && studio.roryBarStyle ? studio.roryBarStyle : Style.defaults()
    readonly property real k: Style.scaleOf(style)
    readonly property var fx: bar && bar.fx ? bar.fx : null
    readonly property bool horizontal: !!bar && (bar.edge === "top" || bar.edge === "bottom")
    readonly property bool wide: width >= 980
    Layout.fillWidth: true
    spacing: 12

    // Mientras este panel está abierto, la barra se mantiene a la vista para ver cada
    // cambio (reclamo de visibilidad con la API pública de BarFxBar; al cerrar el panel
    // se retira y la ocultación sigue exactamente como estaba configurada).
    readonly property string holdKey: "studio-dock"
    readonly property bool holding: visible && !!studio && studio.page === "taskbars"
    function hold(on) {
        for (const s of store.surfaces || []) {
            if (!s || s.barId !== E.MAIN_ID || !s.fxBar) continue
            if (on) s.fxBar.claimVisible(holdKey, true, 95, 0, "restore", false)
            else s.fxBar.unclaimVisible(holdKey)
        }
    }
    Timer { id: holdTimer; interval: 60; onTriggered: dp.hold(dp.holding) }
    Connections { target: dp.store; function onSurfacesChanged() { holdTimer.restart() } }
    // Un cambio de la barra puede recrear su control de visibilidad: se reafirma.
    Connections { target: dp.store; function onDocumentChanged() { if (dp.holding) holdTimer.restart() } }
    onHoldingChanged: hold(holding)
    Component.onCompleted: holdTimer.restart()
    Component.onDestruction: hold(false)

    // ------------------------------------------------------------ escritura
    function setBar(path, value, merge) { if (bar) store.setPath(bar.id, path, value, merge === undefined ? E.MAIN_ID + "/dock/" + path : merge) }
    function setNode(id, path, value) { if (bar && E.find(bar, id)) store.setPath(id, path, value, E.MAIN_ID + "/dock/" + id + "/" + path) }
    function setStyle(key, value) { if (studio && studio.editRoryBar) studio.editRoryBar(key, value) }
    function open(category) { ed.finish(); store.select(E.MAIN_ID, []); ed.categoryRequested(category) }
    // Alto, márgenes y relleno: con el motor original son ajustes de RoryBar; con el
    // personalizado, propiedades de la barra.
    readonly property real barHeight: bar ? (original ? style.height : horizontal ? bar.height : bar.width) : 0
    function setHeight(v) { if (original) setStyle("height", Math.max(30, Math.min(64, v))); else setBar(horizontal ? "height" : "width", v) }
    readonly property real barInset: bar ? (original ? style.sideMargin : bar.inset) : 0
    function setInset(v) { if (original) setStyle("sideMargin", Math.min(400, v)); else setBar("inset", v) }
    readonly property real innerPadding: original ? style.padding : (() => { const n = bar ? E.find(bar, E.MAIN_ID + "-start") : null; return n && n.arrange && n.arrange.margins ? n.arrange.margins[3] : style.padding })()
    function setPadding(v) {
        if (original) { setStyle("padding", Math.max(16, Math.min(120, v))); return }
        const s = E.find(bar, E.MAIN_ID + "-start"), e = E.find(bar, E.MAIN_ID + "-end")
        if (s && s.arrange) { const m = s.arrange.margins.slice(); m[3] = v; setNode(s.id, "arrange.margins", m) }
        if (e && e.arrange) { const m = e.arrange.margins.slice(); m[1] = v; setNode(e.id, "arrange.margins", m) }
    }
    readonly property real statusGap: (() => { const n = !original && bar ? E.find(bar, E.MAIN_ID + "-end") : null; return n ? n.spacing : style.statusSpacing })()
    function setStatusGap(v) { setStyle("statusSpacing", Math.min(24, v)); if (!original) setNode(E.MAIN_ID + "-end", "spacing", v) }
    readonly property real startGap: (() => { const n = bar ? E.find(bar, E.MAIN_ID + "-start") : null; return n ? n.spacing : 9 })()
    // Escala: multiplica todas las medidas de las partes; el alto de la barra la acompaña.
    function setScale(v) {
        if (!bar) return
        v = Math.round(v * 100) / 100
        if (original && !store.mainUseModular()) return
        const old = k
        setStyle("scale", v)
        const key = horizontal ? "height" : "width"
        const h = store.mainBar ? store.mainBar[key] : 0
        if (h > 0 && old > 0) store.setPath(E.MAIN_ID, key, Math.max(16, Math.round(h * v / old)), E.MAIN_ID + "/dock/scale")
    }
    // Ampliación tipo dock: vive en los grupos de la barra (indicadores y espacios de
    // trabajo), que son los que reparten el tamaño entre sus elementos.
    readonly property var magnifyGroups: [E.MAIN_ID + "-end", E.MAIN_ID + "-start"]
    readonly property var magnifyNode: bar ? E.find(bar, E.MAIN_ID + "-end") : null
    readonly property var magnify: magnifyNode && magnifyNode.fx ? magnifyNode.fx.magnify : null
    function setMagnify(key, value) {
        if (!bar) return
        if (original && !store.mainUseModular()) return
        store.editWorking(list => {
            const b = list.find(x => x.id === E.MAIN_ID)
            for (const id of magnifyGroups) {
                const n = b ? E.find(b, id) : null
                if (!n) continue
                if (!n.fx) n.fx = F.fxDefaults(false)
                n.fx.magnify[key] = value
            }
        }, key === "enabled" ? "" : E.MAIN_ID + "/dock/magnify/" + key)
    }
    // Borde y orientación juntos (izquierda/derecha = vertical).
    // El grosor de la barra está en «alto» si es horizontal y en «ancho» si es vertical:
    // al girarla se intercambian, y la zona de activación del borde pasa al borde nuevo.
    function setEdge(edge) {
        if (!bar || edge === bar.edge) return
        const vertical = edge === "left" || edge === "right"
        const wasVertical = bar.edge === "left" || bar.edge === "right"
        const ch = {placement: "edge", edge: edge, orientation: vertical ? "vertical" : "horizontal"}
        if (vertical !== wasVertical) { ch.width = bar.height; ch.height = bar.width }
        if (bar.fx && bar.fx.zones) {
            const z = F.copy(bar.fx.zones)
            for (const zone of z) if (zone.kind === "edge" && zone.edge === bar.edge) zone.edge = edge
            const fxNext = F.copy(bar.fx); fxNext.zones = z; ch.fx = fxNext
        }
        store.editBar(bar.id, ch, "")
    }
    // Alto mínimo para que quepan los iconos, botones y espacios de trabajo con la escala actual.
    readonly property int fitHeight: Math.round(Math.max(style.buttonSize, style.iconSize + 11, style.workspaceSize, 32) * k + 8)

    // ------------------------------------------------------------ cabecera
    StudioSection {
        objectName: "mainDockSummary"
        Layout.fillWidth: true
        title: "Dock · barra principal"
        symbol: "topbar"
        summary: !dp.bar ? "No hay barra principal" : (dp.bar.enabled ? "Visible" : "Oculta") + " · " + (dp.original ? "diseño original" : "personalizada")
            + " · " + Math.round(dp.barHeight) + " px de alto · escala " + Math.round(dp.k * 100) + " %"
        StudioHint {
            text: "Es la barra que ves arriba en el escritorio (no se crea otra). Cada cambio se aplica al momento, se guarda solo y se conserva al reiniciar Rory. «Deshacer» (arriba) revierte cualquier paso. Para seleccionarla desde el escritorio, haz clic derecho sobre ella o usa «Editar sobre el escritorio»."
        }
        StudioNotice {
            visible: dp.original
            symbol: "info"
            title: "Diseño original"
            text: "Ahora la dibuja RoryBar original. Los tamaños de iconos, botones y texto se aplican tal cual. La escala, la ampliación y los cambios de la barra (márgenes del borde, fondo, ocultación…) la pasan al motor personalizado con el mismo aspecto."
        }
        RowLayout {
            Layout.fillWidth: true; spacing: 10
            StudioToggle { objectName: "mainDockEnabled"; text: "Mostrar la barra"; checked: !!dp.bar && dp.bar.enabled; onToggled: dp.store.setMainEnabled(checked) }
            Item { Layout.fillWidth: true }
            StudioButton { text: "Seleccionarla en el escritorio"; symbol: "pointer"; onClicked: { dp.ed.finish(); dp.store.select(E.MAIN_ID, []); EditBus.setDesktop(true) } }
        }
    }

    GridLayout {
        Layout.fillWidth: true
        columns: dp.wide ? 2 : 1
        columnSpacing: 12; rowSpacing: 12

        // -------------------------------------------------------- tamaño
        StudioSection {
            objectName: "mainDockSize"
            Layout.fillWidth: true; Layout.alignment: Qt.AlignTop; Layout.preferredWidth: 1
            title: "Tamaño y escala"
            symbol: "resize"
            summary: "Iconos " + dp.style.iconSize + " px · botones " + dp.style.buttonSize + " px"
            VisualizerSlider {
                objectName: "mainDockScale"
                Layout.fillWidth: true
                controller: dp.ed.inputs; explanation: "Agranda o encoge a la vez iconos, botones, espacios de trabajo, título y reloj. El alto de la barra la acompaña."
                label: "Escala"; from: Style.limits.scale[0]; to: Style.limits.scale[1]; decimals: 2; suffix: "×"
                value: dp.k
                onValueEdited: v => dp.setScale(v)
            }
            StyleNum { key: "iconSize"; objectName: "mainDockIconSize"; label: "Tamaño de los iconos"; suffix: " px" }
            StyleNum { key: "buttonSize"; label: "Ancho de cada botón"; suffix: " px" }
            StyleNum { key: "workspaceSize"; label: "Tamaño de los espacios de trabajo"; suffix: " px" }
            StyleNum { key: "workspaceText"; label: "Texto de los espacios de trabajo"; suffix: " px" }
            StyleNum { key: "clockSize"; label: "Tamaño de la hora"; suffix: " px" }
            StyleNum { key: "dateSize"; label: "Tamaño de la fecha"; suffix: " px" }
            StyleNum { key: "titleSize"; label: "Título de la ventana"; suffix: " px" }
            VisualizerSlider {
                objectName: "mainDockHeight"
                Layout.fillWidth: true
                controller: dp.ed.inputs; explanation: ""
                label: dp.horizontal ? "Alto de la barra" : "Ancho de la barra"
                from: dp.original ? 30 : 16; to: dp.original ? 64 : 200; suffix: " px"
                value: dp.barHeight
                onValueEdited: v => dp.setHeight(Math.round(v))
            }
            RowLayout {
                Layout.fillWidth: true; spacing: 8
                Label { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: dp.ui.muted; font.pixelSize: S.type.caption
                    text: dp.barHeight < dp.fitHeight ? "Los iconos necesitan al menos " + dp.fitHeight + " px." : "Los iconos caben en la barra." }
                StudioButton { objectName: "mainDockFit"; text: "Ajustar el alto a los iconos"; symbol: "resize"; enabled: Math.round(dp.barHeight) !== dp.fitHeight; onClicked: dp.setHeight(dp.fitHeight) }
            }
        }

        // -------------------------------------------------------- separación y márgenes
        StudioSection {
            objectName: "mainDockSpacing"
            Layout.fillWidth: true; Layout.alignment: Qt.AlignTop; Layout.preferredWidth: 1
            title: "Separación y márgenes"
            symbol: "grid"
            summary: "Indicadores " + Math.round(dp.statusGap) + " px · extremos " + Math.round(dp.barInset) + " px"
            VisualizerSlider {
                objectName: "mainDockStatusGap"
                Layout.fillWidth: true; controller: dp.ed.inputs; explanation: ""
                label: "Separación entre indicadores"; from: 0; to: 24; suffix: " px"
                value: dp.statusGap
                onValueEdited: v => dp.setStatusGap(Math.round(v))
            }
            StyleNum { key: "workspaceSpacing"; label: "Separación entre espacios de trabajo"; suffix: " px" }
            VisualizerSlider {
                Layout.fillWidth: true; controller: dp.ed.inputs; explanation: ""
                visible: !dp.original && !!dp.bar && !!E.find(dp.bar, E.MAIN_ID + "-start")
                label: "Separación en el grupo izquierdo"; from: 0; to: 40; suffix: " px"
                value: dp.startGap
                onValueEdited: v => dp.setNode(E.MAIN_ID + "-start", "spacing", Math.round(v))
            }
            VisualizerSlider {
                objectName: "mainDockMargin"
                Layout.fillWidth: true; controller: dp.ed.inputs; explanation: ""
                label: "Separación del borde de la pantalla"; from: 0; to: 200; suffix: " px"
                value: dp.bar ? dp.bar.margin : 0
                onValueEdited: v => dp.setBar("margin", Math.round(v))
            }
            VisualizerSlider {
                objectName: "mainDockInset"
                Layout.fillWidth: true; controller: dp.ed.inputs; explanation: ""
                visible: !!dp.bar && dp.bar.stretch
                label: dp.horizontal ? "Margen a izquierda y derecha" : "Margen arriba y abajo"; from: 0; to: dp.original ? 400 : 900; suffix: " px"
                value: dp.barInset
                onValueEdited: v => dp.setInset(Math.round(v))
            }
            VisualizerSlider {
                objectName: "mainDockPadding"
                Layout.fillWidth: true; controller: dp.ed.inputs; explanation: ""
                label: "Relleno interior en los extremos"; from: dp.original ? 16 : 0; to: 120; suffix: " px"
                value: dp.innerPadding
                onValueEdited: v => dp.setPadding(Math.round(v))
            }
        }

        // -------------------------------------------------------- posición y orientación
        StudioSection {
            objectName: "mainDockPosition"
            Layout.fillWidth: true; Layout.alignment: Qt.AlignTop; Layout.preferredWidth: 1
            title: "Posición y orientación"
            symbol: "pointer"
            summary: dp.bar ? (dp.bar.placement === "free" ? "Libre" : ({top: "Arriba", bottom: "Abajo", left: "Izquierda", right: "Derecha"})[dp.bar.edge]) + " · " + (dp.horizontal ? "horizontal" : "vertical") : ""
            StudioChoiceRow {
                objectName: "mainDockEdge"
                title: "Borde de la pantalla"
                // Las partes de RoryBar (espacios de trabajo, reloj con fecha, título y ornamento)
                // están hechas en horizontal: en vertical se recortan, así que aquí solo arriba o abajo.
                ids: ["top", "bottom"]; labels: ["Arriba (horizontal)", "Abajo (horizontal)"]
                current: dp.bar ? dp.bar.edge : "top"
                onChosen: value => dp.setEdge(value)
            }
            StudioHint {
                text: dp.horizontal ? "Orientación vertical: todavía no. Los espacios de trabajo, el reloj con fecha, el título y el ornamento de RoryBar se dibujan en horizontal y en una barra lateral se recortan. Abajo, el ornamento central conserva su forma pensada para arriba."
                    : "La barra está en un lateral: sus partes de RoryBar se recortan en vertical. Elige «Arriba» o «Abajo» para volver a horizontal."
            }
            StudioToggle { text: "Ocupar todo el borde"; checked: !!dp.bar && dp.bar.stretch; onToggled: dp.setBar("stretch", checked, "") }
            StudioChoiceRow {
                visible: !!dp.bar && !dp.bar.stretch
                title: "Alineación"
                ids: ["start", "center", "end"]; labels: dp.horizontal ? ["Izquierda", "Centro", "Derecha"] : ["Arriba", "Centro", "Abajo"]
                current: dp.bar ? dp.bar.align : "center"
                onChosen: value => dp.setBar("align", value, "")
            }
            VisualizerSlider {
                visible: !!dp.bar && !dp.bar.stretch
                Layout.fillWidth: true; controller: dp.ed.inputs; explanation: ""
                label: dp.horizontal ? "Ancho" : "Alto"; from: 200; to: 3840; suffix: " px"
                value: dp.bar ? (dp.horizontal ? dp.bar.width : dp.bar.height) : 0
                onValueEdited: v => dp.setBar(dp.horizontal ? "width" : "height", Math.round(v))
            }
            VisualizerSlider {
                visible: !!dp.bar && !dp.bar.stretch
                Layout.fillWidth: true; controller: dp.ed.inputs; explanation: ""
                label: "Desplazamiento a lo largo del borde"; from: -1500; to: 1500; suffix: " px"
                value: dp.bar ? dp.bar.offset : 0
                onValueEdited: v => dp.setBar("offset", Math.round(v))
            }
            StudioButton { text: "Más opciones de posición (libre, monitor, anclaje)"; symbol: "chevron-right"; kind: "ghost"; onClicked: dp.open("transform") }
        }

        // -------------------------------------------------------- fondo
        StudioSection {
            id: bgSec
            objectName: "mainDockBackground"
            Layout.fillWidth: true; Layout.alignment: Qt.AlignTop; Layout.preferredWidth: 1
            title: "Fondo"
            symbol: "palette"
            readonly property var look: dp.bar ? dp.bar.appearance : null
            summary: look ? (look.fill.type === "none" ? "Sin relleno" : "Relleno " + Math.round((look.fill.opacity ?? 1) * 100) + " %") + (look.stroke.enabled ? " · con borde" : "") : ""
            BarColorField {
                Layout.fillWidth: true
                store: dp.store; controller: dp.ed.inputs; contextKey: "mainDockFill"
                label: "Color de fondo"
                value: bgSec.look ? bgSec.look.fill.color : ""
                showOpacity: true
                opacityValue: bgSec.look ? (bgSec.look.fill.opacity ?? 1) : 1
                colors: dp.ed.colors
                onPicked: c => { if (bgSec.look && bgSec.look.fill.type === "none") dp.setBar("appearance.fill.type", "solid", ""); dp.setBar("appearance.fill.color", c) }
                onOpacityPicked: o => dp.setBar("appearance.fill.opacity", o)
            }
            StudioToggle { text: "Mostrar el fondo"; checked: !!bgSec.look && bgSec.look.fill.type !== "none"; onToggled: dp.setBar("appearance.fill.type", checked ? "solid" : "none", "") }
            StudioToggle { text: "Borde"; checked: !!bgSec.look && bgSec.look.stroke.enabled; onToggled: dp.setBar("appearance.stroke.enabled", checked, "") }
            BarColorField {
                Layout.fillWidth: true
                visible: !!bgSec.look && bgSec.look.stroke.enabled
                store: dp.store; controller: dp.ed.inputs; contextKey: "mainDockStroke"
                label: "Color del borde"
                value: bgSec.look ? bgSec.look.stroke.color : ""
                colors: dp.ed.colors
                onPicked: c => dp.setBar("appearance.stroke.color", c)
            }
            VisualizerSlider {
                visible: !!bgSec.look && bgSec.look.stroke.enabled
                Layout.fillWidth: true; controller: dp.ed.inputs; explanation: ""
                label: "Grosor del borde"; from: 0; to: 8; decimals: 1; suffix: " px"
                value: bgSec.look ? bgSec.look.stroke.width : 1
                onValueEdited: v => dp.setBar("appearance.stroke.width", Math.round(v * 10) / 10)
            }
            VisualizerSlider {
                Layout.fillWidth: true; controller: dp.ed.inputs; explanation: ""
                visible: !!bgSec.look && bgSec.look.shape.kind === "rect"
                label: "Redondeo de las esquinas"; from: 0; to: 60; suffix: " px"
                value: bgSec.look && bgSec.look.shape.corners ? bgSec.look.shape.corners[0] : 0
                onValueEdited: v => dp.setBar("appearance.shape.corners", [Math.round(v), Math.round(v), Math.round(v), Math.round(v)])
            }
            StudioButton { text: "Más opciones de apariencia (degradados, efectos, formas)"; symbol: "chevron-right"; kind: "ghost"; onClicked: dp.open("appearance") }
        }

        // -------------------------------------------------------- visibilidad y ocultación
        StudioSection {
            objectName: "mainDockVisibility"
            Layout.fillWidth: true; Layout.alignment: Qt.AlignTop; Layout.preferredWidth: 1
            title: "Visibilidad y ocultación"
            symbol: "eye"
            summary: dp.fx ? F.visibilityNames[dp.fx.visibility.mode] : "Siempre visible"
            StudioButton {
                visible: !!dp.bar && !dp.fx
                text: "Activar ocultación y animaciones"; symbol: "plus"
                onClicked: dp.setBar("fx", F.fxDefaults(true), "")
            }
            StudioChoiceRow {
                objectName: "mainDockHideMode"
                visible: !!dp.fx
                comboWidth: 300
                title: "Cuándo se muestra"
                ids: F.visibilityModes; labels: F.visibilityModes.map(m => F.visibilityNames[m])
                current: dp.fx ? dp.fx.visibility.mode : "always"
                onChosen: value => dp.setBar("fx.visibility.mode", value, "")
            }
            VisualizerSlider {
                visible: !!dp.fx && dp.fx.visibility.mode !== "always"
                Layout.fillWidth: true; controller: dp.ed.inputs; explanation: ""
                label: "Retraso al aparecer"; from: 0; to: 3000; suffix: " ms"
                value: dp.fx ? dp.fx.visibility.showDelay : 0
                onValueEdited: v => dp.setBar("fx.visibility.showDelay", Math.round(v))
            }
            VisualizerSlider {
                visible: !!dp.fx && dp.fx.visibility.mode !== "always"
                Layout.fillWidth: true; controller: dp.ed.inputs; explanation: ""
                label: "Retraso al ocultarse"; from: 0; to: 5000; suffix: " ms"
                value: dp.fx ? dp.fx.visibility.hideDelay : 0
                onValueEdited: v => dp.setBar("fx.visibility.hideDelay", Math.round(v))
            }
            VisualizerSlider {
                visible: !!dp.fx && dp.fx.zones.length > 0 && dp.fx.zones[0].kind === "edge"
                Layout.fillWidth: true; controller: dp.ed.inputs; explanation: "Franja del borde que hace aparecer la barra al llevar el puntero."
                label: "Zona de activación"; from: 1; to: 40; suffix: " px"
                value: dp.fx && dp.fx.zones.length > 0 ? dp.fx.zones[0].size : 2
                onValueEdited: v => { const z = F.copy(dp.fx.zones); z[0].size = Math.round(v); dp.setBar("fx.zones", z) }
            }
            StudioToggle { text: "Reservar espacio (las ventanas no la tapan)"; checked: !!dp.bar && dp.bar.reserve; onToggled: dp.setBar("reserve", checked, "") }
            Flow {
                Layout.fillWidth: true; spacing: 6
                StudioButton { text: "Ocultación inteligente y reglas"; symbol: "chevron-right"; kind: "ghost"; onClicked: dp.open("fx-visibility") }
                StudioButton { text: "Zonas de activación"; symbol: "chevron-right"; kind: "ghost"; onClicked: dp.open("fx-zones") }
            }
        }

        // -------------------------------------------------------- animaciones
        StudioSection {
            objectName: "mainDockAnimations"
            Layout.fillWidth: true; Layout.alignment: Qt.AlignTop; Layout.preferredWidth: 1
            title: "Animaciones"
            symbol: "motion"
            summary: (dp.fx ? F.hideAnimNames[dp.fx.visibility.anim.kind] : "Sin animación de entrada") + (dp.magnify && dp.magnify.enabled ? " · ampliación" : "")
            StudioChoiceRow {
                visible: !!dp.fx
                title: "Al mostrarse y ocultarse"
                ids: F.hideAnims; labels: F.hideAnims.map(a => F.hideAnimNames[a])
                current: dp.fx ? dp.fx.visibility.anim.kind : "none"
                onChosen: value => dp.setBar("fx.visibility.anim.kind", value, "")
            }
            VisualizerSlider {
                visible: !!dp.fx && dp.fx.visibility.anim.kind !== "none"
                Layout.fillWidth: true; controller: dp.ed.inputs; explanation: ""
                label: "Duración"; from: 0; to: 1500; suffix: " ms"
                value: dp.fx ? dp.fx.visibility.anim.duration : 0
                onValueEdited: v => dp.setBar("fx.visibility.anim.duration", Math.round(v))
            }
            StyleNum { key: "hoverScale"; label: "Aumento al pasar el puntero"; decimals: 2; suffix: "×" }
            StyleNum { key: "hoverMs"; label: "Duración del resaltado"; suffix: " ms" }
            StudioToggle {
                objectName: "mainDockMagnify"
                visible: !!dp.magnifyNode
                text: "Ampliación tipo dock al acercar el puntero"
                checked: !!dp.magnify && dp.magnify.enabled
                onToggled: dp.setMagnify("enabled", checked)
            }
            VisualizerSlider {
                visible: !!dp.magnify && dp.magnify.enabled
                Layout.fillWidth: true; controller: dp.ed.inputs; explanation: ""
                label: "Tamaño máximo de la ampliación"; from: 1; to: 3; decimals: 2; suffix: "×"
                value: dp.magnify ? dp.magnify.max : 1.7
                onValueEdited: v => dp.setMagnify("max", Math.round(v * 100) / 100)
            }
            VisualizerSlider {
                visible: !!dp.magnify && dp.magnify.enabled
                Layout.fillWidth: true; controller: dp.ed.inputs; explanation: ""
                label: "Radio de la ampliación"; from: 20; to: 400; suffix: " px"
                value: dp.magnify ? dp.magnify.radius : 120
                onValueEdited: v => dp.setMagnify("radius", Math.round(v))
            }
            StudioButton { text: "Efectos, línea de tiempo y estados"; symbol: "chevron-right"; kind: "ghost"; onClicked: dp.open("fx-anims") }
        }

        // -------------------------------------------------------- comportamiento
        StudioSection {
            objectName: "mainDockBehavior"
            Layout.fillWidth: true; Layout.alignment: Qt.AlignTop; Layout.preferredWidth: 1
            title: "Comportamiento"
            symbol: "settings"
            summary: (dp.style.hoverOpen ? "Abre paneles al pasar el puntero" : "Abre paneles con clic") + (dp.bar ? " · " + ({below: "detrás de las ventanas", above: "encima de las ventanas", top: "siempre visible"})[dp.bar.stacking] : "")
            StudioToggle { text: "Abrir los paneles al pasar el puntero"; checked: dp.style.hoverOpen; onToggled: dp.setStyle("hoverOpen", checked) }
            StyleNum { key: "hoverOpenDelay"; label: "Espera antes de abrir"; suffix: " ms"; visible: dp.style.hoverOpen }
            StudioToggle { text: "Cambiar el volumen con la rueda sobre el icono de audio"; checked: dp.style.audioWheel; onToggled: dp.setStyle("audioWheel", checked) }
            StudioChoiceRow {
                title: "Capa"
                comboWidth: 300
                ids: ["below", "above", "top"]; labels: ["Detrás de las ventanas normales", "Encima de las ventanas", "Siempre visible (también sobre pantalla completa)"]
                current: dp.bar ? dp.bar.stacking : "top"
                onChosen: value => dp.setBar("stacking", value, "")
            }
            Flow {
                Layout.fillWidth: true; spacing: 6
                StudioButton { text: "Elementos de la barra"; symbol: "chevron-right"; kind: "ghost"; onClicked: dp.open("content") }
                StudioButton { text: "Ventanas"; symbol: "chevron-right"; kind: "ghost"; onClicked: dp.open("windows") }
                StudioButton { text: "Comportamientos avanzados"; symbol: "chevron-right"; kind: "ghost"; onClicked: dp.open("fx-behaviors") }
                StudioButton { text: "Acciones e indicadores (diseño original)"; symbol: "chevron-right"; kind: "ghost"; onClicked: dp.open("classic") }
            }
        }
    }

    // Ajuste numérico de RoryBar (mismos límites que el editor «Diseño original»).
    component StyleNum: VisualizerSlider {
        required property string key
        Layout.fillWidth: true
        controller: dp.ed.inputs
        explanation: ""
        from: Style.limits[key][0]
        to: Style.limits[key][1]
        value: dp.style[key]
        onValueEdited: v => dp.setStyle(key, decimals > 0 ? Math.round(v * 100) / 100 : Math.round(v))
    }
}
