# Performance, accessibility and privacy measurements

> read_when: changing scripts, styles, fonts, images or adding anything that loads at runtime.

## Budget (enforced by `pnpm check` → `scripts/check-budget.mjs`)

| What | Budget | Measured 2026-12-23 |
|---|---|---|
| JS of the whole site, gzip | < 30 KB | **26.9 KB** (home; stage 16.4, page modes 4.5 + 1.1, terrain worker 4.9) |
| JS on text pages, gzip | | 5.5 KB |
| CSS per page, gzip (inlined) | < 40 KB | **9.0 KB** home, 3.1 KB text pages |
| HTML home, gzip (CSS included) | | 21 KB (en), 22 KB (de) |
| Pictures the home page can load | < 300 KB | 142 KB, all lazy (menu 25, map 27, still of the labels only without JS) |
| Fonts | | 34 KB (Next, variable) + 18 KB (Mono, variable), Latin subset, WOFF2 |
| Transfer on load, home | | 96 KiB (Lighthouse `total-byte-weight`) |
| Other origins, cookies, storage, analytics | 0 | **0** |

The mountains cost no download: the terrain is computed in a worker (0.38 s on an M1 Pro) from 4.9 KB of code. The same
mesh as a file would be 660 KB, even with Brotli.

## What a visit costs

Frames that arrive in time say nothing about the work behind them. Before = the first version of the film page
(e287647), after = 2026-12-23, same machine, same method, old and new one after the other.

M1 Pro, 1440 × 900 @2×, Chrome for Testing 158 headless on Metal:

| | Before | After | Factor |
|---|---|---|---|
| **GPU energy, the whole film once (14 s)** | 28.0 J | 5.2 J | **5.4** |
| … chapter 3, grid | 4.9 J | 0.75 J | 6.6 |
| … chapter 5, climb | 15.5 J | 2.7 J | 5.7 |
| GPU work, the whole film (cycles) | 4460 M | 1255 M | 3.6 |
| Vertices, the whole film | 2268 M | 270 M | 8.4 |
| **GPU energy until a stop has settled**: map, aim, palette | 4.3, 4.4, 4.7 J | 0.27, 0.39, 0.46 J | **16, 11, 10** |
| … summit, closing | 8.3, 7.8 J | 1.3, 1.1 J | 6.3, 7.0 |
| **WebGL buffers** at rest | 392 MB | 7 MB | **54** |
| … moving (highest); settling, for a moment | 392 MB | 50 MB; 104 MB | 7.9; 3.8 |
| Chrome's GPU process after the film (all of its memory) | 1017 MB | 294 MB | 3.5 |
| Terrain: worker time; data handed over | 485 ms; 25 MB | 379 ms; 8 MB | 1.3; 3.0 |
| CPU time, the whole film (page + GPU process) | 6.7 s | 6.5 s | 1.0 |
| … script alone | 831 ms | 699 ms | 1.2 |
| CPU energy, the whole film | 3.7 J | 3.3 J | 1.1 |
| The visitor's pointer lays the thread (3 s): CPU + GPU energy | 0.8 J | 0.7 J | 1.1 |
| At rest: frames, timers, GPU | 0 | 0 | – |
| Download | 94 KiB | 96 KiB | 0.98 |

390 × 844 @3×: film 6.5 → 2.2 J GPU (3.0), 2072 → 1097 M cycles (1.9), buffers 103 → 33 MB moving and 6 MB at rest,
CPU unchanged.

**What did most**

1. No multisampling. An empty 4× frame alone cost seven times a plain one. Moving frames take one sample a pixel and one
   cheap pass that smooths along edges; the resting picture is averaged anyway.
2. The flat map (chapters 2 to 4) is one pass over a coarse surface: the shader finds the contour lines in the relief and
   smooths them itself. Before, all 1.9 million vertices of the mountains were drawn twice a frame, 3 % of them in view.
3. Moving frames have 1.5 pixels a point instead of 2. Side by side, a single frame cannot be told apart. (With 2 the film
   costs 7.6 J, with 1 it costs 3.1 J: `MOVING` in `land.ts`.)

Then: sheets as filled outlines, block by block (1.9 M → 0.16 M vertices), colour and light worked out per vertex, 24 and
12 evenly spread renderings to a resting picture instead of 48, a shadow map only when light or scene changed, buffers
only while they are used.

**What does not get ten times cheaper, and why**

- CPU: a frame costs the main thread about 1.2 ms, and less than half of that is our script. The rest is the browser's own
  style, layers and commit for any page that moves.
- A moving picture that fills the window has a floor: painting the map in one plain colour already takes 40 % of the cycles
  of the finished one. Below that only fewer pixels help.
- Download: fonts are over half of it.

**Tried and dropped**: multisampled buffers of our own (dearer than the canvas's), long triangles over whole sheets (dearer
than the old grid), redrawing only the changed part of the thread (what it saves on the CPU it costs on the GPU, which has
to copy the rest).

**Method.** Chrome is driven over DevTools (`scripts/browser.mjs`), one browser at a time, nothing else running. CPU time and
energy per process: `proc_pid_rusage` (`ri_energy_nj`). GPU time per process: `accumulatedGPUTime` of `AGXDeviceUserClient` in the
I/O registry; times the mean clock from the GPU's performance states it gives cycles, which do not depend on the clock the
GPU chose. GPU energy: IOReport's "Energy Model", for the whole chip, minus what it uses while the page rests. Memory:
physical footprint; WebGL buffers are counted by wrapping the calls that allocate. Repeats agree within about 5 to 10 %.

## Smoothness

`requestAnimationFrame` intervals while the whole film scrolls by in 14 s; same Chrome, 60 Hz.

| Window | Median | p95 | Longest | Frames over 34 ms |
|---|---|---|---|---|
| 1440 × 900 @2× | 16.7 ms | 16.8 ms | 16.8 ms | 0 of ~840 |
| 390 × 844 @3×, CPU 4× slower | 16.7 ms | 16.8 ms (before: 33 ms in the first two chapters) | 16.8 ms (before: 50 ms) | 0 of ~840 |

How it stays there: decisions on the main thread, terrain in a worker; upload and shader compilation happen while the
thread lies still, not while scrolling; one rendering per frame while moving, up to 24 averaged at rest (at most 1.8 s),
then nothing is drawn. A machine that falls behind draws fewer pixels while moving.

## Lighthouse 13.6 (Chrome for Testing 158, headless, local gzip static server)

Default mobile emulation (Moto G Power, 4× CPU, slow 4G) and `--preset=desktop`. `/` mobile: four runs, 99 to 100, TBT 0 to
140 ms (the version before: 100, once 89). `/changelog/` is from 2026-12-22.

| Page | Perf | A11y | Best pr. | SEO | FCP | LCP | CLS | TBT |
|---|---|---|---|---|---|---|---|---|
| `/` mobile | 100 | 100 | 100 | 100 | 0.9 s | 0.9 s | 0 | 0 ms |
| `/` desktop | 100 | 100 | 100 | 100 | 0.3 s | 0.3 s | 0 | 0 ms |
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
- Firefox (headless, WebDriver BiDi): the whole film with keys (2026-12-22, not repeated for the new renderer).
- Safari on an iPhone 17 Pro **simulator** (iOS 26): touch, toolbar, landscape. That run found a real bug: WebKit lost
  the depth texture of the sun between two passes of one frame; the depth is now packed into a colour texture.
- Not checked: Safari on a Mac, a real phone, a screen reader by ear, a machine with a weak GPU or two of them; energy
  anywhere but on the M1 Pro.
