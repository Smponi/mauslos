import de from './de.ts';
import en, { type Dict } from './en.ts';

export type Lang = 'en' | 'de';
export const langs: Lang[] = ['en', 'de'];

const dicts: Record<Lang, Dict> = { en, de };

export const dict = (lang: Lang): Dict => dicts[lang];

/** Localized route names. English is unprefixed (Astro i18n: prefixDefaultLocale false). */
const routes = {
  home: { en: '/', de: '/de/' },
  changelog: { en: '/changelog/', de: '/de/changelog/' },
} as const;

export type Route = keyof typeof routes;

export const path = (route: Route, lang: Lang): string => routes[route][lang];

export const releasePath = (slug: string, lang: Lang): string => `${path('changelog', lang)}${slug}/`;

export const other = (lang: Lang): Lang => (lang === 'en' ? 'de' : 'en');
