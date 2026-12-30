pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "BarAppearance.js" as Appearance
// One group of the advanced bar look: fill, stroke, strokeWidth, opacity, color or neon.
// span < 0 edits the layer's look; span >= 0 edits that colour span's own look.
ColumnLayout {
 id:panel
 required property var controller
 required property var layerData
 required property string part
 property int span:-1
 readonly property var spanData:span>=0 && layerData.colorSpans ? layerData.colorSpans[span] : null
 readonly property var look:spanData ? spanData.appearance : Appearance.normalize(layerData.appearance)
 readonly property string key:layerData.id+"/"+span+"/"+part
 readonly property var c:look.color
 readonly property bool usesRandom:c.mode==="random" || c.mode==="palette" && c.palette.order==="random"
 Layout.fillWidth:true
 spacing:8
 // The history records one undo step per edit unless a drag already opened a transaction.
 function edit(path,value){controller.editAppearance(layerData.id,span,path,value)}
 component Hint: Label {Layout.fillWidth:true;wrapMode:Text.WordWrap;color:"#b7a6b0";font.pixelSize:11}

 // ---- fill
 ColumnLayout {Layout.fillWidth:true;visible:panel.part==="fill"
  StudioToggle {objectName:"appearanceFill";text:"Relleno";checked:panel.look.fill.enabled;onToggled:panel.edit("fill.enabled",checked)}
  VisualizerSlider {objectName:"appearanceFillOpacity";Layout.fillWidth:true;controller:panel.controller;label:"Opacidad del relleno";explanation:"";from:0;to:100;decimals:0;suffix:" %";value:panel.look.fill.opacity;onValueEdited:v=>panel.edit("fill.opacity",v)}
  Hint {visible:panel.span<0;text:"El color del relleno es el color de la capa (modo uniforme) o el que asigne «Modos de color»."}
 }
 // ---- stroke
 ColumnLayout {Layout.fillWidth:true;visible:panel.part==="stroke"
  StudioToggle {objectName:"appearanceStroke";text:"Contorno";checked:panel.look.stroke.enabled;onToggled:panel.edit("stroke.enabled",checked)}
  StudioCombo {Layout.fillWidth:true;model:["Color propio del contorno","Color de cada barra (modo de color)"];currentIndex:panel.look.stroke.source==="bar" ? 1 : 0;onActivated:index=>panel.edit("stroke.source",index===1 ? "bar" : "custom")}
  StudioColorEditor {visible:panel.look.stroke.source==="custom";Layout.fillWidth:true;controller:panel.controller;showRgb:true;contextKey:panel.key+"/stroke";value:panel.look.stroke.color;onColorEdited:color=>panel.edit("stroke.color",color)}
  VisualizerSlider {Layout.fillWidth:true;controller:panel.controller;label:"Opacidad del contorno";explanation:"";from:0;to:100;decimals:0;suffix:" %";value:panel.look.stroke.opacity;onValueEdited:v=>panel.edit("stroke.opacity",v)}
  VisualizerSlider {objectName:"appearanceStrokeWidth";visible:panel.span<0;Layout.fillWidth:true;controller:panel.controller;label:"Grosor del contorno";explanation:"Se dibuja hacia dentro: nunca ensancha la barra ni invade las vecinas.";from:.1;to:24;decimals:1;suffix:" px";value:panel.look.stroke.width;onValueEdited:v=>panel.edit("stroke.width",v)}
  StudioCombo {Layout.fillWidth:true;model:["Esquinas redondeadas","Esquinas rectas","Esquinas biseladas"];currentIndex:["round","miter","bevel"].indexOf(panel.look.stroke.join);onActivated:index=>panel.edit("stroke.join",["round","miter","bevel"][index])}
  Hint {text:"Sin relleno y con contorno obtienes barras huecas. El contorno sigue la forma del estilo: extremos rectos, redondeados, segmentos o puntos."}
 }
 VisualizerSlider {visible:panel.part==="strokeWidth";Layout.fillWidth:true;controller:panel.controller;label:"Grosor del contorno";explanation:"";from:.1;to:24;decimals:1;suffix:" px";value:panel.look.stroke.width;onValueEdited:v=>panel.edit("stroke.width",v)}
 // ---- inclination of a span's bars (layer inclination: BarTiltPanel)
 RowLayout {Layout.fillWidth:true;visible:panel.part==="tilt";spacing:6
  VisualizerSlider {objectName:"spanTiltAngle";Layout.fillWidth:true;controller:panel.controller;label:"Inclinación del tramo";explanation:"Sustituye a la inclinación de la capa en estas barras. Punto de giro y crecimiento: los de la capa.";from:-180;to:180;decimals:1;suffix:"°";value:panel.look.tilt.angle;onValueEdited:v=>panel.edit("tilt.angle",Math.max(-180,Math.min(180,v)))}
  StudioButton {objectName:"spanTiltReset";Layout.alignment:Qt.AlignBottom;text:"0°";enabled:panel.look.tilt.angle!==0;onClicked:{panel.controller.endTransaction();panel.edit("tilt.angle",0)}}
 }
 VisualizerSlider {visible:panel.part==="opacity";Layout.fillWidth:true;controller:panel.controller;label:"Opacidad del tramo";explanation:"Multiplica relleno, contorno y neón.";from:0;to:100;decimals:0;suffix:" %";value:panel.look.opacity;onValueEdited:v=>panel.edit("opacity",v)}
 // ---- colour modes
 ColumnLayout {Layout.fillWidth:true;visible:panel.part==="color"
  StudioCombo {objectName:"appearanceColorMode";Layout.fillWidth:true;readonly property var modes:["uniform","random","palette","gradient","rainbow","intensity"]
   model:["Color uniforme","Colores aleatorios","Paleta personalizada","Degradado","Arcoíris","Color según intensidad"];currentIndex:modes.indexOf(panel.c.mode);onActivated:index=>panel.edit("color.mode",modes[index])}
  Hint {visible:panel.c.mode==="uniform" && panel.span<0;text:"Todas las barras usan el color de la capa (sección Apariencia)."}
  StudioColorEditor {visible:panel.c.mode==="uniform" && panel.span>=0;Layout.fillWidth:true;controller:panel.controller;showRgb:true;contextKey:panel.key+"/uniform";value:panel.c.uniform;onColorEdited:color=>panel.edit("color.uniform",color)}
  ColumnLayout {Layout.fillWidth:true;visible:panel.c.mode==="palette"
   ColorStopsEditor {Layout.fillWidth:true;controller:panel.controller;contextKey:panel.key+"/palette";stops:panel.c.palette.colors.map(color=>({color:color,pos:0}));onStopsEdited:list=>panel.edit("color.palette.colors",list.map(stop=>stop.color))}
   StudioCombo {Layout.fillWidth:true;model:["Distribución alternada","Distribución secuencial (bloques)","Distribución aleatoria con estos colores"];currentIndex:["alternate","sequential","random"].indexOf(panel.c.palette.order);onActivated:index=>panel.edit("color.palette.order",["alternate","sequential","random"][index])}
  }
  ColumnLayout {Layout.fillWidth:true;visible:panel.usesRandom
   StudioCombo {objectName:"appearanceRandomChange";Layout.fillWidth:true;model:["Colores fijos","Cambiar cada cierto tiempo","Cambiar al ritmo de la música"];currentIndex:["fixed","interval","beat"].indexOf(panel.c.random.change);onActivated:index=>panel.edit("color.random.change",["fixed","interval","beat"][index])}
   VisualizerSlider {visible:panel.c.random.change==="interval";Layout.fillWidth:true;controller:panel.controller;label:"Intervalo";explanation:"";from:.2;to:60;decimals:1;suffix:" s";value:Math.min(60,panel.c.random.interval);onValueEdited:v=>panel.edit("color.random.interval",v)}
   VisualizerSlider {visible:panel.c.random.change==="beat";Layout.fillWidth:true;controller:panel.controller;label:"Sensibilidad al ritmo";explanation:"";from:0;to:100;decimals:0;suffix:" %";value:panel.c.random.beat;onValueEdited:v=>panel.edit("color.random.beat",v)}
   StudioButton {objectName:"appearanceReshuffle";text:"Generar nueva distribución";onClicked:panel.edit("color.random.seed",Math.floor(Math.random()*2147483647))}
   Hint {text:"Los colores se calculan una vez y se conservan; sólo cambian al pulsar el botón o según la opción elegida."}
  }
  ColumnLayout {Layout.fillWidth:true;visible:panel.c.mode==="gradient"
   StudioCombo {Layout.fillWidth:true;model:["A lo largo de las barras","De la base a la punta de cada barra"];currentIndex:panel.c.gradient.type==="bar" ? 1 : 0;onActivated:index=>panel.edit("color.gradient.type",index===1 ? "bar" : "path")}
   ColorStopsEditor {Layout.fillWidth:true;controller:panel.controller;positions:true;contextKey:panel.key+"/gradient";stops:panel.c.gradient.stops;onStopsEdited:list=>panel.edit("color.gradient.stops",list)}
  }
  GridLayout {Layout.fillWidth:true;visible:panel.c.mode==="rainbow";columns:width<560 ? 1 : 2;columnSpacing:12
   VisualizerSlider {Layout.fillWidth:true;controller:panel.controller;label:"Saturación";explanation:"";from:0;to:100;decimals:0;suffix:" %";value:panel.c.rainbow.saturation;onValueEdited:v=>panel.edit("color.rainbow.saturation",v)}
   VisualizerSlider {Layout.fillWidth:true;controller:panel.controller;label:"Brillo";explanation:"";from:0;to:100;decimals:0;suffix:" %";value:panel.c.rainbow.brightness;onValueEdited:v=>panel.edit("color.rainbow.brightness",v)}
   VisualizerSlider {Layout.fillWidth:true;controller:panel.controller;label:"Desplazamiento del tono";explanation:"";from:0;to:360;decimals:0;suffix:"°";value:panel.c.rainbow.offset;onValueEdited:v=>panel.edit("color.rainbow.offset",v)}
   VisualizerSlider {Layout.fillWidth:true;enabled:panel.c.rainbow.animate;controller:panel.controller;label:"Velocidad";explanation:"";from:0;to:360;decimals:0;suffix:" °/s";value:Math.min(360,panel.c.rainbow.speed);onValueEdited:v=>panel.edit("color.rainbow.speed",v)}
   StudioToggle {text:"Animar el arcoíris";checked:panel.c.rainbow.animate;onToggled:panel.edit("color.rainbow.animate",checked)}
  }
  ColumnLayout {Layout.fillWidth:true;visible:panel.c.mode==="intensity"
   Hint {text:"Cada barra toma el color de la escala según su nivel de audio (0 % = silencio, 100 % = máximo)."}
   ColorStopsEditor {Layout.fillWidth:true;controller:panel.controller;positions:true;positionLabel:"Nivel de audio";contextKey:panel.key+"/intensity";stops:panel.c.intensity.stops;onStopsEdited:list=>panel.edit("color.intensity.stops",list)}
  }
 }
 // ---- neon
 ColumnLayout {Layout.fillWidth:true;visible:panel.part==="neon"
  StudioToggle {objectName:"appearanceNeon";text:"Efecto neón";checked:panel.look.neon.enabled;onToggled:panel.edit("neon.enabled",checked)}
  GridLayout {Layout.fillWidth:true;columns:width<560 ? 1 : 2;columnSpacing:12;enabled:panel.look.neon.enabled
   VisualizerSlider {Layout.fillWidth:true;controller:panel.controller;label:"Intensidad del resplandor";explanation:"";from:0;to:100;decimals:0;suffix:" %";value:panel.look.neon.intensity;onValueEdited:v=>panel.edit("neon.intensity",v)}
   VisualizerSlider {Layout.fillWidth:true;controller:panel.controller;label:"Extensión del resplandor";explanation:"";from:0;to:48;decimals:1;suffix:" px";value:panel.look.neon.radius;onValueEdited:v=>panel.edit("neon.radius",v)}
   VisualizerSlider {Layout.fillWidth:true;controller:panel.controller;label:"Opacidad del resplandor";explanation:"";from:0;to:100;decimals:0;suffix:" %";value:panel.look.neon.opacity;onValueEdited:v=>panel.edit("neon.opacity",v)}
  }
  ColumnLayout {Layout.fillWidth:true;enabled:panel.look.neon.enabled
   StudioToggle {text:"Resplandor del relleno";checked:panel.look.neon.fill;onToggled:panel.edit("neon.fill",checked)}
   StudioToggle {text:"Resplandor del contorno";checked:panel.look.neon.stroke;onToggled:panel.edit("neon.stroke",checked)}
   StudioToggle {text:"Color automático (el de cada barra)";checked:panel.look.neon.auto;onToggled:panel.edit("neon.auto",checked)}
   StudioColorEditor {visible:!panel.look.neon.auto;Layout.fillWidth:true;controller:panel.controller;showRgb:true;contextKey:panel.key+"/neon";value:panel.look.neon.color;onColorEdited:color=>panel.edit("neon.color",color)}
  }
  Hint {text:"Se combina con cualquier modo de color y con los tramos. Es un halo fijo; el «Glow» de opciones avanzadas sigue reaccionando al audio."}
 }
}
