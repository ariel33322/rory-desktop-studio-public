pragma ComponentBehavior: Bound
import QtQuick
import "edit"
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import "StudioStyle.js" as S

PanelWindow {
    id: editor
    required property ShellScreen modelData
    required property ClockSettings settings
    required property ClockProfileManager profileManager
    property var studio: null
    property var associations: null
    property int category: 0
    property real panelWidth: 520
    property real panelHeight: 850
    // Rory Clock Studio sections.
    readonly property var categories: [
        {title:"Elementos", symbol:"list", group:"content"},
        {title:"Transformación", symbol:"pointer", group:"transform"},
        {title:"Apariencia", symbol:"fill", group:"appearance"},
        {title:"Colores", symbol:"palette", group:"appearance"},
        {title:"Animaciones", symbol:"motion", group:"animations"},
        {title:"Capas", symbol:"layers", group:"layers"},
        {title:"Perfiles", symbol:"save", group:"profiles"}
    ]
    // Categorías compartidas: al llegar desde otro editor se abre la del mismo grupo.
    function showCategory(title) { const i = categories.findIndex(c => c.title === title); if (i >= 0) category = i }
    onShownChanged: if (shown) EditBus.registerCategories("clock", categories.map(c => ({id: c.title, group: c.group})), showCategory)
        else EditBus.unregisterCategories("clock", showCategory)
    // Requested state. The window stays mapped during the close transition,
    // but the input mask and keyboard focus are released immediately.
    readonly property bool shown: settings.editorOpen && settings.editorScreen === modelData
    screen: modelData
    anchors { top: true; bottom: true; left: true; right: true }
    visible: shown || card.reveal > 0.01
    color: "transparent"
    WlrLayershell.namespace: "rory-clock-editor"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: shown ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    mask: Region {
        // Geometría explícita: la región sigue a la ventana al moverla o redimensionarla.
        x: editor.shown ? card.x : 0; y: editor.shown ? card.y : 0
        width: editor.shown ? card.width : 0; height: editor.shown ? card.height : 0
        Region { item: editor.shown && card.Overlay.overlay && card.Overlay.overlay.visible ? card.Overlay.overlay : null }
    }
    function finish() { card.forceActiveFocus(); profileManager.controller.finishPendingInputs() }
    function closeEditor() { finish(); settings.studioPreview=null; settings.editorOpen=false }
    function adjustWithPointer() { editor.settings.pointerEditMode=true; editor.closeEditor() }
    StudioSurface {
        id: card
        theme: editor.studio ? editor.studio.roryBarTheme : "crimson"
        probeName: "studio-clock"
        shown: editor.shown
        peeking: header.peeking
        // Posición y tamaño comunes a todos los editores de Studio (StudioFrameControl).
        x: frame.rect.x; y: frame.rect.y
        width: frame.rect.w; height: frame.rect.h
        StudioFrameControl {
            id: frame
            card: card; area: editor.contentItem
        }
        ColumnLayout {
            anchors.fill: parent; anchors.margins: 12; spacing: 10
            StudioHeader {
                id: header
                Layout.fillWidth: true
                title: "Reloj"
                section: editor.categories[editor.category].title
                symbol: "clock"
                showHome: editor.studio !== null
                dragTarget: card
                dragMinimumX: 0; dragMaximumX: Math.max(0, editor.width-card.width)
                dragMinimumY: 0; dragMaximumY: Math.max(0, editor.height-card.height)
                onHomeRequested: { editor.finish(); editor.studio.home(editor.modelData) }
                onCloseRequested: editor.closeEditor()
                onDragFinished: frame.commit()
            }
            StudioNavigation {Layout.fillWidth:true;studio:editor.studio;targetScreen:editor.modelData;destination:"clock"}
            StudioProfileBar {Layout.fillWidth:true;manager:editor.profileManager}
            // Barra de herramientas común (deshacer/rehacer, seleccionar, mover, guías,
            // cuadrícula, ajuste, alinear, edición sobre el escritorio) e información de la selección.
            StudioEditToolbar {
                Layout.fillWidth:true
                component:"clock"
                undoEnabled:editor.settings.undoStack.length>0
                redoEnabled:editor.settings.redoStack.length>0
                selectionText:"Selección: "+(editor.settings.primaryElement ? editor.settings.primaryElement.name+(editor.settings.selection.length>1 ? " +"+(editor.settings.selection.length-1) : "") : "reloj completo")
                onFinishRequested: editor.finish()
                onUndoRequested: editor.settings.undoStudio()
                onRedoRequested: editor.settings.redoStudio()
            }
            StudioTabs {
                objectName: "clockCategories"
                Layout.fillWidth: true
                model: editor.categories
                currentIndex: editor.category
                compactName: "clockCategorySelector"
                compactWidth: 600
                onActivated: index => { editor.finish(); editor.category=index }
            }
            ScrollView {
                id: scroll
                Layout.fillWidth:true;Layout.fillHeight:true;clip:true;contentWidth:availableWidth
                ScrollBar.horizontal.policy:ScrollBar.AlwaysOff
                ColumnLayout {
                    id: pages
                    width:scroll.availableWidth;spacing:12
                    opacity: tabFade.value
                    transform: tabSlide
                    Label {Layout.fillWidth:true;visible:text!=="";text:editor.profileManager.error;color:card.ui.danger;wrapMode:Text.WordWrap}
                    StudioNotice {
                        visible:!!editor.profileManager.pendingChange
                        title:"Cambios de perfil sin guardar"
                        text:"Guardar, descartar o conservar los cambios antes de cargar otro perfil."
                        StudioButton {text:"Guardar y cambiar";kind:"primary";onClicked:editor.profileManager.resolvePending("save")}
                        StudioButton {text:"Descartar y cambiar";onClicked:editor.profileManager.resolvePending("discard")}
                        StudioButton {text:"Cancelar";kind:"ghost";onClicked:editor.profileManager.resolvePending("cancel")}
                    }
                    StudioNotice {
                        visible:editor.profileManager.pendingDelete!==""
                        symbol:"trash"
                        title:"Eliminar perfil"
                        text:"¿Eliminar «"+editor.profileManager.profileName(editor.profileManager.pendingDelete)+"»? La configuración actual del escritorio se conserva aunque se elimine el perfil."
                        StudioButton {text:"Eliminar";kind:"danger";onClicked:editor.profileManager.confirmDelete(true)}
                        StudioButton {text:"Cancelar";kind:"ghost";onClicked:editor.profileManager.confirmDelete(false)}
                    }
                    StudioNotice {
                        visible:editor.profileManager.pendingSave!==""
                        symbol:"save"
                        title:"Reemplazar perfil"
                        text:"¿Reemplazar «"+editor.profileManager.profileName(editor.profileManager.pendingSave)+"»?"
                        StudioButton {text:"Reemplazar";kind:"primary";onClicked:editor.profileManager.confirmSave(true)}
                        StudioButton {text:"Cancelar";kind:"ghost";onClicked:editor.profileManager.confirmSave(false)}
                    }

                    ClockStudioElementsPanel {
                        id: elementsPanel
                        Layout.fillWidth:true;visible:editor.category===0
                        settings:editor.settings;manager:editor.profileManager
                        onPointerRequested:editor.adjustWithPointer()
                    }
                    ClockStudioTransformPanel {
                        Layout.fillWidth:true;visible:editor.category===1
                        settings:editor.settings;manager:editor.profileManager;associations:editor.associations
                    }
                    ClockStudioAppearancePanel {Layout.fillWidth:true;visible:editor.category===2;settings:editor.settings;manager:editor.profileManager}
                    ClockStudioColorsPanel {Layout.fillWidth:true;visible:editor.category===3;settings:editor.settings;manager:editor.profileManager}
                    Loader {
                        // The animation tools (and their preview) exist only while this section is open.
                        Layout.fillWidth:true;active:editor.category===4 && editor.shown;visible:active
                        sourceComponent:ClockStudioAnimationsPanel {settings:editor.settings;manager:editor.profileManager}
                    }
                    ClockStudioLayersPanel {Layout.fillWidth:true;visible:editor.category===5;settings:editor.settings;manager:editor.profileManager}
                    ClockStudioProfilesPanel {
                        Layout.fillWidth:true;visible:editor.category===6
                        settings:editor.settings;manager:editor.profileManager;associations:editor.associations;studio:editor.studio
                    }
                }
            }
            Rectangle {
                objectName: "studioElementRemoved"
                Layout.fillWidth: true
                visible: editor.category === 0 && elementsPanel.showRemovedNotice
                implicitHeight: removedRow.implicitHeight + 12
                radius: card.ui.radius
                color: card.ui.raised
                border.width: 1
                border.color: card.ui.border
                RowLayout {
                    id: removedRow
                    anchors.fill: parent
                    anchors.leftMargin: 10; anchors.rightMargin: 6; anchors.topMargin: 6; anchors.bottomMargin: 6
                    spacing: 8
                    Label {
                        Layout.fillWidth: true; Layout.minimumWidth: 0
                        elide: Text.ElideRight
                        color: card.ui.label
                        text: "Se eliminó «" + elementsPanel.removedName + "»."
                    }
                    StudioButton {
                        objectName: "studioElementRestore"
                        text: "Deshacer"; symbol: "undo"
                        onClicked: editor.settings.undoStudio()
                    }
                }
            }
            RowLayout {
                Layout.fillWidth:true
                spacing:6
                StudioIcon {name:"peek";size:14;color:card.ui.faint}
                Label {Layout.fillWidth:true;wrapMode:Text.WordWrap;text:"Vista previa en el escritorio · ajustes actuales guardados automáticamente. Usa ⋯ → Guardar para actualizar el perfil.";color:card.ui.faint;font.pixelSize:11}
            }
        }
    }
    // Short fade when switching tabs.
    NumberAnimation {id:tabFadeAnimation;target:tabFade;property:"value";from:0;to:1;duration:S.normal;easing.type:Easing.OutCubic}
    QtObject {id:tabFade;property real value:1}
    Translate {id:tabSlide;x:(1-tabFade.value)*10}
    onCategoryChanged: { tabFadeAnimation.restart(); if (shown) EditBus.categoryShown("clock", categories[category].title, categories[category].group) }
    Shortcut {sequence:"Escape";context:Qt.WindowShortcut;enabled:editor.shown;onActivated:editor.closeEditor()}
    Shortcut {sequences:[StandardKey.Undo];context:Qt.WindowShortcut;enabled:editor.shown;onActivated:{editor.finish();editor.settings.undoStudio()}}
    Shortcut {sequences:[StandardKey.Redo,"Ctrl+Shift+Z"];context:Qt.WindowShortcut;enabled:editor.shown;onActivated:{editor.finish();editor.settings.redoStudio()}}
}
