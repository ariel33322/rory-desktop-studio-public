// errores de la página → registro del host (chat.log); sin esto un fallo de JS deja la ventana invisible
window.addEventListener('error', e => { try { window.webkit.messageHandlers.chat.postMessage(JSON.stringify({ t: 'win', op: 'log', text: `${e.message} @ ${(e.filename || '').split('/').pop()}:${e.lineno}` })); } catch (_) {} });
window.addEventListener('unhandledrejection', e => { try { window.webkit.messageHandlers.chat.postMessage(JSON.stringify({ t: 'win', op: 'log', text: 'promesa: ' + (e.reason && e.reason.message || e.reason) })); } catch (_) {} });

if (location.hash === '#debug') setTimeout(() => {
  const f = document.querySelector('#frame'), cs = f && getComputedStyle(f), b = getComputedStyle(document.body);
  const r = f && f.getBoundingClientRect();
  window.webkit.messageHandlers.chat.postMessage(JSON.stringify({ t: 'win', op: 'log', text: JSON.stringify({
    cls: document.body.className, vw: innerWidth, vh: innerHeight, frame: r && [r.x, r.y, r.width, r.height],
    op: cs && cs.opacity, bg: cs && cs.backgroundColor, bgi: cs && cs.backgroundImage.slice(0, 80), color: b.color, font: b.fontFamily,
    sheets: document.styleSheets.length, rules: document.styleSheets[0] && document.styleSheets[0].cssRules.length }) }));
}, 2500);
