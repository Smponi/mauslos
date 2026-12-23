// A headless Chromium driven over the DevTools protocol with nothing but Node (≥ 22: WebSocket and fetch built in).
// Used by scripts/stills.mjs. $CHROME, Chrome for Testing (Playwright cache) or Google Chrome.
import { spawn } from 'node:child_process';
import { existsSync, mkdtempSync, readdirSync, rmSync } from 'node:fs';
import { homedir, tmpdir } from 'node:os';
import { join } from 'node:path';

function findChrome() {
  if (process.env.CHROME) return process.env.CHROME;
  const cache = join(homedir(), 'Library/Caches/ms-playwright');
  const app = 'chrome-mac-arm64/Google Chrome for Testing.app/Contents/MacOS/Google Chrome for Testing';
  const found = existsSync(cache) ? readdirSync(cache).filter((d) => /^chromium-\d+$/.test(d)).sort().reverse() : [];
  const all = [...found.map((d) => join(cache, d, app)), '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'];
  const hit = all.find((p) => existsSync(p));
  if (!hit) throw new Error('No Chrome found; set $CHROME to its executable');
  return hit;
}

export async function launch() {
  const profile = mkdtempSync(join(tmpdir(), 'mauslos-stills-'));
  const args = ['--headless=new', '--remote-debugging-port=0', `--user-data-dir=${profile}`, '--use-angle=metal', '--enable-gpu',
    '--ignore-gpu-blocklist', '--hide-scrollbars', '--no-first-run', '--use-mock-keychain', '--password-store=basic', 'about:blank'];
  const child = spawn(findChrome(), args, { stdio: ['ignore', 'ignore', 'pipe'] });
  const endpoint = await new Promise((ok, fail) => {
    let text = '';
    child.stderr.on('data', (d) => {
      text += d;
      const m = text.match(/ws:\/\/\S+/);
      if (m) ok(m[0]);
    });
    child.on('exit', () => fail(new Error(`Chrome quit: ${text.slice(-400)}`)));
  });
  const socket = new WebSocket(endpoint);
  await new Promise((ok) => socket.addEventListener('open', ok));
  let id = 0;
  const waiting = new Map();
  const listeners = [];
  socket.addEventListener('message', (e) => {
    const m = JSON.parse(e.data);
    if (m.id) {
      const [ok, fail] = waiting.get(m.id);
      waiting.delete(m.id);
      m.error ? fail(new Error(m.error.message)) : ok(m.result);
    } else for (const l of listeners) l(m);
  });
  const send = (method, params = {}, sessionId) =>
    new Promise((ok, fail) => {
      waiting.set(++id, [ok, fail]);
      socket.send(JSON.stringify({ id, method, params, sessionId }));
    });

  return {
    /** Opens a page: { width, height, scale, mobile, reducedMotion, javascript, transparent }. */
    async page({ width, height, scale = 1, mobile = false, reducedMotion = false, javascript = true, transparent = false }) {
      const { targetId } = await send('Target.createTarget', { url: 'about:blank' });
      const { sessionId } = await send('Target.attachToTarget', { targetId, flatten: true });
      const s = (method, params) => send(method, params, sessionId);
      const log = [];
      listeners.push((m) => {
        if (m.sessionId !== sessionId) return;
        if (m.method === 'Runtime.exceptionThrown') log.push(`exception: ${m.params.exceptionDetails.exception?.description ?? m.params.exceptionDetails.text}`);
        if (m.method === 'Runtime.consoleAPICalled') log.push(`${m.params.type}: ${m.params.args.map((a) => a.value ?? a.description).join(' ')}`);
        if (m.method === 'Log.entryAdded') log.push(`${m.params.entry.level}: ${m.params.entry.text} ${m.params.entry.url ?? ''}`);
      });
      await Promise.all(['Page.enable', 'Runtime.enable', 'Log.enable'].map((x) => s(x)));
      await s('Emulation.setDeviceMetricsOverride', { width, height, deviceScaleFactor: scale, mobile });
      if (mobile) await s('Emulation.setTouchEmulationEnabled', { enabled: true });
      if (reducedMotion) await s('Emulation.setEmulatedMedia', { features: [{ name: 'prefers-reduced-motion', value: 'reduce' }] });
      if (!javascript) await s('Emulation.setScriptExecutionDisabled', { value: true });
      if (transparent) await s('Emulation.setDefaultBackgroundColorOverride', { color: { r: 0, g: 0, b: 0, a: 0 } });
      return {
        log,
        send: s,
        async goto(url) {
          const loaded = new Promise((ok) => listeners.push((m) => m.sessionId === sessionId && m.method === 'Page.loadEventFired' && ok()));
          await s('Page.navigate', { url });
          await loaded;
        },
        async evaluate(expression) {
          const r = await s('Runtime.evaluate', { expression, awaitPromise: true, returnByValue: true });
          if (r.exceptionDetails) throw new Error(r.exceptionDetails.exception?.description ?? r.exceptionDetails.text);
          return r.result.value;
        },
        async until(expression, ms = 20000) {
          for (const end = Date.now() + ms; Date.now() < end; await new Promise((r) => setTimeout(r, 60))) {
            if (await this.evaluate(expression)) return;
          }
          throw new Error(`timeout: ${expression}`);
        },
        async key(code, { key = '', down = true, up = true, text } = {}) {
          const base = { code, key, windowsVirtualKeyCode: key.length === 1 ? key.toUpperCase().charCodeAt(0) : 0 };
          if (down) await s('Input.dispatchKeyEvent', { type: text ? 'keyDown' : 'rawKeyDown', ...base, text });
          if (up) await s('Input.dispatchKeyEvent', { type: 'keyUp', ...base });
        },
        async screenshot(format = 'png', quality = 82, clip) {
          return Buffer.from((await s('Page.captureScreenshot', { format, quality: format === 'png' ? undefined : quality, clip, captureBeyondViewport: false })).data, 'base64');
        },
        close: () => send('Target.closeTarget', { targetId }),
      };
    },
    async close() {
      const gone = new Promise((ok) => child.on('exit', ok));
      await send('Browser.close').catch(() => {});
      await gone;
      rmSync(profile, { recursive: true, force: true, maxRetries: 5 });
    },
  };
}
