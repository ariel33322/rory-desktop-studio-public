pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "StudioStyle.js" as S

// Studio › Barras: one place to customize RoryBar (the main top bar) and the
// modular taskbar. Both share this layout; each keeps its own settings.
ColumnLayout {
    id: bars
    objectName: "barsEditor"
    required property var studio
    required property var store
    required property var associations
    readonly property var ui: S.of(palette)
    readonly property bool rory: studio.barsTarget !== "modular"
    property string category: S.remembered("bars.category") ?? "general"
    onCategoryChanged: S.remember("bars.category", category)
    readonly property var categories: [
        {id: "general", title: "General", symbol: "home"},
        {id: "modules", title: "Iconos y módulos", symbol: "layers"},
        {id: "appearance", title: "Apariencia", symbol: "palette"},
        {id: "animation", title: "Animaciones", symbol: "motion"},
        {id: "decoration", title: "Decoración", symbol: "petal", roryOnly: true},
        {id: "behavior", title: "Comportamiento", symbol: "pointer"},
        {id: "advanced", title: "Avanzado", symbol: "settings"}
    ].filter(entry => rory || !entry.roryOnly)
    readonly property string shownCategory: categories.some(entry => entry.id === category) ? category : "general"
    readonly property var descriptions: ({
        general: rory ? "Tema, ocultación y una prueba rápida de la barra." : "Qué barra editas, su nombre, tema, posición y distribuciones.",
        modules: rory ? "Muestra, oculta y ordena los indicadores; elige qué hace cada clic." : "Qué módulos muestra la barra, en qué orden y sus opciones.",
        appearance: rory ? "Colores, transparencia, bordes, tamaño y ornamentos." : "Colores, transparencia, bordes, tamaños y desenfoque.",
        animation: "Cómo aparece, se oculta y reacciona al cursor.",
        decoration: "Ramas de cerezo y pétalos del tema Sakura Pink.",
        behavior: "Ocultación automática, sensibilidad y paneles.",
        advanced: rory ? "Centro de control y restauración completa." : "Orientación, pantalla, medidas exactas y centro de control."
    })
    spacing: 12

    // Bar selector: two large choices that explain what each bar is.
    RowLayout {
        Layout.fillWidth: true
        spacing: 8
        BarChoice {
            objectName: "barsTargetRory"
            target: "rory"
            title: "Barra principal"
            subtitle: "RoryBar · borde superior"
            symbol: "topbar"
        }
        BarChoice {
            objectName: "barsTargetModular"
            target: "modular"
            title: "Barra modular"
            subtitle: bars.store.bars.length === 0 ? "Sin barras todavía"
                : bars.store.bars.length === 1 ? "1 barra en «" + bars.store.layout.name + "»"
                : bars.store.bars.length + " barras en «" + bars.store.layout.name + "»"
            symbol: "taskbar"
        }
    }

    // Categories as wrapping pills, so all seven stay visible in a narrow panel.
    Flow {
        id: pills
        Layout.fillWidth: true
        spacing: 6
        Repeater {
            model: bars.categories
            delegate: AbstractButton {
                id: pill
                required property var modelData
                readonly property bool current: modelData.id === bars.shownCategory
                objectName: "barsCategory_" + modelData.id
                hoverEnabled: true
                Accessible.name: modelData.title
                implicitHeight: 32
                implicitWidth: pillRow.implicitWidth + 22
                onClicked: bars.category = modelData.id
                background: Rectangle {
                    radius: 16
                    color: pill.current ? bars.ui.selected : pill.hovered ? bars.ui.hover : bars.ui.field
                    border.color: pill.current ? S.alpha(bars.ui.accent, .6) : pill.visualFocus ? bars.ui.focus : bars.ui.border
                    Behavior on color { ColorAnimation { duration: S.fast } }
                    Behavior on border.color { ColorAnimation { duration: S.fast } }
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
                            color: pill.current ? bars.ui.accent : pill.hovered ? bars.ui.text : bars.ui.muted
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: pill.modelData.title
                            color: pill.current ? bars.ui.strong : pill.hovered ? bars.ui.text : bars.ui.muted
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
        text: bars.descriptions[bars.shownCategory] ?? ""
        color: bars.ui.muted
        font.pixelSize: S.type.body
        wrapMode: Text.WordWrap
    }

    ColumnLayout {
        id: content
        Layout.fillWidth: true
        spacing: 0
        opacity: swap.running ? swap.fade : 1
        RoryBarEditor {
            Layout.fillWidth: true
            visible: bars.rory
            studio: bars.studio
            associations: bars.associations
            category: bars.shownCategory
            onCategoryRequested: id => bars.category = id
        }
        TaskbarEditor {
            Layout.fillWidth: true
            visible: !bars.rory
            store: bars.store
            studio: bars.studio
            category: bars.shownCategory
        }
    }
    SequentialAnimation {
        id: swap
        property real fade: 1
        NumberAnimation { target: swap; property: "fade"; from: 0; to: 1; duration: S.normal; easing.type: Easing.OutCubic }
    }
    onShownCategoryChanged: swap.restart()
    onRoryChanged: swap.restart()

    component BarChoice: AbstractButton {
        id: choice
        required property string target
        required property string title
        required property string subtitle
        required property string symbol
        readonly property bool current: (bars.studio.barsTarget === "modular") === (target === "modular")
        Layout.fillWidth: true
        Layout.preferredWidth: 1
        implicitHeight: 64
        hoverEnabled: true
        Accessible.name: title + ". " + subtitle
        onClicked: { bars.studio.barsTarget = target; if (target === "modular") bars.store.dragging = false }
        background: Rectangle {
            radius: 12
            color: choice.current ? bars.ui.selected : choice.hovered ? bars.ui.hover : bars.ui.field
            border.width: choice.current ? 1.5 : 1
            border.color: choice.current ? bars.ui.accent : choice.visualFocus ? bars.ui.focus : bars.ui.border
            Behavior on color { ColorAnimation { duration: S.fast } }
            Behavior on border.color { ColorAnimation { duration: S.fast } }
        }
        contentItem: RowLayout {
            spacing: 10
            Rectangle {
                Layout.leftMargin: 4
                Layout.preferredWidth: 36
                Layout.preferredHeight: 36
                radius: 10
                color: choice.current ? bars.ui.accentSoft : "transparent"
                border.color: S.alpha(bars.ui.accent, choice.current ? .4 : .18)
                StudioIcon { anchors.centerIn: parent; name: choice.symbol; size: 20; color: choice.current ? bars.ui.accent : bars.ui.muted }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1
                Text {
                    Layout.fillWidth: true
                    text: choice.title
                    color: choice.current ? bars.ui.strong : bars.ui.text
                    font.pixelSize: S.type.body + 1
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }
                Text {
                    Layout.fillWidth: true
                    text: choice.subtitle
                    color: bars.ui.faint
                    font.pixelSize: S.type.caption
                    elide: Text.ElideRight
                }
            }
        }
    }
}
