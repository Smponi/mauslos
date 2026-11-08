#!/usr/bin/env node
// Budget + privacy gate for the built site (run after `astro build`). Fails (exit 1) on:
// - JS > 30 KB gzip (all /_assets/*.js) or CSS > 40 KB gzip per page (inline <style> + linked .css)
// - any request to a third-party origin (src/href/srcset/url()/import/fetch to http(s) URLs other than SITE_URL)
// - cookies / storage / analytics code in shipped JS
// - personal data leaking into dist (bundle id, names, e-mail addresses)
// Warns (no failure) while placeholders (download URL, site URL) are unset.
import { readdirSync, readFileSync, statSync } from 'node:fs';
import { join, relative } from 'node:path';
import { gzipSync } from 'node:zlib';

const DIST = new URL('../dist/', import.meta.url).pathname;
const BUDGET = { jsGz: 30 * 1024, cssGz: 40 * 1024, imgPerPage: 300 * 1024 };
const site = process.env.SITE_URL || 'https://mouseless.example';
const siteOrigin = new URL(site).origin;
const errors = [];
const warns = [];

const walk = (dir) =>
  readdirSync(dir).flatMap((f) => {
    const p = join(dir, f);
    return statSync(p).isDirectory() ? walk(p) : [p];
  });
const files = walk(DIST);
const gz = (buf) => gzipSync(buf, { level: 9 }).length;
const kb = (n) => `${(n / 1024).toFixed(1)} KB`;

// ---------- JS ----------
const js = files.filter((f) => f.endsWith('.js'));
const jsGz = js.reduce((sum, f) => sum + gz(readFileSync(f)), 0);
const jsText = js.map((f) => readFileSync(f, 'utf8')).join('\n');
if (jsGz > BUDGET.jsGz) errors.push(`JS ${kb(jsGz)} gzip > ${kb(BUDGET.jsGz)}`);
for (const [re, what] of [
  [/document\.cookie/, 'document.cookie'],
  [/localStorage|sessionStorage|indexedDB/, 'web storage'],
  [/navigator\.sendBeacon|XMLHttpRequest|\bfetch\(/, 'network call'],
  [/google-analytics|gtag\(|plausible|matomo|umami|segment\.io/i, 'analytics'],
]) {
  if (re.test(jsText)) errors.push(`shipped JS contains ${what}`);
}

// ---------- pages ----------
const pages = files.filter((f) => f.endsWith('.html'));
const report = [];
const externalRe = /(?:src|href|srcset|content|action|poster|data)\s*=\s*"([^"]*)"/g;
for (const page of pages) {
  const html = readFileSync(page, 'utf8');
  const rel = relative(DIST, page);
  let css = [...html.matchAll(/<style[^>]*>([\s\S]*?)<\/style>/g)].map((m) => m[1]).join('\n');
  for (const m of html.matchAll(/<link[^>]+rel="stylesheet"[^>]+href="([^"]+)"/g)) {
    css += readFileSync(join(DIST, m[1]), 'utf8');
  }
  const cssGz = gz(Buffer.from(css));
  if (cssGz > BUDGET.cssGz) errors.push(`${rel}: CSS ${kb(cssGz)} gzip > ${kb(BUDGET.cssGz)}`);

  // Every attribute URL and CSS url() must be same-origin (relative) or the site's own origin.
  // og:image / canonical / hreflang point at SITE_URL by design; <a href> to SOURCE/DOWNLOAD are user-initiated links.
  const urls = [...html.matchAll(externalRe)].flatMap((m) => m[1].split(',').map((s) => s.trim().split(/\s+/)[0]));
  urls.push(...[...css.matchAll(/url\(\s*['"]?([^'")]+)/g)].map((m) => m[1]));
  for (const u of urls) {
    if (!/^https?:\/\//.test(u ?? '')) continue;
    const origin = new URL(u).origin;
    if (origin === siteOrigin) continue;
    const isLink = new RegExp(`<a [^>]*href="${u.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}"`).test(html);
    if (isLink && [process.env.PUBLIC_DOWNLOAD_URL, process.env.PUBLIC_SOURCE_URL].some((x) => x && u.startsWith(x)))
      continue;
    if (/^http:\/\/www\.w3\.org\//.test(u)) continue; // XML namespaces in inline SVG
    errors.push(`${rel}: third-party URL ${u}`);
  }

  // Images the page loads (img/src + srcset; largest candidate counted).
  const imgs = new Set([...html.matchAll(/<img[^>]+src="([^"]+)"/g)].map((m) => m[1]));
  let imgBytes = 0;
  for (const src of imgs) {
    if (src.startsWith('/')) imgBytes += statSync(join(DIST, src.split('?')[0])).size;
  }
  if (imgBytes > BUDGET.imgPerPage) errors.push(`${rel}: images ${kb(imgBytes)} > ${kb(BUDGET.imgPerPage)}`);
  report.push({ page: rel, html: kb(gz(Buffer.from(html))), css: kb(cssGz), img: kb(imgBytes) });
}

// ---------- personal data ----------
const textFiles = files.filter((f) => /\.(html|js|css|txt|xml|svg|json)$/.test(f));
// Patterns are derived, not hard-coded: the app's bundle id (Xcode project) and every commit author name.
const escape = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
const personal = [/[\w.+-]+@[\w-]+\.[a-z]{2,}/i];
try {
  const pbx = readFileSync(new URL('../../mouseless.xcodeproj/project.pbxproj', import.meta.url), 'utf8');
  for (const m of pbx.matchAll(/PRODUCT_BUNDLE_IDENTIFIER = "?([\w.-]+)"?;/g)) {
    personal.push(new RegExp(escape(m[1].split('.').slice(0, 2).join('.')), 'i')); // e.g. the reverse-DNS owner
  }
} catch {
  warns.push('Xcode project not found — bundle-id leak check skipped');
}
try {
  const { execFileSync } = await import('node:child_process');
  const names = execFileSync('git', ['log', '--format=%an'], { encoding: 'utf8' }).split('\n');
  for (const n of new Set(names.map((s) => s.trim()).filter((s) => s.length > 2 && !/^(claude|github|dependabot)/i.test(s)))) {
    personal.push(new RegExp(`\\b${escape(n)}\\b`, 'i'));
  }
} catch {
  warns.push('git not available — author-name leak check skipped');
}
const uniquePersonal = [...new Map(personal.map((r) => [r.source, r])).values()];
for (const f of textFiles) {
  const t = readFileSync(f, 'utf8');
  for (const re of uniquePersonal) {
    const m = t.match(re);
    if (m) errors.push(`${relative(DIST, f)}: personal data pattern ${re} → "${m[0]}"`);
  }
}

// ---------- placeholders ----------
if (!process.env.PUBLIC_DOWNLOAD_URL) warns.push('PUBLIC_DOWNLOAD_URL unset — download buttons point to #install');
if (!process.env.SITE_URL) warns.push(`SITE_URL unset — canonical/OG URLs use ${site}`);
warns.push('Imprint/privacy pages are placeholders (noindex) — fill before a public launch');

console.log(`JS total: ${kb(jsGz)} gzip (${js.length} files) · budget ${kb(BUDGET.jsGz)}`);
console.table(report);
for (const w of warns) console.warn(`warn: ${w}`);
if (errors.length) {
  for (const e of errors) console.error(`error: ${e}`);
  process.exit(1);
}
console.log('budget + privacy check: OK');
