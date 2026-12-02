pragma ComponentBehavior: Bound
import QtQuick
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
    readonly property var categories: [
        {title:"Geometría", symbol:"pointer"},
        {title:"Tipografía y color", symbol:"palette"},
        {title:"Contenido", symbol:"clock"},
        {title:"Fondo", symbol:"image"},
        {title:"Elementos", symbol:"layers"}
    ]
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
        item: editor.shown ? card : null
        Region { item: editor.shown && card.Overlay.overlay && card.Overlay.overlay.visible ? card.Overlay.overlay : null }
    }
    function finish() { card.forceActiveFocus(); profileManager.controller.finishPendingInputs() }
    function closeEditor() { finish(); settings.editorOpen=false }
    function adjustWithPointer() { editor.settings.pointerEditMode=true; editor.closeEditor() }
    StudioSurface {
        id: card
        theme: editor.studio ? editor.studio.roryBarTheme : "crimson"
        probeName: "studio-clock"
        shown: editor.shown
        peeking: header.peeking
        x: Math.max(12, editor.width-width-24); y: 24
        width: Math.max(1, Math.min(editor.panelWidth, editor.width-24))
        height: Math.max(1, Math.min(editor.panelHeight, editor.height-48))
        MouseArea {
            anchors.right:parent.right; anchors.bottom:parent.bottom
            width:20; height:20; z:3; cursorShape:Qt.SizeFDiagCursor
            property point start
            property real startWidth:0
            property real startHeight:0
            onPressed:event=>{start=mapToItem(null,event.x,event.y);startWidth=card.width;startHeight=card.height}
            onPositionChanged:event=>{
                if(!pressed)return
                const point=mapToItem(null,event.x,event.y)
                editor.panelWidth=Math.max(340,Math.min(editor.width-card.x,startWidth+point.x-start.x))
                editor.panelHeight=Math.max(300,Math.min(editor.height-card.y,startHeight+point.y-start.y))
            }
            StudioIcon {anchors.right:parent.right;anchors.bottom:parent.bottom;anchors.margins:2;name:"resize";size:16;color:card.ui.faint}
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
            }
            StudioNavigation {Layout.fillWidth:true;studio:editor.studio;targetScreen:editor.modelData;destination:"clock"}
            StudioProfileBar {Layout.fillWidth:true;manager:editor.profileManager}
            StudioTabs {
                objectName: "clockCategories"
                Layout.fillWidth: true
                model: editor.categories
                currentIndex: editor.category
                compactName: "clockCategorySelector"
                compactWidth: 380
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

                    // Geometría
                    ColumnLayout {
                        Layout.fillWidth:true;spacing:10
                        visible:editor.category===0
                        StudioCaption {text:"Esencial"}
                        StudioToggle {
                            objectName:"clockVisibility"
                            visible:editor.associations!==null
                            text:"Reloj visible en este fondo"
                            checked:editor.associations?.clockVisible ?? false
                            onToggled:editor.associations.setClockVisibility(checked)
                        }
                        StudioButton {
                            Layout.fillWidth:true;text:"Ajustar con puntero";symbol:"pointer";kind:"primary"
                            onClicked:editor.adjustWithPointer()
                        }
                        Label {Layout.fillWidth:true;text:"Arrastra un elemento para moverlo en modo libre. Arrastra el espacio vacío para mover el conjunto. Usa la esquina para redimensionar, Mayús para escalar y clic derecho para volver.";color:card.ui.muted;font.pixelSize:12;wrapMode:Text.WordWrap}
                        VisualizerSlider {Layout.fillWidth:true;controller:editor.profileManager.controller;label:"Opacidad";from:0;to:1;explanation:"";step:0.01;decimals:2;value:editor.settings.widgetOpacity;onValueEdited:v=>{editor.settings.widgetOpacity=v}}
                        StudioCaption {text:"Opciones avanzadas"}
                        StudioSection {
                            objectName:"clockExactGeometry"
                            title:"Posición y tamaño exactos"
                            summary:"Posición en %, anchura, altura y rotación"
                            symbol:"sliders"
                            advanced:true
                            expanded:false
                            VisualizerSlider {Layout.fillWidth:true;controller:editor.profileManager.controller;label:"Posición horizontal (%)";from:0;to:100;explanation:"";step:0.1;decimals:1;value:editor.settings.leftPercent*100;onValueEdited:v=>{editor.settings.leftPercent=v/100}}
                            VisualizerSlider {Layout.fillWidth:true;controller:editor.profileManager.controller;label:"Posición vertical (%)";from:0;to:100;explanation:"";step:0.1;decimals:1;value:editor.settings.topPercent*100;onValueEdited:v=>{editor.settings.topPercent=v/100}}
                            VisualizerSlider {Layout.fillWidth:true;controller:editor.profileManager.controller;label:"Anchura (px)";from:40;to:4096;explanation:"";step:1;decimals:0;value:editor.settings.widgetWidth;onValueEdited:v=>{editor.settings.customWidth=v}}
                            VisualizerSlider {Layout.fillWidth:true;controller:editor.profileManager.controller;label:"Altura (px)";from:40;to:4096;explanation:"";step:1;decimals:0;value:editor.settings.widgetHeight;onValueEdited:v=>{editor.settings.customHeight=v}}
                            VisualizerSlider {Layout.fillWidth:true;controller:editor.profileManager.controller;label:"Rotación (°)";from:-180;to:180;explanation:"";step:1;decimals:0;value:editor.settings.clockRotation;onValueEdited:v=>{editor.settings.clockRotation=v}}
                        }
                        StudioSection {
                            objectName:"clockAlignment"
                            title:"Alineación del texto"
                            summary:"Horizontal y vertical dentro del marco del reloj"
                            symbol:"sliders"
                            advanced:true
                            expanded:false
                            Label {text:"Alineación horizontal";color:card.ui.label}
                            StudioCombo {Layout.fillWidth:true;model:["Izquierda","Centro","Derecha"];currentIndex:editor.settings.horizontalAlignment;onActivated:index=>editor.settings.horizontalAlignment=index}
                            Label {text:"Alineación vertical";color:card.ui.label}
                            StudioCombo {Layout.fillWidth:true;model:["Arriba","Centro","Abajo"];currentIndex:editor.settings.verticalAlignment;onActivated:index=>editor.settings.verticalAlignment=index}
                        }
                    }

                    // Tipografía y color
                    ColumnLayout {
                        Layout.fillWidth:true;spacing:10
                        visible:editor.category===1
                        StudioCaption {text:"Esencial"}
                        VisualizerSlider {Layout.fillWidth:true;controller:editor.profileManager.controller;label:"Tamaño de la hora (px)";from:8;to:300;explanation:"";step:1;decimals:0;value:editor.settings.timeSize;onValueEdited:v=>{editor.settings.timeSize=v}}
                        Label {text:"Color del texto · HEX / RGB";color:card.ui.label}
                        StudioColorEditor {Layout.fillWidth:true;controller:editor.profileManager.controller;value:editor.settings.textColor;contextKey:editor.profileManager.activeId+"/textColor";onColorEdited:c=>editor.settings.textColor=c}
                        Label {text:"Familia de fuente";color:card.ui.label}
                        StudioField {Layout.fillWidth:true;text:editor.settings.fontFamily;onTextEdited:editor.settings.fontFamily=text}
                        Label {text:"Grosor de la letra";color:card.ui.label}
                        StudioCombo {Layout.fillWidth:true;model:["Fina","Ligera","Normal","Media","Seminegrita","Negrita","Negra"];property var weights:[100,300,400,500,600,700,900];currentIndex:weights.indexOf(editor.settings.fontWeight);onActivated:index=>editor.settings.fontWeight=weights[index]}
                        StudioCaption {text:"Opciones avanzadas"}
                        StudioSection {
                            objectName:"clockOutline"
                            title:"Contorno del texto"
                            summary:editor.settings.outlineEnabled ? "Activado · color, grosor y opacidad" : "Desactivado"
                            symbol:"shape"
                            advanced:true
                            expanded:false
                            StudioToggle {text:"Contorno del texto";checked:editor.settings.outlineEnabled;onToggled:editor.settings.outlineEnabled=checked}
                            ColumnLayout {
                                Layout.fillWidth:true
                                visible:editor.settings.outlineEnabled
                                Label {text:"Color del contorno · HEX / RGB";color:card.ui.label}
                                StudioColorEditor {
                                    Layout.fillWidth:true
                                    controller:editor.profileManager.controller
                                    value:editor.settings.outlineColor || "#ffffff"
                                    contextKey:editor.profileManager.activeId+"/outlineColor"
                                    onColorEdited:c=>editor.settings.outlineColor=c
                                }
                                StudioButton {
                                    text:"Usar colores originales del contorno"
                                    visible:editor.settings.outlineColor!==""
                                    onClicked:editor.settings.outlineColor=""
                                }
                                Label {visible:editor.settings.outlineColor==="";text:"Colores originales por elemento";color:card.ui.muted}
                                VisualizerSlider {Layout.fillWidth:true;controller:editor.profileManager.controller;label:"Grosor del contorno";explanation:"";from:0.5;to:8;step:0.1;decimals:1;suffix:" px";value:editor.settings.outlineWidth;onValueEdited:v=>editor.settings.outlineWidth=v}
                                VisualizerSlider {Layout.fillWidth:true;controller:editor.profileManager.controller;label:"Opacidad del contorno";explanation:"";from:0;to:100;step:1;suffix:" %";value:editor.settings.outlineOpacity*100;onValueEdited:v=>editor.settings.outlineOpacity=v/100}
                            }
                        }
                        StudioSection {
                            objectName:"clockAccent"
                            title:"Color de acento"
                            summary:"Color secundario de los detalles del reloj"
                            symbol:"palette"
                            advanced:true
                            expanded:false
                            Label {text:"Acento · HEX / RGB";color:card.ui.label}
                            StudioColorEditor {Layout.fillWidth:true;controller:editor.profileManager.controller;value:editor.settings.accent;contextKey:editor.profileManager.activeId+"/accent";onColorEdited:c=>editor.settings.accent=c}
                        }
                    }

                    // Contenido
                    ColumnLayout {
                        Layout.fillWidth:true;spacing:10
                        visible:editor.category===2
                        StudioCaption {text:"Esencial"}
                        StudioToggle {text:"Formato de 24 horas";checked:editor.settings.use24Hour;onToggled:editor.settings.use24Hour=checked}
                        StudioToggle {text:"Mostrar segundos";checked:editor.settings.showSeconds;onToggled:editor.settings.showSeconds=checked}
                        StudioToggle {text:"Mostrar fecha";checked:editor.settings.showDate;onToggled:editor.settings.showDate=checked}
                        Label {text:"Textos opcionales";color:card.ui.label}
                        StudioField {Layout.fillWidth:true;placeholderText:"Título";text:editor.settings.title;onTextEdited:editor.settings.title=text}
                        StudioField {Layout.fillWidth:true;placeholderText:"Firma";text:editor.settings.signature;onTextEdited:editor.settings.signature=text}
                        StudioCaption {text:"Opciones avanzadas"}
                        StudioSection {
                            objectName:"clockSpacing"
                            title:"Separación"
                            summary:"Espacio entre la hora, la fecha y los textos"
                            symbol:"sliders"
                            advanced:true
                            expanded:false
                            VisualizerSlider {Layout.fillWidth:true;controller:editor.profileManager.controller;label:"Separación entre elementos (px)";from:0;to:100;explanation:"";step:1;decimals:0;value:editor.settings.elementSpacing;onValueEdited:v=>{editor.settings.elementSpacing=v}}
                        }
                    }

                    // Fondo
                    ColumnLayout {
                        Layout.fillWidth:true;spacing:10
                        visible:editor.category===3
                        Label {Layout.fillWidth:true;wrapMode:Text.WordWrap;color:card.ui.muted;font.pixelSize:12;text:"Un fondo propio detrás del reloj: un color sólido o una imagen. No cambia la hora ni la fecha."}
                        ClockBackgroundPanel {Layout.fillWidth:true;settings:editor.settings;manager:editor.profileManager}
                    }

                    // Elementos
                    ColumnLayout {
                        id: elementsPanel
                        Layout.fillWidth:true;spacing:10
                        visible: editor.category === 4
                        readonly property int selected: editor.settings.selectedElement
                        readonly property var element: editor.settings.elementsLayout?.[selected]
                        StudioCaption {text:"Esencial"}
                        Label {
                            Layout.fillWidth:true;wrapMode:Text.WordWrap;color:card.ui.muted;font.pixelSize:12
                            text:elementsPanel.element ? "Cada parte del reloj (hora, fecha, textos) se mueve y se colorea por separado." : "La distribución libre separa la hora, la fecha y los textos para moverlos y colorearlos uno a uno."
                        }
                        StudioButton {
                            Layout.fillWidth: true
                            visible: !elementsPanel.element
                            text: "Activar distribución libre"
                            symbol: "layers"
                            kind: "primary"
                            onClicked: editor.settings.enableFreeLayout()
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            visible: !!elementsPanel.element
                            spacing: 10
                            Label {text:"Elemento";color:card.ui.label}
                            StudioCombo {
                                Layout.fillWidth: true
                                model: editor.settings.elementNames
                                currentIndex: elementsPanel.selected
                                onActivated: index => { editor.finish(); editor.settings.selectedElement = index }
                            }
                            StudioButton {
                                Layout.fillWidth: true
                                text: "Ajustar con puntero"
                                symbol: "pointer"
                                kind: "primary"
                                onClicked: editor.adjustWithPointer()
                            }
                            StudioCaption {text:"Opciones avanzadas"}
                            StudioSection {
                                objectName:"clockElementText"
                                title:"Letra y posición del elemento"
                                summary:"Fuente, X, Y, tamaño y grosor del contorno"
                                symbol:"sliders"
                                advanced:true
                                expanded:false
                                StudioCombo {
                                    Layout.fillWidth: true
                                    model: Qt.fontFamilies()
                                    currentIndex: model.indexOf(elementsPanel.element?.family ?? "")
                                    onActivated: index => editor.settings.editElement(elementsPanel.selected, {family:model[index]})
                                }
                                Repeater {
                                    model: [{key:"x",label:"X",min:-4096,max:4096},
                                        {key:"y",label:"Y",min:-4096,max:4096},
                                        {key:"size",label:"Tamaño de fuente",min:8,max:300},
                                        {key:"stroke",label:"Grosor del contorno",min:0,max:8}]
                                    delegate: VisualizerSlider {
                                        required property var modelData
                                        Layout.fillWidth: true
                                        controller: editor.profileManager.controller
                                        label: modelData.label
                                        explanation: ""
                                        from: modelData.min
                                        to: modelData.max
                                        decimals: modelData.key === "stroke" ? 1 : 0
                                        step: modelData.key === "stroke" ? 0.1 : 1
                                        suffix: " px"
                                        value: elementsPanel.element?.[modelData.key] ?? from
                                        onValueEdited: v => editor.settings.editElement(elementsPanel.selected, {[modelData.key]:v})
                                    }
                                }
                            }
                            StudioSection {
                                objectName:"clockElementColors"
                                title:"Colores del elemento"
                                summary:"Relleno y contorno de este elemento"
                                symbol:"palette"
                                advanced:true
                                expanded:false
                                Label { text: "Relleno"; color: card.ui.label }
                                StudioColorEditor {
                                    Layout.fillWidth: true
                                    controller: editor.profileManager.controller
                                    value: elementsPanel.element?.fill ?? "#ffffff"
                                    contextKey: editor.profileManager.activeId + "/fill/" + elementsPanel.selected
                                    onColorEdited: v => editor.settings.editElement(elementsPanel.selected, {fill:v})
                                }
                                Label { text: "Contorno"; color: card.ui.label }
                                StudioColorEditor {
                                    Layout.fillWidth: true
                                    controller: editor.profileManager.controller
                                    value: elementsPanel.element?.outline ?? "#ffffff"
                                    contextKey: editor.profileManager.activeId + "/outline/" + elementsPanel.selected
                                    onColorEdited: v => editor.settings.editElement(elementsPanel.selected, {outline:v})
                                }
                            }
                        }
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
    onCategoryChanged: tabFadeAnimation.restart()
    Shortcut {sequence:"Escape";context:Qt.WindowShortcut;enabled:editor.shown;onActivated:editor.closeEditor()}
}
