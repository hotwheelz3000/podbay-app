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