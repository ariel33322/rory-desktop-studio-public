pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "Representation.js" as Styles
import "VisualizerLooks.js" as Looks
import "StudioStyle.js" as S
ColumnLayout {
 id:panel
 required property var controller
 required property var layerData
 readonly property var ui:S.of(palette)
 readonly property var typeNames:({bars:"Barras",waves:"Ondas",particles:"Partículas"})
 readonly property var catalog:Styles.catalog().concat(Styles.particleCatalog()).map(entry=>({id:entry.id,type:entry.type,name:entry.label,label:typeNames[entry.type]+" · "+entry.label}))
 readonly property string currentType:layerData.type
 readonly property string currentStyle:layerData.type==="particles" ? layerData.params.particles.mode : layerData.styles ? layerData.styles[layerData.type] || "" : ""
 function previewLayers(id){return [Looks.layerFor(id)]}
 // Engine whose styles the gallery shows. It follows the layer until another tab is opened.
 property string shownType:currentType
 onCurrentTypeChanged:shownType=currentType
 function choose(entry){
  if(!entry || (entry.type===currentType && entry.id===currentStyle))return
  panel.forceActiveFocus();controller.endTransaction();controller.beginTransaction()
  if(entry.type==="particles"){controller.setLayerType(layerData.id,"particles");controller.editParam(layerData.id,"particles","mode",entry.id)}
  else controller.setLayerStyle(layerData.id,entry.id)
  controller.endTransaction()
 }
 StudioSection {objectName:"layerStyleSection";title:"Efecto";expanded:true;symbol:"layers";summary:"Barras, ondas o partículas: pasa el cursor para ver cada uno en movimiento"
  RowLayout {Layout.fillWidth:true;spacing:6
   Repeater {model:[{type:"bars",symbol:"wave"},{type:"waves",symbol:"waves"},{type:"particles",symbol:"particles"}]
    delegate:StudioButton {required property var modelData;objectName:"effectTab_"+modelData.type;Layout.fillWidth:true;implicitWidth:60;text:panel.typeNames[modelData.type];symbol:modelData.symbol;checked:panel.shownType===modelData.type;onClicked:panel.shownType=modelData.type}
   }
  }
  GridLayout {
   id:gallery;objectName:"effectGallery";Layout.fillWidth:true;columnSpacing:8;rowSpacing:8
   columns:Math.max(2,Math.floor((width+8)/116))
   Repeater {
    model:panel.catalog.filter(entry=>entry.type===panel.shownType)
    delegate:VisualizerEffectCard {
     required property var modelData
     objectName:"effect_"+modelData.id;Layout.fillWidth:true;Layout.preferredWidth:1
     label:modelData.name;layers:panel.previewLayers(modelData.id);tint:panel.layerData.common.color
     selected:panel.currentStyle===modelData.id && panel.currentType===modelData.type
     onClicked:panel.choose(modelData)
    }
   }
  }
  StudioCombo {
   id:selector;objectName:"representationStyle";Layout.fillWidth:true
   model:panel.catalog.map(entry=>entry.label)
   currentIndex:panel.catalog.findIndex(entry=>entry.type===panel.currentType && entry.id===panel.currentStyle)
   onActivated:index=>{panel.choose(panel.catalog[index]);selector.forceActiveFocus()}
  }
  Label {Layout.fillWidth:true;text:"Cada efecto recuerda sus propios ajustes en esta capa.";color:panel.ui.muted;wrapMode:Text.WordWrap;font.pixelSize:11}
  LayerParamsPanel {controller:panel.controller;layerData:panel.layerData;kind:panel.currentType
   specs:panel.currentType==="particles" ? [] : [{key:"density",label:"Densidad",from:5,to:100,suffix:"%"}].concat(
    panel.currentStyle==="rounded" ? [{key:"rounding",label:"Redondeo",from:0,to:100,suffix:"%"}] :
    panel.currentStyle==="segmented" ? [{key:"segmentSize",label:"Largo de segmento",from:1,to:24,suffix:"px"},{key:"segmentGap",label:"Hueco entre segmentos",from:1,to:16,suffix:"px"}] :
    panel.currentStyle==="peaks" ? [{key:"peakDecay",label:"Caída de picos",from:1,to:200,suffix:"%/s"}] :
    panel.currentStyle==="fluid" ? [{key:"fluidness",label:"Fluidez",from:0,to:1,decimals:2}] : [])
  }
 }
}
