pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import "WallpaperIdentity.js" as Wallpaper
import "StudioStyle.js" as S

ColumnLayout {
    id:panel
    required property var manager
    property string editingUrl:""
    property string clockId:""
    property string audioId:""
    property string message:""
    readonly property var ui:S.of(palette)
    spacing:10
    function profileName(list,id) {
        if(!id)return "Sin perfil vinculado"
        const found=list.find(p=>p.id===id)
        return found ? found.name : "Perfil eliminado"
    }
    readonly property var clockProfiles:manager.clockManager.orderedProfiles
    readonly property var audioProfiles:manager.audioManager.orderedProfiles
    function edit(url) {
        if(!manager.ready)return
        try {
            editingUrl=Wallpaper.normalize(url)
            const rule=manager.associationRule(editingUrl)
            clockId=rule.clockProfile;audioId=rule.audioProfile
            message=""
        }catch(e){message=String(e.message || e)}
    }
    function save() {
        const saved=manager.saveAssociation(editingUrl,rule())
        if(saved)message="Asociación guardada"
        return saved
    }
    function rule() {return {clockProfile:clockId,audioProfile:audioId}}
    FileDialog {id:picker;title:"Fondo para asociar";nameFilters:["Imágenes (*.png *.jpg *.jpeg *.webp *.bmp *.avif *.gif *.svg)"];onAccepted:panel.edit(selectedFile)}
    Label {visible:panel.ui.legacy;text:"Perfiles vinculados al fondo";font.pixelSize:18;font.bold:true;color:"#eadce5";wrapMode:Text.WordWrap;Layout.fillWidth:true}
    // Visual summary: this wallpaper brings this clock and this visualizer.
    Rectangle {
        objectName:"associationMap"
        visible:!panel.ui.legacy
        Layout.fillWidth:true
        implicitHeight:mapRow.implicitHeight+24
        radius:14
        color:S.alpha(panel.ui.surface,.85)
        border.color:panel.ui.borderStrong
        RowLayout {
            id:mapRow
            x:12;y:12;width:parent.width-24
            spacing:12
            Rectangle {
                Layout.preferredWidth:Math.min(150,mapRow.width*.36)
                Layout.preferredHeight:Layout.preferredWidth*9/16
                Layout.alignment:Qt.AlignVCenter
                radius:10;clip:true
                color:panel.ui.field;border.color:panel.ui.accent
                Image {
                    anchors.fill:parent;anchors.margins:2
                    source:panel.editingUrl ? Wallpaper.normalize(panel.editingUrl,true) : ""
                    sourceSize.width:300
                    fillMode:Image.PreserveAspectCrop;asynchronous:true
                }
                StudioIcon {anchors.centerIn:parent;visible:!panel.editingUrl;name:"image";size:26;color:panel.ui.faint}
            }
            ColumnLayout {
                Layout.fillWidth:true;Layout.minimumWidth:0
                spacing:6
                Text {Layout.fillWidth:true;text:panel.editingUrl ? Wallpaper.label(panel.editingUrl).split("/").pop() : "Elige un fondo";color:panel.ui.strong;font.pixelSize:14;font.weight:Font.DemiBold;elide:Text.ElideMiddle}
                Text {Layout.fillWidth:true;text:"Al mostrarse este fondo aparecen:";color:panel.ui.faint;font.pixelSize:11}
                Repeater {
                    model:[{symbol:"clock",label:"Reloj",value:panel.profileName(panel.clockProfiles,panel.clockId),linked:panel.clockId!==""},
                           {symbol:"wave",label:"Visualizador",value:panel.profileName(panel.audioProfiles,panel.audioId),linked:panel.audioId!==""}]
                    delegate:RowLayout {
                        id:linkRow
                        required property var modelData
                        Layout.fillWidth:true;spacing:7
                        StudioIcon {name:"link";size:13;color:linkRow.modelData.linked ? panel.ui.accent : panel.ui.faint}
                        StudioIcon {name:linkRow.modelData.symbol;size:15;color:linkRow.modelData.linked ? panel.ui.text : panel.ui.faint}
                        Text {text:linkRow.modelData.label+":";color:panel.ui.muted;font.pixelSize:12}
                        Text {Layout.fillWidth:true;text:linkRow.modelData.value;color:linkRow.modelData.linked ? panel.ui.strong : panel.ui.faint;font.pixelSize:12;font.weight:linkRow.modelData.linked ? Font.Medium : Font.Normal;elide:Text.ElideRight}
                    }
                }
            }
        }
    }
    StudioCaption {text:"Fondo que quieres vincular"}
    Flow {Layout.fillWidth:true;spacing:6
        StudioButton {text:"Fondo activo";symbol:"image";enabled:panel.manager.ready;onClicked:panel.edit(panel.manager.wallpaperSettings.activeWallpaper)}
        StudioButton {text:"Elegir imagen para vincular…";symbol:"folder";onClicked:picker.open()}
    }
    StudioCombo {
        Layout.fillWidth:true
        property var urls:panel.manager.allKeys()
        model:urls.map(url=>Wallpaper.label(url))
        currentIndex:urls.indexOf(panel.editingUrl)
        onActivated:index=>panel.edit(urls[index])
    }
    Label {Layout.fillWidth:true;text:panel.ui.legacy ? (panel.editingUrl || "Selecciona el fondo que deseas asociar.") : (panel.editingUrl ? Wallpaper.label(panel.editingUrl) : "Selecciona el fondo que deseas asociar.");textFormat:Text.PlainText;color:panel.ui.legacy ? "#bea8b3" : panel.ui.faint;font.pixelSize:panel.ui.legacy ? 13 : 11;wrapMode:Text.WrapAnywhere}
    StudioCaption {text:"Qué aparece con este fondo"}
    Label {text:"Perfil del reloj";color:panel.ui.legacy ? "#ded5da" : panel.ui.label}
    StudioCombo {objectName:"associationClockProfile";Layout.fillWidth:true;model:["Sin perfil vinculado"].concat(panel.clockProfiles.map(p=>p.name));currentIndex:panel.clockId ? panel.clockProfiles.findIndex(p=>p.id===panel.clockId)+1 : 0;onActivated:index=>panel.clockId=index>0 ? panel.clockProfiles[index-1].id : ""}
    Label {text:"Perfil del visualizador";color:panel.ui.legacy ? "#ded5da" : panel.ui.label}
    StudioCombo {objectName:"associationAudioProfile";Layout.fillWidth:true;model:["Sin perfil vinculado"].concat(panel.audioProfiles.map(p=>p.name));currentIndex:panel.audioId ? panel.audioProfiles.findIndex(p=>p.id===panel.audioId)+1 : 0;onActivated:index=>panel.audioId=index>0 ? panel.audioProfiles[index-1].id : ""}
    Label {Layout.fillWidth:true;visible:(panel.clockId!=="" && panel.clockProfiles.every(p=>p.id!==panel.clockId)) || (panel.audioId!=="" && panel.audioProfiles.every(p=>p.id!==panel.audioId));text:"La asociación referencia un perfil eliminado. Elige un destino disponible antes de aplicarla.";color:panel.ui.danger;wrapMode:Text.WordWrap}
    Flow {Layout.fillWidth:true;spacing:6
        StudioButton {objectName:"saveWallpaperAssociation";text:"Guardar asociación";symbol:"save";kind:"primary";enabled:panel.editingUrl!=="" && panel.manager.ready;onClicked:panel.save()}
        StudioButton {objectName:"deleteWallpaperAssociation";text:"Eliminar asociación";symbol:"trash";kind:"danger";enabled:panel.editingUrl!=="" && panel.manager.ready;onClicked:removeDialog.open()}
    }
    StudioSection {
        objectName:"associationDefaults"
        title:"Perfiles predeterminados"
        summary:"Qué se muestra con los fondos que no tienen vínculo"
        symbol:"layers"
        enabled:panel.manager.ready
        Repeater {
            model:[
                {title:"Reloj", profile:"clockProfile", flag:"clockDefaultEnabled"},
                {title:"Visualizador", profile:"audioProfile", flag:"audioDefaultEnabled"}
            ]
            delegate:ColumnLayout {
                id:defaults
                required property var modelData
                Layout.fillWidth:true
                readonly property var saved:panel.manager.document?.defaults
                readonly property var profiles:modelData.profile==="clockProfile" ? panel.clockProfiles : panel.audioProfiles
                readonly property int selected:profiles.findIndex(profile=>profile.id===saved?.[modelData.profile])
                function update(field,value) {
                    const rule=Object.assign({},saved,{[field]:value})
                    if (!rule[modelData.profile]) rule[modelData.flag]=false
                    panel.manager.saveDefaults(rule,false)
                }
                Label {text:defaults.modelData.title;color:panel.ui.legacy ? "#ded5da" : panel.ui.strong;font.weight:panel.ui.legacy ? Font.Normal : Font.DemiBold}
                StudioToggle {
                    objectName:defaults.modelData.flag
                    text:"Usar perfil predeterminado"
                    enabled:defaults.selected>=0
                    checked:defaults.saved?.[defaults.modelData.flag] ?? false
                    onToggled:defaults.update(defaults.modelData.flag,checked)
                }
                StudioCombo {
                    objectName:defaults.modelData.profile+"Default"
                    Layout.fillWidth:true
                    model:["Seleccionar perfil"].concat(defaults.profiles.map(profile=>profile.name))
                    currentIndex:defaults.selected+1
                    onActivated:index=>defaults.update(defaults.modelData.profile,index>0 ? defaults.profiles[index-1].id : "")
                }
            }
        }
        StudioSection {
            objectName:"associationDrafts"
            title:"Borradores"
            summary:"Base de comparación para configuraciones sin perfil"
            advanced:true
            framed:false
            expanded:false
            StudioButton {
                text:"Capturar referencia de borradores"
                onClicked:{
                    if (panel.manager.saveDefaults(panel.manager.document.defaults,true))
                        panel.message="Referencia de borradores guardada"
                }
            }
        }
    }
    readonly property QtObject dialogs:QtObject {
      readonly property Dialog removeUi:Dialog {
        id:removeDialog
        parent:panel.Overlay.overlay
        modal:true;title:"Eliminar asociación";standardButtons:Dialog.Ok | Dialog.Cancel
        x:parent ? (parent.width-width)/2 : 0;y:parent ? (parent.height-height)/2 : 0
        width:Math.min(440,parent ? parent.width-24 : 440)
        implicitHeight:220
        height:parent ? Math.min(220,Math.max(140,parent.height-24)) : 220
        contentItem:Label {text:"Se eliminará el vínculo de este wallpaper. Los perfiles y el fondo actual se conservan.";color:panel.ui.legacy ? "#ded5da" : panel.ui.text;wrapMode:Text.WordWrap}
        background:Rectangle {color:panel.ui.legacy ? "#292229" : panel.ui.surface;radius:panel.ui.legacy ? 9 : 12;border.color:panel.ui.legacy ? "#975069" : panel.ui.borderStrong}
        onAccepted:if(panel.manager.removeAssociation(panel.editingUrl))panel.message="Asociación eliminada"
    }
    }
    Label {Layout.fillWidth:true;visible:text!=="";text:panel.message || panel.manager.error;color:panel.ui.legacy ? "#dfb4c5" : panel.ui.text;wrapMode:Text.WordWrap}
    Label {Layout.fillWidth:true;text:"Guardar un vínculo no cambia ni sobrescribe perfiles. Aplicar pide una decisión si hay cambios sin guardar. Los vínculos anteriores del visualizador siguen disponibles.";color:panel.ui.legacy ? "#bea8b3" : panel.ui.faint;font.pixelSize:11;wrapMode:Text.WordWrap}
    Connections {target:panel.manager;function onReadyChanged(){if(panel.manager.ready && !panel.editingUrl)panel.edit(panel.manager.wallpaperSettings.activeWallpaper)}}
    Component.onCompleted:if(manager.ready)edit(manager.wallpaperSettings.activeWallpaper)
}
