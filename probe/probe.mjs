// Plays a Podbay episode in WebKit (iPhone size) with different sets of the app's
// injected scripts, and logs whether Podbay's on-screen time keeps moving.
import { webkit, devices } from 'playwright';
import fs from 'fs';

const EPISODE = 'https://podbay.fm/p/the-daily/e/1796464800';
const js = n => fs.readFileSync(`probe/js/${n}.js`, 'utf8');
const bridge = `window.webkit = { messageHandlers: { podbay: { postMessage: function (m) { console.log('MSG ' + JSON.stringify(m)); } } } };`;
const scenarios = {
  none: [],
  keepPosition: ['keepPosition'],
  all: ['appFeel', 'keepPosition', 'navBridge'],
};

const readState = () => {
  const m = document.querySelector('audio, video');
  const times = [];
  const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
  while (walker.nextNode()) {
    const t = walker.currentNode.textContent.trim();
    if (/^-?\d{1,2}(:\d\d){1,2}$/.test(t)) times.push(t);
  }
  return {
    path: location.pathname,
    audio: m ? { t: +m.currentTime.toFixed(1), paused: m.paused, ready: m.readyState, err: m.error && m.error.code } : null,
    uiTimes: times.slice(0, 6).join(' '),
  };
};

const browser = await webkit.launch();
for (const [name, list] of Object.entries(scenarios)) {
  const context = await browser.newContext({ ...devices['iPhone 15'] });
  const page = await context.newPage();
  const msgs = [];
  page.on('console', m => { if (m.text().startsWith('MSG')) msgs.push(m.text().slice(4)); });
  page.on('pageerror', e => console.log(`[${name}] PAGE ERROR: ${e.message}`));
  await page.addInitScript(bridge);
  for (const n of list) {
    // appFeel/keepPosition run at document start in the app; navBridge after load.
    if (n === 'navBridge') await page.addInitScript(`window.addEventListener('DOMContentLoaded', function () { ${js(n)} });`);
    else await page.addInitScript(js(n));
  }
  try {
    await page.goto(EPISODE, { waitUntil: 'domcontentloaded', timeout: 45000 });
    await page.waitForTimeout(4000);
    const sample = async (label, n) => {
      const out = [];
      for (let i = 0; i < n; i++) { await page.waitForTimeout(3000); out.push(await page.evaluate(readState)); }
      console.log(`  -- ${label}`);
      out.forEach((st, i) => console.log(`    +${(i + 1) * 3}s audio=${JSON.stringify(st.audio)} ui=[${st.uiTimes}]`));
    };
    console.log(`\n=== ${name} (${list.join(', ') || 'no scripts'}) ===`);
    await page.getByRole('button', { name: 'Play episode' }).first().click({ timeout: 15000 });
    await sample('first play', 3);
    // Like reopening the app: reload the page, then press play again.
    await page.reload({ waitUntil: 'domcontentloaded' });
    await page.waitForTimeout(5000);
    console.log(`  -- after reload (before play): ${JSON.stringify(await page.evaluate(readState))}`);
    const buttons = await page.evaluate(() => Array.from(document.querySelectorAll('button')).map(b => (b.getAttribute('aria-label') || b.textContent || '').trim()).filter(Boolean).slice(0, 15).join(' | '));
    console.log(`  buttons: ${buttons}`);
    const again = page.getByRole('button', { name: /^(Play episode|Play|Resume)$/ }).first();
    await again.click({ timeout: 15000 });
    await sample('second play', 4);
    console.log(`  messages: ${msgs.slice(-6).join(' | ')}`);
  } catch (e) {
    console.log(`\n=== ${name} FAILED: ${e.message.split('\n')[0]}`);
  }
  await context.close();
}
await browser.close();
