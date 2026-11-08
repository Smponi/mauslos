import { defineConfig, fontProviders } from 'astro/config';

// Placeholder until the public domain is decided — see README § Placeholders.
const site = process.env.SITE_URL || 'https://mouseless.example';

export default defineConfig({
  site,
  output: 'static',
  trailingSlash: 'always',
  // Astro 7 defaults to JSX-style whitespace; keep HTML semantics for prose.
  compressHTML: true,
  i18n: {
    defaultLocale: 'en',
    locales: ['en', 'de'],
    routing: { prefixDefaultLocale: false },
  },
  build: {
    inlineStylesheets: 'always',
    assets: '_assets',
  },
  devToolbar: { enabled: false },
  fonts: [
    {
      provider: fontProviders.local(),
      name: 'Atkinson Hyperlegible Next',
      cssVariable: '--font-sans',
      fallbacks: ['ui-sans-serif', 'sans-serif'],
      options: {
        variants: [
          {
            weight: '200 800',
            style: 'normal',
            display: 'swap',
            src: ['./src/assets/fonts/atkinson-next-latin.woff2'],
          },
        ],
      },
    },
    {
      provider: fontProviders.local(),
      name: 'Atkinson Hyperlegible Mono',
      cssVariable: '--font-mono',
      fallbacks: ['ui-monospace', 'monospace'],
      options: {
        variants: [
          {
            weight: '200 800',
            style: 'normal',
            display: 'swap',
            src: ['./src/assets/fonts/atkinson-mono-latin.woff2'],
          },
        ],
      },
    },
  ],
});
