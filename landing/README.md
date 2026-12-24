# Mauslos landing site

Static product site for Mauslos: Astro 7 and nothing else, en (root) + de (`/de/`). It carries the feeling of the
launch film *The Trip*: one stage, one take, paper and daylight.
Idea, look and motion: [docs/concept.md](docs/concept.md). Measurements: [docs/performance.md](docs/performance.md).

## Commands

```bash
pnpm install
pnpm dev          # http://localhost:4321
pnpm build        # → dist/
pnpm preview      # serve dist/ (no compression: use another static server for Lighthouse)
pnpm check        # tests + build + gate: run before every commit
pnpm test         # only the tests (node --test, no packages)
pnpm budget       # only the gate on an existing dist/
pnpm stills       # re-render the still pictures (Mac with Chrome; see Images)
```

Node ≥ 22.23.4 (Astro 7; also strips the types for the tests), pnpm 11 (`packageManager`). CI:
`.github/workflows/landing.yml` runs `pnpm check` on Linux when `landing/**` changes. The site is **not** part of
`bin/gate`.

## Dependencies

| Package | Why |
|---|---|
| `astro` | static build, i18n routing, Markdown for the changelog, fonts API (self-hosting + fallback metrics) |

That is all: no UI, CSS, animation, scroll or 3D library, and no development packages. What the earlier ones did:

| Gone | Instead |
|---|---|
| `sharp` | pictures are finished files in `public/`; `ignoredOptionalDependencies` in `pnpm-workspace.yaml` keeps Astro from pulling it in |
| `@astrojs/check`, `typescript` | `pnpm test` covers the logic, both dictionaries and the shared camera; editors still check types from `tsconfig.json`. A full type check needs them for a moment, outside the project: copy `landing/` elsewhere, `pnpm add -D @astrojs/check typescript @types/node`, `astro check` |

## Checks (`pnpm check`)

1. `tests/`: labels, palette ranking, pointer curve and grid behave like the app (values from `docs/user/modes.md`,
   `docs/engineering/pointer-motion.md`); every key of the film leads to its next beat in both languages; en and de
   have the same shape; HTML, canvas and WebGL agree on the camera; the paper sheets have no gaps.
2. `astro build`
3. `scripts/check-budget.mjs`: JS < 30 KB and CSS < 40 KB gzip, pictures < 300 KB per page, no other origins, no
   cookies/storage/analytics, no dead links or anchors, head and headings complete, no personal data.

## Structure

```text
src/
  config.ts            download and source address (env, see Publishing), Homebrew command
  i18n/en.ts, de.ts    all copy, including the two invented apps; *…* in a title = second half, in the accent
  layouts/Base.astro   head/meta/hreflang/OG, header, footer, what Mauslos draws over this page
  components/
    Take.astro         the stage and the chapters of the film
    stage/             the invented apps Letters and Trails, grid and palette (1512 × 982 points)
    …                  one file per section on the sheet (PageListens, Steer, Layer, Where, Promises, Install,
                       Questions), Closing, text pages
  scripts/
    mauslos.ts         the app's rules as pure functions (labels, search, grid keys, pointer curve)
    activation.ts      right Option: tap, hold, let go
    main.ts, page.ts   wiring; labels, Scroll Mode and palette for this page
    steer.ts           the pointer field
    take/              the stage: script.ts (beats + keys), path.ts (camera move), camera.ts, thread.ts,
                       terrain.worker.ts + outline.ts + solids.ts (landscape), land.ts + land.shaders.ts (WebGL2), index.ts (loop)
  styles/base.css      tokens, type, buttons, keys
  data/releases/       release notes: contract with scripts/release/extract-release-notes.sh
  assets/fonts/        Atkinson Hyperlegible Next + Mono (OFL), Latin subset WOFF2
public/                favicons, og-en.jpg, og-de.jpg, menu bar menu, stills/
scripts/               check-budget.mjs, stills.mjs + browser.mjs (headless Chrome over DevTools, no packages)
tests/                 node --test
```

## Publishing

| What | Env variable | While unset |
|---|---|---|
| Download link | `PUBLIC_DOWNLOAD_URL` | buttons jump to `#install`, which shows the Homebrew command and names the releases page |
| Source code link | `PUBLIC_SOURCE_URL` | link hidden |
| Site address (canonical, hreflang, OG, sitemap) | `SITE_URL` | `https://mauslos.example` |

```bash
SITE_URL=https://example.org PUBLIC_DOWNLOAD_URL=https://github.com/Smponi/mauslos/releases/latest PUBLIC_SOURCE_URL=https://github.com/Smponi/mauslos pnpm check
```

The site has no imprint or privacy-policy pages on purpose: Mauslos is a free, non-commercial open-source project,
and the site sets no cookies, runs no analytics and loads nothing from other origins.

## The film

The page does not need the film. Once the final render is approved, put it here and "Watch the film" appears next to
the download button (it opens a dialog; nothing loads or plays before the click):

```bash
mkdir -p public/film
ffmpeg -i <mauslos-launch-1080p.mp4> -c:v libx264 -crf 24 -preset slow -pix_fmt yuv420p -movflags +faststart -c:a aac -b:a 160k public/film/the-trip.mp4
ffmpeg -ss 19.5 -i public/film/the-trip.mp4 -frames:v 1 -q:v 3 public/film/the-trip.jpg
```

To replace it, overwrite the two files. Without `the-trip.mp4` there is no trace of it in the page.

## Editing content

- Copy: `src/i18n/en.ts` first (it defines the `Dict` type), then `de.ts`. Write German, don't translate literally;
  use the app's terms (Hinweis-Modus, Raster-Modus, Aktionspalette, Bedienungshilfen), Du-Form.
- Every product claim must be checkable in `docs/user/*` or `docs/engineering/*` (figures: pointer-motion.md,
  input-pipeline.md). No personal data: the gate fails on the bundle id, author names and e-mail addresses. The one
  exception is the project's public address (`github.com/…/mauslos`, the Homebrew tap).
- New release: add `src/data/releases/vX.Y.Z.md` with frontmatter `version`, `date` (YYYY-MM-DD), `title`,
  `type` (`stable` | `beta` | `alpha`), `summary`, `highlights` (list). The body becomes the GitHub release notes
  (`scripts/release/extract-release-notes.sh`) and the changelog pages.
- The film: beats and what each key does in `src/scripts/take/script.ts`, camera in `path.ts`. The search word of the
  palette is `action.query` in the dictionaries; it has to find `trails.go` first (tested).

## Images

- `public/stills/*.webp`, `public/og-*.jpg`: rendered by `pnpm stills` with the page's own landscape. Run it after
  changing the terrain, the light, the two apps or the OG text. With a dev server running, pass its address:
  `ORIGIN=http://localhost:4321 pnpm stills`.
- `public/menubar-{en,de}.webp`: 2× renders from the app's opt-in snapshot test, shown at half size. Regenerate per
  language (`-testLanguage en|de`) with `TEST_RUNNER_MAUSLOS_SNAPSHOT_DIR=<dir> xcodebuild test -scheme mauslos
  -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO
  -only-testing:mauslosTests/SettingsSnapshotTests/testRenderMenuBarMenu`, then
  `cwebp -q 86 menubar-active.png -o public/menubar-<lang>.webp`.
- Favicons come from the placeholder app icon (`docs/architecture/app-icon.md`); regenerate when the real icon lands.

## Rules

- No runtime requests to other origins, no cookies, no analytics (enforced).
- Everything can be read and used without JavaScript, without WebGL and with `prefers-reduced-motion`.
- The keyboard belongs to the visitor: only the right ⌥ starts anything, letters are used only while a mode is open or
  the key is held, never `Tab`, never inside text fields.
- Nothing runs while nothing moves: every loop ends when the picture is at rest.
- No sound, and nothing plays by itself except the thread at the start.
