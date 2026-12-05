/// JavaScript added to every Podbay page.
enum InjectedScripts {
    /// Runs before the page's own scripts: app-like touch behavior and no zoom.
    static let appFeel = #"""
    (function () {
      const css = [
        'html { -webkit-text-size-adjust: 100%; }',
        '* { -webkit-tap-highlight-color: transparent; -webkit-touch-callout: none; }',
        'html, body { overscroll-behavior: none; -webkit-user-select: none; user-select: none; }',
        'input, textarea, [contenteditable], [contenteditable] * { -webkit-user-select: text; user-select: text; -webkit-touch-callout: default; }',
        '.podbay-app-hidden { display: none !important; }'
      ].join('\n');

      function addStyle() {
        if (document.getElementById('podbay-app-style')) return;
        const style = document.createElement('style');
        style.id = 'podbay-app-style';
        style.textContent = css;
        (document.head || document.documentElement).appendChild(style);
      }

      function lockZoom() {
        const want = 'width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no';
        let meta = document.querySelector('meta[name="viewport"]');
        if (!meta) {
          meta = document.createElement('meta');
          meta.name = 'viewport';
          (document.head || document.documentElement).appendChild(meta);
        }
        if (meta.content !== want) meta.content = want;
      }

      function apply() { addStyle(); lockZoom(); }
      apply();
      document.addEventListener('DOMContentLoaded', apply);
      document.addEventListener('gesturestart', function (e) { e.preventDefault(); }, { passive: false });
    })();
    """#

    /// Runs after the page loads: sends the site's nav bar links to the app (which shows
    /// them as native tabs), hides them on the page, and reports the page color.
    /// Re-runs when the page changes, since the site moves between pages without reloading.
    static let navBridge = #"""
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
    """#

    /// Opens a Podbay page the way the site itself does: by clicking the site's own
    /// (hidden) link for it, so the page changes without reloading and the player keeps
    /// going. Only when the page has no such link does it load the page outright.
    static func navigate(to path: String) -> String {
        let safe = path.replacingOccurrences(of: "\\", with: "").replacingOccurrences(of: "'", with: "")
        return #"""
        (function () {
          const want = new URL('\#(safe)', location.href);
          const key = want.pathname + want.search;
          for (const a of document.querySelectorAll('a[href]')) {
            let url;
            try { url = new URL(a.getAttribute('href'), location.href); } catch (e) { continue; }
            if (url.origin === location.origin && url.pathname + url.search === key) {
              a.click();
              return;
            }
          }
          location.href = want.href;
        })();
        """#
    }

    /// Focuses the site's search box, or opens the search page when there isn't one.
    static func focusSearch(fallbackPath: String) -> String {
        #"""
        (function () {
          const input = document.querySelector('input[type="search"], input[name*="search" i], input[placeholder*="search" i], input[aria-label*="search" i]');
          if (input) {
            input.scrollIntoView({ block: 'center' });
            input.focus();
          } else {
            \#(navigate(to: fallbackPath))
          }
        })();
        """#
    }

    static let scrollToTop = "window.scrollTo({ top: 0, behavior: 'smooth' });"
}
