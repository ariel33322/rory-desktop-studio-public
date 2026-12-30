pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
// List of colours (palette) or colour stops with positions (gradients, intensity scales).
// Edits always emit the whole new list; the owner stores it through the history controller.
ColumnLayout {
 id:control
 required property var controller
 required property var stops
 property bool positions:false
 property string positionLabel:"Posición"
 property string contextKey:""
 property int selected:0
 signal stopsEdited(var list)
 readonly property var current:stops[Math.min(selected,stops.length-1)] || {color:"#ffffff",pos:0}
 onContextKeyChanged:selected=0
 onStopsChanged:if(selected>=stops.length)selected=Math.max(0,stops.length-1)
 function copy(){return stops.map(stop=>({color:stop.color,pos:stop.pos}))}
 function emit(list,index){selected=Math.max(0,Math.min(list.length-1,index));stopsEdited(list)}
 function add(){
  const list=copy(),i=Math.min(selected,list.length-1),next=list[i+1]
  list.splice(i+1,0,{color:list[i].color,pos:next ? (list[i].pos+next.pos)/2 : Math.min(1,list[i].pos)})
  emit(list,i+1)
 }
 function remove(){if(stops.length<2)return;const list=copy();list.splice(selected,1);emit(list,selected-1)}
 // Palettes reorder whole entries; gradients keep positions sorted and swap colours instead.
 function move(delta){
  const list=copy(),i=selected,j=i+delta;if(j<0 || j>=list.length)return
  if(positions){const c=list[i].color;list[i].color=list[j].color;list[j].color=c}
  else{const item=list.splice(i,1)[0];list.splice(j,0,item)}
  emit(list,j)
 }
 function setColor(color){const list=copy();list[selected].color=color;stopsEdited(list)}
 function setPos(pos){const list=copy(),item=list[selected];item.pos=pos;list.sort((a,b)=>a.pos-b.pos);emit(list,list.indexOf(item))}
 Flow {Layout.fillWidth:true;spacing:5
  Repeater {model:control.stops
   delegate:Rectangle {required property var modelData;required property int index
    width:26;height:26;radius:6;color:modelData.color;border.width:index===control.selected ? 3 : 1;border.color:index===control.selected ? "#fff0f4" : "#6d5562"
    Accessible.name:"Color "+(index+1)
    MouseArea {anchors.fill:parent;onClicked:control.selected=parent.index}
   }
  }
 }
 Flow {Layout.fillWidth:true;spacing:6
  StudioButton {text:"Añadir";onClicked:control.add()}
  StudioButton {text:"Eliminar";enabled:control.stops.length>1;onClicked:control.remove()}
  StudioToolButton {text:"◀";Accessible.name:"Mover antes";enabled:control.selected>0;onClicked:control.move(-1)}
  StudioToolButton {text:"▶";Accessible.name:"Mover después";enabled:control.selected<control.stops.length-1;onClicked:control.move(1)}
 }
 Label {Layout.fillWidth:true;color:"#b7a6b0";font.pixelSize:11;wrapMode:Text.WordWrap;text:"Color "+(control.selected+1)+" de "+control.stops.length+(control.positions ? " · posición "+Math.round(control.current.pos*100)+" %" : "")}
 StudioColorEditor {Layout.fillWidth:true;controller:control.controller;showRgb:true;contextKey:control.contextKey+"/"+control.selected;value:control.current.color;onColorEdited:color=>control.setColor(color)}
 VisualizerSlider {visible:control.positions;Layout.fillWidth:true;controller:control.controller;label:control.positionLabel;explanation:"";from:0;to:100;decimals:0;suffix:" %";value:control.current.pos*100;onValueEdited:v=>control.setPos(v/100)}
}
