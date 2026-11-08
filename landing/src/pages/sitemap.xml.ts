import type { APIRoute } from 'astro';
import { type Lang, langs, path, releasePath } from '../i18n';
import { releases } from '../lib/releases';

// Indexable pages only (legal placeholders are noindex until they are filled in).
const pages = (lang: Lang): string[] => [
  path('home', lang),
  path('changelog', lang),
  ...releases.map((r) => releasePath(r.slug, lang)),
];

export const GET: APIRoute = ({ site }) => {
  const urls = langs
    .flatMap(pages)
    .map((p) => `  <url><loc>${new URL(p, site).href}</loc></url>`)
    .join('\n');
  return new Response(
    `<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n${urls}\n</urlset>\n`,
    { headers: { 'Content-Type': 'application/xml; charset=utf-8' } },
  );
};
