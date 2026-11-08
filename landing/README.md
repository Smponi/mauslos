# Mouseless landing site

Static product site for Mouseless: Astro 7, no UI or CSS framework, en (root) + de (`/de/`).
Concept, palette, type and motion: [docs/concept.md](docs/concept.md). Measurements: [docs/performance.md](docs/performance.md).

## Commands

```bash
pnpm install
pnpm dev          # http://localhost:4321
pnpm build        # → dist/
pnpm preview      # serve dist/ (no compression — use another static server for Lighthouse)
pnpm check        # astro check + build + budget/privacy check — run before every commit
pnpm budget       # only the budget/privacy check on an existing dist/
```

Node ≥ 22.23.4 (Astro 7), pnpm 11 (`packageManager`). CI: `.github/workflows/landing.yml` runs `pnpm check` on
Linux when `landing/**` changes. The site is **not** part of `bin/gate`.

## Dependencies

| Package | Why |
|---|---|
| `astro` | static build, i18n routing, fonts API (self-hosting + fallback metrics), image pipeline |
| `sharp` | AVIF/WebP for the menu-bar screenshot (Astro's image service) |
| `@astrojs/check`, `typescript` (dev) | `astro check` |

`pnpm-workspace.yaml` pins `@emnapi/runtime` (a wasm peer of `@astrojs/check` resolved to an incompatible beta).

## Structure

```text
src/
  config.ts            DOWNLOAD_URL, SOURCE_URL (env, see Placeholders)
  i18n/en.ts, de.ts    all copy; strings may hold trusted inline HTML (<kbd>, <strong>)
  i18n/index.ts        locales, localized route names
  layouts/Base.astro   head/meta/hreflang/OG, header, footer, page Hint Mode
  components/          one file per section (Hero, Activation, Modes + demos, Pointer, Uses, Principles,
                       Install, Faq, Closing) + Page/Legal/Changelog shells
  scripts/             vanilla TS: page-hints, keyboard-echo, grid-, action-, scroll-, pointer-demo
  styles/tokens.css    palette (light = paper, dark = graphite), radii, easing
  styles/base.css      reset, type, keycaps, hint badges, buttons
  data/releases/       release notes — contract with scripts/release/extract-release-notes.sh
  assets/fonts/        Atkinson Hyperlegible Next + Mono (OFL), Latin subset WOFF2
  assets/shots/        menu-bar popover screenshots (en/de × light/dark), converted at build
public/                favicon, apple-touch-icon, og-en.png, og-de.png
scripts/check-budget.mjs   budget + privacy gate
scripts/og/og.html         OG image template
```

## Placeholders (fill before a public launch)

| What | Where | Default |
|---|---|---|
| Download link | env `PUBLIC_DOWNLOAD_URL` (read in `src/config.ts`) | unset → buttons jump to `#install`, which says the link follows |
| Source code link | env `PUBLIC_SOURCE_URL` | unset → link hidden |
| Site URL (canonical, hreflang, OG, sitemap) | env `SITE_URL` (read in `astro.config.mjs`) | `https://mouseless.example` |
| Imprint (Impressum) | `src/components/Legal.astro`, `src/i18n/*.ts` → `legal` | placeholder text, `noindex` |
| Privacy policy (Datenschutzerklärung) | same | site/app facts written, hoster + controller details missing, `noindex` |

German law (DDG § 5, GDPR Art. 13) requires name, address and contact in the imprint and the controller + hoster
in the privacy policy. They are deliberately **not** in the repo; add them at deploy time or in a private commit,
then drop `noindex` in `Legal.astro` and add the pages to `src/pages/sitemap.xml.ts`.

```bash
SITE_URL=https://example.org PUBLIC_DOWNLOAD_URL=https://example.org/Mouseless.zip pnpm check
```

## Editing content

- Copy: `src/i18n/en.ts` first (it defines the `Dict` type), then `de.ts` — write German, don't translate
  literally; use the app's terms (Hinweis-Modus, Raster-Modus, Aktionspalette, Bedienungshilfen), Du-Form.
- Every product claim must be checkable in `docs/user/*` or `docs/engineering/*` (figures: pointer-motion.md,
  input-pipeline.md). No personal data anywhere — `pnpm check` fails on the bundle id, names, e-mail addresses.
- New release: add `src/data/releases/vX.Y.Z.md` with frontmatter `version`, `date` (YYYY-MM-DD), `title`,
  `type` (`stable` | `beta` | `alpha`), `summary`, `highlights` (list). The body becomes the GitHub release notes
  (`scripts/release/extract-release-notes.sh`) and the changelog pages.

## Images

- Popover screenshots: replace the PNGs in `src/assets/shots/` (640 px wide = 2×); AVIF/WebP are generated.
- OG images: open `scripts/og/og.html` (and `?lang=de`) in a Chromium at 1200 × 630 and save a screenshot to
  `public/og-en.png` / `og-de.png`, e.g. `chrome --headless --screenshot=og-en.png --window-size=1200,630
  "file://$PWD/scripts/og/og.html"`.
- Favicons come from the placeholder app icon (`docs/app-icon.md`); regenerate when the real icon lands.

## Rules

- No runtime requests to other origins, no cookies, no analytics (enforced).
- JS < 30 KB gzip, CSS < 40 KB gzip per page (enforced; now 3.8 KB / 10.4 KB).
- Everything works without JS; demos only take keys while focused, never `Tab`; the page-wide hint mode only
  starts on a solo tap of the right ⌥ or its button.
- Animate loops with `transform`/`opacity` only; honour `prefers-reduced-motion`.
