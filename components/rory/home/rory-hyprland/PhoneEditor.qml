pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "PhoneStyle.js" as Style
import "RoryTheme.js" as Theme
import "StudioStyle.js" as S

// Studio › Teléfono: customizes the Crimson Noir phone launcher. Every change is
// written at once to the shared document and the phone, kept open as a live
// preview while this section is shown, applies it immediately.
ColumnLayout {
    id: editor
    objectName: "phoneEditor"
    required property var studio
    readonly property var phone: studio.phone
    readonly property var style: phone.config
    readonly property var inputs: studio.roryCrimsonInputs
    readonly property var ui: S.of(palette)
    readonly property string phoneTheme: phone.phoneTheme
    // Theme whose colors are edited. Starts on the theme the phone shows.
    property string colorTheme: S.remembered("phone.colorTheme") ?? phoneTheme
    onColorThemeChanged: S.remember("phone.colorTheme", colorTheme)
    readonly property string colorThemeName: Theme.names[Theme.ids.indexOf(colorTheme)] || colorTheme
    readonly property var colors: style.colors[colorTheme] ?? ({})
    property string category: S.remembered("phone.category") ?? "general"
    onCategoryChanged: { S.remember("phone.category", category); swap.restart() }
    readonly property var categories: [
        {id: "general", title: "General", symbol: "home"},
        {id: "appearance", title: "Apariencia", symbol: "palette"},
        {id: "icons", title: "Iconos y aplicaciones", symbol: "grid"},
        {id: "animation", title: "Animaciones", symbol: "motion"},
        {id: "behavior", title: "Comportamiento", symbol: "pointer"},
        {id: "advanced", title: "Avanzado", symbol: "settings"}
    ]
    readonly property var descriptions: ({
        general: "Tema, tamaño y posición del teléfono en la pantalla.",
        appearance: "Colores de cada tema, carcasa, sombra, transparencias y reloj.",
        icons: "Cuadrícula, forma y tamaño de los iconos, dock, cajón y carpetas.",
        animation: "Cómo entra, sale, se desbloquea y responde al cursor.",
        behavior: "Bloqueo, cierre, búsqueda, cajón y páginas.",
        advanced: "Organización de las apps y restauración completa."
    })
    readonly property int capacity: style.columns * style.rows
    spacing: 12

    function set(key, value) { phone.edit(key, value) }
    function colorOf(key) { return Style.shownColor(style, colorTheme, key) }
    Component.onCompleted: phone.refreshStatus()

    // Connection with the phone.
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: statusRow.implicitHeight + 16
        radius: 12
        color: S.alpha(editor.ui.surface, .8)
        border.color: editor.phone.phoneReachable ? editor.ui.border : S.alpha(editor.ui.danger, .5)
        RowLayout {
            id: statusRow
            x: 10; y: 8
            width: parent.width - 20
            spacing: 10
            Rectangle {
                Layout.preferredWidth: 36
                Layout.preferredHeight: 36
                radius: 10
                color: editor.ui.accentSoft
                StudioIcon { anchors.centerIn: parent; name: "phone"; size: 20; color: editor.ui.accent }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1
                Text {
                    Layout.fillWidth: true
                    text: editor.phone.phoneReachable ? "Vista previa en el teléfono real" : "No se encuentra el teléfono"
                    color: editor.ui.strong
                    font.pixelSize: S.type.body + 1
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }
                Text {
                    Layout.fillWidth: true
                    text: {
                        const st = editor.phone.phoneStatus
                        if (!editor.phone.phoneReachable || !st)
                            return "Los cambios se guardan igualmente y se aplicarán al abrirlo (Super)."
                        const name = Theme.names[Theme.ids.indexOf(st.theme)] || st.theme
                        return name + " · " + (st.pages === 1 ? "1 página" : st.pages + " páginas") + " · "
                            + st.items + (st.items === 1 ? " icono" : " iconos") + " · dock con " + st.dock
                    }
                    color: editor.ui.faint
                    font.pixelSize: S.type.caption
                    wrapMode: Text.WordWrap
                }
            }
            StudioButton { text: "Comprobar"; symbol: "refresh"; kind: "ghost"; onClicked: { editor.phone.preview(true); editor.phone.refreshStatus() } }
        }
    }

    Flow {
        Layout.fillWidth: true
        spacing: 6
        Repeater {
            model: editor.categories
            delegate: AbstractButton {
                id: pill
                required property var modelData
                readonly property bool current: modelData.id === editor.category
                objectName: "phoneCategory_" + modelData.id
                hoverEnabled: true
                Accessible.name: modelData.title
                implicitHeight: 32
                implicitWidth: pillRow.implicitWidth + 22
                onClicked: editor.category = modelData.id
                background: Rectangle {
                    radius: 16
                    color: pill.current ? editor.ui.selected : pill.hovered ? editor.ui.hover : editor.ui.field
                    border.color: pill.current ? S.alpha(editor.ui.accent, .6) : pill.visualFocus ? editor.ui.focus : editor.ui.border
                    Behavior on color { ColorAnimation { duration: S.fast } }
                }
                contentItem: Item {
                    Row {
                        id: pillRow
                        anchors.centerIn: parent
                        spacing: 6
                        StudioIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            name: pill.modelData.symbol
                            size: 15
                            color: pill.current ? editor.ui.accent : pill.hovered ? editor.ui.text : editor.ui.muted
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: pill.modelData.title
                            color: pill.current ? editor.ui.strong : pill.hovered ? editor.ui.text : editor.ui.muted
                            font.pixelSize: S.type.body
                            font.weight: pill.current ? Font.DemiBold : Font.Normal
                        }
                    }
                }
            }
        }
    }
    Label {
        Layout.fillWidth: true
        text: editor.descriptions[editor.category] ?? ""
        color: editor.ui.muted
        font.pixelSize: S.type.body
        wrapMode: Text.WordWrap
    }
    Label {
        Layout.fillWidth: true
        visible: editor.phone.error !== ""
        text: editor.phone.error
        color: editor.ui.danger
        wrapMode: Text.WordWrap
    }

    ColumnLayout {
        id: content
        Layout.fillWidth: true
        spacing: 10
        opacity: swap.running ? swap.fade : 1

        // ── General ───────────────────────────────────────────────────
        ColumnLayout {
            Layout.fillWidth: true
            visible: editor.category === "general"
            spacing: 10
            StudioCaption { text: "Esencial" }
            StudioChoiceRow {
                objectName: "phoneThemeMode"
                title: "Tema del teléfono"
                ids: Style.themeModes
                labels: Style.themeModeLabels
                current: editor.style.themeMode
                comboWidth: 220
                onChosen: value => editor.set("themeMode", value)
            }
            StudioHint {
                text: editor.style.themeMode === "studio"
                    ? "Ahora muestra " + (Theme.names[Theme.ids.indexOf(editor.phoneTheme)] || editor.phoneTheme) + ", el tema de la barra principal (incluido el tema por fondo)."
                    : "Cada tema guarda sus propios colores en «Apariencia»."
            }
            Flow {
                Layout.fillWidth: true
                spacing: 6
                StudioButton { text: "Probar la animación"; symbol: "play"; kind: "primary"; onClicked: editor.phone.replay() }
                StudioButton { text: "Mostrar el cajón"; symbol: "grid"; onClicked: editor.phone.openDrawer() }
                StudioButton { text: "Pantalla de inicio"; symbol: "home"; kind: "ghost"; onClicked: editor.phone.showHome() }
            }
            StudioHint { text: "Mientras esta sección está abierta, el teléfono se queda visible y no se cierra al usar Studio, para que veas cada cambio al momento." }

            StudioCaption { text: "Tamaño y posición" }
            Flow {
                Layout.fillWidth: true
                spacing: 6
                Repeater {
                    model: [["Compacto", 260, 520], ["Original", 300, 600], ["Alto", 300, 660], ["Grande", 350, 700], ["Tableta", 460, 640]]
                    delegate: StudioButton {
                        required property var modelData
                        text: modelData[0]
                        kind: editor.style.width === modelData[1] && editor.style.height === modelData[2] ? "primary" : "normal"
                        onClicked: editor.phone.editMany({width: modelData[1], height: modelData[2]})
                    }
                }
            }
            Num { key: "width"; label: "Anchura" }
            Num { key: "height"; label: "Altura" }
            Num { key: "scale"; label: "Escala (1 = tamaño real)"; decimals: 2 }
            StudioToggle {
                text: "Reducirlo automáticamente si no cabe en la pantalla"
                checked: editor.style.autoFit
                onToggled: editor.set("autoFit", checked)
            }
            StudioChoiceRow {
                title: "Posición horizontal"
                ids: Style.hAligns
                labels: Style.hAlignLabels
                current: editor.style.hAlign
                onChosen: value => editor.set("hAlign", value)
            }
            Num { key: "marginX"; label: "Distancia al borde lateral"; enabled: editor.style.hAlign !== "center" }
            StudioChoiceRow {
                title: "Posición vertical"
                ids: Style.vAligns
                labels: Style.vAlignLabels
                current: editor.style.vAlign
                onChosen: value => editor.set("vAlign", value)
            }
            Num { key: "marginY"; label: "Distancia al borde superior o inferior"; enabled: editor.style.vAlign !== "center" }
            StudioHint {
                visible: editor.style.hAlign === "right"
                text: "Studio se acopla a la derecha: con el teléfono en ese lado puede quedar detrás del panel mientras editas."
            }
            StudioCaption { text: "Atajos a las categorías" }
            GridLayout {
                Layout.fillWidth: true
                columns: editor.width > 420 ? 2 : 1
                columnSpacing: 8
                rowSpacing: 8
                Repeater {
                    model: [["appearance", "Apariencia", "Colores por tema, carcasa y sombra", "palette"],
                        ["icons", "Iconos y aplicaciones", "Columnas, filas, dock y cajón", "grid"],
                        ["animation", "Animaciones", "Entrada, salida, iconos y páginas", "motion"],
                        ["behavior", "Comportamiento", "Bloqueo, búsqueda y páginas", "pointer"]]
                    delegate: StudioCard {
                        required property var modelData
                        Layout.fillWidth: true
                        title: modelData[1]
                        description: modelData[2]
                        symbol: modelData[3]
                        onClicked: editor.category = modelData[0]
                    }
                }
            }
            StudioResetRow { text: "Restaurar tema, tamaño y posición"; onConfirmed: editor.phone.reset("general") }
        }

        // ── Apariencia ────────────────────────────────────────────────
        ColumnLayout {
            Layout.fillWidth: true
            visible: editor.category === "appearance"
            spacing: 10
            StudioCaption { text: "Colores"; hint: "Se guardan por tema" }
            StudioChoiceRow {
                objectName: "phoneColorTheme"
                title: "Editar los colores de"
                ids: Theme.ids
                labels: Theme.names.map((name, i) => name + (Theme.ids[i] === editor.phoneTheme ? " · visible" : ""))
                current: editor.colorTheme
                onChosen: value => editor.colorTheme = value
            }
            StudioHint {
                visible: editor.colorTheme !== editor.phoneTheme
                text: "El teléfono muestra ahora el otro tema. Cambia «Tema del teléfono» en General para ver estos colores."
            }
            Repeater {
                model: Style.colorGroups
                delegate: StudioSection {
                    id: group
                    required property var modelData
                    required property int index
                    objectName: "phoneColors_" + modelData.id
                    title: modelData.title
                    symbol: "palette"
                    summary: modelData.keys.map(key => Style.colorLabels[key]).join(", ")
                    expanded: index === 0
                    Repeater {
                        model: group.modelData.keys
                        delegate: ColorRow { required property string modelData; key: modelData }
                    }
                }
            }
            StudioResetRow {
                text: "Restaurar los colores originales de " + editor.colorThemeName
                detail: "Vuelven los colores originales de este tema. El otro tema y el resto de ajustes no cambian."
                onConfirmed: editor.phone.reset("colors", editor.colorTheme)
            }
            StudioCaption { text: "Carcasa" }
            Num { key: "radius"; label: "Redondeo de las esquinas" }
            Num { key: "borderWidth"; label: "Grosor del borde" }
            StudioSection {
                objectName: "phoneScreenShape"
                title: "Pantalla"
                symbol: "shape"
                summary: "Marco interior y redondeo de la pantalla"
                advanced: true
                expanded: false
                Num { key: "bezel"; label: "Marco alrededor de la pantalla" }
                Num { key: "screenRadius"; label: "Redondeo de la pantalla" }
            }
            StudioSection {
                objectName: "phoneShadow"
                title: "Sombra"
                symbol: "layers"
                summary: "Sombra suave bajo el teléfono"
                expanded: false
                StudioToggle { text: "Proyectar una sombra"; checked: editor.style.shadow; onToggled: editor.set("shadow", checked) }
                Num { key: "shadowBlur"; label: "Difuminado"; decimals: 2; enabled: editor.style.shadow }
                Num { key: "shadowOpacity"; label: "Intensidad"; decimals: 2; enabled: editor.style.shadow }
                Num { key: "shadowOffset"; label: "Desplazamiento hacia abajo"; enabled: editor.style.shadow }
                StudioHint { text: "El color de la sombra está en «Carcasa y pantalla». Solo se dibuja mientras el teléfono está abierto." }
            }
            StudioSection {
                objectName: "phoneTransparency"
                title: "Transparencias"
                symbol: "eye"
                summary: "Iconos, dock, cajón, botones y oscurecer el fondo"
                expanded: false
                Num { key: "wallpaperDim"; label: "Oscurecer el fondo de inicio"; decimals: 2 }
                Num { key: "tileOpacity"; label: "Opacidad del fondo de los iconos"; decimals: 2 }
                Num { key: "dockOpacity"; label: "Opacidad del dock"; decimals: 2 }
                Num { key: "drawerOpacity"; label: "Opacidad del cajón"; decimals: 2 }
                Num { key: "chipOpacity"; label: "Opacidad de los botones flotantes"; decimals: 2 }
            }
            StudioSection {
                objectName: "phoneClock"
                title: "Reloj y barra de estado"
                symbol: "clock"
                summary: "Hora, fecha, formato y batería"
                expanded: false
                StudioToggle { text: "Mostrar la hora"; checked: editor.style.showClock; onToggled: editor.set("showClock", checked) }
                StudioToggle { text: "Mostrar la fecha"; checked: editor.style.showDate; onToggled: editor.set("showDate", checked) }
                StudioChoiceRow {
                    title: "Formato"
                    ids: Style.clockFormats
                    labels: Style.clockFormatLabels
                    current: editor.style.clockFormat
                    onChosen: value => editor.set("clockFormat", value)
                }
                Num { key: "clockSize"; label: "Tamaño de la hora"; enabled: editor.style.showClock }
                Num { key: "dateSize"; label: "Tamaño de la fecha"; enabled: editor.style.showDate }
                Num { key: "clockTop"; label: "Distancia al borde superior" }
                StudioToggle { text: "Barra de estado con hora y batería"; checked: editor.style.showStatusBar; onToggled: editor.set("showStatusBar", checked) }
                StudioToggle { text: "Botón de opciones (fondos y Studio)"; checked: editor.style.showWallpaperButton; onToggled: editor.set("showWallpaperButton", checked) }
                StudioHint { visible: !editor.style.showWallpaperButton; text: "Sin el botón, los fondos del teléfono solo se cambian volviéndolo a activar." }
            }
            StudioResetRow {
                text: "Restaurar la apariencia"
                detail: "Vuelven la carcasa, la sombra, las transparencias y el reloj originales. Los colores se restauran con su propio botón."
                onConfirmed: editor.phone.reset("appearance")
            }
        }

        // ── Iconos y aplicaciones ─────────────────────────────────────
        ColumnLayout {
            Layout.fillWidth: true
            visible: editor.category === "icons"
            spacing: 10
            StudioCaption { text: "Cuadrícula de inicio"; hint: editor.capacity + " iconos por página" }
            Num { key: "columns"; label: "Columnas" }
            Num { key: "rows"; label: "Filas" }
            StudioHint { text: "Si los iconos no caben, pasan a otra página sin perderse. Al volver a una cuadrícula mayor recuperan su sitio." }
            Num { key: "spacingY"; label: "Separación vertical entre aplicaciones" }
            Num { key: "spacingX"; label: "Separación horizontal entre aplicaciones" }
            StudioSection {
                objectName: "phoneGridPlace"
                title: "Situación de la cuadrícula"
                symbol: "sliders"
                summary: "Altura desde arriba, márgenes e indicador de páginas"
                advanced: true
                expanded: false
                Num { key: "gridTop"; label: "Distancia desde el borde superior" }
                Num { key: "gridSide"; label: "Margen a los lados" }
                StudioToggle { text: "Puntos indicadores de página"; checked: editor.style.showPageDots; onToggled: editor.set("showPageDots", checked) }
            }
            StudioCaption { text: "Iconos" }
            StudioChoiceRow {
                title: "Forma del fondo"
                ids: Style.tileShapes
                labels: Style.tileShapeLabels
                current: editor.style.tileShape
                onChosen: value => editor.set("tileShape", value)
            }
            Num { key: "tileSize"; label: "Tamaño del fondo" }
            Num { key: "iconSize"; label: "Tamaño del icono" }
            Num { key: "tileRadius"; label: "Redondeo del fondo"; enabled: editor.style.tileShape === "rounded" }
            StudioToggle { text: "Mostrar los nombres"; checked: editor.style.showLabels; onToggled: editor.set("showLabels", checked) }
            Num { key: "labelSize"; label: "Tamaño de los nombres"; enabled: editor.style.showLabels }
            StudioSection {
                objectName: "phoneDock"
                title: "Dock"
                symbol: "taskbar"
                summary: "Huecos, tamaño de los iconos y forma"
                expanded: false
                StudioToggle { text: "Mostrar el dock"; checked: editor.style.showDock; onToggled: editor.set("showDock", checked) }
                Num { key: "dockSize"; label: "Número de huecos"; enabled: editor.style.showDock }
                Num { key: "dockIconSize"; label: "Tamaño de los iconos"; enabled: editor.style.showDock }
                Num { key: "dockHeight"; label: "Altura"; enabled: editor.style.showDock }
                Num { key: "dockRadius"; label: "Redondeo"; enabled: editor.style.showDock }
            }
            StudioSection {
                objectName: "phoneDrawerLayout"
                title: "Cajón y carpetas"
                symbol: "folder"
                summary: "Columnas, tamaño de los iconos y nombres largos"
                expanded: false
                Num { key: "drawerColumns"; label: "Columnas del cajón" }
                Num { key: "drawerIconSize"; label: "Tamaño de los iconos del cajón" }
                StudioToggle { text: "Nombres en dos líneas en el cajón"; checked: editor.style.drawerLabelLines; onToggled: editor.set("drawerLabelLines", checked) }
                Num { key: "folderColumns"; label: "Columnas dentro de una carpeta" }
            }
            StudioNotice {
                Layout.fillWidth: true
                symbol: "info"
                title: "Organiza las apps en el propio teléfono"
                text: "Mantén pulsado un icono para moverlo. Suéltalo sobre otro para crear una carpeta, en el borde para cambiar de página o sobre el dock para fijarlo. Con clic derecho: favoritas, dock, ocultar del cajón y las acciones de cada app."
            }
            StudioResetRow { text: "Restaurar iconos y aplicaciones"; detail: "Vuelven la cuadrícula, los iconos, el dock y el cajón originales. La organización de tus apps no cambia."; onConfirmed: editor.phone.reset("icons") }
        }

        // ── Animaciones ───────────────────────────────────────────────
        ColumnLayout {
            Layout.fillWidth: true
            visible: editor.category === "animation"
            spacing: 10
            StudioCaption { text: "Estilos rápidos" }
            Flow {
                Layout.fillWidth: true
                spacing: 6
                Repeater {
                    model: Style.presetIds
                    delegate: StudioButton {
                        required property string modelData
                        required property int index
                        objectName: "phonePreset_" + modelData
                        text: Style.presetLabels[index]
                        kind: Style.matchesPreset(editor.style, modelData) ? "primary" : "normal"
                        onClicked: { editor.phone.applyPreset(modelData); editor.phone.replay() }
                    }
                }
            }
            StudioCaption { text: "Esencial" }
            StudioToggle { text: "Animar el teléfono"; checked: editor.style.animate; onToggled: editor.set("animate", checked) }
            Num { key: "speed"; label: "Velocidad general (1 = normal)"; decimals: 2; enabled: editor.style.animate }
            Num { key: "openMs"; label: "Duración de la apertura (ms)"; enabled: editor.style.animate }
            Num { key: "closeMs"; label: "Duración del cierre (ms)"; enabled: editor.style.animate }
            StudioChoiceRow {
                title: "Curva"
                ids: Style.easings
                labels: Style.easingLabels
                current: editor.style.easing
                enabled: editor.style.animate
                onChosen: value => editor.set("easing", value)
            }
            StudioChoiceRow {
                title: "Entrada"
                ids: Style.directions
                labels: Style.directionLabels
                current: editor.style.direction
                comboWidth: 220
                enabled: editor.style.animate
                onChosen: value => editor.set("direction", value)
            }
            StudioButton { text: "Probar la animación"; symbol: "play"; onClicked: editor.phone.replay() }
            StudioSection {
                objectName: "phoneMotion"
                title: "Giro, escala y desvanecido"
                symbol: "motion"
                summary: "El giro de entrada, la escala inicial y la transparencia"
                advanced: true
                expanded: false
                enabled: editor.style.animate
                Num { key: "openRotation"; label: "Giro al aparecer (grados, 0 = sin giro)" }
                Num { key: "closeRotation"; label: "Giro al ocultarse (grados)" }
                Num { key: "openScale"; label: "Escala inicial (1 = sin zoom)"; decimals: 2 }
                StudioToggle { text: "Desvanecer al entrar y salir"; checked: editor.style.openFade; onToggled: editor.set("openFade", checked) }
            }
            StudioSection {
                objectName: "phoneUnlock"
                title: "Desbloqueo"
                symbol: "phone"
                summary: "Cómo se retira la pantalla de bloqueo"
                expanded: false
                enabled: editor.style.animate && editor.style.lockScreen
                StudioChoiceRow {
                    title: "Transición"
                    ids: Style.unlockStyles
                    labels: Style.unlockStyleLabels
                    current: editor.style.unlockStyle
                    comboWidth: 220
                    onChosen: value => editor.set("unlockStyle", value)
                }
                Num { key: "unlockMs"; label: "Duración (ms)" }
                StudioHint { visible: !editor.style.lockScreen; text: "La pantalla de bloqueo está desactivada en «Comportamiento»." }
            }
            StudioSection {
                objectName: "phoneIconMotion"
                title: "Aparición de los iconos"
                symbol: "sparkle"
                summary: "Los iconos entran uno tras otro al desbloquear y al abrir el cajón"
                expanded: false
                enabled: editor.style.animate
                StudioChoiceRow {
                    title: "Efecto"
                    ids: Style.iconEffects
                    labels: Style.iconEffectLabels
                    current: editor.style.iconEffect
                    comboWidth: 220
                    onChosen: value => { editor.set("iconEffect", value); editor.phone.replay() }
                }
                Num { key: "iconMs"; label: "Duración de cada icono (ms)"; enabled: editor.style.iconEffect !== "none" }
                Num { key: "iconStagger"; label: "Retraso entre iconos (ms)"; enabled: editor.style.iconEffect !== "none" }
            }
            StudioSection {
                objectName: "phoneTransitions"
                title: "Páginas, cajón y carpetas"
                symbol: "layers"
                summary: "Transiciones al cambiar de pantalla"
                expanded: false
                enabled: editor.style.animate
                StudioChoiceRow {
                    title: "Cambio de página"
                    ids: Style.pageEffects
                    labels: Style.pageEffectLabels
                    current: editor.style.pageEffect
                    onChosen: value => editor.set("pageEffect", value)
                }
                Num { key: "pageMs"; label: "Duración del cambio de página (ms)"; enabled: editor.style.pageEffect !== "none" }
                StudioChoiceRow {
                    title: "Cajón de aplicaciones"
                    ids: Style.drawerEffects
                    labels: Style.drawerEffectLabels
                    current: editor.style.drawerEffect
                    onChosen: value => { editor.set("drawerEffect", value); editor.phone.openDrawer() }
                }
                Num { key: "drawerMs"; label: "Duración del cajón (ms)" }
                Num { key: "folderMs"; label: "Apertura de las carpetas (ms)" }
            }
            StudioSection {
                objectName: "phoneHoverLaunch"
                title: "Cursor y lanzamiento"
                symbol: "pointer"
                summary: "Respuesta al pasar el cursor y al abrir una app"
                expanded: false
                StudioChoiceRow {
                    title: "Al pasar el cursor"
                    ids: Style.hoverEffects
                    labels: Style.hoverEffectLabels
                    current: editor.style.hoverEffect
                    onChosen: value => editor.set("hoverEffect", value)
                }
                Num { key: "hoverScale"; label: "Zoom al pasar el cursor"; decimals: 2; enabled: editor.style.hoverEffect === "grow" || editor.style.hoverEffect === "lift" }
                Num { key: "hoverMs"; label: "Duración del resalte (ms)"; enabled: editor.style.hoverEffect !== "none" }
                StudioChoiceRow {
                    title: "Al abrir una app"
                    ids: Style.launchEffects
                    labels: Style.launchEffectLabels
                    current: editor.style.launchEffect
                    enabled: editor.style.animate
                    onChosen: value => editor.set("launchEffect", value)
                }
                Num { key: "launchMs"; label: "Duración del efecto (ms)"; enabled: editor.style.animate && editor.style.launchEffect !== "none" }
            }
            StudioHint { text: "Ninguna animación se repite sola: todas terminan en cuanto el teléfono aparece, cambia de pantalla o se cierra." }
            StudioResetRow { text: "Restaurar las animaciones"; onConfirmed: editor.phone.reset("animation") }
        }

        // ── Comportamiento ────────────────────────────────────────────
        ColumnLayout {
            Layout.fillWidth: true
            visible: editor.category === "behavior"
            spacing: 10
            StudioCaption { text: "Esencial" }
            StudioToggle { text: "Mostrar la pantalla de bloqueo al abrirlo"; checked: editor.style.lockScreen; onToggled: editor.set("lockScreen", checked) }
            StudioToggle { text: "Cerrarlo al hacer clic fuera"; checked: editor.style.closeOnFocusLoss; onToggled: editor.set("closeOnFocusLoss", checked) }
            StudioHint { visible: !editor.style.closeOnFocusLoss; text: "Se cierra con Super, Escape o al abrir una aplicación." }
            StudioChoiceRow {
                title: "Abrir la aplicación"
                ids: Style.launchTimings
                labels: Style.launchTimingLabels
                current: editor.style.launchTiming
                comboWidth: 230
                onChosen: value => editor.set("launchTiming", value)
            }
            StudioChoiceRow {
                title: "Al abrir el teléfono, mostrar"
                ids: Style.openTargets
                labels: Style.openTargetLabels
                current: editor.style.openOn
                onChosen: value => editor.set("openOn", value)
            }
            StudioHint { text: "Una pulsación breve de Super abre y cierra el teléfono; el atajo no cambia." }
            StudioSection {
                objectName: "phoneSearch"
                title: "Búsqueda"
                symbol: "keyboard"
                summary: "Escribir para buscar, Intro y palabras clave"
                expanded: false
                StudioToggle { text: "Empezar a buscar al escribir en la pantalla de inicio"; checked: editor.style.typeToSearch; onToggled: editor.set("typeToSearch", checked) }
                StudioToggle { text: "Intro abre el primer resultado"; checked: editor.style.enterLaunchesFirst; onToggled: editor.set("enterLaunchesFirst", checked) }
                StudioToggle { text: "Buscar también por descripción, categoría y palabras clave"; checked: editor.style.searchKeywords; onToggled: editor.set("searchKeywords", checked) }
                StudioHint { text: "En el cajón, las flechas y Tab mueven la selección; Intro abre la app seleccionada. La búsqueda ignora tildes y mayúsculas." }
            }
            StudioSection {
                objectName: "phoneDrawerBehavior"
                title: "Cajón de aplicaciones"
                symbol: "grid"
                summary: "Orden, favoritas y recientes"
                expanded: false
                StudioChoiceRow {
                    title: "Orden"
                    ids: Style.drawerSorts
                    labels: Style.drawerSortLabels
                    current: editor.style.drawerSort
                    onChosen: value => editor.set("drawerSort", value)
                }
                StudioToggle { text: "Fila de favoritas arriba"; checked: editor.style.showFavorites; onToggled: editor.set("showFavorites", checked) }
                StudioToggle { text: "Fila de apps recientes"; checked: editor.style.showRecents; onToggled: editor.set("showRecents", checked) }
            }
            StudioSection {
                objectName: "phonePages"
                title: "Páginas y carpetas"
                symbol: "layers"
                summary: "Rueda del ratón, bordes, carpetas y última página"
                expanded: false
                StudioToggle { text: "Cambiar de página con la rueda del ratón"; checked: editor.style.wheelPages; onToggled: editor.set("wheelPages", checked) }
                StudioToggle { text: "Pasar de página al llevar un icono al borde"; checked: editor.style.edgeFlip; onToggled: editor.set("edgeFlip", checked) }
                StudioToggle { text: "Crear carpetas al soltar un icono sobre otro"; checked: editor.style.folders; onToggled: editor.set("folders", checked) }
                StudioToggle { text: "Recordar la última página al abrirlo"; checked: editor.style.rememberPage; onToggled: editor.set("rememberPage", checked) }
            }
            StudioResetRow { text: "Restaurar el comportamiento"; onConfirmed: editor.phone.reset("behavior") }
        }

        // ── Avanzado ──────────────────────────────────────────────────
        ColumnLayout {
            Layout.fillWidth: true
            visible: editor.category === "advanced"
            spacing: 10
            StudioCaption { text: "Organización de las apps" }
            StudioHint { text: "Páginas, carpetas, dock, favoritas, apps ocultas y uso se guardan en el propio teléfono (organizacion.json, en su carpeta de datos de Quickshell) y se conservan al reiniciar. El archivo original accesos-inicio.json se mantiene intacto." }
            StudioResetRow {
                text: "Restaurar la organización original"
                detail: "Vuelven los ocho accesos y el dock originales. Se pierden las carpetas, páginas, favoritas y apps ocultas. Los ajustes visuales no cambian."
                onConfirmed: editor.phone.resetOrganization()
            }
            StudioCaption { text: "Todo de una vez" }
            StudioResetRow {
                text: "Restaurar todo el teléfono"
                detail: "Vuelven el tamaño, la apariencia, los colores de ambos temas, los iconos, las animaciones y el comportamiento originales. La organización de las apps no cambia."
                onConfirmed: editor.phone.resetAll()
            }
            StudioHint { text: "Los ajustes se guardan en " + editor.phone.path + ". El teléfono los vigila y aplica cada cambio al momento." }
        }
    }
    SequentialAnimation {
        id: swap
        property real fade: 1
        NumberAnimation { target: swap; property: "fade"; from: 0; to: 1; duration: S.normal; easing.type: Easing.OutCubic }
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
                onClicked: editor.phone.editColor(editor.colorTheme, colorRow.key, "")
            }
        }
        StudioColorEditor {
            Layout.fillWidth: true
            controller: editor.inputs
            contextKey: "phone/" + editor.colorTheme + "/" + colorRow.key
            value: editor.colorOf(colorRow.key)
            onColorEdited: c => editor.phone.editColor(editor.colorTheme, colorRow.key, c)
        }
    }
}
