// Release notes: src/data/releases/vX.Y.Z.md. scripts/release/extract-release-notes.sh reads the same files
// (body after the frontmatter = GitHub release notes) — keep path and frontmatter keys stable.
import type { AstroComponentFactory } from 'astro/runtime/server/index.js';

export interface ReleaseFrontmatter {
  version: string;
  date: string;
  title: string;
  type: 'stable' | 'beta' | 'alpha';
  summary: string;
  highlights?: string[];
}

interface ReleaseModule {
  Content: AstroComponentFactory;
  frontmatter: ReleaseFrontmatter;
}

export interface Release extends ReleaseFrontmatter {
  Content: AstroComponentFactory;
  slug: string;
}

const modules = import.meta.glob<ReleaseModule>('../data/releases/*.md', { eager: true });

export const releases: Release[] = Object.entries(modules)
  .map(([file, mod]) => ({
    ...mod.frontmatter,
    Content: mod.Content,
    slug: file.split('/').pop()?.replace(/\.md$/, '') ?? `v${mod.frontmatter.version}`,
  }))
  .sort((a, b) => b.date.localeCompare(a.date));

export const formatDate = (iso: string, lang: string): string =>
  new Date(`${iso}T12:00:00Z`).toLocaleDateString(lang === 'de' ? 'de-DE' : 'en-US', {
    year: 'numeric',
    month: 'long',
    day: 'numeric',
    timeZone: 'UTC',
  });
