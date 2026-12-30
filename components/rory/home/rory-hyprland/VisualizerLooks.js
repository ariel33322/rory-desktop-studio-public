.pragma library
.import "AudioLayers.js" as Layers
.import "Representation.js" as Representation

// Ready-made compositions. A look only replaces layers: the shared figure, its position, the
// line and the global audio response stay as the user left them. Order: back to front.
const looks=[
 {id:"classic",name:"Carmesí clásico",hint:"Barras redondeadas con halo",layers:[
  {style:"rounded",color:"#e73858",opacity:94,params:{glowEnabled:true}}]},
 {id:"aurora",name:"Aurora boreal",hint:"Cortinas de luz y luciérnagas",layers:[
  {style:"aurora",color:"#3fe0b0",opacity:90,params:{accent:"#8d6bff",intensity:80}},
  {style:"fireflies",color:"#d8fff0",opacity:80,params:{maximum:40,dispersion:70,size:1.8}}]},
 {id:"neon",name:"Estela neón",hint:"El espectro deja rastro al sonar",layers:[
  {style:"trails",color:"#ff4f9a",opacity:95,params:{accentEnabled:true,accent:"#5ad1ff",intensity:80,glowEnabled:true}}]},
 {id:"heartbeat",name:"Latido",hint:"Anillos que nacen con cada grave",layers:[
  {style:"shock",color:"#e73858",opacity:90,params:{accentEnabled:true,accent:"#ffb27a",intensity:70}},
  {style:"rounded",color:"#ff9eb2",opacity:85,params:{length:34,thickness:3.5,glowEnabled:true}}]},
 {id:"helix",name:"Hélice dorada",hint:"Dos cintas trenzadas y polvo",layers:[
  {style:"dust",color:"#ffe2b0",opacity:55,params:{maximum:60,dispersion:45,size:1.3}},
  {style:"helix",color:"#ffcf7a",opacity:95,params:{accent:"#ff6f91",intensity:80}}]},
 {id:"comets",name:"Cometas",hint:"Estelas en órbita sobre barras finas",layers:[
  {style:"classic",color:"#73dfff",opacity:55,params:{length:44,thickness:2.4}},
  {style:"comets",color:"#ffffff",opacity:90,params:{maximum:64,speed:70,dispersion:26,size:2.4}}]},
 {id:"calm",name:"Línea serena",hint:"Onda fina con relleno suave",layers:[
  {style:"fluid",color:"#fff4f6",opacity:85,params:{thickness:1.6,amplitude:34,intensity:75,fill:16,mirror:true}}]},
 {id:"studio",name:"Mesa de mezclas",hint:"Segmentos con picos retenidos",layers:[
  {style:"segmented",color:"#ff9e5a",opacity:70,params:{length:60,thickness:5}},
  {style:"peaks",color:"#ffe0c4",opacity:80,params:{length:60,thickness:2,peakDecay:40}}]}
]
function catalog(){return looks}
function find(id){return looks.find(look=>look.id===id)}
function isParticle(style){return Representation.particleCatalog().some(entry=>entry.id===style)}

// A layer showing one style with that style's own starting values.
function layerFor(style,id){
 const layer=Layers.layerV2(id || "main")
 if(isParticle(style)){layer.type="particles";layer.params.particles.mode=style;layer.params.particles.useVisualizerColor=false}
 else{
  const type=Representation.kind(style)
  layer.type=type;layer.styles[type]=style;layer.params[type]=Representation.seed(style,layer.params[type])
 }
 return layer
}
function build(spec,id){
 const layer=layerFor(spec.style,id)
 layer.common.color=spec.color;layer.common.opacity=spec.opacity
 Object.assign(layer.params[layer.type],spec.params);return layer
}
function preview(id){const look=find(id);return look ? look.layers.map((spec,i)=>build(spec,i===0 ? "main" : "layer-"+i)) : []}
function sameComposition(a,b){
 if(!a || !b || !Array.isArray(a.order) || !Array.isArray(b.order) || a.order.length!==b.order.length)return false
 for(let i=0;i<a.order.length;i++){
  const la=Layers.copy(Layers.findV2(a,a.order[i])),lb=Layers.copy(Layers.findV2(b,b.order[i]))
  if(!la || !lb)return false
  delete la.id;delete lb.id
  if(JSON.stringify(la)!==JSON.stringify(lb))return false
 }
 return true
}
// The composed document keeps the principal layer's own figure and cuts, plus recovery data.
function compose(id,document){
 const look=find(id);if(!look)return null
 const doc=Layers.copy(document),previous=Layers.findV2(doc,"main"),main=build(look.layers[0],"main")
 main.geometry=previous.geometry;main.cuts=previous.cuts
 if(previous.counts)main.counts=previous.counts
 doc.layers=[main];doc.order=["main"]
 for(const spec of look.layers.slice(1)){
  const added=Layers.addV2(doc,build(spec,"main")),layer=Layers.findV2(doc,added)
  layer.geometry=Layers.copy(previous.geometry);layer.cuts=Layers.copy(previous.cuts)
  if(previous.counts)layer.counts=Layers.copy(previous.counts)
  const type=layer.type==="particles" ? Representation.particleCatalog() : Representation.catalog()
  layer.name=type.find(entry=>entry.id===spec.style).label
 }
 return Layers.readV2(doc)
}
