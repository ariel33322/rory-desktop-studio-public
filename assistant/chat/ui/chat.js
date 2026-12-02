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
  hide() { document.body.classList.remove('shown'); },
  core(state) { S.coreUp = state; if (state) boot(); else setStatus('sin núcleo', 'error'); },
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
  if (S.booted) { refreshStatus(); return; }
  S.booted = true;
  try {
    const st = await call('settings.get');
    applySettings(st.settings); S.catalog = st.catalog; S.secrets = st.secrets; S.secretsStore = st.secrets_store;
    S.convs = await call('conv.list');
    renderConvs();
    if (S.convs.length) await openConv(S.convs[0].id); else renderLog();
    refreshStatus();
    renderVoice(await call('voice.status'));
    const p = await call('persona.get'); S.persona = p; $('#pname').textContent = p.profile.nombre.toUpperCase();
  } catch (e) { toast('No se pudo cargar: ' + e.message, 4000); S.booted = false; }
}

function applySettings(s) {
  S.settings = s;
  renderVoice();
  document.documentElement.style.setProperty('--alpha', s.chat.opacity);
  $('#fmem').textContent = s.memory.enabled ? (s.memory.capture === 'off' ? 'memoria: solo lectura' : 'memoria activa') : 'memoria desactivada';
}

async function refreshStatus() {
  try { S.status = await call('provider.status'); renderStatus(); } catch (_) { setStatus('sin núcleo', 'error'); }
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
  $('.status-line').title = `Modo: ${({ auto: 'automático', local: 'solo local', cloud: 'solo nube' })[st.mode]}\n` +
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
    case 'msg.new': {
      const m = ev.msg;
      if (m.conv_id !== S.cur) { bumpConv(m.conv_id); break; }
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
    case 'settings.updated': applySettings(ev.settings); break;
    case 'provider': S.status = ev.status; renderStatus(); break;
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
  renderLog(); renderConvs(); updateComposer();
  $('#input').focus();
}

// solo diagnóstico (RORY_CHAT_DEBUG): el host carga index.html#debug y puede pedir enviar textos de prueba
window.roryDebugSend = text => {
  if (location.hash !== '#debug') return;
  if (text.startsWith('!click ')) { const e = document.querySelector(text.slice(7)); if (e) e.click(); return; }
  $('#input').value = text; sendMessage();
};

async function sendMessage() {
  const ta = $('#input');
  const text = ta.value.trim();
  if (!text || S.generating) return;
  ta.value = ''; autosize();
  S.stick = true;
  try {
    const r = await call('chat.send', { conv: S.cur, text });
    if (S.cur !== r.conv) {
      S.cur = r.conv;
      const c = await call('conv.get', { conv: r.conv });
      S.curConv = c.conv; $('#ctitle').textContent = c.conv.title;
      for (const m of c.messages) if (!S.msgs.has(m.id)) { S.msgs.set(m.id, m); S.order.push(m.id); }
      S.order.sort((a, b) => a - b);
      const last = c.messages[c.messages.length - 1];
      if (last && last.role === 'assistant' && last.status === 'streaming') S.generating = last.id;
      renderLog(); updateComposer();
    }
  } catch (e) { toast(e.message, 3500); ta.value = text; autosize(); }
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
    log.innerHTML = `<div class="empty"><div class="big">«Habla, mortal. Te escucho.»</div>
      <div class="hint">${esc(name)} conversa contigo aunque no haya conexión.<br>
      ${sc ? `Abre y cierra este chat con <kbd>${esc(sc)}</kbd> o con clic derecho sobre ${esc(name)}.` : ''}</div></div>`;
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
    node.innerHTML = `<div class="body">${esc(m.content)}</div>
      <div class="meta"><span class="acts"><button class="mini-btn" data-act="copy">copiar</button></span></div>`;
    return;
  }
  const streaming = m.status === 'streaming';
  const meta = m.meta || {};
  node.classList.toggle('error', m.status === 'error');
  let body;
  if (streaming && !m.content) {
    const loading = meta.via === 'local' && S.status?.local?.engine_state?.state === 'cargando';
    body = `<span class="thinking"><i></i><i></i><i></i>&nbsp;${loading ? 'despertando su mente local…' : 'Rory medita…'}</span>`;
  } else {
    body = window.md.render(m.content || '') + (streaming ? '<span class="caret"></span>' : '');
  }
  let note = '';
  if (m.status === 'stopped') note = `<div class="state-note">${esc(meta.stop_reason || 'Respuesta detenida')}</div>`;
  if (m.status === 'interrupted') note = '<div class="state-note">— respuesta interrumpida (cierre inesperado)</div>';
  if (m.status === 'error') note = `<div class="err">${esc(meta.error || 'Error al generar la respuesta')}</div>`;
  const via = meta.via ? `<b>${esc(meta.via)}</b> · ${esc(prettyModel(meta.model))}${meta.ms ? ' · ' + fmtMs(meta.ms) : ''}` : '';
  const fb = meta.fallback ? `<div class="state-note">Respaldo local · ${esc(meta.fallback)}</div>` : '';
  const isLast = node.dataset.last === '1';
  const acts = streaming ? '' : `<span class="acts"><button class="mini-btn" data-act="copy">copiar</button>${isLast ? '<button class="mini-btn" data-act="regen">regenerar</button>' : ''}</span>`;
  const props = S.proposals.get(m.id);
  const chips = (props || []).map((p, i) => `<div class="chip" data-prop="${i}"><span class="k">¿Recordar? · ${esc(p.kind)}</span>
     <span class="txt">${esc(p.content)}</span><button class="btn primary" data-act="mem-yes">Recordar</button>
     <button class="btn" data-act="mem-no">Descartar</button></div>`).join('');
  node.innerHTML = `<div class="who">${esc((S.persona?.profile?.nombre || 'Rory').split(' ')[0].toUpperCase())}</div>
    <div class="body">${body}</div>${note}${fb}${chips}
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
  const b = e.target.closest('[data-act]'); if (!b) return;
  const node = b.closest('.msg'); const id = +node.dataset.id; const m = S.msgs.get(id);
  if (b.dataset.act === 'copy') { post({ t: 'win', op: 'copy', text: m.content }); toast('Mensaje copiado'); }
  if (b.dataset.act === 'regen') regenerate();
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
const DEVICE_LABEL = { cpu: 'CPU (Core i5-7200U)', 'vulkan:1': 'NVIDIA 940MX (Vulkan)', 'vulkan:0': 'Intel HD 620 (Vulkan)' };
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

  p.appendChild(field('Modo', seg([['auto', 'Automático'], ['local', 'Solo local'], ['cloud', 'Solo nube']], s.mode, v => setSetting({ ai: { mode: v } }).then(renderAI)),
    'Automático: usa la nube si hay clave y conexión; si no, el modelo local. Solo local funciona sin Internet.'));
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
      'La NVIDIA calcula mientras la Intel dibuja a Rory: es la opción que menos afecta a la fluidez del avatar.'));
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
  loc.appendChild(sw('Precargar al abrir el chat', L.preload_on_chat_open, v => setSetting({ ai: { local: { preload_on_chat_open: v } } })));
  p.appendChild(loc);

  const gen = el('div', 'card'); gen.innerHTML = '<h3>GENERACIÓN</h3>';
  gen.appendChild(field('Creatividad (temperatura)', range(0, 1.2, 0.05, s.temperature, v => v.toFixed(2), v => setSetting({ ai: { temperature: v } }))));
  gen.appendChild(field('Longitud máxima', range(128, 2048, 64, s.max_tokens, v => `${v} tok`, v => setSetting({ ai: { max_tokens: v } }))));
  p.appendChild(gen);
}

// ── personalidad ───────────────────────────────────────────────────────────
async function renderPersona() {
  const p = $('#p-persona'); p.innerHTML = '';
  const r = await call('persona.get'); S.persona = r;
  const prof = { ...r.profile };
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
  const pos = el('div', 'row');
  for (const [k, l] of [['avatar', 'Junto a Rory'], ['bottom-right', 'Abajo der.'], ['bottom-left', 'Abajo izq.'], ['center', 'Centro']]) {
    const b = el('button', 'btn', l); b.onclick = () => post({ t: 'win', op: 'place', where: k }); pos.appendChild(b);
  }
  p.appendChild(field('Posición', pos, 'También puedes arrastrar la cabecera y cambiar el tamaño desde las esquinas.'));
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
    if (document.querySelector('.drawer.on')) closeDrawers(); else post({ t: 'win', op: 'hide' });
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
    field('Motor', select([['piper', 'Piper / Supertonic'], ['espeak', 'eSpeak NG']], cfg.engine, v => set('engine', v, true))),
  );
  if (cfg.engine === 'piper') {
    const voices = catalog.voices.map(([id, label, installed]) => [id, installed ? label : label + ' (no instalada)']);
    p.append(field('Voz', select(voices, cfg.voice, v => set('voice', v)),
      'Escucha cada voz con «Probar voz» y elige la definitiva.'));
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
  const idIn = el('input', 'inp'); idIn.value = vid; idIn.placeholder = 'ID de voz (p. ej. de «Rory Mercury Español Latino»)'; idIn.spellcheck = false;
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
