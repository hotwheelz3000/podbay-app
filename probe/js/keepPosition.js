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