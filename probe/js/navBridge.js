(function () {
  if (window.__podbayAppBridge) return;
  window.__podbayAppBridge = true;

  function post(message) {
    try { window.webkit.messageHandlers.podbay.postMessage(message); } catch (e) {}
  }

  function labelOf(a) {
    let text = a.getAttribute('aria-label') || a.getAttribute('title') || a.textContent || '';
    if (!text.trim()) {
      const img = a.querySelector('img[alt]');
      if (img) text = img.getAttribute('alt');
    }
    return text.replace(/\s+/g, ' ').trim();
  }

  function findNav() {
    const boxes = document.querySelectorAll('header nav, nav, [role="navigation"], header');
    for (const box of boxes) {
      const links = [];
      const seen = new Set();
      for (const a of box.querySelectorAll('a[href]')) {
        let url;
        try { url = new URL(a.getAttribute('href'), location.href); } catch (e) { continue; }
        if (url.origin !== location.origin) continue;
        const path = url.pathname + url.search;
        let title = labelOf(a);
        if (url.pathname === '/') title = 'Home';
        if (!title || title.length > 24 || seen.has(path)) continue;
        seen.add(path);
        links.push({ title: title, path: path, el: a });
      }
      if (links.length >= 2) return { box: box, links: links };
    }
    return null;
  }

  let lastSent = '';
  function sync() {
    const nav = findNav();
    if (nav) {
      // Keep the site's search box and buttons usable: hide the whole bar only when
      // it holds nothing but links.
      if (nav.box.querySelector('input, textarea, select, button')) {
        nav.links.forEach(function (l) { l.el.classList.add('podbay-app-hidden'); });
      } else {
        nav.box.classList.add('podbay-app-hidden');
      }
      const links = nav.links.map(function (l) { return { title: l.title, path: l.path }; });
      const json = JSON.stringify(links);
      if (json !== lastSent) {
        lastSent = json;
        post({ type: 'nav', links: links });
      }
    }
    const body = document.body;
    if (body) {
      let color = getComputedStyle(body).backgroundColor;
      if (!color || color === 'transparent' || color === 'rgba(0, 0, 0, 0)') {
        color = getComputedStyle(document.documentElement).backgroundColor;
      }
      post({ type: 'color', value: color || '' });
    }
  }

  let timer = null;
  function schedule() {
    if (timer) return;
    timer = setTimeout(function () { timer = null; sync(); }, 250);
  }

  sync();
  new MutationObserver(schedule).observe(document.documentElement, { childList: true, subtree: true });
  window.addEventListener('popstate', schedule);
})();