pragma ComponentBehavior: Bound
import QtQuick
import "IndependentCurve.js" as IndependentCurve
import "AudioLayers.js" as AudioLayers
import "ParticleEngine.js" as ParticleEngine
import "WaveEngine.js" as WaveEngine
import "AnimationEngine.js" as AnimationEngine
import "GeometryEngine.js" as GeometryEngine
import "LayerGeometry.js" as LayerGeometry
import "PathCuts.js" as Cuts
import "Representation.js" as Representation
import "BarAppearance.js" as Appearance
import "BarTilt.js" as Tilt
import "CavaFrame.js" as CavaFrame
import "audio-layers" as LegacyLayers
import "audio-particles" as LegacyParticles
import "visualizer-layers" as V2

Item {
 id: spectrumEffect
 required property var settings
 required property real centerX
 required property real centerY
 required property real circleRadiusX
 required property real circleRadiusY
 required property real imageScale
 anchors.fill: parent
 readonly property bool linearMode: settings.visualizerEffect === "linear"
 readonly property var linear: settings.visualizerLinear || GeometryEngine.linearDefaults()
 readonly property var linearLayout: GeometryEngine.linearLayout(linear,width,height,resolvedBarCount())
 readonly property var lineFrame: linearLayout.frame
 readonly property var linearPoints: linearLayout.points
 // Shared line laid out for each number of bars in use (every layer has its own count).
 readonly property var lineLayouts: {
  const result={}
  for(const layer of renderLayers)if(usesLine(layer)){const count=layerCount(layer);if(!result[count])result[count]=layoutFor(count)}
  return result
 }
 function layoutFor(count){return count===resolvedBarCount() ? linearLayout : GeometryEngine.linearLayout(linear,width,height,count)}
 function lineFrameFor(count){return (lineLayouts[count] || layoutFor(count)).frame}
 function layerCount(layer){return GeometryEngine.effectiveCount(settings,layer)}
 readonly property var resolution: !V2.VisualizerLayersStore.document && V2.VisualizerLayersStore.migrationError ?
     ({document:null,error:V2.VisualizerLayersStore.migrationError}) : AudioLayers.resolveV2(V2.VisualizerLayersStore.document,AudioLayers.legacySettings(settings,V2.VisualizerLayersStore.legacySnapshot),
     LegacyLayers.AudioLayersStore.data,LegacyParticles.ParticlesStore.data)
 readonly property var document: resolution.document
 readonly property var renderLayers: document ? document.order.map(id=>AudioLayers.findV2(document,id)).filter(layer=>layer.enabled && Cuts.runs(layer.cuts).length>0) : []
 readonly property var entries: renderLayers.map(layer=>({layer:layer,
     bars:layer.type==="bars" ? layerBarStyle(layer) : null,
     waves:layer.type==="waves" ? Object.assign({},layer.params.waves,{representation:layer.styles.waves}) : null,
     particles:layer.type==="particles" ? Object.assign(AudioLayers.particleConfig(layer),{visibleRuns:Cuts.runs(layer.cuts)}) : null}))
 readonly property string transformKey: JSON.stringify(renderLayers.map(layer=>({id:layer.id,type:layer.type,wave:layer.type==="waves",geometry:layer.geometry,count:layerCount(layer),waveCount:layer.type==="waves" ? Math.max(24,Math.round(layerCount(layer)*layer.params.waves.density/100)) : 0,common:{
     x:layer.common.x,y:layer.common.y,scale:layer.common.scale,rotation:layer.common.rotation,normalOffset:layer.common.normalOffset}})).sort((a,b)=>a.id.localeCompare(b.id)))
 readonly property var barGeometry: buildBarGeometry()
 readonly property bool hasWaves:renderLayers.some(layer=>layer.type==="waves")
 readonly property var waveGeometry: buildWaveGeometry()
 readonly property var geometryCache: buildGeometryCache()
 // Edición común sobre el escritorio: caja de cada capa visible en pantalla (puntos de
 // su geometría ya transformada, más lo que puede crecer una barra). Solo se calcula
 // cuando alguien la pide (el dibujo no la usa).
 function layerFrames(){
  const out=[]
  for(const layer of renderLayers){
   const pts=geometryCache[layer.id] || (pathCache[layer.id] ? null : null)
   if(!pts || !pts.length)continue
   let x0=Infinity,y0=Infinity,x1=-Infinity,y1=-Infinity
   for(const p of pts){x0=Math.min(x0,p.x);y0=Math.min(y0,p.y);x1=Math.max(x1,p.x);y1=Math.max(y1,p.y)}
   const b=layer.params.bars,reach=layer.type==="bars" ? (b.length*Tilt.reach(layer)+b.thickness)*imageScale*layer.common.scale*0.6 : 12*imageScale
   out.push({id:layer.id,name:layer.name,x:x0-reach,y:y0-reach,w:x1-x0+2*reach,h:y1-y0+2*reach,common:layer.common})
  }
  return out
 }
 // Tirador de inclinación (edición sobre el escritorio): base de una barra representativa de la
 // capa (en el centro del primer tramo visible y, si se puede, sin inclinación propia de tramo),
 // su dirección de crecimiento sin inclinar y el ángulo de la capa. Sólo se calcula a petición.
 function tiltHandle(id){
  const entry=entries.find(e=>e.layer.id===id)
  if(!entry || !entry.bars)return null
  const bars=entry.bars,pts=geometryCache[id],cut=cutCache[id],count=layerCount(entry.layer)
  if(!pts || !cut || !cut.runs.length)return null
  const table=bars.tilted ? Tilt.compile(bars,count,pts) : null,run=cut.runs[0]
  const first=Math.floor((run.start+run.end)/2*count)%count
  let index=-1
  for(let k=0;k<count && index<0;k++){const i=(first+k)%count;if(cut.mask[i] && pts[i] && (!table || table.source[i]<0))index=i}
  for(let k=0;k<count && index<0;k++){const i=(first+k)%count;if(cut.mask[i] && pts[i])index=i}
  if(index<0)return null
  const p=pts[index],tilt=Tilt.normalize(bars.tilt)
  let x=p.x,y=p.y,ux=p.nx*bars.direction,uy=p.ny*bars.direction,reach=bars.length*imageScale*bars.scale
  if(bars.linear){
   const band=GeometryEngine.linearMetrics(linear,lineFrameFor(count),bars.scale,settings.visualizerTestMode).depth*bars.scale
   const at=tilt.bidirectional ? band/2 : bars.direction===-1 ? band : 0
   x+=p.nx*at;y+=p.ny*at;reach=band
  }
  return {x:x,y:y,ux:ux,uy:uy,angle:tilt.angle,radius:Math.max(56,Math.min(150,reach*.9)),index:index}
 }
 readonly property string pathKey: JSON.stringify(renderLayers.filter(layer=>layer.type==="particles").map(layer=>layer.id).sort())
 readonly property var pathCache: buildPaths()
 property var runtimeStates: ({})
 property var levelScratch: []
 property var targetScratch: []
 property var frameScratch: []
 property var responseScratch: []
 property var smoothedLevels: []
 // Same data as smoothedLevels/levelScratch/targetScratch for the counts that differ from the base.
 property var levelSets: ({})
 property var smoothedGlowLevels: []
 property var extraGlowLevels: ({})
 property real energy: 0
 property real peak: 0
 property double lastTick: 0
 onEntriesChanged: {
  const next={}
  for(const entry of entries) {
   const previous=runtimeStates[entry.layer.id]
   if(previous && previous.type===entry.layer.type) {
    if(entry.particles && previous.pool && (previous.pool.maximum!==entry.particles.maximum || previous.pool.type!==entry.particles.type))previous.pool=null
    next[entry.layer.id]=previous
   }else if(previous){next[entry.layer.id]={type:entry.layer.type,glow:[],pool:null,wave:null,animation:previous.animation || null}}
  }
  runtimeStates=next
  if(!entries.length)lastTick=0
 }
 onVisibleChanged: if(!visible){runtimeStates=({});lastTick=0}
 function buildWaveGeometry(){return !hasWaves || (IndependentCurve.isSmoothShape(settings.visualizerGeometry) && !(settings.visualizerGeometry==="wave" && IndependentCurve.hasAdvancedWave(settings.visualizerShapeData))) ? barGeometry : GeometryEngine.build(settings,centerX,centerY,circleRadiusX,circleRadiusY,imageScale,resolvedBarCount(),true)}
 readonly property var cutCache: {
  const result={}
  for(const entry of entries){
   const layer=entry.layer,count=layerCount(layer),mask=Cuts.mask(layer.cuts,count)
   if(layer.type==="bars" && layer.params.bars.density!==100)for(let i=0;i<count;i++)mask[i]=mask[i] && Representation.sampleEnabled(i,count,layer.params.bars.density)
   result[layer.id]={mask:mask,runs:Cuts.runs(layer.cuts)}
  }
  return result
 }
 readonly property var waveRunCache: {
  const result={}
  for(const entry of entries)if(entry.layer.type==="waves"){
   const geometry=geometryCache[entry.layer.id]
   const runs=cutCache[entry.layer.id].runs
   if(geometry && !(runs.length===1 && runs[0].start===0 && runs[0].end===1))result[entry.layer.id]=Cuts.splitPath(geometry,runs)
  }
  return result
 }
 function layerBarStyle(layer){
  const result=AudioLayers.barStyle(layer)
  result.linear=usesLine(layer)
  result.barCount=layerCount(layer)
  result.styled=Appearance.styled(layer)
  result.dynamics=result.styled ? Appearance.dynamics(layer) : null
  result.tilted=Tilt.active(layer)
  if(layer.geometry && !layer.geometry.inherited){const g=LayerGeometry.resolve(settings,layer.geometry);result.radiusX=g.visualizerEffectiveRadiusX*g.visualizerScale*imageScale;result.radiusY=g.visualizerEffectiveRadiusY*g.visualizerScale*imageScale}
  return result
 }
 function usesLine(layer){return AudioLayers.followsLine(settings,layer)}
 function sourceGeometry(layer,wave,count){
  if(usesLine(layer))return layoutFor(count).points
  if(!layer.geometry || layer.geometry.inherited){
   if(!wave)return count===resolvedBarCount() ? barGeometry : GeometryEngine.build(settings,centerX,centerY,circleRadiusX,circleRadiusY,imageScale,count,false)
   return count===resolvedBarCount() ? waveGeometry : GeometryEngine.build(settings,centerX,centerY,circleRadiusX,circleRadiusY,imageScale,count,true)
  }
  const g=LayerGeometry.resolve(settings,layer.geometry)
  return GeometryEngine.build(g,centerX,centerY,g.visualizerEffectiveRadiusX*g.visualizerScale*imageScale,g.visualizerEffectiveRadiusY*g.visualizerScale*imageScale,imageScale,count,wave)
 }
 function buildGeometryCache() {
  const result={},sources={}
  for(const entry of JSON.parse(transformKey)){
   const line=usesLine(entry)
   if(line){result[entry.id]=AudioLayers.lineGeometry(linear,width,height,entry.count,entry.common).points;continue}
   const key=JSON.stringify([entry.geometry,entry.wave,entry.count,entry.waveCount,line])
   if(!sources[key])sources[key]=sourceGeometry(entry,entry.wave,entry.waveCount || entry.count)
   result[entry.id]=AudioLayers.transformV2(sources[key],centerX,centerY,imageScale,entry.common)
  }
  return result
 }
 function buildPaths() {
  const result={}
  for(const id of JSON.parse(pathKey)) {
   const geometry=geometryCache[id]
   if(geometry)result[id]=ParticleEngine.path(geometry)
   else {
    const layer=document ? AudioLayers.findV2(document,id) : null
    if(layer)result[id]=ParticleEngine.path(AudioLayers.transformV2(sourceGeometry(layer,false,layerCount(layer)),centerX,centerY,imageScale,layer.common))
   }
  }
  return result
 }
 function stateFor(layer) {
  if(!runtimeStates[layer.id])runtimeStates[layer.id]={type:layer.type,glow:[],pool:null,wave:null}
  return runtimeStates[layer.id]
 }
 // One smoothing step from `levels` into `next`; returns the sum and maximum of the targets.
 function smoothStep(levels,next,targets,count,source,attack,release) {
  let sum=0,max=0
  for(let i=0;i<count;i++) {
   const target=settings.visualizerTestMode ? 0.55 : sampleLevel(source,i,count)
   targets[i]=target;sum+=target;max=Math.max(max,target)
   const cached=levels.length===count ? Number(levels[i]) : target
   const current=Number.isFinite(cached) ? cached : target
   next[i]=current+(target-current)*(target>current ? attack : release)
  }
  return {sum:sum,max:max}
 }
 function advance(dt) {
  if(!visible || !settings.effectiveVisualizerEnabled || !entries.length)return
  const baseCount=resolvedBarCount(),source=settings.spectrum || []
  const baseNext=levelScratch.length===baseCount ? levelScratch : Array(baseCount).fill(0)
  const baseTargets=targetScratch.length===baseCount ? targetScratch : Array(baseCount).fill(0)
  targetScratch=baseTargets
  // Per-16 ms coefficients converted to the real step, so the response no longer depends on
  // how often the timer actually fires (identical at 60 Hz).
  const smoothing=Math.max(0.02,Math.min(0.98,settings.visualizerSmoothing/100))
  const attackStep=Math.max(0.02,Math.min(0.95,settings.visualizerAttack/100))
  const steps=dt/.016,attack=1-Math.pow(1-attackStep,steps),release=1-Math.pow(smoothing,steps)
  // Energy and peak always come from the base count: a layer's own count never alters the others.
  const totals=smoothStep(smoothedLevels,baseNext,baseTargets,baseCount,source,attack,release)
  energy=totals.sum/baseCount;peak=totals.max
  const sets={}
  for(const entry of entries){
   const count=layerCount(entry.layer)
   if(count===baseCount || sets[count] || entry.layer.type==="particles")continue
   const set=sets[count]=levelSets[count] || {levels:[],scratch:Array(count).fill(0),targets:Array(count).fill(0),frame:[],responses:[]}
   smoothStep(set.levels,set.scratch,set.targets,count,source,attack,release)
   const old=set.levels;set.levels=set.scratch;set.scratch=old.length===count ? old : Array(count).fill(0)
  }
  levelSets=sets
  const extra={}
  for(const entry of entries) {
   const layer=entry.layer,state=stateFor(layer),params=layer.params[layer.type]
   const count=layerCount(layer),set=sets[count],next=set ? set.levels : baseNext,targets=set ? set.targets : baseTargets
   if(layer.type==="bars"){
    // Animated colours and random redistributions (only when a look asks for them).
    const dyn=entry.bars.dynamics
    if(dyn){
     if(dyn.speed)state.time=(state.time || 0)+dt
     if(dyn.interval){state.shuffleClock=(state.shuffleClock || 0)+dt;if(state.shuffleClock>=dyn.interval){state.shuffleClock=0;state.epochInterval=(state.epochInterval || 0)+1}}
     if(dyn.beat){
      const average=state.beatAverage===undefined ? energy : state.beatAverage
      state.beatAverage=average+(energy-average)*Math.min(1,dt*4);state.beatHold=Math.max(0,(state.beatHold || 0)-dt)
      if(!state.beatHold && energy>.06 && energy>average*(1.6-dyn.sensitivity*.5)){state.epochBeat=(state.epochBeat || 0)+1;state.beatHold=.2}
     }
    }
    if(params.temporal>0){
     if(!state.levels || state.levels.length!==count)state.levels=next.slice()
     const rate=1-Math.pow(params.temporal/100,dt/.016)
     for(let i=0;i<count;i++)state.levels[i]+=(next[i]-state.levels[i])*rate
    }else state.levels=null
    if(layer.styles.bars==="peaks"){
     if(!state.peaks || state.peaks.length!==count)state.peaks=Array(count).fill(0)
     for(let i=0;i<count;i++)state.peaks[i]=Math.max(Math.pow(Math.max(0,next[i]),.78),state.peaks[i]-params.peakDecay/100*dt)
    }else state.peaks=null
   }
   if(layer.animation.enabled && layer.animation.mode!=="none"){
    if(!state.animation)state.animation=AnimationEngine.create()
    AnimationEngine.step(state.animation,layer.animation,energy,dt)
   }else state.animation=null
   if(layer.type==="bars") {
    if(AudioLayers.hasGlow(params)) {
     const values=state.glow.length===count ? state.glow : Array(count).fill(0),existing=state.glow.length===count,rate=1-Math.pow(1-Math.max(0.02,1-params.glowSmoothing/100),dt/.016)
     for(let i=0;i<count;i++) {
      const old=existing ? state.glow[i] : targets[i]
      values[i]=old+(targets[i]-old)*rate
     }
     state.glow=values
    }else state.glow=[]
    if(layer.id==="main")smoothedGlowLevels=state.glow
    else extra[layer.id]=state.glow
   }
   if(layer.type==="particles") {
    if(!state.pool)state.pool=ParticleEngine.create(entry.particles.maximum,entry.particles.type)
    ParticleEngine.step(state.pool,entry.particles,pathCache[layer.id],imageScale*layer.common.scale,
        energy*params.intensity/100,peak*params.intensity/100,dt)
   }else if(layer.type==="waves") {
    if(!state.wave)state.wave=WaveEngine.create()
    WaveEngine.step(state.wave,entry.waves,next,energy,dt)
   }
  }
  extraGlowLevels=extra
  const previous=smoothedLevels
  smoothedLevels=baseNext
  levelScratch=previous
 }
    function buildBarGeometry(){return GeometryEngine.build(settings,centerX,centerY,circleRadiusX,circleRadiusY,imageScale,resolvedBarCount(),false)}
    function independentVertices() {
        return IndependentCurve.readVertices(settings.visualizerShapeData,
            settings.visualizerGeometry, settings.visualizerIndependentVertices)
    }
    function independentBarGeometry(index, count, values) {
        return IndependentCurve.barGeometry(index, count, settings.visualizerGeometry, values,
            circleRadiusX, circleRadiusY, centerX, centerY,
            settings.visualizerOrientation)
    }
    function resolvedBarCount() {
        return GeometryEngine.effectiveCount(settings)
    }
    function sampleLevel(values, index, count) {
        return CavaFrame.sample(values, index, count)
    }
 Component.onCompleted: Qt.callLater(function(){if(!V2.VisualizerLayersStore.document && document)V2.VisualizerLayersStore.document=JSON.stringify(document)})
 Canvas {
  id: spectrumCanvas
  objectName: "spectrumCanvas"
  anchors.fill: parent
  renderTarget: Canvas.FramebufferObject
        function drawLayer(ctx, layer, geometry, smoothedGlow, frameLevels, responses, cache) {
            const fade = spectrumEffect.settings.barSilenceOpacity
            if (fade <= 0) return
            const style=layer.style,original=style==="rounded" && layer.rounding===100
            const dots=style==="dots",segmented=style==="segmented",peaksStyle=style==="peaks"
            const scale = (layer.linear ? 1 : spectrumEffect.imageScale) * layer.scale
            const rx = (layer.radiusX===undefined ? spectrumEffect.circleRadiusX : layer.radiusX) * layer.scale
            const ry = (layer.radiusY===undefined ? spectrumEffect.circleRadiusY : layer.radiusY) * layer.scale
            const testMode = spectrumEffect.settings.visualizerTestMode
            // Upsample CAVA bins to the user-selected display resolution.
            const count = layer.barCount
            const intensity = Math.max(0, Math.min(1.0,
                layer.intensity / 100))
            const glowEnabled = AudioLayers.hasGlow(layer)
            const glowIntensity = Math.max(0, Math.min(1,
                layer.glowIntensity / 100))
            const glowSensitivity = Math.max(0, Math.min(2,
                layer.glowSensitivity / 100))
            const glowRadius = Math.max(0, layer.glow) * scale
            // rx/ry are already in screen pixels; only user spacing and stroke
            // dimensions need the local-to-screen multiplier.
            const slotWidth = 2 * Math.PI * Math.sqrt(rx * ry) / count
            const line = layer.linear ? spectrumEffect.linear : null
            const metrics = line ? GeometryEngine.linearMetrics(line, spectrumEffect.lineFrameFor(count), scale, testMode) : null
            const floor = line ? metrics.floor : testMode ? 9 : 3
            const length = line ? Math.max(0, metrics.depth - metrics.floor) : layer.length
            const barWidth = line ? metrics.width : Math.max(0.65 * scale, Math.min(
                layer.thickness * scale * Math.max(.05,(slotWidth-layer.gap*scale)/Math.max(.65*scale,slotWidth-3*scale)),
                slotWidth - layer.gap * scale))
            // Linear footprint: every bar stays inside its band [0, depth] along the normal
            // (mitred at joined corners). Direction 1 grows from the base line, -1 from the far
            // side of the band back toward it. Caps are kept inside the footprint.
            const band = line ? metrics.depth * scale : 0
            const capStart = line && (original || peaksStyle) ? barWidth / 2 : 0
            const capEnd = line ? (dots ? barWidth * .65 : capStart) : 0
            const reversed = line && layer.direction === -1
            // Inclination (BarTilt.js): only layers that use it take this path; the angle table is
            // compiled once per configuration and geometry, like the advanced appearance.
            const tilted = layer.tilted
            let tiltTable = null
            if (tilted) {
                tiltTable = cache.tilt
                if (!tiltTable || tiltTable.layerRef !== layer || tiltTable.geometryRef !== geometry || tiltTable.count !== count) {
                    tiltTable = cache.tilt = Tilt.compile(layer, count, geometry)
                    tiltTable.layerRef = layer; tiltTable.geometryRef = geometry
                }
            }
            const bidir = tilted && tiltTable.bidirectional, pivotMode = tilted ? tiltTable.pivot : "base"
            const pivots = tilted ? (cache.tiltPivots || (cache.tiltPivots = [])) : null
            const probe = tilted ? (cache.tiltProbe || (cache.tiltProbe = [0, 0, 0, 0])) : null
            // Peak marker of bar i at the given response, written to out[o..o+3].
            function peakMarker(i, p, peakResponse, out, o) {
                let peakLength=(floor+length*peakResponse*intensity)*scale,along=peakLength*layer.direction
                const room=line ? (p.limit===undefined ? band : Math.max(0,Math.min(band,p.limit*scale-barWidth/2))) : 0
                if(line){peakLength=Math.min(peakLength,room);along=reversed ? room-peakLength : peakLength}
                if(tilted){
                    const q=line ? (bidir ? (room+peakLength)/2 : along) : (bidir ? peakLength/2 : peakLength)
                    const d=line ? 1 : layer.direction
                    Tilt.pointAt(tiltTable,i,p.x,p.y,p.nx*d,p.ny*d,q,pivots[i],probe)
                    out[o]=probe[0]-probe[3]*barWidth;out[o+1]=probe[1]+probe[2]*barWidth;out[o+2]=probe[0]+probe[3]*barWidth;out[o+3]=probe[1]-probe[2]*barWidth
                    return
                }
                const px=p.x+p.nx*along,py=p.y+p.ny*along
                out[o]=px-p.ny*barWidth;out[o+1]=py+p.nx*barWidth;out[o+2]=px+p.ny*barWidth;out[o+3]=py-p.nx*barWidth
            }

            ctx.save()
            ctx.lineCap = layer.style==="classic" || layer.style==="segmented" ? "butt" : "round"
            ctx.lineWidth = barWidth
            ctx.strokeStyle = layer.color
            ctx.shadowColor = layer.color
            ctx.shadowBlur = 0
            ctx.globalAlpha = (layer.opacity / 100) * fade

            const mask=spectrumEffect.cutCache[layer.id].mask
            const localLevels=cache.levels && cache.levels.length===count ? cache.levels : null
            const layerGain=layer.sensitivity/100,customAudio=localLevels!==null || layerGain!==1
            const globalSensitivity=Math.max(.5,Math.min(2,spectrumEffect.settings.visualizerSensitivity/100)),bass=spectrumEffect.settings.visualizerBass/100
            const segments = cache.segments || (cache.segments=[])
            segments.length=0
            const styledLevels = layer.styled ? (cache.styledLevels || (cache.styledLevels=[])) : null
            // Eight brightness groups share two unblurred strokes each. The halo
            // stays behind the crisp bars; overlapping bars cannot wash out cores.
            const haloGroups = glowEnabled ? (cache.haloGroups || (cache.haloGroups=[[],[],[],[],[],[],[],[]])) : null
            if(haloGroups)for(const group of haloGroups)group.length=0
            for (let i = 0; i < count; ++i) {
                const point = geometry[i]
                if(!mask[i] || !point){segments.push(0,0,0,0);continue}
                const response = !customAudio ? responses[i] : Math.max(0,Math.min(1,(localLevels===null ? responses[i] : Math.pow(Math.max(0,localLevels[i]),.78)*globalSensitivity*(1+bass*(1-i/(count-1))))*layerGain))
                let barLength = (floor + length * response * intensity) * scale
                let startX = point.x, startY = point.y, endX, endY
                if (line) {
                    const room = point.limit === undefined ? band
                        : Math.max(0, Math.min(band, point.limit * scale - barWidth / 2))
                    barLength = Math.min(barLength, room)
                    let a = bidir ? (room - barLength) / 2 : reversed ? room - barLength : 0
                    let b = bidir ? a + barLength : reversed ? room : barLength
                    if (b - a >= capStart + capEnd) { a += capStart; b -= capEnd } else { a = b = (a + b) / 2 }
                    if (tilted) {
                        const s = Tilt.pivot(pivotMode, a, b, bidir ? room / 2 : reversed ? room : 0, reversed && !bidir ? a : b)
                        pivots[i] = s; segments.push(0, 0, 0, 0)
                        Tilt.place(tiltTable, i, startX, startY, point.nx, point.ny, a, b, s, segments, i * 4)
                    } else {
                        endX = startX + point.nx * b; endY = startY + point.ny * b
                        startX += point.nx * a; startY += point.ny * a
                        segments.push(startX,startY,endX,endY)
                    }
                } else if (tilted) {
                    const a = bidir ? -barLength / 2 : 0, b = bidir ? barLength / 2 : barLength
                    const s = Tilt.pivot(pivotMode, a, b, 0, b)
                    pivots[i] = s; segments.push(0, 0, 0, 0)
                    Tilt.place(tiltTable, i, startX, startY, point.nx * layer.direction, point.ny * layer.direction, a, b, s, segments, i * 4)
                } else {
                    endX = startX + point.nx * barLength * layer.direction
                    endY = startY + point.ny * barLength * layer.direction
                    segments.push(startX,startY,endX,endY)
                }
                if (styledLevels) styledLevels[i] = response
                if (glowEnabled) {
                    let glowLevel = frameLevels[i]
                    if (!testMode) {
                        const glowLevels = smoothedGlow || []
                        const cachedGlow = glowLevels.length === count ? Number(glowLevels[i]) : NaN
                        glowLevel = Number.isFinite(cachedGlow) ? cachedGlow
                            : frameLevels[i]
                    }
                    const glowResponse = Math.max(0, Math.min(1,
                        Math.pow(Math.max(0, glowLevel), 0.65) * glowSensitivity))
                    const glowAlpha = Math.min(0.78, glowResponse * glowIntensity * 1.8)
                        * (layer.glowIndependentOpacity ? 1 : layer.opacity / 100)
                    if (glowAlpha > 0.001) {
                        const bucket = Math.min(7, Math.floor(glowAlpha / 0.78 * 8))
                        haloGroups[bucket].push(i)
                    }
                }
            }

            if (glowEnabled) {
                for (let group = 0; group < haloGroups.length; ++group) {
                    const indices = haloGroups[group]
                    if (!indices.length) continue
                    ctx.beginPath()
                    for (const index of indices) {
                        const offset = index * 4
                        if(dots)Representation.trace(ctx,layer.style,segments[offset],segments[offset+1],segments[offset+2],segments[offset+3],barWidth,layer,scale)
                        else{ctx.moveTo(segments[offset],segments[offset+1]);ctx.lineTo(segments[offset+2],segments[offset+3])}
                    }
                    const alpha = (group + 0.5) / 8 * 0.78
                    ctx.lineWidth = barWidth + glowRadius * 4
                    ctx.globalAlpha = (alpha * 0.22) * fade
                    ctx.stroke()
                    ctx.lineWidth = barWidth + glowRadius * 1.2
                    ctx.globalAlpha = (alpha * 0.5) * fade
                    ctx.stroke()
                }
            }

            if (layer.styled) {
                // Advanced appearance: compiled once per configuration, drawn in colour batches.
                const epochs = {interval: cache.epochInterval || 0, beat: cache.epochBeat || 0}
                let compiled = cache.appearance
                if (!compiled || compiled.source !== layer || compiled.mask !== mask || compiled.geometryRef !== geometry || compiled.count !== count
                        || compiled.epochs.interval !== epochs.interval || compiled.epochs.beat !== epochs.beat) {
                    compiled = cache.appearance = Appearance.compile(layer, count, geometry, mask, epochs)
                    compiled.source = layer; compiled.geometryRef = geometry; compiled.count = count; compiled.epochs = epochs
                }
                let peaks = null
                if (peaksStyle && cache.peaks) {
                    peaks = cache.peakSegments || (cache.peakSegments = [])
                    for (let i = 0; i < count; ++i) {
                        const p = geometry[i]
                        if (!mask[i] || !p) continue
                        const bassWeight=1+spectrumEffect.settings.visualizerBass/100*(1-i/(count-1))
                        const peakResponse=Math.min(1,Math.max(Math.max(0,Math.min(1,responses[i]*layerGain)),cache.peaks[i]*globalSensitivity*bassWeight*layerGain))
                        peakMarker(i,p,peakResponse,peaks,i*4)
                    }
                }
                const fullLength = (floor + length * intensity) * scale
                const frame = cache.appearanceFrame || (cache.appearanceFrame = {})
                frame.count = count; frame.segments = segments; frame.geometry = geometry; frame.width = barWidth
                frame.dots = dots; frame.segmented = segmented; frame.roundedCore = style==="rounded" && layer.rounding<100; frame.rounding = layer.rounding
                frame.roundCap = !frame.roundedCore && style!=="classic" && !segmented
                // Qt scales setLineDash() by the line width: the original segments are size·scale·width long.
                frame.segmentSize = layer.segmentSize*scale*barWidth; frame.segmentGap = layer.segmentGap*scale*barWidth; frame.direction = layer.direction
                frame.scale = scale; frame.alpha = (layer.opacity / 100) * fade; frame.responses = styledLevels; frame.time = cache.time || 0
                frame.peaks = peaks; frame.glints = style==="rounded"
                // Base-to-tip gradients span the bar's full reach, so each bar's colour reflects its height.
                frame.axis = function(i) {
                    const p = geometry[i]
                    if (tilted) {
                        // Full-reach bar with the same pivot rule: the gradient follows the tilted bar.
                        const out = [0, 0, 0, 0]
                        if (line) {
                            const room = Math.min(fullLength, p.limit === undefined ? band : Math.max(0, Math.min(band, p.limit * scale - barWidth / 2)))
                            const total = p.limit === undefined ? band : Math.max(0, Math.min(band, p.limit * scale - barWidth / 2))
                            const a = bidir ? (total - room) / 2 : reversed ? total - room : 0, b = a + room
                            const s = Tilt.pivot(pivotMode, a, b, bidir ? total / 2 : reversed ? total : 0, reversed && !bidir ? a : b)
                            Tilt.place(tiltTable, i, p.x, p.y, p.nx, p.ny, a, b, s, out, 0)
                            return reversed && !bidir ? [out[2], out[3], out[0], out[1]] : out
                        }
                        const a = bidir ? -fullLength / 2 : 0, b = bidir ? fullLength / 2 : fullLength
                        Tilt.place(tiltTable, i, p.x, p.y, p.nx * layer.direction, p.ny * layer.direction, a, b, Tilt.pivot(pivotMode, a, b, 0, b), out, 0)
                        return out
                    }
                    if (line) {
                        const room = Math.min(fullLength, p.limit === undefined ? band : Math.max(0, Math.min(band, p.limit * scale - barWidth / 2)))
                        return reversed ? [p.x+p.nx*room, p.y+p.ny*room, p.x, p.y] : [p.x, p.y, p.x+p.nx*room, p.y+p.ny*room]
                    }
                    return [p.x, p.y, p.x+p.nx*fullLength*layer.direction, p.y+p.ny*fullLength*layer.direction]
                }
                Appearance.draw(ctx, compiled, frame)
                ctx.restore()
                return
            }
            for (let i = 0; i < count; ++i) {
                if(!mask[i] || !geometry[i])continue
                const offset = i * 4
                const startX = segments[offset], startY = segments[offset + 1]
                const endX = segments[offset + 2], endY = segments[offset + 3]
                ctx.beginPath()
                if(dots)Representation.trace(ctx,layer.style,startX,startY,endX,endY,barWidth,layer,scale)
                else{ctx.moveTo(startX,startY);ctx.lineTo(endX,endY)}
                ctx.lineWidth = barWidth
                ctx.globalAlpha = (layer.opacity / 100) * fade
                ctx.shadowBlur = 0
                if(segmented)ctx.setLineDash([layer.segmentSize*scale,layer.segmentGap*scale])
                if(original)ctx.stroke()
                else if(style==="rounded" && layer.rounding<100){ctx.fillStyle=layer.color;Representation.roundedCore(ctx,startX,startY,endX,endY,barWidth,layer.rounding)}
                else if(dots){ctx.fillStyle=layer.color;ctx.fill()}
                else ctx.stroke()
                if(segmented)ctx.setLineDash([])
                if(peaksStyle && cache.peaks){
                 // Same response ceiling as the bar body: the marker never passes the maximum height.
                 const bassWeight=1+spectrumEffect.settings.visualizerBass/100*(1-i/(count-1))
                 const peakResponse=Math.min(1,Math.max(Math.max(0,Math.min(1,responses[i]*layerGain)),cache.peaks[i]*globalSensitivity*bassWeight*layerGain))
                 const marker=cache.peakMarker || (cache.peakMarker=[0,0,0,0])
                 peakMarker(i,geometry[i],peakResponse,marker,0)
                 ctx.beginPath();ctx.moveTo(marker[0],marker[1]);ctx.lineTo(marker[2],marker[3]);ctx.lineWidth=Math.max(.8,scale);ctx.stroke()
                }

                // Small, restrained glints are placed on every eighth bar.
                if (i % 16 === 0 && style==="rounded") {
                    const dotRadius = 1.45 * scale
                    ctx.beginPath()
                    ctx.ellipse(endX - dotRadius, endY - dotRadius,
                                dotRadius * 2, dotRadius * 2)
                    ctx.fillStyle = layer.color
                    ctx.globalAlpha = (0.78 * layer.opacity / 100) * fade
                    ctx.shadowBlur = 1.5 * scale
                    ctx.fill()
                    ctx.globalAlpha = (0.94) * fade
                    ctx.shadowBlur = 0
                }
            }
            ctx.restore()
        }
  // Levels and responses of every bar for one count. Fills and returns the given arrays.
  function sampleFrame(count,smoothed,points,frameLevels,responses) {
   frameLevels.length=0;responses.length=0
   const source=spectrumEffect.settings.spectrum || [],testMode=spectrumEffect.settings.visualizerTestMode
   const sensitivity=Math.max(0.5,Math.min(2,spectrumEffect.settings.visualizerSensitivity/100))
   for(let i=0;i<count;i++) {
    const angle=points && points[i] ? points[i].angle : 2*Math.PI*i/count
    const cached=smoothed.length===count ? Number(smoothed[i]) : NaN
    const level=testMode ? 0.56+0.22*Math.sin(angle*2+0.65)+0.14*Math.sin(angle*7-0.9)
        : Number.isFinite(cached) ? cached : spectrumEffect.sampleLevel(source,i,count)
    frameLevels.push(level)
    const bassWeight=1+spectrumEffect.settings.visualizerBass/100*(1-i/(count-1))
    responses.push(Math.max(0,Math.min(1,Math.pow(Math.max(0,level),0.78)*sensitivity*bassWeight)))
   }
   return {levels:frameLevels,responses:responses}
  }
  onPaint: {
   const ctx=getContext("2d")
   ctx.clearRect(0,0,width,height)
   if(width<=0 || height<=0 || !spectrumEffect.entries.length)return
   const base=spectrumEffect.resolvedBarCount(),frames={}
   function frameFor(count,geometry){
    if(!frames[count]){
     const set=spectrumEffect.levelSets[count]
     frames[count]=count===base ? sampleFrame(count,spectrumEffect.smoothedLevels,spectrumEffect.linearMode ? spectrumEffect.linearPoints : spectrumEffect.barGeometry,spectrumEffect.frameScratch,spectrumEffect.responseScratch)
         : sampleFrame(count,set ? set.levels : [],geometry,set ? set.frame : [],set ? set.responses : [])
    }
    return frames[count]
   }
   const mainColor=spectrumEffect.document ? AudioLayers.findV2(spectrumEffect.document,"main").common.color : "#e73858"
   for(const entry of spectrumEffect.entries) {
    const layer=entry.layer,state=spectrumEffect.stateFor(layer),geometry=spectrumEffect.geometryCache[layer.id]
    ctx.save()
    if(layer.animation.enabled && layer.animation.mode!=="none" && state && state.animation)
        AnimationEngine.apply(ctx,state.animation,spectrumEffect.centerX+layer.common.x*spectrumEffect.imageScale,
            spectrumEffect.centerY+layer.common.y*spectrumEffect.imageScale,spectrumEffect.imageScale*layer.common.scale)
    if(layer.type==="bars"){const frame=frameFor(entry.bars.barCount,geometry);drawLayer(ctx,entry.bars,geometry,state ? state.glow : [],frame.levels,frame.responses,state)}
    else if(layer.type==="particles")ParticleEngine.draw(ctx,state ? state.pool : null,entry.particles,mainColor,spectrumEffect.imageScale*layer.common.scale)
    else if(layer.type==="waves")WaveEngine.draw(ctx,state ? state.wave : null,entry.waves,geometry,spectrumEffect.imageScale*layer.common.scale,layer.common.color,layer.common.opacity,spectrumEffect.waveRunCache[layer.id])
    ctx.restore()
   }
  }
  Connections {
   target: spectrumEffect
   function onSmoothedLevelsChanged(){spectrumCanvas.requestPaint()}
   function onEntriesChanged(){spectrumCanvas.requestPaint()}
   function onGeometryCacheChanged(){spectrumCanvas.requestPaint()}
  }
  Connections {
   target: spectrumEffect.settings
   function onVisualizerColorChanged(){spectrumCanvas.requestPaint()}
   function onVisualizerBarCountChanged(){spectrumCanvas.requestPaint()}
   function onVisualizerTestModeChanged(){spectrumCanvas.requestPaint()}
   function onVisualizerIntensityChanged(){spectrumCanvas.requestPaint()}
   function onVisualizerSensitivityChanged(){spectrumCanvas.requestPaint()}
   function onVisualizerBassChanged(){spectrumCanvas.requestPaint()}
   function onBarSilenceOpacityChanged(){spectrumCanvas.requestPaint()}
  }
 }
 Timer {
  interval:16;repeat:true
  running:spectrumEffect.visible && spectrumEffect.settings.effectiveVisualizerEnabled && spectrumEffect.entries.length>0
      && (!spectrumEffect.settings.visualizerTestMode || spectrumEffect.renderLayers.some(layer=>layer.type!=="bars" || layer.animation.enabled && layer.animation.mode!=="none")
          || spectrumEffect.entries.some(entry=>entry.bars && entry.bars.dynamics && (entry.bars.dynamics.speed || entry.bars.dynamics.interval)))
      && (spectrumEffect.settings.barSilenceOpacity>0 || spectrumEffect.renderLayers.some(layer=>layer.type!=="bars" || layer.animation.enabled && layer.animation.mode!=="none"))
  // Restart from a fresh step after a pause instead of integrating the whole pause at once.
  onRunningChanged: if(!running)spectrumEffect.lastTick=0
  onTriggered:{const now=Date.now(),dt=spectrumEffect.lastTick ? Math.min(0.05,(now-spectrumEffect.lastTick)/1000) : 0.016;spectrumEffect.lastTick=now;spectrumEffect.advance(dt)}
 }
}
