(function () {
  const media = Array.from(document.querySelectorAll('audio, video')).concat(window.__podbayAppMedia || []);
  const playing = media.some(function (m) { return !m.paused && !m.ended; });
  try { window.webkit.messageHandlers.podbay.postMessage({ type: 'resume-check', value: playing }); } catch (e) {}
})();