#!/usr/bin/env node
// Renders the still pictures with the page's own landscape (needs a Mac with Chrome; not part of the build):
//   public/stills/map.webp      the flat map: pointer field, and the stage without WebGL
//   public/stills/summit.webp   the last view: without WebGL or JavaScript
//   public/stills/labels-….webp the labelled letter: without JavaScript
//   public/og-en.jpg, og-de.jpg
// Imports the renderer from the dev server: the one at $ORIGIN, or one it starts for itself.
import { spawn } from 'node:child_process';
import { mkdirSync, writeFileSync } from 'node:fs';
import { launch } from './browser.mjs';

const root = new URL('../', import.meta.url);
const origin = process.env.ORIGIN ?? 'http://localhost:4397';
const server = process.env.ORIGIN ? null : spawn('node_modules/.bin/astro', ['dev', '--port', '4397'], { cwd: root, stdio: 'ignore' });
const alive = () => fetch(`${origin}/404/`).then(() => true, () => false);
for (let i = 0; !(await alive()); i++) {
  if (i > 60) throw new Error(`No dev server at ${origin}. If one is already running, pass ORIGIN=http://localhost:4321`);
  await new Promise((r) => setTimeout(r, 200));
}

const SUMMIT = { u: 1000, v: 280, z: 345, w: 2360, yaw: 3, pitch: -79.5, sy: 0.225, ap: 0.007 };
const risen = { open: 1, rise: 1, trail: 1, flag: [982.8, 278.2], pin: 1 };
const flat = { cam: { u: 756, v: 491, z: 0, w: 1512, yaw: 0, pitch: 0, sy: 0, ap: 0 }, open: 1, rise: 0, trail: 0, flag: [0, 0], pin: 0, bleed: 400 };

const draw = (view, before = '') => `(async () => {
  document.body.innerHTML = '<canvas style="position:fixed;inset:0;width:100vw;height:100vh"></canvas>';
  document.body.style.background = '#dfe9ec';
  ${before}
  const { createLand } = await import('/src/scripts/take/land.ts');
  const worker = new Worker('/src/scripts/take/terrain.worker.ts?worker_file&type=module', { type: 'module' });
  const l = await new Promise((ok) => { worker.onmessage = (e) => ok(e.data); worker.postMessage(null); });
  const land = createLand(document.querySelector('canvas'), l, false);
  land.resize(innerWidth, innerHeight);
  const view = ${JSON.stringify(view)};
  while (land.render(view)) await new Promise(requestAnimationFrame);
  await document.fonts.ready;
})()`;

const og = (title, sub) => `
  const [a, b] = ${JSON.stringify(title)}.split('*');
  const d = document.createElement('div');
  d.style.cssText = 'position:fixed;inset:0;text-align:center;z-index:1;color:#1b1a18';
  d.innerHTML = '<p style="margin-top:62px;font-size:104px;font-weight:680;line-height:1;letter-spacing:-.034em">' + a + '<span style="color:#c24f00">' + b + '</span></p>'
    + '<p style="margin-top:26px;display:flex;justify-content:center;align-items:center;gap:14px;font-size:38px;font-weight:680;letter-spacing:-.02em"><img src="/favicon.svg" width="54" height="54">Mauslos</p>'
    + '<p style="margin-top:8px;font-size:25px;color:#4c473f">' + ${JSON.stringify(sub)} + '</p>';
  document.body.append(d);`;

const jobs = [
  ['public/stills/map.webp', 1512, 982, 1, flat, ''],
  ['public/stills/summit.webp', 1920, 1200, 1, { cam: SUMMIT, ...risen }, ''],
  ['public/og-en.jpg', 1200, 630, 1, { cam: { ...SUMMIT, sy: 0.27, w: 2500 }, ...risen }, og('The mouse is *optional.*', 'Free and open source, for macOS 26 or later')],
  ['public/og-de.jpg', 1200, 630, 1, { cam: { ...SUMMIT, sy: 0.27, w: 2500 }, ...risen }, og('Die Maus ist *optional.*', 'Kostenlos und Open Source, ab macOS 26')],
];

const browser = await launch();
try {
  mkdirSync(new URL('public/stills/', root), { recursive: true });
  await Promise.all(jobs.map(async ([file, width, height, scale, view, before]) => {
    const page = await browser.page({ width, height, scale });
    await page.goto(`${origin}/404/`);
    await page.evaluate(draw(view, before));
    const picture = await page.screenshot(file.endsWith('jpg') ? 'jpeg' : 'webp', file.endsWith('jpg') ? 90 : 82);
    writeFileSync(new URL(file, root), picture);
    console.log(`${file}  ${(picture.length / 1024).toFixed(0)} KB`);
    await page.close();
  }));
  await Promise.all(['en', 'de'].map(async (lang) => {
    const page = await browser.page({ width: 1600, height: 900 });
    await page.goto(`${origin}/${lang === 'de' ? 'de/' : ''}`);
    await page.evaluate(`(async () => {
      const wait = (ms) => new Promise((r) => setTimeout(r, ms));
      await wait(1200);
      const [, a, b] = document.querySelectorAll('.ch');
      scrollTo({ top: a.offsetTop + 0.35 * (b.offsetTop - a.offsetTop), behavior: 'instant' });
      await wait(1800);
      document.head.insertAdjacentHTML('beforeend', '<style>.ch,.veil,header{visibility:hidden!important}.stage,html{background:none!important}</style>');
      await wait(100);
    })()`);
    const picture = await page.screenshot('webp', 80, { x: 0, y: await page.evaluate('scrollY + 190'), width: 1600, height: 710, scale: 1 });
    writeFileSync(new URL(`public/stills/labels-${lang}.webp`, root), picture);
    console.log(`public/stills/labels-${lang}.webp  ${(picture.length / 1024).toFixed(0)} KB`);
    await page.close();
  }));
} finally {
  await browser.close();
  server?.kill();
}
