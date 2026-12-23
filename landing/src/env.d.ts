interface ImportMetaEnv {
  readonly PUBLIC_DOWNLOAD_URL?: string;
  readonly PUBLIC_SOURCE_URL?: string;
}

interface ImportMeta {
  readonly env: ImportMetaEnv;
}

// The one thing the build asks Node for (components/WatchFilm.astro); saves the whole of @types/node.
declare module 'node:fs' {
  export function existsSync(path: string): boolean;
}
