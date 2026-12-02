// Markdown seguro y sin dependencias: primero se escapa TODO el HTML; después se aplican solo las construcciones
// permitidas. Los enlaces se limitan a http(s)/mailto y se abren fuera (navegador) solo con un clic del usuario.
'use strict';
(function () {
  const esc = s => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;').replace(/'/g, '&#39;');

  function inline(s) {
    const codes = [], links = [];
    const link = (label, url) => {
      links.push([label, url]);
      return `\u0001${links.length - 1}\u0001`;
    };
    s = s.replace(/`([^`\n]+)`/g, (_, c) => { codes.push(c); return `\u0000${codes.length - 1}\u0000`; });
    s = s.replace(/\[([^\]\n]{1,200})\]\(((?:https?:\/\/|mailto:)[^\s)]{1,500})\)/g,
      (_, t, u) => link(t, u));
    s = s.replace(/(^|[\s(])((?:https?:\/\/)[^\s<)]{3,300})/g, (_, p, u) => p + link(u, u));
    s = s.replace(/\*\*(?=\S)([^*\n]+?)\*\*/g, '<strong>$1</strong>');
    s = s.replace(/__(?=\S)([^_\n]+?)__/g, '<strong>$1</strong>');
    s = s.replace(/(^|[^*\w])\*(?=\S)([^*\n]+?)\*(?!\w)/g, '$1<em>$2</em>');
    s = s.replace(/(^|[^_\w])_(?=\S)([^_\n]+?)_(?!\w)/g, '$1<em>$2</em>');
    s = s.replace(/~~(?=\S)([^~\n]+?)~~/g, '<del>$1</del>');
    const restoreCode = text => text.replace(/\u0000(\d+)\u0000/g, (_, i) => `<code>${codes[+i]}</code>`);
    return restoreCode(s).replace(/\u0001(\d+)\u0001/g, (_, i) => {
      const [label, url] = links[+i];
      if (url.includes('\u0000')) return restoreCode(label);
      return `<a data-href="${url}" title="${url}">${restoreCode(label)}</a>`;
    });
  }

  function table(lines) {
    const cells = l => l.replace(/^\s*\|/, '').replace(/\|\s*$/, '').split('|').map(c => inline(c.trim()));
    const head = cells(lines[0]);
    const rows = lines.slice(2).map(cells);
    return '<table><thead><tr>' + head.map(c => `<th>${c}</th>`).join('') + '</tr></thead><tbody>' +
      rows.map(r => '<tr>' + r.map(c => `<td>${c}</td>`).join('') + '</tr>').join('') + '</tbody></table>';
  }

  function render(src, streaming) {
    const lines = esc(src.replace(/[\u0000\u0001]/g, '').replace(/\r\n?/g, '\n')).split('\n');
    const out = [];
    let i = 0, para = [];
    const flush = () => { if (para.length) { out.push('<p>' + inline(para.join('<br>')) + '</p>'); para = []; } };
    while (i < lines.length) {
      const l = lines[i];
      const fence = l.match(/^\s*```\s*([\w+#.-]*)\s*$/);
      if (fence) {
        flush();
        const lang = fence[1] || 'texto';
        const body = [];
        i++;
        while (i < lines.length && !/^\s*```\s*$/.test(lines[i])) body.push(lines[i++]);
        i++;
        out.push(`<div class="codeblock"><div class="bar"><span>${lang}</span><button class="mini-btn" data-copy-code>copiar</button></div><pre><code>${body.join('\n')}</code></pre></div>`);
        continue;
      }
      if (/^\s*$/.test(l)) { flush(); i++; continue; }
      const h = l.match(/^(#{1,3})\s+(.+)$/);
      if (h) { flush(); out.push(`<h${h[1].length}>${inline(h[2])}</h${h[1].length}>`); i++; continue; }
      if (/^\s*(-{3,}|\*{3,}|_{3,})\s*$/.test(l)) { flush(); out.push('<hr>'); i++; continue; }
      if (/^\s*&gt;/.test(l)) {
        flush();
        const q = [];
        while (i < lines.length && /^\s*&gt;/.test(lines[i])) q.push(lines[i++].replace(/^\s*&gt;\s?/, ''));
        out.push('<blockquote>' + inline(q.join('<br>')) + '</blockquote>');
        continue;
      }
      if (/^\s*\|.*\|\s*$/.test(l) && i + 1 < lines.length && /^\s*\|?\s*:?-{2,}/.test(lines[i + 1])) {
        flush();
        const t = [];
        while (i < lines.length && /^\s*\|.*\|\s*$/.test(lines[i])) t.push(lines[i++]);
        out.push(table(t));
        continue;
      }
      const ul = l.match(/^\s*[-*+]\s+(.*)$/), ol = l.match(/^\s*(\d{1,3})[.)]\s+(.*)$/);
      if (ul || ol) {
        flush();
        const tag = ul ? 'ul' : 'ol';
        const re = ul ? /^\s*[-*+]\s+(.*)$/ : /^\s*\d{1,3}[.)]\s+(.*)$/;
        const items = [];
        const start = ol ? +ol[1] : 1;
        while (i < lines.length && re.test(lines[i])) {
          let item = lines[i].match(re)[1];
          i++;
          while (i < lines.length && /^\s{2,}\S/.test(lines[i]) && !re.test(lines[i])) item += '<br>' + lines[i++].trim();
          items.push(`<li>${inline(item)}</li>`);
        }
        out.push(`<${tag}${tag === 'ol' && start !== 1 ? ` start="${start}"` : ''}>${items.join('')}</${tag}>`);
        continue;
      }
      para.push(l);
      i++;
    }
    flush();
    return out.join('');
  }
  window.md = { render, esc };
})();
