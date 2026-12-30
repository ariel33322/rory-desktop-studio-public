pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "RoryBarStyle.js" as Style
import "RoryTheme.js" as Theme
import "StudioStyle.js" as S

// Studio › Barras › Barra principal. One category is shown at a time; every
// change is stored at once and RoryBar follows it live.
ColumnLayout {
    id: editor
    required property var studio
    required property var associations
    // general, modules, appearance, animation, decoration, behavior, advanced
    property string category: "general"
    readonly property var style: studio.roryBarStyle
    readonly property string theme: studio.roryBarTheme
    readonly property string themeName: Theme.names[Theme.ids.indexOf(theme)] || theme
    readonly property var colors: style.colors[theme] ?? ({})
    readonly property var inputs: studio.roryCrimsonInputs
    readonly property var ui: S.of(palette)
    signal categoryRequested(string id)
    spacing: 10

    function set(key, value) { studio.editRoryBar(key, value) }
    function colorOf(key) { return colors[key] || Style.originals[theme][key] }
    function move(index, offset) {
        const next = style.order.slice(), at = index + offset
        if (at < 0 || at >= next.length) return
        next.splice(at, 0, next.splice(index, 1)[0])
        set("order", next)
    }
    function visibleKey(id) {
        return ({network: "showNetwork", bluetooth: "showBluetooth", audio: "showAudio", battery: "showBattery",
            clock: "showClock", power: "showPower", updates: "showUpdates"})[id] ?? ""
    }
    function isShown(id) {
        if (id === "notifications") return studio.notificationOptions.showIcon
        return style[visibleKey(id)]
    }
    function show(id, value) {
        if (id === "notifications") studio.notificationOptions.showIcon = value
        else set(visibleKey(id), value)
    }
    function matchesPreset(name) {
        const preset = Style.presets[name]
        return Object.keys(preset).every(key => style[key] === preset[key])
    }

    Label {
        Layout.fillWidth: true
        visible: editor.studio.roryBarStyleError !== ""
        text: editor.studio.roryBarStyleError
        color: editor.ui.danger
        wrapMode: Text.WordWrap
    }

    // ── General ───────────────────────────────────────────────────────────
    ColumnLayout {
        Layout.fillWidth: true
        visible: editor.category === "general"
        spacing: 10
        StudioCaption { text: "Esencial" }
        StudioThemePicker {
            title: "Tema de la barra"
            theme: editor.studio.globalBarTheme
            onChosen: value => editor.studio.globalBarTheme = value
        }
        StudioThemePicker {
            title: "Tema solo con el fondo actual"
            allowGlobal: true
            enabled: !!editor.studio.wallpaperSettings.activeWallpaper && editor.associations.ready
            theme: editor.studio.wallpaperThemes.bar ?? ""
            onChosen: value => editor.studio.setWallpaperTheme("bar", value)
        }
        StudioHint { text: "El tema por fondo tiene prioridad. Studio también adopta el tema de la barra para sus ventanas." }
        StudioToggle {
            text: "Ocultar la barra hasta acercar el cursor al borde superior"
            checked: editor.style.autohide
            onToggled: editor.set("autohide", checked)
        }
        StudioToggle {
            visible: editor.theme === "sakura"
            text: "Ramas de cerezo Sakura"
            checked: editor.studio.sakuraDecoration.enabled
            onToggled: editor.studio.editSakuraDecoration("enabled", checked)
        }
        Flow {
            Layout.fillWidth: true
            spacing: 6
            StudioButton { text: "Probar la animación"; symbol: "play"; kind: "primary"; onClicked: editor.studio.replayRoryBar() }
            StudioButton {
                visible: editor.theme === "sakura" && editor.studio.sakuraDecoration.enabled
                text: "Ver caer pétalos"
                symbol: "petal"
                onClicked: editor.studio.previewSakuraDecoration()
            }
        }
        StudioHint { text: "Mientras esta sección está abierta, la barra se queda visible en esta pantalla para que veas cada cambio al momento." }
        StudioCaption { text: "Atajos a las categorías" }
        GridLayout {
            Layout.fillWidth: true
            columns: editor.width > 420 ? 2 : 1
            columnSpacing: 8
            rowSpacing: 8
            Repeater {
                model: [["modules", "Iconos y módulos", "Qué se ve, en qué orden y qué hace cada clic", "layers"],
                    ["appearance", "Apariencia", "Colores, transparencia, bordes y tamaño", "palette"],
                    ["animation", "Animaciones", "Cómo aparece y desaparece la barra", "motion"],
                    ["behavior", "Comportamiento", "Ocultación, sensibilidad y paneles", "pointer"]]
                delegate: StudioCard {
                    required property var modelData
                    Layout.fillWidth: true
                    title: modelData[1]
                    description: modelData[2]
                    symbol: modelData[3]
                    onClicked: editor.categoryRequested(modelData[0])
                }
            }
        }
    }
    // ── Iconos y módulos ──────────────────────────────────────────────────
    ColumnLayout {
        Layout.fillWidth: true
        visible: editor.category === "modules"
        spacing: 10
        StudioCaption { text: "Izquierda y centro" }
        StudioToggle { text: "Espacios de trabajo"; checked: editor.style.showWorkspaces; onToggled: editor.set("showWorkspaces", checked) }
        StudioToggle { text: "Icono de la ventana activa"; checked: editor.style.showWindowIcon; onToggled: editor.set("showWindowIcon", checked) }
        StudioToggle { text: "Título de la ventana activa"; checked: editor.style.showWindowTitle; onToggled: editor.set("showWindowTitle", checked) }
        StudioToggle { text: "Separadores"; checked: editor.style.showSeparators; onToggled: editor.set("showSeparators", checked) }
        StudioCaption { text: "Indicadores de la derecha"; hint: "Usa las flechas para cambiar el orden" }
        Repeater {
            model: editor.style.order
            delegate: Rectangle {
                id: moduleRow
                required property string modelData
                required property int index
                readonly property bool shown: editor.isShown(modelData)
                Layout.fillWidth: true
                implicitHeight: rowLayout.implicitHeight + 14
                radius: 10
                color: editor.ui.legacy ? "transparent" : S.alpha(editor.ui.raised, .9)
                border.color: editor.ui.border
                RowLayout {
                    id: rowLayout
                    anchors.fill: parent
                    anchors.margins: 7
                    anchors.leftMargin: 10
                    spacing: 8
                    StudioIcon {
                        name: Style.moduleSymbols[moduleRow.modelData]
                        size: 18
                        color: moduleRow.shown ? editor.ui.accent : editor.ui.faint
                    }
                    StudioToggle {
                        Layout.fillWidth: true
                        objectName: "roryModule_" + moduleRow.modelData
                        text: Style.moduleLabels[moduleRow.modelData]
                        checked: moduleRow.shown
                        onToggled: editor.show(moduleRow.modelData, checked)
                    }
                    StudioToolButton {
                        text: "↑"
                        enabled: moduleRow.index > 0
                        Accessible.name: "Mover " + Style.moduleLabels[moduleRow.modelData] + " a la izquierda"
                        onClicked: editor.move(moduleRow.index, -1)
                    }
                    StudioToolButton {
                        text: "↓"
                        enabled: moduleRow.index < editor.style.order.length - 1
                        Accessible.name: "Mover " + Style.moduleLabels[moduleRow.modelData] + " a la derecha"
                        onClicked: editor.move(moduleRow.index, 1)
                    }
                }
            }
        }
        StudioToggle {
            objectName: "roryModule_aiMonitor"
            text: "Monitoreo de IA · aspecto y avisos en su sección de Studio"
            checked: !!editor.studio.aiMonitor?.config.show
            onToggled: editor.studio.aiMonitor.set("show",checked)
        }
        StudioToggle {
            objectName: "roryModule_updates"
            text: "Actualizaciones (icono con contador, junto a la campana)"
            checked: editor.style.showUpdates
            onToggled: editor.set("showUpdates", checked)
        }
        StudioToggle {
            visible: editor.style.showClock
            text: "Mostrar la fecha bajo la hora"
            checked: editor.style.showDate
            onToggled: editor.set("showDate", checked)
        }
        StudioSection {
            objectName: "roryBarActions"
            title: "Qué hace cada clic"
            symbol: "pointer"
            summary: "Panel propio, centro de control, silenciar o nada"
            advanced: true
            expanded: false
            StudioHint { text: "Solo aparecen acciones que la barra ya sabe hacer. «Automático» abre el centro de control si está activado y, si no, el panel del indicador." }
            Repeater {
                model: Style.statusModules
                delegate: StudioChoiceRow {
                    required property string modelData
                    title: Style.moduleLabels[modelData]
                    ids: Style.actions[modelData]
                    labels: Style.actions[modelData].map(id => Style.actionLabels[id])
                    current: editor.style.actions[modelData]
                    comboWidth: 230
                    onChosen: value => editor.set("actions", Object.assign({}, editor.style.actions, {[modelData]: value}))
                }
            }
            StudioToggle {
                text: "Cambiar el volumen con la rueda del ratón sobre el icono de audio"
                checked: editor.style.audioWheel
                onToggled: editor.set("audioWheel", checked)
            }
        }
        StudioSection {
            objectName: "roryBarSizes"
            title: "Tamaño y separación"
            symbol: "sliders"
            summary: "Iconos, botones, espacios de trabajo y textos"
            advanced: true
            expanded: false
            Num { key: "iconSize"; label: "Tamaño de los iconos" }
            Num { key: "buttonSize"; label: "Ancho de cada botón" }
            Num { key: "statusSpacing"; label: "Separación entre indicadores" }
            Num { key: "workspaceSize"; label: "Tamaño de los espacios de trabajo" }
            Num { key: "workspaceText"; label: "Texto de los espacios de trabajo" }
            Num { key: "workspaceSpacing"; label: "Separación entre espacios de trabajo" }
            Num { key: "titleSize"; label: "Texto del título de la ventana" }
            Num { key: "clockSize"; label: "Tamaño de la hora" }
            Num { key: "dateSize"; label: "Tamaño de la fecha" }
        }
        StudioSection {
            objectName: "roryBarHover"
            title: "Al pasar el cursor y al seleccionar"
            symbol: "sparkle"
            summary: "Colores de resalte, zoom y transición"
            advanced: true
            expanded: false
            StudioHint { text: "Colores del tema " + editor.themeName + ". Cada tema guarda los suyos." }
            ColorRow { key: "hover" }
            ColorRow { key: "selected" }
            ColorRow { key: "selectedBorder" }
            Num { key: "hoverMs"; label: "Duración del resalte (ms)"; enabled: editor.style.hoverAnimation }
            Num { key: "hoverScale"; label: "Zoom al pasar el cursor (1 = sin zoom)"; decimals: 2 }
        }
        StudioResetRow {
            text: "Restaurar iconos y módulos"
            onConfirmed: { editor.studio.resetRoryBar("modules"); editor.studio.notificationOptions.showIcon = true }
        }
    }

    // ── Apariencia ────────────────────────────────────────────────────────
    ColumnLayout {
        Layout.fillWidth: true
        visible: editor.category === "appearance"
        spacing: 10
        StudioCaption { text: "Colores · " + editor.themeName; hint: "Se guardan por tema" }
        ColorRow { key: "background" }
        ColorRow { key: "border" }
        ColorRow { key: "icon" }
        ColorRow { key: "text" }
        StudioResetRow {
            text: "Restaurar los colores originales de " + editor.themeName
            detail: "Vuelven los colores originales de este tema. El otro tema y el resto de ajustes no cambian."
            onConfirmed: editor.studio.resetRoryBar("colors", editor.theme)
        }
        StudioCaption { text: "Esencial" }
        Num { key: "opacity"; label: "Opacidad del fondo"; decimals: 2 }
        Num { key: "radius"; label: "Redondeo de las esquinas" }
        StudioSection {
            objectName: "roryBarShape"
            title: "Forma y tamaño"
            symbol: "shape"
            summary: "Altura, ancho, bordes y espaciado interior"
            advanced: true
            expanded: false
            Num { key: "height"; label: "Altura de la barra" }
            Num { key: "sideMargin"; label: "Margen a los lados (menos margen = barra más ancha)" }
            Num { key: "padding"; label: "Espaciado interior" }
            Num { key: "borderWidth"; label: "Grosor del borde" }
            StudioToggle { text: "Borde interior decorativo"; checked: editor.style.innerBorder; onToggled: editor.set("innerBorder", checked) }
            ColorRow { key: "innerBorder"; visible: editor.style.innerBorder }
        }
        StudioSection {
            objectName: "roryBarOrnaments"
            title: "Ornamentos"
            symbol: "leaf"
            summary: "Filigrana central, esquinas y enredaderas"
            advanced: true
            expanded: false
            Num { key: "ornaments"; label: "Intensidad de los ornamentos"; decimals: 2 }
            StudioToggle { text: "Filigrana central"; checked: editor.style.showOrnament; onToggled: editor.set("showOrnament", checked) }
            StudioToggle { text: "Flores de las esquinas"; checked: editor.style.corners; onToggled: editor.set("corners", checked) }
            StudioHint { text: "Las ramas de cerezo del tema Sakura tienen su propia opacidad en «Decoración»." }
        }
        StudioResetRow {
            text: "Restaurar la apariencia"
            detail: "Vuelven la opacidad, la forma y los ornamentos originales. Los colores se restauran con su propio botón."
            onConfirmed: editor.studio.resetRoryBar("appearance")
        }
    }

    // ── Animaciones ───────────────────────────────────────────────────────
    ColumnLayout {
        Layout.fillWidth: true
        visible: editor.category === "animation"
        spacing: 10
        StudioCaption { text: "Estilos rápidos" }
        Flow {
            Layout.fillWidth: true
            spacing: 6
            Repeater {
                model: [["discreet", "Discreto (original)"], ["soft", "Suave"], ["lively", "Con vida"], ["quick", "Rápido"], ["off", "Sin animaciones"]]
                delegate: StudioButton {
                    required property var modelData
                    text: modelData[1]
                    kind: editor.matchesPreset(modelData[0]) ? "primary" : "normal"
                    onClicked: { editor.studio.applyRoryBarPreset(modelData[0]); editor.studio.replayRoryBar() }
                }
            }
        }
        StudioCaption { text: "Esencial" }
        StudioToggle { text: "Animar la barra"; checked: editor.style.animate; onToggled: editor.set("animate", checked) }
        Num { key: "openMs"; label: "Duración de la apertura (ms)"; enabled: editor.style.animate }
        Num { key: "closeMs"; label: "Duración del cierre (ms)"; enabled: editor.style.animate }
        StudioChoiceRow {
            title: "Curva de la animación"
            ids: Style.easings
            labels: Style.easingLabels
            current: editor.style.easing
            enabled: editor.style.animate
            onChosen: value => editor.set("easing", value)
        }
        StudioButton { text: "Probar la animación"; symbol: "play"; onClicked: editor.studio.replayRoryBar() }
        StudioSection {
            objectName: "roryBarMotion"
            title: "Movimiento y transparencia"
            symbol: "motion"
            summary: "Desplazamiento, desvanecido y velocidad general"
            advanced: true
            expanded: false
            enabled: editor.style.animate
            Num { key: "offset"; label: "Desplazamiento al entrar y salir (0 = en su sitio)"; decimals: 2 }
            Num { key: "fade"; label: "Desvanecido durante la transición"; decimals: 2 }
            Num { key: "speed"; label: "Velocidad general (1 = normal)"; decimals: 2 }
        }
        StudioSection {
            objectName: "roryBarIconMotion"
            title: "Aparición de los iconos"
            symbol: "sparkle"
            summary: "Los indicadores entran uno tras otro"
            advanced: true
            expanded: false
            enabled: editor.style.animate
            StudioChoiceRow {
                title: "Efecto"
                ids: Style.iconAnimations
                labels: Style.iconAnimationLabels
                current: editor.style.icons
                onChosen: value => { editor.set("icons", value); editor.studio.replayRoryBar() }
            }
            Num { key: "iconStagger"; label: "Retraso entre iconos (ms)"; enabled: editor.style.icons !== "none" }
        }
        StudioSection {
            objectName: "roryBarEffects"
            title: "Efectos individuales"
            symbol: "layers"
            summary: "Crecimiento de los ornamentos y resalte"
            advanced: true
            expanded: false
            StudioToggle { text: "Hacer crecer los ornamentos al aparecer"; checked: editor.style.ornamentGrowth; onToggled: editor.set("ornamentGrowth", checked) }
            Num { key: "ornamentMs"; label: "Duración del crecimiento (ms)"; enabled: editor.style.ornamentGrowth && editor.style.animate }
            StudioToggle { text: "Transición suave al pasar el cursor"; checked: editor.style.hoverAnimation; onToggled: editor.set("hoverAnimation", checked) }
            StudioHint { text: "Ninguna animación se repite sola: todas terminan en cuanto la barra aparece o se oculta." }
        }
        StudioResetRow { text: "Restaurar las animaciones"; onConfirmed: editor.studio.resetRoryBar("animation") }
    }

    // ── Decoración ────────────────────────────────────────────────────────
    SakuraDecorationEditor {
        Layout.fillWidth: true
        visible: editor.category === "decoration"
        studio: editor.studio
    }

    // ── Comportamiento ────────────────────────────────────────────────────
    ColumnLayout {
        Layout.fillWidth: true
        visible: editor.category === "behavior"
        spacing: 10
        StudioCaption { text: "Esencial" }
        StudioToggle { text: "Ocultación automática"; checked: editor.style.autohide; onToggled: editor.set("autohide", checked) }
        StudioHint {
            text: editor.style.autohide
                ? "La barra aparece al llevar el cursor al borde superior y se oculta al alejarlo."
                : "La barra queda siempre visible sobre las ventanas."
        }
        StudioToggle {
            visible: !editor.style.autohide
            text: "Reservar espacio para que las ventanas no queden debajo"
            checked: editor.style.reserveSpace
            onToggled: editor.set("reserveSpace", checked)
        }
        StudioToggle {
            visible: !editor.style.autohide
            text: "Ocultarla con una ventana maximizada o en pantalla completa"
            checked: editor.style.hideFullscreen
            onToggled: editor.set("hideFullscreen", checked)
        }
        Num { key: "hideDelay"; label: "Espera antes de ocultarla (ms)"; enabled: editor.style.autohide }
        Num { key: "sensor"; label: "Grosor del borde que la revela (px)"; enabled: editor.style.autohide }
        StudioHint { visible: editor.style.autohide; text: "Un borde más grueso la hace más fácil de revelar, pero también roba clics en la parte superior de las ventanas." }
        StudioSection {
            objectName: "roryBarHoverBehavior"
            title: "Al pasar el cursor"
            symbol: "pointer"
            summary: "Retraso, margen de permanencia y apertura de paneles"
            advanced: true
            expanded: false
            Num { key: "revealDelay"; label: "Retraso antes de mostrarla (ms)" }
            Num { key: "keepMargin"; label: "Margen alrededor que la mantiene visible (px)" }
            StudioToggle { text: "Abrir el panel de un indicador al dejar el cursor encima"; checked: editor.style.hoverOpen; onToggled: editor.set("hoverOpen", checked) }
            Num { key: "hoverOpenDelay"; label: "Espera para abrirlo (ms)"; enabled: editor.style.hoverOpen }
            StudioToggle { text: "Mostrarla un momento al cambiar de espacio de trabajo"; checked: editor.style.flashOnWorkspace; onToggled: editor.set("flashOnWorkspace", checked) }
        }
        StudioSection {
            objectName: "roryBarPanels"
            title: "Paneles de la barra"
            symbol: "control"
            summary: "Red, Bluetooth, audio, batería y energía"
            advanced: true
            expanded: false
            StudioHint { text: "La barra siempre sigue visible mientras un panel está abierto. Un clic fuera del panel lo cierra." }
            StudioChoiceRow {
                title: "Al cerrar un panel"
                ids: Style.afterPanelModes
                labels: ["Ocultar tras la espera", "Ocultar enseguida"]
                current: editor.style.afterPanel
                onChosen: value => editor.set("afterPanel", value)
            }
            Num { key: "panelOpenMs"; label: "Apertura de los paneles (ms)" }
            Num { key: "panelCloseMs"; label: "Cierre de los paneles (ms)" }
            StudioHint { text: "El panel de notificaciones tiene sus propios tiempos en Configuración de Studio › Notificaciones." }
        }
        StudioResetRow { text: "Restaurar el comportamiento"; onConfirmed: editor.studio.resetRoryBar("behavior") }
    }

    // ── Avanzado ──────────────────────────────────────────────────────────
    ColumnLayout {
        Layout.fillWidth: true
        visible: editor.category === "advanced"
        spacing: 10
        StudioCaption { text: "Centro de control" }
        StudioHint { text: "El centro de control se abre desde los indicadores de RoryBar. Aquí eliges su tema, sus tarjetas y sus acciones rápidas." }
        StudioThemePicker { title: "Tema del centro de control"; theme: editor.studio.globalCenterTheme; onChosen: value => editor.studio.globalCenterTheme = value }
        StudioThemePicker {
            title: "Tema del centro solo con el fondo actual"
            allowGlobal: true
            enabled: !!editor.studio.wallpaperSettings.activeWallpaper && editor.associations.ready
            theme: editor.studio.wallpaperThemes.center ?? ""
            onChosen: value => editor.studio.setWallpaperTheme("center", value)
        }
        CrimsonEditor {
            Layout.fillWidth: true
            objectName: "roryBarCenter"
            title: "Centro de control"
            symbol: "control"
            summary: "Tarjetas, acciones rápidas, tamaño y colores"
            forRoryBar: true
            appearanceTheme: editor.studio.roryCenterTheme
            config: editor.studio.roryCrimson
            controller: editor.inputs
            owner: "rorybar"
            onChanged: next => editor.studio.saveRoryCrimson(next)
        }
        Label {
            Layout.fillWidth: true
            text: editor.studio.roryCrimsonError
            visible: text !== ""
            color: editor.ui.danger
            wrapMode: Text.WordWrap
        }
        StudioCaption { text: "Todo de una vez" }
        StudioResetRow {
            text: "Restaurar toda la barra principal"
            detail: "Vuelven los módulos, la apariencia, los colores de ambos temas, las animaciones y el comportamiento originales. No se tocan la decoración Sakura, el centro de control, las notificaciones ni la barra modular."
            onConfirmed: {
                for (const category of ["modules", "appearance", "animation", "behavior"]) editor.studio.resetRoryBar(category)
                editor.studio.resetRoryBar("colors", "crimson")
                editor.studio.resetRoryBar("colors", "sakura")
                editor.studio.notificationOptions.showIcon = true
            }
        }
        StudioHint { text: "Los ajustes se guardan en .studio-settings.ini (sección RoryBarStyle) y se conservan al reiniciar." }
    }

    component Num: VisualizerSlider {
        required property string key
        Layout.fillWidth: true
        controller: editor.inputs
        explanation: ""
        from: Style.limits[key][0]
        to: Style.limits[key][1]
        value: editor.style[key]
        onValueEdited: v => editor.set(key, decimals > 0 ? v : Math.round(v))
    }
    component ColorRow: ColumnLayout {
        id: colorRow
        required property string key
        readonly property bool custom: !!editor.colors[key]
        Layout.fillWidth: true
        spacing: 4
        RowLayout {
            Layout.fillWidth: true
            Label { Layout.fillWidth: true; text: Style.colorLabels[colorRow.key]; color: editor.ui.label; wrapMode: Text.WordWrap }
            StudioChip { visible: !colorRow.custom; text: "Original" }
            StudioButton {
                visible: colorRow.custom
                text: "Original"
                symbol: "refresh"
                kind: "ghost"
                onClicked: editor.studio.editRoryBarColor(editor.theme, colorRow.key, "")
            }
        }
        StudioColorEditor {
            Layout.fillWidth: true
            controller: editor.inputs
            contextKey: "rorybar/" + editor.theme + "/" + colorRow.key
            value: editor.colorOf(colorRow.key)
            onColorEdited: c => editor.studio.editRoryBarColor(editor.theme, colorRow.key, c)
        }
    }
}
