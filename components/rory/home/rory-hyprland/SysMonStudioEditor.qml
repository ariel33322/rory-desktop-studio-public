pragma ComponentBehavior: Bound
import QtQuick
import "edit"
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import "StudioStyle.js" as S

// Rory System Monitor Studio editor: a Studio card over the desktop, which is
// the preview. Opened from Monitor del sistema › Ajustes (and, if enabled, by
// right clicking an indicator).
PanelWindow {
    id: editor
    required property ShellScreen modelData
    required property var studio
    required property var monitor
    property int category: 0
    property real panelWidth: 540
    property real panelHeight: 860
    readonly property var categories: [
        {title: "Indicadores", symbol: "list", group: "content"},
        {title: "Fuentes de datos", symbol: "gauge", group: "general"},
        {title: "Transformación", symbol: "pointer", group: "transform"},
        {title: "Representación", symbol: "shape", group: "shapes"},
        {title: "Apariencia", symbol: "fill", group: "appearance"},
        {title: "Colores", symbol: "palette", group: "appearance"},
        {title: "Animaciones", symbol: "motion", group: "animations"},
        {title: "Capas", symbol: "layers", group: "layers"},
        {title: "Perfiles", symbol: "save", group: "profiles"},
        {title: "Rendimiento", symbol: "refresh", group: "general"}
    ]
    function showCategory(title) { const i = categories.findIndex(c => c.title === title); if (i >= 0) category = i }
    onShownChanged: if (shown) EditBus.registerCategories("monitor", categories.map(c => ({id: c.title, group: c.group})), showCategory)
        else EditBus.unregisterCategories("monitor", showCategory)
    readonly property bool shown: monitor.editorOpen && monitor.editorScreen === modelData
    screen: modelData
    anchors { top: true; bottom: true; left: true; right: true }
    visible: shown || card.reveal > 0.01
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "rory-monitor-studio-editor"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: shown ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    mask: Region {
        // Geometría explícita: la región sigue a la ventana al moverla o redimensionarla.
        x: editor.shown ? card.x : 0; y: editor.shown ? card.y : 0
        width: editor.shown ? card.width : 0; height: editor.shown ? card.height : 0
        Region { item: editor.shown && card.Overlay.overlay && card.Overlay.overlay.visible ? card.Overlay.overlay : null }
    }
    readonly property var inputs: studio ? studio.roryCrimsonInputs : null
    function finish() { card.forceActiveFocus(); if (inputs && inputs.finish) inputs.finish() }
    function closeEditor() { finish(); monitor.closeEditor() }

    StudioSurface {
        id: card
        theme: editor.studio ? editor.studio.roryBarTheme : "crimson"
        probeName: "studio-monitor"
        shown: editor.shown
        peeking: header.peeking
        // Posición y tamaño comunes a todos los editores de Studio.
        x: frame.rect.x; y: frame.rect.y
        width: frame.rect.w; height: frame.rect.h
        StudioFrameControl { id: frame; card: card; area: editor.contentItem }
        ColumnLayout {
            anchors.fill: parent; anchors.margins: 12; spacing: 10
            StudioHeader {
                id: header
                Layout.fillWidth: true
                title: "Monitor del sistema"
                section: editor.categories[editor.category].title
                symbol: "gauge"
                showHome: editor.studio !== null
                dragTarget: card
                dragMinimumX: 0; dragMaximumX: Math.max(0, editor.width - card.width)
                dragMinimumY: 0; dragMaximumY: Math.max(0, editor.height - card.height)
                onHomeRequested: { editor.finish(); editor.monitor.closeEditor(); editor.studio.home(editor.modelData) }
                onCloseRequested: editor.closeEditor()
                onDragFinished: frame.commit()
            }
            StudioNavigation { Layout.fillWidth: true; visible: editor.studio !== null; studio: editor.studio; targetScreen: editor.modelData; destination: "monitorStudio" }
            StudioProfileBar { objectName: "monitorProfileBar"; Layout.fillWidth: true; manager: editor.monitor.profileManager }
            StudioEditToolbar {
                Layout.fillWidth: true
                component: "monitor"
                undoEnabled: editor.monitor.undoStack.length > 0
                redoEnabled: editor.monitor.redoStack.length > 0
                selectionText: "Selección: " + (editor.monitor.primaryElement ? editor.monitor.primaryElement.name
                    + (editor.monitor.selection.length > 1 ? " +" + (editor.monitor.selection.length - 1) : "") : "ninguna (haz clic en un indicador del escritorio)")
                onFinishRequested: editor.finish()
                onUndoRequested: editor.monitor.undo()
                onRedoRequested: editor.monitor.redo()
            }
            StudioTabs {
                objectName: "monitorCategories"
                Layout.fillWidth: true
                model: editor.categories
                currentIndex: editor.category
                compactName: "monitorCategorySelector"
                compactWidth: 900
                onActivated: index => { editor.finish(); editor.category = index }
            }
            ScrollView {
                id: scroll
                Layout.fillWidth: true; Layout.fillHeight: true; clip: true; contentWidth: availableWidth
                ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
                ColumnLayout {
                    id: pages
                    width: scroll.availableWidth; spacing: 12
                    opacity: tabFade.value
                    transform: tabSlide
                    // Profile confirmations, visible from every section (as in the clock editor).
                    Label { Layout.fillWidth: true; visible: text !== ""; text: editor.monitor.profileManager.error; color: card.ui.danger; wrapMode: Text.WordWrap }
                    StudioNotice {
                        visible: !!editor.monitor.profileManager.pendingChange
                        title: "Cambios de perfil sin guardar"
                        text: "Guardar, descartar o conservar los cambios antes de cargar otro perfil."
                        StudioButton { objectName: "monitorPendingSave"; text: "Guardar y cambiar"; kind: "primary"; onClicked: editor.monitor.profileManager.resolvePending("save") }
                        StudioButton { objectName: "monitorPendingDiscard"; text: "Descartar y cambiar"; onClicked: editor.monitor.profileManager.resolvePending("discard") }
                        StudioButton { text: "Cancelar"; kind: "ghost"; onClicked: editor.monitor.profileManager.resolvePending("cancel") }
                    }
                    StudioNotice {
                        visible: editor.monitor.profileManager.pendingDelete !== ""
                        symbol: "trash"
                        title: "Eliminar perfil"
                        text: "¿Eliminar «" + editor.monitor.profileManager.profileName(editor.monitor.profileManager.pendingDelete) + "»? El monitor del escritorio se conserva; los fondos que lo usaban pasan a la composición predeterminada."
                        StudioButton { objectName: "monitorConfirmDelete"; text: "Eliminar"; kind: "danger"; onClicked: editor.monitor.profileManager.confirmDelete(true) }
                        StudioButton { text: "Cancelar"; kind: "ghost"; onClicked: editor.monitor.profileManager.confirmDelete(false) }
                    }
                    StudioNotice {
                        visible: editor.monitor.profileManager.pendingSave !== ""
                        symbol: "save"
                        title: "Reemplazar perfil"
                        text: "¿Reemplazar «" + editor.monitor.profileManager.profileName(editor.monitor.profileManager.pendingSave) + "»?"
                        StudioButton { text: "Reemplazar"; kind: "primary"; onClicked: editor.monitor.profileManager.confirmSave(true) }
                        StudioButton { text: "Cancelar"; kind: "ghost"; onClicked: editor.monitor.profileManager.confirmSave(false) }
                    }
                    StudioNotice {
                        visible: !editor.monitor.active
                        symbol: "peek"
                        title: "Monitor original"
                        text: "Estás viendo el monitor actual convertido en indicadores independientes. Hasta el primer cambio no se guarda nada; «Restaurar el monitor original» (Perfiles) lo devuelve tal como estaba en cualquier momento."
                    }
                    SysMonStudioIndicatorsPanel { Layout.fillWidth: true; visible: editor.category === 0; monitor: editor.monitor }
                    SysMonStudioSourcePanel { Layout.fillWidth: true; visible: editor.category === 1; monitor: editor.monitor }
                    SysMonStudioTransformPanel { Layout.fillWidth: true; visible: editor.category === 2; monitor: editor.monitor }
                    Loader { Layout.fillWidth: true; active: editor.category === 3 && editor.shown; visible: active
                        sourceComponent: SysMonStudioViewPanel { monitor: editor.monitor } }
                    Loader { Layout.fillWidth: true; active: editor.category === 4 && editor.shown; visible: active
                        sourceComponent: SysMonStudioAppearancePanel { monitor: editor.monitor } }
                    Loader { Layout.fillWidth: true; active: editor.category === 5 && editor.shown; visible: active
                        sourceComponent: SysMonStudioColorsPanel { monitor: editor.monitor } }
                    Loader {
                        // The animation tools (and their preview) exist only while this section is open.
                        Layout.fillWidth: true; active: editor.category === 6 && editor.shown; visible: active
                        sourceComponent: SysMonStudioAnimationsPanel { monitor: editor.monitor }
                    }
                    SysMonStudioLayersPanel { Layout.fillWidth: true; visible: editor.category === 7; monitor: editor.monitor }
                    SysMonStudioProfilesPanel { Layout.fillWidth: true; visible: editor.category === 8; monitor: editor.monitor }
                    SysMonStudioPerformancePanel { Layout.fillWidth: true; visible: editor.category === 9 && editor.shown; monitor: editor.monitor }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                StudioIcon { name: "peek"; size: 14; color: card.ui.faint }
                Label { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: card.ui.faint; font.pixelSize: 11
                    text: "Vista previa en el escritorio: arrastra los indicadores, Mayús+clic para seleccionar varios. Los cambios se guardan automáticamente." }
            }
        }
    }
    NumberAnimation { id: tabFadeAnimation; target: tabFade; property: "value"; from: 0; to: 1; duration: S.normal; easing.type: Easing.OutCubic }
    QtObject { id: tabFade; property real value: 1 }
    Translate { id: tabSlide; x: (1 - tabFade.value) * 10 }
    onCategoryChanged: { tabFadeAnimation.restart(); if (shown) EditBus.categoryShown("monitor", categories[category].title, categories[category].group) }
    Shortcut { sequence: "Escape"; context: Qt.WindowShortcut; enabled: editor.shown; onActivated: editor.closeEditor() }
    Shortcut { sequences: [StandardKey.Undo]; context: Qt.WindowShortcut; enabled: editor.shown; onActivated: { editor.finish(); editor.monitor.undo() } }
    Shortcut { sequences: [StandardKey.Redo, "Ctrl+Shift+Z"]; context: Qt.WindowShortcut; enabled: editor.shown; onActivated: { editor.finish(); editor.monitor.redo() } }
    Shortcut { sequences: [StandardKey.Delete]; context: Qt.WindowShortcut; enabled: editor.shown && editor.monitor.selection.length > 0
        onActivated: { const ids = editor.monitor.selection; editor.monitor.editStudio(d => { d.elements = d.elements.filter(e => ids.indexOf(e.id) < 0) }, ""); editor.monitor.selection = [] } }
}
