#!/usr/bin/env node
// Gate for the built site (run after `astro build`). Fails (exit 1) on:
// - JS > 30 KB gzip (everything a page can load, worker included) or CSS > 40 KB gzip per page
// - pictures > 300 KB per page
// - a request to another origin (src/href/srcset/url() to http(s) URLs other than SITE_URL)
// - cookies, storage, network calls or analytics in shipped JS
// - dead links: local files, pages and #anchors that do not exist
// - pages without lang, title, description, canonical, exactly one <h1>, or pictures without alt
// - personal data in dist (bundle id, names, e-mail addresses)
// Warns while the addresses for publishing are unset.
import { existsSync, readdirSync, readFileSync, statSync } from 'node:fs';
import { join, relative } from 'node:path';
import { gzipSync } from 'node:zlib';

const DIST = new URL('../dist/', import.meta.url).pathname;
const BUDGET = { js: 30 * 1024, css: 40 * 1024, img: 300 * 1024 };
const site = process.env.SITE_URL || 'https://mauslos.example';
const origin = new URL(site).origin;
const { PUBLIC_DOWNLOAD_URL: download, PUBLIC_SOURCE_URL: source } = process.env;
const errors = [];
const warns = [];

const walk = (dir) => readdirSync(dir, { withFileTypes: true }).flatMap((d) => (d.isDirectory() ? walk(join(dir, d.name)) : [join(dir, d.name)]));
const files = walk(DIST);
const read = (f) => readFileSync(f, 'utf8');
const gz = (x) => gzipSync(x, { level: 9 }).length;
const kb = (n) => `${(n / 1024).toFixed(1)} KB`;
const escape = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');

// ---------- JS ----------
const js = files.filter((f) => f.endsWith('.js'));
const jsSize = js.reduce((sum, f) => sum + gz(readFileSync(f)), 0);
if (jsSize > BUDGET.js) errors.push(`JS ${kb(jsSize)} gzip > ${kb(BUDGET.js)}`);
const code = js.map(read).join('\n');
for (const [re, what] of [
  [/document\.cookie/, 'document.cookie'],
  [/localStorage|sessionStorage|indexedDB/, 'web storage'],
  [/navigator\.sendBeacon|XMLHttpRequest|\bfetch\(|WebSocket|EventSource/, 'a network call'],
  [/google-analytics|gtag\(|plausible|matomo|umami|segment\.io/i, 'analytics'],
]) if (re.test(code)) errors.push(`shipped JS contains ${what}`);

// ---------- pages ----------
const pages = new Map(files.filter((f) => f.endsWith('.html')).map((f) => [`/${relative(DIST, f).replace(/index\.html$/, '')}`, read(f)]));
const attributes = (html, re) => [...html.matchAll(re)].map((m) => m[1]);
const report = [];
for (const [page, html] of pages) {
  const fail = (what) => errors.push(`${page}: ${what}`);
  let css = attributes(html, /<style[^>]*>([\s\S]*?)<\/style>/g).join('\n');
  for (const href of attributes(html, /<link[^>]+rel="stylesheet"[^>]+href="([^"]+)"/g)) css += read(join(DIST, href));
  if (gz(css) > BUDGET.css) fail(`CSS ${kb(gz(css))} gzip > ${kb(BUDGET.css)}`);

  // Addresses: this site only. Download and source links are the visitor's own clicks.
  const links = new Set(attributes(html, /<a [^>]*?href="([^"]*)"/g));
  const urls = [
    ...attributes(html, /\s(?:src|data-src|href|action|poster)="([^"]*)"/g),
    ...attributes(html, /\scontent="(https?:[^"]*)"/g),
    ...attributes(html, /\ssrcset="([^"]*)"/g).flatMap((s) => s.split(',').map((x) => x.trim().split(/\s+/)[0])),
    ...attributes(css, /url\(\s*['"]?([^'")]+)/g),
  ];
  for (const u of new Set(urls)) {
    if (/^https?:\/\//.test(u)) {
      if (new URL(u).origin === origin) continue;
      if (links.has(u) && [download, source].some((x) => x && u.startsWith(x))) continue;
      fail(`address on another origin: ${u}`);
    } else if (/^[/#]/.test(u)) {
      const [path, id] = u.split('#');
      const target = path ? pages.get(path) : html;
      if (target === undefined && !existsSync(join(DIST, path.split('?')[0]))) fail(`nothing at ${path}`);
      else if (id && target && !new RegExp(`\\sid="${escape(id)}"`).test(target)) fail(`no #${id} in ${path || page}`);
    }
  }

  for (const [re, what] of [
    [/<html[^>]+lang="(en|de)"/, 'lang'], [/<title>[^<]{4,}<\/title>/, '<title>'], [/<meta name="description" content="[^"]{20,}"/, 'description'],
    [/<link rel="canonical"/, 'canonical'], [/<meta property="og:image" content="http/, 'og:image'],
  ]) if (!re.test(html)) fail(`${what} is missing`);
  const h1 = html.match(/<h1[\s>]/g)?.length ?? 0;
  if (h1 !== 1) fail(`${h1} <h1>`);
  for (const img of html.match(/<img[^>]*>/g) ?? []) if (!/\salt(=|\s|>)/.test(img)) fail(`picture without alt: ${img.slice(0, 80)}`);

  const pictures = new Set(attributes(html, /<img[^>]*?\ssrc="(\/[^"]+)"/g));
  const img = [...pictures].reduce((sum, src) => sum + (existsSync(join(DIST, src)) ? statSync(join(DIST, src)).size : 0), 0);
  if (img > BUDGET.img) fail(`pictures ${kb(img)} > ${kb(BUDGET.img)}`);
  report.push({ page, html: kb(gz(html)), css: kb(gz(css)), pictures: kb(img) });
}

// ---------- personal data ----------
// Patterns are derived, not written down: the app's bundle id (Xcode project) and every commit author's name. The
// project's public addresses contain its owner's GitHub name and are the one exception.
const PUBLIC = /github\.com\/smponi\/mauslos|smponi\/tap\/mauslos/gi;
const personal = [/[\w.+-]+@[\w-]+\.[a-z]{2,}/i];
try {
  const project = read(new URL('../../mauslos.xcodeproj/project.pbxproj', import.meta.url));
  for (const [, id] of project.matchAll(/PRODUCT_BUNDLE_IDENTIFIER = "?([\w.-]+)"?;/g)) personal.push(new RegExp(escape(id.split('.').slice(0, 2).join('.')), 'i'));
} catch {
  warns.push('Xcode project not found: bundle-id check skipped');
}
try {
  const { execFileSync } = await import('node:child_process');
  const names = execFileSync('git', ['log', '--format=%an'], { encoding: 'utf8' }).split('\n').map((s) => s.trim());
  for (const n of new Set(names)) if (n.length > 2 && !/^(claude|github|dependabot)/i.test(n)) personal.push(new RegExp(`\\b${escape(n)}\\b`, 'i'));
} catch {
  warns.push('git not available: author-name check skipped');
}
const patterns = [...new Map(personal.map((r) => [r.source, r])).values()];
for (const f of files.filter((x) => /\.(html|js|css|txt|xml|svg|json)$/.test(x))) {
  const text = read(f).replace(PUBLIC, '');
  for (const re of patterns) {
    const m = text.match(re);
    if (m) errors.push(`${relative(DIST, f)}: personal data ${re} → "${m[0]}"`);
  }
}

if (!download) warns.push('PUBLIC_DOWNLOAD_URL unset: download buttons jump to #install');
if (!source) warns.push('PUBLIC_SOURCE_URL unset: links to the source are hidden');
if (!process.env.SITE_URL) warns.push(`SITE_URL unset: canonical and OG addresses use ${site}`);
console.log(`JS ${kb(jsSize)} gzip of ${kb(BUDGET.js)}: ${js.map((f) => `${relative(DIST, f).split('/').pop()} ${kb(gz(readFileSync(f)))}`).join(', ')}`);
console.table(report);
for (const w of warns) console.warn(`warn: ${w}`);
for (const e of errors) console.error(`error: ${e}`);
if (errors.length) process.exit(1);
console.log('budget, privacy, links, markup: OK');
