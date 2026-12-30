.pragma library
.import "IndependentCurve.js" as Curve
function build(settings,cx,cy,rx,ry,scale,count,waves){
 const shape=settings.visualizerGeometry
 const custom=(shape==="wave" && Curve.hasAdvancedWave(settings.visualizerShapeData)) || settings.visualizerShapeMode==="independent" && Curve.hasStoredVertices(settings.visualizerShapeData,shape,settings.visualizerIndependentVertices)
 const usePath=shape!=="circle" && shape!=="ellipse" || custom
 const vertices=custom ? Curve.readVertices(settings.visualizerShapeData,shape,settings.visualizerIndependentVertices) : Curve.defaultVertices(shape)
 const gap=(3+settings.visualizerOffset)*scale,result=[]
 if(waves && shape==="wave" && Curve.hasAdvancedWave(settings.visualizerShapeData)){
  const edges=vertices.length/2,perEdge=Math.max(1,Math.floor(count/edges))
  for(let edge=0;edge<edges;edge++)for(let i=0;i<perEdge;i++){
   const p=Curve.pointOnEdge(shape,edge,i/perEdge,vertices,rx,ry,cx,cy,settings.visualizerOrientation)
   result.push({x:p.x+p.nx*gap,y:p.y+p.ny*gap,nx:p.nx,ny:p.ny,angle:0,t:(edge+i/perEdge)/edges})
  }
  return result
 }
 if(waves && !Curve.isSmoothShape(shape)){
  const edges=Curve.controlCount(shape),perEdge=Math.max(1,Math.floor(count/edges)),lengths=[];let total=0
  for(let edge=0;edge<edges;edge++){const n=(edge+1)%edges;const length=Math.hypot((vertices[n*2]-vertices[edge*2])*rx,(vertices[n*2+1]-vertices[edge*2+1])*ry);lengths.push(length);total+=length}
  let distance=0
  for(let edge=0;edge<edges;edge++){
   for(let i=0;i<perEdge;i++){const p=Curve.pointOnEdge(shape,edge,i/perEdge,vertices,rx,ry,cx,cy,settings.visualizerOrientation);result.push({x:p.x+p.nx*gap,y:p.y+p.ny*gap,nx:p.nx,ny:p.ny,angle:0,t:(distance+lengths[edge]*i/perEdge)/Math.max(1e-9,total)})}
   distance+=lengths[edge]
  }
  return result
 }
 for(let i=0;i<count;i++){
  const angle=Math.PI*2*(i+.5)/count-Math.PI/2+settings.visualizerOrientation*Math.PI/180
  let p
  if(usePath)p=Curve.barGeometry(i,count,shape,vertices,rx,ry,cx,cy,settings.visualizerOrientation)
  else{const c=Math.cos(angle),s=Math.sin(angle),n=Math.hypot(c/rx,s/ry);p={x:cx+c*rx,y:cy+s*ry,nx:c/rx/n,ny:s/ry/n}}
  result.push({x:p.x+p.nx*gap,y:p.y+p.ny*gap,nx:p.nx,ny:p.ny,angle:angle,t:i/count})
 }
 return result
}

function linearDefaults() {
 return {direction:"horizontal",edge:"free",x:50,y:70,inset:12,length:700,height:100,thickness:5,gap:3,count:96}
}
// Linear geometry contract (shared by renderer, editor, cuts and profiles).
// Optional keys added after v1.1 keep older shells compatible: span:"segment"|"sides" and
// sides:{top,right,bottom,left}. An older shell ignores them and draws the stored single edge.
const LINEAR_RANGES=[["x",0,100],["y",0,100],["inset",0,4096],["length",24,4096],
    ["height",1,2160],["thickness",1,100],["gap",0,100],["count",24,384]]
const SIDE_ORDER=["top","right","bottom","left"]
function linearParse(data) {
 let value
 if(typeof data!=="string" || data.trim()==="")return {config:null,error:"Geometría lineal vacía",migrated:[]}
 try { value=JSON.parse(data) } catch (_) { return {config:null,error:"Geometría lineal: JSON no válido",migrated:[]} }
 if(!value || typeof value!=="object" || Array.isArray(value))return {config:null,error:"Geometría lineal: no es un objeto",migrated:[]}
 const defaults=linearDefaults(),config=Object.assign({},value),migrated=[]
 for(const key of Object.keys(defaults))if(value[key]===undefined){config[key]=defaults[key];migrated.push(key)}
 if(!["horizontal","vertical"].includes(config.direction))return {config:null,error:"Geometría lineal: orientación no válida",migrated:migrated}
 if(!["free","top","bottom","left","right"].includes(config.edge))return {config:null,error:"Geometría lineal: colocación no válida",migrated:migrated}
 for(const [key,min,max] of LINEAR_RANGES)
  if(typeof config[key]!=="number" || !Number.isFinite(config[key]) || config[key]<min || config[key]>max)
   return {config:null,error:"Geometría lineal: "+key+" fuera de rango ("+min+"–"+max+")",migrated:migrated}
 if(!Number.isInteger(config.count))return {config:null,error:"Geometría lineal: count debe ser entero",migrated:migrated}
 if(config.span!==undefined && !["segment","sides"].includes(config.span))return {config:null,error:"Geometría lineal: modo de tramo no válido",migrated:migrated}
 if(config.sides!==undefined){
  if(!config.sides || typeof config.sides!=="object" || Array.isArray(config.sides)
     || !SIDE_ORDER.every(side=>config.sides[side]===undefined || typeof config.sides[side]==="boolean"))
   return {config:null,error:"Geometría lineal: selección de bordes no válida",migrated:migrated}
 }
 if(config.span==="sides" && !linearSides(config).length)return {config:null,error:"Geometría lineal: selecciona al menos un borde",migrated:migrated}
 return {config:config,error:"",migrated:migrated}
}
function linearConfig(data) {
 const parsed=linearParse(data)
 return parsed.error ? null : parsed.config
}
// Ordered clockwise selection of full screen sides, or [] for the single-segment modes.
function linearSides(config) {
 if(!config || config.span!=="sides" || !config.sides)return []
 return SIDE_ORDER.filter(side=>config.sides[side]===true)
}
// The single count used by every bar consumer (renderer, cut mask, cut editor, labels).
// Each layer may keep its own count per mode (layer.counts); without one it uses the base value
// of the design, so designs saved before per-layer counts look the same.
function countMode(settings) { return settings.visualizerEffect==="linear" ? "linear" : "radial" }
function effectiveCount(settings,layer) {
 const linear=countMode(settings)==="linear",own=layer && layer.counts ? layer.counts[countMode(settings)] : undefined
 const raw=own!==undefined ? own : linear ? (settings.visualizerLinear || linearDefaults()).count : settings.visualizerBarCount
 return Math.max(24,Math.min(384,Math.round(Number(raw) || 24)))
}
function linearFrame(config,width,height) {
 const horizontal=config.edge==="free" ? config.direction==="horizontal" : config.edge==="top" || config.edge==="bottom"
 const along=horizontal ? width : height, across=horizontal ? height : width
 const length=Math.min(along,config.length), depth=Math.min(across,config.height)
 const reverse=config.edge==="bottom" || config.edge==="right"
 const offset=Math.min(Math.max(0,across-depth),config.inset)
 const start=(along-length)*(horizontal ? config.x : config.y)/100
 const base=config.edge==="free" ? (across-depth)*(horizontal ? config.y : config.x)/100
     : reverse ? across-offset : offset
 return {horizontal,length,depth,start,base,reverse,along,across}
}
function linearPoints(frame,count) {
 return Array.from({length:count},(_,i)=>{
  const coordinate=frame.start+(i+.5)*frame.length/count, normal=frame.reverse ? -1 : 1
  return {x:frame.horizontal ? coordinate : frame.base,y:frame.horizontal ? frame.base : coordinate,
    nx:frame.horizontal ? 0 : normal,ny:frame.horizontal ? normal : 0,angle:2*Math.PI*i/count,t:i/count}
 })
}

function linearCenter(frame) {
 if(frame.sides)return {x:frame.width/2,y:frame.height/2}
 return {x:frame.horizontal ? frame.start+frame.length/2 : frame.base,y:frame.horizontal ? frame.base : frame.start+frame.length/2}
}
// Full-side layout: each selected side spans the whole screen edge (corner to corner); the inset
// only moves its base line perpendicularly inward. The path runs clockwise through the selected sides. Contiguous sides form one run whose corners are mitred: a bar at
// distance d from a joined corner may grow at most d (minus half its width, at draw time), so the
// two sides meet on the corner diagonal without gaps or overlaps. Bars are spread uniformly by
// length inside each run; runs share the count in proportion to their length.
function sidesLayout(config,width,height,count) {
 const sides=linearSides(config),selected=side=>sides.includes(side)
 const inset=Math.max(0,Math.min(config.inset,Math.min(width,height)/2-1))
 let depth=config.height
 for(const side of sides){
  const across=side==="top" || side==="bottom" ? height : width
  const opposite=selected({top:"bottom",bottom:"top",left:"right",right:"left"}[side])
  depth=Math.min(depth,Math.max(0,(opposite ? across/2 : across)-inset))
 }
 // Base lines sit at the inset; along the edge every side covers the full screen length.
 const geometry={top:{ax:0,ay:inset,dx:1,dy:0,nx:0,ny:1,length:width},right:{ax:width-inset,ay:0,dx:0,dy:1,nx:-1,ny:0,length:height},
     bottom:{ax:width,ay:height-inset,dx:-1,dy:0,nx:0,ny:-1,length:width},left:{ax:inset,ay:height,dx:0,dy:-1,nx:1,ny:0,length:height}}
 // Contiguous runs in clockwise order; a full selection is one closed loop starting top-left.
 const runs=[]
 if(sides.length===4)runs.push({sides:SIDE_ORDER.slice(),closed:true})
 else for(let i=0;i<4;i++){
  const side=SIDE_ORDER[i]
  if(!selected(side) || selected(SIDE_ORDER[(i+3)%4]))continue
  const run={sides:[],closed:false}
  for(let k=i;selected(SIDE_ORDER[k%4]) && run.sides.length<4;k++)run.sides.push(SIDE_ORDER[k%4])
  runs.push(run)
 }
 for(const run of runs)run.length=run.sides.reduce((sum,side)=>sum+geometry[side].length,0)
 const total=runs.reduce((sum,run)=>sum+run.length,0)
 // Allocation per side (explicit rule): a selected side shorter than 1 logical px is degenerate
 // and gets no bars; every other selected side gets one bar, and the rest of the count is shared
 // in proportion to side length by largest remainder, so the requested total is kept exactly.
 // (If the count were smaller than the number of usable sides, the longest sides would win;
 // the minimum count of 24 makes that impossible with four sides.)
 const usable=sides.filter(side=>geometry[side].length>=1)
 const allocation={top:0,right:0,bottom:0,left:0}
 if(count<usable.length)usable.slice().sort((a,b)=>geometry[b].length-geometry[a].length).slice(0,count).forEach(side=>allocation[side]=1)
 else if(usable.length){
  const rest=count-usable.length,usableLength=usable.reduce((sum,side)=>sum+geometry[side].length,0),shares=[]
  let assigned=0
  for(const side of usable){const exact=rest*geometry[side].length/usableLength,whole=Math.floor(exact);allocation[side]=1+whole;assigned+=whole;shares.push({side:side,rest:exact-whole})}
  shares.sort((a,b)=>b.rest-a.rest || SIDE_ORDER.indexOf(a.side)-SIDE_ORDER.indexOf(b.side)).slice(0,rest-assigned).forEach(share=>allocation[share.side]++)
 }
 // Bars are spread uniformly inside each side (half a step from each end), numbered along the
 // runs in path order. At a corner joining two selected sides a bar at distance d may grow at
 // most d (minus half its width at draw time): the sides meet on the diagonal.
 const points=[]
 let pitch=Infinity
 for(const run of runs)for(let k=0;k<run.sides.length;k++){
  const side=run.sides[k],g=geometry[side],n=allocation[side]
  if(!n)continue
  const step=g.length/n
  pitch=Math.min(pitch,step)
  const joinedBefore=(run.closed || k>0) && allocation[run.sides[(k+run.sides.length-1)%run.sides.length]]>0
  const joinedAfter=(run.closed || k<run.sides.length-1) && allocation[run.sides[(k+1)%run.sides.length]]>0
  for(let j=0;j<n;j++){
   const s=(j+.5)*step,i=points.length
   // Joined corners meet where the two base lines cross, at the inset from each end. A bar past
   // that point (in the outer strip between the base line and the screen edge) cannot meet the
   // other side's bars; one within half a bar of it is held at zero length.
   const corner=v=>v>=0 ? v : v<=-config.thickness/2 ? Infinity : 0
   const limit=Math.min(joinedBefore ? corner(s-inset) : Infinity,joinedAfter ? corner(g.length-inset-s) : Infinity)
   points.push({x:g.ax+g.dx*s,y:g.ay+g.dy*s,nx:g.nx,ny:g.ny,angle:2*Math.PI*i/count,t:i/count,
       limit:Number.isFinite(limit) ? limit : undefined,side:side})
  }
 }
 // Width cap: on every side, the bar farthest from a joined corner keeps a useful length (at
 // least half of its corner allowance), so a short side is never represented by a zero bar.
 let widthCap=Infinity
 for(const side of usable){
  const limits=points.filter(point=>point.side===side).map(point=>point.limit===undefined ? Infinity : point.limit)
  if(limits.length)widthCap=Math.min(widthCap,Math.max(...limits))
 }
 const frame={sides:sides,allocation:allocation,inset:inset,depth:depth,width:width,height:height,closed:sides.length===4,
     horizontal:false,reverse:false,length:total,pitch:Number.isFinite(pitch) ? pitch : 0,widthCap:widthCap}
 return {frame:frame,points:points}
}
// Single entry point for every linear consumer: frame, untransformed points and transform centre.
function linearLayout(config,width,height,count) {
 if(linearSides(config).length){
  const result=sidesLayout(config,width,height,count)
  result.center=linearCenter(result.frame);result.closed=result.frame.closed
  return result
 }
 const frame=linearFrame(config,width,height)
 frame.pitch=frame.length/count
 return {frame:frame,points:linearPoints(frame,count),center:linearCenter(frame),closed:false}
}
// Effective bar footprint for a linear layer. Thickness yields to the minimum separation; when
// even 0.25 px no longer fits, the separation yields instead, so bars never overlap their cell.
function linearMetrics(config,frame,scale,testMode) {
 const cell=frame.pitch*scale,want=config.thickness*scale,room=cell-config.gap*scale
 const cap=frame.widthCap===undefined ? Infinity : frame.widthCap*scale
 const width=Math.max(0,Math.min(want,cap,Math.max(room,Math.min(cell,.25))))
 const floor=Math.min(testMode ? 9 : 3,frame.depth)
 return {cell:cell,width:width,gap:Math.max(0,cell-width),depth:frame.depth,floor:floor,
     thicknessLimited:width<want-1e-9,gapLimited:room<Math.min(cell,.25)-1e-9}
}
// Pointer rotation helpers: shortest signed step in degrees between two atan2 angles (radians),
// and wrapping into [-180, 180] (keeping +180 when coming from the positive side).
function angleStep(from,to) { return ((((to-from)*180/Math.PI)%360)+540)%360-180 }
function wrapDegrees(value) { const wrapped=((value+180)%360+360)%360-180; return wrapped===-180 && value>0 ? 180 : wrapped }
