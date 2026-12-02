/* Help: the search box. Loads help/search.json the first time you use it and lists the matching parts. */
(() => {
  'use strict';
  const box = document.querySelector('.search');
  const input = document.getElementById('help-search');
  const list = document.getElementById('help-search-results');
  const status = document.getElementById('help-search-status');
  if (!box || !input || !list) return;

  const root = document.documentElement.dataset.helpRoot || '';
  const fold = (s) => s.normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase();
  let entries = null;
  let loading = null;

  const load = () => loading ??= fetch(`${root}search.json`)
    .then((r) => (r.ok ? r.json() : Promise.reject(new Error(r.status))))
    .then((data) => {
      entries = data.map((e) => ({ ...e, title: fold(e.t), where: fold(e.p), text: fold(e.x) }));
    })
    .catch(() => { loading = null; });

  // Every word has to appear somewhere; a word in the heading counts most.
  const find = (query) => {
    const words = fold(query).split(/\s+/).filter(Boolean);
    if (!words.length || !entries) return [];
    return entries
      .map((e) => {
        let score = 0;
        for (const w of words) {
          if (e.title.includes(w)) score += 4;
          else if (e.where.includes(w)) score += 2;
          else if (e.text.includes(w)) score += 1;
          else return null;
        }
        return { e, score };
      })
      .filter(Boolean)
      .sort((a, b) => b.score - a.score)
      .slice(0, 8)
      .map(({ e }) => e);
  };

  const item = (e) => {
    const li = document.createElement('li');
    const a = document.createElement('a');
    a.href = root + e.u;
    const title = document.createElement('strong');
    title.textContent = e.t;
    const where = document.createElement('span');
    where.textContent = e.p;
    a.append(title, where);
    li.append(a);
    return li;
  };

  const render = () => {
    const query = input.value.trim();
    if (!query) { close(); return; }
    if (!entries) { load().then(() => { if (entries) render(); }); return; }
    const found = find(query);
    if (found.length) {
      list.replaceChildren(...found.map(item));
    } else {
      const li = document.createElement('li');
      li.className = 'search-empty';
      li.append('No matches. Try other words, or ');
      const report = document.createElement('a');
      report.className = 'text-link';
      report.href = `${root}privacy-and-support/report/`;
      report.textContent = 'report a problem';
      li.append(report, '.');
      list.replaceChildren(li);
    }
    list.hidden = false;
    input.setAttribute('aria-expanded', 'true');
    status.textContent = found.length ? `${found.length} result${found.length === 1 ? '' : 's'}` : 'No results';
  };

  const close = () => {
    list.hidden = true;
    input.setAttribute('aria-expanded', 'false');
    status.textContent = '';
  };

  const links = () => Array.from(list.querySelectorAll('a'));

  input.addEventListener('focus', load, { once: true });
  input.addEventListener('input', render);
  input.addEventListener('keydown', (event) => {
    if (event.key === 'ArrowDown' && !list.hidden) {
      event.preventDefault();
      links()[0]?.focus();
    } else if (event.key === 'Enter') {
      const first = links()[0];
      if (first && !list.hidden) { event.preventDefault(); first.click(); }
    } else if (event.key === 'Escape') {
      if (input.value) { input.value = ''; close(); } else input.blur();
    }
  });

  list.addEventListener('keydown', (event) => {
    const all = links();
    const at = all.indexOf(document.activeElement);
    if (event.key === 'ArrowDown') {
      event.preventDefault();
      all[Math.min(at + 1, all.length - 1)]?.focus();
    } else if (event.key === 'ArrowUp') {
      event.preventDefault();
      (at > 0 ? all[at - 1] : input).focus();
    } else if (event.key === 'Escape') {
      input.focus();
      close();
    }
  });

  // Click or tab away and the list closes.
  box.addEventListener('focusout', (event) => {
    if (!box.contains(event.relatedTarget)) close();
  });
  input.addEventListener('click', () => { if (input.value.trim()) render(); });
})();
