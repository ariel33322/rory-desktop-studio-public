.pragma library
.import "PathCuts.js" as Cuts
.import "BarAppearance.js" as Appearance
// Per-bar inclination and growth mode of a bars layer, independent of the layer rotation.
// Contract: a bars layer may carry `tilt` = {angle, pivot, bidirectional}; colour spans may
// override the angle with the "tilt" group (appearance.tilt.angle). Layers without `tilt` and
// without tilt spans keep the original geometry exactly: the renderer skips this module.
// The bar's base point and its normal (the distribution of the bars) are never changed here:
// only the segment drawn from them is rotated about the chosen pivot.
const PIVOTS=["base","center","tip"]
function defaults(){return {angle:0,pivot:"base",bidirectional:false}}
function fail(path){throw new Error("Inclinación de barras inválida: "+path)}
function normalize(value){
 if(value===undefined)return defaults()
 if(!value || typeof value!=="object" || Array.isArray(value))fail("raíz")
 const result=defaults()
 if(value.angle!==undefined){if(typeof value.angle!=="number" || !Number.isFinite(value.angle) || value.angle<-180 || value.angle>180)fail("angle");result.angle=value.angle}
 if(value.pivot!==undefined){if(PIVOTS.indexOf(value.pivot)<0)fail("pivot");result.pivot=value.pivot}
 if(value.bidirectional!==undefined){if(typeof value.bidirectional!=="boolean")fail("bidirectional");result.bidirectional=value.bidirectional}
 return result
}
function isDefault(t){return !t || t.angle===0 && t.pivot==="base" && t.bidirectional===false}
// Spans that set their own inclination, in priority order (first in the list wins).
function tiltSpans(layer){return (layer.colorSpans || []).filter(s=>s.enabled && s.overrides.indexOf("tilt")>=0)}
// Whether the renderer needs the tilted path at all for this layer.
function active(layer){
 const t=layer.tilt
 if(t && (t.angle!==0 || t.bidirectional))return true
 return tiltSpans(layer).some(s=>s.appearance.tilt && s.appearance.tilt.angle!==(t ? t.angle : 0))
}
// Per-bar angle table, compiled once per configuration/geometry (like the appearance compile).
// source[i] = index of the span that sets bar i's angle, or -1 for the layer's own angle.
function compile(layer,count,points){
 const t=normalize(layer.tilt),spans=tiltSpans(layer).map(s=>({angle:s.appearance.tilt ? s.appearance.tilt.angle : 0,range:Appearance.spanRange(s,points,count)}))
 const cos=new Array(count),sin=new Array(count),source=new Array(count),memo={}
 for(let i=0;i<count;i++){
  let angle=t.angle,from=-1
  for(let k=0;k<spans.length;k++)if(Cuts.contains(spans[k].range,i/count)){angle=spans[k].angle;from=k;break}
  let cs=memo[angle]
  if(!cs){const r=angle*Math.PI/180;cs=memo[angle]=[Math.cos(r),Math.sin(r)]}
  cos[i]=cs[0];sin[i]=cs[1];source[i]=from
 }
 return {pivot:t.pivot,bidirectional:t.bidirectional,angle:t.angle,cos:cos,sin:sin,source:source,count:count}
}
// Scalar positions along the bar's growth axis u (from its base point): a..b is the drawn
// segment, the result is the pivot. base = where the bar grows from, tip = where it grows to.
function pivot(mode,a,b,base,tip){return mode==="center" ? (a+b)/2 : mode==="tip" ? tip : base}
// Writes the tilted segment of bar i into out[o..o+3]. (x,y) base point, (ux,uy) unit growth
// axis, a..b the untilted segment along it, s the pivot scalar.
function place(table,i,x,y,ux,uy,a,b,s,out,o){
 const c=table.cos[i],n=table.sin[i],vx=ux*c-uy*n,vy=ux*n+uy*c,px=x+ux*s,py=y+uy*s
 out[o]=px+vx*(a-s);out[o+1]=py+vy*(a-s);out[o+2]=px+vx*(b-s);out[o+3]=py+vy*(b-s)
}
// Point at scalar q of bar i's tilted axis (peak markers), and its tilted unit direction.
function pointAt(table,i,x,y,ux,uy,q,s,out){
 const c=table.cos[i],n=table.sin[i],vx=ux*c-uy*n,vy=ux*n+uy*c
 out[0]=x+ux*s+vx*(q-s);out[1]=y+uy*s+vy*(q-s);out[2]=vx;out[3]=vy
}
// Extra reach (multiple of the bar length) a tilted layer may cover around its path.
function reach(layer){
 const t=layer.tilt
 if(!active(layer))return 1
 return t && t.pivot==="tip" ? 2 : 1
}
