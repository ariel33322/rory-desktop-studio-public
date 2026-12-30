pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import "WallpaperIdentity.js" as Wallpaper
import "StudioStyle.js" as S
import "TaskbarModel.js" as TaskbarModel

ColumnLayout {
    id:panel
    required property var manager
    // Optional: Studio (phone profiles, monitor) and the taskbar store. Without
    // them the panel manages the clock and the visualizer as before.
    property var studio:null
    property var taskbars:null
    readonly property var phones:studio ? studio.phoneProfiles : null
    readonly property var monitor:studio ? studio.monitorDesigner : null
    property string editingUrl:""
    property string clockId:""
    property string audioId:""
    property string phoneId:""
    property string taskbarId:""
    // Monitor: profile linked to this wallpaper ("" = the default), like the clock.
    property string monitorId:""
    property bool monitorShown:true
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
    readonly property var phoneProfiles:phones ? phones.profiles : []
    readonly property var taskbarProfiles:taskbars ? taskbars.document.layouts : []
    readonly property var monitorProfiles:monitor ? monitor.profiles : []
    // Monitor state of the chosen wallpaper, read live from its own store.
    readonly property bool monitorLinked:{const l=monitor ? monitor.links : null;return !!monitor && !!editingUrl && monitor.linkOf(editingUrl)!==""}
    function monitorName(id) {
        if(!monitor)return ""
        if(id)return monitor.profileName(id) || "Perfil eliminado"
        return monitor.defaultMode==="hidden" ? "Predeterminado (oculto)" : monitor.defaultMode==="profile" && monitor.profileName(monitor.defaultProfile) ? "Predeterminado («"+monitor.profileName(monitor.defaultProfile)+"»)" : "Predeterminado (monitor original)"
    }
    function taskbarName(id) {
        if(!id)return "Predeterminado ("+(taskbarProfiles.find(p=>p.id===(manager.document?.defaults.taskbarProfile || "global"))?.name ?? "Global")+")"
        const found=taskbarProfiles.find(p=>p.id===id)
        return found ? found.name : "Perfil eliminado"
    }
    function phoneName(id) {
        if(!id)return manager.document?.defaults.phoneDefaultEnabled && phones?.profileName(manager.document.defaults.phoneProfile) ? "Predeterminado («"+phones.profileName(manager.document.defaults.phoneProfile)+"»)" : "Sin perfil vinculado"
        return phones?.profileName(id) || "Perfil eliminado"
    }
    function wallpaperKeys() {
        let keys=manager.allKeys()
        if(monitor)keys=keys.concat(monitor.linkedKeys())
        if(editingUrl)keys=keys.concat([editingUrl])
        return Array.from(new Set(keys)).sort()
    }
    function edit(url) {
        if(!manager.ready)return
        try {
            editingUrl=Wallpaper.normalize(url)
            const rule=manager.associationRule(editingUrl)
            clockId=rule.clockProfile;audioId=rule.audioProfile
            phoneId=manager.document.entries[editingUrl]?.phoneProfile || ""
            taskbarId=manager.document.entries[editingUrl]?.taskbarProfile || ""
            monitorId=monitor ? monitor.linkOf(editingUrl) : ""
            monitorShown=monitor ? monitor.shownFor(editingUrl) : true
            message=""
        }catch(e){message=String(e.message || e)}
    }
    function save() {
        const saved=manager.saveAssociation(editingUrl,rule())
        if(saved && monitor && (monitor.linkOf(editingUrl)!==monitorId || monitor.shownFor(editingUrl)!==monitorShown))
            monitor.linkWallpaper(editingUrl,monitorId,monitorShown)
        if(saved)message="Asociación guardada"
        return saved
    }
    function rule() {
        const out={clockProfile:clockId,audioProfile:audioId}
        if(phones)out.phoneProfile=phoneId
        if(taskbars)out.taskbarProfile=taskbarId
        return out
    }
    // Removes the link of one component at once; profiles and saved
    // compositions are kept.
    function unlink(component) {
        if(!editingUrl)return false
        let ok=true,note=""
        if(component==="monitor") {
            ok=!!monitor && monitor.unlinkWallpaper(editingUrl)
            note="Vínculo del monitor eliminado; el perfil se conserva"
        } else {
            ok=manager.unlinkComponent(editingUrl,component)
            note="Vínculo eliminado; el perfil se conserva"
        }
        const pending={clock:clockId,audio:audioId,phone:phoneId,taskbar:taskbarId,monitor:monitorId,shown:monitorShown}
        edit(editingUrl)
        // Other unsaved choices in the form stay as they were.
        if(component!=="clockProfile")clockId=pending.clock
        if(component!=="audioProfile")audioId=pending.audio
        if(component!=="phoneProfile")phoneId=pending.phone
        if(component!=="taskbarProfile")taskbarId=pending.taskbar
        if(component!=="monitor"){monitorId=pending.monitor;monitorShown=pending.shown}
        message=ok ? note : (manager.error || "No se pudo quitar el vínculo")
        return ok
    }
    function linkedNow(field) { return !!editingUrl && !!manager.document?.entries[editingUrl]?.[field] }
    // Independent copies: a new profile with the same content, linked here
    // once saved; later edits never reach the original or other wallpapers.
    function copyTaskbar(id) {
        const source=taskbarProfiles.find(p=>p.id===(id || manager.document.defaults.taskbarProfile || "global"))
        if(!source)return ""
        const copyId=TaskbarModel.id("perfil")
        let name=source.name+" (copia)",i=2
        while(taskbarProfiles.some(p=>p.name===name))name=source.name+" (copia "+(i++)+")"
        return taskbars.change(doc=>doc.layouts.push({id:copyId,name:name,bars:TaskbarModel.copy(source.bars)})) ? copyId : ""
    }
    FileDialog {
        id:phonePicker
        property string key:""
        title:"Fondo del teléfono para este perfil"
        nameFilters:["Imágenes (*.png *.jpg *.jpeg *.webp)"]
        onAccepted:{if(panel.phones.setWallpaper(panel.phoneId,key,selectedFile))panel.message="Fondo del perfil del teléfono actualizado";else panel.message="Imagen no válida para el teléfono (PNG, JPEG o WebP)"}
    }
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
                        .concat(panel.monitor ? [{symbol:"gauge",label:"Monitor",value:panel.monitorName(panel.monitorId)+(panel.monitorShown ? "" : " · oculto"),linked:panel.monitorId!==""}] : [])
                        .concat(panel.phones ? [{symbol:"phone",label:"Teléfono",value:panel.phoneName(panel.phoneId),linked:panel.phoneId!==""}] : [])
                        .concat(panel.taskbars ? [{symbol:"topbar",label:"Barra de tareas",value:panel.taskbarName(panel.taskbarId),linked:panel.taskbarId!==""}] : [])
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
        property var urls:panel.wallpaperKeys()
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
    Flow {Layout.fillWidth:true;spacing:6
        StudioButton {objectName:"unlinkClock";text:"Quitar vínculo del reloj";symbol:"close";enabled:panel.linkedNow("clockProfile");onClicked:panel.unlink("clockProfile")}
        StudioButton {objectName:"unlinkAudio";text:"Quitar vínculo del visualizador";symbol:"close";enabled:panel.linkedNow("audioProfile") || !!panel.manager.audioManager.catalog?.wallpapers[panel.editingUrl];onClicked:panel.unlink("audioProfile")}
        StudioButton {objectName:"associationClockCopy";text:"Copia independiente del reloj";symbol:"copy";enabled:panel.clockId!=="";onClicked:{const id=panel.manager.clockManager.duplicateProfile(panel.clockId);if(id){panel.clockId=id;panel.message="Copia creada: guarda la asociación para vincularla"}}}
        StudioButton {objectName:"associationAudioCopy";text:"Copia independiente del visualizador";symbol:"copy";enabled:panel.audioId!=="";onClicked:{const id=panel.manager.audioManager.duplicateProfile(panel.audioId);if(id){panel.audioId=id;panel.message="Copia creada: guarda la asociación para vincularla"}}}
    }
    ColumnLayout {
        objectName:"associationMonitor"
        visible:panel.monitor!==null
        Layout.fillWidth:true;spacing:6
        Label {text:"Perfil del monitor de rendimiento";color:panel.ui.label}
        StudioCombo {objectName:"associationMonitorProfile";Layout.fillWidth:true;model:[panel.monitorName("")].concat(panel.monitorProfiles.map(p=>p.name));currentIndex:panel.monitorId ? panel.monitorProfiles.findIndex(p=>p.id===panel.monitorId)+1 : 0;onActivated:index=>panel.monitorId=index>0 ? panel.monitorProfiles[index-1].id : ""}
        Flow {Layout.fillWidth:true;spacing:6
            StudioButton {objectName:"associationMonitorCopy";text:"Copia independiente";symbol:"copy";enabled:panel.monitorId!=="";onClicked:{const id=panel.monitor.duplicateProfile(panel.monitorId);if(id){panel.monitorId=id;panel.message="Copia creada: guarda la asociación para vincularla"}}}
            StudioButton {objectName:"unlinkMonitor";text:"Quitar vínculo";symbol:"close";enabled:panel.monitorLinked;onClicked:panel.unlink("monitor")}
        }
        StudioToggle {objectName:"associationMonitorShown";text:"Mostrar el monitor con este fondo";checked:panel.monitorShown;onToggled:panel.monitorShown=checked}
        Text {Layout.fillWidth:true;text:"Los perfiles del monitor se crean y editan en su editor (sección Perfiles), igual que los del reloj y el visualizador. Un mismo perfil puede usarse en varios fondos.";color:panel.ui.faint;font.pixelSize:11;wrapMode:Text.WordWrap}
    }
    ColumnLayout {
        objectName:"associationPhone"
        visible:panel.phones!==null
        Layout.fillWidth:true;spacing:6
        Label {text:"Perfil del teléfono";color:panel.ui.label}
        StudioCombo {objectName:"associationPhoneProfile";Layout.fillWidth:true;model:["Sin perfil vinculado"].concat(panel.phoneProfiles.map(p=>p.name));currentIndex:panel.phoneId ? panel.phoneProfiles.findIndex(p=>p.id===panel.phoneId)+1 : 0;onActivated:index=>panel.phoneId=index>0 ? panel.phoneProfiles[index-1].id : ""}
        Flow {Layout.fillWidth:true;spacing:6
            StudioButton {objectName:"phoneSaveCurrent";text:"Guardar el teléfono actual como perfil";symbol:"save";onClicked:{const id=panel.phones.saveCurrent("Teléfono");if(id){panel.phoneId=id;panel.message="Perfil del teléfono creado: guarda la asociación para vincularlo"}}}
            StudioButton {objectName:"associationPhoneCopy";text:"Copia independiente";symbol:"copy";enabled:panel.phoneId!=="";onClicked:{const id=panel.phones.duplicate(panel.phoneId);if(id){panel.phoneId=id;panel.message="Copia creada: guarda la asociación para vincularla"}}}
            StudioButton {objectName:"unlinkPhone";text:"Quitar vínculo";symbol:"close";enabled:panel.linkedNow("phoneProfile");onClicked:panel.unlink("phoneProfile")}
            StudioButton {objectName:"phoneDeleteProfile";text:"Eliminar perfil";symbol:"trash";kind:"danger";enabled:panel.phoneId!=="";onClicked:{panel.phones.remove(panel.phoneId);panel.phoneId="";panel.message="Perfil del teléfono eliminado"}}
        }
        Repeater {
            model:[{key:"homeWallpaper",label:"Fondo de inicio"},{key:"lockWallpaper",label:"Fondo de bloqueo"}]
            delegate:RowLayout {
                id:phoneWall
                required property var modelData
                visible:panel.phoneId!==""
                Layout.fillWidth:true;spacing:6
                readonly property string url:{const l=panel.phoneProfiles;return panel.phones ? panel.phones.wallpaperOf(panel.phoneId,modelData.key) : ""}
                Text {Layout.fillWidth:true;text:phoneWall.modelData.label+": "+(phoneWall.url ? Wallpaper.label(phoneWall.url).split("/").pop() : "sin imagen");color:panel.ui.muted;font.pixelSize:12;elide:Text.ElideMiddle}
                StudioButton {objectName:"phonePick_"+phoneWall.modelData.key;text:"Elegir…";symbol:"image";onClicked:{phonePicker.key=phoneWall.modelData.key;phonePicker.open()}}
            }
        }
        StudioField {
            id:phoneName
            Layout.fillWidth:true;visible:panel.phoneId!=="";placeholderText:"Nombre del perfil"
            text:panel.phones ? panel.phones.profileName(panel.phoneId) : ""
            onEditingFinished:if(panel.phoneId)panel.phones.rename(panel.phoneId,text)
        }
        Text {Layout.fillWidth:true;text:"Guarda los fondos de inicio y de bloqueo, tamaño, posición, apariencia, colores, transparencias, iconos y animaciones; un mismo fondo puede usarse en varios perfiles. Las aplicaciones, su organización, el comportamiento y los atajos no cambian. Cambiar de fondo no abre el teléfono. Los cambios hechos en Studio › Teléfono se guardan en el perfil activo al cambiar de fondo.";color:panel.ui.faint;font.pixelSize:11;wrapMode:Text.WordWrap}
    }
    ColumnLayout {
        objectName:"associationTaskbar"
        visible:panel.taskbars!==null
        Layout.fillWidth:true;spacing:6
        Label {text:"Perfil de la barra de tareas";color:panel.ui.label}
        StudioCombo {objectName:"associationTaskbarProfile";Layout.fillWidth:true;model:[panel.taskbarName("")].concat(panel.taskbarProfiles.map(p=>p.name));currentIndex:panel.taskbarId ? panel.taskbarProfiles.findIndex(p=>p.id===panel.taskbarId)+1 : 0;onActivated:index=>panel.taskbarId=index>0 ? panel.taskbarProfiles[index-1].id : ""}
        Flow {Layout.fillWidth:true;spacing:6
            StudioButton {objectName:"associationTaskbarCopy";text:"Copia independiente de la barra";symbol:"copy";onClicked:{const id=panel.copyTaskbar(panel.taskbarId);if(id){panel.taskbarId=id;panel.message="Copia creada: guarda la asociación para vincularla"}}}
            StudioButton {objectName:"unlinkTaskbar";text:"Quitar vínculo";symbol:"close";enabled:panel.linkedNow("taskbarProfile");onClicked:panel.unlink("taskbarProfile")}
        }
        Text {Layout.fillWidth:true;text:"Incluye las barras del perfil con sus módulos, posiciones, tamaños, colores, transparencias y visibilidad. Los perfiles se editan en Studio › Barras.";color:panel.ui.faint;font.pixelSize:11;wrapMode:Text.WordWrap}
    }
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
            ].concat(panel.phones ? [{title:"Teléfono", profile:"phoneProfile", flag:"phoneDefaultEnabled"}] : [])
            delegate:ColumnLayout {
                id:defaults
                required property var modelData
                Layout.fillWidth:true
                readonly property var saved:panel.manager.document?.defaults
                readonly property var profiles:modelData.profile==="clockProfile" ? panel.clockProfiles : modelData.profile==="phoneProfile" ? panel.phoneProfiles : panel.audioProfiles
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
        ColumnLayout {
            visible:panel.monitor!==null
            Layout.fillWidth:true
            Label {text:"Monitor de rendimiento";color:panel.ui.legacy ? "#ded5da" : panel.ui.strong;font.weight:panel.ui.legacy ? Font.Normal : Font.DemiBold}
            StudioCombo {
                objectName:"monitorDefault"
                Layout.fillWidth:true
                readonly property var modes:["original","hidden"].concat(panel.monitorProfiles.map(p=>"profile:"+p.id))
                model:["Monitor original","Ocultar el monitor"].concat(panel.monitorProfiles.map(p=>"Perfil «"+p.name+"»"))
                currentIndex:!panel.monitor ? 0 : panel.monitor.defaultMode==="profile" ? Math.max(0,modes.indexOf("profile:"+panel.monitor.defaultProfile)) : modes.indexOf(panel.monitor.defaultMode)
                onActivated:index=>{const m=modes[index];if(m.startsWith("profile:"))panel.monitor.setDefault("profile",m.slice(8));else panel.monitor.setDefault(m,"")}
            }
        }
        ColumnLayout {
            visible:panel.taskbars!==null
            Layout.fillWidth:true
            Label {text:"Barra de tareas";color:panel.ui.legacy ? "#ded5da" : panel.ui.strong;font.weight:panel.ui.legacy ? Font.Normal : Font.DemiBold}
            StudioCombo {
                objectName:"taskbarDefault"
                Layout.fillWidth:true
                model:panel.taskbarProfiles.map(p=>p.name)
                currentIndex:Math.max(0,panel.taskbarProfiles.findIndex(p=>p.id===(panel.manager.document?.defaults.taskbarProfile || "global")))
                onActivated:index=>panel.manager.saveDefaults(Object.assign({},panel.manager.document.defaults,{taskbarProfile:panel.taskbarProfiles[index].id==="global" ? "" : panel.taskbarProfiles[index].id}),false)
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
        contentItem:Label {text:"Se eliminarán los vínculos de los cinco componentes con este fondo. Todos los perfiles se conservan. Para quitar uno solo, usa «Quitar vínculo» en su componente.";color:panel.ui.legacy ? "#ded5da" : panel.ui.text;wrapMode:Text.WordWrap}
        background:Rectangle {color:panel.ui.legacy ? "#292229" : panel.ui.surface;radius:panel.ui.legacy ? 9 : 12;border.color:panel.ui.legacy ? "#975069" : panel.ui.borderStrong}
        onAccepted:{
            if(!panel.manager.removeAssociation(panel.editingUrl))return
            if(panel.monitor && panel.monitorLinked)panel.monitor.unlinkWallpaper(panel.editingUrl)
            // The form keeps the previous choices, as before: «Guardar asociación» links them again.
            panel.message="Asociaciones eliminadas; los perfiles se conservan"
        }
    }
    }
    Label {Layout.fillWidth:true;visible:text!=="";text:panel.message || panel.manager.error;color:panel.ui.legacy ? "#dfb4c5" : panel.ui.text;wrapMode:Text.WordWrap}
    Label {Layout.fillWidth:true;text:"Guardar un vínculo no cambia ni sobrescribe perfiles; cada componente se vincula por separado. Aplicar pide una decisión si hay cambios sin guardar. Los vínculos anteriores del visualizador siguen disponibles.";color:panel.ui.legacy ? "#bea8b3" : panel.ui.faint;font.pixelSize:11;wrapMode:Text.WordWrap}
    Connections {target:panel.manager;function onReadyChanged(){if(panel.manager.ready && !panel.editingUrl)panel.edit(panel.manager.wallpaperSettings.activeWallpaper)}}
    Component.onCompleted:if(manager.ready)edit(manager.wallpaperSettings.activeWallpaper)
}
