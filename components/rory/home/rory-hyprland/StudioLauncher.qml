pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import "StudioStyle.js" as S

PanelWindow {
    id:launcher
    required property ShellScreen modelData
    required property var studio
    required property var associations
    property var taskbars:null
    // Requested by StudioController. The window stays mapped while the close
    // transition runs, but its input mask and keyboard focus are released at once.
    readonly property bool shown:studio.page!=="" && modelData===studio.targetScreen
    property string shownPage:"home"
    readonly property bool homePage:shownPage==="home"
    readonly property var sectionInfo:S.section(shownPage)
    readonly property string sectionTitle:sectionInfo.label
    screen:modelData
    anchors {top:true;bottom:true;left:true;right:true}
    visible:shown || card.reveal>0.01
    color:"transparent"
    WlrLayershell.namespace:"rory-studio-launcher"
    WlrLayershell.layer:WlrLayer.Overlay
    WlrLayershell.keyboardFocus:shown ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    mask:Region {item:launcher.shown ? card : null;Region {item:launcher.shown && card.Overlay.overlay && card.Overlay.overlay.visible ? card.Overlay.overlay : null}}

    function syncPage() {
        if(studio.page==="" || !shown)return
        if(studio.page===shownPage)return
        const wasVisible=card.reveal>0.01
        shownPage=studio.page
        if(wasVisible)pageSwap.restart()
        if(shownPage==="home")Qt.callLater(()=>homeView.play())
    }
    Connections {target:launcher.studio;function onPageChanged(){launcher.syncPage()}}
    onShownChanged:{
        if(!shown)return
        shownPage=studio.page
        scroll.contentItem.contentY=0
        if(shownPage==="home")Qt.callLater(()=>homeView.play())
    }

    StudioSurface {
        id:card
        theme:launcher.studio.roryBarTheme
        shown:launcher.shown
        peeking:header.peeking
        readonly property real dockWidth:Math.max(1,Math.min(launcher.width-24,Math.max(440,Math.min(540,launcher.width*.3))))
        readonly property real homeWidth:Math.max(1,Math.min(820,launcher.width-32))
        readonly property real homeHeight:Math.max(1,Math.min(launcher.height-48,header.implicitHeight+homeView.implicitHeight+32+12+8))
        width:launcher.homePage ? homeWidth : dockWidth
        // While RoryBar is edited live, the docked panel starts below it.
        readonly property real dockTop:launcher.studio.roryBarPreview && launcher.shownPage==="taskbars"
            ? Math.min(launcher.height*.3,10+launcher.studio.roryBarStyle.height+16) : 16
        height:launcher.homePage ? homeHeight : Math.max(1,launcher.height-dockTop-16)
        x:launcher.homePage ? (launcher.width-width)/2 : launcher.width-width-16
        y:launcher.homePage ? (launcher.height-height)/2 : dockTop
        readonly property bool animateGeometry:card.settled && launcher.shown
        Behavior on x {enabled:card.animateGeometry;NumberAnimation {duration:S.slow;easing.type:Easing.OutCubic}}
        Behavior on y {enabled:card.animateGeometry;NumberAnimation {duration:S.slow;easing.type:Easing.OutCubic}}
        Behavior on width {enabled:card.animateGeometry;NumberAnimation {duration:S.slow;easing.type:Easing.OutCubic}}
        Behavior on height {enabled:card.animateGeometry;NumberAnimation {duration:S.slow;easing.type:Easing.OutCubic}}

        ColumnLayout {
            id:body
            anchors.fill:parent;anchors.margins:16;spacing:12
            StudioHeader {
                id:header
                Layout.fillWidth:true
                title:launcher.homePage ? "Rory Desktop Studio" : launcher.sectionTitle
                section:launcher.homePage ? "" : launcher.sectionTitle
                symbol:launcher.homePage ? "sparkle" : launcher.sectionInfo.symbol
                showHome:!launcher.homePage
                onHomeRequested:launcher.studio.home(launcher.modelData)
                onCloseRequested:launcher.studio.close()
            }
            RowLayout {
                Layout.fillWidth:true
                visible:!launcher.homePage
                spacing:8
                StudioNavigation {Layout.fillWidth:true;studio:launcher.studio;targetScreen:launcher.modelData;destination:launcher.shownPage}
                StudioChip {
                    text:card.ui.name
                    showDot:true;dot:card.ui.accent
                    hint:"Tema activo de Studio y RoryBar · clic para cambiarlo en Barras"
                    interactive:true
                    onClicked:{launcher.studio.barsTarget="rory";S.remember("bars.category","general");launcher.studio.open("taskbars",launcher.modelData)}
                }
            }
            ScrollView {
                id:scroll
                Layout.fillWidth:true;Layout.fillHeight:true;contentWidth:availableWidth;clip:true
                ScrollBar.horizontal.policy:ScrollBar.AlwaysOff
                ColumnLayout {
                    id:pages
                    width:scroll.availableWidth;spacing:14
                    opacity:pageSwap.running ? pageSwap.fade : 1
                    transform:pageSlide
                    StudioHome {
                        id:homeView
                        Layout.fillWidth:true
                        visible:launcher.homePage
                        studio:launcher.studio
                        associations:launcher.associations
                        taskbars:launcher.taskbars
                        targetScreen:launcher.modelData
                    }
                    ColumnLayout {
                        Layout.fillWidth:true
                        visible:launcher.shownPage==="wallpapers"
                        spacing:12
                        SectionIntro {text:"Toca una imagen para usarla como fondo. El cambio se aplica al momento y se conserva al reiniciar."}
                        StudioWallpaperWorkspace {
                            Layout.fillWidth:true
                            settings:launcher.studio.wallpaperSettings
                            manager:launcher.associations
                            showAssociations:false
                        }
                    }
                    ColumnLayout {
                        Layout.fillWidth:true
                        visible:launcher.shownPage==="associations" || launcher.studio.page==="associations"
                        spacing:12
                        SectionIntro {text:"Cada fondo puede llevar su propio reloj y su propio visualizador. Al cambiar de fondo, Studio aplica lo que vincules aquí."}
                        StudioAssociationsPanel {
                            Layout.fillWidth:true
                            manager:launcher.associations
                        }
                    }
                    Loader {
                        Layout.fillWidth:true
                        active:launcher.taskbars!==null && launcher.shownPage==="taskbars"
                        visible:active
                        sourceComponent:BarsEditor {store:launcher.taskbars;studio:launcher.studio;associations:launcher.associations}
                        onActiveChanged:if(!active && launcher.taskbars)launcher.taskbars.dragging=false
                    }
                    Loader {
                        Layout.fillWidth:true
                        active:launcher.shownPage==="phone"
                        visible:active
                        sourceComponent:PhoneEditor {studio:launcher.studio}
                    }
                    Loader {
                        Layout.fillWidth:true
                        active:launcher.shownPage==="decorations"
                        visible:active
                        sourceComponent:DecorationsEditor {studio:launcher.studio}
                    }
                    Loader {
                        Layout.fillWidth:true
                        active:launcher.shownPage==="performance"
                        visible:active
                        sourceComponent:PerformanceEditor {studio:launcher.studio}
                    }
                    Loader {
                        Layout.fillWidth:true;active:launcher.shownPage==="settings";visible:active
                        sourceComponent:ColumnLayout {
                            spacing:12
                            SectionIntro {text:"Ajustes generales de Studio. Los cambios se guardan solos."}
                            StudioNotice {
                                Layout.fillWidth:true
                                objectName:"settingsBarsMoved"
                                symbol:"topbar"
                                title:"Los temas, la decoración Sakura y el centro de control están en «Barras»"
                                text:"Allí se personalizan juntas la barra principal y la barra modular."
                                StudioButton {text:"Abrir Barras";symbol:"chevron-right";kind:"primary";onClicked:{launcher.studio.barsTarget="rory";launcher.studio.open("taskbars",launcher.modelData)}}
                            }
                            RoryNotificationSettings {
                                Layout.fillWidth:true;studio:launcher.studio
                                title:"Notificaciones";symbol:"bell"
                                summary:"Recepción, no molestar, tamaño y animación del panel"
                                showBarIcon:false
                            }
                            StudioSection {
                                objectName:"settingsShortcut"
                                title:"Atajo de teclado"
                                symbol:"keyboard"
                                summary:"Combinación que abre Studio · ahora " + launcher.studio.shortcutLabel
                                expanded:false
                                StudioToggle {text:"Usar el atajo existente de Studio para el lanzador";checked:launcher.studio.centralShortcut;onToggled:launcher.studio.centralShortcut=checked}
                                Label {Layout.fillWidth:true;text:"Actívalo después de probar el menú. Reutiliza el enlace que llama a toggleAudioEditor. Puedes comprobar y cambiar su combinación abajo. Los IPC originales siguen disponibles.";color:card.ui.muted;font.pixelSize:12;wrapMode:Text.WordWrap}
                                StudioShortcutPanel {Layout.fillWidth:true;studio:launcher.studio}
                            }
                        }
                    }
                }
            }
        }
    }

    // Short fade and slide of the content when moving between sections.
    SequentialAnimation {
        id:pageSwap
        property real fade:1
        NumberAnimation {target:pageSwap;property:"fade";from:0;to:1;duration:S.normal;easing.type:Easing.OutCubic}
    }

    Translate {id:pageSlide;x:pageSwap.running ? (1-pageSwap.fade)*14 : 0}

    component SectionIntro: Label {
        Layout.fillWidth:true
        wrapMode:Text.WordWrap
        color:card.ui.muted
        font.pixelSize:S.type.body
    }

    Shortcut {sequence:"Escape";context:Qt.WindowShortcut;enabled:launcher.shown;onActivated:launcher.studio.close()}
}
