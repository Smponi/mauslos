# Performance, accessibility and privacy measurements

> read_when: changing scripts, styles, fonts, images or adding anything that loads at runtime.

## Budget (enforced by `pnpm check` → `scripts/check-budget.mjs`)

| What | Budget | Measured 2026-12-22 |
|---|---|---|
| JS of the whole site, gzip | < 30 KB | **23.2 KB** (home; stage 14.3, page modes 4.4 + 1.1, terrain worker 3.3) |
| JS on text pages, gzip | | 5.5 KB |
| CSS per page, gzip (inlined) | < 40 KB | **8.9 KB** home, 3.1 KB text pages |
| HTML home, gzip (CSS included) | | 21 KB (en), 22 KB (de) |
| Pictures the home page can load | < 300 KB | 142 KB, all lazy (menu 25, map 27, still of the labels only without JS) |
| Fonts | | 34 KB (Next, variable) + 18 KB (Mono, variable), Latin subset, WOFF2 |
| Transfer on load, home | | 94 KiB (Lighthouse `total-byte-weight`) |
| Other origins, cookies, storage, analytics | 0 | **0** |

The mountains cost no download: the terrain is computed in a worker (0.6 s on an M1 Pro) from 3.3 KB of code.

## Smoothness

`requestAnimationFrame` intervals while the whole film scrolls by in 14 s; Chrome for Testing 158, headless, Metal,
M1 Pro, 60 Hz.

| Window | Median | p95 | Longest | Frames over 34 ms |
|---|---|---|---|---|
| 1440 × 900 @2× | 16.7 ms | 16.8 ms | 16.8 ms | 0 of ~840 |
| 390 × 844 @3×, CPU 4× slower | 16.7 ms | 16.8 ms (first two chapters 33 ms) | 50 ms | 1 of ~820 |

How it stays there: decisions on the main thread, terrain in a worker; upload and shader compilation happen while the
thread lies still, not while scrolling; one rendering per frame while moving, up to 48 averaged at rest (at most 1.8 s),
then nothing is drawn. A machine that falls behind draws fewer pixels while moving.

## Lighthouse 13.6 (Chrome for Testing 158, headless, local gzip static server)

Default mobile emulation (Moto G Power, 4× CPU, slow 4G) and `--preset=desktop`; one run each.

| Page | Perf | A11y | Best pr. | SEO | FCP | LCP | CLS | TBT |
|---|---|---|---|---|---|---|---|---|
| `/` mobile | 100 | 100 | 100 | 100 | 0.9 s | 0.9 s | 0 | 10 ms |
| `/` desktop | 100 | 100 | 100 | 100 | 0.2 s | 0.2 s | 0 | 0 ms |
| `/de/` desktop | 100 | 100 | 100 | 100 | 0.2 s | 0.2 s | 0 | 0 ms |
| `/changelog/` mobile | 100 | 100 | 100 | 100 | 0.6 s | 0.6 s | 0 | 30 ms |

Lesson: with trail and trees built on the main thread the mobile run had 450 ms TBT (Perf 89); in the worker it is gone.

## How to re-measure

```bash
pnpm build
npx serve dist -l 4330   # or any static server with gzip; `astro preview` does not compress
npx lighthouse http://localhost:4330/ --view                    # mobile
npx lighthouse http://localhost:4330/ --preset=desktop --view   # desktop
```

Needs a Chrome/Chromium (`CHROME_PATH=…` if it is not in the default place). Give headless Chrome its GPU
(`--chrome-flags="--headless=new --use-angle=metal --enable-gpu"`), or the landscape runs in software.

## Checked by hand and by script

- 390, 820, 1200, 1440 and 1920 px wide, en and de, the whole scroll length, middle of transitions.
- Real key events for every demo: labels (type, ⌫, wrong label, Esc), grid (all steps, back, free cell), palette (type,
  ↑ ↓, ↩), page labels, Scroll Mode, page palette, pointer field (held ⌥, focus + arrow keys, buttons).
- JavaScript off, WebGL2 off, `prefers-reduced-motion`.
- Firefox (headless, WebDriver BiDi): the whole film with keys.
- Safari on an iPhone 17 Pro **simulator** (iOS 26): touch, toolbar, landscape. That run found a real bug: WebKit lost
  the depth texture of the sun between two passes of one frame; the depth is now packed into a colour texture.
- Not checked: Safari on a Mac, a real phone, a screen reader by ear, a machine with a weak GPU.
