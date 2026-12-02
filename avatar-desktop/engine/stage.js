// Escenario del avatar de escritorio: renderiza un VRM 1.0 sobre fondo transparente y obedece órdenes del host.
// No conoce a ningún personaje: todo lo específico viene del paquete de avatar (avatar.json).
// Protocolo con el host:
//   host → página:  window.__stage.command({cmd, ...})          (devuelve una promesa con el resultado)
//   página → host:  webkit.messageHandlers.stage.postMessage(JSON)  {type: 'ready'|'regions'|'hidden'|'metrics'|'drag'|'event'|'error', ...}
import * as THREE from 'three';
import { GLTFLoader } from 'three/addons/loaders/GLTFLoader.js';
import { VRMLoaderPlugin } from '@pixiv/three-vrm';
import { VRMAnimationLoaderPlugin, VRMLookAtQuaternionProxy, createVRMAnimationClip } from '@pixiv/three-vrm-animation';
import { PoseTransition } from './transitions.js';

const post = msg => {
  const s = JSON.stringify(msg);
  if (window.webkit?.messageHandlers?.stage) window.webkit.messageHandlers.stage.postMessage(s);
  else if (window.__stageSink) window.__stageSink(s);
};
addEventListener('error', e => post({ type: 'error', message: String(e.message), where: `${e.filename}:${e.lineno}` }));
addEventListener('unhandledrejection', e => post({ type: 'error', message: String(e.reason?.message ?? e.reason) }));

const params = new URLSearchParams(location.search);
const packUrl = new URL(params.get('avatar') ?? 'rory://avatar/default/avatar.json', location.href);
const pack = await (await fetch(packUrl)).json();
const resolve = p => new URL(p, packUrl).href;
const S = { aspect: 0.58, padding: 0.05, facingYawDeg: 14, cameraFovDeg: 20, cameraPitchDeg: -3, ...pack.stage };
const LOOK = { followCursor: true, maxYawDeg: 28, maxPitchDeg: 18, headShare: 0.28, ...pack.look };
const LIGHT = { ambient: 1.55, direct: 1.65, azimuthDeg: 24, elevationDeg: 30, fill: 0.42, exposure: 1.12, shadow: 0.65, ...pack.lighting };

// ── render ─────────────────────────────────────────────────────────────────
const canvas = document.getElementById('c');
const renderer = new THREE.WebGLRenderer({ canvas, alpha: true, antialias: true, premultipliedAlpha: true, powerPreference: 'low-power' });
renderer.setClearColor(0x000000, 0);
renderer.outputColorSpace = THREE.SRGBColorSpace;
renderer.toneMapping = THREE.NeutralToneMapping;
renderer.toneMappingExposure = LIGHT.exposure;
const scene = new THREE.Scene();
const camera = new THREE.PerspectiveCamera(S.cameraFovDeg, S.aspect, 0.05, 30);
{
  const amb = new THREE.HemisphereLight(0xffffff, 0x998899, LIGHT.ambient);
  const main = new THREE.DirectionalLight(0xffffff, LIGHT.direct);
  const az = THREE.MathUtils.degToRad(LIGHT.azimuthDeg), el = THREE.MathUtils.degToRad(LIGHT.elevationDeg);
  main.position.set(Math.sin(az) * Math.cos(el), Math.sin(el), Math.cos(az) * Math.cos(el));
  const fill = new THREE.DirectionalLight(0xdde5ff, LIGHT.fill);
  fill.position.set(-2, 0.4, 1.7);
  scene.add(amb, main, fill);
}

const loader = new GLTFLoader();
loader.register(p => new VRMLoaderPlugin(p));
loader.register(p => new VRMAnimationLoaderPlugin(p));
const { userData: { vrm } } = await loader.loadAsync(resolve(pack.model));
scene.add(vrm.scene);
vrm.scene.traverse(o => {
  if (o.isMesh) {
    o.frustumCulled = false;
    for (const m of [o.material].flat()) if (m.shadeColorFactor) {   // mismo contraste de sombra MToon que el visor
      m.shadeColorFactor.lerp(new THREE.Color(0.8, 0.8, 0.8), 1 - LIGHT.shadow);
      m.shadingToonyFactor *= 0.55 + 0.45 * LIGHT.shadow;
    }
  }
});
if (vrm.lookAt) {
  const lookProxy = new VRMLookAtQuaternionProxy(vrm.lookAt);
  lookProxy.name = 'VRMLookAtQuaternionProxy';
  vrm.scene.add(lookProxy);
  vrm.lookAt.autoUpdate = false;
}
const springs = vrm.springBoneManager;
const H = vrm.humanoid;
const node = n => H.getNormalizedBoneNode(n);

// ── animación ──────────────────────────────────────────────────────────────
const animBase = pack.animations?.manifest ? resolve(pack.animations.manifest) : null;
const animManifest = animBase ? await (await fetch(animBase)).json() : {};
const mixer = new THREE.AnimationMixer(vrm.scene);
const transition = new PoseTransition(0.45);
const clips = new Map();
function loadClip(name) {
  const entry = animManifest[name];
  if (!entry) return Promise.reject(Error(`animación desconocida: ${name}`));
  if (!clips.has(name)) clips.set(name, loader.loadAsync(new URL(entry.file, animBase).href)
    .then(a => createVRMAnimationClip(a.userData.vrmAnimations[0], vrm))
    .catch(e => { clips.delete(name); throw e; }));
  return clips.get(name);
}
const state = { action: 'idle', clip: null, then: null, visible: false, physics: true, mode: 'interactive', fps: 30,
  overrides: {}, actionFace: {}, followCursor: LOOK.followCursor };
let current;
let playToken = 0;
async function playClip(name, { then = null, fade = true, loop } = {}) {
  const token = ++playToken;
  const clip = await loadClip(name);
  if (token !== playToken) return;
  const action = mixer.clipAction(clip);
  const isLoop = loop ?? animManifest[name].loop ?? false;
  action.setLoop(isLoop ? THREE.LoopRepeat : THREE.LoopOnce, isLoop ? Infinity : 1);
  action.clampWhenFinished = true;
  if (action !== current) {
    action.reset().play();
    if (current && fade) transition.start(action); else transition.jump(action);
    current = action;
  } else if (!isLoop) {
    action.reset().play();
  }
  state.clip = name;
  state.then = isLoop ? null : (then ?? 'idle');
}
mixer.addEventListener('finished', e => {
  if (e.action !== current) return;
  const next = state.then;
  state.then = null;
  post({ type: 'event', event: 'finished', clip: state.clip, next });
  if (next === 'hide') hide();
  else if (next) doAction(next).catch(() => {});
});
async function doAction(name, opts = {}) {
  const a = pack.actions?.[name];
  if (!a) throw Error(`acción desconocida: ${name}`);
  state.action = name;
  state.actionFace = a.face ?? {};
  if (a.clip) await playClip(a.clip, { then: a.then, ...opts });
  return { action: name, clip: a.clip };
}

// ── encuadre y orientación ─────────────────────────────────────────────────
const height = (() => {
  // altura real: punta de la cabeza (caja de las mallas) sobre los pies
  const box = new THREE.Box3().setFromObject(vrm.scene);
  return box.max.y - Math.min(0, box.min.y);
})();
let side = 'right';
function frame() {
  const fov = THREE.MathUtils.degToRad(S.cameraFovDeg);
  const h = height * (1 + 2 * S.padding);
  const d = (h / 2) / Math.tan(fov / 2);
  const pitch = THREE.MathUtils.degToRad(S.cameraPitchDeg);
  const cy = height / 2 + height * 0.01;
  camera.position.set(0, cy - Math.sin(pitch) * d, Math.cos(pitch) * d);
  camera.lookAt(0, cy, 0);
  camera.aspect = S.aspect;
  camera.updateProjectionMatrix();
  const yaw = THREE.MathUtils.degToRad(S.facingYawDeg) * (side === 'right' ? -1 : side === 'left' ? 1 : 0);
  vrm.scene.rotation.y = yaw;
}
frame();
function resize() {
  const w = innerWidth, h = innerHeight;
  renderer.setPixelRatio(devicePixelRatio || 1);
  renderer.setSize(w, h, false);
  S.aspect = w / h;
  frame();
}
addEventListener('resize', () => { resize(); dirtyRegions = true; });
resize();

// ── mirada al cursor ───────────────────────────────────────────────────────
const cursor = { x: 0, y: 0, lastMove: -1e9, inside: false };
const pointer = { events: 0, x: null, y: null };
let attention = 0;
const v3 = new THREE.Vector3(), v3b = new THREE.Vector3(), headQ = new THREE.Quaternion(), euler = new THREE.Euler();
function cursorYawPitch() {
  // el cursor está sobre el plano de la pantalla, a 0,6 de la distancia a la cámara
  const ndcX = (cursor.x / innerWidth) * 2 - 1, ndcY = -(cursor.y / innerHeight) * 2 + 1;
  v3.set(ndcX, ndcY, 0.5).unproject(camera).sub(camera.position).normalize();
  const t = camera.position.z * 0.6;
  const p = camera.position.clone().addScaledVector(v3, t / Math.max(0.2, -v3.z));
  node('head').getWorldPosition(v3b);
  const local = vrm.scene.worldToLocal(p.clone()).sub(vrm.scene.worldToLocal(v3b.clone()));
  const yaw = THREE.MathUtils.radToDeg(Math.atan2(local.x, local.z));
  const pitch = THREE.MathUtils.radToDeg(Math.atan2(-local.y, Math.hypot(local.x, local.z)));
  return [THREE.MathUtils.clamp(yaw, -LOOK.maxYawDeg, LOOK.maxYawDeg), THREE.MathUtils.clamp(pitch, -LOOK.maxPitchDeg, LOOK.maxPitchDeg)];
}

// ── expresiones ────────────────────────────────────────────────────────────
const EM = vrm.expressionManager;
const exprNames = (EM?.expressions ?? []).map(e => e.expressionName);
const overrideNow = {};
const mouthNames = ['aa', 'ee', 'ih', 'oh', 'ou'];
const voiceMouth = { name: '', weight: 0, until: 0 };
const mouthBase = new Map();
const mic = document.getElementById('mic');
let micTimer;
function micActive(seconds) {
  clearTimeout(micTimer);
  mic.hidden = !seconds;
  if (seconds) micTimer = setTimeout(() => { mic.hidden = true; }, seconds * 1000);
}
const mouthCur = Object.fromEntries(mouthNames.map(n => [n, 0]));
function applyMouth(now, dt) {
  // Aproximación exponencial (~50 ms) hacia el vísema recibido: sin saltos entre mensajes de 40 ms.
  const active = now < voiceMouth.until && voiceMouth.name && voiceMouth.weight > 0;
  const k = 1 - Math.exp(-dt / 0.05);
  let any = false;
  for (const name of mouthNames) {
    const target = active && name === voiceMouth.name ? voiceMouth.weight : 0;
    mouthCur[name] += (target - mouthCur[name]) * k;
    if (mouthCur[name] < 0.004) mouthCur[name] = 0;
    if (mouthCur[name] > 0) any = true;
  }
  if (!any && !active) return;
  for (const name of mouthNames) {
    if (!exprNames.includes(name)) continue;
    const base = EM.getValue(name) ?? 0;
    mouthBase.set(name, base);
    EM.setValue(name, Math.max(base * 0.3, mouthCur[name]));
  }
}
function restoreMouth() {
  for (const [name, value] of mouthBase) EM.setValue(name, value);
  mouthBase.clear();
}
function applyExpressions(dt) {
  if (!EM) return;
  for (const name of new Set([...Object.keys(state.overrides), ...Object.keys(overrideNow), ...Object.keys(state.actionFace)])) {
    const target = state.overrides[name]?.value ?? state.actionFace[name] ?? 0;
    const speed = state.overrides[name]?.speed ?? 4;
    const cur = overrideNow[name] ?? 0;
    const next = cur + Math.sign(target - cur) * Math.min(Math.abs(target - cur), speed * dt);
    overrideNow[name] = next;
    if (next > 0.001) EM.setValue(name, Math.max(EM.getValue(name) ?? 0, next));
    if (next <= 0.001 && target === 0) delete overrideNow[name];
  }
}

// ── zonas de entrada (para que lo transparente no capture el ratón) ────────
const SEGMENTS = [ // [hueso, hueso hijo o null, radio como fracción de la altura]
  ['head', null, 0.085], ['neck', 'head', 0.05], ['upperChest', 'neck', 0.1], ['chest', 'neck', 0.1], ['spine', 'chest', 0.1],
  ['hips', 'spine', 0.12], ['leftUpperLeg', 'leftLowerLeg', 0.075], ['rightUpperLeg', 'rightLowerLeg', 0.075],
  ['leftLowerLeg', 'leftFoot', 0.045], ['rightLowerLeg', 'rightFoot', 0.045],
  ['leftUpperArm', 'leftLowerArm', 0.04], ['rightUpperArm', 'rightLowerArm', 0.04],
  ['leftLowerArm', 'leftHand', 0.035], ['rightLowerArm', 'rightHand', 0.035],
  ['leftHand', 'leftMiddleProximal', 0.045], ['rightHand', 'rightMiddleProximal', 0.045],
];
let dirtyRegions = true, lastRegions = '', regionTimer = 0;
function projectPx(p) {
  v3.copy(p).project(camera);
  return [(v3.x * 0.5 + 0.5) * innerWidth, (-v3.y * 0.5 + 0.5) * innerHeight];
}
function computeRegions() {
  const pxPerM = innerHeight / (height * (1 + 2 * S.padding));
  const rects = [];
  for (const [a, b, r] of SEGMENTS) {
    const na = node(a);
    if (!na) continue;
    const pa = projectPx(na.getWorldPosition(new THREE.Vector3()));
    const nb = b && node(b);
    const pb = nb ? projectPx(nb.getWorldPosition(new THREE.Vector3())) : pa;
    const rad = r * height * pxPerM;
    const x0 = Math.min(pa[0], pb[0]) - rad, x1 = Math.max(pa[0], pb[0]) + rad;
    const y0 = Math.min(pa[1], pb[1]) - (a === 'head' ? rad * 1.5 : rad), y1 = Math.max(pa[1], pb[1]) + rad;
    rects.push([x0, y0, x1, y1].map(v => Math.round(v / 4) * 4));
  }
  const clipped = rects.map(([x0, y0, x1, y1]) => [Math.max(0, x0), Math.max(0, y0), Math.min(innerWidth, x1), Math.min(innerHeight, y1)])
    .filter(([x0, y0, x1, y1]) => x1 > x0 && y1 > y0).map(([x0, y0, x1, y1]) => [x0, y0, x1 - x0, y1 - y0]);
  const key = JSON.stringify(clipped);
  if (key !== lastRegions) { lastRegions = key; post({ type: 'regions', rects: clipped }); }
}

// ── aparecer / desaparecer ─────────────────────────────────────────────────
let raf = 0, last = 0, accum = 0;
const metrics = { fps: 0, frameMs: 0, cpuMs: 0, frames: 0, t0: 0, cpuSum: 0, intervals: [] };
function startLoop() { if (!raf) { last = performance.now(); metrics.t0 = last; raf = requestAnimationFrame(loop); } }
function stopLoop() { if (raf) cancelAnimationFrame(raf); raf = 0; }
let hideToken = 0;
async function show({ action } = {}) {
  hideToken++;
  state.visible = true;
  startLoop();
  if (!current) await doAction('idle', { fade: false });
  else if (action) await doAction(action);
  springs?.reset();
  requestAnimationFrame(() => document.body.classList.add('shown'));
  dirtyRegions = true;
  return { visible: true };
}
function hide() {
  const token = ++hideToken;
  voiceMouth.until = 0;
  micActive(0);
  document.body.classList.remove('shown');
  return new Promise(res => setTimeout(() => {
    if (token !== hideToken) return res({ visible: true });
    state.visible = false;
    stopLoop();
    // vuelve al reposo para que la próxima aparición empiece natural
    doAction('idle', { fade: false }).catch(() => {});
    post({ type: 'hidden' });
    res({ visible: false });
  }, 650));
}

// ── bucle ──────────────────────────────────────────────────────────────────
function loop(now) {
  raf = requestAnimationFrame(loop);
  const minGap = 1000 / state.fps - 2;
  const gap = now - last;
  if (gap < minGap) return;
  last = now;
  const t0 = performance.now();
  const dt = Math.min(gap / 1000, 0.1);
  transition.update(dt);
  if (mouthBase.size) restoreMouth();
  mixer.update(dt);
  // mirada: la del clip, desviada hacia el cursor cuando hay atención
  const recent = (now - cursor.lastMove) < 2600;
  const want = state.followCursor && recent ? 1 : 0;
  attention += (want - attention) * Math.min(1, dt * (want ? 4 : 1.2));
  if (attention > 0.01 && vrm.lookAt) {
    const [cy, cp] = cursorYawPitch();
    const yaw = vrm.lookAt.yaw, pitch = vrm.lookAt.pitch;
    vrm.lookAt.yaw = yaw + (cy - yaw) * attention;
    vrm.lookAt.pitch = pitch + (cp - pitch) * attention;
    const hs = LOOK.headShare * attention;
    headQ.setFromEuler(euler.set(THREE.MathUtils.degToRad(cp * hs * 0.6), THREE.MathUtils.degToRad(cy * hs), 0, 'YXZ'));
    node('head').quaternion.multiply(headQ);
  }
  vrm.lookAt?.update(dt);
  applyExpressions(dt);
  applyMouth(now, dt);
  vrm.update(dt);
  renderer.render(scene, camera);
  regionTimer += dt;
  if ((dirtyRegions || regionTimer > 0.2) && state.mode === 'interactive') { regionTimer = 0; dirtyRegions = false; computeRegions(); }
  const cpu = performance.now() - t0;
  metrics.frames++; metrics.cpuSum += cpu; metrics.intervals.push(gap);
  if (now - metrics.t0 >= 1000) {
    const iv = metrics.intervals.sort((a, b) => a - b);
    Object.assign(metrics, { fps: metrics.frames * 1000 / (now - metrics.t0), cpuMs: metrics.cpuSum / metrics.frames,
      frameMs: iv.reduce((a, b) => a + b, 0) / iv.length, p95Ms: iv[Math.ceil(iv.length * 0.95) - 1], p99Ms: iv[Math.ceil(iv.length * 0.99) - 1] });
    post({ type: 'metrics', fps: +metrics.fps.toFixed(1), frameMs: +metrics.frameMs.toFixed(2), p95Ms: +metrics.p95Ms.toFixed(2), p99Ms: +metrics.p99Ms.toFixed(2),
      jsMs: +metrics.cpuMs.toFixed(2), triangles: renderer.info.render.triangles, calls: renderer.info.render.calls });
    metrics.frames = 0; metrics.cpuSum = 0; metrics.intervals = []; metrics.t0 = now;
  }
}

// ── interacción ────────────────────────────────────────────────────────────
let drag = null, clickTimer = 0, reactionIndex = 0;
canvas.addEventListener('pointerdown', e => {
  if (state.mode !== 'interactive' || e.button !== 0) return;
  drag = { x: e.clientX, y: e.clientY, moved: false };
  canvas.setPointerCapture(e.pointerId);
});
canvas.addEventListener('pointermove', e => {
  pointer.events++; pointer.x = e.clientX; pointer.y = e.clientY;
  cursor.x = e.clientX; cursor.y = e.clientY; cursor.lastMove = performance.now();
  if (drag && !drag.moved && Math.hypot(e.clientX - drag.x, e.clientY - drag.y) > 5) {
    drag.moved = true;
    post({ type: 'drag', phase: 'start', x: drag.x, y: drag.y });
  }
});
canvas.addEventListener('pointerup', e => {
  if (!drag) return;
  const d = drag; drag = null;
  if (d.moved) { post({ type: 'drag', phase: 'end' }); return; }
  clearTimeout(clickTimer);
  clickTimer = setTimeout(() => {
    const list = [pack.reactions?.click ?? []].flat();
    if (list.length && !state.then) doAction(list[reactionIndex++ % list.length]).catch(() => {});
    post({ type: 'event', event: 'click' });
  }, 260);
});
canvas.addEventListener('dblclick', () => {
  clearTimeout(clickTimer);
  if (pack.reactions?.doubleClick) doAction(pack.reactions.doubleClick).catch(() => {});
  post({ type: 'event', event: 'doubleClick' });
});
canvas.addEventListener('contextmenu', e => {           // clic derecho: lo decide quien escuche (p. ej. abrir el chat)
  e.preventDefault();
  if (state.mode === 'interactive') post({ type: 'event', event: 'contextClick' });
});
canvas.addEventListener('wheel', e => { if (state.mode === 'interactive') post({ type: 'wheel', dy: Math.sign(e.deltaY) }); }, { passive: true });

// ── órdenes ────────────────────────────────────────────────────────────────
const commands = {
  show: a => show(a),
  hide: () => hide(),
  action: a => doAction(a.name),
  'play-animation': async a => {
    if (!animManifest[a.name]) throw Error(`animación desconocida: ${a.name}`);
    state.action = null; state.actionFace = {};
    await playClip(a.name, { loop: a.loop, then: a.then ?? 'idle' });
    return { clip: a.name };
  },
  'set-expression': a => {
    const name = a.name;
    if (name === 'neutral' || name === 'clear') { for (const k of Object.keys(state.overrides)) state.overrides[k].value = 0; return { expression: 'neutral' }; }
    if (!exprNames.includes(name)) throw Error(`expresión desconocida: ${name}`);
    const value = Math.max(0, Math.min(1, a.weight ?? 1));
    state.overrides[name] = { value, speed: a.speed ?? 4 };
    if (a.duration) setTimeout(() => { if (state.overrides[name]) state.overrides[name].value = 0; }, a.duration * 1000);
    return { expression: name, weight: value };
  },
  'voice-mic': a => {
    micActive(Number.isFinite(a.seconds) ? Math.min(46, Math.max(0, a.seconds)) : 0);
    return {};
  },
  'voice-mouth': a => {
    voiceMouth.name = mouthNames.includes(a.name) ? a.name : '';
    voiceMouth.weight = Number.isFinite(a.weight) ? Math.min(0.55, Math.max(0, a.weight)) : 0;
    voiceMouth.until = a.weight ? performance.now() + 110 : 0;
    return {};
  },
  'set-physics': a => {
    state.physics = !!a.enabled;
    springs?.reset();
    vrm.springBoneManager = state.physics ? springs : null;
    return { physics: state.physics };
  },
  'reset-physics': () => { springs?.reset(); return {}; },
  'set-mode': a => { state.mode = a.mode; if (a.mode === 'interactive') dirtyRegions = true; return { mode: a.mode }; },
  'set-side': a => { side = a.side; frame(); dirtyRegions = true; return { side }; },
  'set-fps': a => { state.fps = Math.max(10, Math.min(60, a.fps)); return { fps: state.fps }; },
  'set-follow-cursor': a => { state.followCursor = !!a.enabled; return { followCursor: state.followCursor }; },
  cursor: a => { cursor.x = a.x; cursor.y = a.y; cursor.lastMove = performance.now(); return {}; },
  status: () => ({ avatar: pack.id, name: pack.name, visible: state.visible, action: state.action, clip: state.clip,
    physics: state.physics, mode: state.mode, fps: state.fps, followCursor: state.followCursor,
    pointer: { ...pointer },
    expressions: Object.fromEntries(Object.entries(state.overrides).filter(([, v]) => v.value > 0).map(([k, v]) => [k, v.value])),
    mouth: Object.fromEntries(mouthNames.filter(n => exprNames.includes(n)).map(n => [n, +mouthCur[n].toFixed(3)])),
    metrics: { fps: +metrics.fps.toFixed(1), frameMs: +(metrics.frameMs || 0).toFixed(2), jsMs: +(metrics.cpuMs || 0).toFixed(2) } }),
  catalog: () => ({ actions: Object.keys(pack.actions ?? {}), animations: Object.keys(animManifest), expressions: exprNames }),
};
window.__stage = {
  async command(msg) {
    const fn = commands[msg.cmd];
    if (!fn) throw Error(`orden desconocida: ${msg.cmd}`);
    return (await fn(msg)) ?? {};
  },
};
if (animManifest.idle) await loadClip('idle');
await doAction('idle', { fade: false });
mixer.update(0); vrm.update(0); renderer.render(scene, camera);
post({ type: 'ready', avatar: pack.id, name: pack.name, ...commands.catalog() });
