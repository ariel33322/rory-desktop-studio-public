pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "StudioStyle.js" as S
import "AudioLayers.js" as Layers
import "GeometryEngine.js" as Engine
ColumnLayout {
 id:panel
 required property var controller
 required property var settings
 required property var layerData
 signal editSharedRequested()
 objectName:"layerInspector"
 readonly property var ui:S.of(palette)
 readonly property bool bars:layerData.type==="bars"
 // Full screen edges are anchored to the screen: position, rotation and normal offset do not apply.
 readonly property bool fullEdges:bars && Layers.followsLine(settings,layerData) && Engine.linearSides(settings.visualizerLinear).length>0
 readonly property string typeName:({bars:"Barras",waves:"Ondas",particles:"Partículas"})[layerData.type] || ""
 spacing:12
 RowLayout {Layout.fillWidth:true;spacing:10
  Rectangle {visible:!panel.ui.legacy;Layout.preferredWidth:34;Layout.preferredHeight:34;radius:9;color:panel.layerData.common.color;border.color:Qt.lighter(panel.layerData.common.color,1.4)
   StudioIcon {anchors.centerIn:parent;name:({bars:"wave",waves:"waves",particles:"particles"})[panel.layerData.type] || "wave";size:19;color:"#ffffff"}}
  Label {Layout.fillWidth:true;wrapMode:Text.WordWrap;color:panel.ui.legacy ? "#eedee7" : panel.ui.strong;font.pixelSize:18;font.bold:true;text:panel.layerData.name+(panel.layerData.enabled ? "" : " · oculta")}
 }
 Label {Layout.fillWidth:true;wrapMode:Text.WordWrap;color:panel.ui.legacy ? "#bca0ae" : panel.ui.muted;font.pixelSize:11;text:"Editando sólo esta capa · "+(panel.typeName ? panel.typeName+" · " : "")+(panel.layerData.geometry.inherited ? "figura compartida" : "geometría propia")}
 VisualizerSlider {
  // This layer's own count, in the mode the renderer is using. Other layers keep theirs.
  objectName:"visualizerBarCount";visible:panel.layerData.type!=="particles";Layout.fillWidth:true;controller:panel.controller
  label:panel.bars ? "Número de barras" : "Número de puntos de la onda";explanation:"Sólo esta capa (24–384)."
  from:24;to:384;value:Engine.effectiveCount(panel.settings,panel.layerData)
  onValueEdited:v=>panel.controller.editLayerCount(panel.layerData.id,v)
 }
 StylePanel {Layout.fillWidth:true;controller:panel.controller;layerData:panel.layerData}
 StudioSection {objectName:"layerAppearanceSection";title:"Apariencia";expanded:true;symbol:"palette";summary:"Color, opacidad y forma de las barras, ondas o partículas"
  StudioColorEditor {Layout.fillWidth:true;controller:panel.controller;showRgb:panel.bars;contextKey:panel.layerData.id;value:panel.layerData.type==="particles" && panel.layerData.params.particles.useVisualizerColor ? panel.controller.document.layers.find(layer=>layer.id==="main").common.color : panel.layerData.common.color;enabled:panel.layerData.type!=="particles" || !panel.layerData.params.particles.useVisualizerColor;onColorEdited:color=>panel.controller.editCommon(panel.layerData.id,"color",color)}
  Label {Layout.fillWidth:true;visible:panel.layerData.type==="particles" && panel.layerData.params.particles.useVisualizerColor;wrapMode:Text.WordWrap;color:panel.ui.legacy ? "#bca5b1" : panel.ui.muted;font.pixelSize:11;text:"Color heredado de la principal. El color propio se conserva para cuando desactives la herencia."}
  VisualizerSlider {objectName:"common_opacity";Layout.fillWidth:true;controller:panel.controller;label:"Opacidad";explanation:"Sólo esta capa.";from:0;to:100;decimals:1;suffix:"%";value:panel.layerData.common.opacity;onValueEdited:v=>panel.controller.editCommon(panel.layerData.id,"opacity",v)}
  BarAppearanceEditor {visible:panel.bars;controller:panel.controller;layerData:panel.layerData;part:"fill"}
  BarAppearanceEditor {visible:panel.bars;controller:panel.controller;layerData:panel.layerData;part:"stroke"}
  Loader {Layout.fillWidth:true;sourceComponent:panel.layerData.type==="bars" ? barsAppearance : panel.layerData.type==="waves" ? wavesAppearance : particlesAppearance}
 }
 StudioSection {objectName:"layerTiltSection";visible:panel.bars;title:"Inclinación y crecimiento";expanded:false;symbol:"refresh";summary:"Inclina cada barra sin girar la capa; crecimiento hacia fuera, hacia dentro o bidireccional"
  Loader {Layout.fillWidth:true;active:panel.bars;sourceComponent:Component {BarTiltPanel {controller:panel.controller;settings:panel.settings;layerData:panel.layerData}}}
 }
 StudioSection {objectName:"layerColorModesSection";visible:panel.bars;title:"Modos de color";expanded:false;symbol:"palette";summary:"Uniforme, aleatorio, paleta, degradado, arcoíris o según intensidad"
  BarAppearanceEditor {controller:panel.controller;layerData:panel.layerData;part:"color"}
 }
 StudioSection {objectName:"layerNeonSection";visible:panel.bars;title:"Neón";expanded:false;symbol:"sparkle";summary:"Resplandor del relleno y del contorno, combinable con cualquier color"
  BarAppearanceEditor {controller:panel.controller;layerData:panel.layerData;part:"neon"}
 }
 StudioSection {objectName:"layerColorSpansSection";visible:panel.bars;title:"Tramos de color";expanded:false;symbol:"palette";summary:"Pinta partes de la capa con su propia apariencia"
  Loader {Layout.fillWidth:true;active:parent.visible && panel.bars;sourceComponent:Component {ColorSpansPanel {controller:panel.controller;settings:panel.settings;layerData:panel.layerData}}}
 }
 StudioSection {objectName:"layerCutsSection";title:"Recortes";expanded:false;advanced:true;symbol:"minus";summary:"Oculta partes del contorno de la figura; prevalecen sobre los tramos de color";CutsPanel {Layout.fillWidth:true;controller:panel.controller;settings:panel.settings;layerData:panel.layerData}}
 StudioCaption {text:"Opciones avanzadas"}
 StudioSection {objectName:"layerGeometrySection";title:"Geometría y dimensiones";expanded:false;advanced:true;symbol:"shape";summary:"Forma propia o compartida, tamaño y puntos"
  LayerGeometryPanel {Layout.fillWidth:true;controller:panel.controller;settings:panel.settings;layerData:panel.layerData;onEditSharedRequested:panel.editSharedRequested()}
 }
 StudioSection {objectName:"layerPositionSection";title:"Posición relativa";expanded:false;advanced:true;symbol:"pointer";summary:"Desplazamiento X/Y, escala, giro y separación"
  Label {visible:panel.fullEdges;Layout.fillWidth:true;wrapMode:Text.WordWrap;color:panel.ui.legacy ? "#bca0ae" : panel.ui.muted;font.pixelSize:11;text:"Bordes completos: las barras quedan ancladas a la pantalla, así que posición, giro y desplazamiento normal no se aplican (sus valores se conservan para los demás modos). «Escala de capa» sigue ajustando el tamaño de las barras."}
  GridLayout {Layout.fillWidth:true;columns:width<560 ? 1 : 2;columnSpacing:12;rowSpacing:8
   Repeater {model:[{key:"x",label:"Posición X relativa",from:-1920,to:1920,suffix:"px"},{key:"y",label:"Posición Y relativa",from:-1080,to:1080,suffix:"px"},{key:"scale",label:"Escala de capa",from:.1,to:4,decimals:2,suffix:"×"},{key:"rotation",label:"Giro relativo",from:-180,to:180,suffix:"°"},{key:"normalOffset",label:"Desplazamiento normal",from:-300,to:300,suffix:"px"}]
    delegate:VisualizerSlider {required property var modelData;objectName:"common_"+modelData.key;Layout.fillWidth:true;controller:panel.controller;enabled:!panel.fullEdges || modelData.key==="scale";label:modelData.label;explanation:"";from:modelData.from;to:modelData.to;decimals:modelData.decimals===undefined ? 1 : modelData.decimals;suffix:modelData.suffix;value:panel.layerData.common[modelData.key];onValueEdited:v=>panel.controller.editCommon(panel.layerData.id,modelData.key,v)}
   }
  }
 }
 StudioSection {objectName:"layerAudioSection";title:"Audio de esta capa";expanded:false;advanced:true;symbol:"wave";summary:"Reacción, sensibilidad y suavizado de esta capa"
  Label {Layout.fillWidth:true;wrapMode:Text.WordWrap;color:panel.ui.legacy ? "#bca8b2" : panel.ui.muted;font.pixelSize:11;text:"La fuente CAVA es compartida. Estos controles sólo afectan a esta representación."}
  LayerParamsPanel {Layout.fillWidth:true;controller:panel.controller;layerData:panel.layerData;kind:panel.layerData.type
   specs:[{key:"intensity",label:"Reacción",from:0,to:100,suffix:"%"},{key:"sensitivity",label:"Sensibilidad de capa",from:0,to:250,suffix:"%"}].concat(panel.layerData.type==="particles" ? [] : [{key:"temporal",label:"Suavizado temporal de capa",from:0,to:95,suffix:"%"}])}
 }
 StudioSection {objectName:"layerGlowSection";title:"Glow";expanded:false;advanced:true;symbol:"sparkle";summary:"Halo luminoso alrededor de la figura";visible:panel.layerData.type!=="particles"
  StudioToggle {text:"Halo de esta capa";checked:!!panel.layerData.params[panel.layerData.type].glowEnabled;onToggled:panel.controller.editParam(panel.layerData.id,panel.layerData.type,"glowEnabled",checked)}
  Label {Layout.fillWidth:true;color:panel.ui.legacy ? "#bba4b0" : panel.ui.muted;font.pixelSize:11;wrapMode:Text.WordWrap;text:panel.layerData.params[panel.layerData.type].glowEnabled ? "El suavizado sólo afecta al brillo." : "Halo apagado. Puedes preparar sus ajustes sin activarlo."}
  LayerParamsPanel {Layout.fillWidth:true;controller:panel.controller;layerData:panel.layerData;kind:panel.layerData.type;specs:panel.layerData.type==="particles" ? [] : [{key:"glow",label:"Extensión",from:0,to:16,decimals:2,suffix:"px"},{key:"glowIntensity",label:"Brillo",from:0,to:100,suffix:"%"},{key:"glowSensitivity",label:"Sensibilidad del halo",from:0,to:200,suffix:"%"},{key:"glowSmoothing",label:"Suavizado del halo",from:0,to:95,suffix:"%"}]}
 }
 StudioSection {objectName:"layerAnimationSection";title:"Animación de capa";expanded:false;advanced:true;symbol:"refresh";summary:"Giro, pulso y otros movimientos automáticos";AnimationPanel {Layout.fillWidth:true;controller:panel.controller;layerData:panel.layerData}}
 Component {id:barsAppearance;ColumnLayout {Layout.fillWidth:true
  readonly property bool line:Layers.followsLine(panel.settings,panel.layerData)
  // Figures: per-layer size. Shared line: the line's own size, which is what the renderer draws;
  // the layer's figure values are kept untouched for when it returns to a figure.
  LayerParamsPanel {visible:!parent.line;Layout.fillWidth:true;controller:panel.controller;layerData:panel.layerData;kind:"bars";specs:[{key:"length",label:"Altura máxima",from:8,to:140,suffix:"px"},{key:"thickness",label:"Grosor",from:1,to:12,decimals:2,suffix:"px"},{key:"gap",label:"Separación",from:0,to:9,decimals:2,suffix:"px"}]}
  Label {visible:parent.line;Layout.fillWidth:true;wrapMode:Text.WordWrap;color:panel.ui.legacy ? "#bca0ae" : panel.ui.muted;font.pixelSize:11;text:"Esta capa sigue la línea compartida: altura, grosor y separación son los de la línea y afectan a todas las capas que la siguen. Usa «Escala de capa» para variar el tamaño de esta capa."}
  Repeater {
   model:parent.line ? [{key:"height",label:"Altura máxima de las barras (línea)",from:1,to:2160},{key:"thickness",label:"Grosor de las barras (línea)",from:1,to:100},{key:"gap",label:"Separación mínima (línea)",from:0,to:100}] : []
   delegate:VisualizerSlider {required property var modelData;objectName:"lineShared_"+modelData.key;Layout.fillWidth:true;controller:panel.controller;label:modelData.label;explanation:"";from:modelData.from;to:modelData.to;decimals:0;step:1;suffix:" px";value:panel.settings.visualizerLinear[modelData.key];onValueEdited:v=>panel.controller.editLinear({[modelData.key]:v})}
  }
 }}
 Component {id:wavesAppearance;WavesPanel {Layout.fillWidth:true;controller:panel.controller;layerData:panel.layerData}}
 Component {id:particlesAppearance;ParticlesPanel {Layout.fillWidth:true;controller:panel.controller;layerData:panel.layerData}}
}
