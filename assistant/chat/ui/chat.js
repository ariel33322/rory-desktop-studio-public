'use strict';
// Interfaz del chat. Solo habla con el host GTK (messageHandlers.chat), que reenvía al núcleo por socket Unix.
const $ = s => document.querySelector(s);
const el = (tag, cls, html) => { const e = document.createElement(tag); if (cls) e.className = cls; if (html != null) e.innerHTML = html; return e; };
const icon = id => `<svg><use href="#${id}"/></svg>`;
const esc = s => window.md.esc(String(s ?? ''));

// ── puente ─────────────────────────────────────────────────────────────────
const pending = new Map();
let nextId = 1;
function post(obj) { window.webkit.messageHandlers.chat.postMessage(JSON.stringify(obj)); }
function call(cmd, args = {}) {
  const id = nextId++;
  return new Promise((resolve, reject) => {
    pending.set(id, { resolve, reject });
    post({ t: 'core', id, req: { cmd, ...args } });
    setTimeout(() => { if (pending.has(id)) { pending.delete(id); reject(new Error('el núcleo no respondió')); } }, 130000);
  });
}
window.rory = {
  reply(id, resp) {
    const p = pending.get(id); if (!p) return; pending.delete(id);
    resp.ok ? p.resolve(resp.result) : p.reject(new Error(resp.error || 'error'));
  },
  rx(ev) { try { onEvent(ev); } catch (e) { console.error(e); } },
  show() { document.body.classList.add('shown'); setTimeout(() => $('#input').focus(), 60); refreshStatus(); },
  hide() { document.body.classList.remove('shown'); closeGameAsk(); $('#screen-ask').hidden = true; $('#b-screen').setAttribute('aria-pressed', 'false'); },
  core(state) { S.coreUp = state; if (state) boot(); else { setStatus('sin núcleo', 'error'); renderScreen({ active: false }); renderGame({ active: false }); } },
};

// ── estado ─────────────────────────────────────────────────────────────────
const S = {
  coreUp: false, booted: false, convs: [], cur: null, msgs: new Map(), order: [], generating: null,
  settings: null, catalog: null, secrets: {}, status: null, persona: null, mem: { kind: '', q: '' },
  proposals: new Map(), stick: true, renderQ: new Set(), lastTyping: 0,
};

function toast(t, ms = 1800) {
  const e = $('#toast'); e.textContent = t; e.classList.add('on');
  clearTimeout(toast.t); toast.t = setTimeout(() => e.classList.remove('on'), ms);
}
function fmtMs(ms) { return ms == null ? '' : ms < 1000 ? `${ms} ms` : `${(ms / 1000).toFixed(1).replace('.', ',')} s`; }
function prettyModel(m) {
  if (!m) return '';
  return m.replace(/\.gguf$/i, '').replace(/-(q\d_k_m|Q\d_K_M|Q\d_0|q\d_0)$/i, '').replace(/^LiquidAI_/, '').replace(/-instruct/i, '');
}

async function boot() {
  if (S.booted) { refreshStatus(); syncScreen(); syncGame(); return; }
  S.booted = true;
  try {
    const st = await call('settings.get');
    applySettings(st.settings); S.catalog = st.catalog; S.secrets = st.secrets; S.secretsStore = st.secrets_store;
    S.convs = await call('conv.list');
    renderConvs();
    if (S.convs.length) await openConv(S.convs[0].id); else { renderLog(); call('ui.conv', { conv: null }).then(x => { if (x?.switch) openConv(x.switch); if (x?.view === 'emotion') showEmotionPanel(); if (x?.view === 'game') askGame(); }).catch(() => {}); }
    refreshStatus();
    renderVoice(await call('voice.status'));
    syncAvatar(); syncScreen(); syncGame();
    const p = await call('persona.get'); S.persona = p; $('#pname').textContent = p.profile.nombre.toUpperCase();
  } catch (e) { toast('No se pudo cargar: ' + e.message, 4000); S.booted = false; }
}

function applySettings(s) {
  S.settings = s;
  emoIndicator();
  renderVoice();
  document.documentElement.style.setProperty('--alpha', s.chat.opacity);
  $('#fmem').textContent = s.memory.enabled ? (s.memory.capture === 'off' ? 'memoria: solo lectura' : 'memoria activa') : 'memoria desactivada';
}

async function refreshStatus() {
  try { S.status = await call('provider.status'); renderStatus(); } catch (_) { setStatus('sin núcleo', 'error'); }
  syncAvatar();
}

function setStatus(text, cls) {
  $('#stext').textContent = text;
  $('#sdot').className = 'status-dot ' + (cls || '');
}

function renderStatus() {
  const st = S.status; if (!st) return;
  const a = st.active;
  let txt = `${a.via} · ${prettyModel(a.model) || a.provider}`;
  const eng = st.local.engine_state;
  if (a.via === 'local' && eng) {
    txt += eng.state === 'listo' ? ' · cargado' : eng.state === 'cargando' ? ' · despertando…' : eng.state === 'error' ? ' · error' : '';
  }
  if (a.via === 'local' && !st.local.ok) txt = `local no disponible · ${st.local.reason}`;
  if (a.via === 'nube' && !st.cloud.ok && st.mode === 'cloud') txt = `nube no disponible · ${st.cloud.reason}`;
  setStatus(txt, (S.generating ? 'busy ' : '') + (st.simulate ? 'simulado' : a.via === 'nube' ? 'nube' : 'local'));
  $('.status-line').title = `Modo: ${({ auto: 'automático', hybrid: 'local primero', local: 'solo local', cloud: 'solo nube' })[st.mode]}\n` +
    `Nube: ${st.cloud.label} · ${st.cloud.reason}\nLocal: ${st.local.label} · ${st.local.reason}`;
  const banner = $('#banner');
  let b = '';
  if (st.mode === 'auto' && !st.simulate && S.secrets?.[st.cloud.provider]?.configured && !st.cloud.ok)
    b = `Sin acceso a ${st.cloud.label}: Rory responde con su modelo local.`;
  if (st.mode === 'cloud' && !st.cloud.ok) b = `Modo nube: ${st.cloud.reason}.`;
  banner.textContent = b; banner.classList.toggle('on', !!b);
}

// ── eventos del núcleo ──────────────────────────────────────────────────────
function onEvent(ev) {
  switch (ev.ev) {
    case 'voice.state': renderVoice(ev); break;
    case 'avatar.state': renderAvatar(ev); break;
    case 'screen.state':
      renderScreen(ev);
      if (ev.why) toast(ev.why === 'terminó el tiempo' ? 'Terminó el permiso: Rory ya no ve tu escritorio' : 'Rory ya no ve tu escritorio', 3000);
      break;
    case 'voice.transcript': toast(ev.text, 4000); break;
    case 'voice.turn':
      if (S.cur === null) openConv(ev.conv).catch(e => toast(e.message));
      break;
    case 'voice.level':
      toast(`Micrófono · pico ${ev.peak} / umbral ${ev.threshold}`);
      break;
    case 'voice.overload': toast('La cola de voz se llenó. La respuesta completa está en el chat.'); break;
    case 'voice.provider':
      if (ev.active) toast('Voz externa · ElevenLabs', 1600);
      else if (ev.error) toast(ev.error + (ev.fallback ? ' · se usa la voz local' : ''), 5000);
      else if (ev.low && !S.elLowWarned) { S.elLowWarned = true; toast(`Quedan pocos créditos de ElevenLabs en tu presupuesto (${Math.round(ev.budget_left)})`, 6000); }
      break;
    case 'ui.show': post({ t: 'win', op: 'show' }); break;
    case 'ui.hide': post({ t: 'win', op: 'hide' }); break;
    case 'ui.conv': if (ev.conv !== S.cur) openConv(ev.conv).catch(e => toast(e.message)); break;
    case 'ui.view': if (ev.view === 'emotion') showEmotionPanel(); if (ev.view === 'game') askGame(); break;
    case 'desk.game': renderGame(ev); if (ev.why) toast(ev.why, 4000); break;
    case 'msg.new': {
      const m = ev.msg;
      if (m.conv_id !== S.cur) {
        bumpConv(m.conv_id);
        // mensaje por iniciativa con el chat oculto: al abrirlo, que se vea (y así cuente como leído)
        if (m.meta?.initiative && !document.body.classList.contains('shown')) openConv(m.conv_id).catch(() => {});
        break;
      }
      S.msgs.set(m.id, m); S.order.push(m.id);
      if (m.role === 'assistant' && m.status === 'streaming') { S.generating = m.id; updateComposer(); renderStatus(); }
      renderLog(true);
      break;
    }
    case 'msg.meta': { const m = S.msgs.get(ev.id); if (m) { m.meta = ev.meta; queueRender(m.id); } break; }
    case 'msg.delta': {
      const m = S.msgs.get(ev.id); if (!m) break;
      m.content += ev.text; queueRender(m.id);
      break;
    }
    case 'msg.reset': {                          // retira un preámbulo que no era la respuesta
      const m = S.msgs.get(ev.id); if (!m) break;
      m.content = ''; queueRender(m.id);
      break;
    }
    case 'msg.done': {
      const m = ev.msg;
      if (S.generating === m.id) { S.generating = null; updateComposer(); }
      if (m.conv_id === S.cur && S.msgs.has(m.id)) { S.msgs.set(m.id, m); renderLog(); }
      bumpConv(m.conv_id); renderStatus();
      break;
    }
    case 'msg.removed': {
      if (ev.conv === S.cur) { S.msgs.delete(ev.id); S.order = S.order.filter(i => i !== ev.id); renderLog(); }
      break;
    }
    case 'conv.new': case 'conv.updated': {
      const i = S.convs.findIndex(c => c.id === ev.conv.id);
      if (i >= 0) S.convs[i] = { ...S.convs[i], ...ev.conv }; else S.convs.unshift(ev.conv);
      if (ev.conv.id === S.cur) { $('#ctitle').textContent = ev.conv.title; S.curConv = { ...S.curConv, ...ev.conv }; }
      renderConvs();
      break;
    }
    case 'conv.deleted': S.convs = S.convs.filter(c => c.id !== ev.conv); renderConvs(); if (ev.conv === S.cur) newConv(); break;
    case 'memory.proposed': S.proposals.set(ev.msg, ev.items); if (ev.conv === S.cur) renderLog(); break;
    case 'memory.saved': if (ev.items?.length) toast('Rory recordará: ' + ev.items.map(i => i.content).join(' · '), 3000); break;
    case 'memory.changed': if ($('#p-memory').classList.contains('on') && drawerOpen('settings')) renderMemory(); break;
    case 'settings.updated': applySettings(ev.settings); attNote(); break;
    case 'provider': S.status = ev.status; renderStatus(); attNote(); break;
    case 'attach.changed':
      if (ev.all && !$('#lightbox').hidden) lbClose();
      if ($('#p-ai').classList.contains('on') && drawerOpen('settings')) renderVisionUsage();
      if (ev.all && S.cur) openConv(S.cur).catch(() => {});
      break;
    case 'engine': if (S.status) { S.status.local.engine_state = ev.engine; renderStatus(); } break;
    case 'persona.updated': $('#pname').textContent = ev.profile.nombre.toUpperCase(); break;
  }
}

function bumpConv(cid) {
  call('conv.list').then(l => { S.convs = l; renderConvs(); }).catch(() => {});
}

// ── conversación ───────────────────────────────────────────────────────────
async function openConv(cid) {
  const r = await call('conv.get', { conv: cid });
  S.cur = cid; call('voice.focus', { conv: cid }).catch(() => {});
  call('ui.conv', { conv: cid }).then(x => {
    if (x?.switch && x.switch !== S.cur) openConv(x.switch).catch(() => {});
    if (x?.view === 'emotion') showEmotionPanel(); if (x?.view === 'game') askGame();
  }).catch(() => {});
  S.curConv = r.conv; S.msgs.clear(); S.order = [];
  for (const m of r.messages) { S.msgs.set(m.id, m); S.order.push(m.id); }
  S.generating = r.generating ? (r.messages.filter(m => m.role === 'assistant').pop() || {}).id : null;
  $('#ctitle').textContent = r.conv.title;
  S.stick = true;
  renderLog(); renderConvs(); updateComposer();
}

function newConv() {
  if (S.voice && !['reposo', 'error'].includes(S.voice.state)) voiceCall('voice.cancel');
  call('voice.focus', { conv: null }).catch(() => {});
  S.cur = null; S.curConv = null; S.msgs.clear(); S.order = []; S.generating = null;
  $('#ctitle').textContent = 'Nueva conversación';
  call('ui.conv', { conv: null }).catch(() => {});   // ya no se muestra ninguna conversación (sincroniza «leído»)
  renderLog(); renderConvs(); updateComposer();
  $('#input').focus();
}

// solo diagnóstico (RORY_CHAT_DEBUG): el host carga index.html#debug y puede pedir enviar textos de prueba
window.roryDebugSend = text => {
  if (location.hash !== '#debug') return;
  if (text.startsWith('!click ')) { const e = document.querySelector(text.slice(7)); if (e) e.click(); return; }
  if (text.startsWith('!scroll ')) { document.querySelector(text.slice(8))?.scrollIntoView({ block: 'start' }); return; }
  if (text.startsWith('!key ')) { document.dispatchEvent(new KeyboardEvent('keydown', { key: text.slice(5), bubbles: true, cancelable: true })); return; }
  if (text.startsWith('!wheel ')) { const st = $('#lb-stage').getBoundingClientRect(); for (let i = 0; i < Math.abs(+text.slice(7)); i++) $('#lb-stage').dispatchEvent(new WheelEvent('wheel', { deltaY: Math.sign(+text.slice(7)) * 100, clientX: st.left + st.width / 2, clientY: st.top + st.height / 2, bubbles: true, cancelable: true })); return; }
  if (text === '!dump') {
    post({ t: 'win', op: 'log', text: 'DUMP ' + JSON.stringify({ shown: document.body.classList.contains('shown'),
      thumbs: ATT.items.map(i => [i.name, i.status, i.att?.w, i.att?.h]), note: $('#attnote').hidden ? '' : $('#attnote').textContent,
      lightbox: !$('#lightbox').hidden, lb: $('#lightbox').hidden ? null : [$('#lb-name').textContent, $('#lb-count').textContent, $('#lb-zoom').textContent],
      grid: [...document.querySelectorAll('.att-grid')].map(g => g.querySelectorAll('.img').length),
      gone: document.querySelectorAll('.att-grid .img.gone').length,
      loaded: [...document.querySelectorAll('.att-grid img')].filter(i => i.complete && i.naturalWidth > 0).length,
      notes: [...document.querySelectorAll('.msg .state-note')].map(n => n.textContent), input: $('#input').value }) });
    return;
  }
  $('#input').value = text; sendMessage();
};

async function sendMessage() {
  const ta = $('#input');
  const text = ta.value.trim();
  if (S.generating || ATT.sending) return;
  if (ATT.busy || ATT.items.some(i => i.status === 'loading')) { toast('Espera: los archivos todavía se están preparando'); return; }
  if (ATT.items.some(i => i.status === 'error')) { toast('Quita los archivos marcados con «!» antes de enviar', 3000); return; }
  const items = ATT.items.slice();
  const attachments = items.filter(i => !i.att.format).map(i => i.att.lease);
  const documents = items.filter(i => i.att.format).map(i => i.att.lease);
  if (!text && !items.length) return;
  const conv = S.cur;
  ATT.sending = true;
  try {
    let r;
    try {
      r = await call('chat.send', { conv, text, ...(attachments.length ? { attachments } : {}), ...(documents.length ? { documents } : {}) });
    } catch (error) {
      toast(error.message, 3500);
      return;
    }
    if (S.cur === conv && ta.value.trim() === text) { ta.value = ''; autosize(); }
    ATT.items = ATT.items.filter(i => !items.includes(i));
    attRender();
    S.stick = true;
    if (S.cur === conv && S.cur !== r.conv) await openConv(r.conv);
  } catch (error) {
    toast(error.message, 3500);
  } finally {
    ATT.sending = false;
  }
}

async function stopGen() { if (S.cur) try { await call('chat.stop', { conv: S.cur }); } catch (e) { toast(e.message); } }
async function regenerate() { if (S.cur && !S.generating) try { await call('chat.regenerate', { conv: S.cur }); } catch (e) { toast(e.message, 3000); } }

function updateComposer() {
  const b = $('#b-send');
  if (S.generating) { b.classList.add('stop'); b.innerHTML = icon('i-stop'); b.title = 'Detener'; b.disabled = false; }
  else { b.classList.remove('stop'); b.innerHTML = icon('i-send'); b.title = 'Enviar (Intro)'; b.disabled = false; }
}

// ── render ─────────────────────────────────────────────────────────────────
function queueRender(id) {
  S.renderQ.add(id);
  if (S.renderQ.size === 1) requestAnimationFrame(() => {
    for (const i of S.renderQ) { const m = S.msgs.get(i); const node = document.querySelector(`.msg[data-id="${i}"]`); if (m && node) fillMsg(node, m); }
    S.renderQ.clear(); stickBottom();
  });
}

function renderLog() {
  const log = $('#log');
  const atBottom = log.scrollHeight - log.scrollTop - log.clientHeight < 60;
  if (!S.order.length) {
    const name = S.persona?.profile?.nombre?.split(' ')[0] || 'Rory';
    const sc = S.settings?.chat?.shortcut;
    log.innerHTML = `<div class="empty"><svg class="sigil"><use href="#sigil"/></svg><div class="big">«Todavía no sé quién soy, pero sí sé escucharte. Habla.»</div>
      <div class="hint">${esc(name)} conversa contigo aunque no haya conexión.<br>
      ${sc ? `Abre y cierra este chat con <kbd>${esc(sc)}</kbd> o con clic derecho sobre ${esc(name)}.` : ''}</div><svg class="sigil"><use href="#sigil"/></svg></div>`;
    return;
  }
  const lastAssistant = [...S.order].reverse().find(i => S.msgs.get(i)?.role === 'assistant');
  log.innerHTML = '';
  for (const id of S.order) {
    const m = S.msgs.get(id); if (!m) continue;
    const node = el('div', 'msg ' + (m.role === 'user' ? 'user' : 'rory'));
    node.dataset.id = id;
    node.dataset.last = id === lastAssistant ? '1' : '';
    fillMsg(node, m);
    log.appendChild(node);
  }
  if (atBottom || S.stick) { log.scrollTop = log.scrollHeight; }
}

function fillMsg(node, m) {
  if (m.role === 'user') {
    const atts = m.meta?.attachments || [];
    const grid = atts.length ? `<div class="att-grid n${Math.min(atts.length, 2)}">${atts.map((a, i) =>
      `<div class="img" data-img="${i}" title="${esc(a.name)} · ${a.w}×${a.h}"><img src="rory-chat://app/att/${a.sha}.t.webp" alt="${esc(a.name)}" loading="lazy" onerror="this.parentNode.classList.add('gone')"></div>`).join('')}</div>` : '';
    const docs = m.meta?.documents || [];
    const files = docs.length ? `<div class="doc-grid">${docs.map((d, i) =>
      `<div class="doc-setting-row">${docCard(d, `data-act="doc-preview" data-doc="${i}"`)}
        <button type="button" class="icon-btn" data-act="doc-remove" data-doc="${i}" aria-label="Quitar ${esc(d.name)}">×</button></div>`
      ).join('')}</div>` : '';
    node.innerHTML = `${grid}${files}${m.content ? `<div class="body">${esc(m.content)}</div>` : ''}
      <div class="meta"><span class="acts">${m.content ? '<button class="mini-btn" data-act="copy">copiar</button>' : ''}</span></div>`;
    return;
  }
  const streaming = m.status === 'streaming';
  const meta = m.meta || {};
  node.classList.toggle('error', m.status === 'error');
  let body;
  if (streaming && !m.content) {
    const loading = meta.via === 'local' && S.status?.local?.engine_state?.state === 'cargando';
    body = `<span class="thinking"><i></i><i></i><i></i>&nbsp;${loading ? 'despertando su mente local…' : meta.work ? 'Rory ' + esc(meta.work) + '…' : 'Rory medita…'}</span>`;
  } else {
    body = window.md.render(m.content || '') + (streaming ? '<span class="caret"></span>' : '');
  }
  let note = '';
  if (m.status === 'stopped') note = `<div class="state-note">${esc(meta.stop_reason || 'Respuesta detenida')}</div>`;
  if (m.status === 'interrupted') note = '<div class="state-note">— respuesta interrumpida (cierre inesperado)</div>';
  if (m.status === 'error') note = `<div class="err">${esc(meta.error || 'Error al generar la respuesta')}</div>`;
  const via = meta.via ? `<b>${esc(meta.via)}</b> · ${esc(prettyModel(meta.model))}${meta.ms ? ' · ' + fmtMs(meta.ms) : ''}` : '';
  const progress = meta.documents?.progress;
  const work = progress ? `<div class="state-note" role="status">${esc(progress.phase)} ·
    ${progress.done}/${meta.documents.requests} llamadas completadas ·
    ${progress.fragments}/${meta.documents.selected} fragmentos procesados</div>` : '';
  const fb = work + (meta.fallback ? `<div class="state-note">Respaldo · ${esc(meta.fallback)}</div>` : '')
    + (meta.tools?.length ? `<div class="state-note">${esc([...new Set(meta.tools)].map(t => TOOL_LABEL[t] || t).join(' · '))}</div>` : '')
    + (meta.images_sent?.cloud ? `<div class="state-note cloud">${meta.images_sent.n === 1 ? '1 imagen enviada' : meta.images_sent.n + ' imágenes enviadas'} a ${esc(meta.images_sent.provider)} (nube)</div>` : '')
    + (meta.documents?.requests && meta.documents.external ? `<div class="state-note cloud">Análisis con ${esc(meta.documents.destination)}
      · ${meta.documents.selected} fragmentos</div>` : '')
    + (meta.documents?.warnings?.length ? `<div class="state-note warn">${esc(meta.documents.warnings.join(' · '))}</div>` : '')
    + (meta.vision_note ? `<div class="state-note warn">${esc(meta.vision_note)}</div>` : '');
  const shared = meta.shared?.length ? `<div class="att-grid n${Math.min(meta.shared.length, 2)}">${meta.shared.map((a, i) =>
    `<div class="img" data-img="${i}" title="${esc(a.name)} · ${esc(a.credit || '')}"><img src="rory-chat://app/att/${a.sha}.t.webp" alt="${esc(a.name)}" loading="lazy" onerror="this.parentNode.classList.add('gone')"></div>`).join('')}</div>
    <div class="state-note">${meta.shared.map(a => `<a href="#" data-href="${esc(a.page)}">${esc(a.name)}</a>${a.credit ? ' · ' + esc(a.credit) : ''}`).join('<br>')}</div>` : '';
  const sources = meta.sources?.length ? `<div class="state-note">Fuentes: ${meta.sources.map(x => `<a href="#" data-href="${esc(x.url)}">${esc(x.title)}</a>`).join(' · ')}</div>` : '';
  const isLast = node.dataset.last === '1';
  const acts = streaming ? '' : `<span class="acts"><button class="mini-btn" data-act="copy">copiar</button>${isLast && !meta.initiative ? `<button class="mini-btn" data-act="regen">${['error', 'stopped', 'interrupted'].includes(m.status) ? 'reintentar' : 'regenerar'}</button>` : ''}</span>`;
  const props = S.proposals.get(m.id);
  const chips = (props || []).map((p, i) => `<div class="chip" data-prop="${i}"><span class="k">¿Recordar? · ${esc(p.kind)}</span>
     <span class="txt">${esc(p.content)}</span><button class="btn primary" data-act="mem-yes">Recordar</button>
     <button class="btn" data-act="mem-no">Descartar</button></div>`).join('');
  node.innerHTML = `<div class="who">${esc((S.persona?.profile?.nombre || 'Rory').split(' ')[0].toUpperCase())}${meta.initiative ? '<span class="init-tag" title="Mensaje por iniciativa propia">por iniciativa propia</span>' : ''}</div>
    <div class="body">${body}</div>${shared}${note}${sources}${fb}${chips}
    <div class="meta"><span class="via" title="${esc(meta.fallback || '')}">${via}</span>${acts}</div>`;
}

function stickBottom() {
  const log = $('#log');
  if (S.stick) log.scrollTop = log.scrollHeight;
}

$('#log').addEventListener('scroll', () => {
  const log = $('#log');
  S.stick = log.scrollHeight - log.scrollTop - log.clientHeight < 40;
});

$('#log').addEventListener('click', async e => {
  const a = e.target.closest('a[data-href]');
  if (a) { e.preventDefault(); post({ t: 'win', op: 'open-url', url: a.dataset.href }); return; }
  const cc = e.target.closest('[data-copy-code]');
  if (cc) { post({ t: 'win', op: 'copy', text: cc.closest('.codeblock').querySelector('code').textContent }); toast('Código copiado'); return; }
  const im = e.target.closest('.att-grid .img');
  if (im && !im.classList.contains('gone')) {
    const im_ = S.msgs.get(+im.closest('.msg').dataset.id)?.meta, atts = im_?.attachments || im_?.shared || [];
    lbOpen(atts.map(a => ({ src: `rory-chat://app/att/${a.sha}.${{ 'image/png': 'png', 'image/jpeg': 'jpg', 'image/webp': 'webp' }[a.mime]}`, name: a.name, w: a.w, h: a.h })), +im.dataset.img);
    return;
  }
  const b = e.target.closest('[data-act]'); if (!b) return;
  const node = b.closest('.msg'); const id = +node.dataset.id; const m = S.msgs.get(id);
  if (b.dataset.act === 'copy') { post({ t: 'win', op: 'copy', text: m.content }); toast('Mensaje copiado'); }
  if (b.dataset.act === 'regen') regenerate();
  if (b.dataset.act === 'doc-preview') {
    const doc = m.meta.documents[+b.dataset.doc];
    viewDocument(doc, { message: id }, true);
  }
  if (b.dataset.act === 'doc-remove') {
    const doc = m.meta.documents[+b.dataset.doc];
    if (confirm(`¿Quitar «${doc.name}» de este mensaje?`)) {
      try {
        const updated = await call('documents.detach', { sha: doc.sha, message: id });
        if (S.msgs.has(id)) { S.msgs.set(id, updated); renderLog(); }
      } catch (error) { toast(error.message); }
    }
  }
  if (b.dataset.act === 'mem-yes' || b.dataset.act === 'mem-no') {
    const i = +b.closest('.chip').dataset.prop; const list = S.proposals.get(id) || [];
    const p = list[i];
    if (b.dataset.act === 'mem-yes' && p) {
      try { await call('memory.add', { kind: p.kind, content: p.content, source: 'rory', conv: S.cur }); toast('Recordado'); }
      catch (err) { toast(err.message); }
    }
    list.splice(i, 1); if (!list.length) S.proposals.delete(id);
    fillMsg(node, m);
  }
});

// ── conversaciones ─────────────────────────────────────────────────────────
function renderConvs(results) {
  const list = $('#clist'); list.innerHTML = '';
  if (results) {
    if (!results.length) list.innerHTML = '<div class="group-label">Sin coincidencias</div>';
    for (const r of results) {
      const it = el('div', 'conv-item', `<div class="t">${esc(r.title)}</div><div class="p">${r.snippet}</div>`);
      it.onclick = () => { openConv(r.conv_id); closeDrawers(); };
      list.appendChild(it);
    }
    return;
  }
  const now = Date.now() / 1000; let group = '';
  for (const c of S.convs) {
    const age = now - c.updated;
    const g = age < 86400 ? 'Hoy' : age < 7 * 86400 ? 'Esta semana' : 'Anteriores';
    if (g !== group) { group = g; list.appendChild(el('div', 'group-label', g)); }
    const it = el('div', 'conv-item' + (c.id === S.cur ? ' active' : ''),
      `<div class="t">${esc(c.title)}</div><div class="p">${esc(c.preview || 'vacía')}</div>
       <div class="ops"><button class="icon-btn" data-op="rename" title="Renombrar">${icon('i-edit')}</button>
       <button class="icon-btn" data-op="delete" title="Eliminar">${icon('i-trash')}</button></div>`);
    it.onclick = async e => {
      const op = e.target.closest('[data-op]')?.dataset.op;
      if (op === 'delete') {
        e.stopPropagation();
        if (it.dataset.confirm) { await call('conv.delete', { conv: c.id }); toast('Conversación eliminada'); }
        else { it.dataset.confirm = '1'; toast('Pulsa otra vez para eliminar «' + c.title + '»', 2500); setTimeout(() => delete it.dataset.confirm, 2500); }
        return;
      }
      if (op === 'rename') {
        e.stopPropagation();
        const t = it.querySelector('.t'); t.contentEditable = 'true'; t.focus();
        document.getSelection().selectAllChildren(t);
        const done = async save => { t.contentEditable = 'false'; if (save && t.textContent.trim()) await call('conv.rename', { conv: c.id, title: t.textContent.trim() }); else t.textContent = c.title; };
        t.onkeydown = ev => { if (ev.key === 'Enter') { ev.preventDefault(); done(true); } if (ev.key === 'Escape') { ev.stopPropagation(); done(false); } };
        t.onblur = () => done(true);
        return;
      }
      await openConv(c.id); closeDrawers();
    };
    list.appendChild(it);
  }
  if (!S.convs.length) list.appendChild(el('div', 'group-label', 'Aún no hay conversaciones'));
}

let searchT = 0;
$('#csearch').addEventListener('input', e => {
  clearTimeout(searchT);
  const q = e.target.value.trim();
  searchT = setTimeout(async () => { if (!q) return renderConvs(); renderConvs(await call('search', { q })); }, 220);
});

$('#ctitle').addEventListener('dblclick', () => {
  if (!S.cur) return;
  const t = $('#ctitle'); t.contentEditable = 'true'; t.focus(); document.getSelection().selectAllChildren(t);
});
$('#ctitle').addEventListener('keydown', e => {
  if (e.key === 'Enter') { e.preventDefault(); $('#ctitle').blur(); }
  if (e.key === 'Escape') { e.stopPropagation(); $('#ctitle').textContent = S.curConv?.title || ''; $('#ctitle').blur(); }
});
$('#ctitle').addEventListener('blur', async () => {
  const t = $('#ctitle'); if (t.contentEditable !== 'true') return;
  t.contentEditable = 'false';
  const v = t.textContent.trim();
  if (S.cur && v && v !== S.curConv?.title) await call('conv.rename', { conv: S.cur, title: v });
});

// ── cajones ────────────────────────────────────────────────────────────────
function drawerOpen(name) { return $('#d-' + name).classList.contains('on'); }
function openDrawer(name) {
  closeDrawers(true);
  $('#d-' + name).classList.add('on');
  if (name === 'convs') { $('#scrim').classList.add('on'); $('#csearch').value = ''; renderConvs(); }
  if (name === 'settings') renderPane(document.querySelector('.tab.on').dataset.pane);
}
function closeDrawers(keep) {
  for (const d of document.querySelectorAll('.drawer')) d.classList.remove('on');
  $('#scrim').classList.remove('on');
  if (!keep) setTimeout(() => $('#input').focus(), 50);
}
$('#scrim').onclick = () => closeDrawers();
$('#b-convs').onclick = () => drawerOpen('convs') ? closeDrawers() : openDrawer('convs');
$('#b-settings').onclick = () => drawerOpen('settings') ? closeDrawers() : openDrawer('settings');
$('#b-sback').onclick = () => closeDrawers();
$('#b-new').onclick = newConv;
$('#b-new2').onclick = () => { newConv(); closeDrawers(); };
$('#b-close').onclick = () => post({ t: 'win', op: 'hide' });
for (const t of document.querySelectorAll('.tab')) t.onclick = () => {
  document.querySelectorAll('.tab').forEach(x => x.classList.toggle('on', x === t));
  document.querySelectorAll('.pane').forEach(p => p.classList.toggle('on', p.id === t.dataset.pane));
  renderPane(t.dataset.pane);
};
function renderPane(id) { ({ 'p-ai': renderAI, 'p-persona': renderPersona, 'p-memory': renderMemory, 'p-window': renderWindow, 'p-voice': renderVoiceSettings })[id](); }

async function setSetting(changes, msg) {
  try { const r = await call('settings.set', { changes }); applySettings(r.settings); if (msg) toast(msg); if (r.warnings?.length) toast(r.warnings.join(' · '), 3500); return r; }
  catch (e) { toast(e.message, 3500); }
}

function seg(options, value, onpick) {
  const s = el('div', 'seg');
  for (const [v, label] of options) {
    const b = el('button', v === value ? 'on' : '', esc(label));
    b.onclick = () => { s.querySelectorAll('button').forEach(x => x.classList.remove('on')); b.classList.add('on'); onpick(v); };
    s.appendChild(b);
  }
  return s;
}
function field(label, control, help) {
  const f = el('div', 'field'); f.appendChild(el('label', '', esc(label))); f.appendChild(control);
  if (help) f.appendChild(el('div', 'help', help)); return f;
}
function sw(label, checked, onchange) {
  const l = el('label', 'switch'); const i = el('input'); i.type = 'checkbox'; i.checked = !!checked;
  i.onchange = () => onchange(i.checked); l.appendChild(i); l.appendChild(document.createTextNode(label)); return l;
}
function select(opts, value, onchange) {
  const s = el('select', 'inp');
  for (const [v, l] of opts) { const o = el('option', '', esc(l)); o.value = v; if (v === value) o.selected = true; s.appendChild(o); }
  s.onchange = () => onchange(s.value); return s;
}
function range(min, max, step, value, fmt, onchange) {
  const w = el('div', 'row'); const r = el('input'); r.type = 'range'; r.min = min; r.max = max; r.step = step; r.value = value;
  const out = el('span', '', fmt(value)); out.style.cssText = 'flex:0 0 64px;text-align:right;font-size:12px;color:var(--silver)';
  const paint = () => r.style.setProperty('--p', ((r.value - min) / (max - min) * 100) + '%');
  paint();
  r.oninput = () => { out.textContent = fmt(+r.value); paint(); };
  r.onchange = () => onchange(+r.value);
  w.appendChild(r); w.appendChild(out); return w;
}

// ── panel IA ───────────────────────────────────────────────────────────────
const DEVICE_LABEL = { cpu: 'Procesador', 'vulkan:0': 'Gráfica 0 (Vulkan)', 'vulkan:1': 'Gráfica 1 (Vulkan)' };
const TOOL_LABEL = { buscar_archivos: 'Buscó en tus archivos', listar_carpeta: 'Miró carpetas', leer_archivo: 'Leyó archivos', estado_computadora: 'Revisó la computadora', calcular: 'Hizo cuentas', ver_pantalla: 'Miró tu pantalla (solo en esta computadora)',
  buscar_web: 'Buscó en internet', leer_pagina: 'Leyó una página', buscar_imagenes: 'Buscó imágenes', clima: 'Miró el clima', divisas: 'Miró el tipo de cambio' };
async function renderAI() {
  const p = $('#p-ai'); p.innerHTML = '';
  const st = await call('settings.get'); applySettings(st.settings); S.catalog = st.catalog; S.secrets = st.secrets; S.secretsStore = st.secrets_store;
  await refreshStatus();
  const s = S.settings.ai, ps = S.status;
  const now = el('div', 'card');
  const eng = ps.local.engine_state;
  now.innerHTML = `<h3>AHORA</h3><dl class="kv">
    <dt>Responde</dt><dd>${esc(ps.active.via)} · ${esc(ps.active.provider)} · ${esc(prettyModel(ps.active.model))}</dd>
    <dt>Nube</dt><dd>${esc(ps.cloud.label)} — <span class="badge ${ps.cloud.ok ? 'ok' : 'bad'}">${esc(ps.cloud.reason)}</span></dd>
    <dt>Local</dt><dd>${esc(ps.local.label)} — <span class="badge ${ps.local.ok ? 'ok' : 'bad'}">${esc(ps.local.reason)}</span></dd>
    ${eng ? `<dt>Motor</dt><dd>${esc(eng.state)}${eng.pss_mb ? ` · ${Math.round(eng.pss_mb)} MiB` : ''}${eng.load_ms ? ` · carga ${fmtMs(eng.load_ms)}` : ''}</dd>` : ''}
    </dl>`;
  const row = el('div', 'row'); row.style.marginTop = '10px';
  const bt = el('button', 'btn', 'Probar'); bt.onclick = async () => {
    bt.disabled = true; bt.textContent = 'Probando…';
    const r = await call('provider.test').catch(e => ({ ok: false, error: e.message }));
    bt.disabled = false; bt.textContent = 'Probar';
    const reason = r.skipped ? ` · Motivo del respaldo: ${r.skipped}` : '';
    toast(r.ok ? `Responde ${r.via} (${prettyModel(r.model)}) en ${fmtMs(r.ms)}${reason}` : `Fallo: ${r.error}`, 4000);
    renderAI();
  };
  const bu = el('button', 'btn', 'Liberar memoria del modelo'); bu.onclick = async () => { await call('engine.unload'); toast('Modelo local descargado de la memoria'); renderAI(); };
  row.appendChild(bt); row.appendChild(bu); now.appendChild(row);
  p.appendChild(now);

  p.appendChild(field('Modo', seg([['hybrid', 'Local primero'], ['auto', 'Nube primero'], ['local', 'Solo local'], ['cloud', 'Solo nube']], s.mode, v => setSetting({ ai: { mode: v } }).then(renderAI)),
    'Local primero: responde tu computadora, que también ve imágenes con el modelo Qwen3.5-4B. La nube queda para cuando el modelo local falle o para cuando se lo pidas («pregúntale a Gemini…»). Nube primero: al revés. Solo local funciona sin Internet.'));
  p.appendChild(sw('Proveedor simulado (pruebas, sin red ni consumo)', s.simulate, v => setSetting({ ai: { simulate: v } }).then(renderAI)));

  // nube
  const cloud = el('div', 'card'); cloud.innerHTML = '<h3>NUBE</h3>';
  const cp = s.cloud.provider;
  cloud.appendChild(field('Proveedor', select(Object.entries(S.catalog.cloud).map(([k, v]) => [k, v.label]), cp,
    v => setSetting({ ai: { cloud: { provider: v, external_consent: '' } } }).then(renderAI))));
  cloud.append(sw('Autorizo enviar texto y contexto al proveedor de IA seleccionado',
    s.cloud.external_consent === cp,
    v => setSetting({ ai: { cloud: { external_consent: v ? cp : '' } } }).then(renderAI)));
  const mIn = el('input', 'inp'); mIn.value = s.cloud.models[cp] || ''; mIn.setAttribute('list', 'cmodels');
  const dl = el('datalist'); dl.id = 'cmodels'; for (const m of S.catalog.cloud[cp]?.models || []) { const o = el('option'); o.value = m; dl.appendChild(o); }
  mIn.onchange = () => setSetting({ ai: { cloud: { models: { [cp]: mIn.value.trim() } } } }, 'Modelo guardado');
  const mf = field('Modelo', mIn); mf.appendChild(dl); cloud.appendChild(mf);
  if (cp === 'gemini') {
    const catalog = el('div', 'row');
    const refresh = el('button', 'btn', 'Consultar modelos en Google');
    const output = el('div', 'help');
    output.setAttribute('role', 'status');
    catalog.appendChild(refresh);
    cloud.append(catalog, output);
    refresh.onclick = async () => {
      refresh.disabled = true;
      output.textContent = 'Consultando…';
      try {
        const { models } = await call('provider.models', { provider: 'gemini' });
        catalog.querySelector('select')?.remove();
        if (models.length) {
          const choices = select([['', 'Elegir modelo'], ...models.map(m => [m, m])],
            mIn.value.trim().replace(/^models\//, ''), async v => {
              if (!v) return;
              const result = await setSetting({ ai: { cloud: { models: { gemini: v } } } }, 'Modelo guardado');
              if (result) mIn.value = v;
            });
          catalog.appendChild(choices);
        }
        output.textContent = models.length
          ? 'Google anuncia generación para estos modelos. El acceso y la cuota se comprueban al usarlos.'
          : 'Google no devolvió modelos con generación habilitada.';
      } catch (e) {
        output.textContent = e.message;
      } finally {
        refresh.disabled = false;
      }
    };
  }

  if (cp === 'ollama-remote') {
    const u = el('input', 'inp'); u.value = s.cloud.urls['ollama-remote'] || ''; u.placeholder = 'http://servidor:11434';
    u.onchange = () => setSetting({ ai: { cloud: { urls: { 'ollama-remote': u.value.trim() } } } }, 'URL guardada');
    cloud.appendChild(field('URL', u));
  } else {
    const sec = S.secrets[cp] || {};
    const k = el('input', 'inp'); k.type = 'password'; k.placeholder = sec.configured ? `configurada ${sec.hint}` : 'pega aquí la clave de API'; k.autocomplete = 'off';
    const kr = el('div', 'row');
    const save = el('button', 'btn primary', 'Guardar'); save.style.flex = '0';
    save.onclick = async () => { try { await call('secret.set', { provider: cp, value: k.value }); k.value = ''; toast('Clave guardada'); renderAI(); } catch (e) { toast(e.message); } };
    const del = el('button', 'btn danger', 'Borrar'); del.style.flex = '0'; del.disabled = !sec.configured || sec.store === 'entorno';
    del.onclick = async () => { await call('secret.delete', { provider: cp }); toast('Clave eliminada'); renderAI(); };
    kr.appendChild(k); kr.appendChild(save); kr.appendChild(del);
    const where = { 'secret-service': 'el llavero del sistema (Secret Service)', archivo: 'un archivo privado (permisos 0600) en ~/.config/rory-assistant', entorno: 'una variable de entorno' }[sec.store || S.secretsStore];
    cloud.appendChild(field('Clave de API', kr, `Se guarda en ${where}. Nunca se muestra ni se registra.`));
  }
  p.appendChild(cloud);

  if (st.settings.web) {
    const w = el('div', 'card'); w.innerHTML = '<h3>INTERNET</h3>';
    w.appendChild(sw('Buscar en internet cuando haga falta', st.settings.web.enabled, v => setSetting({ web: { enabled: v } })));
    const t = S.secrets.tavily || {}, k = el('input', 'inp'), r = el('div', 'row');
    k.type = 'password'; k.autocomplete = 'off'; k.placeholder = t.configured ? `configurada ${t.hint}` : 'clave de Tavily (opcional)';
    const ok = el('button', 'btn primary', 'Guardar'); ok.style.flex = '0';
    ok.onclick = async () => { try { await call('secret.set', { provider: 'tavily', value: k.value }); toast('Clave guardada'); renderAI(); } catch (e) { toast(e.message); } };
    const no = el('button', 'btn danger', 'Borrar'); no.style.flex = '0'; no.disabled = !t.configured;
    no.onclick = async () => { await call('secret.delete', { provider: 'tavily' }); toast('Clave eliminada'); renderAI(); };
    r.append(k, ok, no);
    w.appendChild(field('Buscador de toda la web', r, 'Sin clave consulta Wikipedia, DuckDuckGo, noticias de BBC Mundo, DW y NASA, imágenes libres, clima y divisas. Con una clave de tavily.com busca en toda la web. Lo que lee en tus archivos no se usa para buscar.'));
    p.appendChild(w);
  }

  // local
  const loc = el('div', 'card'); loc.innerHTML = '<h3>LOCAL (SIN INTERNET)</h3>';
  const L = s.local;
  loc.appendChild(field('Motor', select(Object.entries(S.catalog.local).map(([k, v]) => [k, v.label]), L.engine,
    v => setSetting({ ai: { local: { engine: v } } }).then(renderAI))));
  if (L.engine === 'llamacpp') {
    loc.appendChild(field('Modelo', select(S.catalog.local.llamacpp.models.map(m => [m, prettyModel(m)]), L.model,
      v => setSetting({ ai: { local: { model: v } } }, 'Modelo cambiado').then(renderAI))));
    loc.appendChild(field('Dispositivo', select(S.catalog.local.llamacpp.devices.map(d => [d, DEVICE_LABEL[d] || d]), L.device,
      v => setSetting({ ai: { local: { device: v } } }, 'Dispositivo cambiado').then(renderAI)),
      'Una gráfica dedicada suele ser la más rápida. El modelo ocupa su memoria solo mientras se usa.'));
    loc.appendChild(field('Hilos de CPU', seg([[1, '1'], [2, '2'], [3, '3'], [4, '4']].map(([v, l]) => [v, l]), L.threads,
      v => setSetting({ ai: { local: { threads: v } } }, 'Hilos: ' + v)), 'Más de 2 hilos acelera el modo CPU pero resta fluidez al avatar.'));
  } else if (L.engine === 'ollama') {
    const om = el('input', 'inp'); om.value = L.ollama_model; om.placeholder = 'p. ej. qwen2.5:1.5b';
    om.onchange = () => setSetting({ ai: { local: { ollama_model: om.value.trim() } } }, 'Modelo guardado');
    loc.appendChild(field('Modelo de Ollama', om));
  } else {
    const u = el('input', 'inp'); u.value = L.compatible_url; u.placeholder = 'http://127.0.0.1:1234/v1';
    u.onchange = () => setSetting({ ai: { local: { compatible_url: u.value.trim() } } }, 'URL guardada');
    loc.appendChild(field('URL del servidor', u));
  }
  loc.appendChild(field('Liberar la memoria del modelo tras', select([[60, '1 minuto sin uso'], [180, '3 minutos'], [300, '5 minutos'], [900, '15 minutos'], [0, 'nunca']], L.idle_unload_s,
    v => setSetting({ ai: { local: { idle_unload_s: +v } } }, 'Guardado')), 'El modelo sigue en el disco; solo se libera la RAM/VRAM.'));
  if (L.engine === 'llamacpp') {
    loc.appendChild(field('Trabajo a fondo', seg([['auto', 'Cuando haga falta'], ['always', 'Siempre'], ['off', 'Nunca']], L.deep, v => setSetting({ ai: { local: { deep: v } } })),
      'Razona antes de contestar las tareas complejas. Tarda más y acierta más.'));
    loc.appendChild(sw('Consultar archivos y estado de la computadora (solo lectura)', L.tools, v => setSetting({ ai: { local: { tools: v } } })));
    loc.appendChild(sw('Puede pedir acciones del escritorio por su cuenta', L.actions, v => setSetting({ ai: { local: { actions: v } } })));
  }
  loc.appendChild(sw('Precargar al abrir el chat', L.preload_on_chat_open, v => setSetting({ ai: { local: { preload_on_chat_open: v } } })));
  p.appendChild(loc);

  if (st.settings.hands) {
  const man = el('div', 'card'); man.innerHTML = '<h3>MANOS Y OJOS</h3>';
  man.appendChild(sw('Hacer encargos sencillos en la computadora', st.settings.hands.enabled, v => setSetting({ hands: { enabled: v } })));
  man.appendChild(sw('Usar el modelo local para entenderlos', st.settings.hands.model, v => setSetting({ hands: { model: v } })));
  man.appendChild(el('div', 'help', 'Abre y cierra programas, busca, pone música y ajusta volumen y brillo. Todo se resuelve en esta computadora, sin gastar tokens. Lo demás lo contesta la IA elegida arriba.'));
  p.appendChild(man);
  }

  const gen = el('div', 'card'); gen.innerHTML = '<h3>GENERACIÓN</h3>';
  gen.appendChild(field('Creatividad (temperatura)', range(0, 1.2, 0.05, s.temperature, v => v.toFixed(2), v => setSetting({ ai: { temperature: v } }))));
  gen.appendChild(field('Longitud máxima', range(128, 2048, 64, s.max_tokens, v => `${v} tok`, v => setSetting({ ai: { max_tokens: v } }))));
  p.appendChild(gen);
  p.appendChild(renderVision(st.defaults?.vision));
  p.appendChild(renderDocuments(st.defaults?.documents));
}

// ── personalidad ───────────────────────────────────────────────────────────
async function renderPersona() {
  const p = $('#p-persona'); p.innerHTML = '';
  // dos vistas: el perfil (instrucciones del modelo) y el estado emocional (fase 6.2-A, diagnóstico)
  const pills = el('div', 'pill-tabs');
  for (const [v, l] of [['perfil', 'Perfil'], ['emo', 'Estado emocional'], ['auto', 'Autonomía'], ['expr', 'Expresión del avatar'], ['mem', 'Memoria emocional'], ['pranks', 'Travesuras']]) {
    const b = el('button', 'pill' + ((S.personaView || 'perfil') === v ? ' on' : ''), l);
    b.onclick = () => { S.personaView = v; renderPersona(); };
    pills.appendChild(b);
  }
  p.appendChild(pills);
  if (S.personaView === 'emo') return renderEmotion(p);
  clearInterval(EMO.timer); EMO.timer = null;
  if (S.personaView === 'auto') return renderAutonomy(p);
  if (S.personaView === 'expr') return renderExpression(p);
  if (S.personaView === 'mem') return renderEmoMemory(p);
  if (S.personaView === 'pranks') return renderPranks(p);
  const r = await call('persona.get'); S.persona = r;
  const prof = { ...r.profile };
  await renderTemperament(p);
  p.appendChild(el('div', 'lbl temp-sep', 'Descripción del personaje (texto para el modelo)'));
  if (prof.provisional) p.appendChild(el('div', 'help', '<span class="badge prov">perfil provisional</span>&nbsp; Este perfil inicial es un punto de partida; se definirá en profundidad más adelante.'));
  p.lastChild && (p.lastChild.style.marginBottom = '12px');
  const inputs = {};
  for (const f of r.fields) {
    const long = f.max > 100;
    const c = el(long ? 'textarea' : 'input', 'inp'); c.value = prof[f.key] || ''; c.maxLength = f.max;
    if (long) c.rows = Math.min(6, Math.max(2, Math.ceil((prof[f.key] || '').length / 60)));
    inputs[f.key] = c;
    p.appendChild(field(f.label, c));
  }
  const row = el('div', 'row');
  const save = el('button', 'btn primary', 'Guardar personalidad');
  save.onclick = async () => {
    const np = { ...prof, provisional: false }; for (const k in inputs) np[k] = inputs[k].value;
    try { await call('persona.set', { profile: np }); toast('Personalidad guardada'); renderPersona(); } catch (e) { toast(e.message, 3500); }
  };
  const reset = el('button', 'btn danger', 'Restaurar perfil inicial');
  reset.onclick = async () => {
    if (!reset.dataset.c) { reset.dataset.c = 1; reset.textContent = '¿Seguro? Pulsa otra vez'; setTimeout(() => { delete reset.dataset.c; reset.textContent = 'Restaurar perfil inicial'; }, 3000); return; }
    await call('persona.reset'); toast('Perfil inicial restaurado (se guardó una copia del anterior)', 3000); renderPersona();
  };
  row.appendChild(save); row.appendChild(reset); p.appendChild(row);
  const det = el('details'); det.style.marginTop = '14px';
  det.innerHTML = `<summary class="lbl" style="cursor:pointer">Ver instrucciones resultantes</summary><div class="preview">${esc(r.preview)}</div>`;
  p.appendChild(det);
  p.appendChild(el('div', 'help', 'La personalidad no depende del proveedor: se aplica igual al modelo local y a la nube.'));
}

// ── temperamento (fase 6.2-B): rasgos permanentes; se aplican en caliente ─────────────
async function renderTemperament(p) {
  const r = await call('temperament.get');
  const box = el('div', 'temp');
  const head = el('div', 'temp-head');
  head.innerHTML = `<span class="lbl">Temperamento</span><span class="badge ${r.is_default ? 'def' : 'mod'}">${r.is_default ? esc(r.default_name) + ' · protegido' : 'personalizado'}</span>`;
  box.appendChild(head);
  box.appendChild(el('div', 'help', 'Rasgos permanentes de Rory: deciden <b>cómo</b> reacciona y cómo habla. Lo que siente en cada momento está en «Estado emocional». Los cambios se aplican al instante, sin reiniciar.'));
  let timer = null; const pend = {};
  const push = () => {
    clearTimeout(timer);
    timer = setTimeout(async () => {
      try { const nr = await call('temperament.set', { traits: { ...pend } }); for (const k in pend) delete pend[k]; toast('Temperamento aplicado');
        head.querySelector('.badge').className = 'badge ' + (nr.is_default ? 'def' : 'mod');
        head.querySelector('.badge').textContent = nr.is_default ? nr.default_name + ' · protegido' : 'personalizado';
        const pv = box.querySelector('.preview'); if (pv) pv.textContent = nr.character;
      } catch (e) { toast(e.message, 3500); }
    }, 500);
  };
  for (const m of r.meta) {
    const v = r.traits[m.key], d = r.default[m.key];
    const row = el('div', 'temp-row');
    row.innerHTML = `<div class="temp-top"><span class="n">${esc(m.label)}</span><span class="v">${v}</span></div>`;
    const rg = el('input'); rg.type = 'range'; rg.min = 0; rg.max = 100; rg.step = 1; rg.value = v; rg.style.setProperty('--p', v + '%');
    rg.title = `Predeterminado de Rory: ${d}`;
    rg.oninput = () => { rg.style.setProperty('--p', rg.value + '%'); row.querySelector('.v').textContent = rg.value; };
    rg.onchange = () => { pend[m.key] = +rg.value; push(); };
    row.appendChild(rg);
    row.appendChild(el('div', 'help', esc(m.help) + ` <span class="dflt">(Rory: ${d})</span>`));
    box.appendChild(row);
  }
  const rst = el('button', 'btn', 'Restaurar carácter de Rory Armidel');
  rst.onclick = async () => {
    if (!rst.dataset.c) { rst.dataset.c = 1; rst.textContent = '¿Seguro? Pulsa otra vez'; setTimeout(() => { delete rst.dataset.c; rst.textContent = 'Restaurar carácter de Rory Armidel'; }, 3000); return; }
    await call('temperament.reset'); toast('Temperamento predeterminado restaurado'); renderPersona();
  };
  box.appendChild(rst);
  const det = el('details'); det.innerHTML = '<summary class="lbl" style="cursor:pointer">Ver el carácter que recibe el modelo</summary>';
  det.appendChild(el('div', 'preview', esc(r.character)));
  box.appendChild(det);
  p.appendChild(box);
}

// ── estado emocional (fase 6.2-A): diagnóstico, pausa, restablecer y simulación aislada ─────────────
const EMO = { timer: null, view: 'real', box: null };
const fmtAgo = s => s == null ? '—' : s < 90 ? `${Math.round(s)} s` : s < 5400 ? `${Math.round(s / 60)} min` : `${(s / 3600).toFixed(1).replace('.', ',')} h`;
const PHASES = { conversando: 'conversando', esperando: 'esperando tu respuesta', inactiva: 'sin interacción', descanso: 'descansando (mucho tiempo sin nadie)',
  ocupado: 'usuario ocupado (pantalla completa)', no_molestar: 'no molestar' };
// ── autonomía (fase 6.2-C): ajustes, diagnóstico y simulación aislada ─────────────
// ── fase 6.2-E: memoria emocional ────────────────────────────────────────────
const EMOMEM_SIM = { conversacion_larga: 'Conversación de 1 h', discusion: 'Conversación abandonada', disculpa: 'Vuelve y se disculpa',
  positivas: 'Ratos agradables', insistencia: 'Clics insistentes', ausencia_dia: 'Un día fuera', ausencia_semana: 'Una semana fuera',
  suspension: 'Suspensión de 8 h', fallo_proveedor: 'Falla el proveedor de IA' };
function confirmBtn(label, ask, fn) {
  const b = el('button', 'btn', label); let armed = 0;
  b.onclick = async () => {
    if (Date.now() - armed > 3000) { armed = Date.now(); b.textContent = ask; setTimeout(() => { b.textContent = label; }, 3000); return; }
    armed = 0; b.textContent = label; await fn();
  };
  return b;
}
async function renderEmoMemory(p) {
  const r = await call('emomem.get');
  const c = r.cfg, set = ch => setSetting({ emotion_memory: ch }, 'Memoria emocional actualizada');
  const box = el('div', 'temp'); p.appendChild(box);
  box.appendChild(el('div', 'help', 'Rory recuerda cómo le fue contigo (sin guardar mensajes ni imágenes): solo acontecimientos como «se despidió», «dejó la conversación a medias» o «volvió tras unos días». Con el tiempo pesan menos. Influyen poco a poco en su confianza, nunca en reproches. Todo local, sin IA.'));
  const LV = { nueva: 'recién conocidos', conocida: 'se conocen', cercana: 'cercanos', íntima: 'mucha confianza' };
  const sum = el('dl', 'kv');
  sum.innerHTML = `<dt>Familiaridad</dt><dd>${Math.round(r.familiarity)} / 100 · ${esc(LV[r.level] || r.level)} · ${r.contact_days} día${r.contact_days === 1 ? '' : 's'} de trato</dd>
    <dt>Confianza a largo plazo</dt><dd>${r.trust_bias >= 0 ? '+' : ''}${r.trust_bias.toFixed(1)} (objetivo ${r.trust_target >= 0 ? '+' : ''}${r.trust_target.toFixed(1)}; sobre su base)</dd>
    <dt>Recuerdos</dt><dd>${r.count} · peso positivo ${r.positive.toFixed(2)} · negativo ${r.negative.toFixed(2)}</dd>`;
  box.appendChild(sum);
  box.appendChild(sw('Memoria emocional activada', c.enabled, v => set({ enabled: v }).then(() => renderPersona())));
  const x = v => `×${v.toFixed(2)}`;
  box.appendChild(field('Velocidad de recuperación', range(0.5, 2, 0.05, c.recovery, x, v => set({ recovery: v })), 'Cuánto tarda en volver a su equilibrio (enfado, frustración, aburrimiento…). Ya se le pasa sola, sin exigir disculpas.'));
  box.appendChild(field('Sensibilidad a experiencias positivas', range(0, 2, 0.05, c.positive, x, v => set({ positive: v }))));
  box.appendChild(field('Sensibilidad a experiencias negativas', range(0, 2, 0.05, c.negative, x, v => set({ negative: v })), 'Su orgullo (rasgo de personalidad) también cuenta.'));
  box.appendChild(field('Duración de los recuerdos', range(3, 180, 1, c.duration_days, v => `${v} días`, v => set({ duration_days: v })), 'Tras este tiempo un recuerdo pesa la mitad; al final se olvida.'));
  box.appendChild(field('Evolución de confianza y familiaridad', range(0, 2, 0.05, c.trust_rate, x, v => set({ trust_rate: v })), 'La familiaridad crece por días de trato, no por número de mensajes.'));
  // historial
  const list = el('div', 'emomem-list');
  if (!r.items.length) list.appendChild(el('div', 'help', 'Todavía no hay recuerdos emocionales.'));
  for (const it of r.items.slice(0, 60)) {
    const row = el('div', 'row'); row.style.cssText = 'align-items:center;gap:8px;margin-bottom:6px';
    const sign = it.valence > 0 ? '＋' : it.valence < 0 ? '－' : '·';
    const t = el('div', 'storage-line', `<b>${sign}</b> ${esc(it.label)}${it.count > 1 ? ` (×${it.count})` : ''}<br><small>${new Date(it.last * 1000).toLocaleString('es-MX')} · ${esc(it.valence_label)} · relevancia ${Math.round(it.relevance * 100)} %</small>`);
    t.style.flex = '1';
    const del = el('button', 'btn', 'Eliminar'); del.style.flex = '0';
    del.onclick = async () => { await call('emomem.delete', { id: it.id }).catch(e => toast(e.message)); toast('Recuerdo eliminado'); renderPersona(); };
    row.append(t, del); list.appendChild(row);
  }
  box.appendChild(field('Historial de acontecimientos emocionales', list));
  const rr = el('div', 'row'); rr.style.cssText = 'gap:6px;flex-wrap:wrap';
  rr.append(
    confirmBtn('Restablecer solo el estado emocional', '¿Seguro? Pulsa otra vez', async () => { await call('emotion.reset'); toast('Estado emocional restablecido'); renderPersona(); }),
    confirmBtn('Restablecer solo la memoria emocional', '¿Seguro? Pulsa otra vez', async () => { await call('emomem.reset'); toast('Memoria emocional restablecida'); renderPersona(); }),
    el('button', 'btn', 'Restaurar valores predeterminados'));
  rr.lastChild.onclick = () => set(r.defaults).then(() => renderPersona());
  box.appendChild(field('Restablecer', rr, 'Nada de esto borra conversaciones, ajustes, animaciones ni la memoria general.'));
  // simulador aislado
  const sim = el('div'); const out = el('div', 'help');
  const show = res => {
    const s = res.sim, m = res.memory;
    out.innerHTML = `Simulación: <b>${esc(s.state_labels[s.predominant])}</b> · enfado ${Math.round(s.values.enfado)} · frustración ${Math.round(s.values.frustracion)} · aburrimiento ${Math.round(s.values.aburrimiento)} · confianza ${Math.round(s.values.confianza)} · alegría ${Math.round(s.values.alegria)}<br>Memoria simulada: ${m.count} recuerdos · familiaridad ${Math.round(m.familiarity)} · confianza a largo plazo ${m.trust_bias >= 0 ? '+' : ''}${m.trust_bias.toFixed(1)}${m.items[0] ? ` · último: ${esc(m.items[0].label)}` : ''}`;
  };
  const op = async (o, extra = {}) => { try { show(await call('emotion.sim', { op: o, ...extra })); } catch (e) { out.textContent = e.message ?? String(e); } };
  const r1 = el('div', 'row'); r1.style.cssText = 'gap:6px;flex-wrap:wrap;margin-bottom:6px';
  const b = (l, f) => { const x = el('button', 'btn', l); x.onclick = f; return x; };
  r1.append(b('Empezar (copia del estado real)', () => op('start')), b('Empezar desde el equilibrio', () => op('start', { fresh: true })),
    b('Terminar', () => call('emotion.sim', { op: 'stop' }).then(() => { out.textContent = 'Simulación terminada.'; })));
  const scen = select(Object.entries(EMOMEM_SIM), 'conversacion_larga', () => {});
  const r2 = el('div', 'row'); r2.style.cssText = 'gap:6px;flex-wrap:wrap;margin-bottom:6px';
  r2.append(scen, b('Simular situación', () => op('scenario', { name: scen.value })));
  r1.firstChild.id = 'emo-sim-start'; scen.id = 'emo-sim-scen'; r2.lastChild.id = 'emo-sim-run';
  const r3 = el('div', 'row'); r3.style.cssText = 'gap:6px;flex-wrap:wrap;margin-bottom:6px';
  for (const [l, s] of [['+1 h', 3600], ['+1 día', 86400], ['+1 semana', 604800], ['+4 semanas', 2419200]]) r3.appendChild(b(l, () => op('advance', { seconds: s })));
  r3.appendChild(b('Suspender 8 h', () => op('gap', { seconds: 28800, kind: 'suspensión' })));
  r3.children[2].id = 'emo-sim-week'; out.id = 'emo-sim-out';
  sim.append(r1, r2, r3, out);
  box.appendChild(field('Simulador aislado', sim, 'Trabaja sobre una copia con reloj propio: no cambia lo que Rory siente ni recuerda de verdad.'));
}

// ── fase 6.2-D: expresión emocional del avatar ──────────────────────────────
const EXPR_LABEL = { tranquila: 'Tranquila', alegre: 'Alegre', juguetona: 'Juguetona', curiosa: 'Curiosa', aburrida: 'Aburrida',
  impaciente: 'Impaciente', irritada: 'Irritada', enfadada: 'Enfadada', cansada: 'Cansada' };
const EXPR_DEFAULTS = { enabled: true, face: 1.0, body: 0.7, gestures: 0.5, speed: 1.0, gaze: 'natural',
  states: Object.fromEntries(Object.keys(EXPR_LABEL).map(k => [k, true])) };
async function renderExpression(p) {
  const st = await call('settings.get'); applySettings(st.settings);
  const x = S.settings.avatar.expression;
  const set = (ch, msg = 'Expresión actualizada') => setSetting({ avatar: { expression: ch } }, msg);
  const box = el('div', 'temp'); p.appendChild(box);
  box.appendChild(el('div', 'help', 'Rory expresa en el escritorio su estado emocional real con la cara, la mirada, la cabeza y algunos gestos. Todo se calcula en el equipo, sin llamadas a la IA. Los cambios se ven al momento en el avatar.'));
  const now = el('div', 'help'); now.style.margin = '6px 0 10px'; box.appendChild(now);
  call('expression.state').then(r => {
    const d = r.now, f = s => s ? `${EXPR_LABEL[s.state]} (${Math.round(s.w * 100)} %)` : '';
    now.innerHTML = !r.connected ? 'Rory no está en el escritorio ahora.' : !d.primary ? 'Ahora no expresa ninguna emoción.'
      : `Ahora expresa: <b>${esc(f(d.primary))}</b>${d.secondary ? ` con un toque de ${esc(f(d.secondary))}` : ''}${d.quiet ? ' · sin gestos (no molestar o autonomía en pausa)' : ''}.`;
  }).catch(() => {});
  box.appendChild(sw('Expresiones emocionales en el avatar', x.enabled, v => set({ enabled: v }).then(() => renderPersona())));
  const pct = v => `${Math.round(v * 100)} %`;
  box.appendChild(field('Intensidad facial', range(0, 1.5, 0.05, x.face, pct, v => set({ face: v })), 'Cuánto se nota la emoción en la cara. Por encima de 100 % se acerca al límite seguro del modelo (nunca lo supera).'));
  box.appendChild(field('Intensidad corporal', range(0, 1, 0.05, x.body, pct, v => set({ body: v })), 'Gestos más o menos marcados; 0 % = sin gestos emocionales (solo cara y mirada).'));
  box.appendChild(field('Frecuencia de gestos', range(0, 1, 0.05, x.gestures, v => v === 0 ? 'nunca' : v >= 0.75 ? 'a menudo' : v >= 0.35 ? 'a veces' : 'rara vez', v => set({ gestures: v })), 'Entre un gesto emocional y otro pasan de 5 min (rara vez) a 1 min (a menudo). Nunca interrumpe un movimiento ni la conversación.'));
  box.appendChild(field('Velocidad de transición', range(0.25, 3, 0.05, x.speed, v => v < 0.75 ? 'lenta' : v > 1.5 ? 'rápida' : 'normal', v => set({ speed: v }))));
  box.appendChild(field('Mirada', select([['natural', 'Natural (según la emoción)'], ['calmada', 'Más calmada'], ['cursor', 'Solo seguir el puntero']], x.gaze, v => set({ gaze: v })),
    'Natural: curiosa sigue el puntero más tiempo e inclina la cabeza; aburrida aparta la vista; enfadada mira fija con la cabeza baja.'));
  const chips = el('div', 'emo-co');
  for (const [k, l] of Object.entries(EXPR_LABEL)) {
    const c = el('button', 'chip-s' + (x.states[k] !== false ? ' on' : ''), esc(l));
    c.onclick = () => set({ states: { [k]: !(x.states[k] !== false) } }, `${l}: ${x.states[k] !== false ? 'desactivada' : 'activada'}`).then(() => renderPersona());
    chips.appendChild(c);
  }
  box.appendChild(field('Expresiones activas', chips, 'Pulsa para activar o desactivar cada una. Una emoción desactivada no se muestra: Rory expresa la siguiente que sienta.'));
  // simulador: prueba temporal en el propio avatar; no toca el estado emocional real
  const opts = Object.entries(EXPR_LABEL);
  const prim = select(opts, S.exprTest?.p || 'alegre', v => { S.exprTest = { ...S.exprTest, p: v }; });
  const sec = select([['', 'Sin secundaria'], ...opts], S.exprTest?.s || '', v => { S.exprTest = { ...S.exprTest, s: v }; });
  let inten = S.exprTest?.w ?? 0.7;
  const body = sw('Con gesto corporal', S.exprTest?.b ?? true, v => { S.exprTest = { ...S.exprTest, b: v }; });
  const tr = el('div', 'row'); tr.append(prim, sec); tr.style.cssText = 'gap:6px;margin-bottom:10px';
  const go = el('button', 'btn', 'Probar en Rory'), stop = el('button', 'btn', 'Detener prueba');
  const out = el('div', 'help');
  go.onclick = async () => {
    try {
      const r = await call('expression.test', { primary: { state: prim.value, w: inten }, secondary: sec.value ? { state: sec.value, w: inten * 0.8 } : null,
        body: body.querySelector('input').checked, seconds: 8 });
      out.textContent = `Probando ${EXPR_LABEL[prim.value]} durante 8 s.` + (r.body ? ` Gesto: ${r.body}.` : '');
    } catch (e) { out.textContent = e.message ?? String(e); }
  };
  stop.onclick = () => call('expression.test', { stop: true }).then(() => { out.textContent = 'Prueba detenida.'; }).catch(e => { out.textContent = e.message; });
  const br = el('div', 'row'); br.append(go, stop);
  const sim = el('div'); sim.append(tr, field('Intensidad de la prueba', range(0.2, 1, 0.05, inten, pct, v => { inten = v; S.exprTest = { ...S.exprTest, w: v }; })), body, br, out);
  box.appendChild(field('Probar emociones', sim, 'Se ve en el avatar del escritorio durante unos segundos. No cambia lo que Rory siente ni queda registrado.'));
  const an = el('button', 'btn', 'Asignar animaciones en Rory Animation Studio');
  an.onclick = async () => { an.disabled = true; try { await call('avatar', { action: 'studio' }); toast('Abriendo Rory Animation Studio…'); } catch (e) { toast(e.message, 3500); } setTimeout(() => { an.disabled = false; }, 2500); };
  box.appendChild(field('Animaciones por emoción', an, 'En el grupo «Expresión emocional» puedes asignar una animación a cada estado. Si falta, Rory usa gestos originales parecidos o conserva su postura.'));
  const rs = el('button', 'btn', 'Restaurar valores predeterminados'); rs.style.marginTop = '8px';
  rs.onclick = () => set(EXPR_DEFAULTS, 'Expresión restaurada').then(() => renderPersona());
  box.appendChild(rs);
}

async function renderAutonomy(p) {
  const r = await call('autonomy.get');
  const box = el('div', 'temp'); p.appendChild(box);
  box.appendChild(el('div', 'help', 'Rory decide por su cuenta según su ánimo y su carácter, con señales reales del sistema (nunca mira tu pantalla ni tu teclado). Nunca abre el chat ni te quita el foco. Los cambios se aplican al instante.'));
  const push = async (k, v) => { try { await call('autonomy.set', { config: { [k]: v } }); toast('Autonomía actualizada'); } catch (e) { toast(e.message, 3500); } };
  for (const m of r.meta) {
    const v = r.config[m.key], d = r.defaults[m.key];
    if (typeof d === 'boolean') { const f = el('div', 'temp-row'); f.appendChild(sw(m.label, v, x => push(m.key, x))); f.appendChild(el('div', 'help', esc(m.help))); box.appendChild(f); continue; }
    const [lo, hi] = r.limits[m.key];
    const row = el('div', 'temp-row');
    row.innerHTML = `<div class="temp-top"><span class="n">${esc(m.label)}</span><span class="v">${v}</span></div>`;
    const rg = el('input'); rg.type = 'range'; rg.min = lo; rg.max = hi; rg.value = v;
    const pc = () => rg.style.setProperty('--p', ((rg.value - lo) / (hi - lo) * 100) + '%'); pc();
    rg.oninput = () => { pc(); row.querySelector('.v').textContent = rg.value; };
    rg.onchange = () => push(m.key, +rg.value);
    row.appendChild(rg); row.appendChild(el('div', 'help', esc(m.help) + ` <span class="dflt">(predeterminado: ${d})</span>`));
    box.appendChild(row);
  }
  const rst = el('button', 'btn', 'Restaurar valores predeterminados');
  rst.onclick = async () => {
    if (!rst.dataset.c) { rst.dataset.c = 1; rst.textContent = '¿Seguro? Pulsa otra vez'; setTimeout(() => { delete rst.dataset.c; rst.textContent = 'Restaurar valores predeterminados'; }, 3000); return; }
    await call('autonomy.reset'); toast('Autonomía restaurada'); renderPersona();
  };
  box.appendChild(rst);
  // diagnóstico
  const diag = el('div', 'emo'); p.appendChild(diag);
  const draw = async () => {
    if (!document.body.contains(diag)) return false;
    let st; try { st = await call('autonomy.state'); } catch (e) { diag.innerHTML = `<div class="help">${esc(e.message)}</div>`; return true; }
    const pv = st.preview;
    const rows = pv.considered.map(x => `<div class="emo-ev ${x.blocked.length ? '' : 'state'}"><b>${esc(x.label)}</b> · motivación ${Math.round(x.score * 100)} · prioridad ${Math.round(x.priority * 100)}
      <div class="cause">${esc(x.why)}${x.blocked.length ? ' · <span class="blk">bloqueada: ' + esc(x.blocked.join('; ')) + '</span>' : ''}</div></div>`).join('');
    const hist = st.history.map(h => `<div class="emo-ev"><span class="ago">hace ${fmtAgo(st.now - h.t)}</span><b>${esc(h.label)}</b> · ${esc(h.result)}<div class="cause">${esc(h.detail || '')}</div></div>`).join('') || '<div class="help">Todavía no ha tomado ninguna iniciativa.</div>';
    const dec = st.decisions.slice(0, 8).map(d => `<div class="emo-ev"><span class="ago">hace ${fmtAgo(st.now - d.t)}</span>${d.trigger ? '<span class="tag real">' + esc(d.trigger) + '</span> ' : ''}${esc(d.reason)}</div>`).join('');
    const cds = Object.entries(st.cooldowns).map(([k, s2]) => `${esc(st.labels[k] || k)} (${fmtAgo(s2)})`).join(', ') || 'ninguno';
    diag.innerHTML = `<div class="lbl temp-sep">Diagnóstico</div>
      ${st.emotions_paused ? '<div class="emo-banner paused">El sistema emocional está en pausa: no toma iniciativas.</div>' : ''}
      <div class="help">Ahora mismo: <b>${esc(pv.reason)}</b> (umbral ${Math.round(pv.threshold * 100)})</div>
      <div class="help">Intervenciones: ${st.verbal_last_hour} en la última hora · ${st.verbal_today} hoy${st.unanswered ? ' · <b>espera tu respuesta: no insistirá</b>' : ''}${st.provider_backoff_s ? ' · proveedor en pausa ' + fmtAgo(st.provider_backoff_s) : ''}</div>
      <div class="help">En recuperación: ${cds}</div>
      <details class="emo-log" ${EMO.autoOpen ? 'open' : ''}><summary class="lbl">Qué está considerando</summary>${rows}</details>
      <details class="emo-log" open><summary class="lbl">Últimas iniciativas</summary>${hist}</details>
      <details class="emo-log"><summary class="lbl">Últimas decisiones</summary>${dec}</details>`;
    diag.querySelector('details').ontoggle = e => { EMO.autoOpen = e.target.open; };
    return true;
  };
  await draw();
  clearInterval(EMO.timer);
  EMO.timer = setInterval(async () => { if (!(await draw())) { clearInterval(EMO.timer); EMO.timer = null; } }, 3000);
  // simulación
  const sim = el('details', 'emo-sim'); sim.innerHTML = '<summary class="lbl">Simular decisiones (aislado)</summary>';
  sim.appendChild(el('div', 'help', 'Cada escenario se ejecuta con reloj simulado sobre copias: no envía mensajes, ni voz, ni mueve el avatar, ni llama a la IA.'));
  const btns = el('div', 'emo-evs'), out = el('div', '');
  for (const [k, l] of Object.entries(r.scenarios)) {
    const b = el('button', 'btn small', esc(l));
    b.onclick = async () => {
      out.innerHTML = '<div class="help">Simulando…</div>';
      const s2 = await call('autonomy.simulate', { scenario: k });
      out.innerHTML = `<div class="emo-banner sim">SIMULACIÓN · ${esc(s2.label)} · ${s2.minutes} min simulados</div>
        <div class="help">${s2.verbal} intervenciones verbales · ${s2.moves} movimientos · ${s2.evaluations} evaluaciones · ánimo final: ${esc(s2.final_state)}</div>
        ${s2.acted.map(a => `<div class="emo-ev state"><span class="ago">min ${a.min}</span><span class="tag sim">simulado</span> ${esc(a.reason)}</div>`).join('')}
        ${s2.quiet_reasons.map(q => `<div class="emo-ev"><span class="ago">${q.times}×</span>${esc(q.reason)}</div>`).join('')}`;
    };
    btns.appendChild(b);
  }
  sim.appendChild(btns); sim.appendChild(out); p.appendChild(sim);
}

// ── travesuras (fase 6.3-A): motor de decisión local; el avatar solo ejecuta lo implementado ─────────────
const PRANK_STATES = { tranquila: 'Tranquila', alegre: 'Alegre', juguetona: 'Juguetona', curiosa: 'Curiosa', aburrida: 'Aburrida',
  impaciente: 'Impaciente', irritada: 'Irritada', enfadada: 'Enfadada', cansada: 'Cansada' };
const PRANK_RESULT = { hecha: 'hecha', 'sin éxito': 'sin éxito', cancelada: 'cancelada', rechazada: 'rechazada por el avatar', error: 'detenida por error',
  caducada: 'caducada', interrumpida: 'interrumpida' };
async function renderPranks(p) {
  const r = await call('mischief.get');
  const box = el('div', 'temp'); p.appendChild(box);
  const head = el('div', 'temp-head');
  head.innerHTML = `<span class="lbl">Travesuras</span><span class="badge ${r.is_default ? 'def' : 'mod'}">${r.is_default ? 'predeterminado' : 'personalizado'}</span>`;
  box.appendChild(head);
  box.appendChild(el('div', 'help', 'Pequeñas travesuras <b>visuales</b> que Rory decide por su cuenta según su ánimo, su carácter y la confianza que te tiene, sin llamar a la IA. Nunca intercepta tu teclado ni tus clics, no cierra aplicaciones, no toca archivos ni ejecuta comandos. Respeta «no molestar», la pantalla completa, las conversaciones y la pausa de autonomía, y se detiene al arrastrarla.'));
  const push = async (ch, msg = 'Travesuras actualizadas') => { try { await call('mischief.set', { config: ch }); toast(msg); } catch (e) { toast(e.message, 3500); } };
  const slider = (into, m) => {
    const v = r.config[m.key], d = r.defaults[m.key];
    if (typeof d === 'boolean') { const f = el('div', 'temp-row'); f.appendChild(sw(m.label, v, x => push({ [m.key]: x }).then(() => renderPersona()))); f.appendChild(el('div', 'help', esc(m.help))); into.appendChild(f); return; }
    const [lo, hi] = r.limits[m.key];
    const row = el('div', 'temp-row');
    const lvl = x => m.key === 'intensity' ? ` · hasta ${['', 'suaves', 'medias', 'altas'][x < 34 ? 1 : x < 67 ? 2 : 3]}` : '';
    row.innerHTML = `<div class="temp-top"><span class="n">${esc(m.label)}</span><span class="v">${v}${lvl(v)}</span></div>`;
    const rg = el('input'); rg.type = 'range'; rg.min = lo; rg.max = hi; rg.value = v;
    const pc = () => rg.style.setProperty('--p', ((rg.value - lo) / (hi - lo) * 100) + '%'); pc();
    rg.oninput = () => { pc(); row.querySelector('.v').textContent = rg.value + lvl(+rg.value); };
    rg.onchange = () => push({ [m.key]: +rg.value });
    row.appendChild(rg); row.appendChild(el('div', 'help', esc(m.help) + ` <span class="dflt">(predeterminado: ${d})</span>`));
    into.appendChild(row);
  };
  for (const m of r.meta) slider(box, m);
  // 6.3-B: ajustes de las travesuras con el puntero
  const pbox = el('div', 'temp'); pbox.id = 'pr-pointer'; p.appendChild(pbox);
  pbox.appendChild(el('div', 'lbl', 'Puntero'));
  pbox.appendChild(el('div', 'help', 'Rory solo <b>mira</b> dónde está tu puntero: nunca lo mueve, lo oculta ni lo bloquea, y tus clics siempre llegan a la aplicación de debajo.'));
  for (const m of r.pointer_meta || []) slider(pbox, m);
  // 6.3-C: ventanas
  const wbox = el('div', 'temp'); wbox.id = 'pr-windows'; p.appendChild(wbox);
  wbox.appendChild(el('div', 'lbl', 'Ventanas'));
  wbox.appendChild(el('div', 'help', 'Rory solo <b>lee</b> la posición y el tamaño de las ventanas (nunca su contenido; nada sale de tu equipo). Para asomarse se coloca <b>detrás</b> de las ventanas. Solo puede <b>mover</b> ventanas flotantes que autorices aquí, nunca la activa, sin cambiar su tamaño, foco ni espacio de trabajo. Las de contraseñas, autenticación, bloqueo y sistema nunca se tocan.'));
  for (const m of r.window_meta || []) slider(wbox, m);
  const wl = el('div', ''); wbox.appendChild(wl);
  const drawWins = async () => {
    let w; try { w = await call('mischief.windows'); } catch (e) { wl.innerHTML = `<div class="help">${esc(e.message)}</div>`; return; }
    const allow = w.push_allow || [], excl = w.window_exclude || [], info = w.windows || {}, pend = w.push_allow_pending || [];
    const grants = info.grants || [];
    const act = async (cmd, args, msg) => { try { await call(cmd, args); toast(msg); } catch (e) { toast(e.message, 3500); } drawWins(); };
    const setCfg = async ch => { try { await call('mischief.set', { config: ch }); toast('Ventanas actualizadas'); } catch (e) { toast(e.message, 3500); } drawWins(); };
    const isEx = c => excl.map(x => x.toLowerCase()).includes((c || '').toLowerCase());
    const rows = (info.open || []).map((o, i) => {
      const tags = [o.floating ? 'flotante' : 'mosaico', o.active ? 'activa' : '', o.system ? 'sistema · nunca' : '', isEx(o.class) ? 'excluida' : '', o.granted ? 'permitida (esta ventana)' : ''].filter(Boolean).map(t => `<span class="tag">${esc(t)}</span>`).join(' ');
      const btns = o.system ? '' : `<button class="btn small" data-ex="${i}">${isEx(o.class) ? 'Quitar exclusión' : 'Excluir aplicación'}</button>` +
        (o.floating ? ` <button class="btn small" data-aa="${i}">Permitir empujar: aplicación</button>` +
          (o.id ? (o.granted ? ` <button class="btn small" data-rw="${esc(o.id)}">Quitar permiso de esta ventana</button>`
                             : ` <button class="btn small" data-aw="${i}" title="Solo esta ventana mientras esté abierta (no se guarda)">Solo esta ventana</button>`) : '') : '');
      return `<div class="emo-ev"><b>${esc(o.class || '?')}</b> · ${esc(o.title || '')} ${tags}<div class="row">${btns}</div></div>`;
    }).join('') || '<div class="help">No hay ventanas a la vista en el espacio de trabajo de Rory (o el avatar no está encendido).</div>';
    const al = (allow.map((a, i) => `<div class="emo-ev">${esc(a.app)} · toda la aplicación (se guarda) <button class="btn small" data-ra="${i}">Quitar</button></div>`).join('') +
      grants.map(g => `<div class="emo-ev">${esc(g.class)} · solo la ventana «${esc(g.title || 'sin título')}» (hasta que se cierre) <button class="btn small" data-rw="${esc(g.id)}">Quitar</button></div>`).join('') +
      (pend.length ? `<div class="help">Estas reglas antiguas de «una sola ventana» se basaban en el título y ya no autorizan nada; vuelve a elegir la ventana con «Solo esta ventana»:</div>` +
        pend.map((a, i) => `<div class="emo-ev">${esc(a.app)} · «${esc(a.title)}» <button class="btn small" data-rp="${i}">Descartar</button></div>`).join('') : '')) ||
      '<div class="help">Ninguna: empujar ventanas no puede ocurrir.</div>';
    const exl = excl.map((x, i) => `<div class="emo-ev">${esc(x)} <button class="btn small" data-re="${i}">Quitar</button></div>`).join('') || '<div class="help">Ninguna (además de las del sistema).</div>';
    const mv = (info.moved || []).map(m => `<div class="emo-ev"><b>${esc(m.class)}</b> · de (${m.orig.join(', ')}) a (${(m.last || []).join(', ')}) · hace ${fmtAgo(m.ago_s)}</div>`).join('') || '<div class="help">Ninguna ventana desplazada.</div>';
    wl.innerHTML = `<details class="emo-log" open><summary class="lbl">Ventanas a la vista</summary>${rows}</details>
      <details class="emo-log" open><summary class="lbl">Permisos para empujar</summary>${al}</details>
      <details class="emo-log"><summary class="lbl">Aplicaciones excluidas</summary>${exl}<div class="row"><input class="inp" id="pr-exadd" placeholder="clase de la aplicación (p. ej. org.kde.dolphin)"><button class="btn small" id="pr-exbtn">Excluir</button></div></details>
      <details class="emo-log" open><summary class="lbl">Ventanas desplazadas</summary>${mv}<div class="row"><button class="btn" id="pr-restore" ${(info.moved || []).length ? '' : 'disabled'}>Restaurar posición de ventanas desplazadas</button></div></details>`;
    const open = info.open || [];
    wl.querySelectorAll('[data-ex]').forEach(b => b.onclick = () => { const c = open[+b.dataset.ex].class; setCfg({ window_exclude: isEx(c) ? excl.filter(x => x.toLowerCase() !== c.toLowerCase()) : [...excl, c] }); });
    wl.querySelectorAll('[data-aa]').forEach(b => b.onclick = () => setCfg({ push_allow: [...allow, { app: open[+b.dataset.aa].class }] }));
    // «Solo esta ventana»: permiso temporal ligado a la identidad de ESA ventana (nunca a su título)
    wl.querySelectorAll('[data-aw]').forEach(b => b.onclick = () => act('mischief.allow_window', { window: open[+b.dataset.aw].id }, 'Permitida solo esta ventana, mientras esté abierta'));
    wl.querySelectorAll('[data-rw]').forEach(b => b.onclick = () => act('mischief.revoke_window', { window: b.dataset.rw }, 'Permiso de la ventana quitado'));
    wl.querySelectorAll('[data-rp]').forEach(b => b.onclick = () => setCfg({ push_allow_pending: pend.filter((_, i) => i !== +b.dataset.rp) }));
    wl.querySelectorAll('[data-ra]').forEach(b => b.onclick = () => setCfg({ push_allow: allow.filter((_, i) => i !== +b.dataset.ra) }));
    wl.querySelectorAll('[data-re]').forEach(b => b.onclick = () => setCfg({ window_exclude: excl.filter((_, i) => i !== +b.dataset.re) }));
    wl.querySelector('#pr-exbtn').onclick = () => { const v = wl.querySelector('#pr-exadd').value.trim(); if (v) setCfg({ window_exclude: [...excl, v] }); };
    wl.querySelector('#pr-restore').onclick = async () => {
      try {
        const x = await call('mischief.restore_windows');
        const r = x.results || [], by = st => r.filter(y => y.status === st);
        const parts = [`${by('completa').length} restaurada(s)`];
        if (by('parcial').length) parts.push(`${by('parcial').length} parcial(es): ${by('parcial').map(y => y.reason).join('; ')}`);
        if (by('fallida').length) parts.push(`${by('fallida').length} sin restaurar (se puede reintentar): ${by('fallida').map(y => y.reason).join('; ')}`);
        if (by('descartada').length) parts.push(`${by('descartada').length} descartada(s): ${by('descartada').map(y => y.reason).join('; ')}`);
        toast(parts.join(' · '), 6000);
      } catch (e) { toast(e.message, 3500); }
      drawWins();
    };
  };
  await drawWins();
  // prueba manual (visible arriba): cada travesura implementada, sin requisitos de ánimo ni travesura previa; cancelable
  const tc = el('div', 'temp prank-test'); p.insertBefore(tc, box);
  const TESTS = r.catalog.filter(b => b.implemented);
  const TIP = { celebrar: 'Su risita traviesa en el sitio (unos 4 s).',
    perseguir_puntero: 'Deja el puntero lejos de Rory (a más de un metro, a la altura de su cuerpo o del suelo): lo perseguirá caminando o corriendo y se rendirá si no lo alcanza.',
    atrapar_puntero: 'Deja el puntero quieto junto a su cabeza o sus hombros: estira la mano y hace como que lo atrapa. Muévelo para que se escape.',
    golpear_puntero: 'Deja el puntero cerca de ella: le da un manotazo. Prueba las variantes juguetona, impaciente e irritada.',
    asomarse_ventana: 'Necesita una ventana con escritorio libre junto a un lateral o encima de ella: se esconde detrás y se asoma. No cambia nada de la ventana.',
    sentarse_ventana: 'Se sube al borde superior de una ventana (mejor la activa), se sienta y baja sola. Si mueves la ventana, va con ella.',
    empujar_ventana: 'Solo ventanas flotantes autorizadas abajo (nunca la activa): la empuja un poco y la suelta. Puedes devolverla con «Restaurar».' };
  tc.innerHTML = `<div class="temp-head"><span class="lbl">Prueba manual</span><span class="badge def">sin límites ni ánimo previo</span></div>
    <div class="help">Elige una travesura y pulsa «Probar». Las del puntero esperan <b>3 s</b> para que lleves el puntero donde quieras. Respetan las mismas protecciones y no cuentan en los límites. Necesitan el avatar encendido y visible.</div>
    <div class="row"><select class="inp" id="pr-which">${TESTS.map(b => `<option value="${esc(b.name)}">${esc(b.label)}</option>`).join('')}</select>
      <select class="inp" id="pr-mood"><option value="">Ánimo actual</option>${['juguetona', 'impaciente', 'irritada', 'alegre', 'aburrida'].map(k => `<option value="${k}">${esc(PRANK_STATES[k] || k)}</option>`).join('')}</select></div>
    <div class="help" id="pr-tip"></div>
    <div class="row"><button class="btn primary" id="pr-test">Probar</button><button class="btn" id="pr-stop" disabled>Cancelar travesura actual</button></div>
    <div class="help" id="pr-status">Lista para probar.</div>`;
  const tBtn = tc.querySelector('#pr-test'), sBtn = tc.querySelector('#pr-stop'), stat = tc.querySelector('#pr-status');
  const which = tc.querySelector('#pr-which'), mood = tc.querySelector('#pr-mood'), tip = tc.querySelector('#pr-tip');
  const showTip = () => { tip.textContent = TIP[which.value] || ''; mood.hidden = which.value === 'celebrar'; };
  which.onchange = showTip; showTip();
  const RES = { hecha: 'terminada', 'sin éxito': 'sin éxito', cancelada: 'cancelada', rechazada: 'rechazada por el avatar', error: 'detenida por error', caducada: 'caducada', interrumpida: 'interrumpida' };
  let poll = null, countdown = null;
  const watch = async () => {
    if (!document.body.contains(tc)) { clearInterval(poll); clearInterval(countdown); return; }
    if (countdown) return;
    let st; try { st = await call('mischief.state'); } catch (e) { stat.textContent = e.message; return; }
    const cur = st.current, h = st.history[0];
    sBtn.disabled = !cur; tBtn.disabled = !!cur;
    stat.innerHTML = cur ? `<b>En curso:</b> ${esc(cur.label)}${cur.test ? ' (prueba)' : ''} · ${fmtAgo(st.now - cur.t)}`
      : h ? `Última: <b>${esc(h.label)}</b> · ${esc(RES[h.result] || h.result)}${h.detail ? ' · ' + esc(h.detail) : ''} · hace ${fmtAgo(st.now - h.t)}` : 'Lista para probar.';
    if (!cur && poll) { clearInterval(poll); poll = null; }
  };
  const follow = () => { clearInterval(poll); poll = setInterval(watch, 400); watch(); };
  const launch = async name => {
    try {
      const x = await call('mischief.try', { only: name, ...(mood.value && name !== 'celebrar' ? { mood: mood.value } : {}) });
      if (x.decision && x.decision.chosen) { toast('Enviada al avatar'); follow(); }
      else {
        const why = x.decision ? x.decision.reason.replace(/^no actúa: /, '') : 'sin decisión';
        stat.innerHTML = `<span class="blk">No se ejecutó: ${esc(why)}</span>`; toast('No se ejecutó: ' + why, 4000);
        tBtn.disabled = false; sBtn.disabled = true;
      }
    } catch (e) { toast(e.message, 3500); tBtn.disabled = false; sBtn.disabled = true; }
  };
  tBtn.onclick = () => {
    const name = which.value;
    tBtn.disabled = true;
    if (!name.endsWith('_puntero')) return launch(name);
    let n = 3; sBtn.disabled = false;
    stat.innerHTML = `<b>Lleva el puntero a su sitio…</b> ${n}`;
    countdown = setInterval(() => {
      if (--n > 0) { stat.innerHTML = `<b>Lleva el puntero a su sitio…</b> ${n}`; return; }
      clearInterval(countdown); countdown = null; launch(name);
    }, 1000);
  };
  sBtn.onclick = async () => {
    if (countdown) { clearInterval(countdown); countdown = null; stat.textContent = 'Prueba cancelada antes de empezar.'; tBtn.disabled = false; sBtn.disabled = true; return; }
    sBtn.disabled = true;
    try { const x = await call('mischief.cancel'); toast(x.cancelled ? 'Travesura cancelada' : 'No había ninguna en curso'); } catch (e) { toast(e.message, 3500); }
    watch();
  };
  watch();
  // comportamientos: interruptor individual, estado y ficha técnica
  p.appendChild(el('div', 'lbl temp-sep', 'Comportamientos'));
  const list = el('div', 'temp'); p.appendChild(list);
  let cat = '';
  for (const b of r.catalog) {
    if (b.category !== cat) { cat = b.category; list.appendChild(el('div', 'lbl', esc(r.categories[cat] || cat))); }
    const row = el('div', 'temp-row prank' + (b.implemented ? '' : ' off'));
    const st = !b.implemented ? `<span class="badge prov">no implementado · fase ${esc(b.phase)}</span>`
      : b.available ? '<span class="badge def">disponible</span>' : '<span class="badge mod">en espera</span>';
    const top = el('div', 'temp-top'); top.innerHTML = `<span class="n">${esc(b.label)}</span>${st}`;
    row.appendChild(top);
    row.appendChild(sw(b.enabled ? 'Permitida' : 'Desactivada', b.enabled, x => push({ behaviors: { [b.name]: x } }).then(() => renderPersona())));
    if (b.implemented && !b.follow_up) {                    // 6.3-B: frecuencia propia
      const f = r.config.frequencies?.[b.name] ?? 50;
      const fr = el('div', 'temp-top'); fr.innerHTML = `<span class="n">Frecuencia propia</span><span class="v">${f}${f === 0 ? ' · nunca' : ''}</span>`;
      const rg = el('input'); rg.type = 'range'; rg.min = 0; rg.max = 100; rg.value = f;
      const pc = () => rg.style.setProperty('--p', rg.value + '%'); pc();
      rg.oninput = () => { pc(); fr.querySelector('.v').textContent = rg.value + (+rg.value === 0 ? ' · nunca' : ''); };
      rg.onchange = () => push({ frequencies: { [b.name]: +rg.value } });
      row.appendChild(fr); row.appendChild(rg);
    }
    const emos = Object.entries(b.emotions).sort((a, c) => c[1] - a[1]).map(([k, w]) => `${esc(PRANK_STATES[k] || k)} ${Math.round(w * 100)}`).join(' · ');
    row.appendChild(el('div', 'help', esc(b.help) + (b.blocked && b.blocked.length && b.implemented ? ` · <span class="blk">ahora no: ${esc(b.blocked[0])}</span>` : '')));
    const det = el('details', 'emo-log');
    det.innerHTML = `<summary class="lbl">Ficha técnica</summary>
      <div class="emo-ev"><b>Emociones compatibles:</b> ${emos}</div>
      <div class="emo-ev"><b>Requisitos:</b> ${b.requires.map(esc).join('; ')}${b.permissions.length ? ' · <b>permisos del avatar:</b> ' + b.permissions.map(esc).join(', ') : ''}</div>
      <div class="emo-ev"><b>Duración:</b> ${b.duration[0]}–${b.duration[1]} s · <b>intensidad:</b> ${esc(b.intensity_label)} · <b>prioridad:</b> ${Math.round(b.priority * 100)} · <b>recuperación:</b> ${fmtAgo(b.cooldown_s)}${b.reversible ? ' · <b>reversible</b>' : ''}${b.follow_up ? ' · continuación (no cuenta en los límites)' : ''}</div>
      <div class="emo-ev"><b>Animaciones (Rory Animation Studio):</b> ${b.animations.map(esc).join(', ')}</div>
      <div class="emo-ev"><b>Cancelación:</b> ${esc(b.cancel)}<br><b>Recuperación:</b> ${esc(b.recovery)}</div>
      ${b.blocked && b.blocked.length ? `<div class="emo-ev"><b>Bloqueos ahora:</b> <span class="blk">${b.blocked.map(esc).join('; ')}</span></div>` : ''}`;
    row.appendChild(det);
    list.appendChild(row);
  }
  const rs = el('div', 'row'); rs.style.marginTop = '8px';
  rs.appendChild(confirmBtn('Restaurar valores predeterminados', '¿Seguro? Pulsa otra vez', async () => { await call('mischief.reset'); toast('Travesuras restauradas'); renderPersona(); }));
  p.appendChild(rs);
  // diagnóstico en vivo: travesura actual, motivo de selección o bloqueo, historial técnico
  const diag = el('div', 'emo'); p.appendChild(diag);
  const draw = async () => {
    if (!document.body.contains(diag)) return false;
    let st; try { st = await call('mischief.state'); } catch (e) { diag.innerHTML = `<div class="help">${esc(e.message)}</div>`; return true; }
    const pv = st.preview;
    const cur = st.current ? `<div class="emo-banner sim">EN CURSO · ${esc(st.current.label)}${st.current.test ? ' (prueba)' : ''} · hace ${fmtAgo(st.now - st.current.t)} <button class="btn small" id="pr-cancel">Cancelar travesura actual</button></div>` : '';
    const hist = st.history.slice(0, 15).map(h => `<div class="emo-ev"><span class="ago">hace ${fmtAgo(st.now - h.t)}</span><b>${esc(h.label)}</b> · ${esc(PRANK_RESULT[h.result] || h.result)}${h.source !== 'real' ? ' <span class="tag sim">' + esc(h.source) + '</span>' : ''}<div class="cause">${esc(h.detail || '')}${h.secs != null ? ' · ' + h.secs + ' s' : ''}</div></div>`).join('') || '<div class="help">Todavía no ha hecho ninguna travesura.</div>';
    const dec = st.decisions.slice(0, 8).map(d => `<div class="emo-ev"><span class="ago">hace ${fmtAgo(st.now - d.t)}</span>${esc(d.reason)}</div>`).join('') || '<div class="help">Aún no ha evaluado (lo hace cada 30 s).</div>';
    const rows = pv.considered.slice(0, 6).map(x => `<div class="emo-ev ${x.blocked.length ? '' : 'state'}"><b>${esc(x.label)}</b> · ganas ${Math.round(x.score * 100)} · prioridad ${Math.round(x.priority * 100)}<div class="cause">${esc(x.why)}${x.blocked.length ? ' · <span class="blk">' + esc(x.blocked[0]) + '</span>' : ''}</div></div>`).join('');
    const cds = Object.entries(st.cooldowns).map(([k, s2]) => `${esc(k.replace(/_/g, ' '))} (${fmtAgo(s2)})`).join(', ') || 'ninguna';
    diag.innerHTML = `<div class="lbl temp-sep">Diagnóstico</div>${cur}
      ${st.recovered ? `<div class="emo-banner paused">${esc(st.recovered)}</div>` : ''}
      <div class="help">Ahora mismo: <b>${esc(pv.reason)}</b> (umbral ${Math.round(pv.threshold * 100)}; estado ${esc(PRANK_STATES[pv.state] || pv.state)})</div>
      <div class="help">Travesuras: ${st.last_hour} en la última hora · ${st.today} hoy · en recuperación: ${cds}</div>
      <details class="emo-log" open><summary class="lbl">Historial técnico</summary>${hist}</details>
      <details class="emo-log"><summary class="lbl">Qué está considerando</summary>${rows}</details>
      <details class="emo-log"><summary class="lbl">Últimas decisiones (motivo de selección o bloqueo)</summary>${dec}</details>`;
    const cb = diag.querySelector('#pr-cancel');
    if (cb) cb.onclick = async () => { cb.disabled = true; await call('mischief.cancel').catch(e => toast(e.message)); toast('Travesura cancelada'); draw(); };
    return true;
  };
  await draw();
  clearInterval(EMO.timer);
  EMO.timer = setInterval(async () => { if (!(await draw())) { clearInterval(EMO.timer); EMO.timer = null; } }, 3000);
  // simulador aislado
  const sim = el('details', 'emo-sim'); sim.innerHTML = '<summary class="lbl">Simulador aislado</summary>';
  sim.appendChild(el('div', 'help', 'Reloj simulado sobre copias: no mueve el avatar, no cambia su estado ni sus límites y no llama a la IA. Usa tus ajustes actuales.'));
  let assume = false;
  sim.appendChild(sw('Suponer implementadas las fases 6.3-C y D (solo simulación)', false, v => { assume = v; }));
  const btns = el('div', 'emo-evs'), out = el('div', '');
  for (const [k, l] of [['todos', 'Los nueve estados'], ...Object.entries(PRANK_STATES)]) {
    const b = el('button', 'btn small', esc(l));
    b.onclick = async () => {
      out.innerHTML = '<div class="help">Simulando 4 horas…</div>';
      try {
        const s2 = await call('mischief.simulate', { state: k, hours: 4, assume_all: assume });
        out.innerHTML = `<div class="emo-banner sim">SIMULACIÓN · 4 h por estado${s2.assume_all ? ' · suponiendo todo implementado' : ''}</div>` +
          s2.results.map(x => `<div class="emo-ev state"><b>${esc(PRANK_STATES[x.state])}</b> · ${x.pranks} travesuras en ${x.evaluations} evaluaciones
            <div class="cause">${Object.entries(x.counts).map(([n2, c2]) => esc(n2.replace(/_/g, ' ')) + ' ×' + c2).join(' · ') || 'ninguna'}${x.quiet[0] ? ' · más frecuente sin actuar: ' + esc(x.quiet[0].reason) : ''}</div></div>`).join('');
      } catch (e) { out.innerHTML = `<div class="help">${esc(e.message)}</div>`; }
    };
    btns.appendChild(b);
  }
  sim.appendChild(btns); sim.appendChild(out); p.appendChild(sim);
}

async function renderEmotion(p) {
  p.appendChild(sw('Mostrar el indicador emocional bajo el nombre de Rory', S.settings.chat.emotion_indicator !== false,
    v => setSetting({ chat: { emotion_indicator: v } })));
  const box = el('div', 'emo'); p.appendChild(box); EMO.box = box;
  clearInterval(EMO.timer);
  EMO.timer = setInterval(() => {
    if (!document.body.contains(box) || !$('#p-persona').classList.contains('on') || !document.querySelector('.drawer.on')) { clearInterval(EMO.timer); EMO.timer = null; return; }
    drawEmotion();
  }, 2000);
  await drawEmotion();
}
async function drawEmotion() {
  const box = EMO.box; if (!box) return;
  let r; try { r = await call('emotion.state', { log: 30 }); } catch (e) { box.innerHTML = `<div class="help">${esc(e.message)}</div>`; return; }
  if (!r.sim && EMO.view === 'sim') EMO.view = 'real';
  const st = EMO.view === 'sim' ? r.sim : r.real, sim = EMO.view === 'sim';
  const open = new Set([...box.querySelectorAll('details[open]')].map(d => d.dataset.k));
  box.innerHTML = '';
  if (r.sim) {
    const tabs = el('div', 'pill-tabs');
    for (const [v, l] of [['real', 'Estado real'], ['sim', 'Simulación']]) {
      const b = el('button', 'pill' + (EMO.view === v ? ' on' : ''), l); b.onclick = () => { EMO.view = v; drawEmotion(); }; tabs.appendChild(b);
    }
    box.appendChild(tabs);
  }
  if (sim) box.appendChild(el('div', 'emo-banner sim', 'SIMULACIÓN · nada de lo que pase aquí afecta al estado real de Rory'));
  else if (st.paused) box.appendChild(el('div', 'emo-banner paused', 'EN PAUSA · el sistema emocional no evoluciona ni reacciona'));
  // estado predominante e intensidad
  const head = el('div', 'emo-head');
  head.innerHTML = `<div class="emo-state">${esc(st.state_labels[st.predominant])}</div>
    <div class="emo-int"><span>Intensidad ${Math.round(st.intensity)}</span><i style="width:${st.intensity}%"></i></div>
    <div class="emo-co">${st.states.map(x => `<span class="chip-s${x.state === st.predominant ? ' on' : ''}">${esc(x.label)} ${Math.round(x.score)}</span>`).join('')}</div>
    <div class="help">Ahora: ${esc(PHASES[st.phase] || st.phase)} · último contacto hace ${fmtAgo(st.idle_s)}${st.flags.dnd ? ' · <b>no molestar</b>' : ''}</div>
    ${st.grudge ? `<div class="emo-grudge">Resentimiento ${Math.round(st.grudge.level)} · ${esc(st.grudge.cause)} (hace ${fmtAgo(st.grudge.since_s)})${st.grudge.apologized ? ' · hubo disculpa' : st.grudge.returned ? ' · ya volviste: se le va pasando' : ''}</div>` : ''}`;
  box.appendChild(head);
  // variables
  const vars = el('div', 'emo-vars');
  for (const k of Object.keys(st.values)) {
    const v = st.values[k], eq = st.equilibrium[k], pend = st.pending[k];
    const row = el('div', 'emo-var');
    row.title = `Equilibrio ${eq} (rasgo ${st.baseline[k]}, ánimo ${st.mood[k] >= 0 ? '+' : ''}${st.mood[k]})${pend ? ` · llegando ${pend > 0 ? '+' : ''}${pend}` : ''}`;
    row.innerHTML = `<span class="n">${esc(st.labels[k])}</span><span class="bar"><i style="width:${v}%"></i><b style="left:${eq}%"></b></span><span class="v">${Math.round(v)}${pend ? (pend > 0 ? ' ↑' : ' ↓') : ''}</span>`;
    vars.appendChild(row);
  }
  box.appendChild(vars);
  box.appendChild(el('div', 'help', 'La barra es el valor; la marca, su equilibrio (rasgo + ánimo), al que vuelve poco a poco.'));
  // controles
  const ctr = el('div', 'row emo-ctl');
  if (!sim) {
    const pause = el('button', 'btn', st.paused ? 'Reanudar' : 'Pausar');
    pause.title = 'Congela el sistema emocional: ni evoluciona ni reacciona'; pause.onclick = async () => { await call('emotion.pause', { paused: !st.paused }); drawEmotion(); };
    const reset = el('button', 'btn danger', 'Restablecer');
    reset.title = 'Vuelve todas las variables al equilibrio de sus rasgos';
    reset.onclick = async () => {
      if (!reset.dataset.c) { reset.dataset.c = 1; reset.textContent = '¿Seguro? Pulsa otra vez'; setTimeout(() => { delete reset.dataset.c; reset.textContent = 'Restablecer'; }, 3000); return; }
      await call('emotion.reset'); toast('Valores restablecidos'); drawEmotion();
    };
    ctr.appendChild(pause); ctr.appendChild(reset);
    box.appendChild(ctr);
    box.appendChild(sw('No molestar (Rory no buscará tu atención ni se impacientará)', st.flags.dnd, async v => { await call('emotion.dnd', { enabled: v }); toast(v ? 'No molestar activado' : 'No molestar desactivado'); drawEmotion(); }));
  }
  // simulación
  const sd = el('details', 'emo-sim'); sd.dataset.k = 'sim'; if (open.has('sim') || sim) sd.open = true;
  sd.innerHTML = '<summary class="lbl">Simular acontecimientos (pruebas)</summary>';
  if (!r.sim) {
    sd.appendChild(el('div', 'help', 'La simulación trabaja sobre una copia con su propio reloj: puedes probar acontecimientos y adelantar el tiempo sin tocar a Rory.'));
    const row = el('div', 'row');
    const a = el('button', 'btn primary', 'Simular desde el estado actual'); a.onclick = async () => { await call('emotion.sim', { op: 'start' }); EMO.view = 'sim'; drawEmotion(); };
    const b = el('button', 'btn', 'Desde el equilibrio'); b.onclick = async () => { await call('emotion.sim', { op: 'start', fresh: true }); EMO.view = 'sim'; drawEmotion(); };
    row.appendChild(a); row.appendChild(b); sd.appendChild(row);
  } else {
    const evs = el('div', 'emo-evs');
    for (const [k, l] of Object.entries(r.events)) {
      const b = el('button', 'btn small', esc(l)); b.onclick = async () => { await call('emotion.sim', { op: 'event', name: k }); EMO.view = 'sim'; drawEmotion(); }; evs.appendChild(b);
    }
    sd.appendChild(evs);
    const adv = el('div', 'row');
    adv.appendChild(el('span', 'help', 'Adelantar:'));
    for (const [s2, l] of [[60, '+1 min'], [600, '+10 min'], [3600, '+1 h'], [8 * 3600, '+8 h'], [86400, '+1 día']]) {
      const b = el('button', 'btn small', l); b.onclick = async () => { await call('emotion.sim', { op: 'advance', seconds: s2 }); EMO.view = 'sim'; drawEmotion(); }; adv.appendChild(b);
    }
    sd.appendChild(adv);
    const stop = el('button', 'btn danger', 'Terminar simulación'); stop.onclick = async () => { await call('emotion.sim', { op: 'stop' }); EMO.view = 'real'; drawEmotion(); };
    sd.appendChild(stop);
  }
  box.appendChild(sd);
  // acontecimientos y causas
  const ld = el('details', 'emo-log'); ld.dataset.k = 'log'; ld.open = open.size ? open.has('log') : true;
  ld.innerHTML = `<summary class="lbl">Acontecimientos y cambios recientes${sim ? ' (simulación)' : ''}</summary>`;
  const t0 = st.now;
  for (const e of st.log) {
    const d = Object.entries(e.deltas || {}).filter(([, x]) => Math.abs(x) >= 0.5).map(([k, x]) => `${st.labels[k]} ${x > 0 ? '+' : ''}${Math.round(x)}`).join(', ');
    const what = e.kind === 'state' ? `${e.change === 'sale' ? 'Deja de estar' : e.change === 'predomina' ? 'Predomina' : 'Pasa a estar'} <b>${esc(e.label)}</b>` : `<b>${esc(e.label)}</b>`;
    const tag = e.source === 'simulado' ? '<span class="tag sim">simulado</span>' : '<span class="tag real">real</span>';
    const li = el('div', `emo-ev ${e.kind}`);
    li.innerHTML = `<span class="ago">hace ${fmtAgo(t0 - e.t)}</span>${tag} ${what}${e.paused ? ' <i>(en pausa, sin efecto)</i>' : ''}<div class="cause">Causa: ${esc(e.cause || '—')}${d ? ` · ${esc(d)}` : ''}${e.factor && e.factor < 1 ? ` · efecto ×${e.factor} por repetición` : ''}</div>`;
    ld.appendChild(li);
  }
  if (!st.log.length) ld.appendChild(el('div', 'help', 'Aún no hay acontecimientos.'));
  box.appendChild(ld);
}

// ── memoria ────────────────────────────────────────────────────────────────
const KIND_LABEL = { recuerdo: 'Recuerdo', preferencia: 'Preferencia', proyecto: 'Proyecto' };
async function renderMemory() {
  const p = $('#p-memory');
  const r = await call('memory.list', { kind: S.mem.kind || undefined, q: S.mem.q || undefined });
  p.innerHTML = '';
  p.appendChild(sw('Memoria persistente activada', r.enabled, v => setSetting({ memory: { enabled: v } }, v ? 'Memoria activada' : 'Memoria desactivada').then(renderMemory)));
  if (S.cur) p.appendChild(sw('Usar memoria en esta conversación', S.curConv?.use_memory !== false, async v => { S.curConv = await call('conv.memory', { conv: S.cur, enabled: v }); toast(v ? 'Memoria activa en esta conversación' : 'Esta conversación no usa memoria'); }));
  p.appendChild(field('Cuando Rory detecta algo que recordar', seg([['off', 'No guardar'], ['confirm', 'Preguntar'], ['auto', 'Guardar']], r.capture,
    v => setSetting({ memory: { capture: v } }, 'Guardado'))));
  const pills = el('div', 'pill-tabs');
  for (const [k, l] of [['', 'Todo'], ['recuerdo', 'Recuerdos'], ['preferencia', 'Preferencias'], ['proyecto', 'Proyectos']]) {
    const b = el('button', 'pill' + (S.mem.kind === k ? ' on' : ''), l); b.onclick = () => { S.mem.kind = k; renderMemory(); }; pills.appendChild(b);
  }
  p.appendChild(pills);
  const sr = el('div', 'search'); sr.style.margin = '0 0 10px'; sr.innerHTML = icon('i-search');
  const si = el('input'); si.placeholder = 'Buscar en la memoria…'; si.value = S.mem.q;
  let t = 0; si.oninput = () => { clearTimeout(t); t = setTimeout(() => { S.mem.q = si.value.trim(); renderMemory().then(() => { const n = document.querySelector('#p-memory .search input'); n.focus(); n.setSelectionRange(n.value.length, n.value.length); }); }, 300); };
  sr.appendChild(si); p.appendChild(sr);
  if (!r.items.length) p.appendChild(el('div', 'help', 'No hay nada guardado aquí todavía.'));
  for (const m of r.items) {
    const it = el('div', 'mem-item' + (m.enabled ? '' : ' off'));
    it.innerHTML = `<div class="top"><span class="k">${KIND_LABEL[m.kind]}${m.source === 'rory' ? ' · propuesto por Rory' : ''}</span>
      <button class="icon-btn ${m.pinned ? 'on' : ''}" data-a="pin" title="Fijar (siempre en el contexto)">${icon('i-pin')}</button>
      <button class="icon-btn ${m.enabled ? 'on' : ''}" data-a="toggle" title="${m.enabled ? 'Desactivar' : 'Activar'}">${icon('i-eye')}</button>
      <button class="icon-btn" data-a="edit" title="Editar">${icon('i-edit')}</button>
      <button class="icon-btn" data-a="del" title="Eliminar">${icon('i-trash')}</button></div><div class="c">${esc(m.content)}</div>`;
    it.onclick = async e => {
      const a = e.target.closest('[data-a]')?.dataset.a; if (!a) return;
      if (a === 'pin') await call('memory.update', { mid: m.id, pinned: !m.pinned });
      if (a === 'toggle') await call('memory.update', { mid: m.id, enabled: !m.enabled });
      if (a === 'del') { if (!it.dataset.c) { it.dataset.c = 1; toast('Pulsa otra vez para eliminar'); setTimeout(() => delete it.dataset.c, 2500); return; } await call('memory.delete', { mid: m.id }); }
      if (a === 'edit') {
        const c = it.querySelector('.c'); c.contentEditable = 'true'; c.focus();
        const done = async () => { c.contentEditable = 'false'; if (c.textContent.trim() && c.textContent.trim() !== m.content) { try { await call('memory.update', { mid: m.id, content: c.textContent.trim() }); toast('Recuerdo actualizado'); } catch (err) { toast(err.message); } } renderMemory(); };
        c.onblur = done; c.onkeydown = ev => { if (ev.key === 'Enter') { ev.preventDefault(); c.blur(); } if (ev.key === 'Escape') { ev.stopPropagation(); c.textContent = m.content; c.blur(); } };
        return;
      }
      renderMemory();
    };
    p.appendChild(it);
  }
  const add = el('div', 'card'); add.style.marginTop = '14px'; add.innerHTML = '<h3>AÑADIR</h3>';
  let kind = 'recuerdo';
  add.appendChild(seg([['recuerdo', 'Recuerdo'], ['preferencia', 'Preferencia'], ['proyecto', 'Proyecto']], kind, v => kind = v));
  const ta = el('textarea', 'inp'); ta.placeholder = 'p. ej. «Prefiere respuestas breves por la mañana»'; ta.style.marginTop = '8px';
  const b = el('button', 'btn primary', 'Guardar en la memoria'); b.style.marginTop = '8px';
  b.onclick = async () => { try { await call('memory.add', { kind, content: ta.value }); toast('Guardado'); renderMemory(); } catch (e) { toast(e.message); } };
  add.appendChild(ta); add.appendChild(b); p.appendChild(add);
  p.appendChild(el('div', 'help', 'Rory solo envía al modelo los recuerdos relevantes para cada mensaje (y los fijados), nunca toda la memoria ni todo el historial.'));
}

// ── ventana ────────────────────────────────────────────────────────────────
async function renderWindow() {
  const p = $('#p-window'); p.innerHTML = '';
  const st = await call('settings.get'); applySettings(st.settings);
  const c = S.settings.chat, av = S.settings.avatar;
  const status = await call('status').catch(() => ({}));
  p.appendChild(field('Ancho', range(320, 900, 10, c.width, v => `${v} px`, v => setSetting({ chat: { width: v } }))));
  p.appendChild(field('Alto', range(360, 1040, 10, c.height, v => `${v} px`, v => setSetting({ chat: { height: v } }))));
  p.appendChild(field('Opacidad del fondo', range(0.55, 1, 0.01, c.opacity, v => `${Math.round(v * 100)} %`, v => setSetting({ chat: { opacity: v } }))));
  // posición: anclada bajo la barra superior o libre; se guarda entre reinicios
  p.appendChild(field('Anclaje', seg([['top-center', 'Bajo la barra'], ['top-left', 'Barra · izq.'], ['top-right', 'Barra · der.'], ['free', 'Libre']],
    c.anchor, async v => { await setSetting({ chat: { anchor: v } }); renderWindow(); }),
    c.anchor === 'free' ? 'Libre: donde la dejes al arrastrarla.' : 'Siempre debajo de la barra superior; arrastrarla solo ajusta los desplazamientos.'));
  if (c.anchor === 'free') {
    const pos = el('div', 'row');
    for (const [k, l] of [['avatar', 'Junto a Rory'], ['bottom-right', 'Abajo der.'], ['bottom-left', 'Abajo izq.'], ['center', 'Centro']]) {
      const b = el('button', 'btn', l); b.onclick = () => post({ t: 'win', op: 'place', where: k }); pos.appendChild(b);
    }
    p.appendChild(field('Posición', pos));
    p.appendChild(field('Posición horizontal', range(0, 1800, 2, c.x ?? 0, v => `${v} px`, v => setSetting({ chat: { x: v } }))));
    p.appendChild(field('Posición vertical', range(0, 1000, 2, c.y ?? 0, v => `${v} px`, v => setSetting({ chat: { y: v } }))));
  } else {
    p.appendChild(field('Posición horizontal', range(-800, 800, 2, c.offset_x, v => `${v > 0 ? '+' : ''}${v} px`, v => setSetting({ chat: { offset_x: v } })),
      'Desplazamiento respecto al anclaje (0 = centrado o pegado al borde).'));
    p.appendChild(field('Separación de la barra', range(-40, 600, 2, c.offset_y, v => `${v} px`, v => setSetting({ chat: { offset_y: v } }))));
    p.appendChild(field('Borde inferior de la barra', range(0, 200, 1, c.bar_height, v => `${v} px`, v => setSetting({ chat: { bar_height: v } })),
      'Altura desde arriba a la que termina tu barra superior.'));
  }
  p.appendChild(sw('Bloquear posición y tamaño (no se mueve al arrastrar)', c.locked, v => setSetting({ chat: { locked: v } }, v ? 'Posición bloqueada' : 'Posición desbloqueada')));
  const rst = el('button', 'btn', 'Restaurar posición predeterminada');
  rst.onclick = async () => { await setSetting({ chat: { anchor: 'top-center', offset_x: 0, offset_y: 8, bar_height: 52, width: 440, height: 660, locked: false } }, 'Posición restaurada'); renderWindow(); };
  p.appendChild(field('', rst));
  p.appendChild(field('Capa', seg([['top', 'Sobre las ventanas'], ['overlay', 'Por encima de todo']], c.layer, v => setSetting({ chat: { layer: v } }))));
  const key = el('button', 'btn keycap', esc(c.shortcut || 'sin atajo'));
  const sc = status.shortcut || {};
  key.onclick = () => {
    key.classList.add('listening'); key.textContent = 'Pulsa la combinación… (Esc cancela, Supr quita el atajo)';
    const onkey = async e => {
      e.preventDefault(); e.stopPropagation();
      if (['Shift', 'Control', 'Alt', 'Meta', 'Super', 'OS'].includes(e.key)) return;
      window.removeEventListener('keydown', onkey, true); key.classList.remove('listening');
      if (e.key === 'Escape') { key.textContent = c.shortcut || 'sin atajo'; return; }
      if (e.key === 'Delete') { await setSetting({ chat: { shortcut: '' } }, 'Atajo eliminado'); return renderWindow(); }
      const mods = [e.metaKey && 'SUPER', e.ctrlKey && 'CTRL', e.altKey && 'ALT', e.shiftKey && 'SHIFT'].filter(Boolean);
      if (!mods.length) { toast('Usa al menos un modificador (Super, Ctrl, Alt)'); key.textContent = c.shortcut; return; }
      let k = e.code.startsWith('Key') ? e.code.slice(3) : e.code.startsWith('Digit') ? e.code.slice(5) : e.key.length === 1 ? e.key.toUpperCase() : e.key;
      const combo = [...mods, k].join(' + ');
      await setSetting({ chat: { shortcut: combo } });
      const s2 = await call('status'); if (s2.shortcut.error) toast(s2.shortcut.error, 4000); else toast('Atajo: ' + combo);
      renderWindow();
    };
    window.addEventListener('keydown', onkey, true);
  };
  p.appendChild(field('Atajo para abrir y cerrar el chat', key, sc.error ? `<span style="color:#d9a0a8">${esc(sc.error)}</span>` :
    'Se registra en Hyprland mientras Rory está en marcha, sin modificar tu configuración.'));
  p.appendChild(sw('Abrir el chat con clic derecho sobre Rory', c.open_on_avatar === 'rightClick', v => setSetting({ chat: { open_on_avatar: v ? 'rightClick' : 'off' } })));
  p.appendChild(field('Liberar la ventana tras cerrarla', select([[15, '15 segundos'], [60, '1 minuto'], [300, '5 minutos'], [0, 'nunca (abre al instante)']], c.close_after_s,
    v => setSetting({ chat: { close_after_s: +v } }, 'Guardado')), 'Al cerrarse del todo, el proceso del chat termina y libera su memoria.'));
  const ac = el('div', 'card'); ac.innerHTML = `<h3>AVATAR</h3><div class="help" style="margin:0 0 8px">${status.avatar?.connected ? (status.avatar.visible ? 'Rory está en el escritorio.' : 'Rory está oculta.') : 'El avatar no está en marcha (el chat funciona igual).'}</div>`;
  ac.appendChild(sw('Rory reacciona a la conversación', av.enabled, v => setSetting({ avatar: { enabled: v } })));
  ac.appendChild(sw('Expresiones y gestos emocionales', av.expressive, v => setSetting({ avatar: { expressive: v } })));
  ac.appendChild(sw('Al despedirse, Rory se oculta', av.goodbye_hides, v => setSetting({ avatar: { goodbye_hides: v } })));
  if (status.avatar?.connected) {
    const b = el('button', 'btn', status.avatar.visible ? 'Ocultar a Rory' : 'Mostrar a Rory');
    b.onclick = async () => { await call('avatar', { action: 'toggle' }); setTimeout(renderWindow, 900); };
    ac.appendChild(b);
  }
  p.appendChild(ac);
  // fase 6.1.1: editor de animaciones (ventana aparte; no necesita que el avatar esté en marcha)
  const an = el('div', 'card'); an.innerHTML = '<h3>ANIMACIONES</h3><div class="help" style="margin:0 0 8px">Rory Animation Studio: revisa, importa y personaliza las animaciones de Rory. Las originales no se modifican nunca.</div>';
  const sb = el('button', 'btn', 'Abrir Rory Animation Studio');
  sb.onclick = async () => {
    sb.disabled = true;
    try { await call('avatar', { action: 'studio' }); sb.textContent = 'Abriendo…'; }
    catch (e) { sb.textContent = `No se pudo abrir: ${e.message ?? e}`; }
    setTimeout(() => { sb.disabled = false; sb.textContent = 'Abrir Rory Animation Studio'; }, 2500);
  };
  an.appendChild(sb);
  p.appendChild(an);
  renderToneCard(p);
}

// tono de los avisos de Rory: lo reproduce el escritorio al llegar un aviso (respeta No molestar y pantalla completa)
async function renderToneCard(p) {
  const n = S.settings.notify;
  const card = el('div', 'card'); card.innerHTML = '<h3>SONIDO DE LOS AVISOS</h3><div class="help" style="margin:0 0 8px">Suena solo cuando Rory te escribe por iniciativa propia, nunca por cambios de ánimo. No cambia los sonidos del sistema.</div>';
  const t = await call('notify.tones').catch(() => ({ tones: [{ id: 'default', name: 'Predeterminado' }] }));
  card.appendChild(sw('Reproducir sonido al recibir mensajes de Rory', n.sound, v => setSetting({ notify: { sound: v } }, v ? 'Sonido activado' : 'Sonido desactivado')));
  card.appendChild(field('Volumen', range(0, 1, 0.05, n.volume, v => `${Math.round(v * 100)} %`, v => setSetting({ notify: { volume: v } }))));
  card.appendChild(field('Tono', select(t.tones.map(x => [x.id, x.name]), n.tone, v => setSetting({ notify: { tone: v } }, 'Tono cambiado'))));
  const row = el('div', 'row');
  const test = el('button', 'btn', '▶ Probar'); test.onclick = () => call('notify.test').catch(e => toast(e.message));
  const file = el('input'); file.type = 'file'; file.accept = '.wav,.mp3,.ogg,audio/wav,audio/mpeg,audio/ogg'; file.style.display = 'none';
  file.onchange = async () => {
    const f = file.files[0]; if (!f) return;
    if (f.size > 2500000) { toast('El archivo supera 2,5 MB'); return; }
    const b64 = await new Promise((ok, ko) => { const r = new FileReader(); r.onload = () => ok(String(r.result).split(',')[1] || ''); r.onerror = ko; r.readAsDataURL(f); });
    try { await call('notify.import', { name: f.name, data: b64 }); toast('Tono importado'); S.settings = (await call('settings.get')).settings; renderWindow(); }
    catch (e) { toast(e.message, 4000); }
  };
  const imp = el('button', 'btn', 'Importar tono (WAV, MP3, OGG)'); imp.onclick = () => file.click();
  const rst = el('button', 'btn', 'Restaurar tono predeterminado');
  rst.onclick = async () => { await setSetting({ notify: { tone: 'default', volume: 0.7, sound: true } }, 'Tono predeterminado restaurado'); renderWindow(); };
  row.append(test, imp, rst, file);
  card.appendChild(field('', row, 'Los tonos importados se guardan en los datos privados de Rory.'));
  p.appendChild(card);
}

// ── teclado, redacción, ventana ────────────────────────────────────────────
function autosize() { const t = $('#input'); t.style.height = 'auto'; t.style.height = Math.min(180, t.scrollHeight) + 'px'; }
$('#input').addEventListener('input', () => {
  autosize();
  const now = Date.now();
  if (now - S.lastTyping > 15000 && $('#input').value.trim()) { S.lastTyping = now; call('chat.typing').catch(() => {}); }
});
$('#input').addEventListener('keydown', e => {
  if (e.key === 'Enter' && !e.shiftKey && !e.isComposing) { e.preventDefault(); sendMessage(); }
});
$('#b-send').onclick = () => S.generating ? stopGen() : sendMessage();
window.addEventListener('keydown', e => {
  if (e.key === 'Escape') {
    if (!$('#game-ask').hidden) closeGameAsk();
    else if (!$('#screen-ask').hidden) { $('#screen-ask').hidden = true; $('#b-screen').setAttribute('aria-pressed', 'false'); }
    else if (document.querySelector('.drawer.on')) closeDrawers();
    else post({ t: 'win', op: 'hide' });
    e.preventDefault();
  }
  if (e.ctrlKey && e.key.toLowerCase() === 'n') { e.preventDefault(); newConv(); closeDrawers(); }
  if (e.key === '.' && e.ctrlKey && S.generating) { e.preventDefault(); stopGen(); }
});

// arrastre y cambio de tamaño (el host sigue el cursor con Hyprland)
$('#drag').addEventListener('pointerdown', e => {
  if (e.button !== 0 || e.target.closest('button')) return;
  $('#drag').setPointerCapture(e.pointerId); post({ t: 'win', op: 'drag-start' });
});
$('#drag').addEventListener('pointerup', () => post({ t: 'win', op: 'drag-end' }));
for (const g of document.querySelectorAll('.grip')) {
  g.addEventListener('pointerdown', e => { if (e.button !== 0) return; g.setPointerCapture(e.pointerId); post({ t: 'win', op: 'resize-start', edge: g.dataset.edge }); });
  g.addEventListener('pointerup', () => post({ t: 'win', op: 'resize-end' }));
}
document.addEventListener('contextmenu', e => { if (!e.target.closest('#log, textarea, input, .pane')) e.preventDefault(); });

updateComposer(); renderLog();
post({ t: 'win', op: 'ready' });


function renderVoice(state = S.voice) {
  S.voice = state;
  const cfg = S.settings?.voice;
  const busy = state && !['reposo', 'error'].includes(state.state);
  $('#b-mic').disabled = !cfg?.mic_enabled || !!state?.suspended;
  $('#b-mic').textContent = state?.mic ? 'Terminar escucha' : 'Micrófono';
  $('#b-speaker').setAttribute('aria-pressed', String(!!cfg?.spoken));
  $('#b-voice-stop').hidden = !busy;
  $('#voice-state').classList.toggle('listening', !!state?.mic);
  $('#voice-state').textContent = state?.error || (busy ? state.state : (state?.wake?.alive ? 'atenta a «Rory»' : ''));
}

async function voiceCall(cmd, args = {}) {
  try { const state = await call(cmd, args); renderVoice(state); }
  catch (e) { toast(e.message, 3500); }
}
$('#b-mic').onclick = () => S.voice?.mic ? voiceCall('voice.end') : voiceCall('voice.listen', { conv: S.cur });
$('#b-speaker').onclick = () => setSetting({ voice: { spoken: !S.settings?.voice?.spoken } });
$('#b-voice-stop').onclick = () => voiceCall('voice.cancel');

// ── botón «Avatar»: arranca a Rory bajo demanda y la cierra del todo al apagarlo ──
// encendido = el host está cargado (aunque esté oculto, p. ej. por una aplicación a pantalla completa): apagar siempre
// lo cierra y libera sus recursos; antes, oculto contaba como apagado y el clic solo volvía a mostrarlo
function renderAvatar(st = S.avatar) {
  S.avatar = st;
  const b = $('#b-avatar'), on = !!st?.running, busy = !!st?.busy;
  b.setAttribute('aria-pressed', String(on));
  b.setAttribute('aria-busy', String(busy));
  b.disabled = busy;
  b.title = busy ? (st.busy === 'arrancando' ? 'Cargando a Rory…' : 'Cerrando a Rory…')
    : on ? (st.visible ? 'Rory está en el escritorio · clic para cerrarla y liberar recursos'
                       : 'Rory está cargada pero oculta · clic para cerrarla y liberar recursos')
      : 'Mostrar a Rory en el escritorio';
}
async function syncAvatar() {
  try { renderAvatar(await call('avatar', { action: 'state' })); } catch (_) { /* núcleo antiguo o ausente */ }
}
$('#b-avatar').onclick = async () => {
  const action = S.avatar?.running ? 'stop' : 'start';
  renderAvatar({ ...S.avatar, busy: action === 'start' ? 'arrancando' : 'deteniendo' });
  try { renderAvatar(await call('avatar', { action })); }
  catch (e) { toast(e.message, 4000); syncAvatar(); }
};

// ── botón «Ver escritorio»: el permiso lo guarda el núcleo; aquí se pide, se enseña y se retira ──
let screenTick = 0;
function renderScreen(st) {
  clearInterval(screenTick);
  const on = !!st?.active, end = Date.now() + (st?.left_s || 0) * 1000;
  $('#screen-on').hidden = !on;
  $('#screen-ask').hidden = true;
  $('#b-screen').hidden = on;                       // mientras está activo, manda la franja con «Detener»
  $('#b-screen').setAttribute('aria-pressed', 'false');
  if (!on) return;
  const draw = () => {
    const s = Math.max(0, Math.round((end - Date.now()) / 1000));
    $('#screen-left').textContent = `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`;
    if (!s) { clearInterval(screenTick); setTimeout(() => { if (!$('#screen-on').hidden) syncScreen(); }, 1200); }
  };
  draw(); if (end > Date.now()) screenTick = setInterval(draw, 1000);
}
async function syncScreen() {
  try { renderScreen(await call('screen.state')); } catch (_) { $('#b-screen').hidden = true; /* núcleo antiguo */ }
}
$('#b-screen').onclick = () => {
  const ask = $('#screen-ask'); ask.hidden = !ask.hidden;
  $('#b-screen').setAttribute('aria-pressed', String(!ask.hidden));
};
$('#screen-ask').onclick = async e => {
  const b = e.target.closest('[data-min]'); if (!b) return;
  if (+b.dataset.min) try { renderScreen(await call('screen.grant', { minutes: +b.dataset.min })); } catch (err) { toast(err.message, 5000); }
  else renderScreen({ active: false });
  $('#input').focus();
};
$('#b-screen-stop').onclick = async () => {
  try { renderScreen(await call('screen.stop')); } catch (e) { toast('No se pudo detener: ' + e.message, 5000); }
};

// ── botón «Ver partida»: elegir juego y autorizar el envío a Gemini. El indicador, los globos y el atajo van aparte ──
let gameTick = 0;
function renderGame(st) {
  clearInterval(gameTick);
  const on = !!st?.active;
  $('#game-on').hidden = !on; $('#b-game').hidden = on;
  if (!on) { $('#game-left').textContent = ''; return; }
  closeGameAsk();
  $('#game-on span').textContent = `Rory mira «${st.title}» ${st.live ? 'en directo ' : ''}con Gemini${st.paused ? ' · en pausa' : ''}`;
  const end = Date.now() + (st?.left_s || 0) * 1000;
  const draw = () => {
    const s = Math.max(0, Math.round((end - Date.now()) / 1000));
    const h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60), sec = s % 60;
    $('#game-left').textContent = h ? `${h}:${String(m).padStart(2, '0')}:${String(sec).padStart(2, '0')}` : `${m}:${String(sec).padStart(2, '0')}`;
    if (!s) { clearInterval(gameTick); setTimeout(() => { if (!$('#game-on').hidden) syncGame(); }, 1200); }
  };
  draw(); if (end > Date.now()) gameTick = setInterval(draw, 1000);
}
async function syncGame() {
  try { renderGame(await call('game.state')); } catch (_) { $('#b-game').hidden = true; /* núcleo antiguo */ }
}
function closeGameAsk() {
  const wasOpen = !$('#game-ask').hidden;
  $('#game-ask').hidden = true;
  $('#b-game').setAttribute('aria-pressed', 'false');
  if (wasOpen) post({ t: 'win', op: 'normal-layer' });
}
let gameWins = [];
async function askGame() {
  post({ t: 'win', op: 'above' });
  try { gameWins = await call('game.windows'); } catch (e) { post({ t: 'win', op: 'normal-layer' }); toast(e.message, 4000); return; }
  const sel = $('#game-win'); sel.textContent = '';
  gameWins.forEach((w, i) => { const o = el('option'); o.value = i; o.textContent = w.title; sel.appendChild(o); });
  $('#game-voice').checked = !!S.settings?.game?.voice; $('#game-bubble').checked = !!S.settings?.game?.bubble;
  $('#b-game-start').disabled = !gameWins.length;
  if (!gameWins.length) sel.appendChild(el('option', '', 'Abre primero tu juego'));
  $('#screen-ask').hidden = true; $('#b-screen').setAttribute('aria-pressed', 'false');
  $('#game-ask').hidden = false; $('#b-game').setAttribute('aria-pressed', 'true');
}
$('#b-game').onclick = () => $('#game-ask').hidden ? askGame() : closeGameAsk();
$('#b-game-no').onclick = closeGameAsk;
$('#game-voice').onchange = e => setSetting({ game: { voice: e.target.checked } });
$('#game-bubble').onchange = e => setSetting({ game: { bubble: e.target.checked } });
$('#b-game-start').onclick = async () => {
  const w = gameWins[+$('#game-win').value]; if (!w) return;
  $('#b-game-start').disabled = true;
  try {
    renderGame(await call('game.start', { ...w, consent: true, every_s: +$('#game-every').value, minutes: +$('#game-min').value }));
    post({ t: 'win', op: 'hide' });               // el chat encima del juego la dejaría en pausa
  } catch (e) { toast(e.message, 5000); }
  $('#b-game-start').disabled = false;
};
$('#b-game-stop').onclick = async () => {
  try { renderGame(await call('game.stop')); } catch (e) { toast('No se pudo detener: ' + e.message, 5000); }
};

async function renderVoiceSettings() {
  const p = $('#p-voice');
  const cfg = S.settings.voice;
  const set = async (k, v, redraw = false) => {
    if (await setSetting({ voice: { [k]: v } }) && redraw) renderVoiceSettings();
  };
  const catalog = await call('voice.catalog').catch(() => ({ voices: [], models: [] }));
  const devices = await call('voice.devices').catch(() => ({ source: [], sink: [] }));
  p.replaceChildren();
  p.append(
    sw('Permitir el micrófono de Rory', cfg.mic_enabled, v => set('mic_enabled', v, true)),
    sw('Terminar al detectar silencio', cfg.automatic, v => set('automatic', v)),
    field('Micrófono', select(audioOptions(devices.source, cfg.source), cfg.source, v => set('source', v))),
    field('Salida', select(audioOptions(devices.sink, cfg.sink), cfg.sink, v => set('sink', v))),
    field('Idioma', select([['es', 'Español'], ['en', 'Inglés'], ['auto', 'Automático']], cfg.language, v => set('language', v))),
    field('Modelo Whisper', select(catalog.models.map(v => [v, v]), cfg.asr_model, v => set('asr_model', v))),
    field('Umbral de voz', range(50, 4000, 50, cfg.threshold, String, v => set('threshold', v))),
    field('Silencio final', range(250, 2500, 50, cfg.silence_ms, v => v + ' ms', v => set('silence_ms', v))),
    field('Escucha máxima', range(2, 45, 1, cfg.max_listen_s, v => v + ' s', v => set('max_listen_s', v))),
  );
  await renderTTSProvider(p, cfg, set);
  p.append(
    el('h4', 'sub', 'Voz local' + (cfg.tts_mode === 'offline' ? '' : ' (respaldo)')),
    field('Motor', select([['piper', 'Phonon / Piper / Kokoro / Supertonic'], ['espeak', 'eSpeak NG']], cfg.engine, v => set('engine', v, true))),
  );
  if (cfg.engine === 'piper') {
    const voices = catalog.voices.map(([id, label, installed]) => [id, installed ? label : label + ' (no instalada)']);
    p.append(field('Voz', select(voices, cfg.voice, v => set('voice', v, true)),
      'Escucha cada voz con «Probar voz» y elige la definitiva.'));
    if (cfg.voice === 'phonon-ximena') {
      p.append(field('Ganancia de Ximena', range(0, 12, 0.5, cfg.phonon_gain_db ?? 0,
        v => '+' + v.toFixed(1) + ' dB', v => set('phonon_gain_db', v)),
        'Solo Phonon. Los picos se limitan suavemente. Usa 0 dB para recuperar el nivel original.'));
    }
  } else {
    p.append(field('Tono', range(0, 99, 1, cfg.pitch, String, v => set('pitch', v))));
  }
  p.append(
    field('Velocidad', range(0.65, 1.6, 0.05, cfg.speed, v => v.toFixed(2), v => set('speed', v))),
    field('Volumen', range(0, 1, 0.05, cfg.volume, v => Math.round(v * 100) + '%', v => set('volume', v))),
    field('Hilos de síntesis', range(1, 2, 1, cfg.threads, String, v => set('threads', v))),
    field('Hilos de transcripción', range(1, 4, 1, cfg.asr_threads, String, v => set('asr_threads', v))),
  );
  const shortcut = el('input', 'inp');
  shortcut.value = cfg.shortcut;
  shortcut.onchange = async () => {
    await set('shortcut', shortcut.value);
    const state = await call('voice.status').catch(() => ({}));
    if (state.shortcut?.error) toast(state.shortcut.error, 3500);
  };
  p.append(field('Pulsar para hablar', shortcut, 'Mantén la combinación mientras hablas. Suéltala para transcribir.'));
  const preview = el('button', 'btn', 'Probar voz local');
  preview.disabled = cfg.tts_mode === 'silent';
  preview.onclick = () => voiceCall('voice.preview', { provider: 'local' });
  const mic = el('button', 'btn', 'Probar micrófono');
  mic.disabled = !cfg.mic_enabled;
  mic.onclick = () => voiceCall('voice.mic.test');
  const row = el('div', 'row'); row.append(preview, mic); p.append(row);
  if (catalog.wake_available) {
    p.append(sw('Responder cuando digan «Rory»', cfg.wake, v => set('wake', v, true)));
    if (cfg.wake) p.append(field('Confianza mínima en el nombre (más alta, menos activaciones falsas)',
      range(0.05, 0.6, 0.05, cfg.wake_threshold, v => v.toFixed(2), v => set('wake_threshold', v)),
      'Más bajo: responde con más facilidad (y más activaciones falsas). Más alto: más estricto.'));
    p.append(el('div', 'help', 'Con la activación por nombre, el micrófono queda abierto en reposo. El audio se analiza en un proceso sin red y no se guarda. Mientras Rory habla, no se escucha el nombre.'));
  } else {
    p.append(el('div', 'help', 'Activación por nombre no instalada. La captura se inicia desde el chat o con el atajo.'));
  }
}

// ElevenLabs (fase 6). Abrir los ajustes no usa la red ni genera audio: solo «Actualizar» y «Probar» lo hacen.
async function renderTTSProvider(p, cfg, set) {
  const card = el('div', 'card'); card.innerHTML = '<h3>PROVEEDOR DE VOZ</h3>';
  p.append(card);
  card.append(field('Modo', select([
    ['auto', 'Automático · ElevenLabs si está disponible'], ['online', 'Solo ElevenLabs (en línea)'],
    ['offline', 'Solo local (sin Internet)'], ['silent', 'Silencioso (sin voz)']], cfg.tts_mode, v => set('tts_mode', v, true)),
    'Independiente del modelo de IA elegido. En «Silencioso» Rory solo escribe.'));
  if (cfg.tts_mode === 'offline' || cfg.tts_mode === 'silent') return;
  card.append(sw('Autorizo enviar a ElevenLabs el texto de las respuestas habladas',
    cfg.el_external_consent, v => set('el_external_consent', v, true)));
  let st;
  try { st = await call('voice.el.status'); } catch (e) { card.append(el('div', 'help', esc(e.message))); return; }
  const redraw = () => renderVoiceSettings();

  // clave
  const sec = st.key || {};
  const k = el('input', 'inp'); k.type = 'password'; k.autocomplete = 'off'; k.spellcheck = false;
  k.placeholder = sec.configured ? `configurada ${sec.hint}` : 'pega aquí tu clave de ElevenLabs';
  const save = el('button', 'btn primary', 'Guardar'); save.style.flex = '0';
  save.onclick = async () => {
    if (!k.value.trim()) return;
    try {
      await call('secret.set', { provider: 'elevenlabs', value: k.value }); k.value = ''; toast('Clave guardada');
    } catch (e) { toast(e.message, 5000); }
    redraw();
  };
  const del = el('button', 'btn danger', 'Borrar'); del.style.flex = '0'; del.disabled = !sec.configured || sec.store === 'entorno';
  del.onclick = async () => { await call('secret.delete', { provider: 'elevenlabs' }); toast('Clave eliminada'); redraw(); };
  const kr = el('div', 'row'); kr.append(k, save, del);
  const where = { 'secret-service': 'el llavero del sistema (Secret Service)', archivo: 'un archivo privado (0600) en ~/.config/rory-assistant', entorno: 'una variable de entorno' }[sec.store || S.secretsStore];
  card.append(field('Clave de API de ElevenLabs', kr, `Se guarda en ${where}. Nunca se muestra, no se registra y solo se envía a api.elevenlabs.io.`));
  if (!st.configured) { card.append(el('div', 'help', 'Sin clave, Rory usa la voz local.')); return; }

  // voz
  const vid = cfg.el_voice_id;
  const opts = st.voices.map(v => [v.id, `${v.name}${v.category ? ' · ' + v.category : ''}`]);
  if (vid && !opts.some(([v]) => v === vid)) opts.unshift([vid, (cfg.el_voice_name || vid) + ' (guardada)']);
  opts.unshift(['', st.voices.length ? '— elige una voz —' : '— pulsa «Actualizar» para ver tus voces —']);
  card.append(field('Voz', select(opts, vid, v => {
    const name = (st.voices.find(x => x.id === v) || {}).name || '';
    setSetting({ voice: { el_voice_id: v, el_voice_name: name } }).then(redraw);
  })));
  const idIn = el('input', 'inp'); idIn.value = vid; idIn.placeholder = 'ID de voz (p. ej. el de tu voz de Rory Armidel)'; idIn.spellcheck = false;
  idIn.onchange = () => setSetting({ voice: { el_voice_id: idIn.value.trim(), el_voice_name: '' } }).then(redraw);
  card.append(field('ID de voz', idIn, 'Se rellena al elegir la voz; también puedes pegarlo desde ElevenLabs → Voices.'));

  // modelo
  const known = st.models.length ? st.models.filter(m => m.spanish).map(m => [m.id, m.label + (m.alpha ? ' (alfa)' : '')])
    : Object.entries(st.labels);
  if (!known.some(([v]) => v === cfg.el_model)) known.push([cfg.el_model, cfg.el_model]);
  card.append(field('Modelo', select(known, st.model, v => set('el_model', v, true)),
    st.models.length ? 'Solo modelos de tu cuenta con español.' : 'Lista orientativa: pulsa «Actualizar» para ver los de tu cuenta.'));
  const info = st.models.find(m => m.id === st.model);
  const pct = v => Math.round(v * 100) + '%';
  if (st.model.startsWith('eleven_v3')) {
    const snap = [0, 0.5, 1].reduce((a, b) => Math.abs(b - cfg.el_stability) < Math.abs(a - cfg.el_stability) ? b : a);
    card.append(field('Estabilidad', seg([[0, 'Creativa'], [0.5, 'Natural'], [1, 'Robusta']], snap, v => set('el_stability', v)),
      'Creativa: más emoción y variación; Robusta: más constante y menos sensible a las etiquetas.'));
  } else {
    card.append(field('Estabilidad', range(0, 1, 0.05, cfg.el_stability, pct, v => set('el_stability', v)),
      'Más baja: más expresiva y variable. Más alta: más uniforme.'));
  }
  card.append(field('Similitud con la voz', range(0, 1, 0.05, cfg.el_similarity, pct, v => set('el_similarity', v))));
  if (!info || info.style) card.append(field('Expresividad (style)', range(0, 1, 0.05, cfg.el_style, pct, v => set('el_style', v)),
    'Exagera el estilo de la voz; valores altos pueden sonar menos estables y tardar algo más.'));
  card.append(field('Velocidad', range(0.7, 1.2, 0.05, cfg.el_speed, v => v.toFixed(2), v => set('el_speed', v))));
  if (!info || info.speaker_boost) card.append(sw('Realce de la voz (speaker boost)', cfg.el_speaker_boost, v => set('el_speaker_boost', v)));
  if (st.tags) {
    card.append(sw('Risas expresivas («jaja» → risa real)', cfg.el_tags, v => set('el_tags', v, true)));
    if (cfg.el_tags) card.append(field('Tono de interpretación', select([['', 'Ninguno (natural)'], ['playfully', 'Juguetona'],
      ['mischievously', 'Traviesa'], ['flirtatiously', 'Coqueta'], ['softly', 'Suave'], ['mysteriously', 'Misteriosa']], cfg.el_tone, v => set('el_tone', v)),
      'Etiqueta de interpretación añadida por Rory a cada frase (cuesta unos 16 caracteres por frase). Las acotaciones que escriba la IA nunca se leen.'));
  }
  card.append(sw('Si ElevenLabs falla, usar la voz local', cfg.el_fallback, v => set('el_fallback', v)));

  // créditos
  const cr = el('div', 'card'); cr.innerHTML = '<h3>CRÉDITOS DE ELEVENLABS</h3>';
  const acc = st.account || {};
  const when = st.checked ? new Date(st.checked * 1000).toLocaleString() : null;
  const lines = [];
  if (acc.character_limit != null) {
    const reset = acc.next_character_count_reset_unix ? new Date(acc.next_character_count_reset_unix * 1000).toLocaleDateString() : '?';
    lines.push(`Cuenta (${esc(acc.tier || '')}): <b>${acc.character_limit - acc.character_count}</b> disponibles de ${acc.character_limit}; consumidos ${acc.character_count}. Se renueva el ${reset}. <span style="color:var(--ash-dim)">Consultado: ${when}</span>`);
  } else lines.push('Saldo de la cuenta: sin consultar (o la clave no tiene permiso de lectura de usuario).');
  lines.push(`Gastado por Rory en este período: <b>${Math.round(st.used_period)}</b> de ${cfg.el_budget_period} · hoy ${Math.round(st.used_day)} de ${cfg.el_budget_day}.`);
  if (st.low) lines.push('<b style="color:var(--crimson-hi,#e05a6a)">Quedan pocos créditos en tu presupuesto.</b>');
  if (st.unavailable) lines.push(`<span style="color:var(--crimson-hi,#e05a6a)">${esc(st.unavailable)}</span>`);
  const cal = st.calibration || {};
  if (cal.account_delta != null && (cal.account_delta || cal.local_delta)) lines.push(`Desde la consulta anterior: ElevenLabs descontó <b>${cal.account_delta}</b>; Rory estimó ${cal.local_delta}.${cal.account_delta > cal.local_delta * 1.15 + 5 ? ' <b>La estimación se queda corta: baja los límites.</b>' : ''}`);
  if (st.stats.first_audio_ms != null) lines.push(`Último primer audio: ${st.stats.first_audio_ms} ms.`);
  const info2 = el('div', 'help'); info2.innerHTML = lines.join('<br>'); info2.style.fontSize = '12px'; cr.append(info2);
  cr.append(field('Límite por período (créditos)', range(0, 10000, 100, cfg.el_budget_period, String, v => set('el_budget_period', v, true)),
    'Tu clave admite 8000 y la cuenta 10 000 por período. Rory se detiene antes de superar este límite.'));
  cr.append(field('Límite diario (créditos)', range(0, 5000, 50, cfg.el_budget_day, String, v => set('el_budget_day', v, true)),
    'Empieza en 300 para las primeras pruebas. Súbelo cuando estés conforme.'));
  cr.append(field('Avisar cuando quede menos de', range(0, 90, 5, cfg.el_warn_pct, v => v + ' %', v => set('el_warn_pct', v))));
  const refresh = el('button', 'btn', 'Actualizar saldo, voces y modelos');
  refresh.onclick = async () => {
    refresh.disabled = true;
    try { const r = await call('voice.el.refresh', {}); const errs = Object.values(r.errors || {}); toast(errs.length ? errs[0] : 'Datos de ElevenLabs actualizados', 5000); }
    catch (e) { toast(e.message, 5000); }
    redraw();
  };
  const test = el('button', 'btn primary', `Probar ElevenLabs (≈${Math.ceil(st.test_cost)} créditos)`);
  test.disabled = !cfg.el_voice_id;
  test.onclick = () => voiceCall('voice.preview', { provider: 'elevenlabs' });
  const zero = el('button', 'btn', 'Contador a cero');
  zero.onclick = async () => { if (confirm('¿Poner a cero el contador local de créditos?')) { await call('voice.el.usage_reset'); redraw(); } };
  const row = el('div', 'row'); row.append(test, refresh, zero); cr.append(row);
  cr.append(el('div', 'help', 'Las consultas de saldo, voces y modelos no gastan créditos. La prueba repetida con los mismos ajustes se reproduce desde memoria, sin otra petición.'));
  p.append(cr);
}

function audioOptions(devices, current) {
  const options = [['', 'Predeterminado'], ...devices];
  if (current && !devices.some(([v]) => v === current)) options.push([current, current + ' (no disponible)']);
  return options;
}

// ── indicador emocional en la cabecera ─────────────────────────────────────
// Solo muestra el ESTADO REAL del sistema emocional del núcleo (`emotion.state` → real), sin llamadas a la IA.
// Si hay una simulación abierta en Ajustes, el indicador sigue mostrando el estado real y lo avisa.
const EMOI = { timer: null, open: false, last: null };
const EMO_LOOK = {
  tranquila: ['◇', '#9aa3b5'], alegre: ['✦', '#d9ad55'], juguetona: ['❖', '#d77aa3'], curiosa: ['◉', '#6fb0c4'],
  aburrida: ['○', '#857c84'], impaciente: ['◔', '#d4893c'], irritada: ['▲', '#d65a3e'], enfadada: ['✸', '#e0213f'], cansada: ['☾', '#7b7fa6'],
};
const TREND = { aumentando: ['↑', 'aumentando'], estable: ['→', 'estable'], recuperandose: ['↓', 'recuperándose'] };
function emoIndicator() {
  const on = !S.settings || S.settings.chat.emotion_indicator !== false;
  $('#emoind').hidden = !on;
  if (!on) { clearInterval(EMOI.timer); EMOI.timer = null; emoPop(false); return; }
  if (!EMOI.timer) { EMOI.timer = setInterval(() => { if (!document.hidden) emoTick(); }, 3000); emoTick(); }
}
async function emoTick() {
  let r; try { r = await call('emotion.state', { log: 1 }); } catch (_) { return; }
  EMOI.last = r; const st = r.real, k = st.predominant, [ic, col] = EMO_LOOK[k] || ['◆', 'var(--ash)'];
  const b = $('#emoind'), tr = TREND[st.trend] || TREND.estable;
  b.style.setProperty('--ec', col); b.classList.toggle('paused', !!st.paused);
  b.innerHTML = `<span class="ic">${ic}</span>${esc(st.state_labels[k])} <span class="iv">${Math.round(st.intensity)}</span><span class="tr">${tr[0]}</span>`;
  b.title = `Estado emocional real: ${st.state_labels[k]} (intensidad ${Math.round(st.intensity)}, ${tr[1]})${st.paused ? ' · en pausa' : ''}${r.sim ? ' · hay una simulación abierta (no se muestra aquí)' : ''}`;
  if (EMOI.open) emoDraw();
}
function emoDraw() {
  const r = EMOI.last; if (!r) return;
  const st = r.real, k = st.predominant, [ic, col] = EMO_LOOK[k] || ['◆', 'var(--ash)'], tr = TREND[st.trend] || TREND.estable, pop = $('#emopop');
  pop.style.setProperty('--ec', col);
  const sec = st.states.filter(x => x.state !== k);
  pop.innerHTML = `<div class="eh"><b>${ic} ${esc(st.state_labels[k].toUpperCase())}</b><span>${Math.round(st.intensity)}</span><span style="flex:1"></span><span class="tag real">REAL</span></div>
    <div class="meta">Motivo: ${esc(st.cause || '—')}<br>Así desde hace ${st.since_s == null ? 'un buen rato' : fmtAgo(st.since_s)} · tendencia: ${tr[0]} ${tr[1]}${st.paused ? '<br><b>Sistema emocional en pausa</b>' : ''}</div>
    ${Object.keys(st.values).map(v => `<div class="row2"><span>${esc(st.labels[v])}</span><span class="bar"><i style="width:${st.values[v]}%"></i></span><span class="v">${Math.round(st.values[v])}</span></div>`).join('')}
    ${sec.length ? `<div class="sec">${sec.map(x => `<span>${esc(x.label)} ${Math.round(x.score)}</span>`).join('')}</div>` : '<div class="meta" style="margin:6px 0 0">Sin emociones secundarias.</div>'}
    ${r.sim ? '<div class="note">Hay una simulación abierta en Ajustes: aquí solo se muestra el estado real.</div>' : ''}
    <button class="btn small full" id="emofull">Panel completo de estado emocional</button>`;
  $('#emofull').onclick = () => { emoPop(false); showEmotionPanel(); };
}
function emoPop(open) {
  EMOI.open = open; $('#emopop').hidden = !open; $('#emoind').classList.toggle('open', open);
  if (open) { emoDraw(); emoTick(); }
}
$('#emoind').onclick = e => { e.stopPropagation(); emoPop(!EMOI.open); };
document.addEventListener('pointerdown', e => { if (EMOI.open && !e.target.closest('#emopop, #emoind')) emoPop(false); });
document.addEventListener('keydown', e => { if (e.key === 'Escape' && EMOI.open) { emoPop(false); e.stopImmediatePropagation(); } }, true);
function showEmotionPanel() { S.personaView = 'emo'; openDrawer('settings'); document.querySelector('.tab[data-pane=p-persona]')?.click(); }

// ── imágenes adjuntas (6.2-C.1) ────────────────────────────────────────────
// La página lee el archivo (el original no se toca), el host deja una copia temporal privada y el núcleo la valida,
// la reduce si hace falta y la guarda en su almacén local. Aquí solo quedan miniaturas y sha.
const ATT = { items: [], busy: false, sending: false };
const fmtBytes = n => n < 1024 * 1024 ? `${n ? Math.max(1, Math.round(n / 1024)) : 0} KB` : `${(n / 1048576).toFixed(1).replace('.', ',')} MB`;

function attachmentUrl(att) {
  const ext = { 'image/png': 'png', 'image/jpeg': 'jpg', 'image/webp': 'webp' }[att.mime];
  return `rory-chat://app/att/${att.sha}.${ext}`;
}
function releaseAttachment(att) {
  if (att?.lease) call('attach.release', { lease: att.lease }).catch(() => {});
}
window.rory.nativeBusy = busy => { ATT.busy = busy; };
window.rory.nativeItem = (key, name) => {
  ATT.items.push({ key, name, status: 'loading' });
  attRender();
};
window.rory.nativeResult = (key, result) => {
  const it = ATT.items.find(i => i.key === key);
  if (!it || it.status !== 'loading') { releaseAttachment(result.result); return; }
  if (!result.ok) {
    it.status = 'error'; it.error = result.error; toast(result.error, 4000);
  } else {
    it.att = result.result;
    const doc = Boolean(it.att.format);
    if (ATT.items.some(o => o !== it && o.att?.sha === it.att.sha)) {
      attRemove(key); toast('Ese archivo ya está adjunto'); return;
    }
    const cap = S.settings?.[doc ? 'documents' : 'vision']?.max_count ?? 6;
    if (ATT.items.filter(o => o.att && Boolean(o.att.format) === doc).length > cap) {
      attRemove(key); toast(`Se permiten hasta ${cap} ${doc ? 'documentos' : 'imágenes'} por mensaje`); return;
    }
    if (!doc) {
      it.url = attachmentUrl(it.att);
      it.thumb = `rory-chat://app/att/${it.att.sha}.t.webp`;
    }
    it.status = 'ok';
  }
  attRender();
};
window.rory.dragImages = active => $('#dropzone').classList.toggle('on', active);
window.rory.attachNotice = text => toast(text, 3500);

function attRemove(key) {
  const index = ATT.items.findIndex(item => item.key === key);
  if (index < 0) return;
  const [item] = ATT.items.splice(index, 1);
  if (item.status === 'loading') post({ t: 'win', op: 'cancel-attachment', id: key });
  releaseAttachment(item.att);
  attRender();
}

function attRender() {
  const strip = $('#atts');
  post({ t: 'win', op: 'draft-size', count: ATT.items.filter(i => i.thumb).length,
    documents: ATT.items.filter(i => i.att?.format).length });
  strip.hidden = !ATT.items.length; strip.innerHTML = '';
  for (const it of ATT.items) {
    if (!it.thumb && (it.att?.format || !/\.(?:png|jpe?g|webp)$/i.test(it.name))) {
      const t = el('div', 'doc-draft');
      t.innerHTML = docCard(it.att || { name: it.name }, '', it.status, it.error);
      const open = t.querySelector('.doc-card');
      open.disabled = it.status !== 'ok';
      open.onclick = () => viewDocument(it.att, { lease: it.att.lease });
      const remove = el('button', 'icon-btn x', '×');
      remove.setAttribute('aria-label', `Quitar ${it.name}`);
      remove.onclick = () => attRemove(it.key);
      t.appendChild(remove);
      strip.appendChild(t);
      continue;
    }
    const t = el('div', 'att-thumb ' + it.status);
    if (it.thumb) t.style.backgroundImage = `url("${it.thumb}")`;
    t.title = it.status === 'error' ? `${it.name}: ${it.error}` : it.att ? `${it.name} · ${it.att.w}×${it.att.h} · ${fmtBytes(it.att.bytes)}${it.att.resized ? ` (reducida desde ${it.att.src.w}×${it.att.src.h})` : ''}` : `${it.name} · preparando…`;
    const x = el('button', 'x', '×'); x.title = 'Quitar'; x.onclick = e => { e.stopPropagation(); attRemove(it.key); };
    t.appendChild(x);
    t.onclick = () => { if (it.status === 'ok') { const ready = ATT.items.filter(o => o.thumb); lbOpen(ready.map(o => ({ src: o.url, name: o.name, w: o.att.w, h: o.att.h })), ready.indexOf(it)); } else toast(t.title, 4000); };
    strip.appendChild(t);
  }
  attNote();
}

function attNote() {
  const n = $('#attnote');
  if (!ATT.items.length || !S.status) { n.hidden = true; return; }
  const a = S.status.active; n.hidden = false; n.className = 'att-note';
  if (!ATT.items.some(i => i.thumb)) {
    n.textContent = 'Los documentos se leen en el equipo. Para enviarlos a un destino externo se requiere autorización.';
    return;
  }
  const c = S.status.cloud;
  if (a.vision !== true && S.status.mode === 'hybrid' && c?.ok && c?.vision === true) {
    n.classList.add('cloud');
    n.textContent = `Local primero: el modelo local no ve imágenes; se enviarán a ${c.image_destination?.label || c.label}. Rory pedirá autorización antes del envío.`;
  } else if (a.vision !== true) { n.classList.add('warn'); n.textContent = `${a.provider} · ${prettyModel(a.model)} no puede ver imágenes. Elige un modelo con visión (p. ej. Gemini) en Ajustes → IA.`; }
  else if (a.image_destination?.external) { n.classList.add('cloud'); n.textContent = `Destino externo: ${a.image_destination.label}. Rory pedirá autorización antes del envío.`; }
  else if (a.via === 'simulado') n.textContent = 'Proveedor simulado: confirma que recibe las imágenes, pero no las analiza.';
  else n.textContent = 'Las imágenes se analizan en este equipo.';
}

$('#b-attach').onclick = () => post({ t: 'win', op: 'pick-images' });

const DOC_FORMAT_ICON = {
  pdf: '¶', docx: '≡', odt: '≡', rtf: '≡', txt: '≡', md: '#', markdown: '#',
  xlsx: '▦', ods: '▦', csv: '▦', tsv: '▦', pptx: '▣', odp: '▣',
  json: '{}', xml: '<>', yaml: '{}', yml: '{}', toml: '⚙', ini: '⚙', log: '≋',
};

function docCard(doc, attrs, status = 'ok', error = '') {
  const format = doc.format || doc.name.split('.').pop().toLowerCase();
  const state = status === 'loading' ? 'Extrayendo…' : status === 'error' ? error :
    doc.available === false ? 'Copia eliminada' : doc.warnings?.length ? (doc.fragments ? 'Extracción parcial' : 'Sin texto legible') : 'Listo';
  const details = [format.toUpperCase(), doc.bytes ? fmtBytes(doc.bytes) : '', state,
    doc.units != null ? `${doc.units} ${doc.unit}` : ''].filter(Boolean).join(' · ');
  return `<button type="button" class="doc-card" ${attrs} title="${esc(doc.name + ' · ' + details)}">
    <span class="doc-icon" aria-hidden="true">${esc(DOC_FORMAT_ICON[format] || '‹/›')}</span>
    <span class="doc-info"><strong>${esc(doc.name)}</strong><small>${esc(details)}</small></span></button>`;
}

let docViewId = 0;
function viewDocument(doc, source = {}, ask = false) {
  if (!doc) return;
  const dialog = $('#doc-view');
  const id = ++docViewId;
  let offset = 0;
  const body = $('#doc-view-body');
  const prev = $('#doc-prev'), next = $('#doc-next'), askButton = $('#doc-ask');
  const display = async () => {
    prev.disabled = next.disabled = true;
    body.textContent = 'Leyendo la copia local…';
    try {
      const r = await call('documents.preview', { sha: doc.sha, ...source, offset });
      if (id !== docViewId || !dialog.open) return;
      body.replaceChildren();
      if (r.blank_pages) {
        const p = el('p'); p.textContent = `Páginas en blanco: ${r.blank_pages}`; body.append(p);
      }
      for (const warning of r.warnings) {
        const p = el('p', 'warn'); p.textContent = warning; body.append(p);
      }
      for (const [label, text] of r.chunks) {
        const title = el('h4'); title.textContent = label;
        const pre = el('pre'); pre.textContent = text;
        body.append(title, pre);
      }
      $('#doc-page').textContent = r.total ? `${offset + 1}–${Math.min(offset + 12, r.total)} de ${r.total}` : '';
      body.scrollTop = 0;
      prev.disabled = !offset;
      next.disabled = offset + 12 >= r.total;
    } catch (e) {
      if (id === docViewId && dialog.open) body.textContent = e.message;
    }
  };
  $('#doc-view-title').textContent = doc.name;
  $('#doc-page').textContent = '';
  prev.onclick = () => { offset = Math.max(0, offset - 12); display(); };
  next.onclick = () => { offset += 12; display(); };
  askButton.hidden = !ask || doc.available === false;
  askButton.onclick = () => {
    dialog.close();
    const input = $('#input');
    input.value += `${input.value ? '\n' : ''}Sobre ${doc.name}, `;
    autosize(); input.focus();
  };
  if (!dialog.open) dialog.showModal();
  display();
}
$('#doc-close').onclick = () => $('#doc-view').close();

function renderDocuments(defaults) {
  const cfg = S.settings.documents;
  const card = el('div', 'card');
  card.innerHTML = '<h3>DOCUMENTOS Y ARCHIVOS</h3>';
  const set = changes => setSetting({ documents: changes });
  const ranges = [
    ['Tamaño máximo por documento', 'max_file_mb', 1, 50, 1, n => `${n} MB`],
    ['Documentos por mensaje', 'max_count', 1, 10, 1, n => String(n)],
    ['Límite de almacenamiento', 'storage_mb', 8, 500, 1, n => `${n} MB`],
    ['Presupuesto de contexto por petición', 'context_tokens', 384, 12000, 16, n => `≈ ${n} tokens`],
  ];
  for (const [label, key, min, max, step, fmt] of ranges)
    card.appendChild(field(label, range(min, max, step, cfg[key], fmt, n => set({ [key]: n }))));
  card.appendChild(sw('Conservar una copia de los originales importados', cfg.keep_original, x => set({ keep_original: x })));
  card.appendChild(sw('Conservar el texto extraído', cfg.keep_extracted, x => set({ keep_extracted: x })));
  card.appendChild(el('div', 'help', 'La conservación se aplica a nuevas importaciones. Si desactivas ambas opciones, el texto se guarda temporalmente en memoria.'));
  const files = el('div', 'auth-list'), auth = el('div', 'auth-list');
  const usage = el('div', 'storage-line');
  const removeDocuments = async args => {
    try {
      const result = await call('documents.delete', args);
      const removed = new Set(result.documents);
      for (const msg of S.msgs.values()) {
        if (msg.role === 'user') for (const doc of msg.meta?.documents || []) {
          if (removed.has(doc.sha)) doc.available = false;
        }
      }
      renderLog();
    } catch (e) { toast(e.message); }
  };
  const refresh = async () => {
    try {
      const [docs, permissions] = await Promise.all([call('documents.list'), call('documents.auth.list')]);
      usage.textContent = `${docs.length} documentos · ${fmtBytes(docs.reduce((n, d) => n + d.stored, 0))} utilizados`;
      files.replaceChildren();
      auth.replaceChildren();
      for (const doc of docs) {
        const row = el('div', 'doc-setting-row');
        row.innerHTML = docCard(doc, '');
        row.firstElementChild.onclick = () => viewDocument(doc);
        const remove = el('button', 'btn danger', 'Eliminar');
        remove.onclick = async () => {
          if (!confirm(`¿Eliminar la copia de «${doc.name}»? Mensajes asociados: ${doc.references}.`)) return;
          await removeDocuments({ sha: doc.sha, shared: true });
          refresh();
        };
        row.append(remove); files.append(row);
      }
      for (const p of permissions) {
        const row = el('div', 'auth-row');
        const label = el('span'); label.textContent = p.label;
        const revoke = el('button', 'btn', 'Revocar');
        revoke.onclick = async () => {
          await call('documents.auth.revoke', { dest: p.id }).catch(e => toast(e.message));
          refresh();
        };
        row.append(label, revoke); auth.append(row);
      }
      if (!permissions.length) auth.textContent = 'Sin permisos permanentes';
    } catch (e) { usage.textContent = e.message; }
  };
  card.appendChild(field('Espacio utilizado', usage));
  card.append(files);
  const clean = el('button', 'btn danger', 'Limpiar documentos almacenados');
  clean.onclick = async () => {
    if (!confirm('¿Eliminar las copias locales almacenadas, incluidas las asociadas al historial?')) return;
    await removeDocuments({ all: true });
    refresh();
  };
  card.append(clean, field('Destinos autorizados para recibir documentos', auth));
  if (defaults) {
    const reset = el('button', 'btn', 'Restaurar valores predeterminados');
    reset.onclick = () => set(defaults).then(renderAI);
    card.append(reset);
  }
  refresh();
  return card;
}

// visor: rueda = zoom alrededor del cursor, arrastrar = mover, doble clic = ajustar/1:1, ←/→ cambian, Esc cierra
const LB = { list: [], i: 0, z: 1, fit: 1, x: 0, y: 0, drag: null };
function lbOpen(list, i = 0) {
  if (!list.length) return;
  LB.list = list; LB.i = Math.max(0, Math.min(i, list.length - 1));
  $('#lightbox').hidden = false; $('#lightbox').classList.toggle('single', list.length < 2);
  lbLoad();
}
function lbClose() { $('#lightbox').hidden = true; $('#lb-img').removeAttribute('src'); LB.list = []; }
function lbLoad() {
  const it = LB.list[LB.i], img = $('#lb-img');
  $('#lb-name').textContent = it.name + (it.w ? ` · ${it.w}×${it.h}` : '');
  $('#lb-count').textContent = `${LB.i + 1} / ${LB.list.length}`;
  img.onload = () => lbFit();
  img.onerror = () => { $('#lb-name').textContent = it.name + ' · imagen eliminada'; };
  img.src = it.src;
}
function lbApply() {
  $('#lb-img').style.transform = `translate(${LB.x}px, ${LB.y}px) scale(${LB.z})`;
  $('#lb-zoom').textContent = `${Math.round(LB.z * 100)} %`;
}
function lbFit() {
  const img = $('#lb-img'), st = $('#lb-stage').getBoundingClientRect();
  const w = img.naturalWidth || 1, h = img.naturalHeight || 1;
  LB.fit = Math.min(1, (st.width - 16) / w, (st.height - 16) / h);
  LB.z = LB.fit; LB.x = (st.width - w * LB.z) / 2; LB.y = (st.height - h * LB.z) / 2; lbApply();
}
function lbZoom(f, cx, cy) {
  const st = $('#lb-stage').getBoundingClientRect();
  if (cx == null) { cx = st.width / 2; cy = st.height / 2; }
  const z = Math.max(Math.min(LB.fit, 0.1), Math.min(8, LB.z * f));
  LB.x = cx - (cx - LB.x) * (z / LB.z); LB.y = cy - (cy - LB.y) * (z / LB.z); LB.z = z; lbApply();
}
function lbStep(d) { if (LB.list.length > 1) { LB.i = (LB.i + d + LB.list.length) % LB.list.length; lbLoad(); } }
$('#lb-stage').addEventListener('wheel', e => {
  e.preventDefault(); const r = $('#lb-stage').getBoundingClientRect();
  lbZoom(e.deltaY < 0 ? 1.15 : 1 / 1.15, e.clientX - r.left, e.clientY - r.top);
}, { passive: false });
$('#lb-stage').addEventListener('pointerdown', e => {
  if (e.button !== 0) return; LB.drag = [e.clientX - LB.x, e.clientY - LB.y];
  $('#lb-stage').setPointerCapture(e.pointerId); $('#lb-stage').classList.add('drag');
});
$('#lb-stage').addEventListener('pointermove', e => { if (LB.drag) { LB.x = e.clientX - LB.drag[0]; LB.y = e.clientY - LB.drag[1]; lbApply(); } });
$('#lb-stage').addEventListener('pointerup', () => { LB.drag = null; $('#lb-stage').classList.remove('drag'); });
$('#lb-stage').addEventListener('dblclick', e => {
  const r = $('#lb-stage').getBoundingClientRect();
  if (Math.abs(LB.z - LB.fit) > 0.01) lbFit(); else lbZoom(1 / LB.z, e.clientX - r.left, e.clientY - r.top);
});
$('#lb-zin').onclick = () => lbZoom(1.25);
$('#lb-zout').onclick = () => lbZoom(1 / 1.25);
$('#lb-fit').onclick = lbFit;
$('#lb-close').onclick = lbClose;
$('#lb-prev').onclick = () => lbStep(-1);
$('#lb-next').onclick = () => lbStep(1);
document.addEventListener('keydown', e => {
  if ($('#lightbox').hidden) return;
  const k = e.key;
  if (k === 'Escape') lbClose();
  else if (k === 'ArrowLeft') lbStep(-1);
  else if (k === 'ArrowRight') lbStep(1);
  else if (k === '+' || k === '=') lbZoom(1.25);
  else if (k === '-') lbZoom(1 / 1.25);
  else if (k === '0') lbFit();
  else return;
  e.preventDefault(); e.stopImmediatePropagation();     // Esc no cierra el chat mientras el visor está abierto
}, true);
window.addEventListener('resize', () => { if (!$('#lightbox').hidden) lbFit(); });

// Ajustes → IA → «Imágenes y visión»
function renderVision(defaults) {
  const v = S.settings.vision, a = S.status?.active || {}, c = S.status?.cloud || {};
  const hybridVision = S.status?.mode === 'hybrid' && a.vision !== true && c.ok && c.vision === true;
  const card = el('div', 'card'); card.id = 'vision-card';
  card.innerHTML = `<h3>IMÁGENES Y VISIÓN</h3>
    <div class="help">Modelo activo: ${esc(a.provider || '—')} · ${esc(prettyModel(a.model))} —
      <span class="badge ${a.vision === true || hybridVision ? 'ok' : 'bad'}">${a.vision === true ? 've imágenes' : hybridVision ? `imágenes vía ${esc(c.label)}` : 'no ve imágenes'}</span>
      ${hybridVision ? `<br>En «Local primero», las imágenes se envían a ${esc(c.label)} · ${esc(prettyModel(c.model))} (con tu autorización).`
        : a.vision !== true && a.vision_reason ? `<br>${esc(a.vision_reason)}` : ''}</div>
    <div class="help" style="margin-top:6px">Las imágenes se preparan en este equipo. Si el modelo es de la nube (Gemini, OpenAI, Anthropic),
      se envían a ese proveedor para analizarlas y el chat lo indica en cada respuesta. Nunca se guardan en la memoria permanente.</div>`;
  const set = ch => setSetting({ vision: ch });
  card.appendChild(field('Calidad de las imágenes enviadas', range(60, 95, 1, v.quality, x => `${x} %`, x => set({ quality: x })),
    'Más calidad = archivos más grandes. Las capturas con texto se guardan sin pérdida cuando caben.'));
  card.appendChild(field('Resolución máxima (lado mayor)', select([[1024, '1024 px (ahorro)'], [1600, '1600 px (equilibrada)'], [2048, '2048 px (texto pequeño)'], [3072, '3072 px'], [4096, '4096 px']].map(([x, l]) => [x, l]), v.max_side,
    x => set({ max_side: +x })), 'Las imágenes más grandes se reducen (el archivo original no se modifica).'));
  card.appendChild(field('Cantidad máxima por mensaje', range(1, 10, 1, v.max_count, x => `${x}`, x => set({ max_count: x }))));
  card.appendChild(field('Tamaño máximo por archivo', select([[5, '5 MB'], [10, '10 MB'], [20, '20 MB'], [30, '30 MB'], [50, '50 MB']], v.max_file_mb, x => set({ max_file_mb: +x }))));
  card.appendChild(field('Imágenes anteriores que se reenvían', range(0, 20, 1, v.context_images, x => `${x}`, x => set({ context_images: x })),
    'Para preguntas posteriores sobre imágenes ya compartidas. Cada imagen reenviada consume tokens en cada respuesta.'));
  card.appendChild(sw('Compresión automática (recomendada: quita metadatos como la ubicación GPS)', v.auto_compress, x => set({ auto_compress: x })));
  const use = el('div', 'storage-line', 'Calculando espacio…'); use.id = 'vision-usage';
  card.appendChild(field('Imágenes almacenadas', use));
  const row = el('div', 'row');
  const gc = el('button', 'btn', 'Eliminar las que no se usan');
  gc.onclick = async () => { const r = await call('attach.gc').catch(e => (toast(e.message), null)); if (r) toast(`${r.removed} eliminadas · ${fmtBytes(r.freed)} liberados`, 3000); renderVisionUsage(); };
  const all = el('button', 'btn danger', 'Eliminar todas');
  all.onclick = async () => {
    if (!all.dataset.armed) { all.dataset.armed = '1'; all.textContent = '¿Seguro? Pulsa otra vez'; setTimeout(() => { delete all.dataset.armed; all.textContent = 'Eliminar todas'; }, 4000); return; }
    const r = await call('attach.gc', { all: true }).catch(e => (toast(e.message), null));
    if (r) toast(`${r.removed} imágenes eliminadas.${r.protected ? ` ${r.protected} protegidas por borradores o solicitudes.` : ' Los mensajes se conservan.'}`, 3500);
    delete all.dataset.armed; all.textContent = 'Eliminar todas'; renderVisionUsage(); if (S.cur) openConv(S.cur).catch(() => {});
  };
  row.append(gc, all); card.appendChild(row);
  const auth = el('div', 'auth-list', 'Cargando…'); auth.id = 'vision-auth';
  card.appendChild(field('Destinos autorizados para recibir imágenes', auth,
    '«Permitir siempre» guarda proveedor, endpoint y modelo. Si cambias cualquiera de ellos, se vuelve a preguntar. '
    + 'Guardar información de imágenes en la memoria permanente se autoriza aparte, en cada propuesta.'));
  renderVisionAuth();
  if (defaults) {
    const rs = el('button', 'btn', 'Restaurar valores predeterminados'); rs.style.marginTop = '8px';
    rs.onclick = () => setSetting({ vision: defaults }, 'Valores de imágenes restaurados').then(renderAI);
    card.appendChild(rs);
  }
  renderVisionUsage();
  return card;
}
async function renderVisionAuth() {
  const list = await call('vision.auth.list').catch(() => null);
  const box = document.getElementById('vision-auth'); if (!box) return;     // la tarjeta ya está en la página
  box.innerHTML = '';
  if (!list) { box.textContent = 'No se pudieron leer las autorizaciones'; return; }
  if (!list.length) { box.appendChild(el('div', 'storage-line', 'Ninguno: se preguntará antes de enviar imágenes a la nube.')); return; }
  for (const a of list) {
    const r = el('div', 'row auth-row');
    const t = el('div', 'storage-line', `${esc(a.label)}<br><small>desde ${new Date(a.granted * 1000).toLocaleString('es-MX')}</small>`);
    t.style.flex = '1';
    const b = el('button', 'btn danger', 'Revocar'); b.style.flex = '0';
    b.onclick = async () => { await call('vision.auth.revoke', { dest: a.id }).catch(e => toast(e.message)); toast('Autorización revocada'); renderVisionAuth(); };
    r.append(t, b); box.appendChild(r);
  }
  if (list.length > 1) {
    const all = el('button', 'btn', 'Revocar todas');
    all.onclick = async () => { await call('vision.auth.revoke').catch(e => toast(e.message)); toast('Autorizaciones revocadas'); renderVisionAuth(); };
    box.appendChild(all);
  }
}
async function renderVisionUsage() {
  const u = await call('attach.usage').catch(() => null), n = document.getElementById('vision-usage');
  if (u && n) n.textContent = `${u.count} ${u.count === 1 ? 'imagen' : 'imágenes'} · ${fmtBytes(u.bytes)} en ${u.dir}`;
}
