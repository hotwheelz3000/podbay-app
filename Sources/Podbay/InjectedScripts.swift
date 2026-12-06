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
        if (!document.documentElement || document.getElementById('podbay-app-style')) return;
        const style = document.createElement('style');
        style.id = 'podbay-app-style';
        style.textContent = css;
        (document.head || document.documentElement).appendChild(style);
      }

      function lockZoom() {
        if (!document.documentElement) return;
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

    /// Runs before the page's own scripts. Remembers where the playing episode is, and
    /// after a reload puts it back there if it starts again from 0:00 (the site restores
    /// its player's time on screen but the audio can start from the beginning).
    /// Also tells the app whether something is playing.
    static let keepPosition = #"""
    (function () {
      if (window.__podbayAppPosition) return;
      window.__podbayAppPosition = true;
      const KEY = 'podbayAppPosition';
      const MAX_AGE = 6 * 60 * 60 * 1000;

      function srcOf(m) { return m.currentSrc || m.src || ''; }
      function read() {
        try { return JSON.parse(localStorage.getItem(KEY) || 'null'); } catch (e) { return null; }
      }
      function save(m) {
        const src = srcOf(m);
        if (!src) return;
        try { localStorage.setItem(KEY, JSON.stringify({ src: src, t: m.currentTime, at: Date.now() })); } catch (e) {}
      }
      function post(playing) {
        try { window.webkit.messageHandlers.podbay.postMessage({ type: 'playing', value: playing }); } catch (e) {}
      }
      function anyPlaying() {
        return watched.some(function (m) { return !m.paused && !m.ended; });
      }

      // Put the episode back where it was, once per episode load, only when it has
      // started over from the beginning. Until this has run for an episode, nothing is
      // saved for it, so a fresh start at 0:00 can't overwrite the real position.
      function restore(m) {
        const src = srcOf(m);
        if (!src || m.__podbayRestoredFor === src || m.readyState < 1) return;
        const saved = read();
        if (saved && saved.src === src && Date.now() - saved.at <= MAX_AGE && saved.t > 5 && m.currentTime < 3) {
          try { m.currentTime = saved.t; } catch (e) {}
        }
        m.__podbayRestoredFor = src;
      }
      function ready(m) { return m.__podbayRestoredFor === srcOf(m); }

      const watched = [];
      window.__podbayAppMedia = watched;
      let lastSave = 0;
      function watch(m) {
        if (!m || m.__podbayWatched) return;
        m.__podbayWatched = true;
        watched.push(m);
        m.addEventListener('loadedmetadata', function () { restore(m); });
        m.addEventListener('playing', function () { restore(m); post(true); });
        m.addEventListener('pause', function () { if (ready(m)) save(m); post(anyPlaying()); });
        m.addEventListener('ended', function () { post(anyPlaying()); });
        // A seek you make yourself (even back to the start) is what gets remembered.
        m.addEventListener('seeked', function () { if (ready(m)) save(m); });
        m.addEventListener('timeupdate', function () {
          const now = Date.now();
          if (now - lastSave < 1000 || m.paused || !ready(m)) return;
          lastSave = now;
          save(m);
        });
        m.addEventListener('emptied', function () { m.__podbayRestoredFor = null; });
      }

      const play = HTMLMediaElement.prototype.play;
      HTMLMediaElement.prototype.play = function () {
        watch(this);
        restore(this);
        return play.apply(this, arguments);
      };
      document.addEventListener('play', function (e) { watch(e.target); }, true);
      document.addEventListener('loadedmetadata', function (e) { watch(e.target); restore(e.target); }, true);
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

    /// Opens a Podbay page the way the site itself does, so the page changes without
    /// reloading and the player keeps going:
    /// 1. Podbay's own page switcher (its Next.js router), when the page exposes it.
    /// 2. Otherwise a click on the site's real link for that page. A hidden link is shown
    ///    for the click and hidden again, since iPhone ignores clicks on hidden links.
    /// 3. If the page still hasn't changed shortly after, a normal page load, so a tap
    ///    never does nothing.
    static func navigate(to path: String) -> String {
        let safe = path.replacingOccurrences(of: "\\", with: "").replacingOccurrences(of: "'", with: "")
        return #"""
        (function () {
          const want = new URL('\#(safe)', location.href);
          const key = want.pathname + want.search;
          const here = function () { return location.pathname + location.search; };
          if (here() === key) return;

          function viaRouter() {
            try {
              const router = window.next && window.next.router;
              if (router && typeof router.push === 'function') {
                router.push(key);
                return true;
              }
            } catch (e) {}
            return false;
          }

          function viaLink() {
            for (const a of document.querySelectorAll('a[href]')) {
              let url;
              try { url = new URL(a.getAttribute('href'), location.href); } catch (e) { continue; }
              if (url.origin !== location.origin || url.pathname + url.search !== key) continue;
              const hidden = [];
              for (let el = a; el && el !== document.body; el = el.parentElement) {
                if (el.classList && el.classList.contains('podbay-app-hidden')) {
                  el.classList.remove('podbay-app-hidden');
                  hidden.push(el);
                }
              }
              try {
                a.dispatchEvent(new MouseEvent('click', { bubbles: true, cancelable: true, view: window, button: 0 }));
              } finally {
                setTimeout(function () {
                  hidden.forEach(function (el) { el.classList.add('podbay-app-hidden'); });
                }, 0);
              }
              return true;
            }
            return false;
          }

          // Podbay may fetch the new page's data before its address changes, so a page
          // change that has started counts; only a tap that started nothing falls back.
          let started = false;
          try {
            const events = window.next && window.next.router && window.next.router.events;
            if (events && typeof events.on === 'function') {
              const mark = function () { started = true; events.off('routeChangeStart', mark); };
              events.on('routeChangeStart', mark);
            }
          } catch (e) {}
          const usedRouter = viaRouter();
          if (!usedRouter) viaLink();
          setTimeout(function () {
            if (here() !== key && !started) location.assign(want.href);
          }, usedRouter ? 1200 : 2500);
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

    /// Tells the app whether anything is playing right now (asked when you come back).
    static let checkPlaying = #"""
    (function () {
      const media = Array.from(document.querySelectorAll('audio, video')).concat(window.__podbayAppMedia || []);
      const playing = media.some(function (m) { return !m.paused && !m.ended; });
      try { window.webkit.messageHandlers.podbay.postMessage({ type: 'resume-check', value: playing }); } catch (e) {}
    })();
    """#

    static let scrollToTop = "window.scrollTo({ top: 0, behavior: 'smooth' });"
}
