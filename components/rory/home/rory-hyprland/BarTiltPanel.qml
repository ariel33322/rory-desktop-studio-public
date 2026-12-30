pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "StudioStyle.js" as S
import "AudioLayers.js" as Layers
import "BarTilt.js" as Tilt
// Inclination of each bar and its growth mode, independent of the layer's rotation. With the base
// as pivot the bars keep their base points (distribution and position) and only lean.
ColumnLayout {
 id:panel
 required property var controller
 required property var settings
 required property var layerData
 objectName:"barTiltPanel"
 readonly property var ui:S.of(palette)
 readonly property bool line:Layers.followsLine(settings,layerData)
 readonly property var tilt:Tilt.normalize(layerData.tilt)
 readonly property int growth:tilt.bidirectional ? 2 : layerData.params.bars.direction===-1 ? 1 : 0
 readonly property bool spanTilts:(layerData.colorSpans || []).some(s=>s.enabled && s.overrides.indexOf("tilt")>=0)
 readonly property var pivots:["base","center","tip"]
 function edit(changes){controller.endTransaction();controller.editBarTilt(layerData.id,changes)}
 Layout.fillWidth:true
 spacing:8
 component Hint: Label {Layout.fillWidth:true;wrapMode:Text.WordWrap;color:panel.ui.legacy ? "#bca0ae" : panel.ui.muted;font.pixelSize:11}

 Label {Layout.fillWidth:true;text:"Dirección de crecimiento";color:panel.ui.legacy ? "#eedee7" : panel.ui.label;font.pixelSize:13}
 RowLayout {Layout.fillWidth:true;spacing:6
  StudioCombo {objectName:"barsDirection";Layout.fillWidth:true
   model:panel.line ? ["Crecen desde la línea base","Crecen hacia la línea base","Bidireccional (desde el centro de la banda)"] : ["Barras hacia fuera","Barras hacia dentro","Bidireccional (hacia fuera y hacia dentro)"]
   currentIndex:panel.growth
   onActivated:index=>panel.edit(index===2 ? {bidirectional:true} : {bidirectional:false,direction:index===1 ? -1 : 1})}
  StudioButton {objectName:"tiltResetGrowth";text:"Restablecer";enabled:panel.growth!==0;onClicked:panel.edit({bidirectional:false,direction:1})}
 }
 Hint {visible:panel.tilt.bidirectional;text:"Bidireccional: cada barra crece por igual a ambos lados de su base; la altura máxima es la longitud total de la barra."}
 RowLayout {Layout.fillWidth:true;spacing:6
  VisualizerSlider {objectName:"tiltAngle";Layout.fillWidth:true;controller:panel.controller;label:"Inclinación de las barras";explanation:"Independiente del giro de la capa. Valores positivos: sentido horario.";from:-180;to:180;decimals:1;suffix:"°";value:panel.tilt.angle;onValueEdited:v=>panel.controller.editBarTilt(panel.layerData.id,{angle:Math.max(-180,Math.min(180,v))})}
  StudioButton {objectName:"tiltResetAngle";Layout.alignment:Qt.AlignBottom;text:"0°";enabled:panel.tilt.angle!==0;onClicked:panel.edit({angle:0})}
 }
 Label {Layout.fillWidth:true;text:"Punto de giro";color:panel.ui.legacy ? "#eedee7" : panel.ui.label;font.pixelSize:13}
 RowLayout {Layout.fillWidth:true;spacing:6
  StudioCombo {objectName:"tiltPivot";Layout.fillWidth:true;model:["Base (las bases no se mueven)","Centro de la barra","Extremo de la barra"];currentIndex:Math.max(0,panel.pivots.indexOf(panel.tilt.pivot));onActivated:index=>panel.edit({pivot:panel.pivots[index]})}
  StudioButton {objectName:"tiltResetPivot";text:"Restablecer";enabled:panel.tilt.pivot!=="base";onClicked:panel.edit({pivot:"base"})}
 }
 Hint {text:panel.tilt.pivot==="base" ? "Con la base como punto de giro, la distribución y la posición de las bases no cambian." : "Con el centro o el extremo como punto de giro, la base se desplaza al inclinar (lo que se conserva es el centro o el extremo)."}
 StudioButton {objectName:"tiltResetAll";text:"Restablecer inclinación y crecimiento";enabled:!Tilt.isDefault(panel.tilt) || panel.growth!==0;onClicked:panel.edit({angle:0,pivot:"base",bidirectional:false,direction:1})}
 Hint {text:(panel.spanTilts ? "Hay tramos con inclinación propia: prevalecen sobre este valor en sus barras. " : "")+"Para inclinar sólo una parte, crea un tramo en «Tramos de color» y activa «Personalizar · Inclinación». Sobre el escritorio, arrastra el tirador redondo de la capa seleccionada (Mayús: pasos de 15°)."}
}
