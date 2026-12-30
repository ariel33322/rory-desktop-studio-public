pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
ColumnLayout {
 id: panel
 required property var controller
 required property var layerData
 readonly property var waves:layerData.params.waves
 readonly property string style:layerData.styles.waves
 readonly property string mode:waves.mode
 // Names of the shared "echoes" and "spread" values in each composite effect.
 readonly property var effect:({
  aurora:{echoes:"Cortinas",from:1,to:5,spread:"Altura de las cortinas",speed:true,spectrum:true},
  trails:{echoes:"Número de estelas",from:1,to:8,spread:"Distancia que recorren",speed:true,spectrum:true},
  shock:{echoes:"Anillos a la vez",from:1,to:8,spread:"Alcance del pulso",speed:true,spectrum:true},
  helix:{echoes:"Cintas",from:2,to:6,spread:"Apertura con el sonido",speed:true,spectrum:true,cycles:true}
 })[style] || null
 readonly property bool usesSpectrum:effect ? effect.spectrum : mode==="spectral" || style==="fluid"

 StudioCombo {Layout.fillWidth:true;model:["Hacia fuera","Hacia dentro"];currentIndex:panel.waves.direction===-1 ? 1 : 0;onActivated:index=>panel.controller.editParam(panel.layerData.id,"waves","direction",index===1 ? -1 : 1)}
 LayerParamsPanel {
  controller:panel.controller;layerData:panel.layerData;kind:"waves"
  specs:(panel.effect ? [{key:"echoes",label:panel.effect.echoes,from:panel.effect.from,to:panel.effect.to,decimals:0},
     {key:"spread",label:panel.effect.spread,from:0,to:160,suffix:"px"}] : [])
   .concat([{key:"amplitude",label:"Amplitud",from:0,to:120,suffix:"px"},{key:"thickness",label:"Grosor",from:0.5,to:12,suffix:"px"}])
   .concat(panel.effect || panel.mode!=="spectral" ? [{key:"speed",label:"Velocidad",from:0,to:5,decimals:2}] : [])
   .concat(panel.style==="helix" || !panel.effect && panel.mode==="continuous" ? [{key:"cycles",label:"Ondulaciones",from:1,to:16,decimals:0}] : [])
   .concat(panel.usesSpectrum ? [{key:"spatial",label:"Suavizado espacial",from:0,to:4,decimals:0}] : [])
   .concat(panel.effect ? [] : [{key:"fill",label:"Relleno",from:0,to:100,suffix:"%"}])
 }
 StudioToggle {
  objectName:"waves_mirror";visible:panel.usesSpectrum;text:"Espectro simétrico"
  checked:panel.waves.mirror
  onToggled:panel.controller.editParam(panel.layerData.id,"waves","mirror",checked)
 }
 StudioToggle {
  objectName:"waves_accentEnabled";text:"Segundo color"
  checked:panel.waves.accentEnabled
  onToggled:panel.controller.editParam(panel.layerData.id,"waves","accentEnabled",checked)
 }
 StudioColorEditor {
  objectName:"waves_accent";Layout.fillWidth:true;visible:panel.waves.accentEnabled
  controller:panel.controller;contextKey:panel.layerData.id+":accent";value:panel.waves.accent
  onColorEdited:color=>panel.controller.editParam(panel.layerData.id,"waves","accent",color)
 }
}
