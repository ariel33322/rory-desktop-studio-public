.pragma library
// Wave layers. `mode` drives the basic displacement; `representation` (the layer style) selects
// the composite effects: aurora curtains, spectral trails, bass shock rings and helix.
const TAU=Math.PI*2
// The phase wraps where every multiplier used below (multiples of 0.1) completes whole turns, so
// the movement never jumps.
const PHASE_WRAP=TAU*10
function create(){return {phase:0,energy:0,glowEnergy:0,values:[],scratch:[],history:[],clock:0,interval:.09,
 rings:[],bassAverage:0,hold:0,quiet:0,live:[],slow:[],bands:[0,0,0],bandSlow:[0,0,0]}}
function step(state,params,levels,energy,dt){
 dt=Math.max(0,Math.min(.05,dt))
 const retain=params.temporal/100,rate=retain===0 ? 1 : 1-Math.pow(retain,dt/.016)
 const gain=params.sensitivity/100
 const target=Math.max(0,Math.min(1,energy*gain))
 state.energy+=(target-state.energy)*rate
 if(params.glowEnabled){const g=params.glowSmoothing/100,k=g===0 ? 1 : 1-Math.pow(g,dt/.016);state.glowEnergy+=(energy-state.glowEnergy)*k}
 else state.glowEnergy=0
 if(state.values.length!==levels.length){state.values=Array(levels.length).fill(0);state.scratch=Array(levels.length).fill(0);state.history=[]}
 const radius=Math.round(params.spatial)
 for(let i=0;i<levels.length;i++){
  let sum=0
  for(let j=-radius;j<=radius;j++)sum+=levels[(i+j+levels.length)%levels.length]
  state.scratch[i]=Math.max(0,Math.min(1,sum/(radius*2+1)*gain))
 }
 for(let i=0;i<levels.length;i++)state.values[i]+=(state.scratch[i]-state.values[i])*rate
 const lively=isLively(params)
 if(lively)stepLive(state,dt)
 // Lively waves also travel with the music; speed 0 still means no travel.
 const push=lively ? Math.min(1.5,params.speed)*(1.5*state.bands[0]+state.bands[1]) : 0
 state.phase=(state.phase+(params.speed+push)*dt)%PHASE_WRAP
 if(params.representation==="trails")stepTrails(state,params,dt)
 else if(state.history.length)state.history=[]
 if(params.representation==="shock")stepRings(state,params,levels,gain,dt)
 else if(state.rings.length)state.rings=[]
}
// Continuous, fluid and spectral waves follow each band and its attacks instead of the mean volume.
function isLively(params){const r=params.representation;return r==="continuous" || r==="fluid" || r==="spectral"}
// Lifts quiet levels and stresses what rises above its own recent average, so dense music keeps
// moving. Silence gives exactly 0.
function punch(level,slow){
 return level<=.004 ? 0 : Math.max(0,Math.min(1.2,.75*Math.pow(level-.004,.65)+1.5*(level-slow)))
}
function stepLive(state,dt){
 const n=state.values.length,follow=1-Math.exp(-dt/.35)
 if(state.live.length!==n){state.live=Array(n).fill(0);state.slow=state.values.slice()}
 for(let i=0;i<n;i++){
  const v=state.values[i]
  state.live[i]=punch(v,state.slow[i]);state.slow[i]+=(v-state.slow[i])*follow
 }
 // Bass, mids and treble; the upper bands carry less energy, so they weigh more.
 for(let b=0;b<3;b++){
  const from=Math.floor(n*[0,.15,.5][b]),to=Math.max(from+1,Math.floor(n*[.15,.5,1][b]))
  let sum=0
  for(let i=from;i<to && i<n;i++)sum+=state.values[i]
  const v=Math.min(1,sum/(to-from)*[1,1.4,2][b])
  state.bands[b]=punch(v,state.bandSlow[b]);state.bandSlow[b]+=(v-state.bandSlow[b])*follow
 }
}
// Reach in px: small settings gain the most, the maximum (120) stays where it was.
function livelyReach(params){return 120*(1-Math.pow(1-Math.min(1,params.amplitude*params.intensity/12000),2.6))}
function livelyDisplacement(state,params,fraction){
 const phase=fraction*TAU,p=state.phase
 let response
 if(params.mode==="spectral")response=sample(state.live,fraction,params.mirror)*(1+.2*Math.sin(phase*6-p*2))
 else{
  // Each band drives its own ripple, and they travel at different speeds and directions.
  const b=state.bands,c=params.cycles || 3,c2=Math.max(c,Math.min(24,c*2)),c3=Math.max(c,Math.min(24,c*3))
  response=(.7*b[0]+.3*b[1])*Math.sin(phase*c+p)+.35*b[1]*Math.sin(phase*c2-p*1.6)+.25*b[2]*Math.sin(phase*c3+p*2.3)
  if(params.fluidness)response+=params.fluidness*(.35*b[0]*Math.sin(phase*7-p*.7)+.6*(sample(state.live,fraction,params.mirror)-.5*b[1]))
 }
 return response*livelyReach(params)*params.direction
}
// Recent spectra, newest first. Arrays are recycled, so a running trail allocates nothing.
function stepTrails(state,params,dt){
 state.interval=.09/Math.max(.15,params.speed);state.clock+=dt
 while(state.history.length>params.echoes)state.history.pop()
 if(state.history.length && state.clock<state.interval)return
 state.clock%=state.interval
 const slot=state.history.length>=params.echoes ? state.history.pop() : Array(state.values.length)
 for(let i=0;i<state.values.length;i++)slot[i]=state.values[i]
 state.history.unshift(slot)
}
// A ring leaves the figure on each bass onset; sustained sound without onsets still breathes.
function stepRings(state,params,levels,gain,dt){
 const bands=Math.max(1,Math.round(levels.length*.12))
 let bass=0
 for(let i=0;i<bands;i++)bass+=levels[i]
 bass=Math.max(0,Math.min(1,bass/bands*gain))
 const life=ringLife(params)
 for(const ring of state.rings)ring.age+=dt
 state.rings=state.rings.filter(ring=>ring.age<life)
 state.hold=Math.max(0,state.hold-dt);state.quiet+=dt
 const onset=bass>.08 && bass>state.bassAverage*1.18+.015
 if(state.hold===0 && (onset || state.quiet>1.6 && state.energy>.05)){
  state.rings.push({age:0,strength:onset ? Math.min(1,.45+(bass-state.bassAverage)*3) : .35})
  if(state.rings.length>params.echoes)state.rings.shift()
  state.hold=.18;state.quiet=0
 }
 state.bassAverage+=(bass-state.bassAverage)*Math.min(1,dt*4)
}
function ringLife(params){return 1.2/Math.max(.2,params.speed)}
// Interpolated spectrum at a path fraction. Mirrored: bass at both ends, treble in the middle.
function sample(values,fraction,mirror){
 const n=values.length;if(!n)return 0
 const f=fraction-Math.floor(fraction),u=mirror ? (1-Math.abs(1-2*f))*(n-1) : f*n
 const i=Math.min(n-1,Math.floor(u)),next=mirror ? Math.min(n-1,i+1) : (i+1)%n
 return values[i]+(values[next]-values[i])*(u-i)
}
function displacement(state,params,index,count){
 const fraction=index/count,phase=fraction*TAU
 if(isLively(params))return livelyDisplacement(state,params,fraction)
 let response
 if(params.mode==="pulse")response=state.energy*(.8+.2*Math.sin(state.phase))
 else if(params.mode==="spectral"){
  response=sample(state.values,fraction,params.mirror)
  if(params.representation==="spectrumLine")response-=state.energy*.5
 }
 else {
  response=state.energy*Math.sin(phase*(params.cycles || 3)+state.phase)
  if(params.fluidness)response+=params.fluidness*(.35*state.energy*Math.sin(phase*7-state.phase*.7)+.5*(sample(state.values,fraction,params.mirror)-state.energy))
 }
 return response*params.amplitude*params.intensity/100*params.direction
}

// --- Path building -------------------------------------------------------------------------
let sx=[],sy=[],bx=[],by=[],hx=[],hy=[],sm=[]
function ensure(arr,n){if(arr.length<n)arr.length=n;return arr}
function fractionOf(path,i,total){return path[i].t===undefined ? i/total : path[i].t}
function fillSmooth(path,sharp){
 const n=path.length
 ensure(sm,n)
 if(sharp || n<4){for(let i=0;i<n;i++)sm[i]=0;return}
 for(let i=0;i<n;i++){
  const a=path[(i+n-1)%n],b=path[i],c=path[(i+1)%n]
  sm[i]=(a.nx*b.nx+a.ny*b.ny>.9 && b.nx*c.nx+b.ny*c.ny>.9) ? 1 : 0
 }
}
// Curves through the points where the figure is smooth; real corners (and `sharp`) stay straight.
function traceCurve(ctx,xs,ys,n,closed,sharp){
 if(!n)return
 if(closed){
  ctx.moveTo((xs[n-1]+xs[0])*.5,(ys[n-1]+ys[0])*.5)
  for(let i=0;i<n;i++){
   const next=i+1<n ? i+1 : 0
   const px=xs[i],py=ys[i],mx=(px+xs[next])*.5,my=(py+ys[next])*.5
   if(!sharp && sm[i])ctx.quadraticCurveTo(px,py,mx,my)
   else{ctx.lineTo(px,py);ctx.lineTo(mx,my)}
  }
  ctx.closePath()
 }else{
  ctx.moveTo(xs[0],ys[0])
  for(let i=1;i<n-1;i++){
   const px=xs[i],py=ys[i],mx=(px+xs[i+1])*.5,my=(py+ys[i+1])*.5
   if(!sharp && sm[i])ctx.quadraticCurveTo(px,py,mx,my)
   else{ctx.lineTo(px,py);ctx.lineTo(mx,my)}
  }
  if(n>1)ctx.lineTo(xs[n-1],ys[n-1])
 }
}
function tracePoly(ctx,xs,ys,n,closed){
 if(!n)return
 ctx.moveTo(xs[0],ys[0])
 for(let i=1;i<n;i++)ctx.lineTo(xs[i],ys[i])
 if(closed)ctx.closePath()
}
function fillDisplaced(path,total,scale,offset,ox,oy){
 const n=path.length
 ensure(ox,n);ensure(oy,n)
 for(let i=0;i<n;i++){
  const p=path[i],d=offset(fractionOf(path,i,total))*scale
  ox[i]=p.x+p.nx*d;oy[i]=p.y+p.ny*d
 }
 return n
}
function line(ctx,paths,total,closed,scale,offset,sharp){
 ctx.beginPath()
 for(const path of paths){
  const n=fillDisplaced(path,total,scale,offset,sx,sy)
  fillSmooth(path,sharp)
  traceCurve(ctx,sx,sy,n,closed,sharp)
 }
}
// Area between two displaced copies of the path. The inner edge runs backwards: a hole when closed.
function ribbon(ctx,paths,total,closed,scale,outer,inner,sharp){
 ctx.beginPath()
 for(const path of paths){
  const n=fillDisplaced(path,total,scale,outer,sx,sy)
  fillDisplaced(path,total,scale,inner,bx,by)
  fillSmooth(path,sharp)
  traceCurve(ctx,sx,sy,n,closed,sharp)
  for(let i=n-1;i>=0;i--)if(closed && i===n-1)ctx.moveTo(bx[i],by[i]);else ctx.lineTo(bx[i],by[i])
  ctx.closePath()
 }
 ctx.fill()
}

// --- Colour --------------------------------------------------------------------------------
function hexOffset(s){return s.length===9 ? 3 : 1}
function mix(a,b,t){
 if(!b || a===b || t<=0)return a
 if(t>=1)return b
 const clamped=Math.max(0,Math.min(1,t))
 const oa=hexOffset(a),ob=hexOffset(b)
 if(a.length<oa+6 || b.length<ob+6 || a[0]!=="#" || b[0]!=="#")return a
 let result="#"
 for(const k of [0,2,4]){
  const u=parseInt(a.slice(oa+k,oa+k+2),16),v=parseInt(b.slice(ob+k,ob+k+2),16)
  if(!Number.isFinite(u) || !Number.isFinite(v))return a
  result+=Math.max(0,Math.min(255,Math.round(u+(v-u)*clamped))).toString(16).padStart(2,"0")
 }
 return result
}
function blend(ctx,points,color,accent){
 if(!accent)return color
 let x0=Infinity,y0=Infinity,x1=-Infinity,y1=-Infinity
 for(const p of points){x0=Math.min(x0,p.x);y0=Math.min(y0,p.y);x1=Math.max(x1,p.x);y1=Math.max(y1,p.y)}
 const gradient=ctx.createLinearGradient(x0,y0,x1,y1)
 gradient.addColorStop(0,color);gradient.addColorStop(1,accent);return gradient
}

// --- Drawing -------------------------------------------------------------------------------
// Strokes the current path: two wide translucent halos (when enabled) and the crisp core.
function strokeLine(ctx,state,params,scale,width,alpha){
 if(params.glowEnabled && params.glow>0 && params.glowIntensity>0 && params.glowSensitivity>0){
  const halo=Math.min(.78,Math.pow(Math.max(0,state.glowEnergy),.65)*params.glowSensitivity/100*params.glowIntensity/100*1.8)*alpha
  ctx.lineWidth=(width+params.glow*4)*scale;ctx.globalAlpha=halo*.22;ctx.stroke()
  ctx.lineWidth=(width+params.glow*1.2)*scale;ctx.globalAlpha=halo*.5;ctx.stroke()
 }
 ctx.lineWidth=width*scale;ctx.globalAlpha=alpha;ctx.stroke()
}
function drawAurora(ctx,state,params,paths,total,closed,scale,color,accent,alpha){
 const curtains=Math.min(5,params.echoes),reach=params.intensity/100*params.direction,p=state.phase,slices=4
 const presence=alpha*(.12+.88*Math.min(1,state.energy*2.2))
 const baseAmp=params.amplitude*.35*reach,heightScale=params.spread*reach
 const energyPart=.2+.6*state.energy,alphaNorm=presence*.62/(slices*Math.sqrt(curtains))
 const values=state.values,mirror=params.mirror
 for(let k=0;k<curtains;k++){
  const col=mix(color,accent || color,curtains===1 ? 0 : k/(curtains-1))
  const w1=TAU*(k+1),p1=p*.5+k*1.7,w2=TAU*(2+k),p2=p*(.6+.2*k)+k*2.1,w3=TAU*(5+2*k),p3=-p*1.3+k
  ctx.fillStyle=col;ctx.strokeStyle=col
  for(const path of paths){
   const n=path.length
   if(!n)continue
   ensure(bx,n);ensure(by,n);ensure(hx,n);ensure(hy,n);ensure(sx,n);ensure(sy,n)
   const dense=n>=48
   if(!dense)fillSmooth(path,false)
   // Precompute base curve and height vector once per curtain instead of per slice.
   for(let i=0;i<n;i++){
    const pt=path[i],f=fractionOf(path,i,total)
    const b=baseAmp*Math.sin(w1*f+p1)*scale
    const h=heightScale*(energyPart+.9*sample(values,f,mirror))*(.6+.4*Math.sin(w2*f+p2))*(.75+.25*Math.sin(w3*f+p3))*scale
    bx[i]=pt.x+pt.nx*b;by[i]=pt.y+pt.ny*b
    hx[i]=pt.nx*h;hy[i]=pt.ny*h
   }
   // Nested slices accumulate at the base and fade towards the tip, like a real curtain.
   for(let s=1;s<=slices;s++){
    const frac=s/slices
    for(let i=0;i<n;i++){sx[i]=bx[i]+hx[i]*frac;sy[i]=by[i]+hy[i]*frac}
    ctx.globalAlpha=alphaNorm*(1.5-.25*s)
    ctx.beginPath()
    if(dense)tracePoly(ctx,sx,sy,n,closed)
    else traceCurve(ctx,sx,sy,n,closed,false)
    for(let i=n-1;i>=0;i--)if(closed && i===n-1)ctx.moveTo(bx[i],by[i]);else ctx.lineTo(bx[i],by[i])
    ctx.closePath()
    ctx.fill()
   }
   ctx.beginPath()
   if(dense)tracePoly(ctx,bx,by,n,closed)
   else traceCurve(ctx,bx,by,n,closed,false)
   strokeLine(ctx,state,params,scale,params.thickness,presence*.6)
  }
 }
}
function drawTrails(ctx,state,params,paths,total,closed,scale,color,accent,alpha){
 const reach=params.intensity/100*params.direction,offset=values=>f=>sample(values,f,params.mirror)*params.amplitude*reach
 // Oldest first: the live spectrum always ends on top.
 for(let k=state.history.length-1;k>=0;k--){
  const age=Math.min(1,(k+state.clock/state.interval)/params.echoes),shape=offset(state.history[k]),drift=age*params.spread*params.direction
  if(age>=1)continue
  ctx.strokeStyle=mix(color,accent || color,age)
  ctx.lineWidth=params.thickness*(1-age*.55)*scale;ctx.globalAlpha=alpha*.7*Math.pow(1-age,1.6)
  line(ctx,paths,total,closed,scale,f=>shape(f)*(1-age*.25)+drift,false);ctx.stroke()
 }
 ctx.strokeStyle=color;line(ctx,paths,total,closed,scale,offset(state.values),false)
 strokeLine(ctx,state,params,scale,params.thickness,alpha)
}
function drawShock(ctx,state,params,paths,total,closed,scale,color,accent,alpha){
 const life=ringLife(params),reach=params.intensity/100*params.direction
 for(const ring of state.rings){
  const age=ring.age/life,distance=(1-Math.pow(1-age,2.4))*params.spread*(.5+.5*ring.strength)*params.direction
  ctx.strokeStyle=mix(color,accent || color,age)
  line(ctx,paths,total,closed,scale,f=>distance+sample(state.values,f,params.mirror)*params.amplitude*.35*(1-age)*reach,false)
  strokeLine(ctx,state,params,scale,params.thickness*(1+1.6*ring.strength)*(1-age*.75),alpha*ring.strength*Math.pow(1-age,1.5))
 }
 ctx.strokeStyle=color;line(ctx,paths,total,closed,scale,f=>displacement(state,params,f,1),false)
 strokeLine(ctx,state,params,scale,params.thickness,alpha)
}
function drawHelix(ctx,state,params,paths,total,closed,scale,color,accent,alpha){
 const strands=Math.max(2,Math.min(6,params.echoes)),reach=params.intensity/100*params.direction
 for(let k=0;k<strands;k++){
  ctx.strokeStyle=mix(color,accent || color,k/(strands-1))
  line(ctx,paths,total,closed,scale,f=>(params.amplitude*(.3+.7*Math.min(1,state.energy*1.6))+params.spread*sample(state.values,f,params.mirror))
   *Math.sin(TAU*f*params.cycles+state.phase+k*TAU/strands)*reach,false)
  strokeLine(ctx,state,params,scale,params.thickness,alpha)
 }
}
const effects={aurora:drawAurora,trails:drawTrails,shock:drawShock,helix:drawHelix}
function draw(ctx,state,params,points,scale,color,opacity,runs){
 if(!state || !points.length || opacity<=0)return
 const paths=runs || [points],closed=!runs,total=points.length,alpha=opacity/100
 const accent=params.accentEnabled ? params.accent : "",effect=effects[params.representation]
 ctx.save();ctx.shadowBlur=0;ctx.miterLimit=4
 if(effect){ctx.lineJoin="round";effect(ctx,state,params,paths,total,closed,scale,String(color),accent,alpha)}
 else{
  const sharp=params.representation==="spectrumLine",offset=f=>displacement(state,params,f,1),paint=blend(ctx,points,color,accent)
  ctx.lineJoin="miter"
  if(params.fill>0){ctx.fillStyle=paint;ctx.globalAlpha=alpha*params.fill/100;ribbon(ctx,paths,total,closed,scale,offset,()=>0,sharp)}
  ctx.strokeStyle=paint;line(ctx,paths,total,closed,scale,offset,sharp)
  strokeLine(ctx,state,params,scale,params.thickness,alpha)
 }
 ctx.restore()
}
