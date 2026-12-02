pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "TaskbarModel.js" as Model
import "RoryTheme.js" as Theme
import "StudioStyle.js" as S

// Studio › Barras › Barra modular. With a category only that part is shown;
// with an empty category (tests, legacy hosts) every control is listed.
ColumnLayout {
    id: editor
    required property var store
    required property var studio
    property string category: ""
    readonly property var config: store.bar
    readonly property var values: config ?? Model.bar("preview","")
    readonly property var names: ({workspaces:"Espacios de trabajo",windows:"Ventanas y favoritas",
        launcher:"Lanzador",clock:"Reloj y calendario",audio:"Audio",battery:"Batería",network:"Red",
        tray:"Bandeja del sistema",media:"Multimedia"})
    readonly property var symbols: ({workspaces:"layers",windows:"window",launcher:"sparkle",clock:"clock",
        audio:"volume",battery:"battery",network:"wifi",tray:"more",media:"play"})
    readonly property string editOwner: store.profileId+"/"+(config?.id ?? "")
    onEditOwnerChanged: inputs.contextChanged()
    property string removing: ""
    property string removeProfile: ""
    property string moduleId: "workspaces"
    readonly property var ui: S.of(palette)
    readonly property var resetKeys: ({
        modules:["modules","workspaceGap","groupWindows","date","hour24","dateFormat","volumeStep","hideBattery","hideMedia"],
        appearance:["background","border","iconColor","textColor","activeColor","hoverColor","opacity","borderWidth",
            "radius","padding","iconSize","textSize","shadow","blur","sakuraColors"],
        animation:["duration","easing","entrance","slide","hoverScale"],
        behavior:["autohide","hideCovered","delay","trigger"],
        advanced:["orientation","width","height","x","y","margin","inset","spacing"]
    })
    spacing: 10
    onVisibleChanged: if (!visible) { store.dragging=false; removing="" }
    function shows(id) { return category==="" || category===id }
    function edit(key,value) { if (config) store.edit(store.profileId,config.id,{[key]:value}) }
    function resetCategory(id) {
        if (!config) return
        const base=Model.bar(config.id,config.name), changes={}
        for (const key of resetKeys[id]) changes[key]=key==="sakuraColors" ? undefined : base[key]
        store.edit(store.profileId,config.id,changes)
    }
    function reorder(index,offset) {
        const next=Model.copy(config.modules), at=index+offset
        if (at<0 || at>=next.length) return
        const moved=next.splice(index,1)[0]
        next.splice(at,0,moved)
        edit("modules",next)
    }
    QtObject {
        id: inputs
        signal documentChanged()
        function contextChanged() { documentChanged() }
        property var pending: []
        function beginTransaction() {}
        function endTransaction() {}
        function setInputPending(item, active) {
            pending=pending.filter(i=>i!==item)
            if(active) pending=pending.concat([item])
        }
    }

    Label {visible:editor.ui.legacy;text:"Barra de tareas";color:"#eadce5";font.pixelSize:18;font.bold:true}
    Label {
        Layout.fillWidth:true
        text:editor.store.error || editor.store.associations.error
        visible:text!==""
        color:editor.ui.legacy ? "#f6aabd" : editor.ui.danger
        wrapMode:Text.WordWrap
    }
    StudioCaption {visible:editor.shows("general");text:"Esencial"}
    RowLayout {
        Layout.fillWidth:true
        spacing:8
        StudioCombo {
            Layout.fillWidth:true
            objectName:"taskbarSelector"
            visible:editor.store.bars.length>0 || editor.category===""
            model:editor.store.bars
            textRole:"name"
            currentIndex:editor.store.bars.findIndex(b=>b.id===editor.config?.id)
            onActivated:index=>{editor.store.selected=model[index].id;editor.store.dragging=false}
        }
        StudioChip {
            visible:!editor.ui.legacy
            text:"Distribución: "+editor.store.layout.name
            symbol:"taskbar"
            maximumWidth:200
            hint:"Conjunto de barras activo. Se cambia en General › Distribuciones."
        }
    }
    Label {
        Layout.fillWidth:true
        visible:!editor.config && !editor.ui.legacy
        wrapMode:Text.WordWrap
        color:editor.ui.muted
        font.pixelSize:12
        text:"Esta distribución todavía no tiene barras modulares. Pulsa «Crear barra» en General para añadir la primera; después podrás elegir su posición, su tema y sus módulos."
    }

    // ── General ───────────────────────────────────────────────────────────
    Flow {
        Layout.fillWidth:true
        visible:editor.shows("general")
        spacing:6
        StudioButton {text:"Crear barra";symbol:"plus";kind:editor.config ? "normal" : "primary";enabled:editor.store.ready;onClicked:editor.store.create(false)}
        StudioButton {text:"Duplicar";symbol:"copy";enabled:!!editor.config;onClicked:editor.store.create(true)}
        StudioButton {
            text:"Eliminar"
            symbol:"trash"
            kind:"danger"
            enabled:!!editor.config
            onClicked:{editor.removing=editor.config.id;editor.removeProfile=editor.store.profileId}
        }
    }
    StudioNotice {
        visible:editor.shows("general") && editor.removing!=="" && editor.removeProfile===editor.store.profileId
        symbol:"trash"
        title:"¿Eliminar esta barra?"
        StudioButton {text:"Confirmar";kind:"danger";onClicked:{editor.store.remove(editor.removeProfile,editor.removing);editor.removing=""}}
        StudioButton {text:"Cancelar";kind:"ghost";onClicked:editor.removing=""}
    }
    ColumnLayout {
        visible:!!editor.config && editor.shows("general")
        Layout.fillWidth:true
        spacing:10
        Field {key:"name";hint:"Nombre de barra"}
        StudioToggle {text:"Barra visible";checked:editor.values.enabled;onToggled:editor.edit("enabled",checked)}
        StudioThemePicker {title:"Tema de esta barra";theme:editor.values.theme;onChosen:value=>editor.edit("theme",value)}
        RowLayout {
            Layout.fillWidth:true
            spacing:10
            Label {Layout.fillWidth:true;text:"Posición en la pantalla";color:editor.ui.label;wrapMode:Text.WordWrap}
            StudioCombo {
                Layout.preferredWidth:160
                property var ids:["top","bottom","left","right","free"]
                model:["Superior","Inferior","Izquierda","Derecha","Libre"]
                currentIndex:ids.indexOf(editor.values.edge)
                onActivated:index=>editor.edit("edge",ids[index])
            }
        }
        StudioToggle {text:"Arrastrar barra";checked:editor.store.dragging;onToggled:editor.store.dragging=checked}
        StudioHint {visible:!editor.ui.legacy;text:"Edición con puntero: con esta opción activa, arrastra la barra en el escritorio para colocarla."}
    }
    StudioSection {
        objectName:"taskbarLayouts"
        visible:editor.shows("general")
        title:"Distribuciones"
        symbol:"taskbar"
        summary:"Conjuntos de barras guardados · activa: "+editor.store.layout.name
        advanced:true
        expanded:false
        Label {
            Layout.fillWidth:true
            text:"Perfil activo · "+editor.store.layout.name
            color:editor.ui.legacy ? "#e6dde2" : editor.ui.text
        }
        StudioCombo {
            id:profileChoice
            Layout.fillWidth:true
            model:editor.store.document.layouts
            textRole:"name"
            currentIndex:editor.store.document.layouts.findIndex(p=>p.id===editor.store.profileId)
            onActivated:index=>{
                editor.store.loadProfile(model[index].id)
                currentIndex=Qt.binding(()=>editor.store.document.layouts.findIndex(p=>p.id===editor.store.profileId))
            }
        }
        StudioField {id:profileName;Layout.fillWidth:true;placeholderText:"Nombre para copiar la distribución"}
        Flow {
            Layout.fillWidth:true
            spacing:6
            StudioButton {text:"Guardar copia";symbol:"save";enabled:profileName.text.trim()!=="";onClicked:if(editor.store.saveProfile(profileName.text,false))profileName.text=""}
            StudioButton {text:"Copiar y vincular aquí";symbol:"link";enabled:profileName.text.trim()!=="" && !!editor.store.wallpaperSettings.activeWallpaper;onClicked:if(editor.store.saveProfile(profileName.text,true))profileName.text=""}
            StudioButton {text:"Usar global";onClicked:editor.store.useGlobal()}
        }
    }

    ColumnLayout {
        visible:!!editor.config
        Layout.fillWidth:true
        spacing:10

        // ── Iconos y módulos ──────────────────────────────────────────────
        StudioSection {
            objectName:"taskbarModules"
            visible:editor.shows("modules")
            title:"Módulos"
            symbol:"layers"
            summary:"Qué muestra la barra y en qué orden"
            expanded:true
            Repeater {
                model:editor.values.modules
                delegate:RowLayout {
                    id:moduleRow
                    required property var modelData
                    required property int index
                    Layout.fillWidth:true
                    StudioIcon {
                        visible:!editor.ui.legacy
                        name:editor.symbols[moduleRow.modelData.id]
                        size:17
                        color:moduleRow.modelData.enabled ? editor.ui.accent : editor.ui.faint
                    }
                    StudioToggle {
                        Layout.fillWidth:true;text:editor.names[moduleRow.modelData.id];checked:moduleRow.modelData.enabled
                        onToggled:{
                            const next=Model.copy(editor.config.modules)
                            next[moduleRow.index].enabled=checked
                            editor.edit("modules",next)
                        }
                    }
                    StudioToolButton {text:"↑";Accessible.name:"Subir "+editor.names[moduleRow.modelData.id];enabled:moduleRow.index>0;onClicked:editor.reorder(moduleRow.index,-1)}
                    StudioToolButton {text:"↓";Accessible.name:"Bajar "+editor.names[moduleRow.modelData.id];enabled:moduleRow.index<editor.values.modules.length-1;onClicked:editor.reorder(moduleRow.index,1)}
                }
            }
            StudioSection {
                objectName:"taskbarModuleOptions"
                title:"Opciones de cada módulo"
                summary:"Formato de fecha, favoritas, comandos y otros detalles"
                advanced:true
                framed:false
                expanded:false
                StudioCombo {
                    Layout.fillWidth:true
                    model:Model.modules.map(id=>editor.names[id])
                    currentIndex:Model.modules.indexOf(editor.moduleId)
                    onActivated:index=>editor.moduleId=Model.modules[index]
                }
                Numeric {visible:editor.moduleId==="workspaces";spec:["workspaceGap","Separación de espacios"]}
                StudioToggle {visible:editor.moduleId==="windows";text:"Agrupar ventanas de la misma aplicación";checked:editor.values.groupWindows;onToggled:editor.edit("groupWindows",checked)}
                Field {visible:editor.moduleId==="windows";key:"favorites";hint:"IDs .desktop de favoritas separados por coma"}
                Field {visible:editor.moduleId==="launcher";key:"launcher";hint:"Comando del lanzador que ya utilizas"}
                StudioToggle {visible:editor.moduleId==="clock";text:"Mostrar fecha";checked:editor.values.date;onToggled:editor.edit("date",checked)}
                StudioToggle {visible:editor.moduleId==="clock";text:"Formato de 24 horas";checked:editor.values.hour24;onToggled:editor.edit("hour24",checked)}
                Field {visible:editor.moduleId==="clock";key:"dateFormat";hint:"Formato Qt de fecha (ddd dd MMM)"}
                Numeric {visible:editor.moduleId==="audio";spec:["volumeStep","Paso de volumen (%)"]}
                StudioToggle {visible:editor.moduleId==="battery";text:"Ocultar si no hay batería";checked:editor.values.hideBattery;onToggled:editor.edit("hideBattery",checked)}
                Field {visible:editor.moduleId==="network";key:"network";hint:"Comando opcional para abrir ajustes de red"}
                StudioToggle {visible:editor.moduleId==="media";text:"Ocultar si no hay reproducción";checked:editor.values.hideMedia;onToggled:editor.edit("hideMedia",checked)}
                Label {visible:editor.moduleId==="tray";text:"La bandeja usa los elementos disponibles del sistema.";color:editor.ui.label}
            }
        }
        CategoryReset {categoryId:"modules";text:"Restaurar módulos";detail:"Vuelven el orden, la visibilidad y las opciones de los módulos. Tus favoritas y comandos se conservan."}

        // ── Apariencia ────────────────────────────────────────────────────
        ColumnLayout {
            Layout.fillWidth:true
            visible:editor.category==="appearance"
            spacing:10
            StudioCaption {text:"Colores · "+(Theme.names[Theme.ids.indexOf(editor.values.theme)] ?? "");hint:"Se guardan por tema"}
            ColorField {spec:["background","Fondo"]}
            ColorField {spec:["border","Borde"]}
            ColorField {spec:["iconColor","Iconos"]}
            ColorField {spec:["textColor","Texto"]}
            StudioCaption {text:"Esencial"}
            Numeric {spec:["opacity","Opacidad"]}
            Numeric {spec:["radius","Radio de esquinas"]}
            StudioToggle {text:"Solicitar desenfoque al compositor";checked:editor.values.blur;onToggled:editor.edit("blur",checked)}
            StudioSection {
                objectName:"taskbarLook"
                title:"Bordes, tamaños y resaltes"
                symbol:"sliders"
                summary:"Grosor del borde, iconos, texto, sombra y colores de selección"
                advanced:true
                expanded:false
                Numeric {spec:["borderWidth","Grosor del borde"]}
                Numeric {spec:["padding","Separación interna"]}
                Numeric {spec:["iconSize","Tamaño de iconos"]}
                Numeric {spec:["textSize","Tamaño de texto"]}
                Numeric {spec:["shadow","Sombra"]}
                ColorField {spec:["activeColor","Selección"]}
                ColorField {spec:["hoverColor","Al pasar el cursor"]}
            }
        }
        CategoryReset {categoryId:"appearance";text:"Restaurar la apariencia";detail:"Vuelven los colores de ambos temas, la opacidad, los bordes y los tamaños originales de esta barra."}

        // ── Animaciones ───────────────────────────────────────────────────
        ColumnLayout {
            Layout.fillWidth:true
            visible:editor.category==="animation"
            spacing:10
            StudioCaption {text:"Esencial"}
            Numeric {spec:["duration","Duración de las animaciones (ms; 0 las desactiva)"]}
            StudioChoiceRow {
                title:"Curva de la animación"
                ids:["cubic","quint","sine","back","linear"]
                labels:["Suave (original)","Muy suave","Senoidal","Con rebote","Lineal"]
                current:editor.values.easing
                onChosen:value=>editor.edit("easing",value)
            }
            StudioChoiceRow {
                title:"Al aparecer y ocultarse"
                ids:["fade","both"]
                labels:["Desvanecer (original)","Desvanecer y deslizar"]
                current:editor.values.entrance
                onChosen:value=>editor.edit("entrance",value)
            }
            Numeric {visible:editor.values.entrance==="both";spec:["slide","Distancia del deslizamiento (px)"]}
            Numeric {spec:["hoverScale","Zoom de los botones al pasar el cursor (1 = sin zoom)"]}
            StudioHint {text:"Las animaciones se ven al ocultar y mostrar la barra (con ocultación automática) y al cambiar su tamaño."}
        }
        CategoryReset {categoryId:"animation";text:"Restaurar las animaciones"}

        // ── Comportamiento ────────────────────────────────────────────────
        ColumnLayout {
            Layout.fillWidth:true
            visible:editor.category==="behavior"
            spacing:10
            StudioCaption {text:"Esencial"}
            StudioToggle {text:"Ocultación automática";checked:editor.values.autohide;onToggled:editor.edit("autohide",checked)}
            StudioHint {text:"La barra aparece al llevar el cursor a su borde y se oculta al alejarlo."}
            StudioToggle {text:"Ocultar con ventana maximizada o en pantalla completa";checked:editor.values.hideCovered;onToggled:editor.edit("hideCovered",checked)}
            Numeric {spec:["delay","Demora para ocultar (ms)"];enabled:editor.values.autohide}
            Numeric {spec:["trigger","Grosor de zona de activación"];enabled:editor.values.autohide}
        }
        CategoryReset {categoryId:"behavior";text:"Restaurar el comportamiento"}

        // ── Avanzado ──────────────────────────────────────────────────────
        StudioSection {
            objectName:"taskbarGeometry"
            visible:editor.shows("advanced")
            title:"Posición y dimensiones"
            symbol:"sliders"
            summary:"Orientación, pantalla, tamaño, márgenes y separación"
            advanced:true
            expanded:false
            StudioCombo {
                Layout.fillWidth:true
                model:["Horizontal","Vertical"]
                currentIndex:editor.values.orientation==="horizontal" ? 0 : 1
                onActivated:index=>{
                    const orientation=index===0 ? "horizontal" : "vertical"
                    const b=editor.config
                    if(b && b.orientation!==orientation)editor.store.edit(editor.store.profileId,b.id,{orientation:orientation,width:b.height,height:b.width})
                }
            }
            StudioCombo {
                Layout.fillWidth:true
                property var outputs:["",...editor.studio.screens.map(s=>s.name)]
                model:["Todas las pantallas",...outputs.slice(1)]
                currentIndex:outputs.indexOf(editor.values.output)
                onActivated:index=>editor.edit("output",outputs[index])
            }
            Repeater {
                model:[["width","Ancho"],["height","Alto"],["x","X (%)"],["y","Y (%)"],["margin","Margen"],["inset","Distancia al borde"],["spacing","Separación entre módulos"]]
                delegate: Numeric {required property var modelData;spec:modelData}
            }
        }
        // Legacy listing (no category): every appearance and behavior control in one group.
        StudioSection {
            objectName:"taskbarAppearance"
            visible:editor.category===""
            title:"Apariencia y comportamiento"
            symbol:"palette"
            summary:"Colores, bordes, tamaños, ocultación automática y desenfoque"
            advanced:true
            expanded:false
            Repeater {
                model:[["background","Fondo"],["border","Borde"],["iconColor","Iconos"],["textColor","Texto"],["activeColor","Selección"],["hoverColor","Al pasar el cursor"]]
                delegate:ColorField {required property var modelData;spec:modelData}
            }
            Repeater {
                model:[["opacity","Opacidad"],["borderWidth","Grosor del borde"],["radius","Radio de esquinas"],["padding","Separación interna"],["iconSize","Tamaño de iconos"],["textSize","Tamaño de texto"],["shadow","Sombra"],["duration","Duración de animaciones (ms; 0 desactiva)"],["delay","Demora para ocultar (ms)"],["trigger","Grosor de zona de activación"]]
                delegate:Numeric {required property var modelData;spec:modelData}
            }
            StudioToggle {text:"Solicitar desenfoque al compositor";checked:editor.values.blur;onToggled:editor.edit("blur",checked)}
            StudioToggle {text:"Ocultación automática";checked:editor.values.autohide;onToggled:editor.edit("autohide",checked)}
            StudioToggle {text:"Ocultar con ventana maximizada o en pantalla completa";checked:editor.values.hideCovered;onToggled:editor.edit("hideCovered",checked)}
        }
        CrimsonEditor {
            Layout.fillWidth:true
            visible:editor.shows("advanced")
            title:"Centro de control de esta barra"
            symbol:"control"
            summary:"Tarjetas y acciones rápidas del centro que abre esta barra"
            advanced:true
            config:editor.values.center
            controller:inputs
            owner:editor.editOwner
            onChanged:next=>editor.edit("center",next)
        }
        CategoryReset {categoryId:"advanced";text:"Restaurar posición y dimensiones"}
        StudioResetRow {
            visible:editor.shows("advanced")
            text:"Restaurar todos los ajustes de esta barra"
            detail:"La barra vuelve a sus valores iniciales, incluido su centro de control. Su nombre se conserva."
            onConfirmed:editor.store.edit(editor.store.profileId,editor.config.id,Model.bar(editor.config.id,editor.config.name))
        }
    }

    component CategoryReset: StudioResetRow {
        required property string categoryId
        visible:editor.category===categoryId
        onConfirmed:editor.resetCategory(categoryId)
    }
    component Numeric: VisualizerSlider {
        required property var spec
        Layout.fillWidth:true
        controller:inputs
        label:spec[1]
        explanation:""
        from:Model.numbers[spec[0]][0]
        to:Model.numbers[spec[0]][1]
        decimals:spec[0]==="opacity" || spec[0]==="hoverScale" ? 2 : 0
        value:editor.values[spec[0]]
        onValueEdited:v=>editor.edit(spec[0],decimals>0 ? v : Math.round(v))
    }
    component ColorField: ColumnLayout {
        id:colorField
        required property var spec
        Layout.fillWidth:true
        Label {text:colorField.spec[1];color:editor.ui.legacy ? "#e6dde2" : editor.ui.label}
        StudioColorEditor {
            Layout.fillWidth:true
            controller:inputs
            contextKey:editor.store.profileId+"/"+(editor.config?.id ?? "")+"/"+editor.values.theme+"/"+colorField.spec[0]
            value:Theme.taskbar(editor.values)[colorField.spec[0]]
            onColorEdited:c=>{
                const key=colorField.spec[0]
                if(editor.values.theme==="sakura")
                    editor.edit("sakuraColors",Object.assign({},editor.values.sakuraColors,{[key]:c}))
                else editor.edit(key,c)
            }
        }
    }
    component Field: ColumnLayout {
        id:field
        required property string key
        required property string hint
        Layout.fillWidth:true
        Label {text:field.hint;color:editor.ui.legacy ? "#e6dde2" : editor.ui.label;Layout.fillWidth:true;wrapMode:Text.WordWrap}
        StudioField {
            id:entry
            Layout.fillWidth:true
            text:editor.values[field.key]
            property string owner: ""
            property bool dirty: false
            onTextEdited: {
                if (!dirty) owner=editor.editOwner
                dirty=true
            }
            onEditingFinished: {
                if (dirty && owner===editor.editOwner && (field.key!=="name" || text.trim()))
                    editor.edit(field.key,text.trim())
                dirty=false
                text=Qt.binding(()=>editor.values[field.key])
            }
            Connections {
                target:inputs
                function onDocumentChanged() { entry.dirty=false;entry.text=Qt.binding(()=>editor.values[field.key]) }
            }
        }
    }
}
