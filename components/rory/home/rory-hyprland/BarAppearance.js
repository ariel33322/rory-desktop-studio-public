.pragma library
.import "PathCuts.js" as Cuts
// Advanced bar appearance: fill, outline, colour modes, neon and painted colour spans.
// Contract: a bars layer may carry `appearance` (object) and `colorSpans` (array). Layers without
// them are drawn by the original renderer path, so older profiles keep their exact look.
// Everything here is compiled once per configuration (compile) and drawn in batched groups (draw).

const GROUPS=["fill","stroke","strokeWidth","opacity","color","neon","tilt"]
// Groups that change the look (tilt only moves the bar: BarTilt.js handles it).
const LOOK=["fill","stroke","strokeWidth","opacity","color","neon"]
function changesLook(span){return span.overrides.some(g=>g!=="tilt")}
const MODES=["uniform","random","palette","gradient","rainbow","intensity"]
const SIDES=["","top","right","bottom","left"]
const HEX=/^#[0-9a-fA-F]{6}$/
function groups(){return GROUPS.slice()}
function defaults(){return {
 fill:{enabled:true,opacity:100},
 stroke:{enabled:false,source:"custom",color:"#ffffff",opacity:100,width:1.5,join:"round"},
 opacity:100,
 color:{mode:"uniform",uniform:"#f15b78",
  random:{seed:1,change:"fixed",interval:5,beat:50},
  palette:{colors:["#e73858","#bb78ff","#73dfff","#fff4f6"],order:"alternate"},
  gradient:{type:"path",stops:[{color:"#e73858",pos:0},{color:"#bb78ff",pos:.5},{color:"#73dfff",pos:1}]},
  rainbow:{saturation:90,brightness:100,offset:0,speed:30,animate:false},
  intensity:{stops:[{color:"#73dfff",pos:0},{color:"#e73858",pos:.6},{color:"#fff4f6",pos:1}]}},
 neon:{enabled:false,intensity:70,radius:8,opacity:80,auto:true,color:"#ff5fa2",fill:true,stroke:true},
 tilt:{angle:0}}}
const RANGES={"fill.opacity":[0,100],"stroke.opacity":[0,100],"stroke.width":[.1,24],"opacity":[0,100],
 "color.random.seed":[0,2147483647],"color.random.interval":[.2,600],"color.random.beat":[0,100],
 "color.rainbow.saturation":[0,100],"color.rainbow.brightness":[0,100],"color.rainbow.offset":[0,360],"color.rainbow.speed":[0,720],
 "neon.intensity":[0,100],"neon.radius":[0,48],"neon.opacity":[0,100],"tilt.angle":[-180,180]}
const ENUMS={"stroke.source":["custom","bar"],"stroke.join":["round","miter","bevel"],"color.mode":MODES,
 "color.random.change":["fixed","interval","beat"],"color.palette.order":["alternate","sequential","random"],"color.gradient.type":["path","bar"]}
function fail(path){throw new Error("Apariencia de barras inválida: "+path)}
function stops(value,path){
 if(!Array.isArray(value) || value.length<1 || value.length>256)fail(path)
 return value.map(stop=>{if(!stop || !HEX.test(stop.color) || typeof stop.pos!=="number" || !Number.isFinite(stop.pos) || stop.pos<0 || stop.pos>1)fail(path);return {color:stop.color.toLowerCase(),pos:stop.pos}})
}
// Deep merge over the defaults with strict types; unknown keys are dropped, missing keys filled.
function merge(base,value,path){
 if(value===undefined)return base
 if(!value || typeof value!=="object" || Array.isArray(value))fail(path || "raíz")
 const result={}
 for(const key of Object.keys(base)){
  const full=path ? path+"."+key : key,item=value[key],fallback=base[key]
  if(item===undefined){result[key]=fallback;continue}
  if(full==="color.palette.colors"){if(!Array.isArray(item) || item.length<1 || item.length>1024 || !item.every(c=>HEX.test(c)))fail(full);result[key]=item.map(c=>c.toLowerCase());continue}
  if(key==="stops"){result[key]=stops(item,full);continue}
  if(fallback && typeof fallback==="object"){result[key]=merge(fallback,item,full);continue}
  if(typeof item!==typeof fallback)fail(full)
  if(typeof item==="number"){const r=RANGES[full];if(!Number.isFinite(item) || r && (item<r[0] || item>r[1]))fail(full)}
  if(ENUMS[full] && ENUMS[full].indexOf(item)<0)fail(full)
  if((key==="color" || key==="uniform") && !HEX.test(item))fail(full)
  result[key]=item
 }
 return result
}
function normalize(value){return merge(defaults(),value,"")}
function newSpan(start,length,name){return {id:"span-"+Date.now().toString(36)+Math.floor(Math.random()*1e6).toString(36),name:name || "Tramo",enabled:true,start:Cuts.wrap(start),length:Math.max(0,Math.min(1,length)),side:"",overrides:["color"],appearance:defaults()}}
function normalizeSpans(value){
 if(value===undefined)return []
 if(!Array.isArray(value) || value.length>256)fail("tramos")
 const ids=[]
 return value.map(span=>{
  if(!span || typeof span.id!=="string" || !span.id || ids.indexOf(span.id)>=0 || typeof span.name!=="string" || span.name.length>80 || typeof span.enabled!=="boolean"
     || !Number.isFinite(span.start) || span.start<0 || span.start>=1 || !Number.isFinite(span.length) || span.length<0 || span.length>1
     || SIDES.indexOf(span.side===undefined ? "" : span.side)<0 || !Array.isArray(span.overrides) || span.overrides.some(g=>GROUPS.indexOf(g)<0))fail("tramo")
  ids.push(span.id)
  return {id:span.id,name:span.name,enabled:span.enabled,start:span.start,length:span.length,side:span.side || "",
   overrides:GROUPS.filter(g=>span.overrides.indexOf(g)>=0),appearance:normalize(span.appearance)}
 })
}
function setPath(target,path,value){const keys=path.split(".");let node=target;for(let i=0;i<keys.length-1;i++)node=node[keys[i]];node[keys[keys.length-1]]=value}
// Used by the renderer to decide between the original path and this one.
function styled(layer){return !!(layer.appearance || layer.colorSpans && layer.colorSpans.some(span=>span.enabled && changesLook(span)))}

// ---- colour helpers -------------------------------------------------------------------------
function hex2(n){const t=Math.round(Math.max(0,Math.min(255,n))).toString(16);return t.length<2 ? "0"+t : t}
function rgb(c){return [parseInt(c.slice(1,3),16),parseInt(c.slice(3,5),16),parseInt(c.slice(5,7),16)]}
function hsv(h,s,v){
 h=((h%360)+360)%360/60;const i=Math.floor(h),f=h-i,p=v*(1-s),q=v*(1-f*s),t=v*(1-(1-f)*s)
 const c=[[v,t,p],[q,v,p],[p,v,t],[p,q,v],[t,p,v],[v,p,q]][i%6]
 return "#"+hex2(c[0]*255)+hex2(c[1]*255)+hex2(c[2]*255)
}
function sorted(list){return list.slice().sort((a,b)=>a.pos-b.pos)}
function sample(list,t){
 if(list.length===1 || t<=list[0].pos)return list[0].color
 const last=list[list.length-1];if(t>=last.pos)return last.color
 for(let i=1;i<list.length;i++)if(t<=list[i].pos){
  const a=list[i-1],b=list[i],w=(t-a.pos)/Math.max(1e-9,b.pos-a.pos),x=rgb(a.color),y=rgb(b.color)
  return "#"+hex2(x[0]+(y[0]-x[0])*w)+hex2(x[1]+(y[1]-x[1])*w)+hex2(x[2]+(y[2]-x[2])*w)
 }
 return last.color
}
function rng(seed){let a=seed>>>0;return function(){a=(a+0x6D2B79F5)>>>0;let t=a;t=Math.imul(t^(t>>>15),t|1);t^=t+Math.imul(t^(t>>>7),t|61);return ((t^(t>>>14))>>>0)/4294967296}}
// Index range [a, a+len) of the bars of one screen side, as path fractions.
function sideRange(points,side,count){
 if(!side || !points)return null
 let first=-1,last=-1
 for(let i=0;i<points.length;i++)if(points[i] && points[i].side===side){if(first<0)first=i;last=i}
 return first<0 ? null : {start:first/count,length:(last-first+1)/count}
}
function spanRange(span,points,count){
 const side=sideRange(points,span.side,count)
 return side ? {start:side.start+span.start*side.length,length:span.length*side.length} : {start:span.start,length:span.length}
}
// Animated or event-driven inputs the renderer must advance (no timers when all are off).
function dynamics(layer){
 if(!styled(layer))return null
 const looks=[normalize(layer.appearance)].concat((layer.colorSpans || []).filter(s=>s.enabled && s.overrides.indexOf("color")>=0).map(s=>s.appearance))
 let speed=false,interval=0,beat=false,sensitivity=0
 for(const a of looks){
  const c=a.color,randomUse=c.mode==="random" || c.mode==="palette" && c.palette.order==="random"
  if(c.mode==="rainbow" && c.rainbow.animate && c.rainbow.speed>0)speed=true
  if(randomUse && c.random.change==="interval")interval=interval ? Math.min(interval,c.random.interval) : c.random.interval
  if(randomUse && c.random.change==="beat"){beat=true;sensitivity=Math.max(sensitivity,c.random.beat/100)}
 }
 return speed || interval || beat ? {speed:speed,interval:interval,beat:beat,sensitivity:sensitivity} : null
}

// ---- compile ----------------------------------------------------------------------------------
// Static per-bar colours and batching groups; recomputed only when the configuration, the mask,
// the geometry or a random epoch changes.
function compileLook(a,index){
 const c=a.color,mul=a.opacity/100
 const look={index:index,mode:c.mode,fillOn:a.fill.enabled && a.fill.opacity>0,fillA:a.fill.opacity/100*mul,
  strokeOn:a.stroke.enabled && a.stroke.opacity>0 && a.stroke.width>0,strokeA:a.stroke.opacity/100*mul,strokeW:a.stroke.width,
  strokeColor:a.stroke.source==="custom" ? a.stroke.color : "",join:a.stroke.join,color:c,table:null,stops:null,
  neon:null}
 if(a.neon.enabled && a.neon.opacity>0 && a.neon.intensity>0 && a.neon.radius>0 && (a.neon.fill && look.fillOn || a.neon.stroke && look.strokeOn))
  look.neon={color:a.neon.auto ? "" : a.neon.color,radius:a.neon.radius,strength:a.neon.intensity/50,alpha:a.neon.opacity/100*mul,fromStroke:a.neon.stroke && look.strokeOn,fromFill:a.neon.fill && look.fillOn}
 if(c.mode==="rainbow" && c.rainbow.animate && c.rainbow.speed>0){
  look.dynamic="rainbow";look.speed=c.rainbow.speed;look.table=[]
  for(let k=0;k<120;k++)look.table.push(hsv(k*3,c.rainbow.saturation/100,c.rainbow.brightness/100))
 }else if(c.mode==="intensity"){
  look.dynamic="intensity";look.table=[];const s=sorted(c.intensity.stops)
  for(let k=0;k<32;k++)look.table.push(sample(s,k/31))
 }else if(c.mode==="gradient" && c.gradient.type==="bar"){look.dynamic="bar";look.stops=sorted(c.gradient.stops);look.fallback=look.stops[look.stops.length-1].color}
 return look
}
function compile(layer,count,points,mask,epochs){
 const base=normalize(layer.appearance)
 base.color.uniform=layer.color
 const spans=(layer.colorSpans || []).filter(s=>s.enabled && changesLook(s)).map((s,k)=>({span:s,range:spanRange(s,points,count),index:k}))
 const memo={},looks=[],lookOf=new Array(count),color=new Array(count),hue=new Array(count),group=new Array(count),keys={}
 const sources={},local=spans.map(()=>0)
 for(const s of spans)s.covered=0
 // Bars covered per span (for alternate/sequential palettes inside a span).
 for(let i=0;i<count;i++)for(const s of spans)if(Cuts.contains(s.range,i/count))s.covered++
 for(let i=0;i<count;i++){
  const t=i/count,pick={}
  for(const g of LOOK){pick[g]=-1;for(const s of spans)if(s.span.overrides.indexOf(g)>=0 && Cuts.contains(s.range,t)){pick[g]=s.index;break}}
  const key=LOOK.map(g=>pick[g]).join(",")
  let look=memo[key]
  if(!look){
   const a=JSON.parse(JSON.stringify(base))
   for(const g of LOOK)if(pick[g]>=0){
    const from=spans[pick[g]].span.appearance
    if(g==="stroke"){const w=a.stroke.width;a.stroke=JSON.parse(JSON.stringify(from.stroke));a.stroke.width=w}
    else if(g==="strokeWidth")a.stroke.width=from.stroke.width
    else a[g]=JSON.parse(JSON.stringify(from[g]))
   }
   look=memo[key]=compileLook(a,looks.length);looks.push(look)
  }
  lookOf[i]=look.index
  // Colour position: the bar's place on the path, or inside the span that sets its colour.
  const cs=pick.color,owner=cs>=0 ? spans[cs] : null
  const tl=owner ? (owner.range.length>0 ? Cuts.wrap(t-owner.range.start)/owner.range.length : 0) : t
  const il=owner ? local[cs]++ : i,n=owner ? Math.max(1,owner.covered) : count
  const c=look.color,policy=c.random.change,epoch=policy==="interval" ? epochs.interval : policy==="beat" ? epochs.beat : 0
  const sourceKey=cs+"/"+look.index
  if(!sources[sourceKey])sources[sourceKey]=rng((Math.imul(c.random.seed,2654435761)+epoch*7919+(cs+2)*104729)>>>0)
  const random=sources[sourceKey]
  let value=""
  if(look.dynamic==="rainbow")hue[i]=c.rainbow.offset+tl*360
  else if(look.dynamic){}
  else if(c.mode==="uniform")value=c.uniform
  else if(c.mode==="random")value=hsv(random()*360,.7+.3*random(),.85+.15*random())
  else if(c.mode==="palette"){const list=c.palette.colors;value=list[c.palette.order==="alternate" ? il%list.length : c.palette.order==="sequential" ? Math.min(list.length-1,Math.floor(il*list.length/n)) : Math.floor(random()*list.length)%list.length]}
  else if(c.mode==="gradient")value=sample(sorted(c.gradient.stops),tl)
  else if(c.mode==="rainbow")value=hsv(c.rainbow.offset+tl*360,c.rainbow.saturation/100,c.rainbow.brightness/100)
  color[i]=value
  if(value){const k=look.index+"|"+value;if(keys[k]===undefined)keys[k]=Object.keys(keys).length;group[i]=keys[k]}
  else group[i]=-1
 }
 return {looks:looks,lookOf:lookOf,color:color,hue:hue,group:group,slots:{},active:[],stamp:0,gradients:[],mask:mask,points:points}
}
// Approximate static colour of every bar (for the schematic editor preview).
function previewColors(compiled){
 return compiled.color.map((value,i)=>{
  if(value)return value
  const look=compiled.looks[compiled.lookOf[i]]
  return look.dynamic==="rainbow" ? look.table[Math.floor((((compiled.hue[i]%360)+360)%360)/3)%120] : look.dynamic==="intensity" ? look.table[20] : look.fallback || "#ffffff"
 })
}

// ---- draw -------------------------------------------------------------------------------------
// Shapes return to a start point placed mid-way along a straight side instead of calling
// closePath(): in Qt's Canvas that call costs time proportional to the whole path, and returning
// along a straight edge leaves no visible join.
function quad(ctx,x,y,ux,uy,a,b,h){
 const vx=-uy*h,vy=ux*h,m=(a+b)/2
 ctx.moveTo(x+ux*m+vx,y+uy*m+vy);ctx.lineTo(x+ux*b+vx,y+uy*b+vy);ctx.lineTo(x+ux*b-vx,y+uy*b-vy)
 ctx.lineTo(x+ux*a-vx,y+uy*a-vy);ctx.lineTo(x+ux*a+vx,y+uy*a+vy);ctx.lineTo(x+ux*m+vx,y+uy*m+vy)
}
// Bar with semicircular ends, traced with cubic Béziers (k = 0.5523, within 0.03 % of a circle).
function capsule(ctx,x0,y0,x1,y1,ux,uy,r){
 const vx=-uy*r,vy=ux*r,ax=ux*r,ay=uy*r,k=.5523,mx=(x0+x1)/2,my=(y0+y1)/2
 ctx.moveTo(mx+vx,my+vy);ctx.lineTo(x1+vx,y1+vy)
 ctx.bezierCurveTo(x1+vx+ax*k,y1+vy+ay*k,x1+ax+vx*k,y1+ay+vy*k,x1+ax,y1+ay)
 ctx.bezierCurveTo(x1+ax-vx*k,y1+ay-vy*k,x1-vx+ax*k,y1-vy+ay*k,x1-vx,y1-vy)
 ctx.lineTo(x0-vx,y0-vy)
 ctx.bezierCurveTo(x0-vx-ax*k,y0-vy-ay*k,x0-ax-vx*k,y0-ay-vy*k,x0-ax,y0-ay)
 ctx.bezierCurveTo(x0-ax+vx*k,y0-ay+vy*k,x0+vx-ax*k,y0+vy-ay*k,x0+vx,y0+vy);ctx.lineTo(mx+vx,my+vy)
}
// Same rounded rectangle as Representation.roundedCore, traced without transforms.
function rrect(ctx,x,y,ux,uy,s0,s1,h,r){
 function X(s,q){return x+ux*s-uy*q}
 function Y(s,q){return y+uy*s+ux*q}
 const m=(s0+s1)/2
 ctx.moveTo(X(m,-h),Y(m,-h));ctx.lineTo(X(s1-r,-h),Y(s1-r,-h));ctx.quadraticCurveTo(X(s1,-h),Y(s1,-h),X(s1,-h+r),Y(s1,-h+r))
 ctx.lineTo(X(s1,h-r),Y(s1,h-r));ctx.quadraticCurveTo(X(s1,h),Y(s1,h),X(s1-r,h),Y(s1-r,h))
 ctx.lineTo(X(s0+r,h),Y(s0+r,h));ctx.quadraticCurveTo(X(s0,h),Y(s0,h),X(s0,h-r),Y(s0,h-r))
 ctx.lineTo(X(s0,-h+r),Y(s0,-h+r));ctx.quadraticCurveTo(X(s0,-h),Y(s0,-h),X(s0+r,-h),Y(s0+r,-h));ctx.lineTo(X(m,-h),Y(m,-h))
}
// Adds bar i to the current path. inset = 0 traces the footprint the original renderer paints;
// inset > 0 traces the outline centre line, so an outline of width 2·inset stays inside it.
function trace(ctx,f,i,inset,line){
 const s=f.segments,o=i*4,x0=s[o],y0=s[o+1],x1=s[o+2],y1=s[o+3],w=f.width,p=f.geometry[i]
 if(f.dots){const r=Math.max(0,w*.65-inset);ctx.moveTo(x1+r,y1);ctx.ellipse(x1-r,y1-r,r*2,r*2);return}
 if(line){ctx.moveTo(x0,y0);ctx.lineTo(x1,y1);return}
 const length=Math.hypot(x1-x0,y1-y0),ux=length>1e-6 ? (x1-x0)/length : p.nx*f.direction,uy=length>1e-6 ? (y1-y0)/length : p.ny*f.direction
 const h=Math.max(0,w/2-inset)
 if(f.segmented){
  const size=f.segmentSize,step=size+f.segmentGap
  for(let a=0;a<length-1e-6;a+=step){const b=Math.min(length,a+size);if(b-a>2*inset)quad(ctx,x0,y0,ux,uy,a+inset,b-inset,h)}
 }else if(f.roundedCore){
  const radius=Math.min(w/2,length/2)*f.rounding/100,s0=inset,s1=Math.max(inset,length-inset)
  rrect(ctx,x0,y0,ux,uy,s0,s1,h,Math.max(0,Math.min(radius-inset,h,(s1-s0)/2)))
 }else if(f.roundCap)capsule(ctx,x0,y0,x1,y1,ux,uy,h)
 else{const a=Math.min(inset,length/2);quad(ctx,x0,y0,ux,uy,a,length-a,h)}
}
function barGradient(ctx,c,f,i,stops){
 let g=c.gradients[i]
 if(!g){const axis=f.axis(i);g=ctx.createLinearGradient(axis[0],axis[1],axis[2],axis[3]);for(const stop of stops)g.addColorStop(stop.pos,stop.color);c.gradients[i]=g}
 return g
}
const NEON=[[1,.1],[.55,.18],[.25,.32]]
// Indexed loops and plain objects on purpose: Map and for…of are slow in Qt's JS engine.
function lines(ctx,f,list){const s=f.segments;for(let k=0;k<list.length;k++){const o=list[k]*4;ctx.moveTo(s[o],s[o+1]);ctx.lineTo(s[o+2],s[o+3])}}
function shapes(ctx,f,list,inset,line){if(line && !f.dots){lines(ctx,f,list);return}for(let k=0;k<list.length;k++)trace(ctx,f,list[k],inset,line)}
function draw(ctx,c,f){
 const active=c.active,stamp=++c.stamp
 active.length=0
 for(let i=0;i<f.count;i++){
  if(!c.mask[i] || !f.geometry[i])continue
  const look=c.looks[c.lookOf[i]]
  let key,color
  if(!look.dynamic){key=c.group[i];color=c.color[i]}
  else if(look.dynamic==="rainbow"){const b=Math.floor(((((c.hue[i]+f.time*look.speed)%360)+360)%360)/3)%120;key=100000+look.index*1000+b;color=look.table[b]}
  else if(look.dynamic==="intensity"){const b=Math.round(Math.max(0,Math.min(1,f.responses[i]))*31);key=200000+look.index*100+b;color=look.table[b]}
  else{key=300000+look.index;color=""}
  let group=c.slots[key]
  if(!group)group=c.slots[key]={look:look,color:color,indices:[],stamp:0}
  if(group.stamp!==stamp){group.stamp=stamp;group.indices.length=0;active.push(group)}
  group.indices.push(i)
 }
 const alpha=f.alpha,lineFill=!f.dots && !f.segmented && !f.roundedCore,n=active.length
 ctx.shadowBlur=0
 // 1 · Neon halos behind every bar: a few wide, faint strokes per colour group (no blur).
 ctx.lineCap="round";ctx.lineJoin="round"
 for(let k=0;k<n;k++){
  const g=active[k],neon=g.look.neon;if(!neon)continue
  ctx.strokeStyle=neon.color || (neon.fromStroke && g.look.strokeColor) || g.color || g.look.fallback
  ctx.beginPath();shapes(ctx,f,g.indices,0,true)
  for(let p=0;p<3;p++){ctx.lineWidth=f.width+2*neon.radius*f.scale*NEON[p][0];ctx.globalAlpha=Math.min(1,NEON[p][1]*neon.strength)*neon.alpha*alpha;ctx.stroke()}
 }
 // 2 · Fill, batched per colour: one path and one paint call per group.
 ctx.lineCap=f.roundCap ? "round" : "butt";ctx.lineWidth=f.width
 for(let k=0;k<n;k++){
  const g=active[k],look=g.look;if(!look.fillOn)continue
  ctx.globalAlpha=look.fillA*alpha
  if(look.dynamic==="bar"){const list=g.indices;for(let j=0;j<list.length;j++){const i=list[j],grad=barGradient(ctx,c,f,i,look.stops);ctx.beginPath();trace(ctx,f,i,0,lineFill);if(lineFill){ctx.strokeStyle=grad;ctx.stroke()}else{ctx.fillStyle=grad;ctx.fill()}}continue}
  // One paint call per bar: the rasteriser then works on each bar's small bounding box instead of
  // the bounding box of the whole group (the full screen on full edges), which is much cheaper.
  const list=g.indices
  if(lineFill){ctx.strokeStyle=g.color;for(let j=0;j<list.length;j++){const o=list[j]*4,s=f.segments;ctx.beginPath();ctx.moveTo(s[o],s[o+1]);ctx.lineTo(s[o+2],s[o+3]);ctx.stroke()}}
  else{ctx.fillStyle=g.color;for(let j=0;j<list.length;j++){ctx.beginPath();trace(ctx,f,list[j],0,false);ctx.fill()}}
 }
 // 3 · Outline, inset by half its width so it never leaves the bar footprint.
 for(let k=0;k<n;k++){
  const g=active[k],look=g.look;if(!look.strokeOn)continue
  const width=Math.min(look.strokeW*f.scale,f.width)
  ctx.globalAlpha=look.strokeA*alpha;ctx.lineWidth=width;ctx.lineJoin=look.join;ctx.lineCap="butt"
  if(!look.strokeColor && look.dynamic==="bar"){const list=g.indices;for(let j=0;j<list.length;j++){const i=list[j];ctx.strokeStyle=barGradient(ctx,c,f,i,look.stops);ctx.beginPath();trace(ctx,f,i,width/2,false);ctx.stroke()}continue}
  ctx.strokeStyle=look.strokeColor || g.color
  const list=g.indices;for(let j=0;j<list.length;j++){ctx.beginPath();trace(ctx,f,list[j],width/2,false);ctx.stroke()}
 }
 // 4 · Peak markers and the original glints, in each bar's colour.
 if(f.peaks || f.glints)for(let k=0;k<n;k++){
  const g=active[k],look=g.look,visible=look.fillOn ? look.fillA : look.strokeOn ? look.strokeA : 0
  if(!visible)continue
  const color=look.fillOn ? g.color || look.fallback : look.strokeColor || g.color || look.fallback,list=g.indices
  if(f.peaks){ctx.beginPath();const p=f.peaks;for(let j=0;j<list.length;j++){const o=list[j]*4;ctx.moveTo(p[o],p[o+1]);ctx.lineTo(p[o+2],p[o+3])}ctx.strokeStyle=color;ctx.lineWidth=Math.max(.8,f.scale);ctx.globalAlpha=visible*alpha;ctx.lineCap="round";ctx.stroke()}
  if(f.glints && look.fillOn){
   // One fill per glint, as the original: a blurred shadow costs in proportion to its bounding box.
   const r=1.45*f.scale;let any=false
   for(let j=0;j<list.length;j++){
    const i=list[j];if(i%16)continue
    if(!any){ctx.fillStyle=color;ctx.shadowColor=color;ctx.shadowBlur=1.5*f.scale;ctx.globalAlpha=.78*look.fillA*alpha;any=true}
    const o=i*4,ex=f.segments[o+2],ey=f.segments[o+3];ctx.beginPath();ctx.ellipse(ex-r,ey-r,r*2,r*2);ctx.fill()
   }
   if(any)ctx.shadowBlur=0
  }
 }
}
