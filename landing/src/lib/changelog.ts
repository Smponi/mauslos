export interface ReleaseFrontmatter {
  version: string;
  date: string;
  title: string;
  type: 'stable' | 'beta' | 'alpha';
  summary: string;
  highlights?: string[];
}

interface ReleaseModule {
  Content: any;
  frontmatter: ReleaseFrontmatter;
}

export interface ReleaseEntry extends ReleaseFrontmatter {
  Content: any;
  path: string;
  slug: string;
}

const releaseModules = import.meta.glob<ReleaseModule>('../content/releases/*.md', { eager: true });

export const releases: ReleaseEntry[] = Object.entries(releaseModules)
  .map(([path, mod]) => {
    const slug = path.split('/').pop()?.replace(/\.md$/, '') ?? mod.frontmatter.version;

    return {
      ...mod.frontmatter,
      Content: mod.Content,
      path,
      slug,
    };
  })
  .sort((a, b) => new Date(b.date).getTime() - new Date(a.date).getTime());

export const latestRelease = releases[0];

export function getRelease(version: string): ReleaseEntry | undefined {
  const normalized = version.replace(/^v/, '');
  return releases.find((release) => release.version === normalized || release.slug === `v${normalized}`);
}
