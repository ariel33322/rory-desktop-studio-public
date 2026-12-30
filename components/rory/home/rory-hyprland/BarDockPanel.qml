pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import "StudioStyle.js" as S
import "BarDock.js" as Dock

// Rory Bar Studio › Estructura › Dock. El dock es una barra modular (no un
// componente aparte): este panel lo encuentra y reúne el acceso a las mismas
// herramientas de siempre (módulo, posición, apariencia, ampliación, visibilidad).
ColumnLayout {
    id: dp
    objectName: "barDockPanel"
    required property var ed
    readonly property var ui: S.of(palette)
    readonly property var store: ed.store
    readonly property var docks: Dock.docks(store.bars)
    readonly property var bar: ed.bar && Dock.isDockBar(ed.bar) ? ed.bar : null
    readonly property var main: bar ? Dock.mainNode(bar) : null
    Layout.fillWidth: true
    spacing: 12
    function open(category, ids) {
        if (!bar) return
        ed.finish()
        store.select(bar.id, ids || [])
        if (category) ed.categoryRequested(category)
    }

    StudioSection {
        objectName: "dockList"
        title: "Dock"
        summary: dp.docks.length === 0 ? "Ninguno en este perfil" : dp.docks.length === 1 ? "1 dock" : dp.docks.length + " docks"
        symbol: "grid"
        StudioHint { text: "El dock es una barra modular con el módulo «Dock de aplicaciones» (o con lanzador y ventanas abiertas). Aquí se reúnen sus ajustes; son las mismas herramientas del resto de categorías. También puedes pulsarlo en el escritorio con «Editar sobre el escritorio»." }
        Repeater {
            model: dp.docks
            delegate: StudioButton {
                required property var modelData
                objectName: "dockPick_" + modelData.id
                Layout.fillWidth: true; alignLeft: true
                symbol: "grid"
                text: modelData.name + (modelData.enabled ? "" : " · oculto") + (modelData.locked ? " · bloqueado" : "")
                kind: dp.bar && dp.bar.id === modelData.id ? "primary" : "normal"
                onClicked: { dp.ed.finish(); const n = Dock.mainNode(modelData); dp.store.select(modelData.id, n ? [n.id] : []) }
            }
        }
        StudioNotice {
            visible: dp.docks.length === 0
            symbol: "info"
            title: "No hay ningún dock"
            text: "Crea uno a partir del ejemplo editable «Dock» (lanzador y ventanas abiertas, centrado abajo) o añade el módulo «Dock de aplicaciones» a una barra que ya tengas. No se crea nada hasta que pulses."
        }
        StudioButton {
            objectName: "dockOpenMain"
            Layout.fillWidth: true; alignLeft: true
            symbol: "topbar"
            text: "Tu barra superior (barra principal): abrir sus propiedades de dock"
            onClicked: { dp.ed.finish(); dp.ed.studio.barsTarget = "rory"; dp.store.select("rorybar", []); dp.ed.categoryRequested("maindock") }
        }
        Flow {
            Layout.fillWidth: true; spacing: 6
            StudioButton {
                objectName: "dockCreate"
                text: "Crear un dock"; symbol: "plus"
                kind: dp.docks.length === 0 ? "primary" : "normal"
                onClicked: { dp.ed.finish(); const id = dp.store.createBar("dock", "Dock"); if (id) { const b = dp.store.docOf(id); const n = b ? Dock.mainNode(b) : null; dp.store.select(id, n ? [n.id] : []) } }
            }
            StudioButton {
                objectName: "dockAddModule"
                visible: !!dp.ed.bar && !dp.bar && !dp.ed.menus && !dp.ed.bar.main
                text: "Añadir el módulo Dock a «" + (dp.ed.bar ? dp.ed.bar.name : "") + "»"; symbol: "plus"
                enabled: !dp.ed.barLocked
                onClicked: { dp.ed.finish(); const id = dp.store.addWidget("dock"); if (id) dp.store.select(dp.ed.bar.id, [id]) }
            }
        }
    }

    StudioSection {
        objectName: "dockTools"
        visible: !!dp.bar
        title: dp.bar ? "Editar «" + dp.bar.name + "»" : ""
        summary: dp.main ? "Módulo: " + dp.main.name : "Sin módulo de dock"
        symbol: "sliders"
        GridLayout {
            Layout.fillWidth: true
            columns: 2; columnSpacing: 6; rowSpacing: 6
            Tool { name: "dockApps"; text: "Aplicaciones"; symbol: "grid"; enabled: !!dp.main; onClicked: dp.open("", [dp.main.id]) }
            Tool { name: "dockTransform"; text: "Posición y tamaño"; symbol: "resize"; onClicked: dp.open("transform", []) }
            Tool { name: "dockAppearance"; text: "Apariencia"; symbol: "palette"; onClicked: dp.open("appearance", []) }
            Tool { name: "dockMagnify"; text: "Ampliación"; symbol: "expand"; enabled: !!Dock.magnifyTarget(dp.bar); onClicked: dp.open("fx-behaviors", [Dock.magnifyTarget(dp.bar).id]) }
            Tool { name: "dockVisibility"; text: "Mostrar u ocultar"; symbol: "eye"; onClicked: dp.open("fx-visibility", []) }
            Tool { name: "dockWindows"; text: "Ventanas y capa"; symbol: "window"; onClicked: dp.open("windows", []) }
            Tool { name: "dockLayers"; text: "Elementos"; symbol: "layers"; onClicked: dp.open("content", dp.main ? [dp.main.id] : []) }
            Tool { name: "dockFx"; text: "Animaciones"; symbol: "motion"; onClicked: dp.open("fx-anims", []) }
        }
        BarFlag { ctx: dp.ed; target: dp.bar; path: "enabled"; text: "Mostrar este dock" }
        StudioHint { text: dp.ed.node && dp.ed.node.type === "widget" ? "Debajo: las aplicaciones fijadas, los indicadores y las acciones del módulo dock (las mismas opciones que en «Editar módulo»)."
            : dp.ed.node && dp.ed.node.type === "module" ? "Debajo: las opciones del módulo elegido del dock."
            : "Elige «Aplicaciones» para editar los iconos del dock aquí mismo." }
    }

    component Tool: StudioButton {
        required property string name
        objectName: name
        Layout.fillWidth: true
        alignLeft: true
    }
}
