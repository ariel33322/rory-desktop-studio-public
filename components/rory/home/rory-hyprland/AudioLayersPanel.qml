pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Window
import QtQuick.Layouts
import "AudioLayers.js" as Layers
import "VisualizerLooks.js" as Looks
import "StudioStyle.js" as S
ColumnLayout {
 id:panel
 required property var controller
 required property var settings
 property string selectedId:controller.selectedLayerId || "main"
 onSelectedIdChanged: if(controller.selectedLayerId!==selectedId)controller.selectedLayerId=selectedId
 Connections {target:panel.controller;function onSelectedLayerIdChanged(){if(panel.selectedId!==panel.controller.selectedLayerId){panel.sharedSelected=false;panel.selectedId=panel.controller.selectedLayerId}}}
 property bool sharedSelected:false
 property int sharedPointSelection:0
 property bool sharedPointsVisible:false
 readonly property var document:controller.document
 readonly property string currentId:document && document.order.indexOf(selectedId)>=0 ? selectedId : "main"
 readonly property var selectedLayer:document ? Layers.findV2(document,currentId) || Layers.findV2(document,"main") || Layers.layerV2("main") : Layers.layerV2("main")
 readonly property var types:["bars","particles","waves"]
 property string menuId:"main"
 property string menuName:""
 property string menuDocument:""
 property string menuOwner:""
 property string layerActionMessage:""
 readonly property var hostWindow:Window.window
 readonly property var ui:S.of(palette)
 spacing:10
 readonly property var typeSymbols:({bars:"wave",waves:"waves",particles:"particles"})
 readonly property var typeNames:({bars:"Barras",waves:"Ondas",particles:"Partículas"})
 readonly property bool menuTargetCurrent:!!document && document.layers.some(layer=>layer.id===menuId)
     && menuOwner===String(controller.activeManagedProfileId || "") && menuDocument===JSON.stringify(document)
 readonly property bool canDeleteMenuLayer:menuTargetCurrent && menuId!=="main" && document.layers.length>1
 readonly property string deleteReason:!menuTargetCurrent ? "La composición cambió. Vuelve a abrir el menú de la capa." : menuId==="main" ? "La capa principal es obligatoria: el motor necesita al menos una capa." : document.layers.length<2 ? "Debe conservarse al menos una capa." : ""
 property string lookMessage:""
 property bool lookCanUndo:false
 readonly property var lookCatalog:Looks.catalog()
 function lookPreview(id){return Looks.preview(id)}
 function applyLook(look){
  finish();sharedSelected=false;resetPending=false
  // Set after the document change, which clears the previous message.
  if(controller.applyLook(look.id)){lookCanUndo=true;lookMessage="«"+look.name+"» aplicado. La figura y tus perfiles guardados no cambian."}
  else if(!controller.error){lookCanUndo=false;lookMessage="«"+look.name+"» ya está activo."}
 }
 onDocumentChanged:{lookMessage="";lookCanUndo=false}
 StudioSection {objectName:"visualizerLooks";title:"Aspectos listos";expanded:true;symbol:"sparkle";summary:"Composiciones completas: sustituyen las capas actuales y se pueden deshacer"
  GridLayout {
   Layout.fillWidth:true;columnSpacing:8;rowSpacing:8;columns:Math.max(2,Math.floor((width+8)/124))
   Repeater {model:panel.lookCatalog
    delegate:VisualizerEffectCard {
     required property var modelData
     objectName:"look_"+modelData.id;Layout.fillWidth:true;Layout.preferredWidth:1
     label:modelData.name;hint:modelData.hint;layers:panel.lookPreview(modelData.id)
     enabled:panel.document!==null;onClicked:panel.applyLook(modelData)
    }
   }
  }
  RowLayout {Layout.fillWidth:true;visible:panel.lookMessage!=="";spacing:8
   Label {Layout.fillWidth:true;wrapMode:Text.WordWrap;text:panel.lookMessage;color:panel.ui.text;font.pixelSize:12}
   StudioButton {objectName:"undoLook";visible:panel.lookCanUndo && panel.controller.undoStack.length>0;text:"Deshacer";symbol:"undo";onClicked:panel.controller.undo()}
  }
 }
 StudioCaption {text:"Esencial"}
 RowLayout {
  Layout.fillWidth:true;spacing:8
  StudioButton {
   objectName:"quickPointerEdit"
   Layout.fillWidth:true
   text:panel.settings.visualizerPointerEditMode ? "Terminar ajuste con puntero" : "Ajustar figura con puntero"
   symbol:"pointer";kind:panel.settings.visualizerPointerEditMode ? "normal" : "primary"
   enabled:panel.settings.effectiveVisualizerEnabled
   onClicked:{const active=panel.settings.visualizerPointerEditMode;panel.selectShared();panel.settings.visualizerPointerEditMode=!active}
  }
 }
 Label {Layout.fillWidth:true;wrapMode:Text.WordWrap;font.pixelSize:11;color:panel.ui.muted
  text:panel.settings.effectiveVisualizerEnabled ? "Mueve, gira o cambia el tamaño de la figura directamente sobre el escritorio. Mayús + arrastre gira; la esquina ↘ ajusta ancho y alto." : "El visualizador está oculto en este fondo. Actívalo en «Audio global» para ajustarlo con el puntero."}
 function openLayerMenu(id,anchor){
  // Use a stable visual parent: pending edits can rebuild the row delegates.
  const at=anchor.mapToItem(panel,0,anchor.height)
  finish()
  if(!document || !document.layers.some(layer=>layer.id===id))return
  menuId=id;menuName=Layers.findV2(document,id).name;menuOwner=String(controller.activeManagedProfileId || "");menuDocument=JSON.stringify(document);layerActionMessage=""
  layerMenu.popup(panel,at.x,at.y)
 }
 function deleteMenuLayer(){
  if(!canDeleteMenuLayer){layerActionMessage=deleteReason;return false}
  const target=menuId,wasShared=sharedSelected,next=currentId===target ? "main" : currentId
  finish()
  if(!canDeleteMenuLayer){layerActionMessage=deleteReason;return false}
  controller.removeLayer(target)
  if(document.layers.some(layer=>layer.id===target))return false
  if(wasShared)selectShared();else select(next)
  return true
 }
 property bool resetPending:false
 property string resetId:"main"
 function finish(){forceActiveFocus();controller.finishPendingInputs();controller.endTransaction();settings.visualizerPointerEditMode=false}
 function select(id){finish();sharedSelected=false;selectedId=id;resetPending=false}
 function selectShared(){finish();sharedSelected=true;resetPending=false}
 function add(duplicate){finish();const id=controller.addLayer(duplicate ? currentId : "");if(id)select(id)}
 function changeType(type){finish();controller.setLayerType(currentId,type)}
 function reorder(id,index){finish();const from=document.order.indexOf(id),target=Math.max(0,Math.min(document.order.length-1,index));if(from<0)return;controller.beginTransaction();for(let n=0;n<Math.abs(target-from);n++)controller.moveLayer(id,target>from ? 1 : -1);controller.endTransaction()}
 onCurrentIdChanged:controller.endTransaction()
 GridLayout {
  Layout.fillWidth:true;columns:width>=720 ? 2 : 1;columnSpacing:18;rowSpacing:14
  ColumnLayout {
   id:list;Layout.fillWidth:panel.width<720;Layout.preferredWidth:panel.width>=720 ? 220 : -1;Layout.maximumWidth:panel.width>=720 ? 240 : Infinity;Layout.alignment:Qt.AlignTop
   RowLayout {Layout.fillWidth:true
    StudioIcon {name:"layers";size:17;color:panel.ui.accent;visible:!panel.ui.legacy}
    Label {Layout.fillWidth:true;text:"Capas · "+(panel.document ? panel.document.layers.length : 0)+"/4";color:panel.ui.legacy ? "#cda1b2" : panel.ui.strong;font.pixelSize:15;font.bold:true}
    StudioToolButton {objectName:"addLayer";text:"+";Accessible.name:"Añadir capa";enabled:panel.document && panel.document.layers.length<4;onClicked:panel.add(false);ToolTip.visible:hovered;ToolTip.text:"Añadir capa"}
   }
   StudioButton {Layout.fillWidth:true;objectName:"selectSharedGeometry";text:"Figura compartida";symbol:"shape";checkable:true;checked:panel.sharedSelected;onClicked:panel.selectShared()}
   RowLayout {visible:panel.width<720 && panel.ui.legacy;Layout.fillWidth:true
    StudioCombo {Layout.fillWidth:true;objectName:"compactLayerSelector";model:["Figura compartida"].concat(panel.document ? panel.document.order.map((id,i)=>(i+1)+" · "+Layers.findV2(panel.document,id).name) : []);currentIndex:panel.sharedSelected ? 0 : panel.document ? panel.document.order.indexOf(panel.currentId)+1 : 0;onActivated:index=>{if(index===0)panel.selectShared();else panel.select(panel.document.order[index-1])}}
    StudioToolButton {visible:!panel.sharedSelected;text:panel.selectedLayer.enabled ? "◉" : "○";Accessible.name:"Visibilidad de capa seleccionada";onClicked:panel.controller.setLayerEnabled(panel.currentId,!panel.selectedLayer.enabled)}
    StudioToolButton {id:compactLayerMenuButton;objectName:"compactLayerMenuButton";visible:!panel.sharedSelected;text:"⋯";Accessible.name:"Opciones de capa seleccionada";onClicked:panel.openLayerMenu(panel.currentId,compactLayerMenuButton)}
   }
   ColumnLayout {visible:panel.width>=720 || !panel.ui.legacy;Layout.fillWidth:true;spacing:5
    Repeater {model:panel.document ? panel.document.order : []
     delegate:Rectangle {
      id:row
      required property string modelData
      required property int index
      readonly property var details:Layers.findV2(panel.document,modelData) || Layers.layerV2(modelData)
      readonly property bool current:!panel.sharedSelected && panel.currentId===modelData
      Layout.fillWidth:true;implicitHeight:56;radius:panel.ui.legacy ? 6 : 10
      color:panel.ui.legacy ? (row.current ? "#3d2832" : "#262127") : row.current ? panel.ui.selected : rowMouse.containsMouse ? panel.ui.hover : panel.ui.surface
      border.color:panel.ui.legacy ? (row.current ? "#a15a70" : "#48343f") : row.current ? panel.ui.accent : panel.ui.border
      opacity:row.details.enabled || row.current ? 1 : .7
      Behavior on color {enabled:!panel.ui.legacy;ColorAnimation {duration:S.fast}}
      MouseArea {id:rowMouse;anchors.fill:parent;hoverEnabled:true;acceptedButtons:Qt.LeftButton|Qt.RightButton;cursorShape:Qt.PointingHandCursor
       property real pressY:0
       onPressed:mouse=>{pressY=mapToItem(list,mouse.x,mouse.y).y;if(mouse.button===Qt.RightButton){panel.openLayerMenu(row.modelData,row)}else panel.select(row.modelData)}
       onReleased:mouse=>{if(mouse.button!==Qt.LeftButton)return;const delta=mapToItem(list,mouse.x,mouse.y).y-pressY;if(Math.abs(delta)>22)panel.reorder(row.modelData,row.index+Math.round(delta/63))}
      }
      RowLayout {anchors.fill:parent;anchors.margins:7;spacing:5
       Rectangle {visible:!panel.ui.legacy;Layout.preferredWidth:3;Layout.fillHeight:true;Layout.topMargin:6;Layout.bottomMargin:6;radius:1.5;color:row.current ? panel.ui.accent : "transparent"}
       Text {Layout.preferredWidth:14;Layout.fillHeight:true;text:panel.ui.legacy ? "≡" : "";color:"#b18899";verticalAlignment:Text.AlignVCenter
        StudioIcon {anchors.centerIn:parent;visible:!panel.ui.legacy;name:"grip";size:16;color:panel.ui.faint}
        MouseArea {anchors.fill:parent;cursorShape:Qt.SizeVerCursor;property real origin:0;onPressed:mouse=>{origin=mapToItem(list,mouse.x,mouse.y).y};onReleased:mouse=>{const delta=mapToItem(list,mouse.x,mouse.y).y-origin;panel.reorder(row.modelData,row.index+Math.round(delta/63))}}
       }
       Rectangle {
        visible:!panel.ui.legacy
        Layout.preferredWidth:30;Layout.preferredHeight:30;radius:8
        color:row.details.common.color;border.color:Qt.lighter(row.details.common.color,1.4)
        StudioIcon {anchors.centerIn:parent;name:panel.typeSymbols[row.details.type] || "wave";size:17;color:"#ffffff"}
       }
       StudioButton {Layout.fillWidth:true;Layout.minimumWidth:36;implicitWidth:80;objectName:"selectLayer_"+row.modelData;kind:"ghost";alignLeft:true;text:(row.index+1)+" · "+row.details.name+(row.modelData==="main" ? (panel.ui.legacy ? " ◇" : row.details.name==="Principal" ? "" : " · principal") : "");onClicked:panel.select(row.modelData);Accessible.name:"Seleccionar "+row.details.name
        ToolTip.visible:hovered;ToolTip.text:({bars:"Barras",waves:"Ondas",particles:"Partículas"})[row.details.type]+" · "+(row.details.geometry.inherited ? "compartida" : "propia")+" · arrastra el borde de la fila para ordenar"
        Keys.onUpPressed:event=>{if(event.modifiers & Qt.AltModifier){panel.reorder(row.modelData,row.index-1);event.accepted=true}else event.accepted=false}
        Keys.onDownPressed:event=>{if(event.modifiers & Qt.AltModifier){panel.reorder(row.modelData,row.index+1);event.accepted=true}else event.accepted=false}
       }
       StudioToolButton {objectName:"visibility_"+row.modelData;text:row.details.enabled ? "◉" : "○";Accessible.name:(row.details.enabled ? "Ocultar " : "Mostrar ")+row.details.name;ToolTip.visible:hovered;ToolTip.text:row.details.enabled ? "Visible" : "Oculta";onClicked:panel.controller.setLayerEnabled(row.modelData,!row.details.enabled)}
       StudioToolButton {id:rowMenuButton;objectName:"layerMenuButton_"+row.modelData;text:"⋯";Accessible.name:"Opciones de "+row.details.name;onClicked:panel.openLayerMenu(row.modelData,rowMenuButton)}
      }
     }
    }
   }
   Label {Layout.fillWidth:true;visible:panel.layerActionMessage!=="";text:panel.layerActionMessage;wrapMode:Text.WordWrap;color:"#e6a9bd";font.pixelSize:12}
   Label {visible:panel.width>=720 || !panel.ui.legacy;Layout.fillWidth:true;color:panel.ui.legacy ? "#ad95a3" : panel.ui.faint;font.pixelSize:11;wrapMode:Text.WordWrap;text:panel.ui.legacy ? "Orden: fondo → frente. Arrastra el borde de una fila o usa ⋯ / Alt+↑↓. ◇ Principal protegida." : "Orden: fondo → frente. Arrastra el asa de una fila o usa ⋯ / Alt+↑↓. La capa Principal no se puede eliminar."}
   StudioButton {visible:panel.document && panel.document.legacy && !!panel.document.legacy.particles;Layout.fillWidth:true;text:"Recuperar partículas anteriores";enabled:panel.document && panel.document.layers.length<4;onClicked:{panel.finish();const id=panel.controller.importLegacyParticles();if(id)panel.select(id)}}
  }
  ColumnLayout {Layout.fillWidth:true;Layout.minimumWidth:0;Layout.alignment:Qt.AlignTop
   Label {Layout.fillWidth:true;visible:panel.controller.error!=="" || !!panel.controller.resolution.error;color:"#ecb0c2";wrapMode:Text.WordWrap;text:panel.controller.error || panel.controller.resolution.error}
   Loader {id:inspector;enabled:panel.document!==null;Layout.fillWidth:true;sourceComponent:panel.sharedSelected ? sharedInspector : layerInspector}
   ColumnLayout {Layout.fillWidth:true;visible:panel.resetPending
    Label {Layout.fillWidth:true;wrapMode:Text.WordWrap;color:"#e3a8ba";text:"Restablecer apariencia, transformaciones y animación del tipo actual. Se conservan geometría, recortes y ajustes de los otros tipos."}
    Flow {Layout.fillWidth:true;spacing:6;StudioButton {text:"Restablecer capa";onClicked:{panel.controller.resetLayer(panel.resetId);panel.resetPending=false}}StudioButton {text:"Cancelar";onClicked:panel.resetPending=false}}
   }
  }
 }
 Component {id:sharedInspector;ColumnLayout {Layout.fillWidth:true
  Label {Layout.fillWidth:true;text:"Figura compartida";font.pixelSize:18;font.bold:true;color:panel.ui.legacy ? "#eadce4" : panel.ui.strong}
  Label {Layout.fillWidth:true;visible:!panel.ui.legacy;wrapMode:Text.WordWrap;font.pixelSize:11;color:panel.ui.muted;text:"La forma común que usan todas las capas sin geometría propia."}
  LayerGeometryPanel {id:sharedGeometry;Layout.fillWidth:true;controller:panel.controller;settings:panel.settings;shared:true;selectedVertex:panel.sharedPointSelection;showPoints:panel.sharedPointsVisible
   onPointSelected:index=>panel.sharedPointSelection=index
   onShowPointsChanged:panel.sharedPointsVisible=showPoints
   Connections {target:panel;function onSharedPointSelectionChanged(){if(sharedGeometry.selectedVertex!==panel.sharedPointSelection)sharedGeometry.selectedVertex=panel.sharedPointSelection}function onSharedPointsVisibleChanged(){if(sharedGeometry.showPoints!==panel.sharedPointsVisible)sharedGeometry.showPoints=panel.sharedPointsVisible}}
  }
 }}
 Component {id:layerInspector;StudioLayerInspector {Layout.fillWidth:true;controller:panel.controller;settings:panel.settings;layerData:panel.selectedLayer;onEditSharedRequested:panel.selectShared()}}
 readonly property StudioMenu actionsMenu:layerMenu
 readonly property QtObject menuHost:QtObject {
  readonly property StudioMenu actions:StudioMenu {
  id:layerMenu;objectName:"layerActionsMenu"
  width:Math.min(280,Math.max(180,panel.width-12))
  height:Math.min(implicitHeight,panel.hostWindow ? Math.max(100,panel.hostWindow.height-16) : implicitHeight)
  contentItem:ListView {implicitHeight:contentHeight;model:layerMenu.contentModel;currentIndex:layerMenu.currentIndex;interactive:contentHeight>height;clip:true;ScrollIndicator.vertical:ScrollIndicator {}}
  StudioMenuItem {text:"Capa: "+panel.menuName;enabled:false}
  StudioMenuItem {objectName:"deleteLayerAction";text:"Eliminar capa";enabled:panel.canDeleteMenuLayer;onTriggered:panel.deleteMenuLayer()}
  StudioMenuItem {
   objectName:"deleteLayerReason";visible:!panel.canDeleteMenuLayer;enabled:false
   height:visible ? implicitHeight : 0
   implicitHeight:Math.max(36,contentItem.implicitHeight+12)
   contentItem:Text {width:layerMenu.width-26;text:panel.deleteReason;color:"#c7a5b3";font.pixelSize:11;wrapMode:Text.WordWrap}
  }
  MenuSeparator {}
  StudioMenuItem {text:"Duplicar capa";enabled:panel.menuTargetCurrent && panel.document.layers.length<4;onTriggered:{panel.select(panel.menuId);panel.add(true)}}
  StudioMenuItem {text:"Hacia el fondo";enabled:panel.menuTargetCurrent && panel.document.order.indexOf(panel.menuId)>0;onTriggered:panel.reorder(panel.menuId,panel.document.order.indexOf(panel.menuId)-1)}
  StudioMenuItem {text:"Hacia el frente";enabled:panel.menuTargetCurrent && panel.document.order.indexOf(panel.menuId)<panel.document.order.length-1;onTriggered:panel.reorder(panel.menuId,panel.document.order.indexOf(panel.menuId)+1)}
  StudioMenuItem {text:"Restablecer apariencia…";enabled:panel.menuTargetCurrent;onTriggered:{panel.select(panel.menuId);panel.resetId=panel.menuId;panel.resetPending=true}}
  }
 }
}
