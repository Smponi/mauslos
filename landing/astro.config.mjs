import { defineConfig, fontProviders, passthroughImageService } from 'astro/config';

// Placeholder until the public domain is decided — see README § Publishing.
const site = process.env.SITE_URL || 'https://mauslos.example';

export default defineConfig({
  site,
  output: 'static',
  trailingSlash: 'always',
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
  // Pictures are finished files in public/ (scripts/stills.mjs); no image library in the build.
  image: { service: passthroughImageService() },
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
