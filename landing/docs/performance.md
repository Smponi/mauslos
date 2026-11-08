# Performance, accessibility and privacy measurements

> read_when: changing scripts, styles, fonts, images or adding anything that loads at runtime.

## Budget (enforced by `pnpm check` → `scripts/check-budget.mjs`)

| What | Budget | Measured 2026-11-08 |
|---|---|---|
| JS, all pages, gzip | < 30 KB | **3.8 KB** (5 modules) |
| CSS per page, gzip (inlined) | < 40 KB | **10.4 KB** home, 3.3 KB text pages |
| HTML home, gzip | — | 24.6 KB (en), 25.5 KB (de) |
| Fonts | — | 34 KB (Next, variable) + 18 KB (Mono, variable), Latin subset, WOFF2 |
| Total transfer, home | — | 82 KiB (Lighthouse `total-byte-weight`) |
| Third-party requests | 0 | **0** (only the site's own origin; checked by script + Playwright request log) |
| Cookies / storage / analytics in JS | none | none |

## Lighthouse 13.6 (Chrome for Testing 158, headless, local gzip static server)

Default mobile emulation (Moto G Power, 4× CPU, slow 4G) and `--preset=desktop`.

| Page | Perf | A11y | Best pr. | SEO | FCP | LCP | CLS | TBT |
|---|---|---|---|---|---|---|---|---|
| `/` mobile | 100 | 100 | 100 | 100 | 1.0 s | 1.0 s | 0 | 10 ms |
| `/` desktop | 100 | 100 | 100 | 100 | 0.2 s | 0.2 s | 0 | 0 ms |
| `/de/` mobile | 100 | 100 | 100 | 100 | 0.9 s | 0.9 s | 0 | 0 ms |
| `/de/` desktop | 100 | 100 | 100 | 100 | 0.2 s | 0.2 s | 0 | 0 ms |
| `/changelog/` mobile | 100 | 100 | 100 | 100 | 0.6 s | 0.6 s | 0 | 0 ms |
| `/changelog/` desktop | 100 | 100 | 100 | 100 | 0.2 s | 0.2 s | 0 | 0 ms |

Lighthouse's new *Agentic browsing* category: 100 on every page.

Lesson from the first run (mobile Perf 79, TBT 930 ms, main thread 3.2 s): two **infinite `box-shadow`
animations** repainted every frame. Loops must animate `transform`/`opacity` only (now: main thread 0.8 s).

## How to re-measure

```bash
pnpm build
npx serve dist -l 4330   # or any static server with gzip; `astro preview` does not compress
npx lighthouse http://localhost:4330/ --view                    # mobile
npx lighthouse http://localhost:4330/ --preset=desktop --view   # desktop
```

Needs a Chrome/Chromium (`CHROME_PATH=…` if it is not in the default place). Run each mobile measurement 3× —
the first cold run is noisy.

## Manual checks done

- 375 / 768 / 1280 / 1440 px, light + dark, en + de (full-page screenshots).
- JavaScript disabled: all content and links work; demos show a static frame; the try-it keycap is hidden.
- `prefers-reduced-motion`: hero shows a still frame with all labels; principle words are solid; no loops.
- Keyboard: skip link, visible focus ring everywhere, page Hint Mode via right ⌥ tap or the keycap button
  (letters → activate, ⌫, Esc), Grid/Pointer stages (`role="application"`, keys only while focused, Tab never
  captured), Action Palette (ARIA combobox + listbox, ↑ ↓ Return), Scroll pane (j k d u gg G).
