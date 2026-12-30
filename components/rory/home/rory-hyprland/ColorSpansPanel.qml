pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "PathCuts.js" as Cuts
import "LayerGeometry.js" as Geometry
import "GeometryEngine.js" as Engine
import "AudioLayers.js" as Layers
import "BarAppearance.js" as Appearance
// Painted colour spans. Same path, indices and handles as the cut editor (CutPreview): spans are
// stored as path fractions, so they keep their relative place when the bar count changes.
// On full screen edges a span may be bound to one side; its limits are then relative to that side.
ColumnLayout {
 id:panel
 required property var controller
 required property var settings
 required property var layerData
 property int activeSpan:-1
 property real selectionStart:0
 property real selectionLength:.25
 property string newSide:""
 property real zoom:1
 readonly property var spans:layerData.colorSpans || []
 readonly property var span:spans[activeSpan] || null
 readonly property var pathSettings:Geometry.resolve(settings,layerData.geometry)
 readonly property bool roundPath:!Layers.followsLine(settings,layerData) && (pathSettings.visualizerGeometry==="circle" || pathSettings.visualizerGeometry==="ellipse")
 readonly property string side:span ? span.side : newSide
 readonly property var sides:preview.line ? Engine.linearSides(settings.visualizerLinear) : []
 readonly property bool degrees:roundPath && !side
 readonly property real units:degrees ? 360 : 100
 readonly property string suffix:degrees ? "°" : "%"
 readonly property int count:preview.count
 readonly property var sideNames:({top:"Borde superior",right:"Borde derecho",bottom:"Borde inferior",left:"Borde izquierdo"})
 readonly property var groupNames:({fill:"Relleno",stroke:"Contorno",strokeWidth:"Grosor del contorno",opacity:"Opacidad",color:"Color (uniforme, aleatorio, paleta, degradado…)",neon:"Neón",tilt:"Inclinación"})
 readonly property string contextId:layerData.id
 onContextIdChanged:{activeSpan=-1;newSide="";controller.endTransaction()}
 onVisibleChanged:if(!visible)controller.endTransaction()
 // Read the list directly: inside this handler the `span` binding may still hold the old object.
 onSpansChanged:{if(activeSpan>=spans.length)activeSpan=-1;if(spans[activeSpan])syncSelection(spans[activeSpan])}
 // Path fraction window of a side (whole path when no side applies on this geometry).
 function frame(name){return Appearance.sideRange(preview.sourcePoints,name,count) || {start:0,length:1}}
 function toLocal(start,length){const f=frame(side),s=Math.max(0,Math.min(.9999,f.length<1 ? Cuts.wrap(start-f.start)/f.length : start));return {start:s,length:Math.max(0,Math.min(f.length<1 ? 1-s : 1,length/f.length))}}
 readonly property var local:toLocal(selectionStart,selectionLength)
 function syncSelection(item){const g=Appearance.spanRange(item,preview.sourcePoints,count);selectionStart=g.start;selectionLength=g.length}
 function copySpans(){return Layers.copy(spans)}
 function store(list,index){controller.setColorSpans(layerData.id,list);activeSpan=index}
 function setGlobal(start,length){
  selectionStart=Cuts.wrap(start);selectionLength=Math.max(0,Math.min(1,length))
  if(!span)return
  const l=toLocal(selectionStart,selectionLength),list=copySpans();list[activeSpan].start=l.start;list[activeSpan].length=l.length;controller.setColorSpans(layerData.id,list)
 }
 function setLocal(start,length){const f=frame(side);setGlobal(f.start+Cuts.wrap(start)*f.length,Math.min(1,length)*f.length)}
 function select(index){forceActiveFocus();controller.endTransaction();activeSpan=index;if(spans[index])syncSelection(spans[index])}
 function create(){
  forceActiveFocus();controller.endTransaction()
  const l=toLocal(selectionStart,selectionLength),item=Appearance.newSpan(l.start,l.length,"Tramo "+(spans.length+1))
  item.side=newSide;item.appearance.color.uniform=layerData.common.color
  const list=copySpans();list.unshift(item);store(list,0)
 }
 function update(key,value){if(!span)return;const list=copySpans();list[activeSpan][key]=value;controller.setColorSpans(layerData.id,list)}
 function duplicate(){if(!span)return;const list=copySpans(),item=Layers.copy(span);item.id=Appearance.newSpan(0,0).id;item.name=span.name+" (copia)";list.splice(activeSpan+1,0,item);store(list,activeSpan+1)}
 function remove(){if(!span)return;const list=copySpans();list.splice(activeSpan,1);store(list,-1)}
 function move(delta){const j=activeSpan+delta;if(!span || j<0 || j>=spans.length)return;const list=copySpans(),item=list.splice(activeSpan,1)[0];list.splice(j,0,item);store(list,j)}
 function resetLook(){if(!span)return;const list=copySpans(),fresh=Appearance.defaults();fresh.color.uniform=layerData.common.color;list[activeSpan].appearance=fresh;list[activeSpan].overrides=[];controller.setColorSpans(layerData.id,list)}
 function toggleGroup(group,on){if(!span)return;const list=copySpans(),o=list[activeSpan].overrides.filter(g=>g!==group);if(on)o.push(group);list[activeSpan].overrides=o;controller.setColorSpans(layerData.id,list)}
 function chooseSide(name){
  if(!span){newSide=name;const f=frame(name);selectionStart=f.start;selectionLength=f.length;return}
  const g=Appearance.spanRange(span,preview.sourcePoints,count),list=copySpans()
  list[activeSpan].side=name
  if(name){list[activeSpan].start=0;list[activeSpan].length=1}else{list[activeSpan].start=g.start;list[activeSpan].length=g.length}
  controller.setColorSpans(layerData.id,list)
 }
 readonly property var paintColors:{
  const look={appearance:layerData.appearance,colorSpans:spans,color:layerData.common.color}
  return Appearance.styled(look) ? Appearance.previewColors(Appearance.compile(look,count,preview.sourcePoints,null,{interval:0,beat:0})) : null
 }

 Label {Layout.fillWidth:true;color:"#b7a6b0";wrapMode:Text.WordWrap;font.pixelSize:11
  text:"Pinta partes de la capa con su propia apariencia. Selecciona barras (Mayús amplía), arrastra I/F para los extremos. El primer tramo de la lista tiene prioridad; los recortes siempre prevalecen y pintar no cambia alturas, posiciones ni frecuencias. «Inclinación» inclina sólo las barras del tramo."}
 CutPreview {id:preview;objectName:"spanPreview";Layout.fillWidth:true;settings:panel.pathSettings;sourceSettings:panel.settings;layerData:panel.layerData;controller:panel.controller
  activeInterval:panel.activeSpan;selectionStart:panel.selectionStart;selectionLength:panel.selectionLength;zoom:panel.zoom;paintColors:panel.paintColors
  handleIntervals:panel.spans.map(item=>Object.assign(Appearance.spanRange(item,preview.sourcePoints,panel.count),{visible:item.enabled}))
  onIntervalChosen:index=>panel.select(index)
  onRangeEdited:(start,length)=>panel.setGlobal(start,length)
  onBarSelected:(index,extend)=>{panel.forceActiveFocus();panel.activeSpan=-1;if(extend){const first=Math.round(panel.selectionStart*panel.count);panel.setGlobal(Math.min(first,index)/panel.count,(Math.abs(first-index)+1)/panel.count)}else panel.setGlobal(index/panel.count,1/panel.count)}
 }
 RowLayout {Layout.fillWidth:true;visible:panel.sides.length>0
  Label {text:"Recorrido";color:"#ded5da"}
  StudioCombo {objectName:"spanSide";Layout.fillWidth:true;model:["Todos los bordes activos"].concat(panel.sides.map(s=>panel.sideNames[s]));currentIndex:Math.max(0,panel.sides.indexOf(panel.side)+1);onActivated:index=>panel.chooseSide(index===0 ? "" : panel.sides[index-1])}
 }
 Label {Layout.fillWidth:true;color:"#dec2cc";wrapMode:Text.WordWrap;font.pixelSize:12
  text:"Barras "+(Math.floor(panel.selectionStart*panel.count)+1)+" → "+(Math.floor(Cuts.wrap(panel.selectionStart+Math.max(0,panel.selectionLength-1e-9))*panel.count)+1)+" de "+panel.count+(panel.side ? " · valores relativos al "+panel.sideNames[panel.side].toLowerCase() : "")}
 GridLayout {Layout.fillWidth:true;columns:width<560 ? 1 : 2;columnSpacing:12
  VisualizerSlider {objectName:"spanStart";Layout.fillWidth:true;controller:panel.controller;label:"Inicio";explanation:"";from:0;to:panel.units;decimals:2;suffix:panel.suffix;value:panel.local.start*panel.units;onValueEdited:v=>panel.setLocal(v/panel.units,panel.local.length)}
  VisualizerSlider {objectName:"spanLength";Layout.fillWidth:true;controller:panel.controller;label:"Longitud";explanation:"";from:0;to:panel.units;decimals:2;suffix:panel.suffix;value:panel.local.length*panel.units;onValueEdited:v=>panel.setLocal(panel.local.start,v/panel.units)}
  VisualizerSlider {Layout.fillWidth:true;controller:panel.controller;label:"Zoom de edición";explanation:"Sólo afecta esta vista.";from:1;to:6;decimals:2;value:panel.zoom;suffix:"×";onValueEdited:v=>panel.zoom=v}
 }
 RowLayout {Layout.fillWidth:true
  StudioCombo {objectName:"spanSelector";Layout.fillWidth:true;model:["Nueva selección"].concat(panel.spans.map((item,i)=>(i+1)+" · "+item.name+(item.enabled ? "" : " · desactivado")+(item.side ? " · "+panel.sideNames[item.side] : "")));currentIndex:panel.activeSpan+1
   onActivated:index=>{if(index===0){panel.forceActiveFocus();panel.activeSpan=-1}else panel.select(index-1)}}
 }
 Flow {Layout.fillWidth:true;spacing:6
  StudioButton {objectName:"spanCreate";text:"Crear tramo con la selección";visible:!panel.span;onClicked:panel.create()}
  StudioButton {text:"Duplicar";visible:!!panel.span;onClicked:panel.duplicate()}
  StudioButton {text:"Eliminar";visible:!!panel.span;onClicked:panel.remove()}
  StudioButton {text:"Más prioridad";visible:!!panel.span;enabled:panel.activeSpan>0;onClicked:panel.move(-1)}
  StudioButton {text:"Menos prioridad";visible:!!panel.span;enabled:panel.activeSpan<panel.spans.length-1;onClicked:panel.move(1)}
  StudioButton {text:"Restablecer apariencia";visible:!!panel.span;onClicked:panel.resetLook()}
  StudioButton {text:"Ajustar vista";onClicked:{panel.zoom=1;preview.panX=0;preview.panY=0}}
 }
 ColumnLayout {Layout.fillWidth:true;visible:!!panel.span
  RowLayout {Layout.fillWidth:true
   StudioField {id:nameField;objectName:"spanName";Layout.fillWidth:true;maximumLength:80;text:panel.span ? panel.span.name : "";Accessible.name:"Nombre del tramo";onEditingFinished:if(panel.span && text!==panel.span.name)panel.update("name",text)}
   StudioToggle {objectName:"spanEnabled";text:"Activo";Layout.fillWidth:false;checked:!!panel.span && panel.span.enabled;onToggled:panel.update("enabled",checked)}
  }
  Label {Layout.fillWidth:true;color:"#b7a6b0";font.pixelSize:11;wrapMode:Text.WordWrap;text:"Lo que no personalices se hereda de la capa."}
  Repeater {model:Appearance.groups()
   delegate:ColumnLayout {id:groupRow;required property string modelData;Layout.fillWidth:true
    readonly property bool custom:!!panel.span && panel.span.overrides.indexOf(modelData)>=0
    StudioToggle {objectName:"spanOverride_"+groupRow.modelData;text:"Personalizar · "+panel.groupNames[groupRow.modelData];checked:groupRow.custom;onToggled:panel.toggleGroup(groupRow.modelData,checked)}
    Loader {Layout.fillWidth:true;Layout.leftMargin:14;active:groupRow.custom;visible:active
     sourceComponent:BarAppearanceEditor {controller:panel.controller;layerData:panel.layerData;span:panel.activeSpan;part:groupRow.modelData}}
   }
  }
 }
}
